import Foundation
import XCTest
import UltraCGTK
@testable import UltraGTK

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

/// Exact native child topology of a box, in native order, as raw widget identities.
@MainActor
private func nativeChildPointers(of box: GTKView) -> [OpaquePointer] {
    var pointers: [OpaquePointer] = []
    var child: UnsafeMutablePointer<GtkWidget>? = gtk_widget_get_first_child(gtkWidget(nativePointer(box)))
    while let current = child {
        pointers.append(OpaquePointer(current))
        child = gtk_widget_get_next_sibling(current)
    }
    return pointers
}

// MARK: - Live GTK/GLib/GDK diagnostic sink
//
// The acceptance invariant is that a candidate-attributable run emits no GTK/GLib/GDK warning or
// critical. Two GLib dispatch routes have to be watched to make that claim falsifiable:
//
//   * the classic route (`g_log`, which is what `g_return_if_fail` uses) reaches handlers installed
//     with `g_log_set_handler()`;
//   * the structured route (what `g_warning()` expands to inside GTK) is dispatched to the writer
//     function installed with `g_log_set_writer_func()` and never visits those handlers at all.
//
// Observing only the first route would let a row pass while silently dropping every warning, so the
// sink installs both, records only ERROR/CRITICAL/WARNING bits, and returns the record stream to its
// pre-capture state when the window closes.

private struct DiagnosticRecord {
    let route: String
    let domain: String
    let level: Int32
    let message: String

    var isWarning: Bool { level & G_LOG_LEVEL_WARNING.rawValue != 0 }
    var isCritical: Bool { level & G_LOG_LEVEL_CRITICAL.rawValue != 0 }
    var isError: Bool { level & G_LOG_LEVEL_ERROR.rawValue != 0 }
}

private final class GTKDiagnosticSink {
    private(set) var records: [DiagnosticRecord] = []

    func record(_ record: DiagnosticRecord) {
        records.append(record)
    }

    func reset() {
        records.removeAll()
    }

    var warningCount: Int { records.filter(\.isWarning).count }
    var criticalCount: Int { records.filter(\.isCritical).count }
    var errorCount: Int { records.filter(\.isError).count }
}

private let diagnosticLevelMaskValue =
    G_LOG_LEVEL_ERROR.rawValue | G_LOG_LEVEL_CRITICAL.rawValue | G_LOG_LEVEL_WARNING.rawValue

private let diagnosticLevelMask = GLogLevelFlags(rawValue: diagnosticLevelMaskValue)

/// Message domains that carry GTK hierarchy diagnostics, plus the default (domain-less) one.
private let diagnosticDomains: [String?] = [nil, "GLib", "Gtk", "Gdk", "GLib-GObject"]

// The two callbacks below are C function pointers, so they are nonisolated; only the main thread
// ever logs during these tests, and the relay only touches the currently open capture window.
private nonisolated(unsafe) var activeDiagnosticSink: GTKDiagnosticSink?
private nonisolated(unsafe) var diagnosticRelayInstalled = false

private let diagnosticLogHandler: GLogFunc = { domain, level, message, userData in
    guard let userData else { return }
    guard level.rawValue & diagnosticLevelMaskValue != 0 else { return }
    let sink = Unmanaged<GTKDiagnosticSink>.fromOpaque(userData).takeUnretainedValue()
    sink.record(
        DiagnosticRecord(
            route: "handler",
            domain: domain.map { String(cString: $0) } ?? "<default>",
            level: level.rawValue,
            message: message.map { String(cString: $0) } ?? "<nil>"
        )
    )
}

private func diagnosticFieldValue(_ fields: UnsafePointer<GLogField>?, _ count: Int, _ key: String) -> String {
    guard let fields else { return "<nofields>" }
    return key.withCString { needle in
        for index in 0 ..< count {
            let field = fields[index]
            guard let fieldKey = field.key, strcmp(fieldKey, needle) == 0, let value = field.value else {
                continue
            }
            if field.length < 0 {
                return String(cString: value.assumingMemoryBound(to: CChar.self))
            }
            return String(decoding: UnsafeRawBufferPointer(start: value, count: field.length), as: UTF8.self)
        }
        return "<missing>"
    }
}

