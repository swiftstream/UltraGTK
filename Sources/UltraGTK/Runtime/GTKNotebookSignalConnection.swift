#if os(Linux)

import Foundation
import UltraCGTK
import UltraGTKBridge

private final class GTKNotebookSignalCallbackContext: @unchecked Sendable {
    typealias PageCallback = @MainActor @Sendable (OpaquePointer, UInt32) -> Void
    typealias CreateWindowCallback = @MainActor @Sendable (OpaquePointer) -> GTKNotebook?
    typealias CloseRequestCallback = @MainActor @Sendable () -> Bool

    let runtime: GTKMainActorRuntime
    let pageCallback: PageCallback?
    let createWindowCallback: CreateWindowCallback?
    let closeRequestCallback: CloseRequestCallback?

    init(
        runtime: GTKMainActorRuntime,
        pageCallback: PageCallback? = nil,
        createWindowCallback: CreateWindowCallback? = nil,
        closeRequestCallback: CloseRequestCallback? = nil
    ) {
        self.runtime = runtime
        self.pageCallback = pageCallback
        self.createWindowCallback = createWindowCallback
        self.closeRequestCallback = closeRequestCallback
    }
}

private final class GTKNotebookSignalStateToken: @unchecked Sendable {
    let raw: OpaquePointer

    init(_ raw: OpaquePointer) {
        self.raw = raw
    }
}

private final class GTKNotebookSignalDestination: @unchecked Sendable {
    let nativePointer: OpaquePointer?

    init(_ nativePointer: OpaquePointer?) {
        self.nativePointer = nativePointer
    }
}

private final class GTKNotebookBorrowedPage: @unchecked Sendable {
    let pointer: OpaquePointer

    init(_ pointer: OpaquePointer) {
        self.pointer = pointer
    }
}

private enum GTKNotebookSignalKind {
    case pageAdded
    case pageRemoved
    case pageReordered
    case switchPage
}

private enum GTKNotebookSignalDisconnectState {
    case active
    case terminalOwned
}

/// Owns one typed native GTK notebook or window signal connection.
public final class GTKNotebookSignalConnection: @unchecked Sendable {
    private let state: OpaquePointer
    private let runtime: GTKMainActorRuntime
    private let lock = NSLock()
    private var disconnectState = GTKNotebookSignalDisconnectState.active

    private static let pageSignalCallback: UltraGTKNotebookPageSignalCallback = {
        rawContext, page, pageNumber in
        guard let rawContext, let page else { return }
        let context = Unmanaged<GTKNotebookSignalCallbackContext>
            .fromOpaque(rawContext)
            .takeUnretainedValue()
        guard let callback = context.pageCallback else { return }
        let borrowedPage = GTKNotebookBorrowedPage(OpaquePointer(page))
        context.runtime.withValidatedMainActor {
            guard context.runtime.isActive else { return }
            callback(borrowedPage.pointer, pageNumber)
        }
    }

    private static let createWindowCallback: UltraGTKNotebookCreateWindowCallback = {
        rawContext, page in
        guard let rawContext, let page else { return nil }
        let context = Unmanaged<GTKNotebookSignalCallbackContext>
            .fromOpaque(rawContext)
            .takeUnretainedValue()
        guard let callback = context.createWindowCallback else { return nil }
        let borrowedPage = GTKNotebookBorrowedPage(OpaquePointer(page))
        let destination = context.runtime.withValidatedMainActor {
            guard context.runtime.isActive,
                  let destination = callback(borrowedPage.pointer) else {
                return GTKNotebookSignalDestination(nil)
            }
            // The returned pointer is borrowed by GTK. The caller must keep the destination
            // wrapper alive through native consumption of this signal result.
            return GTKNotebookSignalDestination(destination.withNativeNotebook { $0 })
        }
        return destination.nativePointer
    }

    private static let closeRequestCallback: UltraGTKWindowCloseRequestCallback = { rawContext in
        guard let rawContext else { return 0 }
        let context = Unmanaged<GTKNotebookSignalCallbackContext>
            .fromOpaque(rawContext)
            .takeUnretainedValue()
        guard let callback = context.closeRequestCallback else { return 0 }
        return context.runtime.withValidatedMainActor {
            guard context.runtime.isActive else { return 0 }
            return callback() ? 1 : 0
        }
    }

    private static let contextDestroy: UltraGTKNotebookSignalContextDestroy = { rawContext in
        guard let rawContext else { return }
        Unmanaged<GTKNotebookSignalCallbackContext>
            .fromOpaque(rawContext)
            .release()
    }

    private init(state: OpaquePointer, runtime: GTKMainActorRuntime) {
        self.state = state
        self.runtime = runtime
    }

    @MainActor
    public static func connectPageAdded(
        to notebook: GTKNotebook,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable (OpaquePointer, UInt32) -> Void
    ) -> GTKNotebookSignalConnection? {
        connectPageSignal(to: notebook, runtime: runtime, callback: callback, kind: .pageAdded)
    }

    @MainActor
    public static func connectPageRemoved(
        to notebook: GTKNotebook,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable (OpaquePointer, UInt32) -> Void
    ) -> GTKNotebookSignalConnection? {
        connectPageSignal(to: notebook, runtime: runtime, callback: callback, kind: .pageRemoved)
    }

    @MainActor
    public static func connectPageReordered(
        to notebook: GTKNotebook,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable (OpaquePointer, UInt32) -> Void
    ) -> GTKNotebookSignalConnection? {
        connectPageSignal(to: notebook, runtime: runtime, callback: callback, kind: .pageReordered)
    }

