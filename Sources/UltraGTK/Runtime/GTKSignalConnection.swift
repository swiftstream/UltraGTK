#if os(Linux)

import UltraCGTK
import Foundation
import UltraGTKBridge

private typealias GTKSignalCContextCallback =
    @convention(c) (UnsafeMutableRawPointer?) -> Void
private typealias GTKSignalCContextDestroy =
    @convention(c) (UnsafeMutableRawPointer?) -> Void

private final class GTKSignalCallbackContext: @unchecked Sendable {
    let runtime: GTKMainActorRuntime
    let callback: @MainActor @Sendable () -> Void

    init(
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable () -> Void
    ) {
        self.runtime = runtime
        self.callback = callback
    }
}

private final class GTKSignalStateToken: @unchecked Sendable {
    let raw: OpaquePointer

    init(_ raw: OpaquePointer) {
        self.raw = raw
    }
}

private enum GTKSignalDisconnectState {
    case active
    case terminalOwned
}

package typealias GTKSignalOperationSubmitter =
    @Sendable (GTKOwnedOperation) -> GTKMainActorSubmissionResult

public final class GTKSignalConnection: @unchecked Sendable {
    private let state: OpaquePointer
    private let runtime: GTKMainActorRuntime
    private let submitter: GTKSignalOperationSubmitter?
    private let lock = NSLock()
    private var disconnectState = GTKSignalDisconnectState.active

    private static let cCallback: GTKSignalCContextCallback = { rawContext in
        guard let rawContext else { return }
        let context = Unmanaged<GTKSignalCallbackContext>
            .fromOpaque(rawContext)
            .takeUnretainedValue()
        context.runtime.withValidatedMainActor {
            context.callback()
        }
    }

    private static let cContextDestroy: GTKSignalCContextDestroy = { rawContext in
        guard let rawContext else { return }
        Unmanaged<GTKSignalCallbackContext>
            .fromOpaque(rawContext)
            .release()
    }

    private init(
        state: OpaquePointer,
        runtime: GTKMainActorRuntime,
        submitter: GTKSignalOperationSubmitter?
    ) {
        self.state = state
        self.runtime = runtime
        self.submitter = submitter
    }

    @MainActor
    package static func connectActivate(
        application: UnsafeMutablePointer<GApplication>,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable () -> Void
    ) -> GTKSignalConnection? {
        connectActivate(
            application: application,
            runtime: runtime,
            callback: callback,
            submitter: nil
        )
    }

    @MainActor
    public static func connectClicked(
        to button: GTKButton,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable () -> Void
    ) -> GTKSignalConnection? {
        connectClicked(
            button: button.widgetPointer,
            runtime: runtime,
            callback: callback,
            submitter: nil
        )
    }

    @MainActor
    public static func connectChanged(
        to entry: GTKEntry,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable () -> Void
    ) -> GTKSignalConnection? {
        connectChanged(
            entry: entry,
            runtime: runtime,
            callback: callback,
            submitter: nil
        )
    }

    @MainActor
    public static func connectValueChanged(
        to adjustment: GTKAdjustment,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable () -> Void
    ) -> GTKSignalConnection? {
        connectValueChanged(
            adjustment: adjustment,
            runtime: runtime,
            callback: callback,
            submitter: nil
        )
    }

    @MainActor
    public static func connectActiveNotify(
        to toggle: GTKSwitch,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable () -> Void
    ) -> GTKSignalConnection? {
        connectActiveNotify(
            toggle: toggle,
            runtime: runtime,
            callback: callback,
            submitter: nil
        )
    }

    @MainActor
    package static func _connectClickedForTesting(
        button: GTKButton,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable () -> Void,
        submitter: GTKSignalOperationSubmitter? = nil,
        diagnostics: OpaquePointer? = nil
    ) -> GTKSignalConnection? {
        connectClicked(
            button: button.widgetPointer,
            runtime: runtime,
            callback: callback,
            submitter: submitter,
            diagnostics: diagnostics
        )
    }

    @MainActor
    package static func _connectChangedForTesting(
        entry: GTKEntry,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable () -> Void,
        submitter: GTKSignalOperationSubmitter? = nil,
        diagnostics: OpaquePointer? = nil
    ) -> GTKSignalConnection? {
        connectChanged(
            entry: entry,
            runtime: runtime,
            callback: callback,
            submitter: submitter,
            diagnostics: diagnostics
        )
    }

