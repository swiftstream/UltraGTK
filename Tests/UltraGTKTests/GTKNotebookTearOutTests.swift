import UltraCGTK
import UltraGTKBridge
import XCTest
@testable import UltraGTK

private final class GTKNotebookTearOutFakeBridge: GTKMainLoopBridgeControlling, @unchecked Sendable {
    private let lock = NSLock()
    private var active = false
    func install() -> Bool { lock.lock(); active = true; lock.unlock(); return true }
    func beginShutdown() { lock.lock(); active = false; lock.unlock() }
    func isActive() -> Bool { lock.lock(); defer { lock.unlock() }; return active }
    func isProcessEntryThread() -> Bool { true }
}

private final class GTKNotebookTearOutCapture: @unchecked Sendable {
    private let lock = NSLock()
    private var countStorage = 0
    private var pageStorage: OpaquePointer?
    var count: Int { lock.lock(); defer { lock.unlock() }; return countStorage }
    var page: OpaquePointer? { lock.lock(); defer { lock.unlock() }; return pageStorage }
    func record(_ page: OpaquePointer) {
        lock.lock()
        countStorage += 1
        pageStorage = page
        lock.unlock()
    }
}

private final class GTKNotebookTearOutWeakConnection {
    weak var connection: GTKNotebookTearOutConnection?
}

private final class GTKNotebookTearOutPageObserverCapture: @unchecked Sendable {
    private let lock = NSLock()
    private var removedStorage: [OpaquePointer] = []
    private var addedStorage: [OpaquePointer] = []
    var removed: [OpaquePointer] { lock.lock(); defer { lock.unlock() }; return removedStorage }
    var added: [OpaquePointer] { lock.lock(); defer { lock.unlock() }; return addedStorage }
    func recordRemoved(_ page: OpaquePointer) {
        lock.lock(); removedStorage.append(page); lock.unlock()
    }
    func recordAdded(_ page: OpaquePointer) {
        lock.lock(); addedStorage.append(page); lock.unlock()
    }
}

private final class GTKNotebookTearOutFenceCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = 0
    var value: Int { lock.lock(); defer { lock.unlock() }; return storage }
    func increment() { lock.lock(); storage += 1; lock.unlock() }
}

private final class GTKNotebookTearOutFenceLifetime: @unchecked Sendable {
    private let releases: GTKNotebookTearOutFenceCounter
    init(_ releases: GTKNotebookTearOutFenceCounter) { self.releases = releases }
    deinit { releases.increment() }
}

@MainActor
private final class GTKNotebookTearOutLateProbe {
    var calls = 0
    let check: @MainActor () -> Void
    init(check: @escaping @MainActor () -> Void) { self.check = check }
}

private let gtkNotebookTearOutLateProbe: UltraGTKNotebookIdleTestObserver = {
    context, recursed, depth, hasHint, scopeDepth in
    guard let context else { return }
    let probe = Unmanaged<GTKNotebookTearOutLateProbe>
        .fromOpaque(context).takeUnretainedValue()
    MainActor.assumeIsolated {
        probe.calls += 1
        XCTAssertNotEqual(recursed, 0, "nested native marker must actually run")
        XCTAssertEqual(depth, 0, "top-level direct signal, not a GLib source")
        XCTAssertNotEqual(hasHint, 0, "later raw handler still belongs to the same emission")
        XCTAssertEqual(scopeDepth, 0, "typed native scope must already have unwound")
        probe.check()
    }
}

private func assumeTearOutMainActor(_ body: @MainActor () -> Void) {
    MainActor.assumeIsolated(body)
}

@MainActor
private func tearOutIdleIteration() -> Bool {
    g_main_context_iteration(g_main_context_default(), 0) != 0
}

@MainActor
private func runTearOutIdleTurns(until predicate: () -> Bool) {
    for _ in 0..<32 where !predicate() {
        _ = tearOutIdleIteration()
    }
}

final class GTKNotebookTearOutTests: XCTestCase {
    override func setUp() {
        super.setUp()
        gtk_init()
    }

    private func makeRuntime() -> GTKMainActorRuntime {
        let runtime = GTKMainActorRuntime(bridge: GTKNotebookTearOutFakeBridge())
        XCTAssertTrue(runtime.install())
        return runtime
    }

    @MainActor
    private static func fixture(
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable (OpaquePointer) -> GTKNotebook?
    ) -> (GTKWindow, GTKNotebook, GTKButton, GTKNotebookTearOutConnection?) {
        let window = GTKWindow()
        let source = GTKNotebook()
        let page = GTKButton("page")
        window.setChild(source)
        XCTAssertEqual(source.appendPage(page), 0)
        source.setTabDetachable(true, for: page)
        return (window, source, page, GTKNotebookTearOutConnection.connect(
            to: source,
            runtime: runtime,
            callback: callback
        ))
    }

