#if os(Linux)

import UltraCGTK
import UltraGTKBridge

@MainActor
open class GTKView: GTKObject {
    package override init(validatedNativeObject: UnsafeMutableRawPointer, adoption: GTKNativeOwnershipAdoption) {
        super.init(validatedNativeObject: validatedNativeObject, adoption: adoption)
    }

    public init?(
        adoptingOwnedNativeWidget nativeObject: OpaquePointer
    ) {
        let raw = UnsafeMutableRawPointer(nativeObject)
        guard ultra_gtk_is_widget(raw) != 0 else { return nil }
        super.init(validatedNativeObject: raw, adoption: .adoptExactlyOneOwnedNativeRef)
    }

    public init?(
        retainingBorrowedNativeWidget nativeObject: OpaquePointer
    ) {
        let raw = UnsafeMutableRawPointer(nativeObject)
        guard ultra_gtk_is_widget(raw) != 0 else { return nil }
        super.init(validatedNativeObject: raw, adoption: .gObjectRefExactlyOnce)
    }

    public init?(
        sinkingFloatingNativeWidget nativeObject: OpaquePointer
    ) {
        let raw = UnsafeMutableRawPointer(nativeObject)
        guard ultra_gtk_is_widget(raw) != 0 else { return nil }
        super.init(validatedNativeObject: raw, adoption: .gObjectRefSinkExactlyOnce)
    }

    public init() {
        guard let raw = ultra_gtk_widget_new_box() else { fatalError("GTK widget construction returned nil") }
        super.init(validatedNativeObject: UnsafeMutableRawPointer(raw), adoption: .gObjectRefSinkExactlyOnce)
    }

    public func withNativeWidget<Result>(_ body: (OpaquePointer) throws -> Result) rethrows -> Result {
        try withNativeObject(body)
    }
}

@MainActor
open class GTKButton: GTKView {
    public init(_ label: String) {
        let raw = label.withCString { ultra_gtk_button_new($0) }
        guard let raw else { fatalError("GTK button construction returned nil") }
        super.init(validatedNativeObject: UnsafeMutableRawPointer(raw), adoption: .gObjectRefSinkExactlyOnce)
    }

    public init?(
        adoptingOwnedNativeButton nativeObject: OpaquePointer
    ) {
        let raw = UnsafeMutableRawPointer(nativeObject)
        guard ultra_gtk_is_button(raw) != 0 else { return nil }
        super.init(validatedNativeObject: raw, adoption: .adoptExactlyOneOwnedNativeRef)
    }

    public init?(
        retainingBorrowedNativeButton nativeObject: OpaquePointer
    ) {
        let raw = UnsafeMutableRawPointer(nativeObject)
        guard ultra_gtk_is_button(raw) != 0 else { return nil }
        super.init(validatedNativeObject: raw, adoption: .gObjectRefExactlyOnce)
    }

    public init?(
        sinkingFloatingNativeButton nativeObject: OpaquePointer
    ) {
        let raw = UnsafeMutableRawPointer(nativeObject)
        guard ultra_gtk_is_button(raw) != 0 else { return nil }
        super.init(validatedNativeObject: raw, adoption: .gObjectRefSinkExactlyOnce)
    }

    public var label: String {
        get { String(cString: ultra_gtk_button_get_label(widgetPointer)) }
        set { newValue.withCString { ultra_gtk_button_set_label(widgetPointer, $0) } }
    }

    public func withNativeButton<Result>(_ body: (OpaquePointer) throws -> Result) rethrows -> Result {
        try withNativeWidget(body)
    }
}

@MainActor
open class GTKLabel: GTKView {
    public init(_ text: String) {
        let raw = text.withCString { ultra_gtk_label_new($0) }
        guard let raw else { fatalError("GTK label construction returned nil") }
        super.init(validatedNativeObject: UnsafeMutableRawPointer(raw), adoption: .gObjectRefSinkExactlyOnce)
    }

    public init?(
        adoptingOwnedNativeLabel nativeObject: OpaquePointer
    ) {
        let raw = UnsafeMutableRawPointer(nativeObject)
        guard ultra_gtk_is_label(raw) != 0 else { return nil }
        super.init(validatedNativeObject: raw, adoption: .adoptExactlyOneOwnedNativeRef)
    }

    public init?(
        retainingBorrowedNativeLabel nativeObject: OpaquePointer
    ) {
        let raw = UnsafeMutableRawPointer(nativeObject)
        guard ultra_gtk_is_label(raw) != 0 else { return nil }
        super.init(validatedNativeObject: raw, adoption: .gObjectRefExactlyOnce)
    }

    public init?(
        sinkingFloatingNativeLabel nativeObject: OpaquePointer
    ) {
        let raw = UnsafeMutableRawPointer(nativeObject)
        guard ultra_gtk_is_label(raw) != 0 else { return nil }
        super.init(validatedNativeObject: raw, adoption: .gObjectRefSinkExactlyOnce)
    }

