#if os(Linux)

import Foundation
import UltraCGTK
import UltraGTKBridge

@_spi(Ultra)
public enum GTKGraphicsCanvasEvent: Int32, Sendable {
    case mapped = 1
    case unmapped = 2
    case allocated = 3
    case scaleChanged = 4
    case disposed = 5
}

@MainActor
package final class GTKGraphicsCanvasLifecycleState {
    private weak var runtime: GTKMainActorRuntime?
    private weak var attachment: GTKGraphicsAttachmentLease?
    private weak var callbackContext: GTKGraphicsCanvasNativeCallbackContext?
    private var finalizationHandler: (@MainActor @Sendable () -> Void)?
    private var disposed = false

    var isDisposed: Bool { disposed }

    func assertNativeOwner() {
        if let runtime {
            runtime.withValidatedMainActor {}
        } else {
            MainActor.preconditionIsolated()
            precondition(Thread.isMainThread, "Unattached GTK graphics canvas used off its GTK owner")
        }
    }

    func bind(callbackContext: GTKGraphicsCanvasNativeCallbackContext) {
        self.callbackContext = callbackContext
    }

    func setFinalizationHandler(_ handler: @escaping @MainActor @Sendable () -> Void) {
        precondition(!disposed, "Cannot install a finalizer on a disposed GTK graphics canvas")
        precondition(finalizationHandler == nil, "GTK graphics canvas finalizer may be installed once")
        finalizationHandler = handler
    }

    func attach(runtime: GTKMainActorRuntime, lease: GTKGraphicsAttachmentLease) {
        precondition(!disposed, "Cannot attach a disposed GTK graphics canvas")
        precondition(self.attachment == nil, "GTK graphics canvas already has an active attachment")
        self.runtime = runtime
        self.attachment = lease
        callbackContext?.runtime = runtime
    }

    func retire(_ lease: GTKGraphicsAttachmentLease) {
        guard attachment === lease else { return }
        attachment = nil
        runtime = nil
        callbackContext?.runtime = nil
    }

    func deliver(
        event: GTKGraphicsCanvasEvent,
        width: Int32,
        height: Int32,
        scaleFactor: Int32,
        isMapped: Bool
    ) {
        guard !disposed else { return }
        let facts = GTKGraphicsCanvas.HostFacts(
            width: width,
            height: height,
            scaleFactor: scaleFactor,
            isMapped: isMapped
        )
        if event == .disposed {
            disposed = true
            let attachment = self.attachment
            self.attachment = nil
            runtime = nil
            callbackContext?.runtime = nil
            attachment?._canvasDisposed()
            let finalizer = finalizationHandler
            finalizationHandler = nil
            finalizer?()
            return
        }
        attachment?._nativeEvent(event, facts: facts)
    }
}

package final class GTKGraphicsCanvasNativeCallbackContext: @unchecked Sendable {
    let state: GTKGraphicsCanvasLifecycleState
    weak var runtime: GTKMainActorRuntime?

    init(state: GTKGraphicsCanvasLifecycleState) {
        self.state = state
    }
}

private final class GTKGraphicsFrameCallbackContext: @unchecked Sendable {
    weak var runtime: GTKMainActorRuntime?
    weak var attachment: GTKGraphicsAttachmentLease?
    let registrationIdentity: UInt64

    init(
        runtime: GTKMainActorRuntime,
        attachment: GTKGraphicsAttachmentLease,
        registrationIdentity: UInt64
    ) {
        self.runtime = runtime
        self.attachment = attachment
        self.registrationIdentity = registrationIdentity
    }
}

package let gtkGraphicsCanvasNativeCallback: @convention(c) (
    UnsafeMutablePointer<GtkWidget>?,
    Int32,
    Int32,
    Int32,
    Int32,
    Int32,
    UnsafeMutableRawPointer?
) -> Void = { _, rawEvent, width, height, scaleFactor, mapped, rawContext in
    guard let rawContext,
          let event = GTKGraphicsCanvasEvent(rawValue: rawEvent) else { return }
    let context = Unmanaged<GTKGraphicsCanvasNativeCallbackContext>
        .fromOpaque(rawContext)
        .takeUnretainedValue()
    if let runtime = context.runtime {
        runtime.withValidatedMainActor {
            context.state.deliver(
                event: event,
                width: width,
                height: height,
                scaleFactor: scaleFactor,
                isMapped: mapped != 0
            )
        }
    } else if event == .disposed {
        precondition(Thread.isMainThread, "Unattached GTK graphics canvas disposed off its GTK owner")
        MainActor.assumeIsolated {
            context.state.deliver(
                event: event,
                width: width,
                height: height,
                scaleFactor: scaleFactor,
                isMapped: mapped != 0
            )
        }
    }
}

package let gtkGraphicsCanvasNativeContextDestroy: @convention(c) (
    UnsafeMutableRawPointer?
) -> Void = { rawContext in
    guard let rawContext else { return }
    Unmanaged<GTKGraphicsCanvasNativeCallbackContext>.fromOpaque(rawContext).release()
}

