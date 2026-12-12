import UltraCGTK
import XCTest
@testable import UltraGTK

final class ExternalGTKLayoutView: GTKView {}

@MainActor
private func gtkLayoutNativeWidget(_ view: GTKView) -> UnsafeMutablePointer<GtkWidget> {
    view.withNativeWidget { pointer in
        UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: GtkWidget.self)
    }
}

final class GTKLayoutTests: XCTestCase {
    override func setUp() {
        super.setUp()
        gtk_init()
    }

    func testAllSidesMarginUsesExactInt32Value() {
        MainActor.assumeIsolated {
            let view = GTKView()
            GTKLayout.setAllSidesMargin(37, on: view)
            let native = gtkLayoutNativeWidget(view)

            XCTAssertEqual(gtk_widget_get_margin_top(native), 37)
            XCTAssertEqual(gtk_widget_get_margin_bottom(native), 37)
            XCTAssertEqual(gtk_widget_get_margin_start(native), 37)
            XCTAssertEqual(gtk_widget_get_margin_end(native), 37)
        }
    }

    func testCenterSetsNativeHorizontalAndVerticalAlignment() {
        MainActor.assumeIsolated {
            let view = GTKView()
            GTKLayout.center(view)
            let native = gtkLayoutNativeWidget(view)

            XCTAssertEqual(gtk_widget_get_halign(native), GTK_ALIGN_CENTER)
            XCTAssertEqual(gtk_widget_get_valign(native), GTK_ALIGN_CENTER)
        }
    }

    func testCenterHorizontallyLeavesVerticalAlignmentUnchanged() {
        MainActor.assumeIsolated {
            let view = GTKView()
            let native = gtkLayoutNativeWidget(view)
            gtk_widget_set_halign(native, GTK_ALIGN_END)
            gtk_widget_set_valign(native, GTK_ALIGN_START)

            GTKLayout.centerHorizontally(view)

            XCTAssertEqual(gtk_widget_get_halign(native), GTK_ALIGN_CENTER)
            XCTAssertEqual(gtk_widget_get_valign(native), GTK_ALIGN_START)
        }
    }

    func testCenterVerticallyLeavesHorizontalAlignmentUnchanged() {
        MainActor.assumeIsolated {
            let view = GTKView()
            let native = gtkLayoutNativeWidget(view)
            gtk_widget_set_halign(native, GTK_ALIGN_END)
            gtk_widget_set_valign(native, GTK_ALIGN_START)

            GTKLayout.centerVertically(view)

            XCTAssertEqual(gtk_widget_get_halign(native), GTK_ALIGN_END)
            XCTAssertEqual(gtk_widget_get_valign(native), GTK_ALIGN_CENTER)
        }
    }

    func testOneAxisCenteringPreservesNativeWidgetAndHierarchy() {
        MainActor.assumeIsolated {
            let box = GTKBox()
            let child = GTKView()
            let boxPointer = box.withNativeWidget { $0 }
            let childPointer = child.withNativeWidget { $0 }
            box.append(child)

            GTKLayout.centerHorizontally(child)
            XCTAssertEqual(child.withNativeWidget { $0 }, childPointer)
            XCTAssertTrue(box.children.first === child)
            XCTAssertEqual(gtk_widget_get_parent(gtkLayoutNativeWidget(child)), gtkLayoutNativeWidget(box))

            GTKLayout.centerVertically(child)
            XCTAssertEqual(box.withNativeWidget { $0 }, boxPointer)
            XCTAssertEqual(child.withNativeWidget { $0 }, childPointer)
            XCTAssertEqual(box.children.count, 1)
            XCTAssertTrue(box.children.first === child)
            XCTAssertEqual(gtk_widget_get_parent(gtkLayoutNativeWidget(child)), gtkLayoutNativeWidget(box))
        }
    }

    func testLayoutPreservesSameNativePointerIdentity() {
        MainActor.assumeIsolated {
            let view = GTKView()
            let before = view.withNativeWidget { $0 }
            GTKLayout.setAllSidesMargin(11, on: view)
            GTKLayout.center(view)
            let after = view.withNativeWidget { $0 }

            XCTAssertEqual(before, after)
        }
    }

    func testRepeatedLayoutMutationUsesSameNativeObject() {
        MainActor.assumeIsolated {
            let view = GTKView()
            let pointer = view.withNativeWidget { $0 }

            GTKLayout.setAllSidesMargin(3, on: view)
            GTKLayout.setAllSidesMargin(19, on: view)
            GTKLayout.center(view)

            XCTAssertEqual(view.withNativeWidget { $0 }, pointer)
            let native = gtkLayoutNativeWidget(view)
            XCTAssertEqual(gtk_widget_get_margin_top(native), 19)
            XCTAssertEqual(gtk_widget_get_margin_end(native), 19)
        }
    }

    func testGTKBoxSpacingStillRoundTrips() {
        MainActor.assumeIsolated {
            let box = GTKBox(orientation: .horizontal, spacing: 5)
            XCTAssertEqual(box.spacing, 5)
            box.spacing = 23
            XCTAssertEqual(box.spacing, 23)
        }
    }

    func testGTKBoxAppendRemoveKeepsOriginalChildObject() {
        MainActor.assumeIsolated {
            let box = GTKBox()
            let child = GTKLabel("child")
            let pointer = child.withNativeWidget { $0 }

            box.append(child)
            XCTAssertTrue(box.children.first === child)
            XCTAssertEqual(box.children.first?.withNativeWidget { $0 }, pointer)

            box.remove(child)
            XCTAssertTrue(box.children.isEmpty)
            XCTAssertEqual(child.withNativeWidget { $0 }, pointer)
        }
    }

    func testLayoutBorrowedShimDoesNotChangeFinalizationOwnership() {
        MainActor.assumeIsolated {
            let view = GTKView()
            let pointer = view.withNativeWidget { $0 }

            for margin in [Int32(1), 2, 4, 8] {
                GTKLayout.setAllSidesMargin(margin, on: view)
                GTKLayout.center(view)
            }

            XCTAssertEqual(view.withNativeWidget { $0 }, pointer)
            XCTAssertEqual(gtk_widget_get_margin_top(gtkLayoutNativeWidget(view)), 8)
        }
    }

    func testExternalGTKViewSubclassWorksWithGTKLayoutDirectly() {
        MainActor.assumeIsolated {
            let view = ExternalGTKLayoutView()
            GTKLayout.setAllSidesMargin(29, on: view)
            GTKLayout.center(view)

            let native = gtkLayoutNativeWidget(view)
            XCTAssertEqual(gtk_widget_get_margin_start(native), 29)
            XCTAssertEqual(gtk_widget_get_halign(native), GTK_ALIGN_CENTER)
        }
    }
}