    public var text: String {
        get { String(cString: ultra_gtk_label_get_text(widgetPointer)) }
        set { newValue.withCString { ultra_gtk_label_set_text(widgetPointer, $0) } }
    }
}

func _gtkEntryTextIsRepresentable(_ value: String) -> Bool {
    !value.utf8.contains(0)
}

@MainActor
open class GTKEntry: GTKView {
    public override init() {
        guard let raw = gtk_entry_new() else { fatalError("GTK entry construction returned nil") }
        super.init(validatedNativeObject: UnsafeMutableRawPointer(raw), adoption: .gObjectRefSinkExactlyOnce)
    }

    public init?(
        adoptingOwnedNativeEntry nativeObject: OpaquePointer
    ) {
        let raw = UnsafeMutableRawPointer(nativeObject)
        guard ultra_gtk_is_entry(raw) != 0 else { return nil }
        super.init(validatedNativeObject: raw, adoption: .adoptExactlyOneOwnedNativeRef)
    }

    public init?(
        retainingBorrowedNativeEntry nativeObject: OpaquePointer
    ) {
        let raw = UnsafeMutableRawPointer(nativeObject)
        guard ultra_gtk_is_entry(raw) != 0 else { return nil }
        super.init(validatedNativeObject: raw, adoption: .gObjectRefExactlyOnce)
    }

    public init?(
        sinkingFloatingNativeEntry nativeObject: OpaquePointer
    ) {
        let raw = UnsafeMutableRawPointer(nativeObject)
        guard ultra_gtk_is_entry(raw) != 0 else { return nil }
        super.init(validatedNativeObject: raw, adoption: .gObjectRefSinkExactlyOnce)
    }

    public var text: String {
        get {
            String(cString: gtk_editable_get_text(ultra_gtk_cast_editable(widgetPointer)))
        }
        set {
            precondition(
                _gtkEntryTextIsRepresentable(newValue),
                "GTKEntry text must not contain U+0000"
            )
            newValue.withCString {
                gtk_editable_set_text(ultra_gtk_cast_editable(widgetPointer), $0)
            }
        }
    }
}

public enum GTKBoxOrientation: Sendable { case horizontal, vertical }

@MainActor
open class GTKBox: GTKView {
    private var retainedChildren: [GTKView] = []

    public init(orientation: GTKBoxOrientation = .vertical, spacing: Int32 = 0) {
        let raw = gtk_box_new(orientation == .horizontal ? GTK_ORIENTATION_HORIZONTAL : GTK_ORIENTATION_VERTICAL, spacing)
        guard let raw else { fatalError("GTK box construction returned nil") }
        super.init(validatedNativeObject: UnsafeMutableRawPointer(raw), adoption: .gObjectRefSinkExactlyOnce)
    }

    public init?(
        adoptingOwnedNativeBox nativeObject: OpaquePointer
    ) {
        let raw = UnsafeMutableRawPointer(nativeObject)
        guard ultra_gtk_is_box(raw) != 0 else { return nil }
        super.init(validatedNativeObject: raw, adoption: .adoptExactlyOneOwnedNativeRef)
    }

    public init?(
        retainingBorrowedNativeBox nativeObject: OpaquePointer
    ) {
        let raw = UnsafeMutableRawPointer(nativeObject)
        guard ultra_gtk_is_box(raw) != 0 else { return nil }
        super.init(validatedNativeObject: raw, adoption: .gObjectRefExactlyOnce)
    }

    public init?(
        sinkingFloatingNativeBox nativeObject: OpaquePointer
    ) {
        let raw = UnsafeMutableRawPointer(nativeObject)
        guard ultra_gtk_is_box(raw) != 0 else { return nil }
        super.init(validatedNativeObject: raw, adoption: .gObjectRefSinkExactlyOnce)
    }

    public var spacing: Int32 {
        get { gtk_box_get_spacing(rawPointer.assumingMemoryBound(to: GtkBox.self)) }
        set { gtk_box_set_spacing(rawPointer.assumingMemoryBound(to: GtkBox.self), newValue) }
    }

    public func append(_ child: GTKView) {
        let childWidget = child.widgetPointer
        guard childWidget != widgetPointer else { return }
        guard !retainedChildren.contains(where: { $0 === child }) else { return }
        guard !retainedChildren.contains(where: { $0.widgetPointer == childWidget }) else { return }
        guard gtk_widget_get_parent(childWidget) == nil else { return }

        ultra_gtk_box_append(widgetPointer, childWidget)
        guard gtk_widget_get_parent(childWidget) == widgetPointer else { return }
        retainedChildren.append(child)
        _didAppendChild(child)
    }

    public func remove(_ child: GTKView) {
        guard retainedChildren.contains(where: { $0 === child }) else { return }
        let childWidget = child.widgetPointer
        guard gtk_widget_get_parent(childWidget) == widgetPointer else { return }

        ultra_gtk_box_remove(widgetPointer, childWidget)
        guard gtk_widget_get_parent(childWidget) != widgetPointer else { return }
        retainedChildren.removeAll { $0 === child }
        _didRemoveChild(child)
    }

    open func _didAppendChild(_ child: GTKView) {}