package let gtkGraphicsFrameTickCallback: @convention(c) (
    UnsafeMutablePointer<GtkWidget>?,
    UnsafeMutableRawPointer?
) -> gboolean = { widget, rawContext in
    guard let widget, let rawContext else { return 0 }
    let context = Unmanaged<GTKGraphicsFrameCallbackContext>
        .fromOpaque(rawContext)
        .takeUnretainedValue()
    guard let runtime = context.runtime else { return 0 }
    let widgetAddress = UInt(bitPattern: UnsafeMutableRawPointer(widget))
    return runtime.withValidatedMainActor {
        context.attachment?._frameTick(
            widgetAddress: widgetAddress,
            registrationIdentity: context.registrationIdentity
        ) == true ? 1 : 0
    }
}

package let gtkGraphicsFrameContextDestroy: @convention(c) (
    UnsafeMutableRawPointer?
) -> Void = { rawContext in
    guard let rawContext else { return }
    Unmanaged<GTKGraphicsFrameCallbackContext>.fromOpaque(rawContext).release()
}

/// A runtime-owned callback and frame-clock attachment for one native graphics canvas.
///
/// Its owner is weak. The runtime registry and native tick context pin only the lease while
/// their respective registrations are active; retirement is always performed on the
/// process-entry owner and invalidates callbacks before native teardown.
@_spi(Ultra)
@MainActor
public final class GTKGraphicsAttachmentLease: @unchecked Sendable {
    private struct FrameTickRegistration {
        let identity: UInt64
        let identifier: UInt32
    }

    package let identifier = UUID()
    private weak var runtime: GTKMainActorRuntime?
    private weak var canvas: GTKGraphicsCanvas?
    private let generation: GTKRuntimeGeneration
    private let lifecycleHandler: @MainActor @Sendable (
        GTKGraphicsCanvasEvent,
        GTKGraphicsCanvas.HostFacts
    ) -> Void
    private let frameHandler: @MainActor @Sendable (GTKGraphicsCanvas.HostFacts) -> Bool
    private let runtimeShutdownHandler: @MainActor @Sendable () -> Void
    private let canvasDisposedHandler: @MainActor @Sendable () -> Void
    private var active = true
    private var nextFrameTickIdentity: UInt64 = 0
    private var frameTickRegistration: FrameTickRegistration?

    package init(
        runtime: GTKMainActorRuntime,
        canvas: GTKGraphicsCanvas,
        lifecycleHandler: @escaping @MainActor @Sendable (
            GTKGraphicsCanvasEvent,
            GTKGraphicsCanvas.HostFacts
        ) -> Void,
        frameHandler: @escaping @MainActor @Sendable (GTKGraphicsCanvas.HostFacts) -> Bool,
        runtimeShutdownHandler: @escaping @MainActor @Sendable () -> Void,
        canvasDisposedHandler: @escaping @MainActor @Sendable () -> Void
    ) {
        self.runtime = runtime
        self.canvas = canvas
        self.generation = runtime.generation
        self.lifecycleHandler = lifecycleHandler
        self.frameHandler = frameHandler
        self.runtimeShutdownHandler = runtimeShutdownHandler
        self.canvasDisposedHandler = canvasDisposedHandler
    }

    @_spi(Ultra)
    public var isActive: Bool { active && generation.isActive && (runtime?.isActive ?? false) }

    /// Requests one native frame-clock turn. A mapped canvas keeps exactly one tick
    /// registration; a parked or unmapped canvas has none.
    @_spi(Ultra)
    @discardableResult
    public func requestFrame() -> Bool {
        guard active,
              let runtime,
              runtime.isActive,
              generation.isActive,
              let canvas else { return false }
        return runtime.withValidatedMainActor {
            let facts = canvas.hostFacts
            guard facts.isMapped, facts.width > 0, facts.height > 0 else { return false }
            guard frameTickRegistration == nil else { return true }

            nextFrameTickIdentity &+= 1
            let registrationIdentity = nextFrameTickIdentity
            let context = GTKGraphicsFrameCallbackContext(
                runtime: runtime,
                attachment: self,
                registrationIdentity: registrationIdentity
            )
            let retainedContext = Unmanaged.passRetained(context).toOpaque()
            let identifier = canvas.withNativeWidget { native in
                ultra_gtk_graphics_canvas_add_tick_callback(
                    UnsafeMutableRawPointer(native).assumingMemoryBound(to: GtkWidget.self),
                    gtkGraphicsFrameTickCallback,
                    retainedContext,
                    gtkGraphicsFrameContextDestroy
                )
            }
            guard identifier != 0 else { return false }
            frameTickRegistration = FrameTickRegistration(
                identity: registrationIdentity,
                identifier: identifier
            )
            return true
        }
    }

    /// Stops a parked frame-clock registration immediately on the process-entry owner.
    @_spi(Ultra)
    public func parkFrame() {
        guard active, let runtime else { return }
        runtime.withValidatedMainActor {
            stopFrameTick()
        }
    }

    /// Permanently retires this runtime attachment. The view and CALayer remain reusable.
    @_spi(Ultra)
    public func retire() {
        retire(notifyRuntimeShutdown: false, canvasDisposed: false)
    }