    func testT01RawCreateWindowSignalStillReturnsExactDestination() {
        let runtime = makeRuntime()
        assumeTearOutMainActor {
            let source = GTKNotebook()
            let destination = GTKNotebook()
            let page = GTKButton("raw")
            XCTAssertEqual(source.appendPage(page), 0)
            let calls = GTKNotebookTearOutCapture()
            let raw = GTKNotebookSignalConnection.connectCreateWindow(
                to: source,
                runtime: runtime
            ) { pointer in
                calls.record(pointer)
                return destination
            }
            let returned = source.withNativeNotebook { notebook in
                ultra_gtk_notebook_test_emit_create_window(
                    notebook,
                    UnsafeMutableRawPointer(page.withNativeWidget { $0 })
                        .assumingMemoryBound(to: GtkWidget.self)
                )
            }
            XCTAssertEqual(calls.count, 1)
            XCTAssertEqual(calls.page, page.withNativeWidget { $0 })
            XCTAssertEqual(returned, destination.withNativeNotebook { $0 })
            raw?.disconnect()
            runtime.shutdown()
        }
    }

    func testT02NativeSemanticPathRunsOnceAndSuppressesFallback() {
        let runtime = makeRuntime()
        assumeTearOutMainActor {
            let destination = GTKNotebook()
            let calls = GTKNotebookTearOutCapture()
            let (_, source, page, connection) = Self.fixture(runtime: runtime) { pointer in
                calls.record(pointer)
                return destination
            }
            XCTAssertNotNil(connection)
            XCTAssertTrue(connection!._testBegin(page: page))
            let returned = source.withNativeNotebook { notebook in
                ultra_gtk_notebook_test_emit_create_window(
                    notebook,
                    UnsafeMutableRawPointer(page.withNativeWidget { $0 })
                        .assumingMemoryBound(to: GtkWidget.self)
                )
            }
            XCTAssertEqual(returned, destination.withNativeNotebook { $0 })
            connection?._testLeaveSourceRoot()
            connection?._testCancel(GDK_DRAG_CANCEL_ERROR)
            for _ in 0..<32 {
                _ = tearOutIdleIteration()
            }
            XCTAssertEqual(calls.count, 1)
            XCTAssertEqual(calls.page, page.withNativeWidget { $0 })
            connection?.disconnect()
            runtime.shutdown()
        }
    }

    func testT03ErrorCancelAfterRootLeaveMovesExactPageOnNativeIdle() {
        let runtime = makeRuntime()
        assumeTearOutMainActor {
            let destination = GTKNotebook()
            let calls = GTKNotebookTearOutCapture()
            let (window, source, page, connection) = Self.fixture(runtime: runtime) { pointer in
                calls.record(pointer)
                return destination
            }
            XCTAssertNotNil(connection)
            XCTAssertTrue(connection!._testBegin(page: page))
            connection?._testLeaveSourceRoot()
            connection?._testCancel(GDK_DRAG_CANCEL_ERROR)
            XCTAssertEqual(calls.count, 0, "fallback callback must wait until the native signal stack unwinds")
            runTearOutIdleTurns { calls.count == 1 }
            XCTAssertEqual(calls.count, 1)
            XCTAssertEqual(calls.page, page.withNativeWidget { $0 })
            XCTAssertEqual(source.index(of: page), -1)
            XCTAssertEqual(destination.index(of: page), 0)
            XCTAssertEqual(destination.page(at: 0), page.withNativeWidget { $0 })
            connection?.disconnect()
            window.destroy()
            runtime.shutdown()
        }
    }

    func testT04NoTargetCancelAfterRootLeaveUsesSameFallback() {
        let runtime = makeRuntime()
        assumeTearOutMainActor {
            let destination = GTKNotebook()
            let calls = GTKNotebookTearOutCapture()
            let (_, source, page, connection) = Self.fixture(runtime: runtime) { pointer in
                calls.record(pointer)
                return destination
            }
            XCTAssertTrue(connection!._testBegin(page: page))
            connection?._testLeaveSourceRoot()
            connection?._testCancel(GDK_DRAG_CANCEL_NO_TARGET)
            runTearOutIdleTurns { calls.count == 1 }
            XCTAssertEqual(calls.count, 1)
            XCTAssertEqual(destination.index(of: page), 0)
            XCTAssertEqual(source.index(of: page), -1)
            connection?.disconnect()
            runtime.shutdown()
        }
    }

    func testT05DropPerformedThenErrorIsRejected() {
        let runtime = makeRuntime()
        assumeTearOutMainActor {
            let calls = GTKNotebookTearOutCapture()
            let (_, source, page, connection) = Self.fixture(runtime: runtime) { calls.record($0); return nil }
            XCTAssertTrue(connection!._testBegin(page: page))
            connection?._testLeaveSourceRoot()
            connection?._testDropPerformed()
            connection?._testCancel(GDK_DRAG_CANCEL_ERROR)
            for _ in 0..<4 { _ = tearOutIdleIteration() }
            XCTAssertEqual(calls.count, 0)
            XCTAssertEqual(source.index(of: page), 0)
            connection?.disconnect()
            runtime.shutdown()
        }
    }

