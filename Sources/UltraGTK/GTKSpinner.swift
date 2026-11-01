#if os(Linux)

import UltraCGTK

@MainActor
open class GTKSpinner: GTKView {
    // Same-address typed view of the one native object this wrapper already owns; it must never
    // create, retain or store a second native reference.
    private var spinnerPointer: OpaquePointer {
        OpaquePointer(rawPointer)
    }

    public override init() {
        guard let raw = gtk_spinner_new() else { fatalError("GTK spinner construction returned nil") }
        super.init(validatedNativeObject: UnsafeMutableRawPointer(raw), adoption: .gObjectRefSinkExactlyOnce)
    }

    public func start() {
        gtk_spinner_start(spinnerPointer)
    }

    public func stop() {
        gtk_spinner_stop(spinnerPointer)
    }

    public var isVisible: Bool {
        get { gtk_widget_get_visible(widgetPointer) != 0 }
        set { gtk_widget_set_visible(widgetPointer, newValue ? 1 : 0) }
    }
}

#endif
