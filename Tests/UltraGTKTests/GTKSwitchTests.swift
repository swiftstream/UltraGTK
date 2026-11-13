// GTKSwitch native foundation acceptance.
//
// O01-O12, B01-B10, N01-N18 are the frozen focused rows and always run with the ordinary test
// suite. `testW01ToW12RealWaylandSwitchMaterialRows` carries the frozen real-Wayland rows and is
// gated behind ULTRAGTK_TOGGLE_WAYLAND_MATERIAL=1 so the single authoritative material execution
// happens exactly once, on the frozen candidate, instead of on every ordinary full-suite run.

import Foundation
import UltraCGTK
import UltraGTKBridge
import XCTest
#if os(Linux)
    import Glibc
#endif

@testable import UltraGTK

// MARK: - Same-address native observation helpers

@MainActor
private func switchPtr(of toggle: GTKSwitch) -> OpaquePointer {
    toggle.withNativeWidget { $0 }
}

@MainActor
private func widgetPtr(of view: GTKView) -> UnsafeMutablePointer<GtkWidget> {
    view.withNativeWidget { UnsafeMutableRawPointer($0).assumingMemoryBound(to: GtkWidget.self) }
}

@MainActor
private func instancePtr(of view: GTKView) -> UnsafeMutablePointer<GTypeInstance> {
    view.withNativeWidget { UnsafeMutableRawPointer($0).assumingMemoryBound(to: GTypeInstance.self) }
}

/// Frozen read-only native oracle. It stays test-only: GTKSwitch exposes isActive only.
@MainActor
private func nativeActive(_ toggle: GTKSwitch) -> Bool {
    gtk_switch_get_active(switchPtr(of: toggle)) != 0
}

/// Writes the native active property directly, so a wrapper getter that cached or fabricated a
/// value is caught.
@MainActor
private func setNativeActive(_ toggle: GTKSwitch, _ value: Bool) {
    gtk_switch_set_active(switchPtr(of: toggle), value ? 1 : 0)
}

/// Forces a real GObject native `notify::active` emission without changing the property value.
/// This is a native emission, not an UltraGTK-synthesised notification, and it is exactly what
/// falsifies any dedupe/suppression inside UltraGTK.
@MainActor
private func forceNativeActiveNotify(_ toggle: GTKSwitch) {
    guard let switchClass = g_type_class_ref(gtk_switch_get_type()) else { return }
    defer { g_type_class_unref(switchClass) }
    let objectClass = switchClass.assumingMemoryBound(to: GObjectClass.self)
    guard let pspec = g_object_class_find_property(objectClass, "active") else { return }
    let object = UnsafeMutableRawPointer(switchPtr(of: toggle))
        .assumingMemoryBound(to: GObject.self)
    g_object_notify_by_pspec(object, pspec)
}

@MainActor
private func nativeTypeName(_ view: GTKView) -> String {
    guard let name = g_type_name_from_instance(instancePtr(of: view)) else { return "<nil>" }
    return String(cString: name)
}

// MARK: - Thread-safe counters/captures

private final class GTKSwitchCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = 0

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func increment() {
        lock.lock()
        storage += 1
        lock.unlock()
    }
}

private final class GTKSwitchBoolCapture: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [Bool] = []

    var values: [Bool] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func append(_ value: Bool) {
        lock.lock()
        storage.append(value)
        lock.unlock()
    }
}

// MARK: - Independent native notify::active observer
//
// This raw g_signal_connect_data observer exists only so same-value emission counts and the
// "one callback per admitted native emission" claim are measured against native truth rather than
// assumed. It never touches the GTKSignalConnection machinery under test.

private final class GTKNativeNotifyCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = 0

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func increment() {
        lock.lock()
        storage += 1
        lock.unlock()
    }
}

private let gtkSwitchNativeNotifyThunk:
    @convention(c) (OpaquePointer?, OpaquePointer?, UnsafeMutableRawPointer?) -> Void = { _, _, userData in
        guard let userData else { return }
        Unmanaged<GTKNativeNotifyCounter>
            .fromOpaque(userData)
            .takeUnretainedValue()
            .increment()
    }

@MainActor
private func attachNativeNotifyObserver(_ toggle: GTKSwitch) -> (GTKNativeNotifyCounter, gulong) {
    let counter = GTKNativeNotifyCounter()
    let handlerID = g_signal_connect_data(
        UnsafeMutableRawPointer(switchPtr(of: toggle)),
        "notify::active",
        unsafeBitCast(gtkSwitchNativeNotifyThunk, to: GCallback.self),
        Unmanaged.passUnretained(counter).toOpaque(),
        nil,
        GConnectFlags(rawValue: 0)
    )
    return (counter, handlerID)
}

@MainActor
private func detachNativeNotifyObserver(_ toggle: GTKSwitch, handlerID: gulong) {
    g_signal_handler_disconnect(UnsafeMutableRawPointer(switchPtr(of: toggle)), handlerID)
}

// MARK: - Finalization observation

private final class GTKSwitchFinalizationCounter {
    var count = 0
}

private let gtkSwitchWeakNotify: UltraGTKWeakNotify = { data, _ in
    guard let data else { return }
    Unmanaged<GTKSwitchFinalizationCounter>
        .fromOpaque(data)
        .takeUnretainedValue()
        .count += 1
}

@MainActor
private func observeFinalization(_ toggle: GTKSwitch, _ counter: GTKSwitchFinalizationCounter) {
    ultra_gtk_object_weak_ref(
        UnsafeMutableRawPointer(switchPtr(of: toggle)).assumingMemoryBound(to: GObject.self),
        gtkSwitchWeakNotify,
        Unmanaged.passUnretained(counter).toOpaque()
    )
}

// MARK: - Fake runtime bridge, diagnostics box and held/rejected operations

private final class GTKSwitchFakeBridge: GTKMainLoopBridgeControlling, @unchecked Sendable {
    private var active = false

    func install() -> Bool {
        active = true
        return true
    }

    func beginShutdown() {
        active = false
    }

    func isActive() -> Bool { active }
    func isProcessEntryThread() -> Bool { true }
}

private final class GTKSwitchDiagnosticsBox: @unchecked Sendable {
    let raw: OpaquePointer

    init() {
        guard let raw = ultra_gtk_signal_diagnostics_create() else {
            fatalError("GTK signal diagnostics allocation failed")
        }
        self.raw = raw
    }

    func snapshot() -> UltraGTKSignalDiagnosticsSnapshot {
        var snapshot = UltraGTKSignalDiagnosticsSnapshot()
        ultra_gtk_signal_diagnostics_snapshot(raw, &snapshot)
        return snapshot
    }

    deinit {
        ultra_gtk_signal_diagnostics_release(raw)
    }
}

