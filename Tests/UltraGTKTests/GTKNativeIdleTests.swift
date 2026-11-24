import Foundation
import Glibc
import UltraCGTK
import UltraGTKBridge
import XCTest
@testable import UltraGTK

@_silgen_name("ultra_gtk_native_idle_test_fail_next_attach")
private func _ultraGTKNativeIdleFailNextAttach()

@_silgen_name("ultra_gtk_native_idle_test_scope_depth")
private func _ultraGTKNativeIdleTestScopeDepth() -> UInt32

@_silgen_name("ultra_gtk_native_idle_test_reset_dispatch_veto_count")
private func _ultraGTKNativeIdleTestResetDispatchVetoCount()

@_silgen_name("ultra_gtk_native_idle_test_dispatch_veto_count")
private func _ultraGTKNativeIdleTestDispatchVetoCount() -> UInt32

@_silgen_name("ultra_gtk_native_idle_test_reset_source_lifetime_counts")
private func _ultraGTKNativeIdleTestResetSourceLifetimeCounts()

@_silgen_name("ultra_gtk_native_idle_test_callback_data_destroy_count")
private func _ultraGTKNativeIdleTestCallbackDataDestroyCount() -> UInt32

@_silgen_name("ultra_gtk_native_idle_test_source_finalization_count")
private func _ultraGTKNativeIdleTestSourceFinalizationCount() -> UInt32

@_silgen_name("ultra_gtk_native_idle_test_reset_recursion_markers")
private func _ultraGTKNativeIdleTestResetRecursionMarkers()

@_silgen_name("ultra_gtk_native_idle_test_typed_nested_marker_dispatch_count")
private func _ultraGTKNativeIdleTestTypedNestedMarkerDispatchCount() -> UInt32

@_silgen_name("ultra_gtk_native_idle_test_raw_nested_marker_dispatch_count")
private func _ultraGTKNativeIdleTestRawNestedMarkerDispatchCount() -> UInt32

@_silgen_name("ultra_gtk_native_idle_test_idle_peer_dispatch_count")
private func _ultraGTKNativeIdleTestIdlePeerDispatchCount() -> UInt32

@_silgen_name("ultra_gtk_native_idle_test_main_depth")
private func _ultraGTKNativeIdleTestMainDepth() -> Int32

@_silgen_name("ultra_gtk_native_idle_test_schedule_typed_nested_marker")
private func _ultraGTKNativeIdleTestScheduleTypedNestedMarker()

@_silgen_name("ultra_gtk_native_idle_test_schedule_idle_peer")
private func _ultraGTKNativeIdleTestScheduleIdlePeer()

@_silgen_name("ultra_gtk_native_idle_test_add_scope_enter_source")
private func _ultraGTKNativeIdleTestAddScopeEnterSource() -> UInt32

@_silgen_name("ultra_gtk_native_idle_test_add_scope_leave_source")
private func _ultraGTKNativeIdleTestAddScopeLeaveSource() -> UInt32

private typealias GTKNotebookIdleTestObserver = @convention(c) (
    UnsafeMutableRawPointer?, Int32, Int32, Int32, UInt32
) -> Void

@_silgen_name("ultra_gtk_notebook_test_connect_late_page_added")
private func _ultraGTKNotebookConnectLatePageAdded(
    _ notebook: OpaquePointer,
    _ observer: GTKNotebookIdleTestObserver,
    _ context: UnsafeMutableRawPointer?
) -> UInt

@_silgen_name("ultra_gtk_notebook_test_emit_page_added")
private func _ultraGTKNotebookEmitPageAdded(
    _ notebook: OpaquePointer,
    _ page: UnsafeMutablePointer<GtkWidget>,
    _ pageNumber: UInt32
)

@_silgen_name("ultra_gtk_notebook_test_schedule_page_added_source")
private func _ultraGTKNotebookSchedulePageAddedSource(
    _ notebook: OpaquePointer,
    _ page: UnsafeMutablePointer<GtkWidget>,
    _ pageNumber: UInt32
) -> UInt32

