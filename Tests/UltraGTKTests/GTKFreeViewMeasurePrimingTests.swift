// UltraGTK FreeView nested-measure lifecycle regression.
// Ordinary tests stay display-light; M01-M12 are reserved for the explicit real-Wayland material gate.

import Foundation
import XCTest
import UltraCGTK
import UltraGTK
import UltraGTKBridge
#if os(Linux)
    import Glibc
#endif

private enum FreeViewMeasureAxis {
    case horizontal
    case vertical
}

private struct FreeViewMeasureValue {
    let minimum: Int32
    let natural: Int32
}

private struct FreeViewDiagnosticRecord {
    let domain: String
    let level: Int32
    let message: String

    var isWarning: Bool { level & G_LOG_LEVEL_WARNING.rawValue != 0 }
    var isCritical: Bool { level & G_LOG_LEVEL_CRITICAL.rawValue != 0 }
}

/// GLib can invoke the classic logger off the main thread, so every access is lock-protected.
private final class FreeViewDiagnosticSink: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [FreeViewDiagnosticRecord] = []

    var records: [FreeViewDiagnosticRecord] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func record(_ value: FreeViewDiagnosticRecord) {
        lock.lock()
        storage.append(value)
        lock.unlock()
    }

    func reset() {
        lock.lock()
        storage.removeAll()
        lock.unlock()
    }
}

private let freeViewDiagnosticMaskValue =
    G_LOG_LEVEL_WARNING.rawValue | G_LOG_LEVEL_CRITICAL.rawValue
private let freeViewDiagnosticMask = GLogLevelFlags(rawValue: freeViewDiagnosticMaskValue)
private let freeViewDiagnosticDomains: [String?] = [nil, "GLib", "Gtk", "Gdk", "GLib-GObject"]

private let freeViewDiagnosticLogHandler: GLogFunc = { domain, level, message, userData in
    guard let userData, level.rawValue & freeViewDiagnosticMaskValue != 0 else { return }
    let sink = Unmanaged<FreeViewDiagnosticSink>.fromOpaque(userData).takeUnretainedValue()
    sink.record(
        FreeViewDiagnosticRecord(
            domain: domain.map { String(cString: $0) } ?? "<default>",
            level: level.rawValue,
            message: message.map { String(cString: $0) } ?? "<nil>"
        )
    )
}

@MainActor
private final class FreeViewDiagnosticCapture {
    let sink = FreeViewDiagnosticSink()
    private var handlers: [(domain: String?, id: UInt32)] = []
    private var closed = false

