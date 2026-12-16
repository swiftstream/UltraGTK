#if os(Linux)

import Foundation
import UltraCGTK
import UltraGTKBridge

@_silgen_name("ultra_gtk_native_idle_schedule")
private func _ultraGTKNativeIdleSchedule(
    _ callback: @convention(c) (UnsafeMutableRawPointer?) -> Void,
    _ context: UnsafeMutableRawPointer?,
    _ contextDestroy: @convention(c) (UnsafeMutableRawPointer?) -> Void
) -> UnsafeMutableRawPointer?

@_silgen_name("ultra_gtk_native_idle_cancel")
private func _ultraGTKNativeIdleCancel(_ state: UnsafeMutableRawPointer?)

@_silgen_name("ultra_gtk_native_idle_release")
private func _ultraGTKNativeIdleRelease(_ state: UnsafeMutableRawPointer?)

@inline(__always)
func gtkWithNativeCallScope<Result>(_ body: () throws -> Result) rethrows -> Result {
    ultra_gtk_native_scope_enter()
    defer { ultra_gtk_native_scope_leave() }
    return try body()
}

private final class GTKNativeIdleCallbackContext: @unchecked Sendable {
    weak var runtime: GTKMainActorRuntime?
    let generation: GTKRuntimeGeneration
    let identifier: UUID
    let body: @MainActor @Sendable () -> Void

    init(
        runtime: GTKMainActorRuntime,
        identifier: UUID,
        body: @escaping @MainActor @Sendable () -> Void
    ) {
        self.runtime = runtime
        self.generation = runtime.generation
        self.identifier = identifier
        self.body = body
    }
}

private let gtkNativeIdleCallback: @convention(c) (UnsafeMutableRawPointer?) -> Void = { rawContext in
    guard let rawContext else { return }
    let context = Unmanaged<GTKNativeIdleCallbackContext>
        .fromOpaque(rawContext)
        .takeUnretainedValue()
    guard let runtime = context.runtime else { return }
    runtime.withValidatedMainActor {
        guard runtime.isActive,
              context.generation.isActive,
              context.generation.matches(runtime.generation) else {
            return
        }
        context.body()
    }
}

private let gtkNativeIdleContextDestroy: @convention(c) (UnsafeMutableRawPointer?) -> Void = { rawContext in
    guard let rawContext else { return }
    let context = Unmanaged<GTKNativeIdleCallbackContext>
        .fromOpaque(rawContext)
        .takeRetainedValue()
    context.runtime?.retireNativeIdle(context.identifier)
}

/// A cancellable handle for one pending default-main-context idle callback.
/// The runtime retains pending work even when this handle is released.
public final class GTKNativeIdle: @unchecked Sendable {
    private let state: UnsafeMutableRawPointer

    fileprivate init(state: UnsafeMutableRawPointer) {
        self.state = state
    }

    public func cancel() {
        _ultraGTKNativeIdleCancel(state)
    }

    deinit {
        _ultraGTKNativeIdleCancel(state)
        _ultraGTKNativeIdleRelease(state)
    }
}

@_silgen_name("ultra_gtk_main_loop_bridge_create")
private func _ultraGTKBridgeCreate() -> UnsafeMutableRawPointer?

@_silgen_name("ultra_gtk_main_loop_bridge_install")
private func _ultraGTKBridgeInstall(_ bridge: UnsafeMutableRawPointer?) -> Int32

@_silgen_name("ultra_gtk_main_loop_bridge_begin_shutdown")
private func _ultraGTKBridgeBeginShutdown(_ bridge: UnsafeMutableRawPointer?)

@_silgen_name("ultra_gtk_main_loop_bridge_release")
private func _ultraGTKBridgeRelease(_ bridge: UnsafeMutableRawPointer?)

@_silgen_name("ultra_gtk_main_loop_bridge_is_active")
private func _ultraGTKBridgeIsActive(_ bridge: UnsafeMutableRawPointer?) -> Int32

@_silgen_name("ultra_gtk_main_loop_bridge_is_process_entry_thread")
private func _ultraGTKBridgeIsProcessEntryThread(
    _ bridge: UnsafeMutableRawPointer?
) -> Int32

package protocol GTKMainLoopBridgeControlling: AnyObject, Sendable {
    func install() -> Bool
    func beginShutdown()
    func isActive() -> Bool
    func isProcessEntryThread() -> Bool
}