    package func _runtimeShutdown() {
        retire(notifyRuntimeShutdown: true, canvasDisposed: false)
    }

    package func _canvasDisposed() {
        retire(notifyRuntimeShutdown: false, canvasDisposed: true)
    }

    fileprivate func _nativeEvent(
        _ event: GTKGraphicsCanvasEvent,
        facts: GTKGraphicsCanvas.HostFacts
    ) {
        guard active, generation.isActive, runtime?.isActive == true else { return }
        if event == .unmapped ||
            (event == .allocated && (facts.width <= 0 || facts.height <= 0)) {
            stopFrameTick()
        }
        lifecycleHandler(event, facts)
    }

    fileprivate func _frameTick(
        widgetAddress: UInt,
        registrationIdentity: UInt64
    ) -> Bool {
        guard frameTickRegistration?.identity == registrationIdentity else { return false }
        guard active,
              generation.isActive,
              let runtime,
              runtime.isActive,
              let canvas,
              canvas.withNativeWidget({ UInt(bitPattern: UnsafeMutableRawPointer($0)) })
                == widgetAddress else {
            frameTickRegistration = nil
            return false
        }
        let facts = canvas.hostFacts
        guard facts.isMapped, facts.width > 0, facts.height > 0 else {
            frameTickRegistration = nil
            return false
        }
        let keep = frameHandler(facts)
        // The handler may park this registration and install a successor on the same
        // lease. The old callback's epilogue must never clear that successor.
        guard frameTickRegistration?.identity == registrationIdentity else { return false }
        guard active, generation.isActive, runtime.isActive, keep else {
            frameTickRegistration = nil
            return false
        }
        return true
    }

    private func retire(notifyRuntimeShutdown: Bool, canvasDisposed: Bool) {
        guard active else { return }
        if let runtime {
            runtime.withValidatedMainActor {
                retireOnOwner(notifyRuntimeShutdown: notifyRuntimeShutdown, canvasDisposed: canvasDisposed)
            }
        } else {
            precondition(canvasDisposed, "An active GTK graphics attachment lost its runtime before retirement")
            retireOnOwner(notifyRuntimeShutdown: notifyRuntimeShutdown, canvasDisposed: true)
        }
    }

    private func retireOnOwner(notifyRuntimeShutdown: Bool, canvasDisposed: Bool) {
        guard active else { return }
        active = false
        let canvas = self.canvas
        if !canvasDisposed {
            stopFrameTick()
        } else {
            frameTickRegistration = nil
        }
        canvas?._lifecycleState.retire(self)
        let runtime = self.runtime
        self.canvas = nil
        self.runtime = nil
        runtime?.retireGraphicsAttachment(identifier)
        if notifyRuntimeShutdown {
            runtimeShutdownHandler()
        }
        if canvasDisposed {
            canvasDisposedHandler()
        }
    }

    private func stopFrameTick() {
        guard let registration = frameTickRegistration else { return }
        // Revoke this exact identity before native cancellation can reenter its callback.
        frameTickRegistration = nil
        guard let canvas else { return }
        canvas.withNativeWidget { native in
            ultra_gtk_graphics_canvas_remove_tick_callback(
                UnsafeMutableRawPointer(native).assumingMemoryBound(to: GtkWidget.self),
                registration.identifier
            )
        }
    }
}

extension GTKGraphicsCanvas {
    @_spi(Ultra)
    public func installFinalizationHandler(
        _ handler: @escaping @MainActor @Sendable () -> Void
    ) {
        _lifecycleState.setFinalizationHandler(handler)
    }
}

private extension GTKGraphicsCanvas {
    var _lifecycleState: GTKGraphicsCanvasLifecycleState { lifecycleState }
}

extension GTKMainActorRuntime {
    @_spi(Ultra)
    @MainActor
    public func installGraphicsAttachment(
        on canvas: GTKGraphicsCanvas,
        lifecycleHandler: @escaping @MainActor @Sendable (
            GTKGraphicsCanvasEvent,
            GTKGraphicsCanvas.HostFacts
        ) -> Void,
        frameHandler: @escaping @MainActor @Sendable (GTKGraphicsCanvas.HostFacts) -> Bool,
        runtimeShutdownHandler: @escaping @MainActor @Sendable () -> Void,
        canvasDisposedHandler: @escaping @MainActor @Sendable () -> Void
    ) -> GTKGraphicsAttachmentLease? {
        guard isActive else { return nil }
        return withValidatedMainActor {
            guard isActive, !canvas.lifecycleState.isDisposed else { return nil }
            let lease = GTKGraphicsAttachmentLease(
                runtime: self,
                canvas: canvas,
                lifecycleHandler: lifecycleHandler,
                frameHandler: frameHandler,
                runtimeShutdownHandler: runtimeShutdownHandler,
                canvasDisposedHandler: canvasDisposedHandler
            )
            guard registerGraphicsAttachment(lease) else { return nil }
            canvas.lifecycleState.attach(runtime: self, lease: lease)
            return lease
        }
    }
}

#endif
