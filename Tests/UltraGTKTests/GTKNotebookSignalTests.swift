import UltraCGTK
import UltraGTKBridge
import XCTest
@testable import UltraGTK

private final class GTKNotebookSignalFakeBridge: GTKMainLoopBridgeControlling, @unchecked Sendable {
    private let lock = NSLock()
    private var active = false

    func install() -> Bool {
        lock.lock()
        active = true
        lock.unlock()
        return true
    }

    func beginShutdown() {
        lock.lock()
        active = false
        lock.unlock()
    }

    func isActive() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return active
    }

    func isProcessEntryThread() -> Bool { true }
}

private final class GTKNotebookSignalPageEvent: Equatable {
    let page: OpaquePointer
    let index: UInt32

    init(page: OpaquePointer, index: UInt32) {
        self.page = page
        self.index = index
    }

    static func == (lhs: GTKNotebookSignalPageEvent, rhs: GTKNotebookSignalPageEvent) -> Bool {
        lhs.page == rhs.page && lhs.index == rhs.index
    }
}

private final class GTKNotebookSignalPageCapture: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [GTKNotebookSignalPageEvent] = []

    var events: [GTKNotebookSignalPageEvent] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func append(page: OpaquePointer, index: UInt32) {
        lock.lock()
        storage.append(GTKNotebookSignalPageEvent(page: page, index: index))
        lock.unlock()
    }
}

private final class GTKNotebookSignalBooleanCapture: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [Bool] = []

    var values: [Bool] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func append(_ value: Bool) {
        lock.lock()
        storage.append(value)
        lock.unlock()
    }
}

private final class GTKNotebookSignalFinalizationCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = 0

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func increment() {
        lock.lock()
        storage += 1
        lock.unlock()
    }
}

@MainActor
private final class GTKNotebookSignalLifetimeToken {
    private let counter: GTKNotebookSignalFinalizationCounter

    init(counter: GTKNotebookSignalFinalizationCounter) {
        self.counter = counter
    }

    deinit { counter.increment() }
}

@MainActor
private final class GTKNotebookSignalConnectionSlot {
    var connection: GTKNotebookSignalConnection?
}

@MainActor
private final class GTKNotebookSignalWeakTokenSlot {
    weak var token: GTKNotebookSignalLifetimeToken?
}

@MainActor
private final class GTKNotebookSignalWeakNotebookSlot {
    weak var notebook: GTKNotebook?
}

@MainActor
private func notebookSignalWidget(_ view: GTKView) -> UnsafeMutablePointer<GtkWidget> {
    UnsafeMutableRawPointer(view.withNativeWidget { $0 }).assumingMemoryBound(to: GtkWidget.self)
}

@MainActor
private func emitWindowCloseRequest(_ window: GTKWindow) -> Bool {
    window.withNativeWidget { pointer in
        let signalID = "close-request".withCString { name in
            g_signal_lookup(name, gtk_window_get_type())
        }
        guard signalID != 0 else { return false }

        var instance = GValue()
        g_value_init_from_instance(&instance, UnsafeMutableRawPointer(pointer))
        var returnValue = GValue()
        guard g_value_init(&returnValue, g_type_from_name("gboolean")) != nil else {
            g_value_unset(&instance)
            return false
        }
        g_signal_emitv(&instance, signalID, 0, &returnValue)
        let stopDefault = g_value_get_boolean(&returnValue) != 0
        g_value_unset(&returnValue)
        g_value_unset(&instance)
        return stopDefault
    }
}

@MainActor
private func emitNotebookCreateWindow(_ notebook: GTKNotebook, page: GTKView) -> OpaquePointer? {
    notebook.withNativeNotebook { notebookPointer in
        ultra_gtk_notebook_test_emit_create_window(
            notebookPointer,
            UnsafeMutableRawPointer(page.withNativeWidget { $0 })
                .assumingMemoryBound(to: GtkWidget.self)
        )
    }
}

@MainActor
private func pageSignalCallbackRetaining(
    _ token: GTKNotebookSignalLifetimeToken,
    onCall: @escaping @MainActor @Sendable (OpaquePointer, UInt32) -> Void = { _, _ in }
) -> @MainActor @Sendable (OpaquePointer, UInt32) -> Void {
    { [token] page, index in
        withExtendedLifetime(token) { onCall(page, index) }
    }
}

