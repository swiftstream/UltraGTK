import Foundation
import UltraCGTK
import UltraGTKBridge
import XCTest
@testable import UltraGTK

@MainActor
private func nativeWidget(_ view: GTKView) -> OpaquePointer {
    view.withNativeWidget { $0 }
}

@MainActor
private func widget(_ pointer: OpaquePointer) -> UnsafeMutablePointer<GtkWidget> {
    UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: GtkWidget.self)
}

@MainActor
private func nativeParent(of view: GTKView) -> OpaquePointer? {
    let parent = view.withNativeWidget { gtk_widget_get_parent(widget($0)) }
    return parent.map { OpaquePointer($0) }
}

@MainActor
private func nativeScrolledAncestor(of view: GTKView) -> OpaquePointer? {
    let ancestor = gtk_widget_get_ancestor(widget(nativeWidget(view)), gtk_scrolled_window_get_type())
    return ancestor.map { OpaquePointer($0) }
}

/// Asks "is this child contained by that outer?" and must never answer it with a self-inclusive
/// type lookup: containment starts at the child's own native parent and accepts only exact outer
/// pointer equality, so a nested GtkScrolledWindow cannot shadow the outer being verified.
@MainActor
private func isNativeContained(_ child: GTKView, byOuter outer: OpaquePointer) -> Bool {
    var ancestor = gtk_widget_get_parent(widget(nativeWidget(child)))
    while let current = ancestor {
        if OpaquePointer(current) == outer { return true }
        ancestor = gtk_widget_get_parent(current)
    }
    return false
}

/// GtkScrolledWindow installs a genuinely `GtkScrollable` child directly, so the exact installed
/// child is the scrolled window's own child. This is the sibling of `nativeInstalledChild(of:)`,
/// which is only truthful for viewport-wrapped content. Measured on GTK 4.14.5:
/// `g_type_is_a(GTK_TYPE_SCROLLED_WINDOW, GTK_TYPE_SCROLLABLE) == false`, so even a nested
/// `GTKScrolledWindow` arrives through the internal `GtkViewport`, like ordinary content.
@MainActor
private func nativeDirectInstalledChild(of scrolled: GTKScrolledWindow) -> OpaquePointer? {
    let internalChild = scrolled.withNativeWidget { gtk_scrolled_window_get_child($0) }
    return internalChild.map { OpaquePointer($0) }
}

/// GtkScrolledWindow installs a non-scrollable child inside its internal GtkViewport,
/// so the exact installed child is the viewport's own child, not the scrolled window's.
@MainActor
private func nativeInstalledChild(of scrolled: GTKScrolledWindow) -> OpaquePointer? {
    let internalChild = scrolled.withNativeWidget { gtk_scrolled_window_get_child($0) }
    guard let internalChild else { return nil }
    return gtk_widget_get_first_child(internalChild).map { OpaquePointer($0) }
}

@MainActor
private func configureAdjustment(
    _ adjustment: GTKAdjustment,
    value: Double,
    lower: Double,
    upper: Double,
    pageSize: Double
) {
    adjustment.withNativeObject { pointer in
        gtk_adjustment_configure(
            UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: GtkAdjustment.self),
            value,
            lower,
            upper,
            1,
            10,
            pageSize
        )
    }
}

@MainActor
private func readNativeAdjustmentValue(_ adjustment: GTKAdjustment) -> Double {
    adjustment.withNativeObject {
        gtk_adjustment_get_value(UnsafeMutableRawPointer($0).assumingMemoryBound(to: GtkAdjustment.self))
    }
}

private final class ScrollFinalizationCounter {
    var count = 0
}

private let scrollFinalizationCallback: UltraGTKWeakNotify = { data, _ in
    guard let data else { return }
    Unmanaged<ScrollFinalizationCounter>.fromOpaque(data).takeUnretainedValue().count += 1
}

@MainActor
private func observeFinalization(_ object: GTKObject, _ counter: ScrollFinalizationCounter) {
    object.withNativeObject { pointer in
        ultra_gtk_object_weak_ref(
            UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: GObject.self),
            scrollFinalizationCallback,
            Unmanaged.passUnretained(counter).toOpaque()
        )
    }
}

/// Hook records must not extend the lifetime of the child they observe, otherwise they would
/// defeat the "released when no other Swift owner exists" proofs.
@MainActor
private final class ScrollHookRecord {
    let childNativePointer: OpaquePointer
    let scrolledNativePointer: OpaquePointer
    let scrolledAncestorAtCallback: OpaquePointer?
    let installedChildAtCallback: OpaquePointer?
    let containedByOuterAtCallback: Bool
    weak var child: GTKView?

    init(
        child: GTKView,
        scrolledNativePointer: OpaquePointer,
        scrolledAncestorAtCallback: OpaquePointer?,
        installedChildAtCallback: OpaquePointer?,
        containedByOuterAtCallback: Bool
    ) {
        self.child = child
        self.childNativePointer = nativeWidget(child)
        self.scrolledNativePointer = scrolledNativePointer
        self.scrolledAncestorAtCallback = scrolledAncestorAtCallback
        self.installedChildAtCallback = installedChildAtCallback
        self.containedByOuterAtCallback = containedByOuterAtCallback
    }
}

private enum ScrollHookKind: CustomStringConvertible {
    case set
    case remove

    var description: String {
        switch self {
        case .set: "set"
        case .remove: "remove"
        }
    }
}

private final class RecordingScrolledWindow: GTKScrolledWindow {
    private(set) var sets: [ScrollHookRecord] = []
    private(set) var removes: [ScrollHookRecord] = []
    /// Both hooks in one sequence, so a regression can falsify `remove(old)` before `set(new)`
    /// rather than inferring it from two independently counted arrays.
    private(set) var hookOrder: [(kind: ScrollHookKind, childNative: OpaquePointer)] = []