private let diagnosticRelayWriter: GLogWriterFunc = { level, fields, fieldCount, _ in
    if activeDiagnosticSink == nil || level.rawValue & diagnosticLevelMaskValue == 0 {
        return g_log_writer_default(level, fields, fieldCount, nil)
    }
    let count = Int(fieldCount)
    activeDiagnosticSink?.record(
        DiagnosticRecord(
            route: "writer",
            domain: diagnosticFieldValue(fields, count, "LOG_DOMAIN"),
            level: level.rawValue,
            message: diagnosticFieldValue(fields, count, "MESSAGE")
        )
    )
    // Keep the ordinary stderr output intact for everything outside a capture window too.
    return g_log_writer_default(level, fields, fieldCount, nil)
}

@MainActor
private func ensureDiagnosticRelayInstalled() {
    guard !diagnosticRelayInstalled else { return }
    // A GLib writer function cannot be unset once installed, so the relay stays for the process
    // lifetime and delegates to the default writer; capture windows attach and detach the sink.
    g_log_set_writer_func(diagnosticRelayWriter, nil, nil)
    diagnosticRelayInstalled = true
}

@MainActor
private final class DiagnosticCapture {
    let sink = GTKDiagnosticSink()
    private var handlerIDs: [(domain: String?, handlerID: UInt32)] = []
    private var closed = false

    init() {
        ensureDiagnosticRelayInstalled()
        for domain in diagnosticDomains {
            handlerIDs.append(
                (
                    domain,
                    g_log_set_handler(
                        domain,
                        diagnosticLevelMask,
                        diagnosticLogHandler,
                        Unmanaged.passUnretained(sink).toOpaque()
                    )
                )
            )
        }
        activeDiagnosticSink = sink
    }

    /// Always restores handler state, even when a row fails half-way through a scenario. The
    /// recorded stream is kept for inspection; each capture window owns its own sink instance.
    func finish() {
        guard !closed else { return }
        closed = true
        activeDiagnosticSink = nil
        for entry in handlerIDs {
            g_log_remove_handler(entry.domain, entry.handlerID)
        }
        handlerIDs.removeAll()
    }
}

/// Emits one structured Gtk-WARNING and one classic Gtk-CRITICAL on purpose, so sink liveness is
/// proven rather than assumed. Both are deliberate misuse of GLib/GTK entry points inside an isolated
/// capture window, and the acceptance window resets its counter right after its own liveness probe.
@MainActor
private func emitLivenessDiagnostics() {
    let provider = gtk_css_provider_new()
    gtk_css_provider_load_from_string(
        provider,
        "ultra-gtkbox-liveness { this-is-not-a-gtk-property: 1px; }"
    )
    g_object_unref(provider)
    _ = gtk_widget_get_parent(nil)
}

// MARK: - Shared ancestry helper seams

private struct BoundedCycleProbe {
    let result: GTKNativeAncestry
    let providerCalls: Int
    let fallbackBudget: Int

    var reachedFallback: Bool { providerCalls >= fallbackBudget }
}

/// Drives the shared internal traversal over a synthetic A <-> B parent map whose nodes are real
/// widget pointers. The provider is budgeted: after `budget` calls it returns nil, so if repeat
/// detection were ever deleted the walk terminates as `.unparented` and the row fails instead of
/// spinning forever.
@MainActor
private func runBoundedCycleProbe(
    cycleNode first: UnsafeMutablePointer<GtkWidget>,
    cycleNode second: UnsafeMutablePointer<GtkWidget>,
    queried: UnsafeMutablePointer<GtkWidget>,
    budget: Int
) -> BoundedCycleProbe {
    var providerCalls = 0
    let result = gtkNativeAncestry(above: first, for: queried) { node in
        providerCalls += 1
        if providerCalls > budget { return nil }
        if node == first { return second }
        if node == second { return first }
        return nil
    }
    return BoundedCycleProbe(result: result, providerCalls: providerCalls, fallbackBudget: budget)
}

// MARK: - Real-Wayland machine-readable evidence

