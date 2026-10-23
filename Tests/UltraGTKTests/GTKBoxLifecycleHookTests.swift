import XCTest
import UltraCGTK
import UltraGTK

@MainActor
private func nativePointer(_ view: GTKView) -> OpaquePointer {
    view.withNativeWidget { $0 }
}

@MainActor
private func gtkWidget(_ pointer: OpaquePointer) -> UnsafeMutablePointer<GtkWidget> {
    UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: GtkWidget.self)
}

@MainActor
private func nativeParent(of view: GTKView) -> OpaquePointer? {
    let parent = view.withNativeWidget { pointer in
        gtk_widget_get_parent(gtkWidget(pointer))
    }
    return parent.map { OpaquePointer($0) }
}

private final class RecordingBox: GTKBox {
    struct AppendRecord {
        let child: GTKView
        let childrenAtCallback: [GTKView]
        let childNativePointer: OpaquePointer
        let parentAtCallback: OpaquePointer?
        let boxNativePointer: OpaquePointer
    }

    struct RemoveRecord {
        let child: GTKView
        let childrenAtCallback: [GTKView]
        let childNativePointer: OpaquePointer
        let parentAtCallback: OpaquePointer?
        let boxNativePointer: OpaquePointer
    }

    private(set) var appends: [AppendRecord] = []
    private(set) var removes: [RemoveRecord] = []

    override func _didAppendChild(_ child: GTKView) {
        appends.append(
            AppendRecord(
                child: child,
                childrenAtCallback: children,
                childNativePointer: nativePointer(child),
                parentAtCallback: nativeParent(of: child),
                boxNativePointer: nativePointer(self)
            )
        )
    }

    override func _didRemoveChild(_ child: GTKView) {
        removes.append(
            RemoveRecord(
                child: child,
                childrenAtCallback: children,
                childNativePointer: nativePointer(child),
                parentAtCallback: nativeParent(of: child),
                boxNativePointer: nativePointer(self)
            )
        )
    }
}

final class GTKBoxLifecycleHookTests: XCTestCase {
    override func setUp() {
        super.setUp()
        gtk_init()
    }

    func testT01ValidAppendOrderingCardinalityAndNativeIdentity() {
        MainActor.assumeIsolated {
            let box = RecordingBox()
            let first = GTKLabel("first")
            let second = GTKLabel("second")
            let firstNative = nativePointer(first)
            let secondNative = nativePointer(second)
            let boxNative = nativePointer(box)

            box.append(first)
            box.append(second)

            XCTAssertEqual(box.appends.count, 2)
            XCTAssertEqual(box.children.count, 2)
            XCTAssertTrue(box.children[0] === first)
            XCTAssertTrue(box.children[1] === second)

            XCTAssertTrue(box.appends[0].child === first)
            XCTAssertTrue(box.appends[1].child === second)

            XCTAssertEqual(box.appends[0].childNativePointer, firstNative)
            XCTAssertEqual(box.appends[1].childNativePointer, secondNative)
            XCTAssertEqual(box.appends[0].boxNativePointer, boxNative)
            XCTAssertEqual(box.appends[1].boxNativePointer, boxNative)

            XCTAssertEqual(box.appends[0].childrenAtCallback.count, 1)
            XCTAssertTrue(box.appends[0].childrenAtCallback[0] === first)
            XCTAssertEqual(box.appends[1].childrenAtCallback.count, 2)
            XCTAssertTrue(box.appends[1].childrenAtCallback[0] === first)
            XCTAssertTrue(box.appends[1].childrenAtCallback[1] === second)

            XCTAssertEqual(box.appends[0].parentAtCallback, boxNative)
            XCTAssertEqual(box.appends[1].parentAtCallback, boxNative)

            XCTAssertEqual(nativePointer(first), firstNative)
            XCTAssertEqual(nativePointer(second), secondNative)
        }
    }

    func testT02ValidRemoveOrderingCardinalityAndNativeIdentity() {
        MainActor.assumeIsolated {
            let box = RecordingBox()
            let first = GTKLabel("first")
            let middle = GTKLabel("middle")
            let last = GTKLabel("last")
            box.append(first)
            box.append(middle)
            box.append(last)
            let firstNative = nativePointer(first)
            let middleNative = nativePointer(middle)
            let lastNative = nativePointer(last)
            let boxNative = nativePointer(box)

            box.remove(middle)

            XCTAssertEqual(box.removes.count, 1)
            XCTAssertTrue(box.removes[0].child === middle)
            XCTAssertEqual(box.removes[0].childNativePointer, middleNative)
            XCTAssertEqual(box.removes[0].boxNativePointer, boxNative)
            XCTAssertNotEqual(box.removes[0].parentAtCallback, boxNative)
            XCTAssertNil(box.removes[0].parentAtCallback)

            XCTAssertEqual(box.removes[0].childrenAtCallback.count, 2)
            XCTAssertTrue(box.removes[0].childrenAtCallback[0] === first)
            XCTAssertTrue(box.removes[0].childrenAtCallback[1] === last)

            XCTAssertEqual(box.children.count, 2)
            XCTAssertTrue(box.children[0] === first)
            XCTAssertTrue(box.children[1] === last)
            XCTAssertEqual(nativePointer(first), firstNative)
            XCTAssertEqual(nativePointer(middle), middleNative)
            XCTAssertEqual(nativePointer(last), lastNative)
        }
    }