private func assumeNotebookSignalMainActor(_ body: @MainActor () -> Void) {
    MainActor.assumeIsolated(body)
}

final class GTKNotebookSignalTests: XCTestCase {
    override func setUp() {
        super.setUp()
        gtk_init()
    }

    private func makeRuntime() -> GTKMainActorRuntime {
        let runtime = GTKMainActorRuntime(bridge: GTKNotebookSignalFakeBridge())
        XCTAssertTrue(runtime.install())
        return runtime
    }

    func testPageObservationsPassBorrowedPageIdentityAndNativeIndex() {
        let runtime = makeRuntime()
        assumeNotebookSignalMainActor {
            let notebook = GTKNotebook()
            let first = GTKButton("first")
            let second = GTKButton("second")
            let added = GTKNotebookSignalPageCapture()
            let removed = GTKNotebookSignalPageCapture()
            let reordered = GTKNotebookSignalPageCapture()
            let switched = GTKNotebookSignalPageCapture()

            let addConnection = GTKNotebookSignalConnection.connectPageAdded(
                to: notebook,
                runtime: runtime
            ) { page, index in
                added.append(page: page, index: index)
            }
            XCTAssertNotNil(addConnection)
            XCTAssertEqual(notebook.appendPage(first), 0)
            XCTAssertEqual(notebook.appendPage(second), 1)
            XCTAssertEqual(added.events.count, 2)
            XCTAssertEqual(added.events[0], GTKNotebookSignalPageEvent(
                page: first.withNativeWidget { $0 },
                index: 0
            ))
            XCTAssertEqual(added.events[1], GTKNotebookSignalPageEvent(
                page: second.withNativeWidget { $0 },
                index: 1
            ))

            let removeConnection = GTKNotebookSignalConnection.connectPageRemoved(
                to: notebook,
                runtime: runtime
            ) { page, index in
                removed.append(page: page, index: index)
            }
            let reorderConnection = GTKNotebookSignalConnection.connectPageReordered(
                to: notebook,
                runtime: runtime
            ) { page, index in
                reordered.append(page: page, index: index)
            }
            let switchConnection = GTKNotebookSignalConnection.connectSwitchPage(
                to: notebook,
                runtime: runtime
            ) { page, index in
                switched.append(page: page, index: index)
            }
            XCTAssertNotNil(removeConnection)
            XCTAssertNotNil(reorderConnection)
            XCTAssertNotNil(switchConnection)

            notebook.currentPageIndex = 1
            notebook.reorderPage(first, to: 1)
            notebook.removePage(at: 0)

            XCTAssertTrue(switched.events.contains(GTKNotebookSignalPageEvent(
                page: second.withNativeWidget { $0 },
                index: 1
            )))
            XCTAssertTrue(switched.events.allSatisfy {
                $0.page == first.withNativeWidget { $0 } || $0.page == second.withNativeWidget { $0 }
            })
            XCTAssertEqual(reordered.events.count, 1)
            XCTAssertEqual(reordered.events[0], GTKNotebookSignalPageEvent(
                page: first.withNativeWidget { $0 },
                index: 1
            ))
            XCTAssertEqual(removed.events.count, 1)
            XCTAssertEqual(removed.events[0], GTKNotebookSignalPageEvent(
                page: second.withNativeWidget { $0 },
                index: 0
            ))

            addConnection?.disconnect()
            removeConnection?.disconnect()
            reorderConnection?.disconnect()
            switchConnection?.disconnect()
            runtime.shutdown()
        }
    }

    func testDisconnectedAndInvalidatedRuntimeSignalsDoNotDeliver() {
        let runtime = makeRuntime()
        assumeNotebookSignalMainActor {
            let notebook = GTKNotebook()
            let capture = GTKNotebookSignalPageCapture()
            let connection = GTKNotebookSignalConnection.connectPageAdded(
                to: notebook,
                runtime: runtime
            ) { page, index in
                capture.append(page: page, index: index)
            }
            XCTAssertNotNil(connection)

            connection?.disconnect()
            connection?.disconnect()
            XCTAssertEqual(notebook.appendPage(GTKButton("disconnected")), 0)
            XCTAssertTrue(capture.events.isEmpty)

            let invalidatedCapture = GTKNotebookSignalPageCapture()
            let invalidatedConnection = GTKNotebookSignalConnection.connectPageAdded(
                to: notebook,
                runtime: runtime
            ) { page, index in
                invalidatedCapture.append(page: page, index: index)
            }
            XCTAssertNotNil(invalidatedConnection)
            runtime.shutdown()
            XCTAssertEqual(notebook.appendPage(GTKButton("runtime-closed")), 1)
            XCTAssertTrue(invalidatedCapture.events.isEmpty)
            invalidatedConnection?.disconnect()
        }
    }