private final class _GTKMainLoopBridgeOwner: GTKMainLoopBridgeControlling, @unchecked Sendable {
    // @unchecked Sendable is bounded to immutable Swift pointer storage; the
    // opaque C bridge owns its synchronized mutable state.
    private let bridge: UnsafeMutableRawPointer?

    init() {
        bridge = _ultraGTKBridgeCreate()
    }

    func install() -> Bool {
        _ultraGTKBridgeInstall(bridge) != 0
    }

    func beginShutdown() {
        _ultraGTKBridgeBeginShutdown(bridge)
    }

    func isActive() -> Bool {
        _ultraGTKBridgeIsActive(bridge) != 0
    }

    func isProcessEntryThread() -> Bool {
        _ultraGTKBridgeIsProcessEntryThread(bridge) != 0
    }

    deinit {
        beginShutdown()
        _ultraGTKBridgeRelease(bridge)
    }
}

package enum GTKMainActorRuntimeLifecycle: Sendable, Equatable {
    case created
    case installing
    case active
    case failed
    case shuttingDown
    case shutdown
}

package enum GTKMainActorSubmissionResult: Sendable, Equatable {
    case accepted
    case rejected
}

public final class GTKMainActorRuntime: @unchecked Sendable {
    package let generation: GTKRuntimeGeneration

    private let stateLock = NSLock()
    private let ownedOperationLock = NSLock()
    private let bridge: GTKMainLoopBridgeControlling
    private var lifecycle: GTKMainActorRuntimeLifecycle = .created
    private var ownedOperations: [ObjectIdentifier: GTKOwnedOperation] = [:]
    private var ownedNativeIdles: [UUID: GTKNativeIdle] = [:]
    private var ownedNavigationFrameTransactions: [UUID: GTKNavigationFrameTransaction] = [:]
    private var ownedGraphicsAttachments: [UUID: GTKGraphicsAttachmentLease] = [:]

    package init(bridge: GTKMainLoopBridgeControlling) {
        self.bridge = bridge
        self.generation = GTKRuntimeGeneration()
    }

    package convenience init() {
        self.init(bridge: _GTKMainLoopBridgeOwner())
    }

    package var lifecycleState: GTKMainActorRuntimeLifecycle {
        stateLock.lock()
        defer { stateLock.unlock() }
        return lifecycle
    }

    @discardableResult
    package func install() -> Bool {
        stateLock.lock()
        guard lifecycle == .created else {
            stateLock.unlock()
            return false
        }
        lifecycle = .installing
        stateLock.unlock()

        guard bridge.isProcessEntryThread() else {
            failInstallation()
            return false
        }

        let installed = bridge.install()
        stateLock.lock()
        let accepted: Bool
        if lifecycle == .installing {
            accepted = installed
            lifecycle = installed ? .active : .failed
        } else {
            accepted = false
        }
        stateLock.unlock()

        if !accepted {
            generation.invalidate()
            bridge.beginShutdown()
        }
        return accepted
    }

    public var isActive: Bool {
        stateLock.lock()
        let runtimeActive = lifecycle == .active
        stateLock.unlock()
        return runtimeActive && generation.isActive && bridge.isActive()
    }

    public var isProcessEntryThread: Bool {
        bridge.isProcessEntryThread()
    }

    package var _activeNavigationFrameTransactionCountForTesting: Int {
        ownedOperationLock.lock()
        defer { ownedOperationLock.unlock() }
        return ownedNavigationFrameTransactions.count
    }

    package var _activeGraphicsAttachmentCountForTesting: Int {
        ownedOperationLock.lock()
        defer { ownedOperationLock.unlock() }
        return ownedGraphicsAttachments.count
    }