    func testT03DuplicateParentedAndRetainedNativeAliasAppendNoOp() {
        MainActor.assumeIsolated {
            let box = RecordingBox()
            let child = GTKLabel("child")
            box.append(child)
            box.append(child)
            XCTAssertEqual(box.appends.count, 1)
            XCTAssertEqual(box.children.count, 1)
            XCTAssertTrue(box.children[0] === child)

            let source = RecordingBox()
            let destination = RecordingBox()
            let parented = GTKLabel("parented")
            source.append(parented)
            destination.append(parented)
            XCTAssertEqual(destination.appends.count, 0)
            XCTAssertTrue(destination.children.isEmpty)
            XCTAssertEqual(source.appends.count, 1)
            XCTAssertEqual(source.children.count, 1)
            XCTAssertTrue(source.children[0] === parented)
            XCTAssertEqual(nativeParent(of: parented), nativePointer(source))

            let aliasBox = RecordingBox()
            let retained = GTKLabel("retained")
            aliasBox.append(retained)
            let alias = GTKView(retainingBorrowedNativeWidget: nativePointer(retained))
            XCTAssertNotNil(alias)
            aliasBox.append(alias!)
            XCTAssertEqual(aliasBox.appends.count, 1)
            XCTAssertEqual(aliasBox.children.count, 1)
            XCTAssertTrue(aliasBox.children[0] === retained)
            XCTAssertEqual(nativeParent(of: retained), nativePointer(aliasBox))
        }
    }

    func testT04RemoveAuthorityAndRawDesyncNoWorsening() {
        MainActor.assumeIsolated {
            let owner = RecordingBox()
            let other = RecordingBox()
            let child = GTKLabel("child")
            owner.append(child)
            other.remove(child)
            XCTAssertEqual(other.removes.count, 0)
            XCTAssertEqual(owner.removes.count, 0)
            XCTAssertEqual(owner.children.count, 1)
            XCTAssertTrue(owner.children[0] === child)
            XCTAssertEqual(nativeParent(of: child), nativePointer(owner))

            let aliasBox = RecordingBox()
            let retained = GTKLabel("retained")
            aliasBox.append(retained)
            let alias = GTKView(retainingBorrowedNativeWidget: nativePointer(retained))
            XCTAssertNotNil(alias)
            aliasBox.remove(alias!)
            XCTAssertEqual(aliasBox.removes.count, 0)
            XCTAssertEqual(aliasBox.children.count, 1)
            XCTAssertTrue(aliasBox.children[0] === retained)
            XCTAssertEqual(nativeParent(of: retained), nativePointer(aliasBox))

            aliasBox.remove(retained)
            XCTAssertEqual(aliasBox.removes.count, 1)
            XCTAssertTrue(aliasBox.removes[0].child === retained)
            aliasBox.remove(retained)
            XCTAssertEqual(aliasBox.removes.count, 1)

            let desyncBox = RecordingBox()
            let rawChild = GTKLabel("raw")
            desyncBox.append(rawChild)
            let rawAlias = GTKView(retainingBorrowedNativeWidget: nativePointer(rawChild))
            XCTAssertNotNil(rawAlias)
            gtk_widget_unparent(gtkWidget(nativePointer(rawChild)))
            XCTAssertNil(nativeParent(of: rawChild))
            XCTAssertEqual(desyncBox.children.count, 1)
            XCTAssertTrue(desyncBox.children[0] === rawChild)

            desyncBox.append(rawAlias!)
            XCTAssertEqual(desyncBox.appends.count, 1)
            XCTAssertEqual(desyncBox.children.count, 1)
            XCTAssertTrue(desyncBox.children[0] === rawChild)
            XCTAssertNil(nativeParent(of: rawChild))
        }
    }

    func testT05LiteralSelfAndAliasSelfAppendNoOp() {
        MainActor.assumeIsolated {
            let box = RecordingBox()
            let boxNative = nativePointer(box)

            box.append(box)
            XCTAssertEqual(box.appends.count, 0)
            XCTAssertTrue(box.children.isEmpty)
            XCTAssertNil(nativeParent(of: box))
            XCTAssertEqual(nativePointer(box), boxNative)

            let aliasSelf = GTKView(retainingBorrowedNativeWidget: boxNative)
            XCTAssertNotNil(aliasSelf)
            box.append(aliasSelf!)
            XCTAssertEqual(box.appends.count, 0)
            XCTAssertTrue(box.children.isEmpty)
            XCTAssertNil(nativeParent(of: box))
            XCTAssertNil(nativeParent(of: aliasSelf!))
            XCTAssertEqual(nativePointer(box), boxNative)
        }
    }
}