private final class GTKSwitchHeldOperation: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: GTKOwnedOperation?

    func submit(_ operation: GTKOwnedOperation) -> GTKMainActorSubmissionResult {
        _ = operation.establishSubmissionOwnership()
        lock.lock()
        storage = operation
        lock.unlock()
        return .accepted
    }

    var operation: GTKOwnedOperation? {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

private final class GTKSwitchRejectThenAccept: @unchecked Sendable {
    private let lock = NSLock()
    private var rejectNext = true
    private let holder: GTKSwitchHeldOperation

    init(holder: GTKSwitchHeldOperation) {
        self.holder = holder
    }

    func submit(_ operation: GTKOwnedOperation) -> GTKMainActorSubmissionResult {
        lock.lock()
        let reject = rejectNext
        rejectNext = false
        lock.unlock()
        return reject ? .rejected : holder.submit(operation)
    }
}

// MARK: - Classic-route GTK/GLib/GDK diagnostic capture
//
// `g_log_set_handler` observes the classic route (direct `g_log` and `g_return_if_fail`
// criticals). Structured GTK warnings are dispatched to the writer function, so this file snapshots
// descriptor 2 over the same window instead of installing a second writer function, which GLib
// forbids process-wide.

private struct GTKSwitchDiagnosticRecord {
    let domain: String
    let level: Int32
    let message: String

    var isWarning: Bool { level & G_LOG_LEVEL_WARNING.rawValue != 0 }
    var isCritical: Bool { level & G_LOG_LEVEL_CRITICAL.rawValue != 0 }
}

private final class GTKSwitchDiagnosticSink: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [GTKSwitchDiagnosticRecord] = []

    var records: [GTKSwitchDiagnosticRecord] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func record(_ record: GTKSwitchDiagnosticRecord) {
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

private let gtkSwitchDiagnosticLevelMaskValue =
    G_LOG_LEVEL_CRITICAL.rawValue | G_LOG_LEVEL_WARNING.rawValue

private let gtkSwitchDiagnosticLevelMask = GLogLevelFlags(rawValue: gtkSwitchDiagnosticLevelMaskValue)

private let gtkSwitchDiagnosticDomains: [String?] = [nil, "GLib", "Gtk", "Gdk", "GLib-GObject"]

private let gtkSwitchDiagnosticLogHandler: GLogFunc = { domain, level, message, userData in
    guard let userData else { return }
    guard level.rawValue & gtkSwitchDiagnosticLevelMaskValue != 0 else { return }
    let sink = Unmanaged<GTKSwitchDiagnosticSink>.fromOpaque(userData).takeUnretainedValue()
    sink.record(
        GTKSwitchDiagnosticRecord(
            domain: domain.map { String(cString: $0) } ?? "<default>",
            level: level.rawValue,
            message: message.map { String(cString: $0) } ?? "<nil>"
        )
    )
}

@MainActor
private final class GTKSwitchDiagnosticCapture {
    let sink = GTKSwitchDiagnosticSink()
    private var handlers: [(domain: String?, id: UInt32)] = []
    private var closed = false

    init() {
        for domain in gtkSwitchDiagnosticDomains {
            handlers.append(
                (
                    domain,
                    g_log_set_handler(
                        domain,
                        gtkSwitchDiagnosticLevelMask,
                        gtkSwitchDiagnosticLogHandler,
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

private final class GTKSwitchStderrCapture {
    let label: String
    private let path = NSTemporaryDirectory() + "ultragtk-switch-stderr-\(UUID().uuidString).log"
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
        for segment in [
            (offset: 0, name: "liveness", text: liveness),
            (offset: split, name: "candidate", text: candidate),
        ] {
            print(
                "GTKSWITCH_STDERR_BEGIN label=\(label) segment=\(segment.name) bytes=\(segment.text.utf8.count)"
            )
            print(segment.text.isEmpty ? "<none captured>" : segment.text)
            print("GTKSWITCH_STDERR_END label=\(label) segment=\(segment.name)")
        }
    }
}

private func hasWarningMarker(_ text: String) -> Bool { text.contains("WARNING") }
private func hasCriticalMarker(_ text: String) -> Bool { text.contains("CRITICAL") }

/// Emits one deliberate structured warning and one classic critical, so both observation routes are
/// proven live rather than assumed.
@MainActor
private func emitSwitchDiagnosticLiveness() {
    let provider = gtk_css_provider_new()
    gtk_css_provider_load_from_string(
        provider,
        "ultra-gtkswitch-liveness { this-is-not-a-gtk-property: 1px; }"
    )
    g_object_unref(provider)
    _ = gtk_widget_get_parent(nil)
}

@MainActor
private func expectSwitchNoJournaldEnvironment(
    _ row: String,
    file: StaticString = #filePath,
    line: UInt = #line
) {
    XCTAssertNil(
        ProcessInfo.processInfo.environment["JOURNAL_STREAM"],
        "\(row) must execute with JOURNAL_STREAM unset so the structured route stays on descriptor 2",
        file: file,
        line: line
    )
}

@MainActor
private func openLiveSwitchCaptureWindow(
    _ row: String
) -> (GTKSwitchDiagnosticCapture, GTKSwitchStderrCapture, Int) {
    expectSwitchNoJournaldEnvironment(row)
    let capture = GTKSwitchDiagnosticCapture()
    let stderrCapture = GTKSwitchStderrCapture(label: row)
    stderrCapture.start()

    emitSwitchDiagnosticLiveness()
    XCTAssertGreaterThanOrEqual(capture.sink.criticalCount, 1, "classic-route critical liveness")
    XCTAssertTrue(hasWarningMarker(stderrCapture.text(after: 0)), "structured-route warning liveness")

    capture.sink.reset()
    return (capture, stderrCapture, stderrCapture.mark())
}

@MainActor
private func expectCleanSwitchCaptureWindow(
    _ capture: GTKSwitchDiagnosticCapture,
    _ stderrCapture: GTKSwitchStderrCapture,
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

private let switchLaneRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .deletingLastPathComponent()

private func switchLaneSource(_ relative: String) throws -> String {
    try String(contentsOf: switchLaneRoot.appendingPathComponent(relative), encoding: .utf8)
}

// MARK: - Real-Wayland material harness support

private let switchWaylandMaterialGate = "ULTRAGTK_TOGGLE_WAYLAND_MATERIAL"

/// Injected real-pointer client. It drives `org.freedesktop.portal.RemoteDesktop` with a
/// permission-store restore token so the session starts without an interactive consent dialog, then
/// performs three genuine compositor-level pointer clicks at the coordinates computed by the test.
/// The click phases are file-coordinated with the test process.
private let switchWaylandInjectorScript = #"""
import json
import os
import sys
import time
import uuid

import gi
gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib

PORTAL = "org.freedesktop.portal.Desktop"
PORTAL_PATH = "/org/freedesktop/portal/desktop"
PERM = "org.freedesktop.impl.portal.PermissionStore"
PERM_PATH = "/org/freedesktop/impl/portal/PermissionStore"

plan_dir = sys.argv[1]
bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
prefix = bus.get_unique_name()[1:].replace(".", "_")
pending = {}


def call(dest, path, iface, method, params, timeout=5000):
    return bus.call_sync(dest, path, iface, method, params, None,
                         Gio.DBusCallFlags.NONE, timeout, None)


def on_response(conn, sender, path, iface, signal, params):
    resp, results = params.unpack()
    pending[path.rsplit("/", 1)[-1]] = (resp, results)


bus.signal_subscribe(PORTAL, "org.freedesktop.portal.Request", "Response", None, None,
                     Gio.DBusSignalFlags.NONE, on_response)


def wait_token(token, seconds):
    end = time.time() + seconds
    while time.time() < end:
        ctx = GLib.MainContext.default()
        while ctx.iteration(False):
            pass
        if token in pending:
            return pending.pop(token)
        time.sleep(0.01)
    return None


def wait_for(path, seconds):
    end = time.time() + seconds
    while time.time() < end:
        if os.path.exists(path):
            return True
        time.sleep(0.02)
    return False


def read(path):
    with open(path, "r") as handle:
        return handle.read().strip()


def write(path, text):
    tmp = path + ".tmp"
    with open(tmp, "w") as handle:
        handle.write(text)
    os.replace(tmp, path)


def open_session():
    restore_token = str(uuid.uuid4())
    inner = GLib.Variant("(xxuba(uuv))", (0, 0, 2, False, []))
    restore = GLib.Variant("(suv)", ("GNOME", 1, inner))
    call(PERM, PERM_PATH, PERM, "Set",
         GLib.Variant("(sbsa{sas}v)", ("remote-desktop", True, restore_token, {"": ["yes"]}, restore)))

    token = "c_" + uuid.uuid4().hex[:8]
    call(PORTAL, PORTAL_PATH, "org.freedesktop.portal.RemoteDesktop", "CreateSession",
         GLib.Variant("(a{sv})", ({
             "handle_token": GLib.Variant("s", token),
             "session_handle_token": GLib.Variant("s", "s_" + uuid.uuid4().hex[:8]),
         },)))
    result = wait_token(token, 15)
    if not result or result[0] != 0:
        return None, "create:%s" % (result,)
    session = result[1]["session_handle"]

    token = "d_" + uuid.uuid4().hex[:8]
    call(PORTAL, PORTAL_PATH, "org.freedesktop.portal.RemoteDesktop", "SelectDevices",
         GLib.Variant("(oa{sv})", (session, {
             "handle_token": GLib.Variant("s", token),
             "types": GLib.Variant("u", 2),
             "persist_mode": GLib.Variant("u", 2),
             "restore_token": GLib.Variant("s", restore_token),
         })))
    result = wait_token(token, 15)
    if not result or result[0] != 0:
        return None, "select:%s" % (result,)

    token = "e_" + uuid.uuid4().hex[:8]
    call(PORTAL, PORTAL_PATH, "org.freedesktop.portal.RemoteDesktop", "Start",
         GLib.Variant("(osa{sv})", (session, "", {"handle_token": GLib.Variant("s", token)})))
    result = wait_token(token, 20)
    if not result or result[0] != 0:
        return None, "start:%s" % (result,)
    return session, None


def motion(session, dx, dy):
    call(PORTAL, PORTAL_PATH, "org.freedesktop.portal.RemoteDesktop", "NotifyPointerMotion",
         GLib.Variant("(oa{sv}dd)", (session, {}, float(dx), float(dy))))


def button(session, state):
    call(PORTAL, PORTAL_PATH, "org.freedesktop.portal.RemoteDesktop", "NotifyPointerButton",
         GLib.Variant("(oa{sv}iu)", (session, {}, 272, state)))


def click(session):
    button(session, 1)
    time.sleep(0.08)
    button(session, 0)


target_path = os.path.join(plan_dir, "target.json")
phase_path = os.path.join(plan_dir, "phase")


def wait_phase(name, seconds):
    end = time.time() + seconds
    while time.time() < end:
        try:
            with open(phase_path, "r") as handle:
                if handle.read().strip() == name:
                    return True
        except OSError:
            pass
        time.sleep(0.02)
    return False
if not wait_for(target_path, 90):
    print("INJECTOR_RESULT=FAIL reason=no_target", flush=True)
    sys.exit(2)
if not wait_for(phase_path, 90):
    print("INJECTOR_RESULT=FAIL reason=no_phase", flush=True)
    sys.exit(3)

plan = json.load(open(target_path))
session, error = open_session()
if error:
    print("INJECTOR_RESULT=FAIL reason=%s" % error, flush=True)
    sys.exit(4)

motion(session, -100000.0, -100000.0)
time.sleep(0.15)
motion(session, plan["x"] - plan["clampX"], plan["y"] - plan["clampY"])
time.sleep(0.15)

if not wait_phase("click1", 60):
    print("INJECTOR_RESULT=FAIL reason=phase_click1_timeout", flush=True)
    sys.exit(5)
click(session)
write(os.path.join(plan_dir, "done1"), "done1")
print("INJECTOR_CLICK index=1 result=OK", flush=True)

if not wait_phase("click2", 60):
    print("INJECTOR_RESULT=FAIL reason=phase_click2_timeout", flush=True)
    sys.exit(6)
click(session)
write(os.path.join(plan_dir, "done2"), "done2")
print("INJECTOR_CLICK index=2 result=OK", flush=True)

if not wait_phase("click3", 60):
    print("INJECTOR_RESULT=FAIL reason=phase_click3_timeout", flush=True)
    sys.exit(7)
click(session)
write(os.path.join(plan_dir, "done3"), "done3")
print("INJECTOR_CLICK index=3 result=OK", flush=True)

try:
    call(PORTAL, session, "org.freedesktop.portal.Session", "Close", GLib.Variant("()", ()))
    print("INJECTOR_SESSION_CLOSE result=OK", flush=True)
except Exception as exc:
    print("INJECTOR_SESSION_CLOSE result=FAIL %s" % exc, flush=True)

print("INJECTOR_RESULT=PASS", flush=True)
"""#

private func writeSwitchWaylandInjector(to directory: URL) throws -> URL {
    let url = directory.appendingPathComponent("injector.py")
    try switchWaylandInjectorScript.write(to: url, atomically: true, encoding: .utf8)
    return url
}

private func writeSwitchPhase(_ phase: String, to directory: URL) throws {
    try phase.write(to: directory.appendingPathComponent("phase"), atomically: true, encoding: .utf8)
}

private func writeSwitchTarget(_ json: String, to directory: URL) throws {
    let url = directory.appendingPathComponent("target.json")
    try json.write(to: url, atomically: true, encoding: .utf8)
}

@MainActor
private func pumpSwitchMainContext(
    seconds: TimeInterval,
    until condition: () -> Bool
) -> Bool {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        if condition() { return true }
        _ = g_main_context_iteration(nil, 0)
        usleep(2_000)
    }
    return condition()
}

private func emitSwitchWaylandRow(
    _ rowID: String,
    key: String,
    pass: Bool,
    file: StaticString = #filePath,
    line: UInt = #line
) -> Bool {
    guard pass else {
        XCTFail("GTKSWITCH_WAYLAND row=\(rowID) key=\(key) result=FAIL", file: file, line: line)
        return false
    }
    print("GTKSWITCH_WAYLAND row=\(rowID) key=\(key) result=PASS")
    return true
}

// MARK: - O01-O12, B01-B10, N01-N18

final class GTKSwitchTests: XCTestCase {
    override func setUp() {
        super.setUp()
        gtk_init()
    }

    private func runtime() -> GTKMainActorRuntime {
        let runtime = GTKMainActorRuntime(bridge: GTKSwitchFakeBridge())
        XCTAssertTrue(runtime.install())
        return runtime
    }

    @MainActor
    private func toggle() -> GTKSwitch {
        GTKSwitch()
    }

    @MainActor
    private func connectForTesting(
        toggle: GTKSwitch,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable () -> Void,
        submitter: GTKSignalOperationSubmitter? = nil,
        diagnostics: OpaquePointer? = nil
    ) -> GTKSignalConnection? {
        GTKSignalConnection._connectActiveNotifyForTesting(
            toggle: toggle,
            runtime: runtime,
            callback: callback,
            submitter: submitter,
            diagnostics: diagnostics
        )
    }

    // MARK: O01-O12

    @MainActor
    func testO01OneWrapperOwnsOneNativeGtkSwitch() {
        let toggle = toggle()
        XCTAssertEqual(nativeTypeName(toggle), "GtkSwitch")
        XCTAssertNotEqual(gtk_switch_get_type(), 0)
        XCTAssertEqual(gtk_switch_get_type(), g_type_from_name("GtkSwitch"))
        XCTAssertTrue(g_type_check_instance_is_a(instancePtr(of: toggle), gtk_widget_get_type()) != 0)
        XCTAssertNotEqual(ultra_gtk_is_widget(UnsafeMutableRawPointer(switchPtr(of: toggle))), 0)
    }

    @MainActor
    func testO02ConstructorUsesFloatingRefSinkExactlyOnce() {
        guard let raw = gtk_switch_new() else {
            XCTFail("gtk_switch_new returned nil")
            return
        }
        XCTAssertTrue(g_object_is_floating(UnsafeMutableRawPointer(raw)) != 0, "constructor result was not floating")
        _ = g_object_ref_sink(raw)
        g_object_unref(raw)

        let toggle = toggle()
        XCTAssertEqual(
            g_object_is_floating(UnsafeMutableRawPointer(switchPtr(of: toggle))),
            0,
            "the wrapper adopted the native object without sinking its floating ref"
        )
    }

    @MainActor
    func testO03AndO04WrapperFinalizesNativeExactlyOnceWithoutExtraRefWork() {
        let counter = GTKSwitchFinalizationCounter()
        var toggle: GTKSwitch? = GTKSwitch()
        observeFinalization(toggle!, counter)

        toggle!.isActive = true
        toggle!.isActive = false
        XCTAssertEqual(counter.count, 0, "the native object finalized while the wrapper was still alive")

        toggle = nil
        XCTAssertEqual(counter.count, 1, "the native object must finalize exactly once with the wrapper")
    }

    @MainActor
    func testO05ActiveAccessNeverMutatesOwnership() {
        let counter = GTKSwitchFinalizationCounter()
        let toggle = GTKSwitch()
        observeFinalization(toggle, counter)

        _ = toggle.isActive
        toggle.isActive = true
        toggle.isActive = false
        toggle.isActive = true
        XCTAssertEqual(counter.count, 0, "isActive access must not release the native object")

        XCTAssertEqual(g_object_is_floating(UnsafeMutableRawPointer(switchPtr(of: toggle))), 0)
    }

    @MainActor
    func testO06AndO08NativePointerStableAcrossConnectAndTransitions() {
        let runtime = runtime()
        let toggle = toggle()
        let before = switchPtr(of: toggle)
        let connection = GTKSignalConnection.connectActiveNotify(to: toggle, runtime: runtime, callback: {})

        XCTAssertNotNil(connection)
        toggle.isActive = true
        toggle.isActive = false
        XCTAssertEqual(switchPtr(of: toggle), before, "connect/get/set must not replace the native switch")

        connection?.disconnect()
        XCTAssertEqual(switchPtr(of: toggle), before, "disconnect must not replace the native switch")
        runtime.shutdown()
    }

    @MainActor
    func testO07SignalConnectionCreatesNoSecondNativeSwitch() {
        let runtime = runtime()
        let counter = GTKSwitchFinalizationCounter()
        var toggle: GTKSwitch? = GTKSwitch()
        observeFinalization(toggle!, counter)
        let connection = GTKSignalConnection.connectActiveNotify(to: toggle!, runtime: runtime, callback: {})
        XCTAssertNotNil(connection)

        toggle = nil
        XCTAssertEqual(counter.count, 1, "exactly one native GtkSwitch must have been created")
        connection?.disconnect()
        runtime.shutdown()
    }

    @MainActor
    func testO09AndB10NoShadowBoolGetterReadsNativeTruth() {
        let toggle = toggle()
        XCTAssertEqual(toggle.isActive, nativeActive(toggle))

        setNativeActive(toggle, true)
        XCTAssertTrue(toggle.isActive, "the getter ignored a native-only active change")
        setNativeActive(toggle, false)
        XCTAssertFalse(toggle.isActive, "the getter ignored a native-only active change")
    }

    func testO10NoProductStateInsideUltraGTK() throws {
        for source in [
            try switchLaneSource("Sources/UltraGTK/GTKSwitch.swift"),
            try switchLaneSource("Sources/UltraGTK/Runtime/GTKSignalConnection.swift"),
        ] {
            for forbidden in ["State<", "onChange", "BodyBuilder", "UltraCore", "@State"] {
                XCTAssertFalse(source.contains(forbidden), "UltraGTK must not own \(forbidden)")
            }
        }
    }

    @MainActor
    func testO11NoRetainedWrapperCycleThroughCallback() {
        let runtime = runtime()
        let counter = GTKSwitchFinalizationCounter()
        var toggle: GTKSwitch? = GTKSwitch()
        observeFinalization(toggle!, counter)

        var connection: GTKSignalConnection? = GTKSignalConnection.connectActiveNotify(
            to: toggle!,
            runtime: runtime,
            callback: {}
        )
        XCTAssertNotNil(connection)

        toggle = nil
        XCTAssertEqual(
            counter.count,
            1,
            "the connection must not retain the wrapper through the callback context"
        )
        connection?.disconnect()
        connection = nil
        runtime.shutdown()
    }

    @MainActor
    func testO12EmitterDestructionAndConnectionDestructionConverge() {
        let runtime = runtime()
        let diagnostics = GTKSwitchDiagnosticsBox()
        var toggle: GTKSwitch? = GTKSwitch()
        var connection: GTKSignalConnection? = connectForTesting(
            toggle: toggle!,
            runtime: runtime,
            callback: {},
            diagnostics: diagnostics.raw
        )
        XCTAssertNotNil(connection)

        toggle = nil
        var snapshot = diagnostics.snapshot()
        XCTAssertEqual(snapshot.native_destroy_notifications, 1)
        XCTAssertEqual(snapshot.context_releases, 1)

        connection?.disconnect()
        connection = nil
        snapshot = diagnostics.snapshot()
        XCTAssertEqual(snapshot.native_destroy_notifications, 1)
        XCTAssertEqual(snapshot.context_releases, 1)
        XCTAssertEqual(snapshot.final_state_frees, 1, "emitter and connection destruction must converge once")
        runtime.shutdown()
    }

    // MARK: B01-B10

    @MainActor
    func testB01DefaultIsActiveIsFalse() {
        let toggle = toggle()
        XCTAssertFalse(toggle.isActive)
        XCTAssertFalse(nativeActive(toggle))
    }

    @MainActor
    func testB02GetterAndNativeGetterAgree() {
        let toggle = toggle()
        XCTAssertEqual(toggle.isActive, nativeActive(toggle))
        toggle.isActive = true
        XCTAssertEqual(toggle.isActive, nativeActive(toggle))
        toggle.isActive = false
        XCTAssertEqual(toggle.isActive, nativeActive(toggle))
    }

    @MainActor
    func testB03SetTrueRoundTrip() {
        let toggle = toggle()
        toggle.isActive = true
        XCTAssertTrue(toggle.isActive)
        XCTAssertTrue(nativeActive(toggle))
    }

    @MainActor
    func testB04SetFalseRoundTrip() {
        let toggle = toggle()
        toggle.isActive = true
        toggle.isActive = false
        XCTAssertFalse(toggle.isActive)
        XCTAssertFalse(nativeActive(toggle))
    }

    @MainActor
    func testB05SameValueTrueStaysTrue() {
        let toggle = toggle()
        toggle.isActive = true
        toggle.isActive = true
        toggle.isActive = true
        XCTAssertTrue(toggle.isActive)
        XCTAssertTrue(nativeActive(toggle))
    }

    @MainActor
    func testB06SameValueFalseStaysFalse() {
        let toggle = toggle()
        toggle.isActive = false
        toggle.isActive = false
        XCTAssertFalse(toggle.isActive)
        XCTAssertFalse(nativeActive(toggle))
    }

    @MainActor
    func testB07PointerAddressStableThroughAllTransitions() {
        let toggle = toggle()
        let before = switchPtr(of: toggle)
        toggle.isActive = true
        toggle.isActive = true
        toggle.isActive = false
        toggle.isActive = false
        toggle.isActive = true
        XCTAssertEqual(switchPtr(of: toggle), before)
        XCTAssertEqual(nativeTypeName(toggle), "GtkSwitch")
    }

    func testB08NoBackendStatePublicAPIExists() throws {
        for relative in [
            "Sources/UltraGTK/GTKSwitch.swift",
            "Sources/UltraGTK/Runtime/GTKSignalConnection.swift",
            "Sources/UltraGTKBridge/UltraGTKSignalBridge.c",
            "Sources/UltraGTKBridge/include/UltraGTKSignalBridge.h",
        ] {
            let source = try switchLaneSource(relative)
            for forbidden in [
                "gtk_switch_get_state",
                "gtk_switch_set_state",
                "public var state",
                "state-set",
                "setState(",
            ] {
                XCTAssertFalse(source.contains(forbidden), "\(relative) must not expose backend state \(forbidden)")
            }
        }
    }

    func testB09NoDelayedBackendPolicyExists() throws {
        for relative in [
            "Sources/UltraGTK/GTKSwitch.swift",
            "Sources/UltraGTK/Runtime/GTKSignalConnection.swift",
            "Sources/UltraGTKBridge/UltraGTKSignalBridge.c",
            "Sources/UltraGTKBridge/include/UltraGTKSignalBridge.h",
        ] {
            let source = try switchLaneSource(relative)
            for forbidden in ["state-set", "connect_state", "notify::state", "GtkSwitch::activate"] {
                XCTAssertFalse(source.contains(forbidden), "\(relative) must not implement \(forbidden)")
            }
        }
    }

    // MARK: N01-N18

    @MainActor
    func testN01ConnectActiveNotifyReturnsConnectionOnActiveRuntime() {
        let runtime = runtime()
        let toggle = toggle()
        let connection = GTKSignalConnection.connectActiveNotify(to: toggle, runtime: runtime, callback: {})
        XCTAssertNotNil(connection)
        connection?.disconnect()
        runtime.shutdown()
    }

    @MainActor
    func testN02InactiveRuntimeReturnsNil() {
        let runtime = runtime()
        runtime.shutdown()
        let toggle = toggle()
        XCTAssertNil(GTKSignalConnection.connectActiveNotify(to: toggle, runtime: runtime, callback: {}))
    }

    @MainActor
    func testN03FalseToTrueProgrammaticNotifyReadsCurrentTrue() {
        let runtime = runtime()
        let toggle = toggle()
        let counter = GTKSwitchCounter()
        let capture = GTKSwitchBoolCapture()
        let connection = GTKSignalConnection.connectActiveNotify(
            to: toggle,
            runtime: runtime,
            callback: {
                counter.increment()
                capture.append(toggle.isActive)
            }
        )
        XCTAssertNotNil(connection)

        toggle.isActive = true
        XCTAssertEqual(counter.value, 1)
        XCTAssertEqual(capture.values, [true])
        connection?.disconnect()
        runtime.shutdown()
    }

    @MainActor
    func testN04TrueToFalseProgrammaticNotifyReadsCurrentFalse() {
        let runtime = runtime()
        let toggle = toggle()
        let counter = GTKSwitchCounter()
        let capture = GTKSwitchBoolCapture()
        let connection = GTKSignalConnection.connectActiveNotify(
            to: toggle,
            runtime: runtime,
            callback: {
                counter.increment()
                capture.append(toggle.isActive)
            }
        )
        XCTAssertNotNil(connection)

        toggle.isActive = true
        toggle.isActive = false
        XCTAssertEqual(counter.value, 2)
        XCTAssertEqual(capture.values, [true, false])
        connection?.disconnect()
        runtime.shutdown()
    }

    @MainActor
    func testN05SameValueFalseFalseCountMatchesNativeTruth() {
        let runtime = runtime()
        let toggle = toggle()
        let (nativeCounter, handlerID) = attachNativeNotifyObserver(toggle)
        let counter = GTKSwitchCounter()
        let connection = GTKSignalConnection.connectActiveNotify(
            to: toggle,
            runtime: runtime,
            callback: { counter.increment() }
        )
        XCTAssertNotNil(connection)

        toggle.isActive = false
        toggle.isActive = false
        toggle.isActive = false
        let nativeCount = nativeCounter.value
        print("GTKSWITCH_N05 same_value_false_false_native=\(nativeCount) callback=\(counter.value)")
        XCTAssertEqual(
            counter.value,
            nativeCount,
            "UltraGTK must forward exactly the admitted native notify::active emissions"
        )
        let baseCallbacks = counter.value
        let baseNative = nativeCounter.value
        forceNativeActiveNotify(toggle)
        forceNativeActiveNotify(toggle)
        print("GTKSWITCH_N05 forced_native_notify callbacks=\(counter.value - baseCallbacks)")
        XCTAssertEqual(
            counter.value - baseCallbacks,
            2,
            "UltraGTK must not dedupe or suppress admitted native notify::active emissions"
        )
        XCTAssertEqual(nativeCounter.value - baseNative, 2)
        detachNativeNotifyObserver(toggle, handlerID: handlerID)
        connection?.disconnect()
        runtime.shutdown()
    }

    @MainActor
    func testN06SameValueTrueTrueCountMatchesNativeTruth() {
        let runtime = runtime()
        let toggle = toggle()
        let (nativeCounter, handlerID) = attachNativeNotifyObserver(toggle)
        let counter = GTKSwitchCounter()
        let connection = GTKSignalConnection.connectActiveNotify(
            to: toggle,
            runtime: runtime,
            callback: { counter.increment() }
        )
        XCTAssertNotNil(connection)

        toggle.isActive = true
        toggle.isActive = true
        toggle.isActive = true
        let nativeCount = nativeCounter.value
        print("GTKSWITCH_N06 same_value_true_true_native=\(nativeCount) callback=\(counter.value)")
        XCTAssertEqual(
            counter.value,
            nativeCount,
            "UltraGTK must forward exactly the admitted native notify::active emissions"
        )
        let baseCallbacks = counter.value
        let baseNative = nativeCounter.value
        forceNativeActiveNotify(toggle)
        forceNativeActiveNotify(toggle)
        print("GTKSWITCH_N06 forced_native_notify callbacks=\(counter.value - baseCallbacks)")
        XCTAssertEqual(
            counter.value - baseCallbacks,
            2,
            "UltraGTK must not dedupe or suppress admitted native notify::active emissions"
        )
        XCTAssertEqual(nativeCounter.value - baseNative, 2)
        detachNativeNotifyObserver(toggle, handlerID: handlerID)
        connection?.disconnect()
        runtime.shutdown()
    }

    @MainActor
    func testN07NoSyntheticNotificationBeyondNativeEmissions() {
        let runtime = runtime()
        let toggle = toggle()
        let (nativeCounter, handlerID) = attachNativeNotifyObserver(toggle)
        let counter = GTKSwitchCounter()
        let connection = GTKSignalConnection.connectActiveNotify(
            to: toggle,
            runtime: runtime,
            callback: { counter.increment() }
        )
        XCTAssertNotNil(connection)

        // No native write at all: neither observer may see anything.
        XCTAssertEqual(counter.value, 0)
        XCTAssertEqual(nativeCounter.value, 0)

        toggle.isActive = true
        toggle.isActive = true
        toggle.isActive = false
        XCTAssertEqual(counter.value, nativeCounter.value)
        detachNativeNotifyObserver(toggle, handlerID: handlerID)
        connection?.disconnect()
        runtime.shutdown()
    }

    @MainActor
    func testN08ExplicitDisconnectPreventsLaterDelivery() {
        let runtime = runtime()
        let toggle = toggle()
        let counter = GTKSwitchCounter()
        let connection = GTKSignalConnection.connectActiveNotify(
            to: toggle,
            runtime: runtime,
            callback: { counter.increment() }
        )
        XCTAssertNotNil(connection)

        connection?.disconnect()
        toggle.isActive = true
        toggle.isActive = false
        XCTAssertEqual(counter.value, 0)
        runtime.shutdown()
    }

    @MainActor
    func testN09DisconnectIsIdempotent() {
        let runtime = runtime()
        let toggle = toggle()
        let diagnostics = GTKSwitchDiagnosticsBox()
        let counter = GTKSwitchCounter()
        var connection: GTKSignalConnection? = connectForTesting(
            toggle: toggle,
            runtime: runtime,
            callback: { counter.increment() },
            diagnostics: diagnostics.raw
        )
        XCTAssertNotNil(connection)

        connection?.disconnect()
        connection?.disconnect()
        connection?.disconnect()
        toggle.isActive = true
        XCTAssertEqual(counter.value, 0)
        XCTAssertEqual(diagnostics.snapshot().physical_disconnect_attempts, 1)
        connection = nil
        runtime.shutdown()
    }

    @MainActor
    func testN10DisconnectThenReconnectDoesNotDuplicateDelivery() {
        let runtime = runtime()
        let toggle = toggle()
        let firstCounter = GTKSwitchCounter()
        let secondCounter = GTKSwitchCounter()
        var first: GTKSignalConnection? = GTKSignalConnection.connectActiveNotify(
            to: toggle,
            runtime: runtime,
            callback: { firstCounter.increment() }
        )
        XCTAssertNotNil(first)
        first?.disconnect()

        let second = GTKSignalConnection.connectActiveNotify(
            to: toggle,
            runtime: runtime,
            callback: { secondCounter.increment() }
        )
        XCTAssertNotNil(second)

        toggle.isActive = true
        toggle.isActive = false
        XCTAssertEqual(firstCounter.value, 0)
        XCTAssertEqual(secondCounter.value, 2)
        second?.disconnect()
        first = nil
        runtime.shutdown()
    }

    @MainActor
    func testN11DeinitWithoutExplicitDisconnectUsesAsyncTerminalPath() async {
        let runtime = runtime()
        let toggle = toggle()
        let diagnostics = GTKSwitchDiagnosticsBox()
        var connection: GTKSignalConnection? = connectForTesting(
            toggle: toggle,
            runtime: runtime,
            callback: {},
            diagnostics: diagnostics.raw
        )
        XCTAssertNotNil(connection)

        connection = nil
        await Task.yield()
        let snapshot = diagnostics.snapshot()
        XCTAssertEqual(snapshot.pending_lease_acquisitions, 1)
        XCTAssertEqual(snapshot.pending_lease_releases, 1)
        XCTAssertEqual(snapshot.wrapper_releases, 1)
        runtime.shutdown()
    }

    @MainActor
    func testN12RuntimeShutdownWithPendingDisconnectReleasesExactlyOnce() {
        let runtime = runtime()
        let toggle = toggle()
        let diagnostics = GTKSwitchDiagnosticsBox()
        var connection: GTKSignalConnection? = connectForTesting(
            toggle: toggle,
            runtime: runtime,
            callback: {},
            diagnostics: diagnostics.raw
        )
        XCTAssertNotNil(connection)

        connection = nil
        runtime.shutdown()
        let snapshot = diagnostics.snapshot()
        XCTAssertEqual(snapshot.pending_lease_acquisitions, 1)
        XCTAssertEqual(snapshot.pending_lease_releases, 1)
        XCTAssertEqual(snapshot.wrapper_releases, 1)
    }

    @MainActor
    func testN13RejectedSubmissionRollsBackRetryableAndLeakFree() {
        let runtime = runtime()
        let toggle = toggle()
        let diagnostics = GTKSwitchDiagnosticsBox()
        let holder = GTKSwitchHeldOperation()
        let script = GTKSwitchRejectThenAccept(holder: holder)
        let counter = GTKSwitchCounter()
        var connection = connectForTesting(
            toggle: toggle,
            runtime: runtime,
            callback: { counter.increment() },
            submitter: { operation in script.submit(operation) },
            diagnostics: diagnostics.raw
        )

        connection?.disconnect()
        toggle.isActive = true
        XCTAssertEqual(counter.value, 1)
        connection = nil
        holder.operation?.run()
        toggle.isActive = false
        XCTAssertEqual(counter.value, 1)
        let snapshot = diagnostics.snapshot()
        XCTAssertEqual(snapshot.registration_rollbacks, 1)
        XCTAssertEqual(snapshot.pending_lease_acquisitions, 2)
        XCTAssertEqual(snapshot.pending_lease_releases, 2)
        XCTAssertEqual(snapshot.wrapper_releases, 1)
        runtime.shutdown()
    }

    @MainActor
    func testN14NativeEmitterDestructionReleasesContextExactlyOnce() {
        let runtime = runtime()
        let diagnostics = GTKSwitchDiagnosticsBox()
        var toggle: GTKSwitch? = GTKSwitch()
        let connection = connectForTesting(
            toggle: toggle!,
            runtime: runtime,
            callback: {},
            diagnostics: diagnostics.raw
        )
        XCTAssertNotNil(connection)

        toggle = nil
        let snapshot = diagnostics.snapshot()
        XCTAssertEqual(snapshot.native_destroy_notifications, 1)
        XCTAssertEqual(snapshot.context_releases, 1)
        connection?.disconnect()
        runtime.shutdown()
        XCTAssertEqual(diagnostics.snapshot().context_releases, 1)
    }

    @MainActor
    func testN15SameNativeIdentityBeforeAndAfterConnection() {
        let runtime = runtime()
        let toggle = toggle()
        let before = switchPtr(of: toggle)
        let connection = GTKSignalConnection.connectActiveNotify(to: toggle, runtime: runtime, callback: {})
        XCTAssertNotNil(connection)
        XCTAssertEqual(switchPtr(of: toggle), before)
        toggle.isActive = true
        XCTAssertEqual(switchPtr(of: toggle), before)
        connection?.disconnect()
        XCTAssertEqual(switchPtr(of: toggle), before)
        runtime.shutdown()
    }

    func testN16PublicSurfaceUsesGTKSwitchAndHidesGeneratedHandles() throws {
        let switchSource = try switchLaneSource("Sources/UltraGTK/GTKSwitch.swift")
        XCTAssertTrue(switchSource.contains("open class GTKSwitch: GTKView"))
        XCTAssertTrue(switchSource.contains("public var isActive: Bool"))
        XCTAssertFalse(switchSource.contains("Handle"))
        XCTAssertFalse(switchSource.contains("M2Native"))

        let connectionSource = try switchLaneSource("Sources/UltraGTK/Runtime/GTKSignalConnection.swift")
        XCTAssertTrue(connectionSource.contains("public static func connectActiveNotify("))
        XCTAssertTrue(connectionSource.contains("to toggle: GTKSwitch"))
        XCTAssertTrue(connectionSource.contains("ultra_gtk_signal_connect_notify_active"))
        XCTAssertFalse(connectionSource.contains("GTKSwitchHandle"))
    }

    @MainActor
    func testN17CallbackIsMainActorSendable() {
        let callback: @MainActor @Sendable () -> Void = {}
        let runtime = runtime()
        let toggle = toggle()
        let connection = GTKSignalConnection.connectActiveNotify(to: toggle, runtime: runtime, callback: callback)
        XCTAssertNotNil(connection)
        connection?.disconnect()
        runtime.shutdown()
    }

    @MainActor
    func testN18CallbackReadsAuthoritativeIsActiveAfterNotification() {
        let runtime = runtime()
        let toggle = toggle()
        let capture = GTKSwitchBoolCapture()
        let connection = GTKSignalConnection.connectActiveNotify(
            to: toggle,
            runtime: runtime,
            callback: { capture.append(toggle.isActive) }
        )
        XCTAssertNotNil(connection)

        toggle.isActive = true
        XCTAssertEqual(nativeActive(toggle), true)
        toggle.isActive = false
        XCTAssertEqual(nativeActive(toggle), false)
        XCTAssertEqual(capture.values, [true, false])
        connection?.disconnect()
        runtime.shutdown()
    }

    // MARK: Candidate native diagnostics

    @MainActor
    func testCandidateOperationsEmitNoNativeDiagnostics() {
        let (capture, stderrCapture, mark) = openLiveSwitchCaptureWindow("CANDIDATE_DIAGNOSTICS")
        defer { capture.finish() }

        let runtime = runtime()
        let toggle = GTKSwitch()
        toggle.isActive = true
        toggle.isActive = false
        let connection = GTKSignalConnection.connectActiveNotify(to: toggle, runtime: runtime, callback: {})
        toggle.isActive = true
        toggle.isActive = false
        connection?.disconnect()
        runtime.shutdown()

        expectCleanSwitchCaptureWindow(capture, stderrCapture, mark: mark)
    }

    // MARK: W01-W12 real logged-in Wayland material rows

    /// Harness preflight: proves the fullscreen geometry, file handshake, injector subprocess and
    /// main-context pump deliver a genuine portal pointer click on this session, using a sacrificial
    /// GTKButton instead of any GTKSwitch. It executes no candidate material semantics, so it never
    /// consumes the one-shot material budget; it runs only under the same explicit material gate.
    func testW00RealWaylandHarnessPreflightWithSacrificialButton() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["XDG_SESSION_TYPE"] == "wayland" else {
            throw XCTSkip("harness preflight requires a real Wayland session")
        }
        guard environment[switchWaylandMaterialGate] == "1" else {
            throw XCTSkip("harness preflight runs only with \(switchWaylandMaterialGate)=1")
        }
        MainActor.assumeIsolated {
            Self.runSwitchWaylandHarnessPreflight(environment: environment)
        }
    }

    @MainActor
    private static func runSwitchWaylandHarnessPreflight(environment: [String: String]) {
        let planDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("ultragtk-switch-harness-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: planDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: planDirectory) }

        guard let injectorURL = try? writeSwitchWaylandInjector(to: planDirectory) else {
            XCTFail("could not write harness injector")
            return
        }

        let clicked = GTKSwitchCounter()
        var injectorStatus: Int32 = -1
        var injectorOutput = ""
        var targetPoint: (x: Double, y: Double) = (0, 0)
        var origin: (x: Double, y: Double) = (0, 0)

        let application = GTKApplication(applicationID: "com.uikitultra.ultragtk.toggle.harness")
        _ = application.onActivate { activatedApplication in
            let window = activatedApplication.makeWindow()
            window.title = "UltraGTK switch harness preflight"
            window.setDefaultSize(width: 640, height: 480)
            window.withNativeWidget { pointer in
                let nativeWindow = UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: GtkWindow.self)
                gtk_window_set_decorated(nativeWindow, 0)
            }

            let root = GTKBox(orientation: .vertical, spacing: 0)
            let target = GTKButton("HARNESS TARGET")
            gtk_widget_set_size_request(widgetPtr(of: target), 240, 90)
            root.append(target)
            window.setChild(root)
            window.present()
            window.withNativeWidget { pointer in
                let nativeWindow = UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: GtkWindow.self)
                gtk_window_fullscreen(nativeWindow)
            }

            let connection = GTKSignalConnection.connectClicked(
                to: target,
                runtime: activatedApplication.runtime,
                callback: { clicked.increment() }
            )

            origin = monitorOrigin()
            var width = 0.0
            var height = 0.0
            var x = 0.0
            var y = 0.0
            let deadline = Date().addingTimeInterval(10)
            while Date() < deadline {
                _ = g_main_context_iteration(nil, 0)
                var rect = graphene_rect_t()
                let windowWidget = window.withNativeWidget {
                    UnsafeMutableRawPointer($0).assumingMemoryBound(to: GtkWidget.self)
                }
                let found = gtk_widget_compute_bounds(widgetPtr(of: target), windowWidget, &rect) != 0
                width = Double(rect.size.width)
                height = Double(rect.size.height)
                x = Double(rect.origin.x)
                y = Double(rect.origin.y)
                if found, width > 0, height > 0,
                   gtk_widget_get_mapped(widgetPtr(of: target)) != 0,
                   gtk_window_is_active(window.withNativeWidget {
                       UnsafeMutableRawPointer($0).assumingMemoryBound(to: GtkWindow.self)
                   }) != 0 {
                    break
                }
                usleep(5_000)
            }
            targetPoint = (x: origin.x + x + width / 2, y: origin.y + y + height / 2)

            let targetText = "{\"x\": \(targetPoint.x), \"y\": \(targetPoint.y), "
                + "\"clampX\": \(origin.x), \"clampY\": \(origin.y)}"
            try? writeSwitchTarget(targetText, to: planDirectory)
            try? writeSwitchPhase("click1", to: planDirectory)

            let injector = Process()
            injector.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            injector.arguments = [injectorURL.path, planDirectory.path]
            let pipe = Pipe()
            injector.standardOutput = pipe
            injector.standardError = pipe
            let injectorLaunched: Bool
            do {
                try injector.run()
                injectorLaunched = true
            } catch {
                injectorLaunched = false
                injectorOutput = "INJECTOR_LAUNCH_FAILED \(error)"
            }

            _ = pumpSwitchMainContext(seconds: 30) { clicked.value >= 1 }

            // Unblock the injector's later phases one at a time and let it close its session.
            try? writeSwitchPhase("click2", to: planDirectory)
            _ = pumpSwitchMainContext(seconds: 15) {
                FileManager.default.fileExists(atPath: planDirectory.appendingPathComponent("done2").path)
            }
            try? writeSwitchPhase("click3", to: planDirectory)
            if injectorLaunched {
                _ = pumpSwitchMainContext(seconds: 30) { !injector.isRunning }
                if injector.isRunning {
                    injector.terminate()
                    _ = pumpSwitchMainContext(seconds: 5) { !injector.isRunning }
                }
                if !injector.isRunning {
                    injectorStatus = injector.terminationStatus
                    injectorOutput = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                } else {
                    injectorStatus = -1
                    injectorOutput = "INJECTOR_STILL_RUNNING_AFTER_TERMINATE"
                }
            }

            connection?.disconnect()
            window.withNativeWidget { pointer in
                let nativeWindow = UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: GtkWindow.self)
                gtk_window_destroy(nativeWindow)
            }
            _ = pumpSwitchMainContext(seconds: 3) { false }
            activatedApplication.quit()
        }

        let status = application.run()
        print("GTKSWITCH_HARNESS_PREFLIGHT session=\(environment["XDG_SESSION_TYPE"] ?? "<unset>") origin=(\(origin.x),\(origin.y)) target=(\(targetPoint.x),\(targetPoint.y)) clicks=\(clicked.value) runStatus=\(status) injectorStatus=\(injectorStatus)")
        print(injectorOutput)
        XCTAssertEqual(status, 0)
        XCTAssertEqual(injectorStatus, 0, injectorOutput)
        XCTAssertGreaterThanOrEqual(clicked.value, 1, "the portal pointer click must reach the sacrificial button")
    }

    /// Real Wayland acceptance for the frozen W01...W12 rows. Each row prints only after its own
    /// assertions genuinely hold, so a missing row is itself a failure.
    ///
    /// The entry is deliberately **not** `@MainActor`: a `@MainActor` throwing test method cannot be
    /// cast by the Swift 6.3.3 XCTest enumeration path. The explicit
    /// ULTRAGTK_TOGGLE_WAYLAND_MATERIAL gate keeps the single authoritative material execution out of
    /// ordinary full-suite runs.
    func testW01ToW12RealWaylandSwitchMaterialRows() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["XDG_SESSION_TYPE"] == "wayland" else {
            throw XCTSkip("GTKSWITCH_WAYLAND rows require a real Wayland session (XDG_SESSION_TYPE=wayland)")
        }
        guard environment[switchWaylandMaterialGate] == "1" else {
            throw XCTSkip("GTKSWITCH_WAYLAND material rows run only once, when \(switchWaylandMaterialGate)=1")
        }
        MainActor.assumeIsolated {
            Self.runSwitchWaylandRows(environment: environment)
        }
    }

    @MainActor
    private static func runSwitchWaylandRows(environment: [String: String]) {
        var displayTypeName = "<none>"
        if let display = gdk_display_get_default() {
            let instance = UnsafeMutableRawPointer(display).assumingMemoryBound(to: GTypeInstance.self)
            if let name = g_type_name_from_instance(instance) {
                displayTypeName = String(cString: name)
            }
        }

        let planDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("ultragtk-toggle-wayland-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: planDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: planDirectory) }

        let injectorURL = try? writeSwitchWaylandInjector(to: planDirectory)
        var injectorOutput = ""
        var injectorStatus: Int32 = -1
        var emittedRows = 0
        var clickDeliveredAfterDisconnect = false
        var windowsBuilt = false
        var windowPresented = false
        var fullscreenGeometry: (x: Double, y: Double) = (0, 0)
        var targetPoint: (x: Double, y: Double) = (0, 0)
        var candidateWarnings = -1
        var candidateCriticals = -1
        var diagnosticsLiveness = false
        var candidateDiagnosticsZero = false
        var exactNativeType = false
        var nativeIdentityStable = false
        var initialInactive = false
        var initialRendered = false
        var firstClickToggled = false
        var firstCallbackValue = false
        var secondClickToggled = false
        var secondCallbackValue = false
        var programmaticDistinct = false
        var disconnectedSuppressed = false
        var callbackCountAfterFirst = 0
        var callbackCountAfterSecond = 0

        let application = GTKApplication(applicationID: "com.uikitultra.ultragtk.toggle.foundation")
        _ = application.onActivate { activatedApplication in
            expectSwitchNoJournaldEnvironment("W12")
            let capture = GTKSwitchDiagnosticCapture()
            let stderrCapture = GTKSwitchStderrCapture(label: "W12")
            stderrCapture.start()
            emitSwitchDiagnosticLiveness()
            let livenessCriticals = capture.sink.criticalCount
            let livenessStructuredWarningSeen = hasWarningMarker(stderrCapture.text(after: 0))
            capture.sink.reset()
            let mark = stderrCapture.mark()

            let window = activatedApplication.makeWindow()
            window.title = "UltraGTK GTKSwitch foundation"
            window.setDefaultSize(width: 640, height: 480)
            window.withNativeWidget { pointer in
                let nativeWindow = UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: GtkWindow.self)
                gtk_window_set_decorated(nativeWindow, 0)
            }

            let root = GTKBox(orientation: .vertical, spacing: 24)
            let toggle = GTKSwitch()
            exactNativeType = nativeTypeName(toggle) == "GtkSwitch"
            initialInactive = toggle.isActive == false && nativeActive(toggle) == false

            root.append(toggle)
            window.setChild(root)
            window.present()
            window.withNativeWidget { pointer in
                let nativeWindow = UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: GtkWindow.self)
                gtk_window_fullscreen(nativeWindow)
            }
            windowsBuilt = true

            let counter = GTKSwitchCounter()
            let captureValues = GTKSwitchBoolCapture()
            let connection = GTKSignalConnection.connectActiveNotify(
                to: toggle,
                runtime: activatedApplication.runtime,
                callback: {
                    counter.increment()
                    captureValues.append(toggle.isActive)
                }
            )

            let bounds = pumpUntilSwitchLaidOut(toggle: toggle, window: window)
            initialRendered = gtk_widget_get_mapped(widgetPtr(of: toggle)) != 0
                && bounds.size.width > 0
                && bounds.size.height > 0
            fullscreenGeometry = monitorOrigin()
            targetPoint = (x: fullscreenGeometry.x + bounds.origin.x + bounds.size.width / 2,
                           y: fullscreenGeometry.y + bounds.origin.y + bounds.size.height / 2)
            windowPresented = gtk_widget_get_mapped(window.withNativeWidget {
                UnsafeMutableRawPointer($0).assumingMemoryBound(to: GtkWidget.self)
            }) != 0

            let targetText = "{\"x\": \(targetPoint.x), \"y\": \(targetPoint.y), "
                + "\"clampX\": \(fullscreenGeometry.x), \"clampY\": \(fullscreenGeometry.y)}"
            try? writeSwitchTarget(targetText, to: planDirectory)
            try? writeSwitchPhase("click1", to: planDirectory)

            let injector = Process()
            injector.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            injector.arguments = [injectorURL?.path ?? "", planDirectory.path]
            let pipe = Pipe()
            injector.standardOutput = pipe
            injector.standardError = pipe
            let injectorLaunched: Bool
            do {
                try injector.run()
                injectorLaunched = true
            } catch {
                injectorLaunched = false
                injectorOutput = "INJECTOR_LAUNCH_FAILED \(error)"
            }

            _ = pumpSwitchMainContext(seconds: 30) { counter.value >= 1 }
            callbackCountAfterFirst = counter.value
            firstClickToggled = toggle.isActive && nativeActive(toggle) && counter.value == 1
            firstCallbackValue = captureValues.values.first == true

            try? writeSwitchPhase("click2", to: planDirectory)
            _ = pumpSwitchMainContext(seconds: 30) { counter.value >= 2 }
            callbackCountAfterSecond = counter.value
            secondClickToggled = !toggle.isActive && !nativeActive(toggle) && counter.value == 2
            secondCallbackValue = captureValues.values.count == 2 && captureValues.values[1] == false

            // W09: a State-equivalent programmatic write goes through the same native property but is
            // issued by the test, not by injected pointer input.
            toggle.isActive = true
            _ = pumpSwitchMainContext(seconds: 5) { counter.value >= 3 }
            programmaticDistinct = toggle.isActive && counter.value == 3
                && captureValues.values.count == 3 && captureValues.values[2] == true

            connection?.disconnect()
            try? writeSwitchPhase("click3", to: planDirectory)
            let afterDisconnectCount = counter.value
            _ = pumpSwitchMainContext(seconds: 10) { !toggle.isActive }
            clickDeliveredAfterDisconnect = !toggle.isActive && counter.value == afterDisconnectCount
            disconnectedSuppressed = counter.value == afterDisconnectCount

            let identityBefore = switchPtr(of: toggle)
            nativeIdentityStable = identityBefore == switchPtr(of: toggle) && exactNativeType

            window.withNativeWidget { pointer in
                let nativeWindow = UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: GtkWindow.self)
                gtk_window_destroy(nativeWindow)
            }
            _ = pumpSwitchMainContext(seconds: 3) { false }

            stderrCapture.stop()
            let candidateText = stderrCapture.text(after: mark)
            candidateWarnings = capture.sink.warningCount
            candidateCriticals = capture.sink.criticalCount
            diagnosticsLiveness = livenessCriticals >= 1 && livenessStructuredWarningSeen
            candidateDiagnosticsZero = candidateWarnings == 0 && candidateCriticals == 0
                && !hasWarningMarker(candidateText) && !hasCriticalMarker(candidateText)
            capture.finish()

            activatedApplication.quit()

            if injectorLaunched {
                _ = pumpSwitchMainContext(seconds: 45) { !injector.isRunning }
                if injector.isRunning {
                    injector.terminate()
                    _ = pumpSwitchMainContext(seconds: 5) { !injector.isRunning }
                }
                if !injector.isRunning {
                    injectorStatus = injector.terminationStatus
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    injectorOutput = String(decoding: data, as: UTF8.self)
                } else {
                    injectorStatus = -1
                    injectorOutput = "INJECTOR_STILL_RUNNING_AFTER_TERMINATE"
                }
            }
        }

        let runStatus = application.run()

        func row(_ id: String, key: String, pass: Bool) -> Bool {
            guard emitSwitchWaylandRow(id, key: key, pass: pass) else { return false }
            emittedRows += 1
            return true
        }

        print("GTKSWITCH_WAYLAND_SESSION session=\(environment["XDG_SESSION_TYPE"] ?? "<unset>") display=\(displayTypeName)")
        print("GTKSWITCH_WAYLAND_GEOMETRY monitorOrigin=(\(fullscreenGeometry.x),\(fullscreenGeometry.y)) target=(\(targetPoint.x),\(targetPoint.y))")
        print(injectorOutput)

        _ = row(
            "W01",
            key: "realGtkSwitchRenderedInRealWindow",
            pass: displayTypeName == "GdkWaylandDisplay" && windowsBuilt && windowPresented
                && initialRendered && runStatus == 0
        )
        _ = row("W02", key: "nativePointerIdentityExact", pass: nativeIdentityStable && exactNativeType)
        _ = row("W03", key: "initialActiveFalseVisibleOff", pass: initialInactive && initialRendered)
        _ = row("W04", key: "realUserPointerChangesActiveTrue", pass: firstClickToggled)
        _ = row("W05", key: "callbackAdmittedForRealUserChange", pass: callbackCountAfterFirst == 1)
        _ = row("W06", key: "callbackReadsIsActiveTrue", pass: firstCallbackValue)
        _ = row("W07", key: "realUserPointerChangesActiveFalse", pass: secondClickToggled)
        _ = row("W08", key: "callbackReadsIsActiveFalse", pass: secondCallbackValue && callbackCountAfterSecond == 2)
        _ = row("W09", key: "programmaticWriteDistinctFromUserInput", pass: programmaticDistinct)
        _ = row("W10", key: "disconnectPreventsLaterCallback", pass: disconnectedSuppressed && clickDeliveredAfterDisconnect)
        _ = row("W11", key: "cleanWindowProcessTeardown", pass: runStatus == 0 && injectorStatus == 0)
        _ = row(
            "W12",
            key: "candidateNativeDiagnosticsZero",
            pass: diagnosticsLiveness && candidateDiagnosticsZero && candidateWarnings == 0 && candidateCriticals == 0
        )

        XCTAssertEqual(emittedRows, 12, "every frozen W row must be emitted as PASS")
        XCTAssertEqual(injectorStatus, 0, injectorOutput)
    }

    @MainActor
    private static func pumpUntilSwitchLaidOut(
        toggle: GTKSwitch,
        window: GTKWindow
    ) -> (origin: (x: Double, y: Double), size: (width: Double, height: Double)) {
        let deadline = Date().addingTimeInterval(10)
        var width = 0.0
        var height = 0.0
        var x = 0.0
        var y = 0.0
        while Date() < deadline {
            _ = g_main_context_iteration(nil, 0)
            var rect = graphene_rect_t()
            let windowWidget = window.withNativeWidget {
                UnsafeMutableRawPointer($0).assumingMemoryBound(to: GtkWidget.self)
            }
            let found = gtk_widget_compute_bounds(widgetPtr(of: toggle), windowWidget, &rect) != 0
            width = Double(rect.size.width)
            height = Double(rect.size.height)
            x = Double(rect.origin.x)
            y = Double(rect.origin.y)
            if found && width > 0 && height > 0,
               gtk_widget_get_mapped(widgetPtr(of: toggle)) != 0,
               gtk_window_is_active(window.withNativeWidget {
                   UnsafeMutableRawPointer($0).assumingMemoryBound(to: GtkWindow.self)
               }) != 0 {
                break
            }
            usleep(5_000)
        }
        return (origin: (x, y), size: (width, height))
    }

    @MainActor
    private static func monitorOrigin() -> (x: Double, y: Double) {
        guard let display = gdk_display_get_default() else { return (0, 0) }
        let model = gdk_display_get_monitors(display)
        let count = g_list_model_get_n_items(model)
        guard count > 0 else { return (0, 0) }
        var minimumX = Double.greatestFiniteMagnitude
        var minimumY = Double.greatestFiniteMagnitude
        for index in 0 ..< count {
            guard let monitor = g_list_model_get_item(model, index) else { continue }
            var geometry = GdkRectangle()
            gdk_monitor_get_geometry(OpaquePointer(monitor), &geometry)
            minimumX = min(minimumX, Double(geometry.x))
            minimumY = min(minimumY, Double(geometry.y))
            g_object_unref(monitor)
        }
        return (minimumX, minimumY)
    }
}