    func testReentrantDisconnectClosesAdmissionAndKeepsCallbackContextAlive() {
        let runtime = makeRuntime()
        assumeNotebookSignalMainActor {
            let notebook = GTKNotebook()
            let slot = GTKNotebookSignalConnectionSlot()
            let weakTokenSlot = GTKNotebookSignalWeakTokenSlot()
            let counter = GTKNotebookSignalFinalizationCounter()
            var token: GTKNotebookSignalLifetimeToken? = GTKNotebookSignalLifetimeToken(counter: counter)
            weakTokenSlot.token = token
            let first = GTKButton("first")
            let nested = GTKButton("nested")
            let capture = GTKNotebookSignalPageCapture()

            slot.connection = GTKNotebookSignalConnection.connectPageAdded(
                to: notebook,
                runtime: runtime,
                callback: pageSignalCallbackRetaining(token!) { page, index in
                capture.append(page: page, index: index)
                slot.connection?.disconnect()
                XCTAssertNotNil(weakTokenSlot.token)
                XCTAssertEqual(notebook.appendPage(nested), 1)
                XCTAssertNotNil(weakTokenSlot.token)
                }
            )
            token = nil
            XCTAssertEqual(notebook.appendPage(first), 0)

            XCTAssertEqual(capture.events.count, 1)
            XCTAssertNil(weakTokenSlot.token)
            XCTAssertEqual(counter.count, 1)
            XCTAssertEqual(notebook.appendPage(GTKButton("after-disconnect")), 2)
            XCTAssertEqual(capture.events.count, 1)
            runtime.shutdown()
        }
    }

    func testEmitterDestructionReleasesCallbackContextExactlyOnce() {
        let runtime = makeRuntime()
        assumeNotebookSignalMainActor {
            var notebook: GTKNotebook? = GTKNotebook()
            let weakNotebookSlot = GTKNotebookSignalWeakNotebookSlot()
            weakNotebookSlot.notebook = notebook
            let counter = GTKNotebookSignalFinalizationCounter()
            var token: GTKNotebookSignalLifetimeToken? = GTKNotebookSignalLifetimeToken(counter: counter)
            let connection = GTKNotebookSignalConnection.connectPageAdded(
                to: notebook!,
                runtime: runtime,
                callback: pageSignalCallbackRetaining(token!)
            )
            XCTAssertNotNil(connection)
            token = nil
            notebook = nil

            XCTAssertNil(weakNotebookSlot.notebook)
            XCTAssertEqual(counter.count, 1)
            connection?.disconnect()
            runtime.shutdown()
        }
    }