/// Emits one `GTKBOX_WAYLAND` row only when the frozen requirement it names genuinely holds.
private func emitWaylandRow(
    _ rowID: String,
    key: String,
    pass: Bool,
    file: StaticString = #filePath,
    line: UInt = #line
) -> Bool {
    guard pass else {
        XCTFail("GTKBOX_WAYLAND row=\(rowID) key=\(key) result=FAIL", file: file, line: line)
        return false
    }
    print("GTKBOX_WAYLAND row=\(rowID) key=\(key) result=PASS")
    return true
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

    func testT06DirectAncestorAppendIsRejectedWithoutMutation() {
        MainActor.assumeIsolated {
            let outer = RecordingBox()
            let inner = RecordingBox()
            let outerNative = nativePointer(outer)
            let innerNative = nativePointer(inner)

            outer.append(inner)
            XCTAssertEqual(outer.appends.count, 1)
            XCTAssertEqual(outer.children.count, 1)
            XCTAssertTrue(outer.children[0] === inner)
            XCTAssertNil(nativeParent(of: outer))
            XCTAssertEqual(nativeParent(of: inner), outerNative)
            XCTAssertEqual(nativeChildPointers(of: outer), [innerNative])
            XCTAssertTrue(nativeChildPointers(of: inner).isEmpty)

            inner.append(outer)

            // Native layer: the accepted edge survives and no reciprocal edge is created.
            XCTAssertNil(nativeParent(of: outer))
            XCTAssertEqual(nativeParent(of: inner), outerNative)
            XCTAssertEqual(nativeChildPointers(of: outer), [innerNative])
            XCTAssertTrue(nativeChildPointers(of: inner).isEmpty)
            XCTAssertEqual(nativePointer(outer), outerNative)
            XCTAssertEqual(nativePointer(inner), innerNative)

            // Curated layer.
            XCTAssertEqual(outer.children.count, 1)
            XCTAssertTrue(outer.children[0] === inner)
            XCTAssertTrue(inner.children.isEmpty)

            // Hook layer.
            XCTAssertEqual(inner.appends.count, 0)
            XCTAssertEqual(inner.removes.count, 0)
            XCTAssertEqual(outer.appends.count, 1)
            XCTAssertEqual(outer.removes.count, 0)
        }
    }

    func testT07DeeperAncestorAppendIsRejectedWithoutMutation() {
        MainActor.assumeIsolated {
            let outer = RecordingBox()
            let middle = RecordingBox()
            let inner = RecordingBox()
            let outerNative = nativePointer(outer)
            let middleNative = nativePointer(middle)
            let innerNative = nativePointer(inner)

            outer.append(middle)
            middle.append(inner)
            XCTAssertEqual(outer.appends.count, 1)
            XCTAssertEqual(middle.appends.count, 1)
            XCTAssertNil(nativeParent(of: outer))
            XCTAssertEqual(nativeParent(of: middle), outerNative)
            XCTAssertEqual(nativeParent(of: inner), middleNative)

            // The candidate sits two native parent steps above the destination.
            inner.append(outer)

            XCTAssertNil(nativeParent(of: outer))
            XCTAssertEqual(nativeParent(of: middle), outerNative)
            XCTAssertEqual(nativeParent(of: inner), middleNative)
            XCTAssertEqual(nativeChildPointers(of: outer), [middleNative])
            XCTAssertEqual(nativeChildPointers(of: middle), [innerNative])
            XCTAssertTrue(nativeChildPointers(of: inner).isEmpty)

            XCTAssertEqual(outer.children.count, 1)
            XCTAssertTrue(outer.children[0] === middle)
            XCTAssertEqual(middle.children.count, 1)
            XCTAssertTrue(middle.children[0] === inner)
            XCTAssertTrue(inner.children.isEmpty)

            XCTAssertEqual(inner.appends.count, 0)
            XCTAssertEqual(inner.removes.count, 0)
            XCTAssertEqual(outer.appends.count, 1)
            XCTAssertEqual(middle.appends.count, 1)
        }
    }

    func testT08NativeAliasAncestorAppendIsRejectedWithoutMutation() {
        MainActor.assumeIsolated {
            let outer = RecordingBox()
            let inner = RecordingBox()
            let outerNative = nativePointer(outer)
            let innerNative = nativePointer(inner)

            outer.append(inner)
            XCTAssertEqual(outer.appends.count, 1)
            XCTAssertEqual(nativeParent(of: inner), outerNative)

            guard let aliasOuter = GTKView(retainingBorrowedNativeWidget: outerNative) else {
                XCTFail("borrowed alias wrapper for the ancestor native widget was rejected")
                return
            }
            XCTAssertEqual(nativePointer(aliasOuter), outerNative)
            XCTAssertNil(nativeParent(of: aliasOuter))

            inner.append(aliasOuter)

            // Exact native pointer identity, not Swift identity, drives the rejection.
            XCTAssertTrue(inner.children.isEmpty)
            XCTAssertEqual(inner.appends.count, 0)
            XCTAssertEqual(inner.removes.count, 0)
            XCTAssertNil(nativeParent(of: aliasOuter))
            XCTAssertNil(nativeParent(of: outer))
            XCTAssertEqual(nativeParent(of: inner), outerNative)
            XCTAssertTrue(nativeChildPointers(of: inner).isEmpty)
            XCTAssertEqual(nativeChildPointers(of: outer), [innerNative])
            XCTAssertEqual(outer.children.count, 1)
            XCTAssertTrue(outer.children[0] === inner)

            // The same shape through the original wrapper behaves identically.
            inner.append(outer)
            XCTAssertTrue(inner.children.isEmpty)
            XCTAssertEqual(inner.appends.count, 0)
            XCTAssertNil(nativeParent(of: outer))
            XCTAssertEqual(nativeParent(of: inner), outerNative)
            XCTAssertTrue(nativeChildPointers(of: inner).isEmpty)
        }
    }

    func testT09SharedAncestryHelperTruthTableWithBoundedCycleProvider() {
        MainActor.assumeIsolated {
            let startBox = GTKBox()
            let queriedLabel = GTKLabel("queried")
            let loopLabel = GTKLabel("loop")
            let outsideLabel = GTKLabel("outside")
            let startWidget = gtkWidget(nativePointer(startBox))
            let queriedWidget = gtkWidget(nativePointer(queriedLabel))
            let loopWidget = gtkWidget(nativePointer(loopLabel))
            let outsideWidget = gtkWidget(nativePointer(outsideLabel))

            // A. Nothing above the start is unparented.
            XCTAssertEqual(
                gtkNativeAncestry(above: startWidget, for: queriedWidget) { _ in nil },
                .unparented
            )

            // B. The queried pointer on the very first observed ancestor is found.
            XCTAssertEqual(
                gtkNativeAncestry(above: startWidget, for: queriedWidget) { node in
                    node == startWidget ? queriedWidget : nil
                },
                .found
            )

            // C. The queried pointer wins before any later repetition could be consulted.
            var precedenceCalls = 0
            XCTAssertEqual(
                gtkNativeAncestry(above: startWidget, for: queriedWidget) { node in
                    precedenceCalls += 1
                    if node == startWidget { return loopWidget }
                    if node == loopWidget { return queriedWidget }
                    // This mapping closes the loop. A correct walk never reaches it.
                    if node == queriedWidget { return loopWidget }
                    return nil
                },
                .found
            )
            XCTAssertEqual(precedenceCalls, 2)

            // D. A synthetic A <-> B cycle is cyclic, and cyclic arrives before the bounded fallback.
            let probe = runBoundedCycleProbe(
                cycleNode: startWidget,
                cycleNode: loopWidget,
                queried: outsideWidget,
                budget: 32
            )
            XCTAssertEqual(probe.result, .cyclic)
            XCTAssertGreaterThan(probe.providerCalls, 0)
            XCTAssertLessThan(probe.providerCalls, probe.fallbackBudget)
            XCTAssertFalse(probe.reachedFallback)

            // The production default provider is the real native parent lookup, and the frozen
            // direction is destination-up querying the candidate.
            let destination = RecordingBox()
            let candidate = GTKLabel("candidate")
            destination.append(candidate)
            XCTAssertEqual(
                gtkNativeAncestry(
                    above: gtkWidget(nativePointer(candidate)),
                    for: gtkWidget(nativePointer(destination))
                ),
                .found
            )
            XCTAssertEqual(
                gtkNativeAncestry(
                    above: gtkWidget(nativePointer(destination)),
                    for: gtkWidget(nativePointer(candidate))
                ),
                .unparented
            )
        }
    }

    func testT10ValidAppendAfterAncestorRefusalStaysHealthy() {
        MainActor.assumeIsolated {
            let outer = RecordingBox()
            let inner = RecordingBox()
            let outerNative = nativePointer(outer)
            let innerNative = nativePointer(inner)

            outer.append(inner)
            inner.append(outer)
            XCTAssertEqual(inner.appends.count, 0)
            XCTAssertTrue(inner.children.isEmpty)

            let fresh = GTKLabel("fresh")
            let freshNative = nativePointer(fresh)
            inner.append(fresh)

            XCTAssertEqual(inner.appends.count, 1)
            XCTAssertEqual(inner.children.count, 1)
            XCTAssertTrue(inner.children[0] === fresh)
            XCTAssertEqual(nativeParent(of: fresh), innerNative)
            XCTAssertEqual(nativeChildPointers(of: inner), [freshNative])

            guard let record = inner.appends.first else {
                XCTFail("the append hook did not fire after an earlier ancestor refusal")
                return
            }
            XCTAssertTrue(record.child === fresh)
            XCTAssertEqual(record.childNativePointer, freshNative)
            XCTAssertEqual(record.boxNativePointer, innerNative)
            XCTAssertEqual(record.parentAtCallback, innerNative)
            XCTAssertEqual(record.childrenAtCallback.count, 1)
            XCTAssertTrue(record.childrenAtCallback[0] === fresh)

            XCTAssertEqual(outer.appends.count, 1)
            XCTAssertEqual(outer.children.count, 1)
            XCTAssertTrue(outer.children[0] === inner)
            XCTAssertEqual(nativeParent(of: inner), outerNative)
        }
    }

    func testT11DiagnosticSinkCapturesWarningAndCriticalLevels() {
        MainActor.assumeIsolated {
            let capture = DiagnosticCapture()
            defer { capture.finish() }

            emitLivenessDiagnostics()

            XCTAssertGreaterThanOrEqual(capture.sink.warningCount, 1)
            XCTAssertGreaterThanOrEqual(capture.sink.criticalCount, 1)
            XCTAssertGreaterThanOrEqual(capture.sink.records.count, 2)
            XCTAssertTrue(
                capture.sink.records.contains { $0.isWarning && $0.message.contains("this-is-not-a-gtk-property") },
                "the captured warning must be the deliberately emitted liveness warning"
            )
        }
    }

    /// Real-Wayland acceptance evidence for the frozen W01...W16 requirement rows. Each row is
    /// printed only after its own assertions genuinely hold, so a missing row is itself a failure.
    func testT12RealWaylandGTKBoxAncestorAcceptanceRows() throws {
        guard ProcessInfo.processInfo.environment["XDG_SESSION_TYPE"] == "wayland" else {
            throw XCTSkip("GTKBOX_WAYLAND rows require a real Wayland session (XDG_SESSION_TYPE=wayland)")
        }
        MainActor.assumeIsolated {
            let capture = DiagnosticCapture()
            defer { capture.finish() }

            // Prove the sink is live *inside* this run, then reset the counter so liveness output can
            // never contaminate the zero-diagnostic acceptance measured below.
            emitLivenessDiagnostics()
            XCTAssertGreaterThanOrEqual(capture.sink.warningCount, 1)
            XCTAssertGreaterThanOrEqual(capture.sink.criticalCount, 1)
            capture.sink.reset()

            var emittedRows = 0
            func row(_ id: String, key: String, pass: Bool) -> Bool {
                guard emitWaylandRow(id, key: key, pass: pass) else { return false }
                emittedRows += 1
                return true
            }

            // W01: a real toplevel window path is built on the live display.
            var windowBuilt = false
            var windowPresented = false
            var rootAttached = false
            let application = GTKApplication(applicationID: "com.uikitultra.gtkbox.ancestorcycle.wayland")
            _ = application.onActivate { activatedApplication in
                let window = activatedApplication.makeWindow()
                window.title = "UltraGTK GTKBox ancestor cycle"
                window.setDefaultSize(width: 320, height: 180)
                let root = GTKBox()
                root.append(GTKLabel("gtkbox ancestor cycle"))
                window.setChild(root)
                rootAttached = !root.children.isEmpty
                window.present()
                windowPresented = true
                windowBuilt = true
                activatedApplication.quit()
            }
            let runStatus = application.run()
            _ = row(
                "W01",
                key: "displayWindowSetup",
                pass: runStatus == 0 && windowBuilt && windowPresented && rootAttached
            )

            // W02: a valid append establishes the exact native parent, one retained child, one hook.
            let outer = RecordingBox()
            let inner = RecordingBox()
            let outerNative = nativePointer(outer)
            let innerNative = nativePointer(inner)
            outer.append(inner)
            let validHook = outer.appends.first
            _ = row(
                "W02",
                key: "validAppendNativeParentRetainedChildHook",
                pass: outer.appends.count == 1
                    && outer.children.count == 1
                    && outer.children.first === inner
                    && nativeParent(of: inner) == outerNative
                    && nativeChildPointers(of: outer) == [innerNative]
                    && validHook?.child === inner
                    && validHook?.boxNativePointer == outerNative
                    && validHook?.parentAtCallback == outerNative
                    && validHook?.childrenAtCallback.count == 1
            )

            let outerParentBefore = nativeParent(of: outer)
            let innerParentBefore = nativeParent(of: inner)
            let outerRetainedBefore = outer.children.count
            let innerAppendsBefore = inner.appends.count

            // W03...W05: direct reciprocal ancestor append and its unchanged three-layer state.
            inner.append(outer)
            _ = row(
                "W03",
                key: "directAncestorAppendRejected",
                pass: inner.appends.count == 0 && inner.children.isEmpty
            )
            _ = row(
                "W04",
                key: "directNativeHierarchyUnchanged",
                pass: nativeParent(of: outer) == outerParentBefore
                    && nativeParent(of: inner) == innerParentBefore
                    && nativeChildPointers(of: outer) == [innerNative]
                    && nativeChildPointers(of: inner).isEmpty
            )
            _ = row(
                "W05",
                key: "directRetainedAndHookStateUnchanged",
                pass: outer.children.count == outerRetainedBefore
                    && outer.children.first === inner
                    && inner.appends.count == innerAppendsBefore
                    && inner.removes.count == 0
                    && outer.appends.count == 1
            )

            // W06/W07: deeper ancestor append and its unchanged hierarchy.
            let deepOuter = RecordingBox()
            let deepMiddle = RecordingBox()
            let deepInner = RecordingBox()
            let deepOuterNative = nativePointer(deepOuter)
            let deepMiddleNative = nativePointer(deepMiddle)
            let deepInnerNative = nativePointer(deepInner)
            deepOuter.append(deepMiddle)
            deepMiddle.append(deepInner)
            let deepSetupClean = deepOuter.appends.count == 1
                && deepMiddle.appends.count == 1
                && nativeParent(of: deepOuter) == nil
                && nativeParent(of: deepMiddle) == deepOuterNative
                && nativeParent(of: deepInner) == deepMiddleNative
            deepInner.append(deepOuter)
            _ = row(
                "W06",
                key: "deeperAncestorAppendRejected",
                pass: deepSetupClean && deepInner.appends.count == 0 && deepInner.children.isEmpty
            )
            _ = row(
                "W07",
                key: "deeperNativeAndCuratedHierarchyUnchanged",
                pass: nativeParent(of: deepOuter) == nil
                    && nativeParent(of: deepMiddle) == deepOuterNative
                    && nativeParent(of: deepInner) == deepMiddleNative
                    && nativeChildPointers(of: deepOuter) == [deepMiddleNative]
                    && nativeChildPointers(of: deepMiddle) == [deepInnerNative]
                    && nativeChildPointers(of: deepInner).isEmpty
                    && deepOuter.children.count == 1
                    && deepOuter.children.first === deepMiddle
                    && deepMiddle.children.count == 1
                    && deepMiddle.children.first === deepInner
                    && deepInner.children.isEmpty
                    && deepInner.appends.count == 0
            )

            // W08/W09: native-alias ancestor append, rejected on exact native pointer identity.
            let aliasHolder = RecordingBox()
            let aliasOwner = RecordingBox()
            let aliasHolderNative = nativePointer(aliasHolder)
            let aliasOwnerNative = nativePointer(aliasOwner)
            aliasHolder.append(aliasOwner)
            guard let aliasWrapper = GTKView(retainingBorrowedNativeWidget: aliasHolderNative) else {
                _ = row("W08", key: "nativeAliasAncestorAppendRejected", pass: false)
                _ = row("W09", key: "aliasRejectionUsesExactNativeIdentityAndCuratedStateUnchanged", pass: false)
                return
            }
            aliasOwner.append(aliasWrapper)
            _ = row(
                "W08",
                key: "nativeAliasAncestorAppendRejected",
                pass: aliasOwner.appends.count == 0 && aliasOwner.children.isEmpty
            )
            _ = row(
                "W09",
                key: "aliasRejectionUsesExactNativeIdentityAndCuratedStateUnchanged",
                pass: nativePointer(aliasWrapper) == aliasHolderNative
                    && nativeParent(of: aliasWrapper) == nil
                    && nativeParent(of: aliasHolder) == nil
                    && nativeParent(of: aliasOwner) == aliasHolderNative
                    && nativeChildPointers(of: aliasOwner).isEmpty
                    && nativeChildPointers(of: aliasHolder) == [aliasOwnerNative]
                    && aliasHolder.children.count == 1
                    && aliasHolder.children.first === aliasOwner
                    && aliasOwner.children.isEmpty
                    && aliasOwner.appends.count == 0
                    && aliasOwner.removes.count == 0
            )

            // W10: an ordinary unparented non-ancestor child still appends after those refusals.
            let lateChild = GTKLabel("post-refusal-child")
            let lateChildNative = nativePointer(lateChild)
            aliasOwner.append(lateChild)
            let lateHook = aliasOwner.appends.first
            _ = row(
                "W10",
                key: "validAppendAfterRefusalSucceeds",
                pass: aliasOwner.appends.count == 1
                    && aliasOwner.children.count == 1
                    && aliasOwner.children.first === lateChild
                    && nativeParent(of: lateChild) == aliasOwnerNative
                    && nativeChildPointers(of: aliasOwner) == [lateChildNative]
                    && lateHook?.child === lateChild
                    && lateHook?.parentAtCallback == aliasOwnerNative
                    && lateHook?.childrenAtCallback.count == 1
            )

            // W11/W12/W13: remove authority stays exactly as accepted before this correction.
            let removeBox = RecordingBox()
            let keptChild = GTKLabel("kept")
            let releasedChild = GTKLabel("released")
            let removeBoxNative = nativePointer(removeBox)
            removeBox.append(keptChild)
            removeBox.append(releasedChild)
            removeBox.remove(releasedChild)
            _ = row(
                "W11",
                key: "exactWrapperRemoveSucceeds",
                pass: removeBox.removes.count == 1
                    && removeBox.removes.first?.child === releasedChild
                    && removeBox.children.count == 1
                    && removeBox.children.first === keptChild
                    && nativeParent(of: releasedChild) == nil
                    && nativeParent(of: keptChild) == removeBoxNative
            )
            if let keptAlias = GTKView(retainingBorrowedNativeWidget: nativePointer(keptChild)) {
                removeBox.remove(keptAlias)
            } else {
                XCTFail("borrowed alias wrapper for the retained child was rejected")
            }
            _ = row(
                "W12",
                key: "aliasRemoveStaysRejected",
                pass: removeBox.removes.count == 1
                    && removeBox.children.count == 1
                    && removeBox.children.first === keptChild
                    && nativeParent(of: keptChild) == removeBoxNative
            )
            removeBox.remove(keptChild)
            removeBox.remove(keptChild)
            _ = row(
                "W13",
                key: "repeatedRemoveStaysIdempotent",
                pass: removeBox.removes.count == 2
                    && removeBox.children.isEmpty
                    && nativeParent(of: keptChild) == nil
                    && nativeChildPointers(of: removeBox).isEmpty
            )

            // W14: the bounded synthetic cycle row over the shared internal helper passes here too.
            let cycleFirst = GTKLabel("cycle-first")
            let cycleSecond = GTKLabel("cycle-second")
            let cycleQueried = GTKLabel("cycle-queried")
            let cycleProbe = runBoundedCycleProbe(
                cycleNode: gtkWidget(nativePointer(cycleFirst)),
                cycleNode: gtkWidget(nativePointer(cycleSecond)),
                queried: gtkWidget(nativePointer(cycleQueried)),
                budget: 32
            )
            _ = row(
                "W14",
                key: "boundedSyntheticCycleHelperRow",
                pass: cycleProbe.result == .cyclic
                    && cycleProbe.providerCalls > 0
                    && cycleProbe.providerCalls < cycleProbe.fallbackBudget
                    && !cycleProbe.reachedFallback
            )

            // W15: no candidate-attributable GTK/GLib/GDK warning or critical reached the live sink.
            let diagnostics = capture.sink.records
            _ = row(
                "W15",
                key: "candidateAttributableDiagnosticsZero",
                pass: diagnostics.isEmpty
            )
            if !diagnostics.isEmpty {
                for record in diagnostics {
                    print(
                        "GTKBOX_WAYLAND diagnostic route=\(record.route) domain=\(record.domain) "
                            + "level=\(record.level) message=\(record.message)"
                    )
                }
            }

            // W16: the scenario reached its end without hanging and with every earlier row emitted.
            _ = row(
                "W16",
                key: "cleanTerminationNoHang",
                pass: emittedRows == 15 && diagnostics.isEmpty
            )

            XCTAssertEqual(emittedRows, 16, "every frozen W row must be emitted as PASS")
        }
    }
}
