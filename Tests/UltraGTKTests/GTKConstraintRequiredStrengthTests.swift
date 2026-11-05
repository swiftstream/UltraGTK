import Foundation
import XCTest
import UltraCGTK
#if os(Linux)
    import Glibc
#endif
@testable import UltraGTK

private let nativeWeakValue = Int(GTKConstraintNativeStrength.weak.rawValue)
private let nativeMediumValue = Int(GTKConstraintNativeStrength.medium.rawValue)
private let nativeStrongValue = Int(GTKConstraintNativeStrength.strong.rawValue)
private let nativeRequiredValue = Int(GTKConstraintNativeStrength.required.rawValue)

@MainActor
private func constraintNativeWidget(_ view: GTKView) -> UnsafeMutablePointer<GtkWidget> {
    view.withNativeWidget { pointer in
        UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: GtkWidget.self)
    }
}

// MARK: - Material layout-model observation (test-only)
//
// The material rows need the parent's *live* GtkConstraintLayout membership, so it is enumerated
// directly through UltraCGTK. Pointer identity is the only comparison performed: a saved superseded
// constraint address is never dereferenced, and every obtained model item plus the model object
// itself is unref'd exactly once. No production bridge symbol is involved.

/// `GtkConstraintLayout` is imported as an opaque type, so the layout-manager pointer is handed over as
/// the opaque reference the callee expects rather than through a spelled-out nominal type.
@MainActor
private func requiredLayoutModelSnapshot(parent: GTKView) -> (items: Int, identities: [UInt]) {
    guard let layoutManager = gtk_widget_get_layout_manager(constraintNativeWidget(parent)) else {
        return (0, [])
    }
    guard let model = gtk_constraint_layout_observe_constraints(
        OpaquePointer(UnsafeMutableRawPointer(layoutManager))
    ) else {
        return (0, [])
    }
    let items = Int(g_list_model_get_n_items(model))
    var identities: [UInt] = []
    for position in 0..<items {
        guard let item = g_list_model_get_item(model, guint(position)) else { continue }
        identities.append(UInt(bitPattern: item))
        g_object_unref(item)
    }
    g_object_unref(UnsafeMutableRawPointer(model))
    return (items, identities)
}

// MARK: - Material geometry polling (bounded, real allocation only)
/// Local main-context progress between samples. `may_block` stays false, so the only wait bound is
/// the poll count; a compositor that stops ticking produces a fail-closed miss rather than a hang.
@MainActor
private func requiredPumpMainContext() {
    while g_main_context_pending(nil) != 0 {
        _ = g_main_context_iteration(nil, 0)
    }
    if let display = gdk_display_get_default() {
        gdk_display_flush(display)
    }
}

@MainActor
private func requiredPollAllocationWidth(of view: GTKView, expected: Int32) -> (polls: Int, width: Int32) {
    let widget = constraintNativeWidget(view)
    var polls = 0
    while polls < 250 {
        polls += 1
        requiredPumpMainContext()
        let width = gtk_widget_get_width(widget)
        if width == expected {
            return (polls, width)
        }
        usleep(20_000)
    }
    return (polls, gtk_widget_get_width(widget))
}

// MARK: - Classic-route diagnostic capture (accepted GTKSpinnerTests semantics)
private struct RequiredDiagnosticRecord {
    let domain: String
    let level: Int32
    let message: String

    var isWarning: Bool { level & G_LOG_LEVEL_WARNING.rawValue != 0 }
    var isCritical: Bool { level & G_LOG_LEVEL_CRITICAL.rawValue != 0 }
}

/// Callback writes and test-thread reads/resets are serialized by `lock`: a GLib log handler may run
/// on any thread, so the array is never touched outside the lock. Test-only.
private final class RequiredDiagnosticSink: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [RequiredDiagnosticRecord] = []

    var records: [RequiredDiagnosticRecord] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func record(_ record: RequiredDiagnosticRecord) {
        lock.lock()
        storage.append(record)
        lock.unlock()
    }

    func reset() {
        lock.lock()
        storage.removeAll()
        lock.unlock()
    }

    var warningCount: Int { records.filter(\.isWarning).count }
    var criticalCount: Int { records.filter(\.isCritical).count }
}

/// `G_LOG_LEVEL_ERROR` is absent on purpose: GLib treats it as fatal, so a handler installed without
/// `G_LOG_FLAG_FATAL` can never observe it.
private let requiredDiagnosticLevelMaskValue =
    G_LOG_LEVEL_CRITICAL.rawValue | G_LOG_LEVEL_WARNING.rawValue