    package func shutdown() {
        stateLock.lock()
        guard lifecycle != .shuttingDown, lifecycle != .shutdown else {
            stateLock.unlock()
            return
        }
        lifecycle = .shuttingDown
        stateLock.unlock()

        generation.invalidate()

        let operations = takeOwnedOperationsForShutdown()
        for operation in operations {
            operation.cancel()
        }
        let nativeIdles = takeOwnedNativeIdlesForShutdown()
        for idle in nativeIdles {
            idle.cancel()
        }
        let graphicsAttachments = takeOwnedGraphicsAttachmentsForShutdown()
        if !graphicsAttachments.isEmpty {
            precondition(
                bridge.isProcessEntryThread(),
                "GTK graphics attachments must shut down on the GTK process-entry thread"
            )
            MainActor.assumeIsolated {
                graphicsAttachments.forEach { $0._runtimeShutdown() }
            }
        }
        let frameTransactions = takeOwnedNavigationFrameTransactionsForShutdown()
        if !frameTransactions.isEmpty {
            precondition(
                bridge.isProcessEntryThread(),
                "GTK navigation frame transactions must shut down on the GTK process-entry thread"
            )
            MainActor.assumeIsolated {
                frameTransactions.forEach { $0.cancel() }
            }
        }

        bridge.beginShutdown()

        stateLock.lock()
        lifecycle = .shutdown
        stateLock.unlock()
    }

    public func submit(
        _ body: @escaping @MainActor @Sendable () -> Void
    ) {
        let operation = GTKOwnedOperation(generation: generation, body: body)
        _ = submit(operation)
    }

    @MainActor
    public func scheduleNativeIdle(
        _ body: @escaping @MainActor @Sendable () -> Void
    ) -> GTKNativeIdle? {
        guard isActive else { return nil }
        return withValidatedMainActor {
            guard isActive else { return nil }
            let identifier = UUID()
            let context = GTKNativeIdleCallbackContext(
                runtime: self,
                identifier: identifier,
                body: body
            )
            let retainedContext = Unmanaged.passRetained(context).toOpaque()
            guard let state = _ultraGTKNativeIdleSchedule(
                gtkNativeIdleCallback,
                retainedContext,
                gtkNativeIdleContextDestroy
            ) else {
                return nil
            }
            let idle = GTKNativeIdle(state: state)
            guard registerNativeIdle(idle, identifier: identifier) else {
                idle.cancel()
                return nil
            }
            return idle
        }
    }

    @_spi(Ultra)
    @MainActor
    public func scheduleNavigationFrameTransaction(
        on widget: GTKView,
        body: @escaping @MainActor @Sendable (GTKNavigationFrameTick) -> Bool
    ) -> GTKNavigationFrameTransaction? {
        guard isActive else { return nil }
        return withValidatedMainActor {
            guard isActive,
                  gtk_widget_get_mapped(widget.widgetPointer) != 0,
                  let frameClock = gtk_widget_get_frame_clock(widget.widgetPointer) else {
                return nil
            }

            let identifier = UUID()
            let transaction = GTKNavigationFrameTransaction(
                identifier: identifier,
                runtime: self,
                widget: UnsafeMutableRawPointer(widget.widgetPointer),
                frameClock: UnsafeMutableRawPointer(frameClock),
                body: body
            )
            let retainedContext = Unmanaged.passRetained(transaction).toOpaque()
            let callbackIdentifier = gtk_widget_add_tick_callback(
                widget.widgetPointer,
                gtkNavigationFrameTickCallback,
                retainedContext,
                gtkNavigationFrameDestroyCallback
            )
            guard callbackIdentifier != 0 else {
                Unmanaged<GTKNavigationFrameTransaction>
                    .fromOpaque(retainedContext)
                    .release()
                transaction.cancel()
                return nil
            }
            transaction.setCallbackIdentifier(callbackIdentifier)
            guard registerNavigationFrameTransaction(transaction) else {
                transaction.cancel()
                return nil
            }
            return transaction
        }
    }

    @discardableResult
    package func submit(
        _ operation: GTKOwnedOperation
    ) -> GTKMainActorSubmissionResult {
        guard operation.belongs(to: generation) else {
            return .rejected
        }
        guard operation.establishSubmissionOwnership() else {
            return .rejected
        }

        guard isActive, operation.belongs(to: generation) else {
            operation.cancel()
            return .accepted
        }

        registerOwnedOperation(operation)
        guard isActive, operation.belongs(to: generation) else {
            retireOwnedOperation(operation)
            operation.cancel()
            return .accepted
        }

        Task { @MainActor [weak self, operation] in
            operation.run()
            self?.retireOwnedOperation(operation)
        }
        return .accepted
    }

    public func withValidatedMainActor<Result: Sendable>(
        _ body: @MainActor () throws -> Result
    ) rethrows -> Result {
        precondition(
            bridge.isProcessEntryThread(),
            "UIKitUltra GTK callback entered from the wrong UI thread"
        )
        MainActor.preconditionIsolated()
        return try MainActor.assumeIsolated(body)
    }