    @MainActor
    public static func connectSwitchPage(
        to notebook: GTKNotebook,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable (OpaquePointer, UInt32) -> Void
    ) -> GTKNotebookSignalConnection? {
        connectPageSignal(to: notebook, runtime: runtime, callback: callback, kind: .switchPage)
    }

    @MainActor
    public static func connectCreateWindow(
        to notebook: GTKNotebook,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable (OpaquePointer) -> GTKNotebook?
    ) -> GTKNotebookSignalConnection? {
        guard runtime.isActive else { return nil }
        return runtime.withValidatedMainActor {
            let context = GTKNotebookSignalCallbackContext(
                runtime: runtime,
                createWindowCallback: callback
            )
            let retainedContext = Unmanaged.passRetained(context).toOpaque()
            let state = notebook.withNativeNotebook {
                ultra_gtk_notebook_signal_connect_create_window(
                    $0,
                    createWindowCallback,
                    retainedContext,
                    contextDestroy
                )
            }
            guard let state else { return nil }
            return GTKNotebookSignalConnection(state: state, runtime: runtime)
        }
    }

    @MainActor
    public static func connectCloseRequest(
        to window: GTKWindow,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable () -> Bool
    ) -> GTKNotebookSignalConnection? {
        guard runtime.isActive else { return nil }
        return runtime.withValidatedMainActor {
            let context = GTKNotebookSignalCallbackContext(
                runtime: runtime,
                closeRequestCallback: callback
            )
            let retainedContext = Unmanaged.passRetained(context).toOpaque()
            let state = ultra_gtk_notebook_signal_connect_close_request(
                ultra_gtk_cast_window(window.widgetPointer),
                closeRequestCallback,
                retainedContext,
                contextDestroy
            )
            guard let state else { return nil }
            return GTKNotebookSignalConnection(state: state, runtime: runtime)
        }
    }

    public func disconnect() {
        lock.lock()
        guard disconnectState == .active else {
            lock.unlock()
            return
        }
        disconnectState = .terminalOwned
        lock.unlock()

        runtime.withValidatedMainActor {
            ultra_gtk_notebook_signal_disconnect_now(state)
        }
    }

    @MainActor
    private static func connectPageSignal(
        to notebook: GTKNotebook,
        runtime: GTKMainActorRuntime,
        callback: @escaping GTKNotebookSignalCallbackContext.PageCallback,
        kind: GTKNotebookSignalKind
    ) -> GTKNotebookSignalConnection? {
        guard runtime.isActive else { return nil }
        return runtime.withValidatedMainActor {
            let context = GTKNotebookSignalCallbackContext(runtime: runtime, pageCallback: callback)
            let retainedContext = Unmanaged.passRetained(context).toOpaque()
            let state = notebook.withNativeNotebook { pointer in
                switch kind {
                case .pageAdded:
                    ultra_gtk_notebook_signal_connect_page_added(
                        pointer,
                        pageSignalCallback,
                        retainedContext,
                        contextDestroy
                    )
                case .pageRemoved:
                    ultra_gtk_notebook_signal_connect_page_removed(
                        pointer,
                        pageSignalCallback,
                        retainedContext,
                        contextDestroy
                    )
                case .pageReordered:
                    ultra_gtk_notebook_signal_connect_page_reordered(
                        pointer,
                        pageSignalCallback,
                        retainedContext,
                        contextDestroy
                    )
                case .switchPage:
                    ultra_gtk_notebook_signal_connect_switch_page(
                        pointer,
                        pageSignalCallback,
                        retainedContext,
                        contextDestroy
                    )
                }
            }
            guard let state else { return nil }
            return GTKNotebookSignalConnection(state: state, runtime: runtime)
        }
    }

    private func markTerminalOwned() {
        lock.lock()
        disconnectState = .terminalOwned
        lock.unlock()
    }

    private func submitAsyncDisconnect() {
        let result = ultra_gtk_notebook_signal_begin_async_disconnect(state)
        switch result {
        case ULTRA_GTK_NOTEBOOK_SIGNAL_DISCONNECT_ACQUIRED:
            let stateToken = GTKNotebookSignalStateToken(state)
            let lease = GTKOwnedOperationLease { [stateToken] in
                ultra_gtk_notebook_signal_release_pending_lease(stateToken.raw)
            }
            let operation = GTKOwnedOperation(
                generation: runtime.generation,
                lease: lease,
                body: { [stateToken] in
                    ultra_gtk_notebook_signal_execute_pending_disconnect(stateToken.raw)
                }
            )
            let submission = runtime.submit(operation)
            if submission == .rejected {
                // Runtime invalidation still closes admission. Keep the emitter-owned state until
                // GTK destroys its handler, while releasing this operation's lease exactly once.
                _ = ultra_gtk_notebook_signal_rollback_registration(state)
                lease.releaseExactlyOnce()
            }
            markTerminalOwned()
            ultra_gtk_notebook_signal_release_wrapper_owner(state)
        case ULTRA_GTK_NOTEBOOK_SIGNAL_DISCONNECT_COALESCED,
             ULTRA_GTK_NOTEBOOK_SIGNAL_DISCONNECT_NO_WORK:
            markTerminalOwned()
            ultra_gtk_notebook_signal_release_wrapper_owner(state)
        default:
            markTerminalOwned()
            ultra_gtk_notebook_signal_release_wrapper_owner(state)
        }
    }

    deinit {
        lock.lock()
        let disconnectState = self.disconnectState
        lock.unlock()

        if disconnectState == .terminalOwned {
            ultra_gtk_notebook_signal_release_wrapper_owner(state)
        } else {
            submitAsyncDisconnect()
        }
    }
}

#endif
