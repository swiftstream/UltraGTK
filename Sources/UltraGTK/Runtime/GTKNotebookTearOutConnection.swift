#if os(Linux)

import Foundation
import UltraCGTK
import UltraGTKBridge

private final class GTKNotebookTearOutContext: @unchecked Sendable {
    let runtime: GTKMainActorRuntime
    let callback: @MainActor @Sendable (OpaquePointer) -> GTKNotebook?
    weak var owner: GTKNotebookTearOutConnection?
    var nativeDestinationKeepalive: GTKNotebook?

    init(
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable (OpaquePointer) -> GTKNotebook?
    ) {
        self.runtime = runtime
        self.callback = callback
    }
}

private final class GTKNotebookTearOutPage: @unchecked Sendable {
    let pointer: OpaquePointer
    init(_ pointer: OpaquePointer) { self.pointer = pointer }
}

private final class GTKNotebookTearOutDestination: @unchecked Sendable {
    let pointer: OpaquePointer?
    init(_ pointer: OpaquePointer?) { self.pointer = pointer }
}

private final class GTKNotebookTearOutDisconnectToken: @unchecked Sendable {
    private let state: OpaquePointer
    private let idle: GTKNativeIdle?
    private let lock = NSLock()
    private var disconnected = false

    init(state: OpaquePointer, idle: GTKNativeIdle?) {
        self.state = state
        self.idle = idle
    }

    @MainActor
    func disconnect() {
        lock.lock()
        guard !disconnected else {
            lock.unlock()
            return
        }
        disconnected = true
        lock.unlock()

        idle?.cancel()
        ultra_gtk_notebook_tear_out_disconnect(state)
    }
}

/// Turns GTK's native `create-window` signal and exact Wayland drag cancellation
/// into one semantic request for a destination notebook.
public final class GTKNotebookTearOutConnection: @unchecked Sendable {
    private let state: OpaquePointer
    private let source: GTKNotebook
    private let runtime: GTKMainActorRuntime
    private let callback: @MainActor @Sendable (OpaquePointer) -> GTKNotebook?
    private let lock = NSLock()
    private var active = true
    private var pendingIdle: (generation: UInt, idle: GTKNativeIdle)?

    private static let createCallback: UltraGTKNotebookTearOutCreateCallback = {
        rawContext, rawPage in
        guard let rawContext, let rawPage else { return nil }
        let context = Unmanaged<GTKNotebookTearOutContext>
            .fromOpaque(rawContext)
            .takeUnretainedValue()
        guard let owner = context.owner else { return nil }
        let page = GTKNotebookTearOutPage(OpaquePointer(rawPage))
        let destination = context.runtime.withValidatedMainActor {
            guard owner.acceptsCallbacks, context.runtime.isActive else {
                return GTKNotebookTearOutDestination(nil)
            }
            guard let destination = context.callback(page.pointer),
                  owner.acceptsCallbacks,
                  context.runtime.isActive else {
                context.nativeDestinationKeepalive = nil
                return GTKNotebookTearOutDestination(nil)
            }
            context.nativeDestinationKeepalive = destination
            return GTKNotebookTearOutDestination(
                destination.withNativeNotebook { $0 }
            )
        }
        return destination.pointer
    }

    private static let fallbackCallback: UltraGTKNotebookTearOutFallbackCallback = {
        rawContext, generation, rawPage in
        guard let rawContext, let rawPage else { return }
        let context = Unmanaged<GTKNotebookTearOutContext>
            .fromOpaque(rawContext)
            .takeUnretainedValue()
        let page = GTKNotebookTearOutPage(OpaquePointer(rawPage))
        context.runtime.withValidatedMainActor {
            guard let owner = context.owner else { return }
            guard context.runtime.isActive else {
                owner.discardFallback(generation: generation)
                return
            }
            owner.scheduleFallback(generation: generation, page: page)
        }
    }

    private static let contextDestroy: UltraGTKNotebookSignalContextDestroy = { rawContext in
        guard let rawContext else { return }
        Unmanaged<GTKNotebookTearOutContext>
            .fromOpaque(rawContext)
            .release()
    }

    private init(
        state: OpaquePointer,
        source: GTKNotebook,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable (OpaquePointer) -> GTKNotebook?
    ) {
        self.state = state
        self.source = source
        self.runtime = runtime
        self.callback = callback
    }

    @MainActor
    public static func connect(
        to notebook: GTKNotebook,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable (OpaquePointer) -> GTKNotebook?
    ) -> GTKNotebookTearOutConnection? {
        guard runtime.isActive else { return nil }
        return runtime.withValidatedMainActor {
            let context = GTKNotebookTearOutContext(runtime: runtime, callback: callback)
            let retainedContext = Unmanaged.passRetained(context).toOpaque()
            let state = notebook.withNativeNotebook {
                ultra_gtk_notebook_tear_out_connect(
                    $0,
                    createCallback,
                    fallbackCallback,
                    retainedContext,
                    contextDestroy
                )
            }
            guard let state else { return nil }
            let connection = GTKNotebookTearOutConnection(
                state: state,
                source: notebook,
                runtime: runtime,
                callback: callback
            )
            context.owner = connection
            return connection
        }
    }