private let requiredDiagnosticLevelMask = GLogLevelFlags(rawValue: requiredDiagnosticLevelMaskValue)

private let requiredDiagnosticDomains: [String?] = [nil, "GLib", "Gtk", "Gdk", "GLib-GObject"]

private let requiredDiagnosticLogHandler: GLogFunc = { domain, level, message, userData in
    guard let userData else { return }
    guard level.rawValue & requiredDiagnosticLevelMaskValue != 0 else { return }
    let sink = Unmanaged<RequiredDiagnosticSink>.fromOpaque(userData).takeUnretainedValue()
    sink.record(
        RequiredDiagnosticRecord(
            domain: domain.map { String(cString: $0) } ?? "<default>",
            level: level.rawValue,
            message: message.map { String(cString: $0) } ?? "<nil>"
        )
    )
}

@MainActor
private final class RequiredDiagnosticCapture {
    let sink = RequiredDiagnosticSink()
    private var handlers: [(domain: String?, id: UInt32)] = []
    private var closed = false

    init() {
        for domain in requiredDiagnosticDomains {
            handlers.append(
                (
                    domain,
                    g_log_set_handler(
                        domain,
                        requiredDiagnosticLevelMask,
                        requiredDiagnosticLogHandler,
                        Unmanaged.passUnretained(sink).toOpaque()
                    )
                )
            )
        }
    }

    func finish() {
        guard !closed else { return }
        closed = true
        for entry in handlers {
            g_log_remove_handler(entry.domain, entry.id)
        }
        handlers.removeAll()
    }
}

// MARK: - Structured-route (descriptor 2) witness
//
// This file never installs `g_log_set_writer_func()`: GLib permits one writer per process and traps on
// a second installation. Flushes use `fflush(nil)` because the C `stderr` global is rejected under
// Swift 6 strict concurrency.
private final class RequiredStderrCapture {
    let label: String
    private let path = NSTemporaryDirectory() + "ultragtk-required-stderr-\(UUID().uuidString).log"
    private var savedDescriptor: Int32 = -1
    private var isActive = false
    private var livenessMark: Int?

    init(label: String) {
        self.label = label
    }

    func start() {
        guard !isActive else { return }
        fflush(nil)
        let descriptor = open(path, O_WRONLY | O_CREAT | O_TRUNC, mode_t(0o644))
        guard descriptor >= 0 else { return }
        savedDescriptor = dup(2)
        _ = dup2(descriptor, 2)
        close(descriptor)
        isActive = true
    }

    func stop() {
        guard isActive else { return }
        fflush(nil)
        if savedDescriptor >= 0 {
            _ = dup2(savedDescriptor, 2)
            close(savedDescriptor)
        }
        savedDescriptor = -1
        isActive = false
        surfaceCapturedBytes()
    }

    deinit {
        stop()
        try? FileManager.default.removeItem(atPath: path)
    }

    func mark() -> Int {
        fflush(nil)
        let length = (try? Data(contentsOf: URL(fileURLWithPath: path)).count) ?? 0
        livenessMark = length
        return length
    }

    func text(after offset: Int) -> String {
        fflush(nil)
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return "" }
        guard data.count > offset else { return "" }
        return String(decoding: data.dropFirst(offset), as: UTF8.self)
    }

    private func surfaceCapturedBytes() {
        let data = (try? Data(contentsOf: URL(fileURLWithPath: path))) ?? Data()
        let split = min(livenessMark ?? data.count, data.count)
        let liveness = String(decoding: data.prefix(split), as: UTF8.self)
        let candidate = String(decoding: data.dropFirst(split), as: UTF8.self)
        for segment in [(name: "liveness", text: liveness), (name: "candidate", text: candidate)] {
            print("ULTRAGTK_REQUIRED_STDERR_BEGIN label=\(label) segment=\(segment.name) bytes=\(segment.text.utf8.count)")
            print(segment.text.isEmpty ? "<none captured>" : segment.text)
            print("ULTRAGTK_REQUIRED_STDERR_END label=\(label) segment=\(segment.name)")
        }
    }
}

private func requiredHasWarningMarker(_ text: String) -> Bool {
    text.contains("WARNING")
}

private func requiredHasCriticalMarker(_ text: String) -> Bool {
    text.contains("CRITICAL")
}

