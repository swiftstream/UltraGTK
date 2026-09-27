import XCTest
import UltraCGTK
import UltraGTK
import UltraGTKBridge

@MainActor
private func nativeWidget(_ view: GTKView) -> UnsafeMutablePointer<GtkWidget> {
    view.withNativeWidget { pointer in
        UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: GtkWidget.self)
    }
}

final class GTKFreeViewTests: XCTestCase {
    override func setUp() {
        super.setUp()
        gtk_init()
    }

    func testFreeViewOwnsConstraintLayoutAndAttachesChildren() {
        MainActor.assumeIsolated {
            let owner = GTKFreeView()
            let child = GTKLabel("child")
            let childPointer = child.withNativeWidget { $0 }

            XCTAssertNotEqual(ultra_gtk_is_constraint_view(nativeWidget(owner)), 0)

            owner.append(child)
            XCTAssertTrue(owner.children.first === child)
            XCTAssertEqual(gtk_widget_get_parent(nativeWidget(child)), nativeWidget(owner))

            owner.remove(child)
            XCTAssertTrue(owner.children.isEmpty)
            XCTAssertNil(gtk_widget_get_parent(nativeWidget(child)))
            XCTAssertEqual(child.withNativeWidget { $0 }, childPointer)
        }
    }

    func testFreeViewRejectsAlreadyParentedChildWithoutRetainingIt() {
        MainActor.assumeIsolated {
            let firstOwner = GTKFreeView()
            let secondOwner = GTKFreeView()
            let child = GTKLabel("child")

            firstOwner.append(child)
            secondOwner.append(child)

            XCTAssertEqual(firstOwner.children.count, 1)
            XCTAssertTrue(secondOwner.children.isEmpty)
            XCTAssertEqual(gtk_widget_get_parent(nativeWidget(child)), nativeWidget(firstOwner))
        }
    }

    func testGTKViewAndGTKBoxKeepTheirExistingNonConstraintOwners() {
        MainActor.assumeIsolated {
            let view = GTKView()
            let box = GTKBox()

            XCTAssertEqual(ultra_gtk_is_constraint_view(nativeWidget(view)), 0)
            XCTAssertEqual(ultra_gtk_is_constraint_view(nativeWidget(box)), 0)
        }
    }
}
