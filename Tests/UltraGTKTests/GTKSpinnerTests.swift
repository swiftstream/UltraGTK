// GTKSpinner native foundation acceptance.
//
// SP01-SP17 are the frozen focused rows. `testW01ToW11RealWaylandFoundationRows` carries the frozen
// real-display rows and skips only when the session is not Wayland, so a missing real Wayland session
// shows up as a skip rather than as a pass.

import Foundation
import UltraCGTK
import UltraGTKBridge
import XCTest
#if os(Linux)
    import Glibc
#endif

@testable import UltraGTK

// MARK: - Native observation helpers

@MainActor
private func address(of view: GTKView) -> OpaquePointer {
    view.withNativeWidget { $0 }
}

/// Same-address typed view of a wrapper's one native object; never a second native reference.
@MainActor
private func widgetPtr(of view: GTKView) -> UnsafeMutablePointer<GtkWidget> {
    view.withNativeWidget { UnsafeMutableRawPointer($0).assumingMemoryBound(to: GtkWidget.self) }
}

/// Same-address typed view of a wrapper's one native object; never a second native reference.
/// Swift imports `GtkSpinner` as an opaque type, so `gtk_spinner_*` entry points take `OpaquePointer`
/// and the widget pointer itself is the spinner pointer.
@MainActor
private func spinnerPtr(of spinner: GTKSpinner) -> OpaquePointer {
    spinner.withNativeWidget { $0 }
}

@MainActor
private func instancePtr(of view: GTKView) -> UnsafeMutablePointer<GTypeInstance> {
    view.withNativeWidget { UnsafeMutableRawPointer($0).assumingMemoryBound(to: GTypeInstance.self) }
}

/// Frozen read-only native oracle. It stays test-only: GTKSpinner exposes start()/stop() only.
@MainActor
private func nativeSpinning(_ spinner: GTKSpinner) -> Bool {
    gtk_spinner_get_spinning(spinnerPtr(of: spinner)) != 0
}

@MainActor
private func nativeVisible(_ spinner: GTKSpinner) -> Bool {
    gtk_widget_get_visible(widgetPtr(of: spinner)) != 0
}

/// Writes native visibility directly, so a wrapper getter that cached or fabricated a value is caught.
@MainActor
private func setNativeVisible(_ spinner: GTKSpinner, _ value: Bool) {
    gtk_widget_set_visible(widgetPtr(of: spinner), value ? 1 : 0)
}

@MainActor
private func nativeTypeName(_ view: GTKView) -> String {
    guard let name = g_type_name_from_instance(instancePtr(of: view)) else { return "<nil>" }
    return String(cString: name)
}

// MARK: - Finalization observation

private final class SpinnerFinalizationCounter {
    var count = 0
}

private let spinnerWeakNotify: UltraGTKWeakNotify = { data, _ in
    guard let data else { return }
    Unmanaged<SpinnerFinalizationCounter>
        .fromOpaque(data)
        .takeUnretainedValue()
        .count += 1
}

@MainActor
private func observeFinalization(_ view: GTKView, _ counter: SpinnerFinalizationCounter) {
    ultra_gtk_object_weak_ref(
        UnsafeMutableRawPointer(address(of: view)).assumingMemoryBound(to: GObject.self),
        spinnerWeakNotify,
        Unmanaged.passUnretained(counter).toOpaque()
    )
}

// MARK: - Classic-route GTK/GLib/GDK diagnostic capture
//
// `g_log_set_handler` observes the classic route: a direct `g_log()` message and the
// `g_return_if_fail` criticals that GTK raises both arrive here. Structured warnings that GTK
// dispatches to its log writer do not, so `SpinnerStderrCapture` snapshots that writer's own output
// over the same window.
//
// This file deliberately never calls `g_log_set_writer_func()`. GLib allows one writer function per
// process and traps on a second installation, and `GTKBoxLifecycleHookTests` already installs one
// lazily; a spinner-owned writer would abort whichever file lost that race.

private struct SpinnerDiagnosticRecord {
    let domain: String
    let level: Int32
    let message: String

    var isWarning: Bool { level & G_LOG_LEVEL_WARNING.rawValue != 0 }
    var isCritical: Bool { level & G_LOG_LEVEL_CRITICAL.rawValue != 0 }
}

