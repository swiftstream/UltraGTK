#if os(Linux)

import UltraCGTK
import UltraGTKBridge

public enum GTKPictureContentFit: Sendable {
    case fill
    case contain
}

@MainActor
open class GTKPicture: GTKView {
    private var currentTexture: GTKTexture?

    public override init() {
        guard let raw = ultra_gtk_picture_new() else { fatalError("GTK picture construction returned nil") }
        super.init(validatedNativeObject: UnsafeMutableRawPointer(raw), adoption: .gObjectRefSinkExactlyOnce)
    }

    public convenience init(_ texture: GTKTexture?) {
        self.init()
        self.texture = texture
    }

    public var texture: GTKTexture? {
        get {
            currentTexture
        }
        set {
            // Ordering is load-bearing: the native payload is swapped first, so the outgoing
            // GdkTexture stays referenced by this GtkPicture until the Swift owner is replaced.
            if let texture = newValue {
                texture.withNativeTexture { native in
                    ultra_gtk_picture_set_paintable(widgetPointer, UnsafeMutableRawPointer(native))
                }
            } else {
                ultra_gtk_picture_set_paintable(widgetPointer, nil)
            }
            currentTexture = newValue
        }
    }

    public var contentFit: GTKPictureContentFit {
        get {
            ultra_gtk_picture_get_content_fit(widgetPointer) != 0 ? .contain : .fill
        }
        set {
            let encoded: Int32
            switch newValue {
            case .fill:
                encoded = 0
            case .contain:
                encoded = 1
            }
            ultra_gtk_picture_set_content_fit(widgetPointer, encoded)
        }
    }

    public var canShrink: Bool {
        get {
            ultra_gtk_picture_get_can_shrink(widgetPointer) != 0
        }
        set {
            ultra_gtk_picture_set_can_shrink(widgetPointer, newValue ? 1 : 0)
        }
    }

    public func withNativePicture<Result>(_ body: (OpaquePointer) throws -> Result) rethrows -> Result {
        try withNativeObject(body)
    }
}

#endif