    open func _didRemoveChild(_ child: GTKView) {}

    public var children: [GTKView] { retainedChildren }
}

@MainActor
open class GTKWindow: GTKView {
    private var retainedChild: GTKView?

    public override init() {
        guard let raw = ultra_gtk_window_new() else { fatalError("GTK window construction returned nil") }
        super.init(validatedNativeObject: UnsafeMutableRawPointer(raw), adoption: .gObjectRefSinkExactlyOnce)
    }

    public init(application: GTKApplication) {
        let raw = ultra_gtk_application_window_new(application.nativeApplication)
        guard let raw else { fatalError("GTK application window construction returned nil") }
        super.init(validatedNativeObject: UnsafeMutableRawPointer(raw), adoption: .gObjectRefExactlyOnce)
    }

    public init?(
        adoptingOwnedNativeWindow nativeObject: OpaquePointer
    ) {
        let raw = UnsafeMutableRawPointer(nativeObject)
        guard ultra_gtk_is_window(raw) != 0 else { return nil }
        super.init(validatedNativeObject: raw, adoption: .adoptExactlyOneOwnedNativeRef)
    }

    public init?(
        retainingBorrowedNativeWindow nativeObject: OpaquePointer
    ) {
        let raw = UnsafeMutableRawPointer(nativeObject)
        guard ultra_gtk_is_window(raw) != 0 else { return nil }
        super.init(validatedNativeObject: raw, adoption: .gObjectRefExactlyOnce)
    }

    public init?(
        sinkingFloatingNativeWindow nativeObject: OpaquePointer
    ) {
        let raw = UnsafeMutableRawPointer(nativeObject)
        guard ultra_gtk_is_window(raw) != 0 else { return nil }
        super.init(validatedNativeObject: raw, adoption: .gObjectRefSinkExactlyOnce)
    }

    public var title: String? {
        get { ultra_gtk_window_get_title(widgetPointer).map(String.init(cString:)) }
        set { newValue?.withCString { ultra_gtk_window_set_title(widgetPointer, $0) } ?? ultra_gtk_window_set_title(widgetPointer, nil) }
    }

    public func setDefaultSize(width: Int32, height: Int32) {
        ultra_gtk_window_set_default_size(widgetPointer, width, height)
    }

    public func setChild(_ child: GTKView?) {
        ultra_gtk_window_set_child(widgetPointer, child?.widgetPointer)
        retainedChild = child
    }

    public func present() { ultra_gtk_window_present(widgetPointer) }
}

@MainActor
public final class GTKApplication {
    private let reference: GTKNativeReference
    private let applicationRuntime: GTKMainActorRuntime
    fileprivate var nativeApplication: UnsafeMutablePointer<GtkApplication> {
        reference.rawPointer.assumingMemoryBound(to: GtkApplication.self)
    }
    private var activationHandler: ((GTKApplication) -> Void)?
    private var retainedWindows: [GTKWindow] = []
    private var activateConnection: GTKSignalConnection?
    private var hasRun = false

    public init(applicationID: String = "com.uikitultra.experimental.ultragtk", nonUnique: Bool = true) {
        let flags: GApplicationFlags = nonUnique ? G_APPLICATION_NON_UNIQUE : G_APPLICATION_DEFAULT_FLAGS
        let raw = applicationID.withCString { gtk_application_new($0, flags) }
        guard let raw else { fatalError("GTK application construction returned nil") }
        applicationRuntime = GTKMainActorRuntime()
        reference = GTKNativeReference(nativeObject: UnsafeMutableRawPointer(raw), adoption: .adoptExactlyOneOwnedNativeRef)
        activateConnection = nil
    }

    public var runtime: GTKMainActorRuntime {
        applicationRuntime
    }

    deinit {
        if let activateConnection {
            MainActor.assumeIsolated {
                activateConnection.disconnect()
            }
        }
        activateConnection = nil
        applicationRuntime.shutdown()
    }

    public func onActivate(_ handler: @escaping (GTKApplication) -> Void) -> Self {
        activationHandler = handler
        return self
    }

    public func makeWindow() -> GTKWindow {
        let window = GTKWindow(application: self)
        retainedWindows.append(window)
        return window
    }

    public func run() -> Int32 {
        guard !hasRun else { return 0 }
        hasRun = true

        guard applicationRuntime.install() else {
            return -1
        }

        let application = UnsafeMutableRawPointer(nativeApplication)
            .assumingMemoryBound(to: GApplication.self)
        guard let connection = GTKSignalConnection.connectActivate(
            application: application,
            runtime: applicationRuntime,
            callback: { [weak self] in
                self?.handleActivate()
            }
        ) else {
            applicationRuntime.shutdown()
            return -1
        }
        activateConnection = connection

        let status = Int32(ultra_gtk_application_run(nativeApplication))
        activateConnection?.disconnect()
        activateConnection = nil
        return status
    }

    public func quit() { ultra_gtk_application_quit(nativeApplication) }

    private func handleActivate() { activationHandler?(self) }
}

#endif