    func testT06UserCancellationNeverFallsBack() {
        let runtime = makeRuntime()
        assumeTearOutMainActor {
            let calls = GTKNotebookTearOutCapture()
            let (_, source, page, connection) = Self.fixture(runtime: runtime) { calls.record($0); return nil }
            XCTAssertTrue(connection!._testBegin(page: page))
            connection?._testLeaveSourceRoot()
            connection?._testCancel(GDK_DRAG_CANCEL_USER_CANCELLED)
            for _ in 0..<4 { _ = tearOutIdleIteration() }
            XCTAssertEqual(calls.count, 0)
            XCTAssertEqual(source.index(of: page), 0)
            connection?.disconnect()
            runtime.shutdown()
        }
    }

    func testT07CancelWithoutLeavingRootNeverFallsBack() {
        let runtime = makeRuntime()
        assumeTearOutMainActor {
            let calls = GTKNotebookTearOutCapture()
            let (_, source, page, connection) = Self.fixture(runtime: runtime) { calls.record($0); return nil }
            XCTAssertTrue(connection!._testBegin(page: page))
            connection?._testCancel(GDK_DRAG_CANCEL_ERROR)
            for _ in 0..<4 { _ = tearOutIdleIteration() }
            XCTAssertEqual(calls.count, 0)
            XCTAssertEqual(source.index(of: page), 0)
            connection?.disconnect()
            runtime.shutdown()
        }
    }

    func testT08PageRemovalBeforeIdleInvalidatesFallback() {
        let runtime = makeRuntime()
        assumeTearOutMainActor {
            let destination = GTKNotebook()
            let calls = GTKNotebookTearOutCapture()
            let (_, source, page, connection) = Self.fixture(runtime: runtime) { calls.record($0); return destination }
            XCTAssertTrue(connection!._testBegin(page: page))
            connection?._testLeaveSourceRoot()
            connection?._testCancel(GDK_DRAG_CANCEL_ERROR)
            source.removePage(at: 0)
            for _ in 0..<8 { _ = tearOutIdleIteration() }
            XCTAssertEqual(calls.count, 0)
            XCTAssertEqual(destination.pageCount, 0)
            connection?.disconnect()
            runtime.shutdown()
        }
    }

    func testT09NilDestinationLeavesPageAndDoesNotRetry() {
        let runtime = makeRuntime()
        assumeTearOutMainActor {
            let calls = GTKNotebookTearOutCapture()
            let (_, source, page, connection) = Self.fixture(runtime: runtime) { calls.record($0); return nil }
            XCTAssertTrue(connection!._testBegin(page: page))
            connection?._testLeaveSourceRoot()
            connection?._testCancel(GDK_DRAG_CANCEL_ERROR)
            runTearOutIdleTurns { calls.count == 1 }
            for _ in 0..<4 { _ = tearOutIdleIteration() }
            XCTAssertEqual(calls.count, 1)
            XCTAssertEqual(source.index(of: page), 0)
            connection?.disconnect()
            runtime.shutdown()
        }
    }

    func testT10DisconnectBeforeIdleSuppressesCallback() {
        let runtime = makeRuntime()
        assumeTearOutMainActor {
            let calls = GTKNotebookTearOutCapture()
            let (_, source, page, connection) = Self.fixture(runtime: runtime) { calls.record($0); return nil }
            XCTAssertTrue(connection!._testBegin(page: page))
            connection?._testLeaveSourceRoot()
            connection?._testCancel(GDK_DRAG_CANCEL_ERROR)
            connection?.disconnect()
            for _ in 0..<8 { _ = tearOutIdleIteration() }
            XCTAssertEqual(calls.count, 0)
            XCTAssertEqual(source.index(of: page), 0)
            runtime.shutdown()
        }
    }

    func testT11DuplicateTerminalEventsResolveOnlyOnce() {
        let runtime = makeRuntime()
        assumeTearOutMainActor {
            let destination = GTKNotebook()
            let calls = GTKNotebookTearOutCapture()
            let (_, _, page, connection) = Self.fixture(runtime: runtime) { calls.record($0); return destination }
            XCTAssertTrue(connection!._testBegin(page: page))
            connection?._testLeaveSourceRoot()
            connection?._testCancel(GDK_DRAG_CANCEL_ERROR)
            connection?._testCancel(GDK_DRAG_CANCEL_NO_TARGET)
            connection?._testCancel(GDK_DRAG_CANCEL_ERROR)
            runTearOutIdleTurns { calls.count == 1 }
            for _ in 0..<4 { _ = tearOutIdleIteration() }
            XCTAssertEqual(calls.count, 1)
            XCTAssertEqual(destination.index(of: page), 0)
            connection?.disconnect()
            runtime.shutdown()
        }
    }

