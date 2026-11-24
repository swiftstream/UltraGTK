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

    // Same-address typed view of the one native GtkEntry this wrapper already owns;
    // it must never create, retain or store a second native reference.
    private var entryPointer: UnsafeMutablePointer<GtkEntry> {
        rawPointer.assumingMemoryBound(to: GtkEntry.self)
    }

    /// Native GtkEntry text visibility: true shows ordinary contents,
    /// false enables the native secure/password display. Not widget visibility.
    public var isTextVisible: Bool {
        get { gtk_entry_get_visibility(entryPointer) != 0 }
        set { gtk_entry_set_visibility(entryPointer, newValue ? 1 : 0) }
    }
}

public enum GTKBoxOrientation: Sendable { case horizontal, vertical }

/// Outcome of walking the native parent chain that starts strictly above a given widget.
internal enum GTKNativeAncestry {
    /// The queried pointer appeared on the way up.
    case found
    /// The walk reached an unparented widget without ever matching the queried pointer.
    case unparented
    /// A native parent repeated before the walk terminated, so no ancestry claim is trustworthy.
    case cyclic
}

/// Walks native parents starting above `start`, matching exact native pointers rather than types.
/// Starting above the candidate is what keeps containment non-self-inclusive, and repeat
/// detection is what keeps the walk terminating: GTK can hold an already-cyclic parent graph, so
/// a bare `while parent != nil` walk is not an option here. For every observed node the queried
/// comparison happens before the repeat check, and a repeated parent is fail-closed rather than
/// optimistic. Production callers use the default `parentProvider`, which is the real native parent
/// lookup; the closure seam exists only so the termination behavior can be exercised against a
/// synthetic chain instead of a deliberately corrupted real GTK parent graph.
internal func gtkNativeAncestry(
    above start: UnsafeMutablePointer<GtkWidget>,
    for queried: UnsafeMutablePointer<GtkWidget>,
    parentProvider: (UnsafeMutablePointer<GtkWidget>) -> UnsafeMutablePointer<GtkWidget>? = { widget in
        gtk_widget_get_parent(widget)
    }
) -> GTKNativeAncestry {
    var visited: Set<UnsafeMutablePointer<GtkWidget>> = []
    var ancestor = parentProvider(start)
    while let current = ancestor {
        if current == queried { return .found }
        if !visited.insert(current).inserted { return .cyclic }
        ancestor = parentProvider(current)
    }
    return .unparented
}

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
        // An unparented candidate can still enclose this box through its own descendants, so the
        // walk starts above the destination and queries the candidate: only an unparented verdict is
        // safe here. Found means the candidate is a native ancestor and cyclic means the parent
        // graph is already untrustworthy, so both reject before any native append, leaving
        // retainedChildren and the append hook untouched.
        guard gtkNativeAncestry(above: widgetPointer, for: childWidget) == .unparented else { return }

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

public enum GTKScrollPolicy: Sendable {
    case always
    case automatic
    case never
    case external
}

package extension GTKScrollPolicy {
    var nativePolicy: GtkPolicyType {
        switch self {
        case .always: GTK_POLICY_ALWAYS
        case .automatic: GTK_POLICY_AUTOMATIC
        case .never: GTK_POLICY_NEVER
        case .external: GTK_POLICY_EXTERNAL
        }
    }
}

@MainActor
public final class GTKAdjustment: GTKObject {
    package init(borrowedNativeAdjustment nativeObject: UnsafeMutableRawPointer) {
        super.init(validatedNativeObject: nativeObject, adoption: .gObjectRefExactlyOnce)
    }

    package var adjustmentPointer: UnsafeMutablePointer<GtkAdjustment> {
        rawPointer.assumingMemoryBound(to: GtkAdjustment.self)
    }

    public var value: Double {
        get { gtk_adjustment_get_value(adjustmentPointer) }
        set { gtk_adjustment_set_value(adjustmentPointer, newValue) }
    }

    public var lower: Double { gtk_adjustment_get_lower(adjustmentPointer) }

    public var upper: Double { gtk_adjustment_get_upper(adjustmentPointer) }

    public var pageSize: Double { gtk_adjustment_get_page_size(adjustmentPointer) }
}

@MainActor
open class GTKScrolledWindow: GTKView {
    private var retainedChild: GTKView?
    private var cachedHorizontalAdjustment: GTKAdjustment?
    private var cachedVerticalAdjustment: GTKAdjustment?

