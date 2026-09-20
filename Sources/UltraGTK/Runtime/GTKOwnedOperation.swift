#if os(Linux)

import Foundation

package enum GTKOwnedOperationState: Sendable, Equatable {
    case pending
    case running
    case finished
    case cancelled
}

package final class GTKOwnedOperationLease: @unchecked Sendable {
    private let lock = NSLock()
    private var released = false
    private let releaseBody: (@Sendable () -> Void)?

    package init(releaseBody: (@Sendable () -> Void)? = nil) {
        self.releaseBody = releaseBody
    }

    package func releaseExactlyOnce() {
        lock.lock()
        guard !released else {
            lock.unlock()
            return
        }
        released = true
        let releaseBody = self.releaseBody
        lock.unlock()
        releaseBody?()
    }

    package var isReleased: Bool {
        lock.lock()
        defer { lock.unlock() }
        return released
    }
}

package final class GTKOwnedOperation: @unchecked Sendable {
    package typealias Body = @MainActor @Sendable () -> Void
    package typealias Finalizer = @Sendable () -> Void

    private struct TerminalActions {
        let finalizer: Finalizer?
        let lease: GTKOwnedOperationLease?

        func run() {
            finalizer?()
            lease?.releaseExactlyOnce()
        }
    }

    private let lock = NSLock()
    private let generation: GTKRuntimeGeneration
    private var operationState: GTKOwnedOperationState = .pending
    private var body: Body?
    private var finalizer: Finalizer?
    private var lease: GTKOwnedOperationLease?
    private var terminalFinalizationClaimed = false
    private var submissionOwnershipEstablished = false

    package init(
        generation: GTKRuntimeGeneration,
        lease: GTKOwnedOperationLease? = nil,
        body: @escaping Body,
        finalizer: Finalizer? = nil
    ) {
        self.generation = generation
        self.lease = lease
        self.body = body
        self.finalizer = finalizer
    }

    package var state: GTKOwnedOperationState {
        lock.lock()
        defer { lock.unlock() }
        return operationState
    }

    package var generationID: UUID {
        generation.id
    }

    package func belongs(to generation: GTKRuntimeGeneration) -> Bool {
        self.generation.matches(generation)
    }

    package func establishSubmissionOwnership() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard operationState == .pending, !submissionOwnershipEstablished else {
            return false
        }
        submissionOwnershipEstablished = true
        return true
    }

    package func cancel() {
        let actions: TerminalActions?
        lock.lock()
        guard operationState == .pending else {
            lock.unlock()
            return
        }
        operationState = .cancelled
        actions = claimTerminalActionsLocked()
        lock.unlock()
        actions?.run()
    }

    package func run() {
        let body: Body?
        lock.lock()
        guard operationState == .pending else {
            lock.unlock()
            return
        }
        operationState = .running
        body = self.body
        self.body = nil
        lock.unlock()

        if generation.isActive {
            MainActor.preconditionIsolated()
            if let body {
                MainActor.assumeIsolated {
                    body()
                }
            }
        }
        finishRunning()
    }

    private func finishRunning() {
        let actions: TerminalActions?
        lock.lock()
        guard operationState == .running else {
            lock.unlock()
            return
        }
        operationState = .finished
        actions = claimTerminalActionsLocked()
        lock.unlock()
        actions?.run()
    }

    private func claimTerminalActionsLocked() -> TerminalActions? {
        guard !terminalFinalizationClaimed else {
            return nil
        }
        terminalFinalizationClaimed = true
        let actions = TerminalActions(finalizer: finalizer, lease: lease)
        finalizer = nil
        lease = nil
        return actions
    }
}

#endif