@_silgen_name("ultra_gtk_notebook_test_emit_page_added_scoped_tail_iteration")
private func _ultraGTKNotebookEmitPageAddedScopedTailIteration(
    _ notebook: OpaquePointer,
    _ page: UnsafeMutablePointer<GtkWidget>,
    _ pageNumber: UInt32,
    _ observer: GTKNotebookIdleTestObserver,
    _ context: UnsafeMutableRawPointer?
)

private final class GTKNativeIdleFakeBridge: GTKMainLoopBridgeControlling, @unchecked Sendable {
    private let lock = NSLock()
    private let processEntryThread = pthread_self()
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

    func isProcessEntryThread() -> Bool {
        pthread_equal(processEntryThread, pthread_self()) != 0
    }
}

private final class GTKNativeIdleCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = 0

    var value: Int {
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
private final class GTKNativeIdleLifetimeToken {
    private let counter: GTKNativeIdleCounter

    init(counter: GTKNativeIdleCounter) {
        self.counter = counter
    }

    deinit { counter.increment() }
}

@MainActor
private final class GTKNativeIdleWeakTokenSlot {
    weak var token: GTKNativeIdleLifetimeToken?
}

@MainActor
private final class GTKNativeIdleSignalConnectionSlot {
    var connection: GTKNotebookSignalConnection?
}

@MainActor
private final class GTKNativeIdleWeakNotebookSlot {
    weak var notebook: GTKNotebook?
}

@MainActor
private func retainingIdleToken(
    _ token: GTKNativeIdleLifetimeToken,
    onRun: @escaping @MainActor @Sendable () -> Void = {}
) -> @MainActor @Sendable () -> Void {
    { [token] in withExtendedLifetime(token, onRun) }
}

private final class GTKNativeIdleRawObservation: @unchecked Sendable {
    private let lock = NSLock()
    var nestedStateProbe: (() -> (callback: Int, contextDestroy: Int, bodyRelease: Int))?
    private var storage: (
        recursed: Bool,
        depth: Int32,
        hint: Bool,
        scope: UInt32,
        nestedState: (callback: Int, contextDestroy: Int, bodyRelease: Int)?
    )?

    var value: (
        recursed: Bool,
        depth: Int32,
        hint: Bool,
        scope: UInt32,
        nestedState: (callback: Int, contextDestroy: Int, bodyRelease: Int)?
    )? {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func record(recursed: Bool, depth: Int32, hint: Bool, scope: UInt32) {
        lock.lock()
        storage = (recursed, depth, hint, scope, nestedStateProbe?())
        lock.unlock()
    }
}

private let gtkNativeIdleRawObserver: GTKNotebookIdleTestObserver = {
    context, recursed, depth, hasHint, scopeDepth in
    guard let context else { return }
    Unmanaged<GTKNativeIdleRawObservation>
        .fromOpaque(context)
        .takeUnretainedValue()
        .record(
            recursed: recursed != 0,
            depth: depth,
            hint: hasHint != 0,
            scope: scopeDepth
        )
}

private func assumeNativeIdleMainActor(_ body: @MainActor () -> Void) {
    MainActor.assumeIsolated(body)
}

@MainActor
private func nativeIdleIteration() -> Bool {
    g_main_context_iteration(g_main_context_default(), 0) != 0
}

final class GTKNativeIdleTests: XCTestCase {
    override func setUp() {
        super.setUp()
        gtk_init()
    }

    private func makeRuntime() -> GTKMainActorRuntime {
        let runtime = GTKMainActorRuntime(bridge: GTKNativeIdleFakeBridge())
        XCTAssertTrue(runtime.install())
        return runtime
    }

    func testIdleWaitsForTypedStackAndLaterRawHandlerThenMakesProgress() {
        let runtime = makeRuntime()
        assumeNativeIdleMainActor {
            let firstNotebook = GTKNotebook()
            let secondNotebook = GTKNotebook()
            let firstPage = GTKButton("first")
            let secondPage = GTKButton("second")
            let callbackCount = GTKNativeIdleCounter()
            let nestedIterationMarker = GTKNativeIdleCounter()
            let observation = GTKNativeIdleRawObservation()
            var idle: GTKNativeIdle?
            let firstConnectionSlot = GTKNativeIdleSignalConnectionSlot()
            let secondConnectionSlot = GTKNativeIdleSignalConnectionSlot()

            firstConnectionSlot.connection = GTKNotebookSignalConnection.connectPageAdded(
                to: firstNotebook,
                runtime: runtime
            ) { _, _ in
                idle = runtime.scheduleNativeIdle {
                    XCTAssertTrue(runtime.isProcessEntryThread)
                    XCTAssertTrue(Thread.isMainThread)
                    callbackCount.increment()
                }
                XCTAssertNotNil(idle)
                firstConnectionSlot.connection?.disconnect()
                _ = nativeIdleIteration()
                nestedIterationMarker.increment()
                XCTAssertEqual(callbackCount.value, 0)

            }
            secondConnectionSlot.connection = GTKNotebookSignalConnection.connectPageAdded(
                to: secondNotebook,
                runtime: runtime
            ) { _, _ in secondConnectionSlot.connection?.disconnect() }
            XCTAssertNotNil(firstConnectionSlot.connection)
            XCTAssertNotNil(secondConnectionSlot.connection)

            let retainedFirstObservation = Unmanaged.passRetained(observation).toOpaque()
            let firstLateHandler = firstNotebook.withNativeNotebook {
                _ultraGTKNotebookConnectLatePageAdded($0, gtkNativeIdleRawObserver, retainedFirstObservation)
            }
            let secondObservation = GTKNativeIdleRawObservation()
            let retainedSecondObservation = Unmanaged.passRetained(secondObservation).toOpaque()
            let secondLateHandler = secondNotebook.withNativeNotebook {
                _ultraGTKNotebookConnectLatePageAdded($0, gtkNativeIdleRawObserver, retainedSecondObservation)
            }
            XCTAssertNotEqual(firstLateHandler, 0)
            XCTAssertNotEqual(secondLateHandler, 0)

            _ultraGTKNotebookEmitPageAdded(
                firstNotebook.withNativeNotebook { $0 },
                UnsafeMutableRawPointer(firstPage.withNativeWidget { $0 })
                    .assumingMemoryBound(to: GtkWidget.self),
                0
            )

            XCTAssertEqual(nestedIterationMarker.value, 1)
            XCTAssertEqual(callbackCount.value, 0)
            let raw = observation.value
            XCTAssertNotNil(raw)
            XCTAssertTrue(raw?.recursed == true)
            XCTAssertEqual(raw?.depth, 0)
            XCTAssertTrue(raw?.hint == true)
            XCTAssertEqual(raw?.scope, 0)

            _ultraGTKNotebookEmitPageAdded(
                secondNotebook.withNativeNotebook { $0 },
                UnsafeMutableRawPointer(secondPage.withNativeWidget { $0 })
                    .assumingMemoryBound(to: GtkWidget.self),
                0
            )
            let secondRaw = secondObservation.value
            XCTAssertNotNil(secondRaw)
            XCTAssertTrue(secondRaw?.recursed == true)
            XCTAssertEqual(secondRaw?.depth, 0)
            XCTAssertTrue(secondRaw?.hint == true)
            XCTAssertEqual(secondRaw?.scope, 0)
            XCTAssertEqual(callbackCount.value, 0)
            idle = nil // Runtime ownership keeps the pending operation alive.

            var delivered = false
            for _ in 0..<32 where !delivered {
                _ = nativeIdleIteration()
                delivered = callbackCount.value == 1
            }
            XCTAssertTrue(delivered, "the pending idle must make progress within bounded context turns")
            XCTAssertEqual(callbackCount.value, 1)
            _ = nativeIdleIteration()
            XCTAssertEqual(callbackCount.value, 1)

            g_signal_handler_disconnect(
                UnsafeMutableRawPointer(secondNotebook.withNativeNotebook { $0 }),
                secondLateHandler
            )
            g_signal_handler_disconnect(
                UnsafeMutableRawPointer(firstNotebook.withNativeNotebook { $0 }),
                firstLateHandler
            )
            Unmanaged<GTKNativeIdleRawObservation>.fromOpaque(retainedFirstObservation).release()
            Unmanaged<GTKNativeIdleRawObservation>.fromOpaque(retainedSecondObservation).release()
            firstConnectionSlot.connection = nil
            secondConnectionSlot.connection = nil
            runtime.shutdown()
        }
    }

    func testIdleWaitsForTypedAndLaterRawRecursionFromGLibSignalSource() {
        let runtime = makeRuntime()
        assumeNativeIdleMainActor {
            let notebook = GTKNotebook()
            let page = GTKButton("source-emitted")
            let callbackCount = GTKNativeIdleCounter()
            let bodyReleaseCount = GTKNativeIdleCounter()
            let bodyWeakToken = GTKNativeIdleWeakTokenSlot()
            var bodyToken: GTKNativeIdleLifetimeToken? =
                GTKNativeIdleLifetimeToken(counter: bodyReleaseCount)
            bodyWeakToken.token = bodyToken
            var typedDepth: Int32?
            let rawObservation = GTKNativeIdleRawObservation()
            rawObservation.nestedStateProbe = {
                (
                    callbackCount.value,
                    Int(_ultraGTKNativeIdleTestCallbackDataDestroyCount()),
                    bodyReleaseCount.value
                )
            }
            let retainedObservation = Unmanaged.passRetained(rawObservation).toOpaque()
            var idle: GTKNativeIdle?
            _ultraGTKNativeIdleTestResetRecursionMarkers()
            _ultraGTKNativeIdleTestResetSourceLifetimeCounts()
            let connection = GTKNotebookSignalConnection.connectPageAdded(
                to: notebook,
                runtime: runtime
            ) { _, _ in
                idle = runtime.scheduleNativeIdle(
                    retainingIdleToken(bodyToken!) { callbackCount.increment() }
                )
                bodyToken = nil
                XCTAssertNotNil(idle)
                typedDepth = _ultraGTKNativeIdleTestMainDepth()
                _ultraGTKNativeIdleTestScheduleTypedNestedMarker()
                for _ in 0..<32 where _ultraGTKNativeIdleTestTypedNestedMarkerDispatchCount() == 0 {
                    _ = nativeIdleIteration()
                }
                XCTAssertEqual(_ultraGTKNativeIdleTestTypedNestedMarkerDispatchCount(), 1)
                XCTAssertEqual(callbackCount.value, 0)
                XCTAssertEqual(_ultraGTKNativeIdleTestCallbackDataDestroyCount(), 0)
                XCTAssertEqual(bodyReleaseCount.value, 0)
            }
            XCTAssertNotNil(connection)
            let lateHandler = notebook.withNativeNotebook {
                _ultraGTKNotebookConnectLatePageAdded(
                    $0,
                    gtkNativeIdleRawObserver,
                    retainedObservation
                )
            }
            XCTAssertNotEqual(lateHandler, 0)

            let sourceID = _ultraGTKNotebookSchedulePageAddedSource(
                notebook.withNativeNotebook { $0 },
                UnsafeMutableRawPointer(page.withNativeWidget { $0 })
                    .assumingMemoryBound(to: GtkWidget.self),
                0
            )
            XCTAssertNotEqual(sourceID, 0)
            _ = nativeIdleIteration()

            XCTAssertEqual(typedDepth, 1)
            XCTAssertEqual(_ultraGTKNativeIdleTestTypedNestedMarkerDispatchCount(), 1)
            XCTAssertEqual(callbackCount.value, 0)
            let raw = rawObservation.value
            XCTAssertNotNil(raw)
            XCTAssertTrue(raw?.recursed == true)
            XCTAssertEqual(raw?.depth, 1)
            XCTAssertTrue(raw?.hint == true)
            XCTAssertEqual(raw?.scope, 0)
            XCTAssertEqual(_ultraGTKNativeIdleTestRawNestedMarkerDispatchCount(), 1)
            XCTAssertEqual(raw?.nestedState?.callback, 0)
            XCTAssertEqual(raw?.nestedState?.contextDestroy, 0)
            XCTAssertEqual(raw?.nestedState?.bodyRelease, 0)
            XCTAssertEqual(_ultraGTKNativeIdleTestIdlePeerDispatchCount(), 0)
            XCTAssertEqual(_ultraGTKNativeIdleTestCallbackDataDestroyCount(), 0)
            XCTAssertEqual(bodyReleaseCount.value, 0)

            _ultraGTKNativeIdleTestScheduleIdlePeer()
            var idlePeerDispatched = false
            for _ in 0..<32 where !idlePeerDispatched {
                _ = nativeIdleIteration()
                idlePeerDispatched = _ultraGTKNativeIdleTestIdlePeerDispatchCount() == 1
                if idlePeerDispatched {
                    XCTAssertEqual(callbackCount.value, 1)
                    XCTAssertEqual(_ultraGTKNativeIdleTestCallbackDataDestroyCount(), 1)
                    XCTAssertEqual(bodyReleaseCount.value, 1)
                    XCTAssertNil(bodyWeakToken.token)
                } else {
                    XCTAssertEqual(callbackCount.value, 0)
                    XCTAssertEqual(_ultraGTKNativeIdleTestCallbackDataDestroyCount(), 0)
                    XCTAssertEqual(bodyReleaseCount.value, 0)
                }
            }
            XCTAssertTrue(idlePeerDispatched, "the idle peer must dispatch within bounded context turns")
            XCTAssertEqual(_ultraGTKNativeIdleTestIdlePeerDispatchCount(), 1)
            XCTAssertEqual(callbackCount.value, 1)
            XCTAssertEqual(_ultraGTKNativeIdleTestCallbackDataDestroyCount(), 1)
            XCTAssertEqual(bodyReleaseCount.value, 1)
            XCTAssertNil(bodyWeakToken.token)

            _ = nativeIdleIteration()
            XCTAssertEqual(callbackCount.value, 1)
            XCTAssertEqual(_ultraGTKNativeIdleTestIdlePeerDispatchCount(), 1)
            XCTAssertEqual(_ultraGTKNativeIdleTestCallbackDataDestroyCount(), 1)
            XCTAssertEqual(bodyReleaseCount.value, 1)

            g_signal_handler_disconnect(
                UnsafeMutableRawPointer(notebook.withNativeNotebook { $0 }),
                lateHandler
            )
            Unmanaged<GTKNativeIdleRawObservation>.fromOpaque(retainedObservation).release()
            connection?.disconnect()
            idle = nil
            runtime.shutdown()
        }
    }

    func testScopedMutationTailBlocksAfterSignalHintClears() {
        let runtime = makeRuntime()
        assumeNativeIdleMainActor {
            let notebook = GTKNotebook()
            let page = GTKButton("tail")
            let callbackCount = GTKNativeIdleCounter()
            let observation = GTKNativeIdleRawObservation()
            let retainedObservation = Unmanaged.passRetained(observation).toOpaque()
            let connection = GTKNotebookSignalConnection.connectPageAdded(
                to: notebook,
                runtime: runtime
            ) { _, _ in
                XCTAssertNotNil(runtime.scheduleNativeIdle { callbackCount.increment() })
            }
            XCTAssertNotNil(connection)

            _ultraGTKNotebookEmitPageAddedScopedTailIteration(
                notebook.withNativeNotebook { $0 },
                UnsafeMutableRawPointer(page.withNativeWidget { $0 })
                    .assumingMemoryBound(to: GtkWidget.self),
                0,
                gtkNativeIdleRawObserver,
                retainedObservation
            )
            XCTAssertEqual(callbackCount.value, 0)
            let tail = observation.value
            XCTAssertNotNil(tail)
            XCTAssertTrue(tail?.recursed == true)
            XCTAssertEqual(tail?.depth, 0)
            XCTAssertFalse(tail?.hint ?? true)
            XCTAssertEqual(tail?.scope, 1)

            _ = nativeIdleIteration()
            XCTAssertEqual(callbackCount.value, 1)
            connection?.disconnect()
            runtime.shutdown()
            Unmanaged<GTKNativeIdleRawObservation>.fromOpaque(retainedObservation).release()
        }
    }

    func testDispatchVetoPreservesOneShotAndCuratedMutationScopeUnwinds() {
        let runtime = makeRuntime()
        assumeNativeIdleMainActor {
            let notebook = GTKNotebook()
            let page = GTKButton("page")
            let callbackCount = GTKNativeIdleCounter()
            let nestedMarker = GTKNativeIdleCounter()
            var idle: GTKNativeIdle?
            let connection = GTKNotebookSignalConnection.connectPageAdded(
                to: notebook,
                runtime: runtime
            ) { _, _ in
                XCTAssertGreaterThan(_ultraGTKNativeIdleTestScopeDepth(), 0)
                _ = nativeIdleIteration()
                nestedMarker.increment()
                XCTAssertEqual(callbackCount.value, 0)

                XCTAssertNotEqual(_ultraGTKNativeIdleTestAddScopeEnterSource(), 0)
                idle = runtime.scheduleNativeIdle { callbackCount.increment() }
                XCTAssertNotNil(idle)
                XCTAssertNotEqual(_ultraGTKNativeIdleTestAddScopeLeaveSource(), 0)
            }
            XCTAssertNotNil(connection)

            _ultraGTKNativeIdleTestResetDispatchVetoCount()
            XCTAssertEqual(notebook.appendPage(page), 0)
            XCTAssertEqual(nestedMarker.value, 1)
            XCTAssertEqual(callbackCount.value, 0)
            var observedDispatchVeto = false
            for _ in 0..<32 where !observedDispatchVeto {
                _ = nativeIdleIteration()
                observedDispatchVeto = _ultraGTKNativeIdleTestDispatchVetoCount() > 0
            }
            XCTAssertTrue(observedDispatchVeto, "the selected source must reach and record a dispatch veto")
            XCTAssertEqual(callbackCount.value, 0, "a veto must preserve the pending one-shot")

            var delivered = false
            for _ in 0..<32 where !delivered {
                _ = nativeIdleIteration()
                delivered = callbackCount.value == 1
            }
            XCTAssertTrue(delivered, "the one-shot must run on the next eligible dispatch")
            XCTAssertEqual(_ultraGTKNativeIdleTestScopeDepth(), 0)
            XCTAssertEqual(callbackCount.value, 1)
            connection?.disconnect()
            runtime.shutdown()
        }
    }

    func testCancellationShutdownInvalidRuntimeAndFailedAttachReleaseOnce() {
        let runtime = makeRuntime()
        let failedRuntime = makeRuntime()
        let sourceLifetimeRuntime = makeRuntime()
        let staleRuntime = makeRuntime()
        assumeNativeIdleMainActor {
            let cancelCounter = GTKNativeIdleCounter()
            let cancelWeak = GTKNativeIdleWeakTokenSlot()
            var cancelToken: GTKNativeIdleLifetimeToken? = GTKNativeIdleLifetimeToken(counter: cancelCounter)
            cancelWeak.token = cancelToken
            let cancelIdle = runtime.scheduleNativeIdle(retainingIdleToken(cancelToken!))
            cancelToken = nil
            XCTAssertNotNil(cancelIdle)
            XCTAssertNotNil(cancelWeak.token)
            cancelIdle?.cancel()
            XCTAssertNil(cancelWeak.token)
            XCTAssertEqual(cancelCounter.value, 1)
            _ = nativeIdleIteration()

            let shutdownCounter = GTKNativeIdleCounter()
            let shutdownWeak = GTKNativeIdleWeakTokenSlot()
            var shutdownToken: GTKNativeIdleLifetimeToken? = GTKNativeIdleLifetimeToken(counter: shutdownCounter)
            shutdownWeak.token = shutdownToken
            let shutdownIdle = runtime.scheduleNativeIdle(retainingIdleToken(shutdownToken!))
            shutdownToken = nil
            XCTAssertNotNil(shutdownIdle)
            XCTAssertNotNil(shutdownWeak.token)
            runtime.shutdown()
            XCTAssertNil(shutdownWeak.token)
            XCTAssertEqual(shutdownCounter.value, 1)
            _ = nativeIdleIteration()

            let inactiveRuntime = GTKMainActorRuntime(bridge: GTKNativeIdleFakeBridge())
            let inactiveCounter = GTKNativeIdleCounter()
            var inactiveToken: GTKNativeIdleLifetimeToken? = GTKNativeIdleLifetimeToken(counter: inactiveCounter)
            XCTAssertNil(inactiveRuntime.scheduleNativeIdle(retainingIdleToken(inactiveToken!)))
            inactiveToken = nil
            XCTAssertEqual(inactiveCounter.value, 1)

            let staleCounter = GTKNativeIdleCounter()
            let staleFinalizations = GTKNativeIdleCounter()
            var staleToken: GTKNativeIdleLifetimeToken? =
                GTKNativeIdleLifetimeToken(counter: staleFinalizations)
            let staleWeak = GTKNativeIdleWeakTokenSlot()
            staleWeak.token = staleToken
            let staleIdle = staleRuntime.scheduleNativeIdle(
                retainingIdleToken(staleToken!) { staleCounter.increment() }
            )
            staleToken = nil
            XCTAssertNotNil(staleIdle)
            staleRuntime.generation.invalidate()
            XCTAssertTrue(staleRuntime.lifecycleState == .active)
            XCTAssertFalse(staleRuntime.generation.isActive)
            for _ in 0..<32 where staleWeak.token != nil {
                _ = nativeIdleIteration()
            }
            XCTAssertEqual(staleCounter.value, 0)
            XCTAssertEqual(staleFinalizations.value, 1)
            XCTAssertNil(staleWeak.token)
            staleRuntime.shutdown()

            let failedCounter = GTKNativeIdleCounter()
            let failedWeak = GTKNativeIdleWeakTokenSlot()
            var failedToken: GTKNativeIdleLifetimeToken? = GTKNativeIdleLifetimeToken(counter: failedCounter)
            failedWeak.token = failedToken
            _ultraGTKNativeIdleFailNextAttach()
            let failedIdle = failedRuntime.scheduleNativeIdle(retainingIdleToken(failedToken!))
            failedToken = nil
            XCTAssertNil(failedIdle)
            XCTAssertNil(failedWeak.token)
            XCTAssertEqual(failedCounter.value, 1)
            failedRuntime.shutdown()

            _ultraGTKNativeIdleTestResetSourceLifetimeCounts()
            let sourceLifetimeCounter = GTKNativeIdleCounter()
            var sourceLifetimeToken: GTKNativeIdleLifetimeToken? =
                GTKNativeIdleLifetimeToken(counter: sourceLifetimeCounter)
            let sourceLifetimeWeak = GTKNativeIdleWeakTokenSlot()
            sourceLifetimeWeak.token = sourceLifetimeToken
            let sourceLifetimeIdle = sourceLifetimeRuntime.scheduleNativeIdle(
                retainingIdleToken(sourceLifetimeToken!)
            )
            sourceLifetimeToken = nil
            XCTAssertNotNil(sourceLifetimeIdle)
            sourceLifetimeIdle?.cancel()
            XCTAssertEqual(_ultraGTKNativeIdleTestCallbackDataDestroyCount(), 1)
            XCTAssertEqual(sourceLifetimeCounter.value, 1)
            XCTAssertNil(sourceLifetimeWeak.token)
            for _ in 0..<32 where _ultraGTKNativeIdleTestSourceFinalizationCount() == 0 {
                _ = nativeIdleIteration()
            }
            XCTAssertEqual(_ultraGTKNativeIdleTestSourceFinalizationCount(), 1)
            sourceLifetimeRuntime.shutdown()
        }
    }

    func testReentrantCancellationAllowsAdmittedBodyToFinishAndRetiresContext() {
        let runtime = makeRuntime()
        assumeNativeIdleMainActor {
            let count = GTKNativeIdleCounter()
            let finalizations = GTKNativeIdleCounter()
            var token: GTKNativeIdleLifetimeToken? = GTKNativeIdleLifetimeToken(counter: finalizations)
            let weakToken = GTKNativeIdleWeakTokenSlot()
            weakToken.token = token
            var idle: GTKNativeIdle?
            idle = runtime.scheduleNativeIdle(
                retainingIdleToken(token!) {
                    count.increment()
                    idle?.cancel()
                }
            )
            token = nil
            XCTAssertNotNil(idle)
            XCTAssertNotNil(weakToken.token)
            _ultraGTKNativeIdleTestResetRecursionMarkers()
            _ultraGTKNativeIdleTestResetSourceLifetimeCounts()
            _ultraGTKNativeIdleTestScheduleIdlePeer()
            var idlePeerDispatched = false
            for _ in 0..<32 where !idlePeerDispatched {
                _ = nativeIdleIteration()
                idlePeerDispatched = _ultraGTKNativeIdleTestIdlePeerDispatchCount() == 1
                if idlePeerDispatched {
                    XCTAssertEqual(count.value, 1)
                    XCTAssertNil(weakToken.token)
                    XCTAssertEqual(finalizations.value, 1)
                    XCTAssertEqual(_ultraGTKNativeIdleTestCallbackDataDestroyCount(), 1)
                } else {
                    XCTAssertEqual(count.value, 0)
                    XCTAssertNotNil(weakToken.token)
                    XCTAssertEqual(finalizations.value, 0)
                    XCTAssertEqual(_ultraGTKNativeIdleTestCallbackDataDestroyCount(), 0)
                }
            }
            XCTAssertTrue(idlePeerDispatched, "the equal-priority idle peer must dispatch within bounded context turns")
            XCTAssertEqual(_ultraGTKNativeIdleTestIdlePeerDispatchCount(), 1)
            XCTAssertEqual(count.value, 1)
            XCTAssertNil(weakToken.token)
            XCTAssertEqual(finalizations.value, 1)
            XCTAssertEqual(_ultraGTKNativeIdleTestCallbackDataDestroyCount(), 1)
            _ = nativeIdleIteration()
            idle = nil
            XCTAssertEqual(count.value, 1)
            XCTAssertEqual(finalizations.value, 1)
            XCTAssertEqual(_ultraGTKNativeIdleTestIdlePeerDispatchCount(), 1)
            XCTAssertEqual(_ultraGTKNativeIdleTestCallbackDataDestroyCount(), 1)
            runtime.shutdown()
        }
    }

    func testPendingIdleUsesWeakEmitterGuardAfterEmitterFinalizes() {
        let runtime = makeRuntime()
        assumeNativeIdleMainActor {
            var notebook: GTKNotebook? = GTKNotebook()
            let weakNotebook = GTKNativeIdleWeakNotebookSlot()
            weakNotebook.notebook = notebook
            let page = GTKButton("weak-emitter")
            let callbackCount = GTKNativeIdleCounter()
            var idle: GTKNativeIdle?
            var connection = GTKNotebookSignalConnection.connectPageAdded(
                to: notebook!,
                runtime: runtime
            ) { _, _ in
                idle = runtime.scheduleNativeIdle { callbackCount.increment() }
            }
            XCTAssertNotNil(connection)

            _ultraGTKNotebookEmitPageAdded(
                notebook!.withNativeNotebook { $0 },
                UnsafeMutableRawPointer(page.withNativeWidget { $0 })
                    .assumingMemoryBound(to: GtkWidget.self),
                0
            )
            XCTAssertNotNil(idle)
            connection?.disconnect()
            connection = nil
            notebook = nil
            XCTAssertNil(weakNotebook.notebook)

            var delivered = false
            for _ in 0..<32 where !delivered {
                _ = nativeIdleIteration()
                delivered = callbackCount.value == 1
            }
            XCTAssertTrue(delivered, "the pending idle must progress after its weak emitter finalizes")
            XCTAssertEqual(callbackCount.value, 1)
            idle = nil
            runtime.shutdown()
        }
    }
}