    private var scrolledPointer: OpaquePointer {
        ultra_gtk_cast_scrolled_window(widgetPointer)!
    }

    public override init() {
        guard let raw = gtk_scrolled_window_new() else { fatalError("GTK scrolled window construction returned nil") }
        super.init(validatedNativeObject: UnsafeMutableRawPointer(raw), adoption: .gObjectRefSinkExactlyOnce)
    }

    public init?(
        adoptingOwnedNativeScrolledWindow nativeObject: OpaquePointer
    ) {
        let raw = UnsafeMutableRawPointer(nativeObject)
        guard ultra_gtk_is_scrolled_window(raw) != 0 else { return nil }
        super.init(validatedNativeObject: raw, adoption: .adoptExactlyOneOwnedNativeRef)
    }

    public init?(
        retainingBorrowedNativeScrolledWindow nativeObject: OpaquePointer
    ) {
        let raw = UnsafeMutableRawPointer(nativeObject)
        guard ultra_gtk_is_scrolled_window(raw) != 0 else { return nil }
        super.init(validatedNativeObject: raw, adoption: .gObjectRefExactlyOnce)
    }

    public init?(
        sinkingFloatingNativeScrolledWindow nativeObject: OpaquePointer
    ) {
        let raw = UnsafeMutableRawPointer(nativeObject)
        guard ultra_gtk_is_scrolled_window(raw) != 0 else { return nil }
        super.init(validatedNativeObject: raw, adoption: .gObjectRefSinkExactlyOnce)
    }

    public var horizontalAdjustment: GTKAdjustment {
        if let cachedHorizontalAdjustment { return cachedHorizontalAdjustment }
        guard let native = gtk_scrolled_window_get_hadjustment(scrolledPointer) else {
            fatalError("GTK scrolled window has no horizontal adjustment")
        }
        let adjustment = GTKAdjustment(borrowedNativeAdjustment: UnsafeMutableRawPointer(native))
        cachedHorizontalAdjustment = adjustment
        return adjustment
    }

    public var verticalAdjustment: GTKAdjustment {
        if let cachedVerticalAdjustment { return cachedVerticalAdjustment }
        guard let native = gtk_scrolled_window_get_vadjustment(scrolledPointer) else {
            fatalError("GTK scrolled window has no vertical adjustment")
        }
        let adjustment = GTKAdjustment(borrowedNativeAdjustment: UnsafeMutableRawPointer(native))
        cachedVerticalAdjustment = adjustment
        return adjustment
    }

    public func setChild(_ child: GTKView?) {
        if let child {
            let childWidget = child.widgetPointer
            guard childWidget != widgetPointer else { return }
            if let retained = retainedChild {
                guard retained !== child else { return }
                guard retained.widgetPointer != childWidget else { return }
            }
            guard gtk_widget_get_parent(childWidget) == nil else { return }
            // The candidate may already enclose this instance rather than merely sit beside it.
            guard gtkNativeAncestry(above: widgetPointer, for: childWidget) == .unparented else { return }
        }

        let oldChild = retainedChild
        let oldChildWidget = oldChild?.widgetPointer
        let newChildWidget = child?.widgetPointer
        gtk_scrolled_window_set_child(scrolledPointer, newChildWidget)

        // Native hierarchy is the transition truth: the detached child must no longer descend from
        // this scrolled window and the installed child must. Hooks stay un-fired until both hold.
        // Anything other than a confirmed verdict on either half fails closed.
        if let oldChildWidget, gtkNativeAncestry(above: oldChildWidget, for: widgetPointer) != .unparented { return }
        if let newChildWidget, gtkNativeAncestry(above: newChildWidget, for: widgetPointer) != .found { return }

        retainedChild = child
        if let oldChild { _didRemoveChild(oldChild) }
        if let child { _didSetChild(child) }
    }

    open func _didSetChild(_ child: GTKView) {}

    open func _didRemoveChild(_ child: GTKView) {}

    public func setPolicy(
        horizontal: GTKScrollPolicy,
        vertical: GTKScrollPolicy
    ) {
        gtk_scrolled_window_set_policy(scrolledPointer, horizontal.nativePolicy, vertical.nativePolicy)
    }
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
        gtkWithNativeCallScope {
            ultra_gtk_window_set_child(widgetPointer, child?.widgetPointer)
        }
        retainedChild = child
    }

    public func destroy() {
        gtkWithNativeCallScope {
            gtk_window_destroy(ultra_gtk_cast_window(widgetPointer))
        }
        retainedChild = nil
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
