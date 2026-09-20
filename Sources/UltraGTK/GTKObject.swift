#if os(Linux)

import UltraCGTK
import UltraGTKBridge

package enum GTKNativeOwnershipAdoption {
    case adoptExactlyOneOwnedNativeRef
    case gObjectRefExactlyOnce
    case gObjectRefSinkExactlyOnce
}

package class GTKOwnedNativeObject {
    private let rawObject: UnsafeMutableRawPointer

    package init(rawObject: UnsafeMutableRawPointer, adoption: GTKNativeOwnershipAdoption) {
        switch adoption {
        case .adoptExactlyOneOwnedNativeRef:
            break
        case .gObjectRefExactlyOnce:
            _ = g_object_ref(rawObject)
        case .gObjectRefSinkExactlyOnce:
            _ = g_object_ref_sink(rawObject)
        }
        self.rawObject = rawObject
    }

    deinit { g_object_unref(rawObject) }
}

final class GTKNativeReference {
    let address: UInt

    init(nativeObject: UnsafeMutableRawPointer, adoption: GTKNativeOwnershipAdoption) {
        switch adoption {
        case .adoptExactlyOneOwnedNativeRef:
            break
        case .gObjectRefExactlyOnce:
            _ = g_object_ref(nativeObject)
        case .gObjectRefSinkExactlyOnce:
            _ = g_object_ref_sink(nativeObject)
        }
        address = UInt(bitPattern: nativeObject)
    }

    var rawPointer: UnsafeMutableRawPointer {
        UnsafeMutableRawPointer(bitPattern: address)!
    }

    deinit { g_object_unref(rawPointer) }
}

open class GTKObject {
    private let reference: GTKNativeReference

    package init(validatedNativeObject: UnsafeMutableRawPointer, adoption: GTKNativeOwnershipAdoption) {
        self.reference = GTKNativeReference(nativeObject: validatedNativeObject, adoption: adoption)
    }

    public func withNativeObject<Result>(_ body: (OpaquePointer) throws -> Result) rethrows -> Result {
        try body(OpaquePointer(reference.rawPointer))
    }

    package var rawPointer: UnsafeMutableRawPointer { reference.rawPointer }
    package var widgetPointer: UnsafeMutablePointer<GtkWidget> { reference.rawPointer.assumingMemoryBound(to: GtkWidget.self) }
}

#endif