    override func _didSetChild(_ child: GTKView) {
        let outer = nativeWidget(self)
        let record = ScrollHookRecord(
            child: child,
            scrolledNativePointer: outer,
            scrolledAncestorAtCallback: nativeScrolledAncestor(of: child),
            installedChildAtCallback: nativeInstalledChild(of: self),
            containedByOuterAtCallback: isNativeContained(child, byOuter: outer)
        )
        sets.append(record)
        hookOrder.append((kind: .set, childNative: record.childNativePointer))
    }

    override func _didRemoveChild(_ child: GTKView) {
        let outer = nativeWidget(self)
        let record = ScrollHookRecord(
            child: child,
            scrolledNativePointer: outer,
            scrolledAncestorAtCallback: nativeScrolledAncestor(of: child),
            installedChildAtCallback: nativeInstalledChild(of: self),
            containedByOuterAtCallback: isNativeContained(child, byOuter: outer)
        )
        removes.append(record)
        hookOrder.append((kind: .remove, childNative: record.childNativePointer))
    }
}

final class GTKScrolledWindowTests: XCTestCase {
    override func setUp() {
        super.setUp()
        gtk_init()
    }

    // Theme 1 - default construction produces a real GtkScrolledWindow.
    @MainActor
    func testDefaultConstructionCreatesRealNativeScrolledWindow() {
        let scrolled = GTKScrolledWindow()
        let pointer = nativeWidget(scrolled)
        XCTAssertEqual(ultra_gtk_is_scrolled_window(UnsafeMutableRawPointer(pointer)), 1)
        XCTAssertEqual(
            gtk_widget_get_ancestor(widget(pointer), gtk_scrolled_window_get_type()).map { OpaquePointer($0) },
            pointer
        )
    }

    // Theme 2 - native identity is stable across ordinary operations.
    @MainActor
    func testNativeIdentityIsStableAcrossOrdinaryOperations() {
        let scrolled = GTKScrolledWindow()
        let before = nativeWidget(scrolled)

        let horizontal = scrolled.horizontalAdjustment
        let vertical = scrolled.verticalAdjustment
        configureAdjustment(horizontal, value: 5, lower: 0, upper: 100, pageSize: 10)
        horizontal.value = 25
        configureAdjustment(vertical, value: 7, lower: 0, upper: 80, pageSize: 8)
        let child = GTKBox()
        scrolled.setPolicy(horizontal: .never, vertical: .automatic)
        scrolled.setChild(child)

        let after = nativeWidget(scrolled)
        XCTAssertEqual(after, before)

        // The same native object must still be authoritative for every curated accessor.
        XCTAssertEqual(OpaquePointer(gtk_scrolled_window_get_hadjustment(after)!), horizontal.withNativeObject { $0 })
        XCTAssertEqual(OpaquePointer(gtk_scrolled_window_get_vadjustment(after)!), vertical.withNativeObject { $0 })
        XCTAssertEqual(horizontal.value, 25)
        XCTAssertEqual(vertical.value, 7)
        XCTAssertEqual(nativeInstalledChild(of: scrolled), nativeWidget(child))
        XCTAssertEqual(nativeScrolledAncestor(of: child), after)
    }

    // Theme 3 - owned adoption takes exactly one existing ref and finalizes once.
    @MainActor
    func testAdoptingOwnedNativeScrolledWindowFinalizesExactlyOnce() {
        let counter = ScrollFinalizationCounter()
        guard let raw = gtk_scrolled_window_new() else { return XCTFail("native scrolled window construction failed") }
        _ = g_object_ref_sink(raw)
        ultra_gtk_object_weak_ref(
            UnsafeMutableRawPointer(raw).assumingMemoryBound(to: GObject.self),
            scrollFinalizationCallback,
            Unmanaged.passUnretained(counter).toOpaque()
        )

        do {
            let wrapper = GTKScrolledWindow(adoptingOwnedNativeScrolledWindow: OpaquePointer(raw))
            XCTAssertNotNil(wrapper)
            XCTAssertEqual(wrapper.map { nativeWidget($0) }, OpaquePointer(raw))
            XCTAssertEqual(counter.count, 0)
        }
        XCTAssertEqual(counter.count, 1)
    }

    // Theme 4 - borrowed adoption keeps the native object alive past the wrapper.
    @MainActor
    func testRetainingBorrowedNativeScrolledWindowFinalizesOnceAfterExternalRelease() {
        let counter = ScrollFinalizationCounter()
        guard let raw = gtk_scrolled_window_new() else { return XCTFail("native scrolled window construction failed") }
        _ = g_object_ref_sink(raw)
        ultra_gtk_object_weak_ref(
            UnsafeMutableRawPointer(raw).assumingMemoryBound(to: GObject.self),
            scrollFinalizationCallback,
            Unmanaged.passUnretained(counter).toOpaque()
        )

        do {
            let wrapper = GTKScrolledWindow(retainingBorrowedNativeScrolledWindow: OpaquePointer(raw))
            XCTAssertNotNil(wrapper)
            XCTAssertEqual(wrapper.map { nativeWidget($0) }, OpaquePointer(raw))
        }
        XCTAssertEqual(counter.count, 0, "borrowed adoption must not drop the external native ref")
        g_object_unref(raw)
        XCTAssertEqual(counter.count, 1)
    }

    // Theme 5 - floating adoption sinks exactly once and finalizes once.
    @MainActor
    func testSinkingFloatingNativeScrolledWindowFinalizesExactlyOnce() {
        let counter = ScrollFinalizationCounter()
        guard let raw = gtk_scrolled_window_new() else { return XCTFail("native scrolled window construction failed") }
        ultra_gtk_object_weak_ref(
            UnsafeMutableRawPointer(raw).assumingMemoryBound(to: GObject.self),
            scrollFinalizationCallback,
            Unmanaged.passUnretained(counter).toOpaque()
        )

        do {
            let wrapper = GTKScrolledWindow(sinkingFloatingNativeScrolledWindow: OpaquePointer(raw))
            XCTAssertNotNil(wrapper)
            XCTAssertEqual(wrapper.map { nativeWidget($0) }, OpaquePointer(raw))
        }
        XCTAssertEqual(counter.count, 1)
    }