    func testT12MovePreservesChildLabelAndTabFlags() {
        let runtime = makeRuntime()
        assumeTearOutMainActor {
            let destination = GTKNotebook()
            let label = GTKLabel("tab")
            let calls = GTKNotebookTearOutCapture()
            let window = GTKWindow()
            let source = GTKNotebook()
            let page = GTKButton("page")
            window.setChild(source)
            XCTAssertEqual(source.insertPage(page, label: label, at: 0), 0)
            source.setTabReorderable(true, for: page)
            source.setTabDetachable(true, for: page)
            let connection = GTKNotebookTearOutConnection.connect(
                to: source,
                runtime: runtime
            ) { pointer in
                calls.record(pointer)
                return destination
            }
            XCTAssertTrue(connection!._testBegin(page: page))
            connection?._testLeaveSourceRoot()
            connection?._testCancel(GDK_DRAG_CANCEL_ERROR)
            runTearOutIdleTurns { calls.count == 1 && destination.pageCount == 1 }
            XCTAssertEqual(source.index(of: page), -1)
            XCTAssertEqual(destination.page(at: 0), page.withNativeWidget { $0 })
            XCTAssertEqual(destination.withNativeNotebook { gtk_notebook_get_tab_label($0, UnsafeMutableRawPointer(page.withNativeWidget { $0 }).assumingMemoryBound(to: GtkWidget.self)) }, UnsafeMutableRawPointer(label.withNativeWidget { $0 }).assumingMemoryBound(to: GtkWidget.self))
            XCTAssertTrue(destination.isTabReorderable(page))
            XCTAssertTrue(destination.isTabDetachable(page))
            XCTAssertEqual(destination.currentPageIndex, 0)
            connection?.disconnect()
            window.destroy()
            runtime.shutdown()
        }
    }

    func testConnectionDeinitDisconnectsNativeObserverAndReleasesContext() {
        let runtime = makeRuntime()
        assumeTearOutMainActor {
            let window = GTKWindow()
            let source = GTKNotebook()
            let page = GTKButton("page")
            let calls = GTKNotebookTearOutCapture()
            window.setChild(source)
            XCTAssertEqual(source.appendPage(page), 0)
            let weakConnection = GTKNotebookTearOutWeakConnection()
            var connection: GTKNotebookTearOutConnection? = GTKNotebookTearOutConnection.connect(
                to: source,
                runtime: runtime
            ) { pointer in
                calls.record(pointer)
                return nil
            }
            weakConnection.connection = connection
            XCTAssertNotNil(connection)
            connection = nil
            XCTAssertNil(weakConnection.connection)

            _ = source.withNativeNotebook { notebook in
                ultra_gtk_notebook_test_emit_create_window(
                    notebook,
                    UnsafeMutableRawPointer(page.withNativeWidget { $0 })
                        .assumingMemoryBound(to: GtkWidget.self)
                )
            }
            XCTAssertEqual(calls.count, 0)
            window.destroy()
            runtime.shutdown()
        }
    }

    func testT13NativeDuplicateEmissionIsClaimedOnceIncludingNilAndNewGenerationWorks() {
        let runtime = makeRuntime()
        assumeTearOutMainActor {
            let source = GTKNotebook()
            let window = GTKWindow()
            window.setChild(source)
            let firstPage = GTKButton("first")
            let secondPage = GTKButton("second")
            XCTAssertEqual(source.appendPage(firstPage), 0)
            XCTAssertEqual(source.appendPage(secondPage), 1)
            source.setTabDetachable(true, for: firstPage)
            source.setTabDetachable(true, for: secondPage)
            let calls = GTKNotebookTearOutCapture()
            let connection = GTKNotebookTearOutConnection.connect(
                to: source,
                runtime: runtime
            ) { calls.record($0); return nil }
            XCTAssertNotNil(connection)

            guard connection != nil else {
                XCTFail("rooted tear-out fixture did not connect")
                window.destroy()
                runtime.shutdown()
                return
            }
            XCTAssertTrue(connection!._testBegin(page: firstPage))
            for _ in 0..<2 {
                let returned = source.withNativeNotebook { notebook in
                    ultra_gtk_notebook_test_emit_create_window(
                        notebook,
                        UnsafeMutablePointer<GtkWidget>(firstPage.withNativeWidget { $0 })
                    )
                }
                XCTAssertNil(returned)
            }
            XCTAssertEqual(calls.count, 1)
            XCTAssertEqual(calls.page, firstPage.withNativeWidget { $0 })
            XCTAssertEqual(source.index(of: firstPage), 0)

            connection?._testLeaveSourceRoot()
            connection?._testCancel(GDK_DRAG_CANCEL_ERROR)
            XCTAssertTrue(connection!._testBegin(page: secondPage))
            _ = source.withNativeNotebook { notebook in
                ultra_gtk_notebook_test_emit_create_window(
                    notebook,
                    UnsafeMutablePointer<GtkWidget>(secondPage.withNativeWidget { $0 })
                )
            }
            XCTAssertEqual(calls.count, 2, "a genuinely new exact drag generation remains usable")
            XCTAssertEqual(calls.page, secondPage.withNativeWidget { $0 })
            connection?.disconnect()
            window.destroy()
            runtime.shutdown()
        }
    }