    @MainActor
    package static func _connectValueChangedForTesting(
        adjustment: GTKAdjustment,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable () -> Void,
        submitter: GTKSignalOperationSubmitter? = nil,
        diagnostics: OpaquePointer? = nil
    ) -> GTKSignalConnection? {
        connectValueChanged(
            adjustment: adjustment,
            runtime: runtime,
            callback: callback,
            submitter: submitter,
            diagnostics: diagnostics
        )
    }

    @MainActor
    package static func _connectActiveNotifyForTesting(
        toggle: GTKSwitch,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable () -> Void,
        submitter: GTKSignalOperationSubmitter? = nil,
        diagnostics: OpaquePointer? = nil
    ) -> GTKSignalConnection? {
        connectActiveNotify(
            toggle: toggle,
            runtime: runtime,
            callback: callback,
            submitter: submitter,
            diagnostics: diagnostics
        )
    }

    @MainActor
    private static func connectActivate(
        application: UnsafeMutablePointer<GApplication>,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable () -> Void,
        submitter: GTKSignalOperationSubmitter?,
        diagnostics: OpaquePointer? = nil
    ) -> GTKSignalConnection? {
        guard runtime.isActive else { return nil }
        return runtime.withValidatedMainActor {
            let context = GTKSignalCallbackContext(runtime: runtime, callback: callback)
            let retainedContext = Unmanaged.passRetained(context).toOpaque()
            guard let state = ultra_gtk_signal_connect_activate(
                application,
                cCallback,
                retainedContext,
                cContextDestroy,
                diagnostics
            ) else {
                return nil
            }
            return GTKSignalConnection(
                state: state,
                runtime: runtime,
                submitter: submitter
            )
        }
    }

    @MainActor
    private static func connectClicked(
        button: UnsafeMutablePointer<GtkWidget>,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable () -> Void,
        submitter: GTKSignalOperationSubmitter?,
        diagnostics: OpaquePointer? = nil
    ) -> GTKSignalConnection? {
        guard runtime.isActive else { return nil }
        return runtime.withValidatedMainActor {
            let context = GTKSignalCallbackContext(runtime: runtime, callback: callback)
            let retainedContext = Unmanaged.passRetained(context).toOpaque()
            let nativeButton = UnsafeMutableRawPointer(button)
                .assumingMemoryBound(to: GtkButton.self)
            guard let state = ultra_gtk_signal_connect_clicked(
                nativeButton,
                cCallback,
                retainedContext,
                cContextDestroy,
                diagnostics
            ) else {
                return nil
            }
            return GTKSignalConnection(
                state: state,
                runtime: runtime,
                submitter: submitter
            )
        }
    }

    @MainActor
    private static func connectChanged(
        entry: GTKEntry,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable () -> Void,
        submitter: GTKSignalOperationSubmitter?,
        diagnostics: OpaquePointer? = nil
    ) -> GTKSignalConnection? {
        guard runtime.isActive else { return nil }
        return runtime.withValidatedMainActor {
            let context = GTKSignalCallbackContext(runtime: runtime, callback: callback)
            let retainedContext = Unmanaged.passRetained(context).toOpaque()
            let nativeEditable = ultra_gtk_cast_editable(entry.widgetPointer)
            guard let state = ultra_gtk_signal_connect_changed(
                nativeEditable,
                cCallback,
                retainedContext,
                cContextDestroy,
                diagnostics
            ) else {
                return nil
            }
            return GTKSignalConnection(
                state: state,
                runtime: runtime,
                submitter: submitter
            )
        }
    }

    @MainActor
    private static func connectValueChanged(
        adjustment: GTKAdjustment,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable () -> Void,
        submitter: GTKSignalOperationSubmitter?,
        diagnostics: OpaquePointer? = nil
    ) -> GTKSignalConnection? {
        guard runtime.isActive else { return nil }
        return runtime.withValidatedMainActor {
            let context = GTKSignalCallbackContext(runtime: runtime, callback: callback)
            let retainedContext = Unmanaged.passRetained(context).toOpaque()
            let nativeAdjustment = adjustment.adjustmentPointer
            guard let state = ultra_gtk_signal_connect_value_changed(
                nativeAdjustment,
                cCallback,
                retainedContext,
                cContextDestroy,
                diagnostics
            ) else {
                return nil
            }
            return GTKSignalConnection(
                state: state,
                runtime: runtime,
                submitter: submitter
            )
        }
    }