    // Theme 6 - a wrong concrete widget is rejected cleanly by every adoption route.
    @MainActor
    func testWrongConcreteWidgetIsRejectedByEveryAdoptionRoute() {
        let counter = ScrollFinalizationCounter()
        guard let label = gtk_label_new("not-a-scrolled-window") else {
            return XCTFail("native label construction failed")
        }
        ultra_gtk_object_weak_ref(
            UnsafeMutableRawPointer(label).assumingMemoryBound(to: GObject.self),
            scrollFinalizationCallback,
            Unmanaged.passUnretained(counter).toOpaque()
        )

        XCTAssertNil(GTKScrolledWindow(adoptingOwnedNativeScrolledWindow: OpaquePointer(label)))
        XCTAssertNil(GTKScrolledWindow(retainingBorrowedNativeScrolledWindow: OpaquePointer(label)))
        XCTAssertNil(GTKScrolledWindow(sinkingFloatingNativeScrolledWindow: OpaquePointer(label)))
        XCTAssertEqual(counter.count, 0, "rejection must not take or drop a native ref")

        _ = g_object_ref_sink(label)
        g_object_unref(label)
        XCTAssertEqual(counter.count, 1)
    }

    // Theme 7 - horizontal adjustment caches one Swift wrapper over one native object.
    @MainActor
    func testHorizontalAdjustmentIdentityIsStableAcrossRepeatedAccess() {
        let scrolled = GTKScrolledWindow()
        let first = scrolled.horizontalAdjustment
        let second = scrolled.horizontalAdjustment
        let third = scrolled.horizontalAdjustment

        XCTAssertTrue(first === second)
        XCTAssertTrue(second === third)
        XCTAssertEqual(first.withNativeObject { $0 }, second.withNativeObject { $0 })
        XCTAssertEqual(
            OpaquePointer(gtk_scrolled_window_get_hadjustment(scrolled.withNativeWidget { $0 })!),
            first.withNativeObject { $0 }
        )
    }

    // Theme 8 - vertical adjustment caches one Swift wrapper over one native object.
    @MainActor
    func testVerticalAdjustmentIdentityIsStableAcrossRepeatedAccess() {
        let scrolled = GTKScrolledWindow()
        let first = scrolled.verticalAdjustment
        let second = scrolled.verticalAdjustment

        XCTAssertTrue(first === second)
        XCTAssertEqual(first.withNativeObject { $0 }, second.withNativeObject { $0 })
        XCTAssertEqual(
            OpaquePointer(gtk_scrolled_window_get_vadjustment(scrolled.withNativeWidget { $0 })!),
            first.withNativeObject { $0 }
        )
    }

    // Theme 9 - the two axes are backed by distinct native adjustments.
    @MainActor
    func testHorizontalAndVerticalAdjustmentsAreDistinctNativeObjects() {
        let scrolled = GTKScrolledWindow()
        XCTAssertFalse(scrolled.horizontalAdjustment === scrolled.verticalAdjustment)
        XCTAssertNotEqual(
            scrolled.horizontalAdjustment.withNativeObject { $0 },
            scrolled.verticalAdjustment.withNativeObject { $0 }
        )
    }

    // Theme 10 - each adjustment wrapper holds exactly one independent ref.
    @MainActor
    func testAdjustmentHoldsExactlyOneIndependentRefAcrossRepeatedAccess() {
        let counter = ScrollFinalizationCounter()
        var adjustment: GTKAdjustment?

        do {
            let scrolled = GTKScrolledWindow()
            adjustment = scrolled.verticalAdjustment
            observeFinalization(adjustment!, counter)
            // Repeated property access must reuse the cached wrapper instead of taking extra refs.
            for _ in 0..<5 {
                XCTAssertTrue(scrolled.verticalAdjustment === adjustment)
            }
            configureAdjustment(adjustment!, value: 10, lower: 0, upper: 100, pageSize: 10)
            XCTAssertEqual(adjustment!.value, 10)
        }

        XCTAssertEqual(counter.count, 0, "the single cached ref keeps the native adjustment alive")
        adjustment = nil
        XCTAssertEqual(counter.count, 1, "exactly one independent ref was held")
    }

    // Theme 11 - value reads and writes address the same native truth.
    @MainActor
    func testValueGetterAndSetterShareNativeAdjustmentTruth() {
        let scrolled = GTKScrolledWindow()
        let adjustment = scrolled.horizontalAdjustment
        configureAdjustment(adjustment, value: 0, lower: -50, upper: 200, pageSize: 20)

        adjustment.value = 42
        XCTAssertEqual(adjustment.value, 42)
        XCTAssertEqual(readNativeAdjustmentValue(adjustment), 42)

        adjustment.withNativeObject {
            gtk_adjustment_set_value(
                UnsafeMutableRawPointer($0).assumingMemoryBound(to: GtkAdjustment.self),
                77
            )
        }
        XCTAssertEqual(adjustment.value, 77)
    }

