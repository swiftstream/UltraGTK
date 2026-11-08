#if os(Linux)

import UltraCGTK
import UltraGTKBridge

public enum GTKTextureError: Error, Sendable {
    case loadFailed(path: String, message: String)
}

public final class GTKTexture: GTKObject, @unchecked Sendable {
    // @unchecked Sendable is bounded to one immutable native payload: GdkTexture is immutable
    // and thread-safe, this wrapper exposes no mutation and its public surface cannot introduce
    // mutable GdkPaintable behavior.
    public init(contentsOfFile path: String) throws {
        var messageBuffer: UnsafeMutablePointer<CChar>?
        guard let nativeTexture = ultra_gtk_texture_new_from_local_file(path, &messageBuffer) else {
            let message = messageBuffer.map { String(cString: $0) } ?? ""
            ultra_gtk_free_string(messageBuffer)
            throw GTKTextureError.loadFailed(path: path, message: message)
        }
        ultra_gtk_free_string(messageBuffer)
        super.init(
            validatedNativeObject: nativeTexture,
            adoption: .adoptExactlyOneOwnedNativeRef
        )
    }

    public var width: Int {
        Int(ultra_gtk_texture_get_width(rawPointer))
    }

    public var height: Int {
        Int(ultra_gtk_texture_get_height(rawPointer))
    }

    public func withNativeTexture<Result>(_ body: (OpaquePointer) throws -> Result) rethrows -> Result {
        try withNativeObject(body)
    }
}

#endif
