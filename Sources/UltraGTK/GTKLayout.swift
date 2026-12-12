#if os(Linux)

import UltraCGTK

package struct GTKBorrowedWidgetHandle: GTKWidgetHandleProtocol {
    package let rawPointer: UnsafeMutableRawPointer
    package let nativeWidget: UnsafeMutablePointer<GtkWidget>

    package init(_ view: GTKView) {
        rawPointer = view.rawPointer
        nativeWidget = view.widgetPointer
    }
}

@MainActor
public enum GTKLayout {
    public static func setAllSidesMargin(
        _ margin: Int32,
        on view: GTKView
    ) {
        let handle = GTKBorrowedWidgetHandle(view)
        GTKNativeCalls.setMarginTop(handle, margin: margin)
        GTKNativeCalls.setMarginBottom(handle, margin: margin)
        GTKNativeCalls.setMarginStart(handle, margin: margin)
        GTKNativeCalls.setMarginEnd(handle, margin: margin)
    }

    public static func center(_ view: GTKView) {
        let handle = GTKBorrowedWidgetHandle(view)
        GTKNativeCalls.setHalign(handle, align: .center)
        GTKNativeCalls.setValign(handle, align: .center)
    }

    public static func centerHorizontally(_ view: GTKView) {
        let handle = GTKBorrowedWidgetHandle(view)
        GTKNativeCalls.setHalign(handle, align: .center)
    }

    public static func centerVertically(_ view: GTKView) {
        let handle = GTKBorrowedWidgetHandle(view)
        GTKNativeCalls.setValign(handle, align: .center)
    }
}

#endif
