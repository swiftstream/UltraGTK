#if os(Linux)

import Foundation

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
}

#endif