    func testT14NativeCreateWindowWinsWhileFallbackIdleIsPending() {
        let runtime = makeRuntime()
        assumeTearOutMainActor {
            let calls = GTKNotebookTearOutCapture()
            let (_, source, page, connection) = Self.fixture(runtime: runtime) { calls.record($0); return nil }
            XCTAssertTrue(connection!._testBegin(page: page))
            connection?._testLeaveSourceRoot()
            connection?._testCancel(GDK_DRAG_CANCEL_ERROR)
            XCTAssertEqual(calls.count, 0)

            _ = source.withNativeNotebook { notebook in
                ultra_gtk_notebook_test_emit_create_window(
                    notebook,
                    UnsafeMutablePointer<GtkWidget>(page.withNativeWidget { $0 })
                )
            }
            for _ in 0..<32 { _ = tearOutIdleIteration() }
            XCTAssertEqual(calls.count, 1)
            XCTAssertEqual(calls.page, page.withNativeWidget { $0 })
            XCTAssertEqual(source.index(of: page), 0)
            connection?.disconnect()
            runtime.shutdown()
        }
    }

    func testT15FallbackClaimsBeforeReentrantNativeEmissionAndMovesOnce() {
        let runtime = makeRuntime()
        assumeTearOutMainActor {
            let source = GTKNotebook()
            let window = GTKWindow()
            window.setChild(source)
            let destination = GTKNotebook()
            let page = GTKButton("page")
            XCTAssertEqual(source.appendPage(page), 0)
            source.setTabDetachable(true, for: page)
            let calls = GTKNotebookTearOutCapture()
            let weakConnection = GTKNotebookTearOutWeakConnection()
            let connection = GTKNotebookTearOutConnection.connect(
                to: source,
                runtime: runtime
            ) { pointer in
                calls.record(pointer)
                weakConnection.connection?._testCancel(GDK_DRAG_CANCEL_ERROR)
                let recursiveResult = source.withNativeNotebook { notebook in
                    ultra_gtk_notebook_test_emit_create_window(
                        notebook,
                        UnsafeMutablePointer<GtkWidget>(page.withNativeWidget { $0 })
                    )
                }
                XCTAssertNil(recursiveResult, "the fallback claim rejects recursive native admission")
                return destination
            }
            weakConnection.connection = connection
            guard connection != nil else {
                XCTFail("rooted tear-out fixture did not connect")
                window.destroy()
                runtime.shutdown()
                return
            }
            XCTAssertTrue(connection!._testBegin(page: page))
            connection?._testLeaveSourceRoot()
            connection?._testCancel(GDK_DRAG_CANCEL_ERROR)
            runTearOutIdleTurns { calls.count == 1 }
            for _ in 0..<8 { _ = tearOutIdleIteration() }
            XCTAssertEqual(calls.count, 1)
            XCTAssertEqual(source.index(of: page), -1)
            XCTAssertEqual(destination.pageCount, 1)
            XCTAssertEqual(destination.page(at: 0), page.withNativeWidget { $0 })
            connection?.disconnect()
            window.destroy()
            runtime.shutdown()
        }
    }

    func testT16FallbackClaimRejectsReentrantNativeEmissionWhenCallbackReturnsNil() {
        let runtime = makeRuntime()
        assumeTearOutMainActor {
            let source = GTKNotebook()
            let window = GTKWindow()
            window.setChild(source)
            let page = GTKButton("page")
            XCTAssertEqual(source.appendPage(page), 0)
            source.setTabDetachable(true, for: page)
            let calls = GTKNotebookTearOutCapture()
            let connection = GTKNotebookTearOutConnection.connect(
                to: source,
                runtime: runtime
            ) { pointer in
                calls.record(pointer)
                _ = source.withNativeNotebook { notebook in
                    ultra_gtk_notebook_test_emit_create_window(
                        notebook,
                        UnsafeMutablePointer<GtkWidget>(page.withNativeWidget { $0 })
                    )
                }
                return nil
            }
            guard connection != nil else {
                XCTFail("rooted tear-out fixture did not connect")
                window.destroy()
                runtime.shutdown()
                return
            }
            XCTAssertTrue(connection!._testBegin(page: page))
            connection?._testLeaveSourceRoot()
            connection?._testCancel(GDK_DRAG_CANCEL_ERROR)
            runTearOutIdleTurns { calls.count == 1 }
            for _ in 0..<8 { _ = tearOutIdleIteration() }
            XCTAssertEqual(calls.count, 1)
            XCTAssertEqual(source.index(of: page), 0)
            connection?.disconnect()
            window.destroy()
            runtime.shutdown()
        }
    }