/// `g_log` is variadic and therefore unavailable to Swift, so both probes go through real entry points:
/// a GTK CSS parse failure produces a structured warning, a `g_return_if_fail` inside GTK a classic
/// critical.
@MainActor
private func emitRequiredWarningLiveness() {
    let provider = gtk_css_provider_new()
    gtk_css_provider_load_from_string(
        provider,
        "ultra-gtkrequired-liveness { this-is-not-a-gtk-property: 1px; }"
    )
    g_object_unref(provider)
}

@MainActor
private func emitRequiredCriticalLiveness() {
    _ = gtk_widget_get_parent(nil)
}

/// With `JOURNAL_STREAM` set, GLib's default writer may send structured records to the journal instead
/// of descriptor 2, which would make the witness silently vacuous.
@MainActor
private func expectRequiredNoJournaldEnvironment(
    _ row: String,
    file: StaticString = #filePath,
    line: UInt = #line
) {
    XCTAssertNil(
        ProcessInfo.processInfo.environment["JOURNAL_STREAM"],
        "\(row) must execute with JOURNAL_STREAM unset so the structured route stays on descriptor 2"
    )
}

/// An installed handler legitimately absorbs classic criticals before the default writer prints them,
/// so the stderr witness's own critical sensitivity is proven in a separate handler-free window.
@MainActor
private func proveRequiredStderrWitnessSeesCriticals() {
    expectRequiredNoJournaldEnvironment("stderr-witness-critical-probe")
    let stderrCapture = RequiredStderrCapture(label: "stderr-witness-critical-probe")
    stderrCapture.start()
    emitRequiredCriticalLiveness()
    let captured = stderrCapture.text(after: 0)
    stderrCapture.stop()
    XCTAssertTrue(requiredHasCriticalMarker(captured), "the stderr witness must observe a deliberate critical")
}

@MainActor
private func requiredHexAddress(_ value: UInt?) -> String {
    guard let value else { return "<nil>" }
    return "0x" + String(value, radix: 16)
}

/// Proves each condition and prints its row only when it is true, so a missing row is itself a failure.
private func emitRequiredWaylandRow(
    _ rowID: String,
    key: String,
    pass: Bool,
    file: StaticString = #filePath,
    line: UInt = #line
) -> Bool {
    guard pass else {
        XCTFail("ULTRAGTK_REQUIRED_WAYLAND row=\(rowID) key=\(key) result=FAIL", file: file, line: line)
        return false
    }
    print("ULTRAGTK_REQUIRED_WAYLAND row=\(rowID) key=\(key) result=PASS")
    return true
}

/// Proves the GTK-native named strength surface and REQUIRED-safe replacement behavior.
///
/// Transient overlap is excluded by the static bridge ordering
/// (create detached -> prove old presence -> detach old -> attach replacement);
/// these rows witness the resulting identity/count state.
final class GTKConstraintRequiredStrengthTests: XCTestCase {
    override func setUp() {
        super.setUp()
        gtk_init()
    }

    // R05-R09: named native strengths are forwarded truthfully and never report clamping.
    func testNativeNamedStrengthsForwardExactGTKValues() {
        MainActor.assumeIsolated {
            XCTAssertEqual(
                GTKConstraintNativeStrength.allCases.map(\.rawValue),
                [1, 1000, 1_000_000_000, 1_001_001_000]
            )

            let parent = GTKFreeView()
            let child = GTKLabel("child")
            parent.append(child)

            let cases: [(native: GTKConstraintNativeStrength, expected: Int)] = [
                (.weak, nativeWeakValue),
                (.medium, nativeMediumValue),
                (.strong, nativeStrongValue),
                (.required, nativeRequiredValue),
            ]
            for testCase in cases {
                let handle = try! GTKConstraint.install(
                    in: parent,
                    target: child,
                    targetAttribute: .width,
                    relation: .equal,
                    constant: 80,
                    nativeStrength: testCase.native
                )
                XCTAssertEqual(handle.nativeStrength, testCase.expected, "native \(testCase.native) must reach GTK unchanged")
                XCTAssertFalse(handle.strengthWasClamped, "named native strengths are never clamped")
                XCTAssertTrue(handle.isActive)
                XCTAssertEqual(parent.constraintCount, 1)
                handle.remove()
            }
            XCTAssertEqual(parent.constraintCount, 0)
        }
    }