    // Theme 12 - lower/upper/pageSize are direct native reads.
    @MainActor
    func testRangePropertiesReadDirectNativeTruth() {
        let scrolled = GTKScrolledWindow()
        let adjustment = scrolled.verticalAdjustment
        configureAdjustment(adjustment, value: 5, lower: -12.5, upper: 300.25, pageSize: 64)

        XCTAssertEqual(adjustment.lower, -12.5)
        XCTAssertEqual(adjustment.upper, 300.25)
        XCTAssertEqual(adjustment.pageSize, 64)
        adjustment.withNativeObject { pointer in
            let native = UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: GtkAdjustment.self)
            XCTAssertEqual(adjustment.lower, gtk_adjustment_get_lower(native))
            XCTAssertEqual(adjustment.upper, gtk_adjustment_get_upper(native))
            XCTAssertEqual(adjustment.pageSize, gtk_adjustment_get_page_size(native))
        }
    }

    // Theme 13 - out-of-range writes are clamped by native GTK, never shadow-clamped in Swift.
    @MainActor
    func testOutOfRangeWriteDemonstratesNativeEffectiveReadback() {
        let scrolled = GTKScrolledWindow()
        let adjustment = scrolled.horizontalAdjustment
        configureAdjustment(adjustment, value: 20, lower: 0, upper: 100, pageSize: 10)

        adjustment.value = 12_345
        XCTAssertEqual(adjustment.value, 90, "native GTK clamps to upper minus page size")
        XCTAssertEqual(readNativeAdjustmentValue(adjustment), 90)

        adjustment.value = -500
        XCTAssertEqual(adjustment.value, 0, "native GTK clamps to lower")
        XCTAssertEqual(readNativeAdjustmentValue(adjustment), 0)

        adjustment.value = 42
        XCTAssertEqual(adjustment.value, 42)
    }

    // Theme 14 - installing one child preserves exact native identity and retains the Swift child.
    @MainActor
    func testSetChildInstallsExactNativeChildAndRetainsSwiftWrapper() {
        let scrolled = GTKScrolledWindow()
        let child = GTKBox(orientation: .vertical, spacing: 4)
        let childNative = nativeWidget(child)
        let scrolledNative = nativeWidget(scrolled)

        scrolled.setChild(child)

        XCTAssertEqual(nativeInstalledChild(of: scrolled), childNative)
        XCTAssertEqual(nativeScrolledAncestor(of: child), scrolledNative)
        XCTAssertEqual(nativeWidget(child), childNative)
        XCTAssertEqual(nativeWidget(scrolled), scrolledNative)
    }

    @MainActor
    func testSetChildRetainsSwiftWrapperAfterLocalStrongReferenceDrops() {
        let scrolled = GTKScrolledWindow()
        weak var witness: GTKBox?
        var childNative: OpaquePointer?

        do {
            let child = GTKBox()
            witness = child
            childNative = nativeWidget(child)
            scrolled.setChild(child)
        }

        XCTAssertNotNil(witness, "the curated wrapper must retain the installed Swift child")
        XCTAssertEqual(nativeInstalledChild(of: scrolled), childNative)
        witness = nil
    }

    // Theme 15 - repeated identical child is an idempotent no-op without a duplicate hook.
    @MainActor
    func testRepeatedSameSwiftChildIsIdempotentWithoutDuplicateHook() {
        let scrolled = RecordingScrolledWindow()
        let child = GTKBox()

        scrolled.setChild(child)
        scrolled.setChild(child)
        scrolled.setChild(child)

        XCTAssertEqual(scrolled.sets.count, 1)
        XCTAssertEqual(scrolled.removes.count, 0)
        XCTAssertTrue(scrolled.sets.first?.child === child)
    }

    // Theme 16 - a different Swift wrapper aliasing the retained native child is rejected.
    @MainActor
    func testAliasWrapperOfRetainedNativeChildIsRejected() {
        let scrolled = RecordingScrolledWindow()
        let retained = GTKBox()
        scrolled.setChild(retained)

        let alias = GTKView(retainingBorrowedNativeWidget: nativeWidget(retained))
        XCTAssertNotNil(alias)
        scrolled.setChild(alias!)

        XCTAssertEqual(scrolled.sets.count, 1)
        XCTAssertEqual(scrolled.removes.count, 0)
        XCTAssertTrue(scrolled.sets.first?.child === retained)
        XCTAssertEqual(nativeInstalledChild(of: scrolled), nativeWidget(retained))

        scrolled.setChild(nil)
        XCTAssertEqual(scrolled.removes.count, 1)
        XCTAssertTrue(scrolled.removes.first?.child === retained)
    }

    // Theme 17 - literal self and a native self alias are both rejected.
    @MainActor
    func testLiteralSelfAndNativeSelfAliasAreRejected() {
        let scrolled = RecordingScrolledWindow()
        let scrolledNative = nativeWidget(scrolled)

        scrolled.setChild(scrolled)
        XCTAssertEqual(scrolled.sets.count, 0)
        XCTAssertEqual(scrolled.removes.count, 0)

        let aliasSelf = GTKView(retainingBorrowedNativeWidget: scrolledNative)
        XCTAssertNotNil(aliasSelf)
        scrolled.setChild(aliasSelf!)
        XCTAssertEqual(scrolled.sets.count, 0)
        XCTAssertEqual(nativeWidget(scrolled), scrolledNative)
        XCTAssertNil(nativeInstalledChild(of: scrolled))
    }

    // Theme 18 - a candidate that already has a foreign parent is rejected.
    @MainActor
    func testAlreadyParentedForeignChildIsRejected() {
        let scrolled = RecordingScrolledWindow()
        let foreignParent = GTKBox()
        let child = GTKLabel("foreign")
        foreignParent.append(child)

        scrolled.setChild(child)

        XCTAssertEqual(scrolled.sets.count, 0)
        XCTAssertNil(nativeInstalledChild(of: scrolled))
        XCTAssertEqual(nativeParent(of: child), nativeWidget(foreignParent))
    }

    // Theme 19 - replacement detaches the old child, installs the new one, and releases the old owner.
    @MainActor
    func testReplacementDetachesOldChildAndInstallsNewChildWithExactIdentity() {
        let scrolled = RecordingScrolledWindow()
        let first = GTKBox()
        let second = GTKLabel("second")
        let firstNative = nativeWidget(first)
        let secondNative = nativeWidget(second)

        scrolled.setChild(first)
        scrolled.setChild(second)

        XCTAssertEqual(nativeInstalledChild(of: scrolled), secondNative)
        XCTAssertNotEqual(nativeInstalledChild(of: scrolled), firstNative)
        XCTAssertNil(nativeScrolledAncestor(of: first))
        XCTAssertEqual(nativeScrolledAncestor(of: second), nativeWidget(scrolled))
        XCTAssertEqual(nativeWidget(second), secondNative)
    }

    @MainActor
    func testReplacementReleasesOldChildWhenNoOtherSwiftOwnerExists() {
        let counter = ScrollFinalizationCounter()
        let scrolled = RecordingScrolledWindow()
        weak var firstWitness: GTKBox?
        let second = GTKLabel("survivor")

        do {
            let first = GTKBox()
            observeFinalization(first, counter)
            firstWitness = first
            scrolled.setChild(first)
            XCTAssertNotNil(firstWitness)
            XCTAssertEqual(counter.count, 0)

            scrolled.setChild(second)
        }

        XCTAssertNil(firstWitness, "replacement must release the curated old Swift child")
        XCTAssertEqual(counter.count, 1, "detached child finalizes exactly once when unowned")
        XCTAssertEqual(nativeInstalledChild(of: scrolled), nativeWidget(second))
    }

    // Theme 20 - setChild(nil) removes and releases the retained child.
    @MainActor
    func testSetChildNilRemovesAndReleasesRetainedChild() {
        let counter = ScrollFinalizationCounter()
        let scrolled = RecordingScrolledWindow()
        weak var witness: GTKLabel?
        var childNative: OpaquePointer?

        do {
            let child = GTKLabel("doomed")
            observeFinalization(child, counter)
            childNative = nativeWidget(child)
            witness = child
            scrolled.setChild(child)
            XCTAssertNotNil(witness)
        }

        scrolled.setChild(nil)
        XCTAssertNil(nativeInstalledChild(of: scrolled))
        XCTAssertNil(witness, "nil must release the curated retained Swift child")
        XCTAssertEqual(counter.count, 1)
        XCTAssertEqual(scrolled.removes.count, 1)
        XCTAssertEqual(scrolled.removes.first?.childNativePointer, childNative)
    }

    // Theme 21 - repeated nil removal is idempotent.
    @MainActor
    func testRepeatedNilChildRemovalIsIdempotent() {
        let scrolled = RecordingScrolledWindow()
        scrolled.setChild(nil)
        scrolled.setChild(nil)
        XCTAssertEqual(scrolled.removes.count, 0)
        XCTAssertEqual(scrolled.sets.count, 0)

        scrolled.setChild(GTKBox())
        scrolled.setChild(nil)
        scrolled.setChild(nil)
        XCTAssertEqual(scrolled.removes.count, 1)
        XCTAssertNil(nativeInstalledChild(of: scrolled))
    }

    // Theme 22 - hooks fire only after the native transition has already succeeded.
    @MainActor
    func testHooksFireOnlyAfterNativeTransitionSucceeded() {
        let scrolled = RecordingScrolledWindow()
        let child = GTKBox()
        let childNative = nativeWidget(child)
        let scrolledNative = nativeWidget(scrolled)

        scrolled.setChild(child)
        XCTAssertEqual(scrolled.sets.count, 1)
        XCTAssertEqual(scrolled.sets.first?.scrolledAncestorAtCallback, scrolledNative)
        XCTAssertEqual(scrolled.sets.first?.installedChildAtCallback, childNative)
        XCTAssertEqual(scrolled.sets.first?.childNativePointer, childNative)
        XCTAssertTrue(scrolled.sets.first?.child === child)

        scrolled.setChild(nil)
        XCTAssertEqual(scrolled.removes.count, 1)
        XCTAssertNil(scrolled.removes.first?.scrolledAncestorAtCallback)
        XCTAssertNil(scrolled.removes.first?.installedChildAtCallback)
        XCTAssertTrue(scrolled.removes.first?.child === child)
    }

    // Theme 23 - replacement emits remove(old) before set(new).
    @MainActor
    func testReplacementHookOrderIsRemoveThenSet() {
        let scrolled = RecordingScrolledWindow()
        let first = GTKBox()
        let second = GTKLabel("second")

        scrolled.setChild(first)
        scrolled.setChild(second)

        XCTAssertEqual(scrolled.removes.count, 1)
        XCTAssertEqual(scrolled.sets.count, 2)
        XCTAssertTrue(scrolled.removes.first?.child === first)
        XCTAssertTrue(scrolled.sets.last?.child === second)
        // The removal hook already saw the new child installed natively.
        XCTAssertEqual(scrolled.removes.last?.installedChildAtCallback, nativeWidget(second))
    }

    // Theme 24 - adopted preexisting native content can be replaced without a fabricated Swift peer.
    @MainActor
    func testAdoptedPreexistingNativeContentIsReplaceableWithoutFabricatedHook() {
        guard let raw = gtk_scrolled_window_new() else {
            return XCTFail("native scrolled window construction failed")
        }
        _ = g_object_ref_sink(raw)
        // gtk_scrolled_window_set_child sinks the floating label, so this test owns no ref on it.
        guard let preexisting = gtk_label_new("preexisting") else {
            g_object_unref(raw)
            return XCTFail("native label construction failed")
        }
        gtk_scrolled_window_set_child(
            OpaquePointer(raw),
            UnsafeMutableRawPointer(preexisting).assumingMemoryBound(to: GtkWidget.self)
        )

        let scrolled = RecordingScrolledWindow(retainingBorrowedNativeScrolledWindow: OpaquePointer(raw))
        guard let scrolled else {
            g_object_unref(raw)
            return XCTFail("adoption of native scrolled window failed")
        }

        let replacement = GTKBox()
        scrolled.setChild(replacement)
        XCTAssertEqual(scrolled.removes.count, 0, "unknown native content must not emit a remove hook")
        XCTAssertEqual(scrolled.sets.count, 1)
        XCTAssertEqual(nativeInstalledChild(of: scrolled), nativeWidget(replacement))

        scrolled.setChild(nil)
        XCTAssertEqual(scrolled.removes.count, 1)
        XCTAssertTrue(scrolled.removes.first?.child === replacement)

        g_object_unref(raw)
    }

    // Theme 25 - every policy case maps to its exact native GtkPolicyType.
    @MainActor
    func testAllFourPolicyCasesMapToExactNativeValues() {
        let pairs: [(GTKScrollPolicy, GTKScrollPolicy, GtkPolicyType, GtkPolicyType)] = [
            (.always, .always, GTK_POLICY_ALWAYS, GTK_POLICY_ALWAYS),
            (.automatic, .automatic, GTK_POLICY_AUTOMATIC, GTK_POLICY_AUTOMATIC),
            (.never, .never, GTK_POLICY_NEVER, GTK_POLICY_NEVER),
            (.external, .external, GTK_POLICY_EXTERNAL, GTK_POLICY_EXTERNAL),
            (.always, .never, GTK_POLICY_ALWAYS, GTK_POLICY_NEVER),
            (.never, .automatic, GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC),
            (.automatic, .external, GTK_POLICY_AUTOMATIC, GTK_POLICY_EXTERNAL),
        ]

        for pair in pairs {
            let scrolled = GTKScrolledWindow()
            scrolled.setPolicy(horizontal: pair.0, vertical: pair.1)
            scrolled.withNativeWidget { pointer in
                var horizontal = GTK_POLICY_AUTOMATIC
                var vertical = GTK_POLICY_AUTOMATIC
                gtk_scrolled_window_get_policy(pointer, &horizontal, &vertical)
                XCTAssertEqual(horizontal, pair.2, "horizontal mapping for \(pair.0)/\(pair.1)")
                XCTAssertEqual(vertical, pair.3, "vertical mapping for \(pair.0)/\(pair.1)")
            }
        }
    }

    // Theme 26 - one-axis scrolling pairs are representable.
    @MainActor
    func testVerticalOnlyAndHorizontalOnlyPolicyPairs() {
        let verticalOnly = GTKScrolledWindow()
        verticalOnly.setPolicy(horizontal: .never, vertical: .automatic)
        verticalOnly.withNativeWidget { pointer in
            var horizontal = GTK_POLICY_ALWAYS
            var vertical = GTK_POLICY_NEVER
            gtk_scrolled_window_get_policy(pointer, &horizontal, &vertical)
            XCTAssertEqual(horizontal, GTK_POLICY_NEVER)
            XCTAssertEqual(vertical, GTK_POLICY_AUTOMATIC)
        }

        let horizontalOnly = GTKScrolledWindow()
        horizontalOnly.setPolicy(horizontal: .automatic, vertical: .never)
        horizontalOnly.withNativeWidget { pointer in
            var horizontal = GTK_POLICY_NEVER
            var vertical = GTK_POLICY_ALWAYS
            gtk_scrolled_window_get_policy(pointer, &horizontal, &vertical)
            XCTAssertEqual(horizontal, GTK_POLICY_AUTOMATIC)
            XCTAssertEqual(vertical, GTK_POLICY_NEVER)
        }
    }

    // Theme 28 - a nested GTKScrolledWindow child is verified against this exact outer pointer.
    // Kept as one coherent lifecycle on purpose: the retention claim is only falsifiable while the
    // nested child is installed, and the release claim only after the following transition detaches
    // it, so splitting the phases would weaken each half.
    @MainActor
    func testNestedScrolledWindowChildVerifiesAgainstExactOuterPointer() {
        let outer = RecordingScrolledWindow()
        let outerNative = nativeWidget(outer)
        let innerFinalization = ScrollFinalizationCounter()
        weak var innerWitness: GTKScrolledWindow?

        do {
            let inner = GTKScrolledWindow()
            let innerNative = nativeWidget(inner)
            let unrelatedOuter = GTKScrolledWindow()
            observeFinalization(inner, innerFinalization)
            innerWitness = inner

            // GtkTextView is genuinely GtkScrollable, so `inner` installs it without a viewport.
            // The same containment walk must therefore answer two different hop lengths at once.
            guard let textRaw = gtk_text_view_new() else { return XCTFail("native text view construction failed") }
            guard let grandchild = GTKView(sinkingFloatingNativeWidget: OpaquePointer(textRaw)) else {
                return XCTFail("adoption of native text view failed")
            }
            inner.setChild(grandchild)
            let grandchildNative = nativeWidget(grandchild)
            XCTAssertEqual(nativeDirectInstalledChild(of: inner), grandchildNative)
            XCTAssertTrue(isNativeContained(grandchild, byOuter: nativeWidget(inner)))

            outer.setChild(inner)

            // Measured native shape: outer -> internal GtkViewport -> inner. The self-inclusive type
            // lookup answers `inner` here, which is exactly why it cannot be the acceptance criterion,
            // and a direct-parent comparison would also fail because a viewport sits between.
            XCTAssertEqual(nativeScrolledAncestor(of: inner), innerNative)
            XCTAssertNotEqual(nativeScrolledAncestor(of: inner), outerNative)
            XCTAssertNotEqual(nativeParent(of: inner), outerNative)
            XCTAssertEqual(nativeInstalledChild(of: outer), innerNative)
            XCTAssertNotEqual(nativeDirectInstalledChild(of: outer), innerNative)

            // Exact-outer containment still holds across both hop lengths, and only for this outer.
            XCTAssertTrue(isNativeContained(inner, byOuter: outerNative))
            XCTAssertTrue(isNativeContained(grandchild, byOuter: outerNative))
            XCTAssertFalse(isNativeContained(inner, byOuter: nativeWidget(unrelatedOuter)))
            XCTAssertFalse(isNativeContained(grandchild, byOuter: nativeWidget(unrelatedOuter)))

            XCTAssertEqual(outer.sets.count, 1)
            XCTAssertEqual(outer.removes.count, 0)
            XCTAssertTrue(outer.sets.first?.child === inner)
            XCTAssertEqual(outer.sets.first?.childNativePointer, innerNative)
            XCTAssertEqual(outer.sets.first?.scrolledNativePointer, outerNative)
            XCTAssertEqual(outer.sets.first?.containedByOuterAtCallback, true)
            XCTAssertEqual(outer.hookOrder.map { $0.kind.description }, ["set"])
        }

        do {
            guard let retainedInner = innerWitness else {
                return XCTFail("the outer scrolled window must retain the nested Swift child")
            }
            XCTAssertTrue(isNativeContained(retainedInner, byOuter: outerNative))
            XCTAssertEqual(innerFinalization.count, 0, "an installed nested child must not finalize")
        }

        guard let innerNative = outer.sets.first?.childNativePointer else {
            return XCTFail("the nested set hook must have recorded the inner native identity")
        }
        let ordinary = GTKLabel("ordinary-replacement")
        let ordinaryNative = nativeWidget(ordinary)
        outer.setChild(ordinary)

        XCTAssertEqual(outer.removes.count, 1)
        XCTAssertEqual(outer.removes.first?.childNativePointer, innerNative)
        XCTAssertEqual(outer.removes.first?.containedByOuterAtCallback, false)
        XCTAssertEqual(outer.sets.count, 2)
        XCTAssertTrue(outer.sets.last?.child === ordinary)
        XCTAssertEqual(outer.sets.last?.containedByOuterAtCallback, true)
        XCTAssertEqual(nativeInstalledChild(of: outer), ordinaryNative)
        XCTAssertTrue(isNativeContained(ordinary, byOuter: outerNative))
        XCTAssertEqual(
            outer.hookOrder.map { $0.kind.description },
            ["set", "remove", "set"],
            "replacement fires remove(inner) before set(ordinary), both after the native transition"
        )
        XCTAssertEqual(outer.hookOrder.map { $0.childNative }, [innerNative, innerNative, ordinaryNative])
        XCTAssertEqual(outer.removes.first?.installedChildAtCallback, ordinaryNative)
        XCTAssertNil(innerWitness, "a detached nested child is released when no other Swift owner exists")
        XCTAssertEqual(innerFinalization.count, 1)

        let secondNested = GTKScrolledWindow()
        let secondNestedNative = nativeWidget(secondNested)
        outer.setChild(secondNested)

        XCTAssertTrue(isNativeContained(secondNested, byOuter: outerNative))
        XCTAssertEqual(nativeScrolledAncestor(of: secondNested), secondNestedNative)
        XCTAssertEqual(nativeInstalledChild(of: outer), secondNestedNative)
        XCTAssertEqual(outer.sets.count, 3)
        XCTAssertTrue(outer.sets.last?.child === secondNested)
        XCTAssertEqual(outer.sets.last?.containedByOuterAtCallback, true)
        XCTAssertEqual(outer.removes.count, 2)
        XCTAssertEqual(outer.removes.last?.childNativePointer, ordinaryNative)
        XCTAssertEqual(outer.removes.last?.containedByOuterAtCallback, false)

        outer.setChild(nil)
        XCTAssertEqual(outer.removes.count, 3)
        XCTAssertEqual(outer.removes.last?.childNativePointer, secondNestedNative)
        XCTAssertEqual(outer.removes.last?.containedByOuterAtCallback, false)
        XCTAssertNil(nativeInstalledChild(of: outer))
        XCTAssertNil(nativeDirectInstalledChild(of: outer))
        XCTAssertFalse(isNativeContained(secondNested, byOuter: outerNative))

        outer.setChild(nil)
        XCTAssertEqual(outer.removes.count, 3, "repeated nil stays idempotent for nested content")
        XCTAssertEqual(outer.sets.count, 3)
        XCTAssertEqual(
            outer.hookOrder.map { $0.kind.description },
            ["set", "remove", "set", "remove", "set", "remove"],
            "curated hook sequence matches the native transition sequence"
        )
        XCTAssertEqual(
            outer.hookOrder.map { $0.childNative },
            [innerNative, innerNative, ordinaryNative, ordinaryNative, secondNestedNative, secondNestedNative]
        )
    }

    // Theme 29 - a candidate that already encloses this scrolled window is refused before any native
    // mutation. Kept as one coherent lifecycle on purpose: the refusal is only falsifiable while the
    // reciprocal call is attempted, and the mutual-retention claim only once every external Swift
    // owner is gone, so splitting the phases would weaken each half.
    @MainActor
    func testReciprocalAncestorInsertionIsRefusedBeforeNativeMutation() {
        let outerFinalization = ScrollFinalizationCounter()
        let innerFinalization = ScrollFinalizationCounter()
        weak var outerWitness: GTKScrolledWindow?
        weak var innerWitness: GTKScrolledWindow?

        do {
            let outer = RecordingScrolledWindow()
            let inner = RecordingScrolledWindow()
            let outerNative = nativeWidget(outer)
            let innerNative = nativeWidget(inner)
            observeFinalization(outer, outerFinalization)
            observeFinalization(inner, innerFinalization)
            outerWitness = outer
            innerWitness = inner

            outer.setChild(inner)

            XCTAssertEqual(outer.sets.count, 1, "the ordinary nested installation must succeed")
            XCTAssertEqual(outer.removes.count, 0)
            XCTAssertEqual(outer.hookOrder.map { $0.kind.description }, ["set"])
            XCTAssertTrue(isNativeContained(inner, byOuter: outerNative), "inner is contained by outer")
            XCTAssertNil(nativeParent(of: outer), "outer itself is unparented")
            XCTAssertEqual(nativeInstalledChild(of: outer), innerNative)
            XCTAssertEqual(innerFinalization.count, 0, "an installed child is retained by the outer")

            inner.setChild(outer)

            // Refused as an idempotent no-op: the candidate is already an ancestor of this wrapper.
            XCTAssertEqual(inner.sets.count, 0, "a refused reciprocal call must not fire the set hook")
            XCTAssertEqual(inner.removes.count, 0, "a refused reciprocal call must not fire the remove hook")
            XCTAssertEqual(inner.hookOrder.count, 0, "a refused reciprocal call must emit no hooks at all")
            XCTAssertNil(nativeParent(of: outer), "the refused call must not reparent the outer scrolled window")
            XCTAssertTrue(isNativeContained(inner, byOuter: outerNative), "the accepted hierarchy stays outer -> ... -> inner")
            XCTAssertNil(nativeDirectInstalledChild(of: inner), "no reciprocal native child may be installed")
            XCTAssertNil(nativeInstalledChild(of: inner), "no reciprocal native child may be installed behind a viewport")
            XCTAssertEqual(nativeInstalledChild(of: outer), innerNative, "outer still installs inner")
            XCTAssertTrue(outer.sets.first?.child === inner, "outer still curates exactly inner as its child")
            XCTAssertEqual(outer.sets.count, 1, "the refused reciprocal call must not add an outer hook")
            XCTAssertEqual(outer.removes.count, 0)
            XCTAssertEqual(inner.sets.count, 0)
        }

        // Every external Swift owner is gone. Under the pre-correction candidate the accepted
        // reciprocal call made the two wrappers retain each other, so neither wrapper could
        // deinitialize and neither native witness ever finalized. These four rows are the lifetime
        // half of the finding: a mutual strong cycle keeps them alive, one-way retention releases both.
        XCTAssertNil(outerWitness, "the outer wrapper must not be kept alive by a retention cycle")
        XCTAssertNil(innerWitness, "the inner wrapper must not be kept alive by a retention cycle")
        XCTAssertEqual(outerFinalization.count, 1, "the outer native object must finalize exactly once")
        XCTAssertEqual(innerFinalization.count, 1, "the inner native object must finalize exactly once")

        // A refusal must not poison the wrapper: an ordinary non-ancestor, unparented replacement
        // is still accepted afterwards, with the established hook order intact.
        let outerAgain = RecordingScrolledWindow()
        let innerAgain = RecordingScrolledWindow()
        let replacement = GTKLabel("non-ancestor-replacement")
        let outerAgainNative = nativeWidget(outerAgain)
        let replacementNative = nativeWidget(replacement)

        outerAgain.setChild(innerAgain)
        innerAgain.setChild(outerAgain)
        XCTAssertEqual(innerAgain.sets.count, 0)
        XCTAssertEqual(innerAgain.removes.count, 0)
        XCTAssertNil(nativeParent(of: outerAgain))

        outerAgain.setChild(replacement)
        XCTAssertEqual(outerAgain.sets.count, 2, "the ordinary replacement is accepted")
        XCTAssertEqual(outerAgain.removes.count, 1)
        XCTAssertEqual(
            outerAgain.hookOrder.map { $0.kind.description },
            ["set", "remove", "set"],
            "the ordinary replacement still emits remove(old) before set(new)"
        )
        XCTAssertEqual(nativeInstalledChild(of: outerAgain), replacementNative)
        XCTAssertTrue(isNativeContained(replacement, byOuter: outerAgainNative))
        XCTAssertFalse(
            isNativeContained(innerAgain, byOuter: outerAgainNative),
            "the detached inner is no longer contained by the outer"
        )
    }

    // Theme 27 - the public surface stays inside the frozen scope.
    func testPublicSurfaceDoesNotExposeGeneratedOrSizingBreadth() throws {
        let source = try nativeHierarchySource()

        XCTAssertTrue(source.contains("public enum GTKScrollPolicy: Sendable"))
        XCTAssertTrue(source.contains("public final class GTKAdjustment: GTKObject"))
        XCTAssertTrue(source.contains("open class GTKScrolledWindow: GTKView"))
        XCTAssertTrue(source.contains("adoptingOwnedNativeScrolledWindow nativeObject: OpaquePointer"))
        XCTAssertTrue(source.contains("retainingBorrowedNativeScrolledWindow nativeObject: OpaquePointer"))
        XCTAssertTrue(source.contains("sinkingFloatingNativeScrolledWindow nativeObject: OpaquePointer"))
        XCTAssertTrue(source.contains("public var horizontalAdjustment: GTKAdjustment {"))
        XCTAssertTrue(source.contains("public var verticalAdjustment: GTKAdjustment {"))
        XCTAssertTrue(source.contains("public func setChild(_ child: GTKView?)"))
        XCTAssertTrue(source.contains("public func setPolicy("))
        XCTAssertTrue(source.contains("open func _didSetChild(_ child: GTKView)"))
        XCTAssertTrue(source.contains("open func _didRemoveChild(_ child: GTKView)"))

        // No second owning native wrapper, no generated handle exposure, no sizing/viewport breadth.
        XCTAssertFalse(source.contains("GTKScrolledWindowHandle"))
        XCTAssertFalse(source.contains("public var scrolledWindowHandle"))
        XCTAssertFalse(source.contains("MinContent"))
        XCTAssertFalse(source.contains("min_content"))
        XCTAssertFalse(source.contains("public var minContent"))
        XCTAssertFalse(source.contains("GtkViewport"))
        XCTAssertFalse(source.contains("public var viewport"))
        XCTAssertFalse(source.contains("stepIncrement"))
        XCTAssertFalse(source.contains("pageIncrement"))
        XCTAssertFalse(source.contains("configure"))
        XCTAssertFalse(source.contains("CGPoint"))
        XCTAssertFalse(source.contains("scrollPosition"))

        // No public adjustment construction or configuration route exists.
        XCTAssertFalse(source.contains("public init(nativeAdjustment"))
        XCTAssertFalse(source.contains("public func configure("))
        XCTAssertFalse(source.contains("public var lower: Double { get set"))
    }

    private func nativeHierarchySource() throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/UltraGTK/GTKNativeHierarchy.swift")
        return try String(contentsOf: url, encoding: .utf8)
    }
}