    deinit {
        shutdown()
    }

    private func failInstallation() {
        stateLock.lock()
        guard lifecycle == .installing else {
            stateLock.unlock()
            return
        }
        lifecycle = .failed
        stateLock.unlock()
        generation.invalidate()
        bridge.beginShutdown()
    }

    private func registerOwnedOperation(_ operation: GTKOwnedOperation) {
        ownedOperationLock.lock()
        ownedOperations[ObjectIdentifier(operation)] = operation
        ownedOperationLock.unlock()
    }

    private func retireOwnedOperation(_ operation: GTKOwnedOperation) {
        ownedOperationLock.lock()
        ownedOperations.removeValue(forKey: ObjectIdentifier(operation))
        ownedOperationLock.unlock()
    }

    private func takeOwnedOperationsForShutdown() -> [GTKOwnedOperation] {
        ownedOperationLock.lock()
        let operations = Array(ownedOperations.values)
        ownedOperations.removeAll(keepingCapacity: false)
        ownedOperationLock.unlock()
        return operations
    }

    private func registerNativeIdle(
        _ idle: GTKNativeIdle,
        identifier: UUID
    ) -> Bool {
        // Lifecycle owns the admission decision. Take it before the collection
        // lock so shutdown either observes this idle or closes admission first.
        // No path holds ownedOperationLock while acquiring stateLock.
        stateLock.lock()
        guard lifecycle == .active else {
            stateLock.unlock()
            return false
        }
        ownedOperationLock.lock()
        let accepted = generation.isActive
        if accepted {
            ownedNativeIdles[identifier] = idle
        }
        ownedOperationLock.unlock()
        stateLock.unlock()
        return accepted
    }

    fileprivate func retireNativeIdle(_ identifier: UUID) {
        ownedOperationLock.lock()
        ownedNativeIdles.removeValue(forKey: identifier)
        ownedOperationLock.unlock()
    }

    private func takeOwnedNativeIdlesForShutdown() -> [GTKNativeIdle] {
        ownedOperationLock.lock()
        let idles = Array(ownedNativeIdles.values)
        ownedNativeIdles.removeAll(keepingCapacity: false)
        ownedOperationLock.unlock()
        return idles
    }

    private func registerNavigationFrameTransaction(
        _ transaction: GTKNavigationFrameTransaction
    ) -> Bool {
        stateLock.lock()
        guard lifecycle == .active else {
            stateLock.unlock()
            return false
        }
        ownedOperationLock.lock()
        let accepted = generation.isActive
        if accepted {
            ownedNavigationFrameTransactions[transaction.identifier] = transaction
        }
        ownedOperationLock.unlock()
        stateLock.unlock()
        return accepted
    }

    package func retireNavigationFrameTransaction(_ identifier: UUID) {
        ownedOperationLock.lock()
        ownedNavigationFrameTransactions.removeValue(forKey: identifier)
        ownedOperationLock.unlock()
    }

    private func takeOwnedNavigationFrameTransactionsForShutdown() -> [GTKNavigationFrameTransaction] {
        ownedOperationLock.lock()
        let transactions = Array(ownedNavigationFrameTransactions.values)
        ownedNavigationFrameTransactions.removeAll(keepingCapacity: false)
        ownedOperationLock.unlock()
        return transactions
    }

    package func registerGraphicsAttachment(_ attachment: GTKGraphicsAttachmentLease) -> Bool {
        stateLock.lock()
        guard lifecycle == .active else {
            stateLock.unlock()
            return false
        }
        ownedOperationLock.lock()
        let accepted = generation.isActive
        if accepted {
            ownedGraphicsAttachments[attachment.identifier] = attachment
        }
        ownedOperationLock.unlock()
        stateLock.unlock()
        return accepted
    }

    package func retireGraphicsAttachment(_ identifier: UUID) {
        ownedOperationLock.lock()
        ownedGraphicsAttachments.removeValue(forKey: identifier)
        ownedOperationLock.unlock()
    }

    private func takeOwnedGraphicsAttachmentsForShutdown() -> [GTKGraphicsAttachmentLease] {
        ownedOperationLock.lock()
        let attachments = Array(ownedGraphicsAttachments.values)
        ownedGraphicsAttachments.removeAll(keepingCapacity: false)
        ownedOperationLock.unlock()
        return attachments
    }
}

#endif