    // Only the four declared GTK classes are reachable through the named surface.
    func testNativeStrengthEnumAcceptsOnlyDeclaredValues() {
        XCTAssertEqual(GTKConstraintNativeStrength(rawValue: 1_001_001_000), .required)
        XCTAssertEqual(GTKConstraintNativeStrength(rawValue: 1_000_000_000), .strong)
        XCTAssertNil(GTKConstraintNativeStrength(rawValue: 750))
        XCTAssertNil(GTKConstraintNativeStrength(rawValue: 1001))
        XCTAssertNil(GTKConstraintNativeStrength(rawValue: 0))
        XCTAssertNil(GTKConstraintNativeStrength(rawValue: -1))
    }

    // R10-R16: REQUIRED install, then REQUIRED constant update through the replace primitive.
    func testRequiredConstantUpdateReplacesNativeConstraintExactlyOnce() {
        MainActor.assumeIsolated {
            let parent = GTKFreeView()
            let child = GTKLabel("child")
            parent.append(child)

            let handle = try! GTKConstraint.install(
                in: parent,
                target: child,
                targetAttribute: .width,
                relation: .equal,
                constant: 80,
                nativeStrength: .required
            )

            XCTAssertEqual(handle.nativeStrength, nativeRequiredValue)
            XCTAssertEqual(handle.nativeConstant, 80)
            XCTAssertEqual(parent.constraintCount, 1)

            let handleIdentity = ObjectIdentifier(handle)
            let oldNativeIdentity = handle.nativeIdentity!

            try! handle.update(constant: 120)

            XCTAssertEqual(ObjectIdentifier(handle), handleIdentity)
            XCTAssertEqual(handle.nativeConstant, 120)
            XCTAssertEqual(handle.nativeStrength, nativeRequiredValue)
            XCTAssertEqual(parent.constraintCount, 1)
            XCTAssertTrue(handle.isActive)

            let newNativeIdentity = handle.nativeIdentity!
            XCTAssertNotEqual(newNativeIdentity, oldNativeIdentity)
        }
    }

    // A rejected update must not commit Swift handle state nor disturb the attached constraint.
    func testFailedUpdateLeavesNativeAndSwiftStateIntact() {
        MainActor.assumeIsolated {
            let parent = GTKFreeView()
            let child = GTKLabel("child")
            parent.append(child)
            let handle = try! GTKConstraint.install(
                in: parent,
                target: child,
                targetAttribute: .width,
                relation: .equal,
                constant: 80,
                nativeStrength: .required
            )
            let nativeIdentity = handle.nativeIdentity!

            do {
                try handle.update(strength: Float.nan)
                XCTFail("NaN legacy strength must be rejected")
            } catch {
                XCTAssertEqual(error as? GTKConstraintError, .structuralConflict(.invalidStrength))
            }

            do {
                try handle.update(strength: 0)
                XCTFail("zero legacy strength must be rejected")
            } catch {
                XCTAssertEqual(error as? GTKConstraintError, .structuralConflict(.invalidStrength))
            }

            do {
                try handle.update(constant: Double.infinity)
                XCTFail("non-finite constant must be rejected")
            } catch {
                XCTAssertEqual(error as? GTKConstraintError, .structuralConflict(.invalidConstant))
            }

            XCTAssertEqual(handle.nativeIdentity, nativeIdentity)
            XCTAssertEqual(handle.nativeConstant, 80)
            XCTAssertEqual(handle.nativeStrength, nativeRequiredValue)
            XCTAssertFalse(handle.strengthWasClamped)
            XCTAssertEqual(parent.constraintCount, 1)
        }
    }

    // R17: native REQUIRED -> normalized transition.
    func testRequiredHandleTransitionsToNormalizedStrength() {
        MainActor.assumeIsolated {
            let parent = GTKFreeView()
            let child = GTKLabel("child")
            parent.append(child)
            let handle = try! GTKConstraint.install(
                in: parent,
                target: child,
                targetAttribute: .width,
                relation: .equal,
                constant: 80,
                nativeStrength: .required
            )
            let oldNativeIdentity = handle.nativeIdentity!

            try! handle.update(strength: 750)

            XCTAssertEqual(handle.nativeStrength, 750)
            XCTAssertFalse(handle.strengthWasClamped)
            XCTAssertEqual(handle.nativeConstant, 80)
            XCTAssertEqual(parent.constraintCount, 1)
            XCTAssertNotEqual(handle.nativeIdentity!, oldNativeIdentity)
        }
    }