    init() {
        for domain in freeViewDiagnosticDomains {
            handlers.append(
                (
                    domain,
                    g_log_set_handler(
                        domain,
                        freeViewDiagnosticMask,
                        freeViewDiagnosticLogHandler,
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

/// GLib's default structured writer sends records to descriptor 2 only without JOURNAL_STREAM.
private final class FreeViewStderrCapture {
    private let path = NSTemporaryDirectory() + "/ultragtk-freeview-measure-\(UUID().uuidString).log"
    private var savedDescriptor: Int32 = -1
    private var isActive = false

    @discardableResult
    func start() -> Bool {
        guard !isActive else { return true }
        fflush(nil)
        let descriptor = open(path, O_WRONLY | O_CREAT | O_TRUNC, mode_t(0o644))
        guard descriptor >= 0 else { return false }
        savedDescriptor = dup(2)
        guard savedDescriptor >= 0 else {
            close(descriptor)
            return false
        }
        guard dup2(descriptor, 2) >= 0 else {
            close(descriptor)
            close(savedDescriptor)
            savedDescriptor = -1
            return false
        }
        close(descriptor)
        isActive = true
        return true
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
    }

    deinit {
        stop()
        try? FileManager.default.removeItem(atPath: path)
    }

    func mark() -> Int {
        fflush(nil)
        return (try? Data(contentsOf: URL(fileURLWithPath: path)).count) ?? 0
    }

    func text(after offset: Int) -> String {
        fflush(nil)
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)), data.count > offset else {
            return ""
        }
        return String(decoding: data.dropFirst(offset), as: UTF8.self)
    }

    func allText() -> String {
        fflush(nil)
        let data = (try? Data(contentsOf: URL(fileURLWithPath: path))) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }
}

private struct FreeViewDiagnosticObservation {
    let classicRecords: [FreeViewDiagnosticRecord]
    let stderrText: String

    var classicWarnings: [FreeViewDiagnosticRecord] { classicRecords.filter(\.isWarning) }
    var classicCriticals: [FreeViewDiagnosticRecord] { classicRecords.filter(\.isCritical) }
    var stderrWarnings: [String] { stderrText.split(separator: "\n").map(String.init).filter { $0.contains("WARNING") } }
    var stderrCriticals: [String] { stderrText.split(separator: "\n").map(String.init).filter { $0.contains("CRITICAL") } }
    var isZero: Bool {
        classicWarnings.isEmpty && classicCriticals.isEmpty && stderrWarnings.isEmpty && stderrCriticals.isEmpty
    }

    var summary: String {
        let messages = classicRecords.map { "\($0.domain):\($0.message)" }.joined(separator: " | ")
        let stderr = stderrText.replacingOccurrences(of: "\n", with: "\\n")
        return "classicWarnings=\(classicWarnings.count) classicCriticals=\(classicCriticals.count) stderrWarnings=\(stderrWarnings.count) stderrCriticals=\(stderrCriticals.count) classicMessages=[\(messages)] stderr=[\(stderr)]"
    }
}

private struct FreeViewMaterialRow {
    let id: String
    let key: String
    let passed: Bool
    let detail: String

    var line: String { "\(id) \(key)=\(passed ? "PASS" : "FAIL") \(detail)" }
}

@MainActor
private func freeViewNativeWidget(_ view: GTKView) -> UnsafeMutablePointer<GtkWidget> {
    view.withNativeWidget { pointer in
        UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: GtkWidget.self)
    }
}

@MainActor
private func freeViewMeasure(_ view: GTKView, axis: FreeViewMeasureAxis) -> FreeViewMeasureValue {
    var minimum: Int32 = -1
    var natural: Int32 = -1
    let orientation = axis == .horizontal ? GTK_ORIENTATION_HORIZONTAL : GTK_ORIENTATION_VERTICAL
    gtk_widget_measure(
        freeViewNativeWidget(view),
        orientation,
        -1,
        &minimum,
        &natural,
        nil,
        nil
    )
    return FreeViewMeasureValue(minimum: minimum, natural: natural)
}

@MainActor
private func freeViewInstallEdges(
    in parent: GTKFreeView,
    target: GTKView,
    horizontalPadding: Double,
    verticalPadding: Double
) throws -> [GTKConstraintHandle] {
    [
        try GTKConstraint.install(
            in: parent,
            target: target,
            targetAttribute: .top,
            relation: .equal,
            source: parent,
            sourceAttribute: .top,
            constant: verticalPadding,
            nativeStrength: .required
        ),
        try GTKConstraint.install(
            in: parent,
            target: target,
            targetAttribute: .leading,
            relation: .equal,
            source: parent,
            sourceAttribute: .leading,
            constant: horizontalPadding,
            nativeStrength: .required
        ),
        try GTKConstraint.install(
            in: parent,
            target: target,
            targetAttribute: .trailing,
            relation: .equal,
            source: parent,
            sourceAttribute: .trailing,
            constant: -horizontalPadding,
            nativeStrength: .required
        ),
        try GTKConstraint.install(
            in: parent,
            target: target,
            targetAttribute: .bottom,
            relation: .equal,
            source: parent,
            sourceAttribute: .bottom,
            constant: -verticalPadding,
            nativeStrength: .required
        ),
    ]
}

@MainActor
private func freeViewNativeModelCount(_ view: GTKFreeView) -> Int {
    guard let layoutManager = gtk_widget_get_layout_manager(freeViewNativeWidget(view)) else { return -1 }
    guard let model = gtk_constraint_layout_observe_constraints(
        OpaquePointer(UnsafeMutableRawPointer(layoutManager))
    ) else { return -1 }
    let count = Int(g_list_model_get_n_items(model))
    g_object_unref(UnsafeMutableRawPointer(model))
    return count
}

@MainActor
private func freeViewMainContextPump() {
    var iterations = 0
    while g_main_context_pending(nil) != 0 && iterations < 1000 {
        _ = g_main_context_iteration(nil, 0)
        iterations += 1
    }
    if let display = gdk_display_get_default() {
        gdk_display_flush(display)
    }
}

@MainActor
private func freeViewWaitForAllocation(_ view: GTKView, attempts: Int = 120) -> Bool {
    let widget = freeViewNativeWidget(view)
    for _ in 0..<attempts {
        freeViewMainContextPump()
        if gtk_widget_get_width(widget) > 0 && gtk_widget_get_height(widget) > 0 {
            return true
        }
        usleep(10_000)
    }
    return gtk_widget_get_width(widget) > 0 && gtk_widget_get_height(widget) > 0
}

@MainActor
private func freeViewMakeWindow(
    application: GTKApplication,
    root: GTKFreeView,
    title: String,
    width: Int32 = 420,
    height: Int32 = 300
) -> GTKWindow {
    let window = application.makeWindow()
    window.title = title
    window.setDefaultSize(width: width, height: height)
    window.setChild(root)
    return window
}

@MainActor
private func freeViewDestroyWindow(_ window: GTKWindow) {
    let pointer = UnsafeMutableRawPointer(freeViewNativeWidget(window))
        .assumingMemoryBound(to: GtkWindow.self)
    gtk_window_destroy(pointer)
    freeViewMainContextPump()
}

@MainActor
private func freeViewRootedIn(_ view: GTKView, window: GTKWindow) -> Bool {
    let root = gtk_widget_get_root(freeViewNativeWidget(view)).map { UnsafeRawPointer($0) }
    return root == UnsafeRawPointer(freeViewNativeWidget(window))
}

@MainActor
private func freeViewEmitStructuredWarningLiveness() {
    let provider = gtk_css_provider_new()
    gtk_css_provider_load_from_string(
        provider,
        "ultragtk-freeview-measure-liveness { this-is-not-a-gtk-property: 1px; }"
    )
    g_object_unref(provider)
}

@MainActor
private func freeViewEmitClassicCriticalLiveness() {
    _ = gtk_widget_get_parent(nil)
}

@MainActor
private func freeViewHasWarningMarker(_ text: String) -> Bool { text.contains("WARNING") }

@MainActor
private func freeViewHasCriticalMarker(_ text: String) -> Bool { text.contains("CRITICAL") }

@MainActor
private func freeViewExpectNoJournaldEnvironment(
    _ row: String,
    file: StaticString = #filePath,
    line: UInt = #line
) {
    XCTAssertNil(
        ProcessInfo.processInfo.environment["JOURNAL_STREAM"],
        "\(row) requires JOURNAL_STREAM unset so structured GLib records stay on descriptor 2",
        file: file,
        line: line
    )
}

@MainActor
private func freeViewProveStderrCriticalSensitivity(_ stderr: FreeViewStderrCapture) -> Bool {
    let mark = stderr.mark()
    freeViewEmitClassicCriticalLiveness()
    return freeViewHasCriticalMarker(stderr.text(after: mark))
}

@MainActor
private func freeViewDisplayClassName() -> String {
    guard let display = gdk_display_get_default() else { return "<none>" }
    let instance = UnsafeMutableRawPointer(display).assumingMemoryBound(to: GTypeInstance.self)
    guard let name = g_type_name_from_instance(instance) else { return "<unnamed>" }
    return String(cString: name)
}

@MainActor
private func freeViewNoInversion(_ values: [FreeViewMeasureValue]) -> Bool {
    values.allSatisfy { $0.minimum <= $0.natural }
}

@MainActor
private func freeViewDescribe(_ value: FreeViewMeasureValue) -> String {
    "min=\(value.minimum),nat=\(value.natural)"
}

@MainActor
private func freeViewEdgeHandlesAreRequired(_ handles: [GTKConstraintHandle]) -> Bool {
    handles.count == 4 && handles.allSatisfy { $0.isActive && $0.nativeStrength == Int(GTKConstraintNativeStrength.required.rawValue) }
}

final class GTKFreeViewMeasurePrimingTests: XCTestCase {
    func testOrdinaryFreeViewAndConstraintBehaviorRemainsUnpolluted() throws {
        MainActor.assumeIsolated {
            gtk_init()
            let parent = GTKFreeView()
            let child = GTKButton("ordinary")
            let originalPointer = freeViewNativeWidget(child)

            parent.append(child)
            XCTAssertTrue(parent.children.first === child)
            XCTAssertEqual(gtk_widget_get_parent(freeViewNativeWidget(child)), freeViewNativeWidget(parent))
            XCTAssertEqual(parent.constraintCount, 0)

            let handles = try! freeViewInstallEdges(
                in: parent,
                target: child,
                horizontalPadding: 10,
                verticalPadding: 10
            )
            XCTAssertTrue(freeViewEdgeHandlesAreRequired(handles))
            XCTAssertEqual(parent.constraintCount, 4)
            XCTAssertEqual(freeViewNativeModelCount(parent), 4)
            XCTAssertEqual(freeViewNativeWidget(child), originalPointer)

            let firstHandle = handles[0]
            let handleIdentity = ObjectIdentifier(firstHandle)
            try! firstHandle.update(constant: 12)
            XCTAssertTrue(firstHandle.isActive)
            XCTAssertEqual(ObjectIdentifier(firstHandle), handleIdentity)
            XCTAssertEqual(parent.constraintCount, 4)
            XCTAssertEqual(freeViewNativeModelCount(parent), 4)

            for handle in handles { handle.remove() }
            XCTAssertEqual(parent.constraintCount, 0)
            XCTAssertEqual(freeViewNativeModelCount(parent), 0)
            XCTAssertTrue(handles.allSatisfy { !$0.isActive })
            do {
                try firstHandle.update(constant: 13)
                XCTFail("an inactive handle must reject updates")
            } catch {
                XCTAssertEqual(error as? GTKConstraintError, .structuralConflict(.inactiveHandle))
            }

            parent.remove(child)
            XCTAssertTrue(parent.children.isEmpty)
            XCTAssertNil(gtk_widget_get_parent(freeViewNativeWidget(child)))
            XCTAssertEqual(freeViewNativeWidget(child), originalPointer)
            XCTAssertEqual(parent.constraintCount, 0)

            let plainView = GTKView()
            let box = GTKBox()
            XCTAssertEqual(ultra_gtk_is_constraint_view(freeViewNativeWidget(plainView)), 0)
            XCTAssertEqual(ultra_gtk_is_constraint_view(freeViewNativeWidget(box)), 0)
        }
    }

    func testFreeViewRejectsAnAlreadyParentedChildWithoutRetainingIt() {
        MainActor.assumeIsolated {
            gtk_init()
            let first = GTKFreeView()
            let second = GTKFreeView()
            let child = GTKButton("owned once")
            first.append(child)
            second.append(child)

            XCTAssertTrue(first.children.first === child)
            XCTAssertTrue(second.children.isEmpty)
            XCTAssertEqual(gtk_widget_get_parent(freeViewNativeWidget(child)), freeViewNativeWidget(first))
            XCTAssertEqual(first.constraintCount, 0)
            XCTAssertEqual(second.constraintCount, 0)
        }
    }

    /// One explicit-gate real-Wayland run owns the frozen M01-M12 material matrix.
    /// The XCTest entry remains nonisolated because Swift 6.3.3 cannot enumerate @MainActor throwing tests.
    func testM01ToM12RealWaylandMaterial() throws {
        guard ProcessInfo.processInfo.environment["ULTRAGTK_FREEVIEW_MEASURE_WAYLAND_MATERIAL"] == "1" else {
            throw XCTSkip(
                "ULTRAGTK_FREEVIEW_MEASURE_WAYLAND_MATERIAL is closed; M01-M12 require the explicit real-Wayland run"
            )
        }
        guard ProcessInfo.processInfo.environment["XDG_SESSION_TYPE"] == "wayland" else {
            throw XCTSkip("M01-M12 require XDG_SESSION_TYPE=wayland")
        }
        MainActor.assumeIsolated {
            Self.runWaylandMaterialRows()
        }
    }

    @MainActor
    private static func runWaylandMaterialRows() {
        gtk_init()
        let environment = ProcessInfo.processInfo.environment
        let sessionType = environment["XDG_SESSION_TYPE"] ?? "<unset>"
        let gdkBackend = environment["GDK_BACKEND"]
        let journalStream = environment["JOURNAL_STREAM"]
        let displayClass = freeViewDisplayClassName()
        let rows: (String, String, Bool, String) = (
            "M01",
            "realWaylandDiscriminator",
            sessionType == "wayland" && gdkBackend == nil && journalStream == nil
                && displayClass == "GdkWaylandDisplay",
            "session=\(sessionType) backend=\(gdkBackend ?? "<unset>") journal=\(journalStream ?? "<unset>") display=\(displayClass)"
        )
        var evidence: [FreeViewMaterialRow] = []
        func record(_ id: String, _ key: String, _ passed: Bool, _ detail: String) {
            let row = FreeViewMaterialRow(id: id, key: key, passed: passed, detail: detail)
            evidence.append(row)
            print("ULTRAGTK_FREEVIEW_MATERIAL \(row.line)")
        }
        record(rows.0, rows.1, rows.2, rows.3)

        freeViewExpectNoJournaldEnvironment("M01")
        let stderr = FreeViewStderrCapture()
        let stderrReady = stderr.start()
        XCTAssertTrue(stderrReady, "descriptor-2 capture must open before material execution")
        let stderrCriticalSensitivity = freeViewProveStderrCriticalSensitivity(stderr)
        let capture = FreeViewDiagnosticCapture()

        freeViewEmitStructuredWarningLiveness()
        freeViewEmitClassicCriticalLiveness()
        let livenessRecords = capture.sink.records
        let livenessStderr = stderr.text(after: 0)
        let diagnosticsLiveness = livenessRecords.contains(where: \.isCritical)
            && freeViewHasWarningMarker(livenessStderr)
            && stderrCriticalSensitivity
        capture.sink.reset()
        let candidateOverallMark = stderr.mark()

        var activated = false
        var quitCalled = false
        var appRunStatus: Int32 = -99
        var rowObservations: [FreeViewDiagnosticObservation] = []
        let application = GTKApplication(applicationID: "org.ultragtk.freeview.measure.alpha13.material", nonUnique: true)

        func beginDiagnosticRow() -> Int {
            capture.sink.reset()
            return stderr.mark()
        }

        func finishDiagnosticRow(_ mark: Int) -> FreeViewDiagnosticObservation {
            let value = FreeViewDiagnosticObservation(
                classicRecords: capture.sink.records,
                stderrText: stderr.text(after: mark)
            )
            rowObservations.append(value)
            return value
        }

        func makeNestedFixture(
            application: GTKApplication,
            label: String,
            horizontalPadding: Double = 10,
            verticalPadding: Double = 10,
            installInnerEdges: Bool = true
        ) throws -> (window: GTKWindow, outer: GTKFreeView, inner: GTKFreeView, button: GTKButton, outerEdges: [GTKConstraintHandle], innerEdges: [GTKConstraintHandle]) {
            let outer = GTKFreeView()
            let inner = GTKFreeView()
            let button = GTKButton(label)
            outer.append(inner)
            inner.append(button)
            let outerEdges = try freeViewInstallEdges(in: outer, target: inner, horizontalPadding: 0, verticalPadding: 0)
            let innerEdges = installInnerEdges
                ? try freeViewInstallEdges(in: inner, target: button, horizontalPadding: horizontalPadding, verticalPadding: verticalPadding)
                : []
            let window = freeViewMakeWindow(application: application, root: outer, title: "UltraGTK FreeView measure \(label)")
            return (window, outer, inner, button, outerEdges, innerEdges)
        }

        func sample(_ outer: GTKFreeView, _ inner: GTKFreeView, _ button: GTKButton) -> (outerH: FreeViewMeasureValue, outerV: FreeViewMeasureValue, innerH: FreeViewMeasureValue, innerV: FreeViewMeasureValue, buttonH: FreeViewMeasureValue, buttonV: FreeViewMeasureValue) {
            (
                freeViewMeasure(outer, axis: .horizontal),
                freeViewMeasure(outer, axis: .vertical),
                freeViewMeasure(inner, axis: .horizontal),
                freeViewMeasure(inner, axis: .vertical),
                freeViewMeasure(button, axis: .horizontal),
                freeViewMeasure(button, axis: .vertical)
            )
        }

        _ = application.onActivate { activatedApplication in
            activated = true
            defer {
                quitCalled = true
                activatedApplication.quit()
            }

            // M02/M03 — first real map of window -> outer FreeView -> inner FreeView -> button.
            var firstMapInvariantDetails = "<not-run>"
            var firstOuterCount = -1
            var firstInnerCount = -1
            var firstOuterModelCount = -1
            var firstInnerModelCount = -1
            var firstEdgesPass = false
            do {
                let fixture = try makeNestedFixture(application: activatedApplication, label: "short")
                let mark = beginDiagnosticRow()
                fixture.window.present()
                let mapped = freeViewWaitForAllocation(fixture.window)
                freeViewMainContextPump()
                let measured = sample(fixture.outer, fixture.inner, fixture.button)
                let hierarchyPass = mapped
                    && gtk_widget_get_parent(freeViewNativeWidget(fixture.outer)) == freeViewNativeWidget(fixture.window)
                    && gtk_widget_get_parent(freeViewNativeWidget(fixture.inner)) == freeViewNativeWidget(fixture.outer)
                    && gtk_widget_get_parent(freeViewNativeWidget(fixture.button)) == freeViewNativeWidget(fixture.inner)
                    && freeViewRootedIn(fixture.button, window: fixture.window)
                firstEdgesPass = freeViewEdgeHandlesAreRequired(fixture.innerEdges)
                    && freeViewEdgeHandlesAreRequired(fixture.outerEdges)
                firstOuterCount = fixture.outer.constraintCount
                firstInnerCount = fixture.inner.constraintCount
                firstOuterModelCount = freeViewNativeModelCount(fixture.outer)
                firstInnerModelCount = freeViewNativeModelCount(fixture.inner)
                let observation = finishDiagnosticRow(mark)
                firstMapInvariantDetails = "mapped=\(mapped) hierarchy=\(hierarchyPass) innerH[\(freeViewDescribe(measured.innerH))] innerV[\(freeViewDescribe(measured.innerV))] outerH[\(freeViewDescribe(measured.outerH))] outerV[\(freeViewDescribe(measured.outerV))] buttonH[\(freeViewDescribe(measured.buttonH))] buttonV[\(freeViewDescribe(measured.buttonV))] \(observation.summary)"
                record(
                    "M02",
                    "nestedFirstPresentationHasNoDiagnostics",
                    observation.isZero && hierarchyPass && firstEdgesPass,
                    firstMapInvariantDetails
                )
                let naturalPass = freeViewNoInversion([measured.outerH, measured.outerV, measured.innerH, measured.innerV])
                    && measured.innerH.natural == measured.buttonH.natural + 20
                    && measured.innerV.natural == measured.buttonV.natural + 20
                    && measured.outerH.natural == measured.innerH.natural
                    && measured.outerV.natural == measured.innerV.natural
                record(
                    "M03",
                    "initialNaturalSizeEqualsButtonPlusPaddingWithoutInversion",
                    naturalPass && observation.isZero,
                    firstMapInvariantDetails
                )
                freeViewDestroyWindow(fixture.window)
                firstOuterCount = fixture.outer.constraintCount
                firstInnerCount = fixture.inner.constraintCount
                firstOuterModelCount = freeViewNativeModelCount(fixture.outer)
                firstInnerModelCount = freeViewNativeModelCount(fixture.inner)
            } catch {
                firstMapInvariantDetails = "setup-or-measure-error=\(error)"
                record("M02", "nestedFirstPresentationHasNoDiagnostics", false, firstMapInvariantDetails)
                record("M03", "initialNaturalSizeEqualsButtonPlusPaddingWithoutInversion", false, firstMapInvariantDetails)
            }

            // M04 — natural width follows short -> long -> short without a request floor.
            var dynamicPass = false
            var dynamicDetails = "<not-run>"
            do {
                let fixture = try makeNestedFixture(application: activatedApplication, label: "Go")
                fixture.window.present()
                let mapped = freeViewWaitForAllocation(fixture.window)
                let shortBefore = sample(fixture.outer, fixture.inner, fixture.button)
                let mark = beginDiagnosticRow()
                fixture.button.label = "A deliberately long button label that must expand natural width"
                gtk_widget_queue_resize(freeViewNativeWidget(fixture.button))
                freeViewMainContextPump()
                let longValue = sample(fixture.outer, fixture.inner, fixture.button)
                fixture.button.label = "Go"
                gtk_widget_queue_resize(freeViewNativeWidget(fixture.button))
                freeViewMainContextPump()
                let shortAfter = sample(fixture.outer, fixture.inner, fixture.button)
                freeViewDestroyWindow(fixture.window)
                let observation = finishDiagnosticRow(mark)
                dynamicPass = mapped
                    && longValue.innerH.natural > shortBefore.innerH.natural
                    && shortAfter.innerH.natural == shortBefore.innerH.natural
                    && shortAfter.innerH.natural == shortAfter.buttonH.natural + 20
                    && observation.isZero
                dynamicDetails = "mapped=\(mapped) short=\(shortBefore.innerH.natural) long=\(longValue.innerH.natural) longChild=\(longValue.buttonH.natural) shortAgain=\(shortAfter.innerH.natural) childShort=\(shortAfter.buttonH.natural) \(observation.summary)"
            } catch {
                dynamicDetails = "setup-or-measure-error=\(error)"
            }
            record("M04", "shortLongShortNaturalSizing", dynamicPass, dynamicDetails)

            // M05 — attach a detached, already-constrained nested subtree to a rooted host.
            var lateAddPass = false
            var lateAddDetails = "<not-run>"
            do {
                let detachedInner = GTKFreeView()
                let detachedButton = GTKButton("late nested child")
                detachedInner.append(detachedButton)
                let detachedEdges = try freeViewInstallEdges(
                    in: detachedInner,
                    target: detachedButton,
                    horizontalPadding: 10,
                    verticalPadding: 10
                )
                let outer = GTKFreeView()
                let placeholder = GTKButton("existing rooted child")
                outer.append(placeholder)
                let placeholderEdges = try freeViewInstallEdges(
                    in: outer,
                    target: placeholder,
                    horizontalPadding: 0,
                    verticalPadding: 0
                )
                let window = freeViewMakeWindow(application: activatedApplication, root: outer, title: "late rooted child")
                window.present()
                let mapped = freeViewWaitForAllocation(window)
                _ = freeViewMeasure(outer, axis: .horizontal)
                let mark = beginDiagnosticRow()
                outer.append(detachedInner)
                freeViewMainContextPump()
                let outerH = freeViewMeasure(outer, axis: .horizontal)
                let outerV = freeViewMeasure(outer, axis: .vertical)
                let innerH = freeViewMeasure(detachedInner, axis: .horizontal)
                let innerV = freeViewMeasure(detachedInner, axis: .vertical)
                let childH = freeViewMeasure(detachedButton, axis: .horizontal)
                let childV = freeViewMeasure(detachedButton, axis: .vertical)
                let rooted = freeViewRootedIn(detachedButton, window: window)
                let hierarchy = gtk_widget_get_parent(freeViewNativeWidget(detachedInner)) == freeViewNativeWidget(outer)
                    && gtk_widget_get_parent(freeViewNativeWidget(detachedButton)) == freeViewNativeWidget(detachedInner)
                freeViewDestroyWindow(window)
                let observation = finishDiagnosticRow(mark)
                lateAddPass = mapped && rooted && hierarchy && freeViewEdgeHandlesAreRequired(detachedEdges)
                    && freeViewEdgeHandlesAreRequired(placeholderEdges)
                    && innerH.natural == childH.natural + 20
                    && innerV.natural == childV.natural + 20
                    && observation.isZero
                lateAddDetails = "mapped=\(mapped) rooted=\(rooted) hierarchy=\(hierarchy) outerH[\(freeViewDescribe(outerH))] outerV[\(freeViewDescribe(outerV))] innerH[\(freeViewDescribe(innerH))] childH[\(freeViewDescribe(childH))] innerV[\(freeViewDescribe(innerV))] childV[\(freeViewDescribe(childV))] \(observation.summary)"
            } catch {
                lateAddDetails = "setup-or-measure-error=\(error)"
            }
            record("M05", "lateRootedNestedChildAdd", lateAddPass, lateAddDetails)

            // M06 — real GTKFreeView.remove tears down a rooted constrained child before replacement.
            var childSwapPass = false
            var childSwapDetails = "<not-run>"
            do {
                let fixture = try makeNestedFixture(application: activatedApplication, label: "old child")
                fixture.window.present()
                let mapped = freeViewWaitForAllocation(fixture.window)
                let beforeRemoval = sample(fixture.outer, fixture.inner, fixture.button)
                let mark = beginDiagnosticRow()
                fixture.inner.remove(fixture.button)
                let oldDetached = gtk_widget_get_parent(freeViewNativeWidget(fixture.button)) == nil
                    && fixture.inner.children.isEmpty
                    && fixture.inner.constraintCount == 0
                    && fixture.innerEdges.allSatisfy { !$0.isActive }
                let emptyOuterH = freeViewMeasure(fixture.outer, axis: .horizontal)
                let emptyOuterV = freeViewMeasure(fixture.outer, axis: .vertical)
                let emptyInnerH = freeViewMeasure(fixture.inner, axis: .horizontal)
                let emptyInnerV = freeViewMeasure(fixture.inner, axis: .vertical)
                let staleChildCleared = emptyInnerH.natural < beforeRemoval.innerH.natural
                    && emptyInnerV.natural < beforeRemoval.innerV.natural
                let replacement = GTKButton("replacement with a different natural width")
                fixture.inner.append(replacement)
                let replacementEdges = try freeViewInstallEdges(
                    in: fixture.inner,
                    target: replacement,
                    horizontalPadding: 10,
                    verticalPadding: 10
                )
                freeViewMainContextPump()
                let outerH = freeViewMeasure(fixture.outer, axis: .horizontal)
                let outerV = freeViewMeasure(fixture.outer, axis: .vertical)
                let innerH = freeViewMeasure(fixture.inner, axis: .horizontal)
                let innerV = freeViewMeasure(fixture.inner, axis: .vertical)
                let childH = freeViewMeasure(replacement, axis: .horizontal)
                let childV = freeViewMeasure(replacement, axis: .vertical)
                let replacementAttached = fixture.inner.children.count == 1
                    && fixture.inner.children.first === replacement
                    && gtk_widget_get_parent(freeViewNativeWidget(replacement)) == freeViewNativeWidget(fixture.inner)
                freeViewDestroyWindow(fixture.window)
                let observation = finishDiagnosticRow(mark)
                childSwapPass = mapped && oldDetached && staleChildCleared && replacementAttached
                    && freeViewEdgeHandlesAreRequired(replacementEdges)
                    && fixture.inner.constraintCount == 4
                    && innerH.natural == childH.natural + 20
                    && innerV.natural == childV.natural + 20
                    && observation.isZero
                childSwapDetails = "mapped=\(mapped) oldDetached=\(oldDetached) staleChildCleared=\(staleChildCleared) emptyOuterH[\(freeViewDescribe(emptyOuterH))] emptyOuterV[\(freeViewDescribe(emptyOuterV))] emptyInnerH[\(freeViewDescribe(emptyInnerH))] emptyInnerV[\(freeViewDescribe(emptyInnerV))] replacementAttached=\(replacementAttached) outerH[\(freeViewDescribe(outerH))] outerV[\(freeViewDescribe(outerV))] innerH[\(freeViewDescribe(innerH))] childH[\(freeViewDescribe(childH))] innerV[\(freeViewDescribe(innerV))] childV[\(freeViewDescribe(childV))] count=\(fixture.inner.constraintCount) \(observation.summary)"
            } catch {
                childSwapDetails = "setup-or-measure-error=\(error)"
            }
            record("M06", "rootedConstrainedChildRemoveAndReplacement", childSwapPass, childSwapDetails)

            // M07 — rooted constraint creation after a real presentation.
            var rootedCreatePass = false
            var rootedCreateDetails = "<not-run>"
            do {
                let fixture = try makeNestedFixture(
                    application: activatedApplication,
                    label: "rooted create",
                    installInnerEdges: false
                )
                fixture.window.present()
                let mapped = freeViewWaitForAllocation(fixture.window)
                _ = freeViewMeasure(fixture.outer, axis: .horizontal)
                let mark = beginDiagnosticRow()
                let handles = try freeViewInstallEdges(
                    in: fixture.inner,
                    target: fixture.button,
                    horizontalPadding: 10,
                    verticalPadding: 10
                )
                freeViewMainContextPump()
                let outerH = freeViewMeasure(fixture.outer, axis: .horizontal)
                let outerV = freeViewMeasure(fixture.outer, axis: .vertical)
                let innerH = freeViewMeasure(fixture.inner, axis: .horizontal)
                let innerV = freeViewMeasure(fixture.inner, axis: .vertical)
                let childH = freeViewMeasure(fixture.button, axis: .horizontal)
                let childV = freeViewMeasure(fixture.button, axis: .vertical)
                let rooted = freeViewRootedIn(fixture.button, window: fixture.window)
                freeViewDestroyWindow(fixture.window)
                let observation = finishDiagnosticRow(mark)
                rootedCreatePass = mapped && rooted && freeViewEdgeHandlesAreRequired(handles)
                    && fixture.inner.constraintCount == 4
                    && innerH.natural == childH.natural + 20
                    && innerV.natural == childV.natural + 20
                    && outerH.natural == innerH.natural
                    && outerV.natural == innerV.natural
                    && observation.isZero
                rootedCreateDetails = "mapped=\(mapped) rooted=\(rooted) count=\(fixture.inner.constraintCount) outerH[\(freeViewDescribe(outerH))] outerV[\(freeViewDescribe(outerV))] innerH[\(freeViewDescribe(innerH))] childH[\(freeViewDescribe(childH))] innerV[\(freeViewDescribe(innerV))] childV[\(freeViewDescribe(childV))] \(observation.summary)"
            } catch {
                rootedCreateDetails = "setup-or-measure-error=\(error)"
            }
            record("M07", "rootedConstraintCreate", rootedCreatePass, rootedCreateDetails)

            // M08 — replacing a rooted REQUIRED edge updates natural measurement without changing count.
            var rootedReplacePass = false
            var rootedReplaceDetails = "<not-run>"
            do {
                let fixture = try makeNestedFixture(application: activatedApplication, label: "rooted replace")
                fixture.window.present()
                let mapped = freeViewWaitForAllocation(fixture.window)
                _ = sample(fixture.outer, fixture.inner, fixture.button)
                let leading = fixture.innerEdges[1]
                let handleIdentity = ObjectIdentifier(leading)
                let mark = beginDiagnosticRow()
                try leading.update(constant: 14)
                freeViewMainContextPump()
                let measured = sample(fixture.outer, fixture.inner, fixture.button)
                freeViewDestroyWindow(fixture.window)
                let observation = finishDiagnosticRow(mark)
                rootedReplacePass = mapped && leading.isActive
                    && ObjectIdentifier(leading) == handleIdentity
                    && leading.nativeStrength == Int(GTKConstraintNativeStrength.required.rawValue)
                    && fixture.inner.constraintCount == 4
                    && measured.innerH.natural == measured.buttonH.natural + 24
                    && measured.innerV.natural == measured.buttonV.natural + 20
                    && measured.outerH.natural == measured.innerH.natural
                    && measured.outerV.natural == measured.innerV.natural
                    && observation.isZero
                rootedReplaceDetails = "mapped=\(mapped) active=\(leading.isActive) count=\(fixture.inner.constraintCount) outerH[\(freeViewDescribe(measured.outerH))] outerV[\(freeViewDescribe(measured.outerV))] innerH[\(freeViewDescribe(measured.innerH))] buttonH[\(freeViewDescribe(measured.buttonH))] innerV[\(freeViewDescribe(measured.innerV))] buttonV[\(freeViewDescribe(measured.buttonV))] \(observation.summary)"
            } catch {
                rootedReplaceDetails = "setup-or-measure-error=\(error)"
            }
            record("M08", "rootedConstraintReplace", rootedReplacePass, rootedReplaceDetails)

            // M09 — standalone rooted handle removal primes only after successful detach.
            var rootedRemovePass = false
            var rootedRemoveDetails = "<not-run>"
            do {
                let fixture = try makeNestedFixture(application: activatedApplication, label: "rooted remove")
                let widthHandle = try GTKConstraint.install(
                    in: fixture.inner,
                    target: fixture.button,
                    targetAttribute: .width,
                    relation: .equal,
                    constant: 180,
                    nativeStrength: .required
                )
                fixture.window.present()
                let mapped = freeViewWaitForAllocation(fixture.window)
                _ = sample(fixture.outer, fixture.inner, fixture.button)
                let before = freeViewMeasure(fixture.inner, axis: .horizontal)
                let mark = beginDiagnosticRow()
                widthHandle.remove()
                freeViewMainContextPump()
                let outerH = freeViewMeasure(fixture.outer, axis: .horizontal)
                let outerV = freeViewMeasure(fixture.outer, axis: .vertical)
                let after = freeViewMeasure(fixture.inner, axis: .horizontal)
                let child = freeViewMeasure(fixture.button, axis: .horizontal)
                let countAfter = fixture.inner.constraintCount
                let modelCountAfter = freeViewNativeModelCount(fixture.inner)
                var inactiveUpdateRejected = false
                do {
                    try widthHandle.update(constant: 200)
                } catch let error as GTKConstraintError {
                    inactiveUpdateRejected = error == .structuralConflict(.inactiveHandle)
                } catch {}
                freeViewDestroyWindow(fixture.window)
                let observation = finishDiagnosticRow(mark)
                rootedRemovePass = mapped && !widthHandle.isActive
                    && countAfter == 4 && modelCountAfter == 4 && inactiveUpdateRejected
                    && before.natural > after.natural
                    && after.natural == child.natural + 20
                    && observation.isZero
                rootedRemoveDetails = "mapped=\(mapped) before[\(freeViewDescribe(before))] outerAfter[\(freeViewDescribe(outerH))]x[\(freeViewDescribe(outerV))] after[\(freeViewDescribe(after))] child[\(freeViewDescribe(child))] active=\(widthHandle.isActive) count=\(countAfter) modelCount=\(modelCountAfter) inactiveUpdateRejected=\(inactiveUpdateRejected) \(observation.summary)"
            } catch {
                rootedRemoveDetails = "setup-or-measure-error=\(error)"
            }
            record("M09", "rootedStandaloneConstraintRemoveAndInactiveHandle", rootedRemovePass, rootedRemoveDetails)

            // M10 — parent-owned REQUIRED constraints keep the outer allocation exactly 240x160.
            var hardAllocationPass = false
            var hardAllocationDetails = "<not-run>"
            do {
                let fixtureRoot = GTKFreeView()
                let outer = GTKFreeView()
                let inner = GTKFreeView()
                let button = GTKButton("hard allocation")
                fixtureRoot.append(outer)
                outer.append(inner)
                inner.append(button)
                let fixtureHandles = try [
                    GTKConstraint.install(in: fixtureRoot, target: outer, targetAttribute: .width, relation: .equal, constant: 240, nativeStrength: .required),
                    GTKConstraint.install(in: fixtureRoot, target: outer, targetAttribute: .height, relation: .equal, constant: 160, nativeStrength: .required),
                    GTKConstraint.install(in: fixtureRoot, target: outer, targetAttribute: .top, relation: .equal, source: fixtureRoot, sourceAttribute: .top, nativeStrength: .required),
                    GTKConstraint.install(in: fixtureRoot, target: outer, targetAttribute: .leading, relation: .equal, source: fixtureRoot, sourceAttribute: .leading, nativeStrength: .required),
                ]
                let outerEdges = try freeViewInstallEdges(in: outer, target: inner, horizontalPadding: 0, verticalPadding: 0)
                let innerEdges = try freeViewInstallEdges(in: inner, target: button, horizontalPadding: 10, verticalPadding: 10)
                let window = freeViewMakeWindow(
                    application: activatedApplication,
                    root: fixtureRoot,
                    title: "hard 240x160 allocation",
                    width: 320,
                    height: 240
                )
                let mark = beginDiagnosticRow()
                window.present()
                let mapped = freeViewWaitForAllocation(window)
                var polls = 0
                while polls < 120 && (gtk_widget_get_width(freeViewNativeWidget(outer)) != 240
                    || gtk_widget_get_height(freeViewNativeWidget(outer)) != 160) {
                    freeViewMainContextPump()
                    usleep(10_000)
                    polls += 1
                }
                let width = gtk_widget_get_width(freeViewNativeWidget(outer))
                let height = gtk_widget_get_height(freeViewNativeWidget(outer))
                let allocated = width == 240 && height == 160
                freeViewDestroyWindow(window)
                let observation = finishDiagnosticRow(mark)
                hardAllocationPass = mapped && allocated
                    && freeViewEdgeHandlesAreRequired(outerEdges)
                    && freeViewEdgeHandlesAreRequired(innerEdges)
                    && fixtureHandles.count == 4
                    && observation.isZero
                hardAllocationDetails = "mapped=\(mapped) size=\(width)x\(height) polls=\(polls) rootCount=\(fixtureRoot.constraintCount) outerCount=\(outer.constraintCount) innerCount=\(inner.constraintCount) \(observation.summary)"
            } catch {
                hardAllocationDetails = "setup-or-measure-error=\(error)"
            }
            record("M10", "hardRequiredOuterAllocationRemains240x160", hardAllocationPass, hardAllocationDetails)

            // The first-map fixture's public count and native model contain only its eight actual edge constraints.
            let constraintCountPass = firstOuterCount == 4 && firstInnerCount == 4
                && firstOuterModelCount == 4 && firstInnerModelCount == 4 && firstEdgesPass
            record(
                "M11",
                "externalConstraintCountHasNoPrimingPollution",
                constraintCountPass,
                "outerCount=\(firstOuterCount) innerCount=\(firstInnerCount) outerModel=\(firstOuterModelCount) innerModel=\(firstInnerModelCount) edgeHandlesRequired=\(firstEdgesPass) actualTotal=\(firstOuterCount + firstInnerCount)"
            )
        }

        appRunStatus = application.run()
        capture.finish()
        stderr.stop()
        let overallCandidateText = stderr.text(after: candidateOverallMark)
        let overallRecords = rowObservations.flatMap(\.classicRecords)
        let overallDiagnosticsZero = overallRecords.allSatisfy { !$0.isWarning && !$0.isCritical }
            && !freeViewHasWarningMarker(overallCandidateText)
            && !freeViewHasCriticalMarker(overallCandidateText)
        let livenessPass = diagnosticsLiveness
        let quitPass = activated && quitCalled && appRunStatus == 0
        record(
            "M12",
            "diagnosticWitnessLivenessAndDeterministicCleanQuit",
            livenessPass && quitPass,
            "liveness=\(livenessPass) classicCriticalWitnesses=\(livenessRecords.filter(\.isCritical).count) stderrWarningWitness=\(freeViewHasWarningMarker(livenessStderr)) stderrCriticalSensitivity=\(stderrCriticalSensitivity) activated=\(activated) quitCalled=\(quitCalled) runStatus=\(appRunStatus) overallCandidateDiagnosticsZero=\(overallDiagnosticsZero)"
        )

        print("ULTRAGTK_FREEVIEW_MATERIAL_DETAIL display=\(displayClass) session=\(sessionType) backend=\(gdkBackend ?? "<unset>") journal=\(journalStream ?? "<unset>") rows=\(evidence.count) runStatus=\(appRunStatus)")
        print("ULTRAGTK_FREEVIEW_MATERIAL_STDERR_BEGIN")
        print(stderr.allText().isEmpty ? "<none>" : stderr.allText())
        print("ULTRAGTK_FREEVIEW_MATERIAL_STDERR_END")
        let failures = evidence.filter { !$0.passed }
        XCTAssertTrue(failures.isEmpty, "M01-M12 failures:\n\(failures.map(\.line).joined(separator: "\n"))")
        XCTAssertEqual(evidence.count, 12, "every M01-M12 row must be emitted")
        XCTAssertEqual(appRunStatus, 0, "the material application must terminate cleanly")
        XCTAssertTrue(activated && quitCalled, "the application must quit through the test-controlled path")
    }
}
