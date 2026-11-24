#if os(Linux)

import UltraCGTK
import UltraGTKBridge

@MainActor
public final class GTKNotebook: GTKView {
    private var notebookPointer: OpaquePointer {
        OpaquePointer(widgetPointer)
    }

    public override init() {
        guard let raw = ultra_gtk_notebook_new() else {
            fatalError("GTK notebook construction returned nil")
        }
        super.init(validatedNativeObject: UnsafeMutableRawPointer(raw), adoption: .gObjectRefSinkExactlyOnce)
    }

    public func withNativeNotebook<Result>(
        _ body: (OpaquePointer) throws -> Result
    ) rethrows -> Result {
        try withNativeObject(body)
    }

    public var pageCount: Int32 {
        gtk_notebook_get_n_pages(notebookPointer)
    }

    public var currentPageIndex: Int32 {
        get { gtk_notebook_get_current_page(notebookPointer) }
        set { gtkWithNativeCallScope { gtk_notebook_set_current_page(notebookPointer, newValue) } }
    }

    public func page(at index: Int32) -> OpaquePointer? {
        gtk_notebook_get_nth_page(notebookPointer, index).map(OpaquePointer.init)
    }

    public func index(of child: GTKView) -> Int32 {
        gtk_notebook_page_num(notebookPointer, child.widgetPointer)
    }

    @discardableResult
    public func insertPage(
        _ child: GTKView,
        label: GTKView? = nil,
        at index: Int32 = -1
    ) -> Int32 {
        guard index >= -1, canInsert(child), canInsert(label, distinctFrom: child) else { return -1 }
        return gtkWithNativeCallScope {
            gtk_notebook_insert_page(notebookPointer, child.widgetPointer, label?.widgetPointer, index)
        }
    }

    @discardableResult
    public func appendPage(_ child: GTKView, label: GTKView? = nil) -> Int32 {
        insertPage(child, label: label)
    }

    public func removePage(at index: Int32) {
        guard pageCount > 0, index == -1 || (index >= 0 && index < pageCount) else { return }
        gtkWithNativeCallScope { gtk_notebook_remove_page(notebookPointer, index) }
    }

    public func detachTab(_ child: GTKView) {
        guard index(of: child) >= 0 else { return }
        gtkWithNativeCallScope { gtk_notebook_detach_tab(notebookPointer, child.widgetPointer) }
    }

    public func reorderPage(_ child: GTKView, to index: Int32) {
        guard self.index(of: child) >= 0 else { return }
        gtkWithNativeCallScope { gtk_notebook_reorder_child(notebookPointer, child.widgetPointer, index) }
    }

    public var groupName: String? {
        get { gtk_notebook_get_group_name(notebookPointer).map(String.init(cString:)) }
        set {
            if let newValue {
                newValue.withCString { gtk_notebook_set_group_name(notebookPointer, $0) }
            } else {
                gtk_notebook_set_group_name(notebookPointer, nil)
            }
        }
    }

    public var isScrollable: Bool {
        get { gtk_notebook_get_scrollable(notebookPointer) != 0 }
        set { gtk_notebook_set_scrollable(notebookPointer, newValue ? 1 : 0) }
    }

    public func isTabReorderable(_ child: GTKView) -> Bool {
        guard index(of: child) >= 0 else { return false }
        return gtk_notebook_get_tab_reorderable(notebookPointer, child.widgetPointer) != 0
    }

    public func setTabReorderable(_ enabled: Bool, for child: GTKView) {
        guard index(of: child) >= 0 else { return }
        gtk_notebook_set_tab_reorderable(notebookPointer, child.widgetPointer, enabled ? 1 : 0)
    }

    public func isTabDetachable(_ child: GTKView) -> Bool {
        guard index(of: child) >= 0 else { return false }
        return gtk_notebook_get_tab_detachable(notebookPointer, child.widgetPointer) != 0
    }

    public func setTabDetachable(_ enabled: Bool, for child: GTKView) {
        guard index(of: child) >= 0 else { return }
        gtk_notebook_set_tab_detachable(notebookPointer, child.widgetPointer, enabled ? 1 : 0)
    }

    private func canInsert(_ child: GTKView?, distinctFrom other: GTKView? = nil) -> Bool {
        guard let child else { return true }
        let widget = child.widgetPointer
        guard widget != widgetPointer, widget != other?.widgetPointer else { return false }
        guard gtk_widget_get_parent(widget) == nil else { return false }
        return gtkNativeAncestry(above: widgetPointer, for: widget) == .unparented
    }
}

#endif