    func testCreateWindowReturnsExactDestinationOrNilAndDisconnectedUsesFallback() {
        let runtime = makeRuntime()
        assumeNotebookSignalMainActor {
            let source = GTKNotebook()
            let destination = GTKNotebook()
            let page = GTKButton("detachable")
            let callbackPages = GTKNotebookSignalPageCapture()
            XCTAssertEqual(source.appendPage(page), 0)

            let connection = GTKNotebookSignalConnection.connectCreateWindow(
                to: source,
                runtime: runtime
            ) { pagePointer in
                callbackPages.append(page: pagePointer, index: 0)
                return destination
            }
            XCTAssertNotNil(connection)
            let returnedDestination = emitNotebookCreateWindow(source, page: page)
            XCTAssertEqual(callbackPages.events.first?.page, page.withNativeWidget { $0 })
            XCTAssertEqual(returnedDestination, destination.withNativeNotebook { $0 })
            XCTAssertEqual(source.index(of: page), 0)
            XCTAssertEqual(destination.index(of: page), -1)
            withExtendedLifetime(destination) {}
            connection?.disconnect()

            let nilSource = GTKNotebook()
            let nilPage = GTKButton("nil-fallback")
            let nilCalls = GTKNotebookSignalBooleanCapture()
            XCTAssertEqual(nilSource.appendPage(nilPage), 0)
            let nilConnection = GTKNotebookSignalConnection.connectCreateWindow(
                to: nilSource,
                runtime: runtime
            ) { _ in
                nilCalls.append(true)
                return nil
            }
            XCTAssertNotNil(nilConnection)
            XCTAssertNil(emitNotebookCreateWindow(nilSource, page: nilPage))
            XCTAssertEqual(nilCalls.values, [true])
            XCTAssertEqual(nilSource.index(of: nilPage), 0)
            nilConnection?.disconnect()

            let disconnectedSource = GTKNotebook()
            let disconnectedPage = GTKButton("disconnected-fallback")
            let disconnectedCalls = GTKNotebookSignalBooleanCapture()
            XCTAssertEqual(disconnectedSource.appendPage(disconnectedPage), 0)
            let disconnectedConnection = GTKNotebookSignalConnection.connectCreateWindow(
                to: disconnectedSource,
                runtime: runtime
            ) { _ in
                disconnectedCalls.append(true)
                return nil
            }
            disconnectedConnection?.disconnect()
            XCTAssertNil(emitNotebookCreateWindow(disconnectedSource, page: disconnectedPage))
            XCTAssertTrue(disconnectedCalls.values.isEmpty)
            XCTAssertEqual(disconnectedSource.index(of: disconnectedPage), 0)
            runtime.shutdown()
        }
    }

    func testCloseRequestFalseUsesDefaultTrueStopsItAndReentrantDisconnectKeepsReturn() {
        let runtime = makeRuntime()
        assumeNotebookSignalMainActor {
            let trueWindow = GTKWindow()
            let trueChild = GTKBox()
            trueWindow.setChild(trueChild)
            let trueCalls = GTKNotebookSignalBooleanCapture()
            let trueConnection = GTKNotebookSignalConnection.connectCloseRequest(
                to: trueWindow,
                runtime: runtime
            ) {
                trueCalls.append(true)
                return true
            }
            XCTAssertNotNil(trueConnection)

            XCTAssertTrue(emitWindowCloseRequest(trueWindow))
            XCTAssertEqual(trueCalls.values, [true])
            XCTAssertEqual(gtk_widget_get_parent(notebookSignalWidget(trueChild)), trueWindow.widgetPointer)
            trueConnection?.disconnect()
            trueWindow.destroy()

            let falseWindow = GTKWindow()
            let falseChild = GTKBox()
            falseWindow.setChild(falseChild)
            let falseCalls = GTKNotebookSignalBooleanCapture()
            let falseConnection = GTKNotebookSignalConnection.connectCloseRequest(
                to: falseWindow,
                runtime: runtime
            ) {
                falseCalls.append(false)
                return false
            }
            XCTAssertNotNil(falseConnection)

            XCTAssertFalse(emitWindowCloseRequest(falseWindow))
            XCTAssertEqual(falseCalls.values, [false])
            XCTAssertEqual(gtk_widget_get_parent(notebookSignalWidget(falseChild)), falseWindow.widgetPointer)
            falseConnection?.disconnect()
            falseWindow.destroy()

            let reentrantWindow = GTKWindow()
            let reentrantChild = GTKBox()
            reentrantWindow.setChild(reentrantChild)
            let reentrantSlot = GTKNotebookSignalConnectionSlot()
            let reentrantCalls = GTKNotebookSignalBooleanCapture()
            reentrantSlot.connection = GTKNotebookSignalConnection.connectCloseRequest(
                to: reentrantWindow,
                runtime: runtime
            ) {
                reentrantCalls.append(true)
                reentrantSlot.connection?.disconnect()
                return true
            }
            XCTAssertTrue(emitWindowCloseRequest(reentrantWindow))
            XCTAssertEqual(reentrantCalls.values, [true])
            XCTAssertEqual(gtk_widget_get_parent(notebookSignalWidget(reentrantChild)), reentrantWindow.widgetPointer)
            reentrantWindow.destroy()
            runtime.shutdown()
        }
    }
}