    @MainActor
    private static func connectActiveNotify(
        toggle: GTKSwitch,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable () -> Void,
        submitter: GTKSignalOperationSubmitter?,
        diagnostics: OpaquePointer? = nil
    ) -> GTKSignalConnection? {
        guard runtime.isActive else { return nil }
        return runtime.withValidatedMainActor {
            let context = GTKSignalCallbackContext(runtime: runtime, callback: callback)
            let retainedContext = Unmanaged.passRetained(context).toOpaque()
            let nativeToggle = OpaquePointer(toggle.widgetPointer)
            guard let state = ultra_gtk_signal_connect_notify_active(
                nativeToggle,
                cCallback,
                retainedContext,
                cContextDestroy,
                diagnostics
            ) else {
                return nil
            }
            return GTKSignalConnection(
                state: state,
                runtime: runtime,
                submitter: submitter
            )
        }
    }

    public func disconnect() {
        lock.lock()
        guard disconnectState == .active else {
            lock.unlock()
            return
        }
        let useInjectedSubmitter = submitter != nil
        if !useInjectedSubmitter {
            disconnectState = .terminalOwned
        }
        lock.unlock()

        runtime.withValidatedMainActor {
            if useInjectedSubmitter {
                submitAsyncDisconnect(releaseWrapperOwner: false)
            } else {
                ultra_gtk_signal_disconnect_now(state)
            }
        }
    }

    private func markTerminalOwned() {
        lock.lock()
        disconnectState = .terminalOwned
        lock.unlock()
    }

    private func restoreRetryableActiveState() {
        lock.lock()
        disconnectState = .active
        lock.unlock()
    }

    private func submitAsyncDisconnect(releaseWrapperOwner: Bool = true) {
        let beginResult = ultra_gtk_signal_begin_async_disconnect(state)
        switch beginResult {
        case ULTRA_GTK_SIGNAL_ASYNC_DISCONNECT_ACQUIRED:
            let stateToken = GTKSignalStateToken(state)
            let lease = GTKOwnedOperationLease { [stateToken] in
                ultra_gtk_signal_release_pending_lease(stateToken.raw)
            }
            let operation = GTKOwnedOperation(
                generation: runtime.generation,
                lease: lease,
                body: { [stateToken] in
                    ultra_gtk_signal_execute_pending_disconnect(stateToken.raw)
                }
            )
            let result = submitter?(operation) ?? runtime.submit(operation)
            switch result {
            case .accepted:
                markTerminalOwned()
                if releaseWrapperOwner {
                    ultra_gtk_signal_release_wrapper_owner(state)
                }
            case .rejected:
                let restored = ultra_gtk_signal_rollback_registration(state)
                lease.releaseExactlyOnce()
                if restored != 0 {
                    restoreRetryableActiveState()
                } else {
                    markTerminalOwned()
                }
                if releaseWrapperOwner {
                    ultra_gtk_signal_release_wrapper_owner(state)
                }
            }
        case ULTRA_GTK_SIGNAL_ASYNC_DISCONNECT_COALESCED:
            markTerminalOwned()
            if releaseWrapperOwner {
                ultra_gtk_signal_release_wrapper_owner(state)
            }
        case ULTRA_GTK_SIGNAL_ASYNC_DISCONNECT_NO_WORK:
            markTerminalOwned()
            if releaseWrapperOwner {
                ultra_gtk_signal_release_wrapper_owner(state)
            }
        default:
            markTerminalOwned()
            if releaseWrapperOwner {
                ultra_gtk_signal_release_wrapper_owner(state)
            }
        }
    }

    deinit {
        lock.lock()
        let disconnectState = self.disconnectState
        lock.unlock()

        if disconnectState == .terminalOwned {
            ultra_gtk_signal_release_wrapper_owner(state)
        } else {
            submitAsyncDisconnect()
        }
    }
}

#endif