    func testT17SynchronousSourceAndDestinationObserversMayDisconnectDuringMove() {
        // Each observer must independently be the first disconnect. A single
        // combined case would only exercise the source removal's actual teardown.
        for disconnectAtSource in [true, false] {
            let runtime = makeRuntime()
            assumeTearOutMainActor {
                let destination = GTKNotebook()
                let label = GTKLabel("tab")
                let source = GTKNotebook()
                let page = GTKButton("page")
                let window = GTKWindow()
                window.setChild(source)
                XCTAssertEqual(source.insertPage(page, label: label, at: 0), 0)
                source.setTabReorderable(true, for: page)
                source.setTabDetachable(true, for: page)

                let calls = GTKNotebookTearOutCapture()
                let observers = GTKNotebookTearOutPageObserverCapture()
                let weakConnection = GTKNotebookTearOutWeakConnection()
                let sourceObserver = GTKNotebookSignalConnection.connectPageRemoved(
                    to: source,
                    runtime: runtime
                ) { observedPage, _ in
                    observers.recordRemoved(observedPage)
                    if disconnectAtSource { weakConnection.connection?.disconnect() }
                }
                let destinationObserver = GTKNotebookSignalConnection.connectPageAdded(
                    to: destination,
                    runtime: runtime
                ) { observedPage, _ in
                    observers.recordAdded(observedPage)
                    if !disconnectAtSource { weakConnection.connection?.disconnect() }
                }
                XCTAssertNotNil(sourceObserver)
                XCTAssertNotNil(destinationObserver)
                let connection = GTKNotebookTearOutConnection.connect(
                    to: source,
                    runtime: runtime
                ) { calls.record($0); return destination }
                weakConnection.connection = connection
                guard connection != nil else {
                    XCTFail("rooted tear-out fixture did not connect")
                    sourceObserver?.disconnect()
                    destinationObserver?.disconnect()
                    window.destroy()
                    runtime.shutdown()
                    return
                }

                XCTAssertTrue(connection!._testBegin(page: page))
                connection?._testLeaveSourceRoot()
                connection?._testCancel(GDK_DRAG_CANCEL_ERROR)
                runTearOutIdleTurns { destination.pageCount == 1 }

                XCTAssertEqual(calls.count, 1)
                XCTAssertEqual(calls.page, page.withNativeWidget { $0 })
                XCTAssertEqual(observers.removed, [page.withNativeWidget { $0 }])
                XCTAssertEqual(observers.added, [page.withNativeWidget { $0 }])
                XCTAssertEqual(source.index(of: page), -1)
                XCTAssertEqual(destination.pageCount, 1)
                XCTAssertEqual(destination.page(at: 0), page.withNativeWidget { $0 })
                XCTAssertEqual(
                    destination.withNativeNotebook {
                        gtk_notebook_get_tab_label(
                            $0,
                            UnsafeMutablePointer<GtkWidget>(page.withNativeWidget { $0 })
                        )
                    },
                    UnsafeMutablePointer<GtkWidget>(label.withNativeWidget { $0 })
                )
                XCTAssertTrue(destination.isTabReorderable(page))
                XCTAssertTrue(destination.isTabDetachable(page))
                XCTAssertEqual(destination.currentPageIndex, 0)
                connection?.disconnect()
                _ = source.withNativeNotebook { notebook in
                    ultra_gtk_notebook_test_emit_create_window(
                        notebook,
                        UnsafeMutablePointer<GtkWidget>(page.withNativeWidget { $0 })
                    )
                }
                XCTAssertEqual(calls.count, 1, "disconnect closes future semantic callback admission")
                sourceObserver?.disconnect()
                destinationObserver?.disconnect()
                window.destroy()
                runtime.shutdown()
            }
        }
    }

    func testT18FallbackCallbackDisconnectBeforeMoveLeavesSourceUntouched() {
        let runtime = makeRuntime()
        assumeTearOutMainActor {
            let source = GTKNotebook()
            let window = GTKWindow()
            window.setChild(source)
            let destination = GTKNotebook()
            let page = GTKButton("page")
            XCTAssertEqual(source.appendPage(page), 0)
            source.setTabDetachable(true, for: page)
            let calls = GTKNotebookTearOutCapture()
            let weakConnection = GTKNotebookTearOutWeakConnection()
            let connection = GTKNotebookTearOutConnection.connect(
                to: source,
                runtime: runtime
            ) { pointer in
                calls.record(pointer)
                weakConnection.connection?.disconnect()
                return destination
            }
            weakConnection.connection = connection
            guard connection != nil else {
                XCTFail("rooted tear-out fixture did not connect")
                window.destroy()
                runtime.shutdown()
                return
            }
            XCTAssertTrue(connection!._testBegin(page: page))
            connection?._testLeaveSourceRoot()
            connection?._testCancel(GDK_DRAG_CANCEL_ERROR)
            for _ in 0..<32 { _ = tearOutIdleIteration() }
            XCTAssertEqual(calls.count, 1)
            XCTAssertEqual(source.index(of: page), 0)
            XCTAssertEqual(destination.pageCount, 0)
            connection?.disconnect()
            window.destroy()
            runtime.shutdown()
        }
    }

    func testT19CallbackPageRemovalAndReinsertionInvalidatesClaim() {
        let runtime = makeRuntime()
        assumeTearOutMainActor {
            let window = GTKWindow()
            let source = GTKNotebook()
            let destination = GTKNotebook()
            let page = GTKButton("page")
            window.setChild(source)
            XCTAssertEqual(source.appendPage(page), 0)
            source.setTabDetachable(true, for: page)
            let calls = GTKNotebookTearOutCapture()
            let connection = GTKNotebookTearOutConnection.connect(to: source, runtime: runtime) { pointer in
                calls.record(pointer)
                source.removePage(at: 0)
                XCTAssertEqual(source.appendPage(page), 0)
                source.setTabDetachable(true, for: page)
                return destination
            }
            defer {
                connection?.disconnect()
                window.destroy()
                runtime.shutdown()
            }
            guard let connection else { XCTFail("rooted fixture did not connect"); return }
            XCTAssertTrue(connection._testBegin(page: page))
            connection._testLeaveSourceRoot()
            connection._testCancel(GDK_DRAG_CANCEL_ERROR)
            for _ in 0..<32 { _ = tearOutIdleIteration() }
            XCTAssertEqual(calls.count, 1)
            XCTAssertEqual(source.index(of: page), 0)
            XCTAssertEqual(destination.pageCount, 0)
        }
    }