    // R18: normalized -> native REQUIRED transition, then mode-preserving constant update.
    func testNormalizedHandleTransitionsToRequiredStrength() {
        MainActor.assumeIsolated {
            let parent = GTKFreeView()
            let child = GTKLabel("child")
            parent.append(child)
            let handle = try! GTKConstraint.install(
                in: parent,
                target: child,
                targetAttribute: .width,
                relation: .equal,
                constant: 80,
                strength: 750
            )
            XCTAssertEqual(handle.nativeStrength, 750)

            try! handle.update(nativeStrength: .required)

            XCTAssertEqual(handle.nativeStrength, nativeRequiredValue)
            XCTAssertFalse(handle.strengthWasClamped)
            XCTAssertEqual(handle.nativeConstant, 80)
            XCTAssertEqual(parent.constraintCount, 1)

            try! handle.update(constant: 90)
            XCTAssertEqual(handle.nativeStrength, nativeRequiredValue)
            XCTAssertEqual(handle.nativeConstant, 90)
            XCTAssertEqual(parent.constraintCount, 1)
        }
    }

    // R19: refresh() preserves the native REQUIRED request mode while refolding margins.
    func testRefreshOnRequiredHandlePreservesNativeRequiredMode() {
        MainActor.assumeIsolated {
            let parent = GTKFreeView()
            let target = GTKLabel("target")
            parent.append(target)
            let handle = try! GTKConstraint.install(
                in: parent,
                target: target,
                targetAttribute: .topMargin,
                relation: .equal,
                source: parent,
                sourceAttribute: .top,
                constant: 10,
                nativeStrength: .required
            )
            XCTAssertEqual(handle.nativeConstant, 10)

            gtk_widget_set_margin_top(constraintNativeWidget(target), 4)
            try! handle.refresh()

            XCTAssertEqual(handle.nativeConstant, 6)
            XCTAssertEqual(handle.nativeStrength, nativeRequiredValue)
            XCTAssertFalse(handle.strengthWasClamped)
            XCTAssertEqual(parent.constraintCount, 1)
        }
    }

    // R20: explicit removal after a REQUIRED update, and fail-closed update afterwards.
    func testRemoveAfterRequiredUpdateYieldsInactiveHandleAndEmptyLayout() {
        MainActor.assumeIsolated {
            let parent = GTKFreeView()
            let child = GTKLabel("child")
            parent.append(child)
            let handle = try! GTKConstraint.install(
                in: parent,
                target: child,
                targetAttribute: .width,
                relation: .equal,
                constant: 80,
                nativeStrength: .required
            )
            try! handle.update(constant: 120)

            handle.remove()

            XCTAssertFalse(handle.isActive)
            XCTAssertEqual(parent.constraintCount, 0)

            do {
                try handle.update(constant: 140)
                XCTFail("removing a REQUIRED handle should make further updates fail closed")
            } catch {
                XCTAssertEqual(error as? GTKConstraintError, .structuralConflict(.inactiveHandle))
            }
        }
    }

    // R21: child removal tears down the REQUIRED constraint and its native ownership.
    func testChildRemovalTearsDownRequiredConstraint() {
        MainActor.assumeIsolated {
            let parent = GTKFreeView()
            let child = GTKLabel("child")
            parent.append(child)
            let handle = try! GTKConstraint.install(
                in: parent,
                target: child,
                targetAttribute: .width,
                relation: .equal,
                constant: 80,
                nativeStrength: .required
            )
            try! handle.update(constant: 120)

            parent.remove(child)

            XCTAssertFalse(handle.isActive)
            XCTAssertEqual(parent.constraintCount, 0)
            XCTAssertNil(gtk_widget_get_parent(constraintNativeWidget(child)))
        }
    }

    // R23: native-mode installation keeps every existing structural fail-closed path.
    func testNativeModeStructuralFailuresRemainUnchanged() {
        MainActor.assumeIsolated {
            let parent = GTKFreeView()
            let child = GTKLabel("child")
            parent.append(child)

            do {
                _ = try GTKConstraint.install(in: parent, target: child, targetAttribute: .baseline, relation: .equal, nativeStrength: .required)
                XCTFail("baseline should be a structural conflict in native mode")
            } catch {
                XCTAssertEqual(error as? GTKConstraintError, .structuralConflict(.unsupportedAttribute(.baseline)))
            }

            let stranger = GTKLabel("stranger")
            do {
                _ = try GTKConstraint.install(in: parent, target: stranger, targetAttribute: .width, relation: .equal, nativeStrength: .required)
                XCTFail("an unowned target should be a structural conflict in native mode")
            } catch {
                XCTAssertEqual(error as? GTKConstraintError, .structuralConflict(.targetIsNotOwnedByParent))
            }

            do {
                _ = try GTKConstraint.install(
                    in: parent,
                    target: child,
                    targetAttribute: .width,
                    relation: .equal,
                    source: stranger,
                    sourceAttribute: .width,
                    nativeStrength: .required
                )
                XCTFail("an unowned source should be a structural conflict in native mode")
            } catch {
                XCTAssertEqual(error as? GTKConstraintError, .structuralConflict(.sourceIsNotOwnedByParent))
            }

            let box = GTKBox()
            let boxChild = GTKLabel("box child")
            box.append(boxChild)
            do {
                _ = try GTKConstraint.install(in: box, target: boxChild, targetAttribute: .width, relation: .equal, nativeStrength: .required)
                XCTFail("GTKBox should not accept free-layout constraints in native mode")
            } catch {
                XCTAssertEqual(error as? GTKConstraintError, .structuralConflict(.parentIsNotFreeContent))
            }

            XCTAssertEqual(parent.constraintCount, 0)
        }
    }