/// Callback writes and test-thread reads/resets are serialized by `lock`: a GLib log handler may run on
/// any thread (GDK/Wayland can log off the main thread) while `@MainActor` test code observes the same
/// sink, so the array is never touched outside the lock. The class is `@unchecked Sendable` only because
/// that lock is the actual synchronization; it stays test-only.
private final class SpinnerDiagnosticSink: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [SpinnerDiagnosticRecord] = []

    var records: [SpinnerDiagnosticRecord] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func record(_ record: SpinnerDiagnosticRecord) {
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

/// Plan 02 section 20 requires warning **and** critical observation. `G_LOG_LEVEL_ERROR` is deliberately
/// absent: GLib treats `LEVEL_ERROR` as fatal, so a handler installed without `G_LOG_FLAG_FATAL` can never
/// observe it, and counting it would assert a witness that cannot exist.
private let spinnerDiagnosticLevelMaskValue =
    G_LOG_LEVEL_CRITICAL.rawValue | G_LOG_LEVEL_WARNING.rawValue

private let spinnerDiagnosticLevelMask = GLogLevelFlags(rawValue: spinnerDiagnosticLevelMaskValue)

private let spinnerDiagnosticDomains: [String?] = [nil, "GLib", "Gtk", "Gdk", "GLib-GObject"]

private let spinnerDiagnosticLogHandler: GLogFunc = { domain, level, message, userData in
    guard let userData else { return }
    guard level.rawValue & spinnerDiagnosticLevelMaskValue != 0 else { return }
    let sink = Unmanaged<SpinnerDiagnosticSink>.fromOpaque(userData).takeUnretainedValue()
    sink.record(
        SpinnerDiagnosticRecord(
            domain: domain.map { String(cString: $0) } ?? "<default>",
            level: level.rawValue,
            message: message.map { String(cString: $0) } ?? "<nil>"
        )
    )
}

@MainActor
private final class SpinnerDiagnosticCapture {
    let sink = SpinnerDiagnosticSink()
    private var handlers: [(domain: String?, id: UInt32)] = []
    private var closed = false

    init() {
        for domain in spinnerDiagnosticDomains {
            handlers.append(
                (
                    domain,
                    g_log_set_handler(
                        domain,
                        spinnerDiagnosticLevelMask,
                        spinnerDiagnosticLogHandler,
                        Unmanaged.passUnretained(sink).toOpaque()
                    )
                )
            )
        }
    }

    /// Restores handler state even when a row fails half-way through a scenario.
    func finish() {
        guard !closed else { return }
        closed = true
        for entry in handlers {
            g_log_remove_handler(entry.domain, entry.id)
        }
        handlers.removeAll()
    }
}

// MARK: - Structured-route (stderr) witness
//
// The window redirects descriptor 2, which is where GLib's default writer sends structured records.
// Flushes use `fflush(nil)` rather than `fflush(stderr)`: the C `stderr` global is rejected under Swift
// 6 strict concurrency, and flushing every stream is the safer form for a capture boundary anyway.

private final class SpinnerStderrCapture {
    let label: String
    private let path = NSTemporaryDirectory() + "ultragtk-spinner-stderr-\(UUID().uuidString).log"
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

    /// Byte length observed so far, used to separate liveness output from candidate output.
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

    /// Everything the window swallowed is replayed into the XCTest output once descriptor 2 is restored,
    /// with the liveness prefix and the candidate remainder kept as separately identifiable segments.
    /// Raw combined output analysis can then inspect those bytes whether or not a marker ever matched.
    private func surfaceCapturedBytes() {
        let data = (try? Data(contentsOf: URL(fileURLWithPath: path))) ?? Data()
        let split = min(livenessMark ?? data.count, data.count)
        let liveness = String(decoding: data.prefix(split), as: UTF8.self)
        let candidate = String(decoding: data.dropFirst(split), as: UTF8.self)
        for segment in [(offset: 0, name: "liveness", text: liveness), (offset: split, name: "candidate", text: candidate)] {
            print(
                "GTKSPINNER_STDERR_BEGIN label=\(label) segment=\(segment.name) bytes=\(segment.text.utf8.count)"
            )
            print(segment.text.isEmpty ? "<none captured>" : segment.text)
            print("GTKSPINNER_STDERR_END label=\(label) segment=\(segment.name)")
        }
    }
}

private func hasWarningMarker(_ text: String) -> Bool {
    text.contains("WARNING")
}

private func hasCriticalMarker(_ text: String) -> Bool {
    text.contains("CRITICAL")
}

/// Emits one deliberate structured warning (a GTK CSS parse failure) and one deliberate classic
/// critical (a `g_return_if_fail` inside GTK), so both observation routes are proven live rather than
/// assumed. `g_log` itself is unavailable to Swift because it is variadic, which is exactly why these
/// probes go through real entry points instead of synthesising a log call.
@MainActor
private func emitSpinnerWarningLiveness() {
    let provider = gtk_css_provider_new()
    gtk_css_provider_load_from_string(
        provider,
        "ultra-gtkspinner-liveness { this-is-not-a-gtk-property: 1px; }"
    )
    g_object_unref(provider)
}

@MainActor
private func emitSpinnerCriticalLiveness() {
    _ = gtk_widget_get_parent(nil)
}

/// GLib's default writer sends structured records to descriptor 2 only when it is not journal-attached;
/// with `JOURNAL_STREAM` present the same records may go to the journal and the witness would be silently
/// vacuous. Every diagnostic row therefore asserts the no-journald execution contract and fails closed.
@MainActor
private func expectSpinnerNoJournaldEnvironment(
    _ row: String,
    file: StaticString = #filePath,
    line: UInt = #line
) {
    XCTAssertNil(
        ProcessInfo.processInfo.environment["JOURNAL_STREAM"],
        "\(row) must execute with JOURNAL_STREAM unset so the structured route stays on descriptor 2"
    )
}

/// The stderr witness has to see criticals too, but an installed handler legitimately absorbs classic
/// criticals before the default writer prints them, so this proof runs in its own handler-free window.
@MainActor
private func proveSpinnerStderrWitnessSeesCriticals() {
    expectSpinnerNoJournaldEnvironment("stderr-witness-critical-probe")
    let stderrCapture = SpinnerStderrCapture(label: "witness-critical-probe")
    stderrCapture.start()
    emitSpinnerCriticalLiveness()
    stderrCapture.stop()
    XCTAssertTrue(
        hasCriticalMarker(stderrCapture.text(after: 0)),
        "the stderr witness must observe a deliberate critical"
    )
}

/// Opens a capture window, proves both routes are live, then resets them so nothing the probes emitted
/// can contaminate the candidate measurement taken afterwards.
@MainActor
private func openLiveSpinnerCaptureWindow(
    _ row: String
) -> (SpinnerDiagnosticCapture, SpinnerStderrCapture, Int) {
    expectSpinnerNoJournaldEnvironment(row)
    let capture = SpinnerDiagnosticCapture()
    let stderrCapture = SpinnerStderrCapture(label: row)
    stderrCapture.start()

    emitSpinnerWarningLiveness()
    emitSpinnerCriticalLiveness()
    XCTAssertGreaterThanOrEqual(capture.sink.criticalCount, 1, "classic-route critical liveness")
    XCTAssertTrue(hasWarningMarker(stderrCapture.text(after: 0)), "structured-route warning liveness")

    capture.sink.reset()
    return (capture, stderrCapture, stderrCapture.mark())
}

/// Asserts the candidate half of a capture window stayed silent on both routes, then closes it.
@MainActor
private func expectCleanSpinnerCaptureWindow(
    _ capture: SpinnerDiagnosticCapture,
    _ stderrCapture: SpinnerStderrCapture,
    mark: Int
) {
    XCTAssertEqual(capture.sink.warningCount, 0)
    XCTAssertEqual(capture.sink.criticalCount, 0)
    let candidateText = stderrCapture.text(after: mark)
    stderrCapture.stop()
    XCTAssertFalse(hasWarningMarker(candidateText), candidateText)
    XCTAssertFalse(hasCriticalMarker(candidateText), candidateText)
    capture.finish()
}

// MARK: - Source surface helpers

private let spinnerLaneRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .deletingLastPathComponent()

private func spinnerLaneSource(_ relative: String) throws -> String {
    try String(contentsOf: spinnerLaneRoot.appendingPathComponent(relative), encoding: .utf8)
}

private func spinnerUltraGTKSourceNames() throws -> [String] {
    try FileManager.default
        .contentsOfDirectory(atPath: spinnerLaneRoot.appendingPathComponent("Sources/UltraGTK").path)
        .filter { $0.hasSuffix(".swift") }
        .sorted()
}

/// Drops comments and string-literal bodies so surface measurement reads declarations only: a comment can
/// neither inflate the measured surface nor hide a forbidden token, and literal contents stop mattering.
/// Block comments are tracked by depth, which is Swift's own nesting rule.
private func spinnerCodeOnlySource(_ source: String) -> String {
    let characters = Array(source)
    var output = ""
    output.reserveCapacity(characters.count)
    var index = 0
    var blockDepth = 0
    var inString = false
    var escaped = false

    func pairIs(_ first: Character, _ second: Character) -> Bool {
        index + 1 < characters.count && characters[index] == first && characters[index + 1] == second
    }

    while index < characters.count {
        let character = characters[index]
        if blockDepth > 0 {
            if pairIs("/", "*") { blockDepth += 1; index += 2; continue }
            if pairIs("*", "/") { blockDepth -= 1; index += 2; continue }
            if character == "\n" { output.append(character) }
            index += 1
            continue
        }
        if inString {
            if escaped { escaped = false; index += 1; continue }
            if character == "\\" { escaped = true; index += 1; continue }
            if character == "\"" { inString = false }
            index += 1
            continue
        }
        if pairIs("/", "/") {
            while index < characters.count && characters[index] != "\n" { index += 1 }
            continue
        }
        if pairIs("/", "*") { blockDepth = 1; index += 2; continue }
        if character == "\"" { inString = true; output.append("\"\""); index += 1; continue }
        output.append(character)
        index += 1
    }
    return output
}

/// One measured public surface declaration, independent of where it appears in the file.
private struct SpinnerSurfaceDeclaration: Equatable, Comparable {
    let access: String
    let kind: String
    let name: String

    static func < (lhs: SpinnerSurfaceDeclaration, rhs: SpinnerSurfaceDeclaration) -> Bool {
        (lhs.kind, lhs.name, lhs.access) < (rhs.kind, rhs.name, rhs.access)
    }
}

private func spinnerPublicSurface(in source: String) throws -> [SpinnerSurfaceDeclaration] {
    let code = spinnerCodeOnlySource(source)
    let regex = try NSRegularExpression(
        pattern: #"^\s*(public|open)\s+(?:static\s+|final\s+|override\s+|mutating\s+|nonmutating\s+)*"#
            + #"(init|func|var|subscript|class|struct|enum|protocol|actor|extension)\b\s*([A-Za-z_][A-Za-z0-9_]*)?"#
    )
    var declarations: [SpinnerSurfaceDeclaration] = []
    for rawLine in code.split(separator: "\n", omittingEmptySubsequences: false) {
        let line = String(rawLine)
        guard let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else { continue }
        func group(_ index: Int) -> String? {
            guard let range = Range(match.range(at: index), in: line) else { return nil }
            return String(line[range])
        }
        declarations.append(
            SpinnerSurfaceDeclaration(access: group(1) ?? "", kind: group(2) ?? "", name: group(3) ?? "")
        )
    }
    return declarations
}

/// Binds `@MainActor` to the `GTKSpinner` declaration itself rather than accepting it anywhere in the file.
/// The contract is the Plan 02 section 7 shape: the attribute line immediately above the declaration line.
private func spinnerClassDeclarationIsMainActorIsolated(in source: String) -> Bool {
    let lines = spinnerCodeOnlySource(source)
        .split(separator: "\n", omittingEmptySubsequences: false)
        .map { $0.trimmingCharacters(in: .whitespaces) }
    guard let regex = try? NSRegularExpression(pattern: #"^(?:\w+\s+)*class\s+GTKSpinner\b"#) else { return false }
    guard
        let index = lines.firstIndex(where: {
            regex.firstMatch(in: $0, range: NSRange($0.startIndex..., in: $0)) != nil
        })
    else { return false }
    guard index > 0 else { return false }
    return lines[index - 1] == "@MainActor"
}

private func spinnerWideningExtensionCount(in source: String) throws -> Int {
    let code = spinnerCodeOnlySource(source)
    let regex = try NSRegularExpression(pattern: #"\bextension\s+GTKSpinner\b"#)
    return regex.matches(in: code, range: NSRange(code.startIndex..., in: code)).count
}

// MARK: - Real-Wayland machine-readable evidence

private func emitSpinnerWaylandRow(
    _ rowID: String,
    key: String,
    pass: Bool,
    file: StaticString = #filePath,
    line: UInt = #line
) -> Bool {
    guard pass else {
        XCTFail("GTKSPINNER_WAYLAND row=\(rowID) key=\(key) result=FAIL", file: file, line: line)
        return false
    }
    print("GTKSPINNER_WAYLAND row=\(rowID) key=\(key) result=PASS")
    return true
}

// MARK: - Subclassability probe

@MainActor
private final class SubclassedSpinner: GTKSpinner {
    var startCount = 0

    func startAndCount() {
        start()
        startCount += 1
    }
}

// MARK: - SP01-SP17

final class GTKSpinnerTests: XCTestCase {
    override func setUp() {
        super.setUp()
        gtk_init()
    }

    /// SP01 - default construction yields a live, correctly typed native spinner.
    ///
    /// A wrapper can only exist with a non-null pointer, so a null comparison here would be
    /// unfalsifiable; the row asserts native *semantics* a mutant can actually break.
    @MainActor
    func testSP01DefaultConstructionProducesNonNullNativeSpinner() {
        let spinner = GTKSpinner()
        XCTAssertEqual(nativeTypeName(spinner), "GtkSpinner", "the constructed native object is not a GtkSpinner")
        XCTAssertTrue(
            g_type_check_instance_is_a(instancePtr(of: spinner), gtk_widget_get_type()) != 0,
            "the constructed native object is not a live GtkWidget instance"
        )
        XCTAssertNotEqual(ultra_gtk_is_widget(UnsafeMutableRawPointer(address(of: spinner))), 0)
    }

    /// SP02 - the native GType is exactly GtkSpinner.
    @MainActor
    func testSP02NativeGTypeIsExactlyGtkSpinner() {
        let spinner = GTKSpinner()
        XCTAssertEqual(nativeTypeName(spinner), "GtkSpinner")
        XCTAssertNotEqual(gtk_spinner_get_type(), 0)
        XCTAssertEqual(gtk_spinner_get_type(), g_type_from_name("GtkSpinner"))
        XCTAssertTrue(g_type_check_instance_is_a(instancePtr(of: spinner), gtk_spinner_get_type()) != 0)
    }

    /// SP03 - the raw constructor result floats, which is what makes ref-sink the right adoption.
    @MainActor
    func testSP03RawSpinnerConstructionIsFloatingBeforeSink() {
        guard let raw = gtk_spinner_new() else {
            XCTFail("gtk_spinner_new returned nil")
            return
        }
        XCTAssertTrue(g_object_is_floating(UnsafeMutableRawPointer(raw)) != 0, "constructor result was not floating")
        _ = g_object_ref_sink(raw)
        XCTAssertEqual(g_object_is_floating(UnsafeMutableRawPointer(raw)), 0, "ref_sink left the object floating")
        g_object_unref(raw)
    }

    /// SP04 - the wrapper sinks the floating constructor ref and finalizes its native object exactly once.
    @MainActor
    func testSP04WrapperFinalizesNativeObjectExactlyOnce() {
        let counter = SpinnerFinalizationCounter()
        var spinner: GTKSpinner? = GTKSpinner()
        XCTAssertEqual(
            g_object_is_floating(UnsafeMutableRawPointer(address(of: spinner!))),
            0,
            "the wrapper adopted the native object without sinking its floating ref"
        )
        observeFinalization(spinner!, counter)

        spinner!.start()
        spinner!.isVisible = true
        XCTAssertEqual(counter.count, 0, "the native object finalized while the wrapper was still alive")

        spinner = nil
        XCTAssertEqual(counter.count, 1, "the native object must finalize exactly once with the wrapper")
    }

    /// SP04 companion - the wrapper never fabricates or swaps a second native peer, and its one native
    /// object finalizes exactly once while the observation counter is still unquestionably alive.
    ///
    /// The wrapper is destroyed at the end of an explicit inner scope rather than at the end of the row,
    /// so no ARC local-destruction ordering assumption is load-bearing here (the accepted house idiom in
    /// `GTKScrolledWindowTests` scopes the wrapper for the same reason).
    @MainActor
    func testSP04bNoSecondNativePeerIsFabricatedByTheWrapper() {
        let counter = SpinnerFinalizationCounter()
        var identityBefore: OpaquePointer?
        var identityAfter: OpaquePointer?

        do {
            let spinner = GTKSpinner()
            identityBefore = address(of: spinner)
            observeFinalization(spinner, counter)

            spinner.start()
            spinner.stop()
            spinner.start()
            spinner.isVisible = true

            identityAfter = address(of: spinner)
            XCTAssertEqual(counter.count, 0, "a native peer finalized while the wrapper was still alive")
        }

        XCTAssertEqual(identityAfter, identityBefore, "the wrapper duplicated or replaced its native object")
        XCTAssertEqual(
            counter.count,
            1,
            "the wrapper's single native object must finalize exactly once, with the counter still alive"
        )
    }

    /// SP05 - start() makes the native oracle report spinning.
    @MainActor
    func testSP05StartSetsNativeSpinningTrue() {
        let spinner = GTKSpinner()
        XCTAssertEqual(nativeSpinning(spinner), false, "a fresh spinner must start still")
        spinner.start()
        XCTAssertEqual(nativeSpinning(spinner), true)
    }

    /// SP06 - repeated start() stays true and emits no candidate diagnostic.
    @MainActor
    func testSP06RepeatedStartStaysTrueAndEmitsNoCandidateDiagnostics() {
        let (capture, stderrCapture, mark) = openLiveSpinnerCaptureWindow("SP06")
        defer { capture.finish() }

        let spinner = GTKSpinner()
        spinner.start()
        let afterFirstStart = nativeSpinning(spinner)
        spinner.start()
        spinner.start()
        spinner.start()

        XCTAssertTrue(afterFirstStart)
        XCTAssertEqual(nativeSpinning(spinner), true)
        expectCleanSpinnerCaptureWindow(capture, stderrCapture, mark: mark)
    }

    /// SP07 - stop() makes the native oracle report stopped.
    @MainActor
    func testSP07StopSetsNativeSpinningFalse() {
        let spinner = GTKSpinner()
        spinner.start()
        XCTAssertEqual(nativeSpinning(spinner), true)
        spinner.stop()
        XCTAssertEqual(nativeSpinning(spinner), false)
    }

    /// SP08 - repeated stop() stays false and emits no candidate diagnostic.
    @MainActor
    func testSP08RepeatedStopStaysFalseAndEmitsNoCandidateDiagnostics() {
        let (capture, stderrCapture, mark) = openLiveSpinnerCaptureWindow("SP08")
        defer { capture.finish() }

        let spinner = GTKSpinner()
        spinner.stop()
        let afterFirstStop = nativeSpinning(spinner)
        spinner.stop()
        spinner.stop()
        spinner.start()
        spinner.stop()

        XCTAssertFalse(afterFirstStop)
        XCTAssertEqual(nativeSpinning(spinner), false)
        expectCleanSpinnerCaptureWindow(capture, stderrCapture, mark: mark)
    }

    /// SP09 - one native identity survives the whole lifecycle.
    @MainActor
    func testSP09NativeIdentityIsStableAcrossStartStopAndVisibility() {
        let spinner = GTKSpinner()
        let before = address(of: spinner)
        spinner.start()
        spinner.stop()
        spinner.start()
        spinner.isVisible = true
        spinner.isVisible = false
        XCTAssertEqual(address(of: spinner), before)
        XCTAssertEqual(nativeTypeName(spinner), "GtkSpinner")
    }

    /// SP10 - the wrapper getter reports native visibility truth, including native-only changes.
    @MainActor
    func testSP10IsVisibleGetterMatchesNativeVisibility() {
        let spinner = GTKSpinner()
        XCTAssertEqual(spinner.isVisible, nativeVisible(spinner), "default state disagreed with native truth")

        spinner.isVisible = true
        XCTAssertEqual(spinner.isVisible, true)
        XCTAssertEqual(nativeVisible(spinner), true)

        spinner.isVisible = false
        XCTAssertEqual(spinner.isVisible, false)
        XCTAssertEqual(nativeVisible(spinner), false)

        setNativeVisible(spinner, true)
        XCTAssertEqual(spinner.isVisible, true, "the getter ignored a native-only visibility change")

        setNativeVisible(spinner, false)
        XCTAssertEqual(spinner.isVisible, false, "the getter ignored a native-only visibility change")
    }

    /// SP11 - setting false writes native false.
    @MainActor
    func testSP11IsVisibleSetterFalseWritesNativeFalse() {
        let spinner = GTKSpinner()
        spinner.isVisible = true
        XCTAssertEqual(nativeVisible(spinner), true)
        spinner.isVisible = false
        XCTAssertEqual(nativeVisible(spinner), false)
        XCTAssertEqual(spinner.isVisible, false)
    }

    /// SP12 - setting true writes native true.
    @MainActor
    func testSP12IsVisibleSetterTrueWritesNativeTrue() {
        let spinner = GTKSpinner()
        spinner.isVisible = false
        XCTAssertEqual(nativeVisible(spinner), false)
        spinner.isVisible = true
        XCTAssertEqual(nativeVisible(spinner), true)
        XCTAssertEqual(spinner.isVisible, true)
    }

    /// SP13 - start/stop change animation state only, never visibility.
    @MainActor
    func testSP13StartAndStopDoNotMutateVisibility() {
        let revealed = GTKSpinner()
        revealed.isVisible = true
        revealed.start()
        XCTAssertEqual(nativeVisible(revealed), true, "start() changed visibility")
        revealed.stop()
        XCTAssertEqual(nativeVisible(revealed), true, "stop() changed visibility")
        XCTAssertEqual(nativeSpinning(revealed), false)

        let hidden = GTKSpinner()
        hidden.isVisible = false
        hidden.start()
        XCTAssertEqual(nativeVisible(hidden), false, "start() revealed a hidden spinner")
        hidden.stop()
        XCTAssertEqual(nativeVisible(hidden), false, "stop() hid a spinner")
    }

    /// SP14 - visibility changes never start or stop the animation.
    @MainActor
    func testSP14VisibilityMutationDoesNotMutateSpinningState() {
        let spinner = GTKSpinner()
        spinner.start()
        spinner.isVisible = false
        XCTAssertEqual(nativeSpinning(spinner), true, "hiding stopped the animation")
        spinner.isVisible = true
        XCTAssertEqual(nativeSpinning(spinner), true, "revealing stopped the animation")

        spinner.stop()
        spinner.isVisible = false
        spinner.isVisible = true
        XCTAssertEqual(nativeSpinning(spinner), false, "visibility mutation started the animation")
    }

    /// SP15 - the public surface is exactly the frozen class plus init/start/stop/isVisible, measured from
    /// whole-file declarations rather than substring counts, so neither position nor prose can bend it.
    func testSP15PublicSurfaceStaysInsideTheFrozenScope() throws {
        let source = try spinnerLaneSource("Sources/UltraGTK/GTKSpinner.swift")
        let code = spinnerCodeOnlySource(source)

        XCTAssertTrue(code.contains("#if os(Linux)"))
        XCTAssertTrue(code.contains("gtk_spinner_new()"))
        XCTAssertTrue(code.contains("adoption: .gObjectRefSinkExactlyOnce"))
        XCTAssertTrue(
            spinnerClassDeclarationIsMainActorIsolated(in: source),
            "@MainActor must be attached to the GTKSpinner declaration itself, not merely present in the file"
        )

        let expectedSurface: [SpinnerSurfaceDeclaration] = [
            SpinnerSurfaceDeclaration(access: "open", kind: "class", name: "GTKSpinner"),
            SpinnerSurfaceDeclaration(access: "public", kind: "init", name: ""),
            SpinnerSurfaceDeclaration(access: "public", kind: "func", name: "start"),
            SpinnerSurfaceDeclaration(access: "public", kind: "func", name: "stop"),
            SpinnerSurfaceDeclaration(access: "public", kind: "var", name: "isVisible"),
        ]
        XCTAssertEqual(
            try spinnerPublicSurface(in: source).sorted(),
            expectedSurface.sorted(),
            "GTKSpinner must expose exactly the frozen public surface and nothing wider"
        )

        for forbidden in [
            "adoptingOwnedNative",
            "retainingBorrowedNative",
            "sinkingFloatingNative",
            "isSpinning",
            "public var spinning",
            "gtk_spinner_get_spinning",
            "gtk_spinner_set_spinning",
            "g_signal",
            "State<",
            "UActivityIndicator",
            "hidesWhenStopped",
            "M2Native",
            "Handle",
            "extension GTKView",
            "CGPoint",
        ] {
            XCTAssertFalse(code.contains(forbidden), "GTKSpinner must not contain \(forbidden)")
        }

        // Any `extension GTKSpinner` widens the frozen surface whatever its position, in the wrapper file or
        // in any sibling UltraGTK source, so it is rejected outright rather than counted.
        XCTAssertEqual(try spinnerWideningExtensionCount(in: source), 0, "GTKSpinner must not be extended")
        for name in try spinnerUltraGTKSourceNames() where name != "GTKSpinner.swift" {
            let sibling = try spinnerLaneSource("Sources/UltraGTK/\(name)")
            XCTAssertEqual(try spinnerWideningExtensionCount(in: sibling), 0, "\(name) must not extend GTKSpinner")
        }

        // Generic GTKView visibility was not smuggled into the protected hierarchy file.
        let hierarchy = try spinnerLaneSource("Sources/UltraGTK/GTKNativeHierarchy.swift")
        XCTAssertFalse(hierarchy.contains("isVisible"), "generic GTKView visibility expansion is forbidden")
    }

    /// SP16 - generator, bridge, package and generated surfaces stayed untouched.
    func testSP16ProtectedSurfacesAreUnchanged() throws {
        let package = try spinnerLaneSource("Package.swift")
        XCTAssertFalse(package.lowercased().contains("spinner"), "no package change is authorized")
        XCTAssertTrue(package.contains(".systemLibrary(name: \"UltraCGTK\""))
        XCTAssertTrue(package.contains(".target(name: \"UltraGTKBridge\""))
        XCTAssertTrue(package.contains(".testTarget(name: \"UltraGTKTests\""))

        let bridgeHeader = try spinnerLaneSource("Sources/UltraGTKBridge/include/UltraGTKBridge.h")
        XCTAssertFalse(bridgeHeader.lowercased().contains("spinner"), "no new bridge export is authorized")
        XCTAssertTrue(bridgeHeader.contains("gboolean ultra_gtk_is_widget(gpointer object);"))

        let bridgeSource = try spinnerLaneSource("Sources/UltraGTKBridge/UltraGTKBridge.c")
        XCTAssertFalse(bridgeSource.lowercased().contains("spinner"))

        let selection = try spinnerLaneSource("Tools/GTKGenerator/Configuration/M2/selection.json")
        XCTAssertFalse(selection.contains("Spinner"), "M2 expansion is not authorized")

        let girInputs = try spinnerLaneSource("Tools/GTKGenerator/Configuration/M2/gir-inputs.json")
        XCTAssertTrue(
            girInputs.contains("0f70cca5179a55bec0805024a6d088a152b8758917926ea2a832b3ceb41ad26d"),
            "the frozen Gtk-4.0 input identity must remain the accepted hash"
        )

        for generated in ["M2NativeCalls", "M2NativeHandles", "M2NativeTypes"] {
            let text = try spinnerLaneSource("Sources/UltraGTK/Generated/\(generated).swift")
            XCTAssertFalse(text.lowercased().contains("spinner"), "\(generated) must stay unexpanded")
        }

        let hierarchy = try spinnerLaneSource("Sources/UltraGTK/GTKNativeHierarchy.swift")
        XCTAssertTrue(hierarchy.contains("open class GTKView: GTKObject"))
        XCTAssertTrue(hierarchy.contains("open class GTKScrolledWindow: GTKView"))
        XCTAssertFalse(hierarchy.contains("GTKSpinner"), "the protected hierarchy must not reference the new type")

        let gtkObject = try spinnerLaneSource("Sources/UltraGTK/GTKObject.swift")
        XCTAssertTrue(gtkObject.contains("case adoptExactlyOneOwnedNativeRef"))
        XCTAssertTrue(gtkObject.contains("case gObjectRefExactlyOnce"))
        XCTAssertTrue(gtkObject.contains("case gObjectRefSinkExactlyOnce"))
        XCTAssertFalse(gtkObject.lowercased().contains("spinner"), "GTKObject must stay spinner-unaware")
    }

    /// SP17 - MainActor isolation and open subclassability are real, not decorative.
    @MainActor
    func testSP17MainActorIsolationAndSubclassabilityCompileTruthfully() {
        let subclass = SubclassedSpinner()
        let before = address(of: subclass)
        subclass.startAndCount()

        XCTAssertEqual(subclass.startCount, 1)
        XCTAssertEqual(nativeSpinning(subclass), true, "the subclass drove a different native object")
        XCTAssertEqual(nativeTypeName(subclass), "GtkSpinner", "a Swift subclass must not create a new GType")
        subclass.isVisible = true
        XCTAssertEqual(nativeVisible(subclass), true)
        subclass.stop()
        XCTAssertEqual(nativeSpinning(subclass), false)
        XCTAssertEqual(address(of: subclass), before)

        MainActor.assumeIsolated {
            let direct = GTKSpinner()
            XCTAssertEqual(nativeTypeName(direct), "GtkSpinner", "isolated construction produced the wrong native type")
            direct.start()
            XCTAssertTrue(nativeSpinning(direct), "the isolated-construction native object does not respond to start()")
            direct.stop()
            XCTAssertFalse(nativeSpinning(direct), "the isolated-construction native object does not respond to stop()")
        }
    }

    // MARK: - W01-W11 real logged-in Wayland rows

    /// Real Wayland acceptance for the frozen W01...W11 rows. Each row prints only after its own
    /// assertions genuinely hold, so a missing row is itself a failure.
    ///
    /// This XCTest entry is deliberately **not** `@MainActor`: a `@MainActor` *throwing* test method
    /// cannot be cast by the Swift 6.3.3 XCTest enumeration path, which traps in `--dump-tests-json`
    /// before any row runs. The accepted `GTKBoxLifecycleHookTests` real-Wayland row already uses this
    /// nonisolated-entry plus `MainActor.assumeIsolated` shape, and the honest `XCTSkip` for a missing
    /// real Wayland session is preserved.
    func testW01ToW11RealWaylandFoundationRows() throws {
        let sessionType = ProcessInfo.processInfo.environment["XDG_SESSION_TYPE"] ?? "<unset>"
        let gdkBackend = ProcessInfo.processInfo.environment["GDK_BACKEND"]
        guard sessionType == "wayland" else {
            throw XCTSkip("GTKSPINNER_WAYLAND rows require a real Wayland session (XDG_SESSION_TYPE=wayland)")
        }
        MainActor.assumeIsolated {
            Self.runSpinnerWaylandRows(sessionType: sessionType, gdkBackend: gdkBackend)
        }
    }

    @MainActor
    private static func runSpinnerWaylandRows(sessionType: String, gdkBackend: String?) {
        var displayTypeName = "<none>"
        if let display = gdk_display_get_default() {
            let instance = UnsafeMutableRawPointer(display).assumingMemoryBound(to: GTypeInstance.self)
            if let name = g_type_name_from_instance(instance) {
                displayTypeName = String(cString: name)
            }
        }

        var exactType = false
        var identityStable = false
        var installedInRealWindow = false
        var nativeParentIsRoot = false
        var startTrue = false
        var stopFalse = false
        var visibilityRoundTrip = false
        var independenceHeld = false
        var diagnosticsLiveness = false
        var candidateZero = false
        var livenessCriticals = 0
        var livenessStructuredWarningSeen = false
        var candidateWarnings = -1
        var candidateCriticals = -1

        proveSpinnerStderrWitnessSeesCriticals()

        let application = GTKApplication(applicationID: "com.uikitultra.ultragtk.spinner.foundation")
        _ = application.onActivate { activatedApplication in
            expectSpinnerNoJournaldEnvironment("W10")
            let capture = SpinnerDiagnosticCapture()
            let stderrCapture = SpinnerStderrCapture(label: "W10")
            stderrCapture.start()
            emitSpinnerWarningLiveness()
            emitSpinnerCriticalLiveness()
            livenessCriticals = capture.sink.criticalCount
            livenessStructuredWarningSeen = hasWarningMarker(stderrCapture.text(after: 0))
            capture.sink.reset()
            let mark = stderrCapture.mark()

            let window = activatedApplication.makeWindow()
            window.title = "UltraGTK GTKSpinner foundation"
            window.setDefaultSize(width: 240, height: 120)

            let root = GTKBox()
            let spinner = GTKSpinner()
            let before = address(of: spinner)
            exactType = nativeTypeName(spinner) == "GtkSpinner"

            root.append(spinner)
            window.setChild(root)
            nativeParentIsRoot = gtk_widget_get_parent(widgetPtr(of: spinner)) == widgetPtr(of: root)
            // Semantic installation proof: the spinner's native root and its GtkWindow ancestor must
            // both *be* the real application window, not merely a non-null wrapper pointer.
            let windowIdentity = UnsafeRawPointer(widgetPtr(of: window))
            let spinnerRootIdentity = gtk_widget_get_root(widgetPtr(of: spinner)).map { UnsafeRawPointer($0) }
            let spinnerWindowAncestorIdentity = gtk_widget_get_ancestor(widgetPtr(of: spinner), gtk_window_get_type())
                .map { UnsafeRawPointer($0) }
            installedInRealWindow = nativeParentIsRoot
                && spinnerRootIdentity == windowIdentity
                && spinnerWindowAncestorIdentity == windowIdentity
            spinner.isVisible = true

            spinner.start()
            startTrue = nativeSpinning(spinner) && spinner.isVisible
            spinner.stop()
            stopFalse = !nativeSpinning(spinner) && spinner.isVisible

            spinner.isVisible = false
            let hidden = !nativeVisible(spinner) && !spinner.isVisible
            spinner.isVisible = true
            let revealed = nativeVisible(spinner) && spinner.isVisible
            visibilityRoundTrip = hidden && revealed

            spinner.start()
            spinner.isVisible = false
            let spinningWhileHidden = nativeSpinning(spinner) && !nativeVisible(spinner)
            spinner.isVisible = true
            spinner.stop()
            independenceHeld = spinningWhileHidden && !nativeSpinning(spinner) && nativeVisible(spinner)
            identityStable = address(of: spinner) == before && nativeTypeName(spinner) == "GtkSpinner"

            window.present()
            activatedApplication.quit()

            stderrCapture.stop()
            let candidateText = stderrCapture.text(after: mark)
            candidateWarnings = capture.sink.warningCount
            candidateCriticals = capture.sink.criticalCount
            diagnosticsLiveness = livenessCriticals >= 1 && livenessStructuredWarningSeen
            candidateZero = candidateWarnings == 0 && candidateCriticals == 0
                && !hasWarningMarker(candidateText) && !hasCriticalMarker(candidateText)
            capture.finish()
        }

        let runStatus = application.run()

        // W09 runs after the loop so the real display path is exercised, then the wrapper is dropped.
        let finalizationCounter = SpinnerFinalizationCounter()
        var scoped: GTKSpinner? = GTKSpinner()
        observeFinalization(scoped!, finalizationCounter)
        scoped!.start()
        let aliveBeforeRelease = finalizationCounter.count == 0
        scoped = nil
        let finalizedExactlyOnce = aliveBeforeRelease && finalizationCounter.count == 1

        var emittedRows = 0
        func row(_ id: String, key: String, pass: Bool) -> Bool {
            guard emitSpinnerWaylandRow(id, key: key, pass: pass) else { return false }
            emittedRows += 1
            return true
        }

        _ = row(
            "W01",
            key: "liveGdkWaylandDisplayAndSession",
            pass: displayTypeName == "GdkWaylandDisplay" && sessionType == "wayland"
                && (gdkBackend == nil || gdkBackend == "wayland")
        )
        _ = row("W02", key: "exactGtkSpinnerNativeType", pass: exactType)
        _ = row("W03", key: "singleStableNativeIdentity", pass: identityStable)
        _ = row("W04", key: "installedInRealGTKWindow", pass: installedInRealWindow)
        _ = row("W05", key: "startNativeSpinningTrue", pass: startTrue)
        _ = row("W06", key: "stopNativeSpinningFalse", pass: stopFalse)
        _ = row("W07", key: "isVisibleNativeRoundTrip", pass: visibilityRoundTrip)
        _ = row("W08", key: "animationAndVisibilityIndependent", pass: independenceHeld)
        _ = row("W09", key: "wrapperFinalizesNativeExactlyOnce", pass: finalizedExactlyOnce)
        _ = row("W10", key: "diagnosticsLivenessAndCandidateZero", pass: diagnosticsLiveness && candidateZero)
        _ = row("W11", key: "cleanTermination", pass: runStatus == 0 && emittedRows == 10)

        XCTAssertEqual(runStatus, 0, "the Wayland application run must terminate cleanly")
        XCTAssertEqual(candidateWarnings, 0)
        XCTAssertEqual(candidateCriticals, 0)
    }
}
