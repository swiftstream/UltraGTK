#if os(Linux)

import Foundation
import UltraCGTK
import UltraGTKBridge

/// A narrow native graphics canvas used by Ultra's retained graphics host.
///
/// The class is public only so Ultra can expose a public `UGraphicsView` subclass while
/// preserving this exact one-widget `GTKView` identity. Construction and canvas-specific
/// operations stay in the Ultra SPI; this type owns no drawing model or application lifecycle.
@MainActor
open class GTKGraphicsCanvas: GTKView {
    package let lifecycleState = GTKGraphicsCanvasLifecycleState()
    private var nativeCallbackContext: GTKGraphicsCanvasNativeCallbackContext?
    @_spi(Ultra)
    public struct HostFacts: Sendable, Equatable {
        public let width: Int32
        public let height: Int32
        public let scaleFactor: Int32
        public let isMapped: Bool

        public init(width: Int32, height: Int32, scaleFactor: Int32, isMapped: Bool) {
            self.width = width
            self.height = height
            self.scaleFactor = scaleFactor
            self.isMapped = isMapped
        }
    }

    /// GTK 4.10 added the native GSK alpha-mask node required by this bounded renderer.
    /// Foundation clients remain buildable against older GTK; graphics construction
    /// fails explicitly when the linked headers/runtime do not provide that capability.
    @_spi(Ultra)
    public static var supportsBoundedGraphics: Bool {
        ultra_gtk_graphics_mask_node_supported() != 0
    }

    @_spi(Ultra)
    public init(width: Int32, height: Int32) {
        precondition(Thread.isMainThread, "GTK graphics canvas must be created on the GTK process-entry thread")
        precondition(width > 0 && height > 0, "GTK graphics canvas natural size must be positive")
        precondition(
            Self.supportsBoundedGraphics,
            "Ultra GTK graphics requires native GTK 4.10 GSK mask support"
        )
        guard let widget = ultra_gtk_graphics_canvas_new(width, height) else {
            fatalError("GTK graphics canvas construction failed")
        }
        super.init(
            validatedNativeObject: UnsafeMutableRawPointer(widget),
            adoption: .gObjectRefSinkExactlyOnce
        )
        let callbackContext = GTKGraphicsCanvasNativeCallbackContext(state: lifecycleState)
        lifecycleState.bind(callbackContext: callbackContext)
        nativeCallbackContext = callbackContext
        let retainedContext = Unmanaged.passRetained(callbackContext).toOpaque()
        let installed = ultra_gtk_graphics_canvas_set_callback(
            UnsafeMutableRawPointer(widget).assumingMemoryBound(to: GtkWidget.self),
            gtkGraphicsCanvasNativeCallback,
            retainedContext,
            gtkGraphicsCanvasNativeContextDestroy
        )
        guard installed != 0 else {
            Unmanaged<GTKGraphicsCanvasNativeCallbackContext>.fromOpaque(retainedContext).release()
            fatalError("GTK graphics canvas lifecycle callback installation failed")
        }
    }

    @_spi(Ultra)
    public var hostFacts: HostFacts {
        lifecycleState.assertNativeOwner()
        return withNativeWidget { native in
            let widget = UnsafeMutableRawPointer(native).assumingMemoryBound(to: GtkWidget.self)
            return HostFacts(
                width: gtk_widget_get_width(widget),
                height: gtk_widget_get_height(widget),
                scaleFactor: gtk_widget_get_scale_factor(widget),
                isMapped: gtk_widget_get_mapped(widget) != 0
            )
        }
    }

    /// Replaces the canvas's one retained immutable GSK node. The argument is borrowed;
    /// the native widget takes exactly one reference before releasing its previous node.
    @_spi(Ultra)
    @discardableResult
    public func replaceRenderNode(_ borrowedNode: OpaquePointer?) -> Bool {
        lifecycleState.assertNativeOwner()
        guard !lifecycleState.isDisposed else { return false }
        return withNativeWidget { native in
            ultra_gtk_graphics_canvas_replace_render_node(
                UnsafeMutableRawPointer(native).assumingMemoryBound(to: GtkWidget.self),
                borrowedNode
            ) != 0
        }
    }
}

#endif