    // MARK: - W01-W14 real-Wayland REQUIRED-strength material rows
    //
    // Executes only behind the explicit material gate; without it the scenario skips honestly so
    // ordinary validation observes exactly one intentional material-only skip. A skip during the
    // authoritative run is a material failure by design.
    //
    // The entry point is deliberately **not** `@MainActor`: a `@MainActor` *throwing* test method
    // cannot be cast by the Swift 6.3.3 XCTest enumeration path, which traps before any row runs.
    func testW01ToW14RealWaylandRequiredStrengthMaterial() throws {
        let materialGate = ProcessInfo.processInfo.environment["ULTRAGTK_REQUIRED_STRENGTH_WAYLAND_MATERIAL"]
        guard materialGate == "1" else {
            throw XCTSkip(
                "ULTRAGTK_REQUIRED_WAYLAND material gate is closed: the W01-W14 real-Wayland REQUIRED-strength material scenario runs only with ULTRAGTK_REQUIRED_STRENGTH_WAYLAND_MATERIAL=1"
            )
        }
        let sessionType = ProcessInfo.processInfo.environment["XDG_SESSION_TYPE"] ?? "<unset>"
        guard sessionType == "wayland" else {
            throw XCTSkip("ULTRAGTK_REQUIRED_WAYLAND rows require a real Wayland session (XDG_SESSION_TYPE=wayland)")
        }
        let gdkBackend = ProcessInfo.processInfo.environment["GDK_BACKEND"]
        MainActor.assumeIsolated {
            Self.runRequiredStrengthWaylandMaterial(sessionType: sessionType, gdkBackend: gdkBackend)
        }
    }