    public func disconnect() {
        lock.lock()
        guard active else {
            lock.unlock()
            return
        }
        active = false
        let idle = pendingIdle?.idle
        pendingIdle = nil
        lock.unlock()

        runtime.withValidatedMainActor {
            idle?.cancel()
            ultra_gtk_notebook_tear_out_disconnect(state)
        }
    }

    private var acceptsCallbacks: Bool {
        lock.lock()
        defer { lock.unlock() }
        return active
    }

    private func submitAsyncDisconnect() {
        lock.lock()
        guard active else {
            lock.unlock()
            return
        }
        active = false
        let idle = pendingIdle?.idle
        pendingIdle = nil
        lock.unlock()

        let token = GTKNotebookTearOutDisconnectToken(state: state, idle: idle)
        let lease = GTKOwnedOperationLease { [token] in
            // Runtime shutdown may cancel the submitted operation. The lease keeps
            // native ownership until a MainActor cleanup can run in that case.
            Task { @MainActor in token.disconnect() }
        }
        let operation = GTKOwnedOperation(
            generation: runtime.generation,
            lease: lease,
            body: { [token] in token.disconnect() }
        )
        let submission = runtime.submit(operation)
        if submission == .rejected {
            lease.releaseExactlyOnce()
        }
    }

    @MainActor
    private func scheduleFallback(generation: UInt, page: GTKNotebookTearOutPage) {
        lock.lock()
        guard active, pendingIdle?.generation != generation else {
            lock.unlock()
            return
        }
        // A terminal native path can resolve the old drag before its idle runs.
        // A new exact generation must not be consumed by that stale idle.
        let superseded = pendingIdle?.idle
        pendingIdle = nil
        lock.unlock()
        superseded?.cancel()

        let idle = runtime.scheduleNativeIdle { [weak self, page] in
            guard let self else { return }
            defer { self.clearPendingIdle(generation: generation) }
            guard self.acceptsCallbacks, self.runtime.isActive else { return }

            let child = UnsafeMutablePointer<GtkWidget>(page.pointer)
            guard ultra_gtk_notebook_tear_out_claim_fallback(
                self.state, generation, child
            ) != 0 else { return }
            // The claim owns the exact drag/page and bridge state until release,
            // even when callbacks synchronously disconnect or terminate the drag.
            defer {
                if self.acceptsCallbacks {
                    ultra_gtk_notebook_tear_out_resolve(self.state, generation)
                }
                ultra_gtk_notebook_tear_out_release_dispatch(self.state)
            }

            guard let destination = self.callbackDestination(page.pointer),
                  self.acceptsCallbacks, self.runtime.isActive,
                  ultra_gtk_notebook_tear_out_validate_claimed_fallback(
                    self.state, generation, child
                  ) != 0,
                  destination.withNativeNotebook({ $0 }) != self.source.withNativeNotebook({ $0 })
            else { return }

            _ = ultra_gtk_notebook_tear_out_move_page(
                self.source.withNativeNotebook { $0 },
                destination.withNativeNotebook { $0 },
                child
            )
            // The deferred resolve is conditional on logical admission; the
            // unconditional dispatch release is safe because the claim owns state.
        }

        lock.lock()
        if active, let idle {
            pendingIdle = (generation: generation, idle: idle)
            lock.unlock()
        } else {
            let mayResolve = active
            lock.unlock()
            idle?.cancel()
            if mayResolve {
                ultra_gtk_notebook_tear_out_resolve(state, generation)
            }
        }
    }

    @MainActor
    private func callbackDestination(_ page: OpaquePointer) -> GTKNotebook? {
        guard runtime.isActive else { return nil }
        return callback(page)
    }

    private func clearPendingIdle(generation: UInt) {
        lock.lock()
        if pendingIdle?.generation == generation {
            pendingIdle = nil
        }
        lock.unlock()
    }

    @MainActor
    private func discardFallback(generation: UInt) {
        guard acceptsCallbacks else { return }
        ultra_gtk_notebook_tear_out_resolve(state, generation)
    }

    @MainActor
    package func _testBegin(page: GTKView) -> Bool {
        ultra_gtk_notebook_tear_out_test_begin(
            state,
            UnsafeMutablePointer<GtkWidget>(page.withNativeWidget { $0 })
        ) != 0
    }

    package func _testLeaveSourceRoot() {
        ultra_gtk_notebook_tear_out_test_leave(state)
    }

    package func _testDropPerformed() {
        ultra_gtk_notebook_tear_out_test_drop_performed(state)
    }

    package func _testDndFinished() {
        ultra_gtk_notebook_tear_out_test_dnd_finished(state)
    }

    package func _testCancel(_ reason: GdkDragCancelReason) {
        ultra_gtk_notebook_tear_out_test_cancel(state, reason)
    }

    @MainActor
    package func _testCancelInSignal(
        _ reason: GdkDragCancelReason,
        observer: UltraGTKNotebookIdleTestObserver,
        context: UnsafeMutableRawPointer?
    ) -> Bool {
        ultra_gtk_notebook_tear_out_test_cancel_in_signal(
            state, reason, observer, context
        ) != 0
    }

    @MainActor
    package func _testNativeHandled(page: GTKView) {
        ultra_gtk_notebook_tear_out_test_native_handled(
            state,
            UnsafeMutablePointer<GtkWidget>(page.withNativeWidget { $0 })
        )
    }

    deinit {
        submitAsyncDisconnect()
    }
}

#endif