    func testT20StaleNativeWonIdleCannotConsumeSuccessorFallback() {
        let runtime = makeRuntime()
        assumeTearOutMainActor {
            let window = GTKWindow()
            let source = GTKNotebook()
            let destination = GTKNotebook()
            let first = GTKButton("first")
            let second = GTKButton("second")
            window.setChild(source)
            XCTAssertEqual(source.appendPage(first), 0)
            XCTAssertEqual(source.appendPage(second), 1)
            source.setTabDetachable(true, for: first)
            source.setTabDetachable(true, for: second)
            let calls = GTKNotebookTearOutCapture()
            let connection = GTKNotebookTearOutConnection.connect(to: source, runtime: runtime) { pointer in
                calls.record(pointer)
                let secondPointer = second.withNativeWidget { $0 }
                return pointer == secondPointer ? destination : nil
            }
            defer {
                connection?.disconnect()
                window.destroy()
                runtime.shutdown()
            }
            guard let connection else { XCTFail("rooted fixture did not connect"); return }
            XCTAssertTrue(connection._testBegin(page: first))
            connection._testLeaveSourceRoot()
            connection._testCancel(GDK_DRAG_CANCEL_ERROR)
            _ = source.withNativeNotebook { notebook in
                ultra_gtk_notebook_test_emit_create_window(
                    notebook, UnsafeMutablePointer<GtkWidget>(first.withNativeWidget { $0 })
                )
            }
            XCTAssertEqual(calls.count, 1)
            // No idle has been dispatched yet. This is a genuinely new drag.
            XCTAssertTrue(connection._testBegin(page: second))
            connection._testLeaveSourceRoot()
            connection._testCancel(GDK_DRAG_CANCEL_ERROR)
            for _ in 0..<32 { _ = tearOutIdleIteration() }
            XCTAssertEqual(calls.count, 2)
            XCTAssertEqual(calls.page, second.withNativeWidget { $0 })
            XCTAssertEqual(source.index(of: first), 0)
            XCTAssertEqual(source.index(of: second), -1)
            XCTAssertEqual(destination.page(at: 0), second.withNativeWidget { $0 })
        }
    }

    func testT21ReentrantTerminalInvalidatesClaimWithoutReopeningNativeAdmission() {
        let runtime = makeRuntime()
        assumeTearOutMainActor {
            let window = GTKWindow()
            let source = GTKNotebook()
            let destination = GTKNotebook()
            let page = GTKButton("page")
            window.setChild(source)
            XCTAssertEqual(source.appendPage(page), 0)
            source.setTabDetachable(true, for: page)
            let calls = GTKNotebookTearOutCapture()
            let weakConnection = GTKNotebookTearOutWeakConnection()
            let connection = GTKNotebookTearOutConnection.connect(to: source, runtime: runtime) { pointer in
                calls.record(pointer)
                weakConnection.connection?._testDndFinished()
                let returned = source.withNativeNotebook { notebook in
                    ultra_gtk_notebook_test_emit_create_window(
                        notebook, UnsafeMutablePointer<GtkWidget>(page.withNativeWidget { $0 })
                    )
                }
                XCTAssertNil(returned)
                return destination
            }
            weakConnection.connection = connection
            defer {
                connection?.disconnect()
                window.destroy()
                runtime.shutdown()
            }
            guard let connection else { XCTFail("rooted fixture did not connect"); return }
            XCTAssertTrue(connection._testBegin(page: page))
            connection._testLeaveSourceRoot()
            connection._testCancel(GDK_DRAG_CANCEL_ERROR)
            for _ in 0..<32 { _ = tearOutIdleIteration() }
            XCTAssertEqual(calls.count, 1)
            XCTAssertEqual(source.index(of: page), 0)
            XCTAssertEqual(destination.pageCount, 0)
        }
    }