    @MainActor
    private static func runRequiredStrengthWaylandMaterial(sessionType: String, gdkBackend: String?) {
        var displayTypeName = "<none>"
        if let display = gdk_display_get_default() {
            let instance = UnsafeMutableRawPointer(display).assumingMemoryBound(to: GTypeInstance.self)
            if let name = g_type_name_from_instance(instance) {
                displayTypeName = String(cString: name)
            }
        }

        var hierarchyPass = false
        var installFailure = "<not attempted>"
        var constraintInstalled = false
        var strengthBefore = -1
        var constantBefore = Double.nan
        var countBefore = -1
        var modelBeforeItems = -1
        var modelBeforeIdentities: [UInt] = []
        var oldNativeIdentity: UInt?
        var initialPolls = -1
        var initialWidth: Int32 = -1
        var updateFailure = "<not attempted>"
        var updateSucceeded = false
        var handleIdentityUnchanged = false
        var nativeIdentityChanged = false
        var newNativeIdentity: UInt?
        var countAfter = -1
        var modelAfterItems = -1
        var modelAfterIdentities: [UInt] = []
        var constantAfter = Double.nan
        var strengthAfter = -1
        var updatedPolls = -1
        var updatedWidth: Int32 = -1
        var handleInactiveAfterRemove = false
        var countAfterRemove = -1
        var childParentNilAfterRemoval = false
        var ownerReleasedChild = false
        var teardownPass = false

        var scenarioExecuted = false
        var windowPresented = false
        var livenessCriticals = -1
        var livenessStructuredWarningSeen = false
        var candidateWarnings = -1
        var candidateCriticals = -1
        var candidateStderrHasWarningMarker = false
        var candidateStderrHasCriticalMarker = false
        var candidateDiagnosticsZero = false
        var diagnosticsLiveness = false

        let application = GTKApplication(applicationID: "com.uikitultra.ultragtk.requiredstrength.wayland.material")
        _ = application.onActivate { activatedApplication in
            scenarioExecuted = true
            expectRequiredNoJournaldEnvironment("ULTRAGTK_REQUIRED_WAYLAND")
            proveRequiredStderrWitnessSeesCriticals()

            // Open the capture window, prove both routes live, then reset/mark so nothing the probes
            // emitted can contaminate the candidate measurement taken afterwards.
            let capture = RequiredDiagnosticCapture()
            let stderrCapture = RequiredStderrCapture(label: "ULTRAGTK_REQUIRED_WAYLAND")
            stderrCapture.start()
            emitRequiredWarningLiveness()
            emitRequiredCriticalLiveness()
            livenessCriticals = capture.sink.criticalCount
            livenessStructuredWarningSeen = requiredHasWarningMarker(stderrCapture.text(after: 0))
            diagnosticsLiveness = livenessCriticals >= 1 && livenessStructuredWarningSeen
            capture.sink.reset()
            let mark = stderrCapture.mark()

            let window = activatedApplication.makeWindow()
            window.title = "UltraGTK REQUIRED-strength Wayland material"
            window.setDefaultSize(width: 320, height: 180)
            let root = GTKFreeView()
            let child = GTKLabel("required")
            root.append(child)
            window.setChild(root)
            window.present()
            windowPresented = true

            let windowIdentity = UnsafeRawPointer(constraintNativeWidget(window))
            let parentIsFreeView = gtk_widget_get_parent(constraintNativeWidget(child))
                .map { UnsafeRawPointer($0) } == UnsafeRawPointer(constraintNativeWidget(root))
            let rootIsWindow = gtk_widget_get_root(constraintNativeWidget(child))
                .map { UnsafeRawPointer($0) } == windowIdentity
            let windowAncestorIsWindow = gtk_widget_get_ancestor(constraintNativeWidget(child), gtk_window_get_type())
                .map { UnsafeRawPointer($0) } == windowIdentity
            hierarchyPass = parentIsFreeView && rootIsWindow && windowAncestorIsWindow

            do {
                let handle = try GTKConstraint.install(
                    in: root,
                    target: child,
                    targetAttribute: .width,
                    relation: .equal,
                    source: nil,
                    sourceAttribute: .none,
                    constant: 80,
                    nativeStrength: .required
                )
                constraintInstalled = true
                strengthBefore = handle.nativeStrength ?? -1
                constantBefore = handle.nativeConstant ?? .nan
                countBefore = root.constraintCount
                let beforeSnapshot = requiredLayoutModelSnapshot(parent: root)
                modelBeforeItems = beforeSnapshot.items
                modelBeforeIdentities = beforeSnapshot.identities
                oldNativeIdentity = handle.nativeIdentity
                let handleIdentityBefore = ObjectIdentifier(handle)

                let initialSample = requiredPollAllocationWidth(of: child, expected: 80)
                initialPolls = initialSample.polls
                initialWidth = initialSample.width

                do {
                    try handle.update(constant: 120)
                    updateSucceeded = true
                } catch {
                    updateFailure = String(describing: error)
                }

                handleIdentityUnchanged = ObjectIdentifier(handle) == handleIdentityBefore
                newNativeIdentity = handle.nativeIdentity
                nativeIdentityChanged = newNativeIdentity != nil && newNativeIdentity != oldNativeIdentity
                countAfter = root.constraintCount
                let afterSnapshot = requiredLayoutModelSnapshot(parent: root)
                modelAfterItems = afterSnapshot.items
                modelAfterIdentities = afterSnapshot.identities
                constantAfter = handle.nativeConstant ?? .nan
                strengthAfter = handle.nativeStrength ?? -1

                let updatedSample = requiredPollAllocationWidth(of: child, expected: 120)
                updatedPolls = updatedSample.polls
                updatedWidth = updatedSample.width

                handle.remove()
                handleInactiveAfterRemove = !handle.isActive
                countAfterRemove = root.constraintCount
                root.remove(child)
                childParentNilAfterRemoval = gtk_widget_get_parent(constraintNativeWidget(child)) == nil
                ownerReleasedChild = root.children.isEmpty
                teardownPass = handleInactiveAfterRemove
                    && countAfterRemove == 0
                    && childParentNilAfterRemoval
                    && ownerReleasedChild
            } catch {
                installFailure = String(describing: error)
            }

            let candidateText = stderrCapture.text(after: mark)
            candidateWarnings = capture.sink.warningCount
            candidateCriticals = capture.sink.criticalCount
            candidateStderrHasWarningMarker = requiredHasWarningMarker(candidateText)
            candidateStderrHasCriticalMarker = requiredHasCriticalMarker(candidateText)
            candidateDiagnosticsZero = candidateWarnings == 0
                && candidateCriticals == 0
                && !candidateStderrHasWarningMarker
                && !candidateStderrHasCriticalMarker

            stderrCapture.stop()
            capture.finish()
            activatedApplication.quit()
        }

        let runStatus = application.run()

        var emittedRows = 0
        func row(_ id: String, key: String, pass: Bool) -> Bool {
            guard emitRequiredWaylandRow(id, key: key, pass: pass) else { return false }
            emittedRows += 1
            return true
        }

        let exactRequiredStrength = strengthBefore == nativeRequiredValue
        let countOneBefore = countBefore == 1
        let oldIdentityObservedBefore = modelBeforeItems == 1
            && modelBeforeIdentities.count == 1
            && modelBeforeIdentities.first == oldNativeIdentity
        let newConstantAndStrength = constantAfter == 120 && strengthAfter == nativeRequiredValue
        let allocationResponded = initialWidth == 80 && updatedWidth == 120
        let oldAbsentNewPresent = modelAfterItems == 1
            && !modelAfterIdentities.contains(where: { $0 == oldNativeIdentity })
            && modelAfterIdentities.contains(newNativeIdentity ?? 0)

        _ = row("W01", key: "liveGdkWaylandDisplayAndSession", pass: displayTypeName == "GdkWaylandDisplay"
            && sessionType == "wayland" && (gdkBackend == nil || gdkBackend == "wayland"))
        _ = row("W02", key: "realPresentedFreeViewHierarchyAndRequiredConstraint", pass: scenarioExecuted
            && windowPresented && hierarchyPass && constraintInstalled)
        _ = row("W03", key: "exactNativeRequiredStrength", pass: exactRequiredStrength)
        _ = row("W04", key: "countOneBeforeUpdate", pass: countOneBefore && oldIdentityObservedBefore)
        _ = row("W05", key: "sameHandleUpdatedToDifferentRequiredConstant", pass: updateSucceeded
            && constantAfter == 120 && strengthAfter == nativeRequiredValue)
        _ = row("W06", key: "swiftHandleIdentityUnchanged", pass: handleIdentityUnchanged)
        _ = row("W07", key: "nativeConstraintIdentityChanged", pass: nativeIdentityChanged)
        _ = row("W08", key: "countOneAfterUpdate", pass: countAfter == 1)
        _ = row("W09", key: "oldNativeAbsentNewNativePresent", pass: oldAbsentNewPresent)
        _ = row("W10", key: "newConstantAndStrengthExact", pass: newConstantAndStrength)
        _ = row("W11", key: "realAllocationResponded", pass: allocationResponded)
        _ = row("W12", key: "candidateDiagnosticsZero", pass: candidateDiagnosticsZero)
        _ = row("W13", key: "removeAndTeardownClean", pass: teardownPass)
        _ = row("W14", key: "diagnosticCaptureLiveness", pass: diagnosticsLiveness)

        print(
            "ULTRAGTK_REQUIRED_WAYLAND_DETAIL display=\(displayTypeName) session=\(sessionType) backend=\(gdkBackend ?? "<unset>") oldNative=\(requiredHexAddress(oldNativeIdentity)) newNative=\(requiredHexAddress(newNativeIdentity)) initialWidth=\(initialWidth) initialPolls=\(initialPolls) updatedWidth=\(updatedWidth) updatedPolls=\(updatedPolls) modelBefore=\(modelBeforeIdentities.map { requiredHexAddress($0) }) modelAfter=\(modelAfterIdentities.map { requiredHexAddress($0) }) classic-warn=\(candidateWarnings) classic-crit=\(candidateCriticals) liveness-crit=\(livenessCriticals) structured-warn-liveness=\(livenessStructuredWarningSeen) constantBefore=\(constantBefore) constantAfter=\(constantAfter) strengthBefore=\(strengthBefore) strengthAfter=\(strengthAfter) install-failure=\(installFailure) update-failure=\(updateFailure) rows=\(emittedRows) run-status=\(runStatus)"
        )

        XCTAssertEqual(runStatus, 0, "the Wayland application run must terminate cleanly")
        XCTAssertEqual(emittedRows, 14, "every W01-W14 material row must be emitted")
        XCTAssertEqual(candidateWarnings, 0)
        XCTAssertEqual(candidateCriticals, 0)
    }
}
