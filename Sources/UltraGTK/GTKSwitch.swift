#if os(Linux)

import UltraCGTK

@MainActor
open class GTKSwitch: GTKView {
    // Same-address typed view of the one native object this wrapper already owns; it must never
    // create, retain or store a second native reference.
    private var switchPointer: OpaquePointer {
        OpaquePointer(rawPointer)
    }

    public override init() {
        guard let raw = gtk_switch_new() else { fatalError("GTK switch construction returned nil") }
        super.init(validatedNativeObject: UnsafeMutableRawPointer(raw), adoption: .gObjectRefSinkExactlyOnce)
    }

    public var isActive: Bool {
        get { gtk_switch_get_active(switchPointer) != 0 }
        set { gtk_switch_set_active(switchPointer, newValue ? 1 : 0) }
    }
}

#endif