    func testT22SemanticNativeIdleWaitsForCallbackAndLaterRawHandler() {
        let runtime = makeRuntime()
        assumeTearOutMainActor {
            let runs = GTKNotebookTearOutFenceCounter()
            let releases = GTKNotebookTearOutFenceCounter()
            let requests = GTKNotebookTearOutCapture()
            let (window, source, page, connection) = Self.fixture(runtime: runtime) { pointer in
                requests.record(pointer)
                XCTAssertEqual(ultra_gtk_native_idle_test_main_depth(), 0)
                XCTAssertGreaterThan(ultra_gtk_native_idle_test_scope_depth(), 0)
                let token = GTKNotebookTearOutFenceLifetime(releases)
                let idle = runtime.scheduleNativeIdle { [token] in
                    runs.increment()
                    withExtendedLifetime(token) {}
                }
                XCTAssertNotNil(idle)
                let before = ultra_gtk_native_idle_test_typed_nested_marker_dispatch_count()
                ultra_gtk_native_idle_test_schedule_typed_nested_marker()
                for _ in 0..<32 { _ = tearOutIdleIteration() }
                XCTAssertGreaterThan(
                    ultra_gtk_native_idle_test_typed_nested_marker_dispatch_count(), before
                )
                XCTAssertEqual(runs.value, 0)
                XCTAssertEqual(releases.value, 0)
                return nil // Allow the later ordinary raw handler to execute.
            }
            defer {
                connection?.disconnect()
                window.destroy()
                runtime.shutdown()
            }
            guard let connection else { XCTFail("rooted fixture did not connect"); return }
            XCTAssertTrue(connection._testBegin(page: page))
            let probe = GTKNotebookTearOutLateProbe {
                XCTAssertEqual(requests.count, 1)
                XCTAssertEqual(runs.value, 0)
                XCTAssertEqual(releases.value, 0)
            }
            let rawContext = Unmanaged.passRetained(probe).toOpaque()
            let handler = source.withNativeNotebook {
                ultra_gtk_notebook_tear_out_test_connect_late_create_window(
                    $0, gtkNotebookTearOutLateProbe, rawContext
                )
            }
            defer {
                if handler != 0 {
                    source.withNativeNotebook {
                        g_signal_handler_disconnect(UnsafeMutableRawPointer($0), handler)
                    }
                }
                Unmanaged<GTKNotebookTearOutLateProbe>.fromOpaque(rawContext).release()
            }
            XCTAssertNotEqual(handler, 0)
            let returned = source.withNativeNotebook {
                ultra_gtk_notebook_test_emit_create_window(
                    $0, UnsafeMutablePointer<GtkWidget>(page.withNativeWidget { $0 })
                )
            }
            XCTAssertNil(returned)
            XCTAssertEqual(requests.count, 1)
            XCTAssertEqual(probe.calls, 1)
            XCTAssertEqual(runs.value, 0)
            XCTAssertEqual(releases.value, 0)
            XCTAssertEqual(ultra_gtk_native_idle_test_scope_depth(), 0)
            runTearOutIdleTurns { runs.value == 1 && releases.value == 1 }
            XCTAssertEqual(runs.value, 1)
            XCTAssertEqual(releases.value, 1)
            for _ in 0..<4 { _ = tearOutIdleIteration() }
            XCTAssertEqual(runs.value, 1)
            XCTAssertEqual(releases.value, 1)
            XCTAssertEqual(source.index(of: page), 0)
        }
    }

    func testT23CancelToIdleWaitsForSynchronousSignalTail() {
        let runtime = makeRuntime()
        assumeTearOutMainActor {
            let destination = GTKNotebook()
            let calls = GTKNotebookTearOutCapture()
            let (window, source, page, connection) = Self.fixture(runtime: runtime) { pointer in
                calls.record(pointer)
                return destination
            }
            defer {
                connection?.disconnect()
                window.destroy()
                runtime.shutdown()
            }
            guard let connection else { XCTFail("rooted fixture did not connect"); return }
            XCTAssertTrue(connection._testBegin(page: page))
            connection._testLeaveSourceRoot()
            // Drain prior unrelated sources before sampling native idle lifetime.
            for _ in 0..<32 { _ = tearOutIdleIteration() }
            let destroyedBefore = ultra_gtk_native_idle_test_callback_data_destroy_count()
            let probe = GTKNotebookTearOutLateProbe {
                XCTAssertEqual(calls.count, 0)
                XCTAssertEqual(source.index(of: page), 0)
                XCTAssertEqual(destination.pageCount, 0)
                XCTAssertEqual(
                    ultra_gtk_native_idle_test_callback_data_destroy_count(), destroyedBefore
                )
            }
            let rawContext = Unmanaged.passRetained(probe).toOpaque()
            defer { Unmanaged<GTKNotebookTearOutLateProbe>.fromOpaque(rawContext).release() }
            XCTAssertTrue(connection._testCancelInSignal(
                GDK_DRAG_CANCEL_ERROR, observer: gtkNotebookTearOutLateProbe, context: rawContext
            ))
            XCTAssertEqual(probe.calls, 1)
            XCTAssertEqual(calls.count, 0)
            XCTAssertEqual(source.index(of: page), 0)
            XCTAssertEqual(destination.pageCount, 0)
            XCTAssertEqual(ultra_gtk_native_idle_test_scope_depth(), 0)
            XCTAssertEqual(
                ultra_gtk_native_idle_test_callback_data_destroy_count(), destroyedBefore
            )
            runTearOutIdleTurns { calls.count == 1 && destination.pageCount == 1 }
            XCTAssertEqual(calls.count, 1)
            XCTAssertEqual(calls.page, page.withNativeWidget { $0 })
            XCTAssertEqual(source.index(of: page), -1)
            XCTAssertEqual(destination.page(at: 0), page.withNativeWidget { $0 })
            for _ in 0..<4 { _ = tearOutIdleIteration() }
            XCTAssertEqual(calls.count, 1)
            XCTAssertEqual(
                ultra_gtk_native_idle_test_callback_data_destroy_count(), destroyedBefore + 1
            )
        }
    }
}
