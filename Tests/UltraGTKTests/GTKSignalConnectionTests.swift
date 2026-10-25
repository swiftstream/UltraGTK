import Foundation
import UltraCGTK
import UltraGTKBridge
import XCTest
@testable import UltraGTK

private func compileNonisolatedGTKSignalDisconnect(
    _ connection: GTKSignalConnection
) {
    connection.disconnect()
}

private final class GTKSignalTestCounter: @unchecked Sendable {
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

private final class GTKSignalFakeBridge: GTKMainLoopBridgeControlling, @unchecked Sendable {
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

private final class GTKSignalDiagnosticsBox: @unchecked Sendable {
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

private final class GTKSignalHeldOperation: @unchecked Sendable {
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

private final class GTKSignalRejectThenAccept: @unchecked Sendable {
    private let lock = NSLock()
    private var rejectNext = true
    private let holder: GTKSignalHeldOperation

    init(holder: GTKSignalHeldOperation) {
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

private final class GTKSignalTextCapture: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String] = []

    var values: [String] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func append(_ value: String) {
        lock.lock()
        storage.append(value)
        lock.unlock()
    }
}

private final class GTKSignalValueCapture: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [Double] = []

    var values: [Double] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func append(_ value: Double) {
        lock.lock()
        storage.append(value)
        lock.unlock()
    }
}

final class GTKSignalConnectionTests: XCTestCase {
    override func setUp() {
        super.setUp()
        gtk_init()
    }

    private func runtime() -> GTKMainActorRuntime {
        let runtime = GTKMainActorRuntime(bridge: GTKSignalFakeBridge())
        XCTAssertTrue(runtime.install())
        return runtime
    }

    @MainActor
    private func button() -> GTKButton {
        GTKButton("signal-test")
    }

    @MainActor
    private func entry() -> GTKEntry {
        GTKEntry()
    }

    @MainActor
    private func connect(
        button: GTKButton,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable () -> Void
    ) -> GTKSignalConnection? {
        GTKSignalConnection.connectClicked(to: button, runtime: runtime, callback: callback)
    }

    @MainActor
    private func connectForTesting(
        button: GTKButton,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable () -> Void,
        submitter: GTKSignalOperationSubmitter? = nil,
        diagnostics: OpaquePointer? = nil
    ) -> GTKSignalConnection? {
        GTKSignalConnection._connectClickedForTesting(
            button: button,
            runtime: runtime,
            callback: callback,
            submitter: submitter,
            diagnostics: diagnostics
        )
    }

    @MainActor
    private func connectChangedForTesting(
        entry: GTKEntry,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable () -> Void,
        submitter: GTKSignalOperationSubmitter? = nil,
        diagnostics: OpaquePointer? = nil
    ) -> GTKSignalConnection? {
        GTKSignalConnection._connectChangedForTesting(
            entry: entry,
            runtime: runtime,
            callback: callback,
            submitter: submitter,
            diagnostics: diagnostics
        )
    }

    @MainActor
    private func emitClicked(_ button: GTKButton) {
        button.withNativeWidget { pointer in
            let nativeButton = UnsafeMutableRawPointer(pointer)
                .assumingMemoryBound(to: GtkButton.self)
            let signalID = "clicked".withCString { name in
                g_signal_lookup(name, gtk_button_get_type())
            }
            XCTAssertNotEqual(signalID, 0)
            var instance = GValue()
            g_value_init_from_instance(
                &instance,
                UnsafeMutableRawPointer(nativeButton)
            )
            g_signal_emitv(&instance, signalID, 0, nil)
            g_value_unset(&instance)
        }
    }

    @MainActor
    func testConnectClickedOnActiveRuntimeReturnsOneConnection() {
        let runtime = runtime()
        let button = button()
        let connection = GTKSignalConnection.connectClicked(
            to: button,
            runtime: runtime,
            callback: {}
        )

        XCTAssertNotNil(connection)
        connection?.disconnect()
        runtime.shutdown()
    }

    @MainActor
    func testCallbackAdmissionInvokesExactlyOncePerEmittedClick() {
        let runtime = runtime()
        let button = button()
        let counter = GTKSignalTestCounter()
        let connection = GTKSignalConnection.connectClicked(
            to: button,
            runtime: runtime,
            callback: { counter.increment() }
        )

        XCTAssertNotNil(connection)
        emitClicked(button)
        emitClicked(button)
        XCTAssertEqual(counter.value, 2)
        connection?.disconnect()
        runtime.shutdown()
    }

    @MainActor
    func testExplicitDisconnectPreventsLaterCallbackAndIsIdempotent() {
        let runtime = runtime()
        let button = button()
        let counter = GTKSignalTestCounter()
        let connection = GTKSignalConnection.connectClicked(
            to: button,
            runtime: runtime,
            callback: { counter.increment() }
        )

        connection?.disconnect()
        connection?.disconnect()
        emitClicked(button)
        XCTAssertEqual(counter.value, 0)
        runtime.shutdown()
    }

    @MainActor
    func testDeinitAfterExplicitDisconnectReleasesWrapperOnce() {
        let runtime = runtime()
        let button = button()
        let diagnostics = GTKSignalDiagnosticsBox()
        var connection: GTKSignalConnection? = connectForTesting(
            button: button,
            runtime: runtime,
            callback: {},
            diagnostics: diagnostics.raw
        )

        connection?.disconnect()
        connection = nil
        let snapshot = diagnostics.snapshot()
        XCTAssertEqual(snapshot.physical_disconnect_attempts, 1)
        XCTAssertEqual(snapshot.wrapper_releases, 1)
        runtime.shutdown()
    }

    @MainActor
    func testDeinitWithoutExplicitDisconnectUsesAsyncTerminalPath() async {
        let runtime = runtime()
        let button = button()
        let diagnostics = GTKSignalDiagnosticsBox()
        var connection: GTKSignalConnection? = connectForTesting(
            button: button,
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
    func testRuntimeShutdownWithPendingDisconnectReleasesExactlyOnce() {
        let runtime = runtime()
        let button = button()
        let diagnostics = GTKSignalDiagnosticsBox()
        var connection: GTKSignalConnection? = connectForTesting(
            button: button,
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
    func testRegistrationRejectionRollsBackWithoutLeakingContext() {
        let runtime = runtime()
        let button = button()
        let diagnostics = GTKSignalDiagnosticsBox()
        let holder = GTKSignalHeldOperation()
        let script = GTKSignalRejectThenAccept(holder: holder)
        let counter = GTKSignalTestCounter()
        var connection = connectForTesting(
            button: button,
            runtime: runtime,
            callback: { counter.increment() },
            submitter: { operation in script.submit(operation) },
            diagnostics: diagnostics.raw
        )

        connection?.disconnect()
        emitClicked(button)
        XCTAssertEqual(counter.value, 1)
        connection = nil
        holder.operation?.run()
        emitClicked(button)
        XCTAssertEqual(counter.value, 1)
        let snapshot = diagnostics.snapshot()
        XCTAssertEqual(snapshot.registration_rollbacks, 1)
        XCTAssertEqual(snapshot.pending_lease_acquisitions, 2)
        XCTAssertEqual(snapshot.pending_lease_releases, 2)
        XCTAssertEqual(snapshot.wrapper_releases, 1)
        runtime.shutdown()
    }

    @MainActor
    func testPublicConnectionPreservesSameGTKButtonNativeIdentity() {
        let runtime = runtime()
        let button = button()
        let before = button.withNativeWidget { $0 }
        let connection = GTKSignalConnection.connectClicked(
            to: button,
            runtime: runtime,
            callback: {}
        )
        let after = button.withNativeWidget { $0 }

        XCTAssertEqual(before, after)
        XCTAssertNotNil(connection)
        connection?.disconnect()
        runtime.shutdown()
    }

    @MainActor
    func testConnectChangedOnActiveRuntimeReturnsOneConnection() {
        let runtime = runtime()
        let entry = entry()
        let connection = GTKSignalConnection.connectChanged(
            to: entry,
            runtime: runtime,
            callback: {}
        )

        XCTAssertNotNil(connection)
        connection?.disconnect()
        runtime.shutdown()
    }

    @MainActor
    func testNativeTextMutationInvokesExactlyOneChangedCallbackWithCurrentText() {
        let runtime = runtime()
        let entry = entry()
        let counter = GTKSignalTestCounter()
        let capture = GTKSignalTextCapture()
        let identityBefore = entry.withNativeWidget { $0 }
        let connection = GTKSignalConnection.connectChanged(
            to: entry,
            runtime: runtime,
            callback: {
                counter.increment()
                capture.append(entry.text)
            }
        )

        XCTAssertNotNil(connection)
        entry.text = "Привет 👩🏽‍🚀"
        XCTAssertEqual(counter.value, 1)
        XCTAssertEqual(capture.values, ["Привет 👩🏽‍🚀"])
        XCTAssertEqual(entry.withNativeWidget { $0 }, identityBefore)
        connection?.disconnect()
        runtime.shutdown()
    }

    @MainActor
    func testExplicitDisconnectPreventsLaterChangedCallbackAndIsIdempotent() {
        let runtime = runtime()
        let entry = entry()
        let counter = GTKSignalTestCounter()
        let connection = GTKSignalConnection.connectChanged(
            to: entry,
            runtime: runtime,
            callback: { counter.increment() }
        )

        connection?.disconnect()
        connection?.disconnect()
        entry.text = "after-disconnect"
        XCTAssertEqual(counter.value, 0)
        runtime.shutdown()
    }

    @MainActor
    func testChangedDisconnectThenReconnectDoesNotDuplicateDelivery() {
        let runtime = runtime()
        let entry = entry()
        let firstCounter = GTKSignalTestCounter()
        let secondCounter = GTKSignalTestCounter()
        var first: GTKSignalConnection? = GTKSignalConnection.connectChanged(
            to: entry,
            runtime: runtime,
            callback: { firstCounter.increment() }
        )
        XCTAssertNotNil(first)
        first?.disconnect()

        let second = GTKSignalConnection.connectChanged(
            to: entry,
            runtime: runtime,
            callback: { secondCounter.increment() }
        )
        XCTAssertNotNil(second)

        entry.text = "one"
        entry.text = ""
        entry.text = "two"
        XCTAssertEqual(firstCounter.value, 0)
        XCTAssertEqual(secondCounter.value, 3)
        first?.disconnect()
        first = nil
        entry.text = ""
        XCTAssertEqual(secondCounter.value, 4)

        second?.disconnect()
        runtime.shutdown()
    }

    @MainActor
    func testChangedDeinitWithoutExplicitDisconnectUsesAsyncTerminalPath() async {
        let runtime = runtime()
        let entry = entry()
        let diagnostics = GTKSignalDiagnosticsBox()
        var connection: GTKSignalConnection? = connectChangedForTesting(
            entry: entry,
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
    func testChangedRuntimeShutdownWithPendingDisconnectReleasesExactlyOnce() {
        let runtime = runtime()
        let entry = entry()
        let diagnostics = GTKSignalDiagnosticsBox()
        var connection: GTKSignalConnection? = connectChangedForTesting(
            entry: entry,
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
    func testChangedRegistrationRejectionRollsBackWithoutLeakingContext() {
        let runtime = runtime()
        let entry = entry()
        let diagnostics = GTKSignalDiagnosticsBox()
        let holder = GTKSignalHeldOperation()
        let script = GTKSignalRejectThenAccept(holder: holder)
        let counter = GTKSignalTestCounter()
        var connection = connectChangedForTesting(
            entry: entry,
            runtime: runtime,
            callback: { counter.increment() },
            submitter: { operation in script.submit(operation) },
            diagnostics: diagnostics.raw
        )

        connection?.disconnect()
        entry.text = "while-pending"
        XCTAssertEqual(counter.value, 1)
        connection = nil
        holder.operation?.run()
        entry.text = ""
        XCTAssertEqual(counter.value, 1)
        let snapshot = diagnostics.snapshot()
        XCTAssertEqual(snapshot.registration_rollbacks, 1)
        XCTAssertEqual(snapshot.pending_lease_acquisitions, 2)
        XCTAssertEqual(snapshot.pending_lease_releases, 2)
        XCTAssertEqual(snapshot.wrapper_releases, 1)
        runtime.shutdown()
    }

    @MainActor
    private func connectValueChangedForTesting(
        adjustment: GTKAdjustment,
        runtime: GTKMainActorRuntime,
        callback: @escaping @MainActor @Sendable () -> Void,
        submitter: GTKSignalOperationSubmitter? = nil,
        diagnostics: OpaquePointer? = nil
    ) -> GTKSignalConnection? {
        GTKSignalConnection._connectValueChangedForTesting(
            adjustment: adjustment,
            runtime: runtime,
            callback: callback,
            submitter: submitter,
            diagnostics: diagnostics
        )
    }

    /// Test-only raw configuration of the SAME native GtkAdjustment. This stays private to the
    /// test harness: UltraGTK deliberately exposes no public adjustment construction/configuration.
    @MainActor
    private func configureAdjustmentRange(_ adjustment: GTKAdjustment) {
        adjustment.withNativeObject { pointer in
            gtk_adjustment_configure(
                UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: GtkAdjustment.self),
                0,
                0,
                1000,
                1,
                10,
                100
            )
        }
    }

    @MainActor
    private func adjustment() -> GTKAdjustment {
        let scrolled = GTKScrolledWindow()
        // The scrolled window wrapper is deliberately not retained: the adjustment holds its own
        // independent native ref, which is exactly the ownership model under test.
        return scrolled.verticalAdjustment
    }

    @MainActor
    func testConnectValueChangedOnActiveRuntimeReturnsOneConnection() {
        let runtime = runtime()
        let adjustment = adjustment()
        let connection = GTKSignalConnection.connectValueChanged(
            to: adjustment,
            runtime: runtime,
            callback: {}
        )

        XCTAssertNotNil(connection)
        connection?.disconnect()
        runtime.shutdown()
    }

    @MainActor
    func testConnectValueChangedOnInactiveRuntimeReturnsNoConnection() {
        let runtime = runtime()
        runtime.shutdown()
        let adjustment = adjustment()

        XCTAssertNil(
            GTKSignalConnection.connectValueChanged(to: adjustment, runtime: runtime, callback: {})
        )
    }

    @MainActor
    func testOneEffectiveNativeValueMutationInvokesValueChangedOnce() {
        let runtime = runtime()
        let adjustment = adjustment()
        configureAdjustmentRange(adjustment)
        let counter = GTKSignalTestCounter()
        let connection = GTKSignalConnection.connectValueChanged(
            to: adjustment,
            runtime: runtime,
            callback: { counter.increment() }
        )

        XCTAssertNotNil(connection)
        adjustment.value = 250
        XCTAssertEqual(counter.value, 1)
        connection?.disconnect()
        runtime.shutdown()
    }

    @MainActor
    func testValueChangedCallbackReadsCurrentAuthoritativeAdjustmentValue() {
        let runtime = runtime()
        let adjustment = adjustment()
        configureAdjustmentRange(adjustment)
        let capture = GTKSignalValueCapture()
        let connection = GTKSignalConnection.connectValueChanged(
            to: adjustment,
            runtime: runtime,
            callback: { capture.append(adjustment.value) }
        )

        XCTAssertNotNil(connection)
        adjustment.value = 400
        adjustment.value = 55.5
        XCTAssertEqual(capture.values, [400, 55.5])
        connection?.disconnect()
        runtime.shutdown()
    }

    @MainActor
    func testValueChangedPreservesSameNativeAdjustmentIdentity() {
        let runtime = runtime()
        let adjustment = adjustment()
        configureAdjustmentRange(adjustment)
        let before = adjustment.withNativeObject { $0 }
        let connection = GTKSignalConnection.connectValueChanged(
            to: adjustment,
            runtime: runtime,
            callback: {}
        )
        adjustment.value = 120
        let after = adjustment.withNativeObject { $0 }

        XCTAssertNotNil(connection)
        XCTAssertEqual(before, after)
        connection?.disconnect()
        runtime.shutdown()
    }

    @MainActor
    func testValueChangedExplicitDisconnectPreventsLaterCallbackAndIsIdempotent() {
        let runtime = runtime()
        let adjustment = adjustment()
        configureAdjustmentRange(adjustment)
        let counter = GTKSignalTestCounter()
        let connection = GTKSignalConnection.connectValueChanged(
            to: adjustment,
            runtime: runtime,
            callback: { counter.increment() }
        )

        connection?.disconnect()
        connection?.disconnect()
        adjustment.value = 300
        XCTAssertEqual(counter.value, 0)
        runtime.shutdown()
    }

    @MainActor
    func testValueChangedDisconnectThenReconnectDoesNotDuplicateDelivery() {
        let runtime = runtime()
        let adjustment = adjustment()
        configureAdjustmentRange(adjustment)
        let firstCounter = GTKSignalTestCounter()
        let secondCounter = GTKSignalTestCounter()
        var first: GTKSignalConnection? = GTKSignalConnection.connectValueChanged(
            to: adjustment,
            runtime: runtime,
            callback: { firstCounter.increment() }
        )
        XCTAssertNotNil(first)
        first?.disconnect()

        let second = GTKSignalConnection.connectValueChanged(
            to: adjustment,
            runtime: runtime,
            callback: { secondCounter.increment() }
        )
        XCTAssertNotNil(second)

        adjustment.value = 10
        adjustment.value = 0
        adjustment.value = 20
        XCTAssertEqual(firstCounter.value, 0)
        XCTAssertEqual(secondCounter.value, 3)
        second?.disconnect()
        first?.disconnect()
        first = nil
        runtime.shutdown()
    }

    @MainActor
    func testValueChangedDeinitWithoutExplicitDisconnectUsesAsyncTerminalPath() async {
        let runtime = runtime()
        let adjustment = adjustment()
        let diagnostics = GTKSignalDiagnosticsBox()
        var connection: GTKSignalConnection? = connectValueChangedForTesting(
            adjustment: adjustment,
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
    func testValueChangedRuntimeShutdownWithPendingDisconnectReleasesExactlyOnce() {
        let runtime = runtime()
        let adjustment = adjustment()
        let diagnostics = GTKSignalDiagnosticsBox()
        var connection: GTKSignalConnection? = connectValueChangedForTesting(
            adjustment: adjustment,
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
    func testValueChangedRegistrationRejectionRollsBackWithoutLeakingContext() {
        let runtime = runtime()
        let adjustment = adjustment()
        configureAdjustmentRange(adjustment)
        let diagnostics = GTKSignalDiagnosticsBox()
        let holder = GTKSignalHeldOperation()
        let script = GTKSignalRejectThenAccept(holder: holder)
        let counter = GTKSignalTestCounter()
        var connection = connectValueChangedForTesting(
            adjustment: adjustment,
            runtime: runtime,
            callback: { counter.increment() },
            submitter: { operation in script.submit(operation) },
            diagnostics: diagnostics.raw
        )

        connection?.disconnect()
        adjustment.value = 60
        XCTAssertEqual(counter.value, 1)
        connection = nil
        holder.operation?.run()
        adjustment.value = 0
        XCTAssertEqual(counter.value, 1)
        let snapshot = diagnostics.snapshot()
        XCTAssertEqual(snapshot.registration_rollbacks, 1)
        XCTAssertEqual(snapshot.pending_lease_acquisitions, 2)
        XCTAssertEqual(snapshot.pending_lease_releases, 2)
        XCTAssertEqual(snapshot.wrapper_releases, 1)
        runtime.shutdown()
    }

    @MainActor
    func testProgrammaticValueWriteIsObservableThroughValueChanged() {
        let runtime = runtime()
        let adjustment = adjustment()
        configureAdjustmentRange(adjustment)
        let counter = GTKSignalTestCounter()
        let capture = GTKSignalValueCapture()
        let connection = GTKSignalConnection.connectValueChanged(
            to: adjustment,
            runtime: runtime,
            callback: {
                counter.increment()
                capture.append(adjustment.value)
            }
        )
        XCTAssertNotNil(connection)

        // A native no-op write produces no signal, because notification truth is native effective change.
        adjustment.value = 0
        XCTAssertEqual(counter.value, 0)

        adjustment.value = 9999
        XCTAssertEqual(adjustment.value, 900, "native GTK clamps to upper minus page size")
        XCTAssertEqual(counter.value, 1)
        XCTAssertEqual(capture.values, [900])

        connection?.disconnect()
        runtime.shutdown()
    }

    func testValueChangedPublicSurfaceUsesGTKAdjustmentAndHidesGeneratedHandles() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/UltraGTK/Runtime/GTKSignalConnection.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        XCTAssertTrue(source.contains("public static func connectValueChanged("))
        XCTAssertTrue(source.contains("to adjustment: GTKAdjustment"))
        XCTAssertTrue(source.contains("ultra_gtk_signal_connect_value_changed"))
        XCTAssertFalse(source.contains("GTKAdjustmentHandle"))
        XCTAssertFalse(source.contains("GTKScrolledWindowHandle"))
        XCTAssertFalse(source.contains("public static func connectValueChanged(\n        adjustment: GTKAdjustmentHandle"))
    }

    func testChangedPublicSurfaceUsesGTKEntryAndHidesGeneratedHandles() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/UltraGTK/Runtime/GTKSignalConnection.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        XCTAssertTrue(source.contains("public static func connectChanged("))
        XCTAssertTrue(source.contains("to entry: GTKEntry"))
        XCTAssertFalse(source.contains("GTKEntryHandle"))
        XCTAssertFalse(source.contains("connectChanged(\n        to entry: GTKEntryHandle"))
    }

    func testPublicSurfaceDoesNotExposeGeneratedHandles() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/UltraGTK/Runtime/GTKSignalConnection.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        XCTAssertTrue(source.contains("public static func connectClicked(") )
        XCTAssertTrue(source.contains("to button: GTKButton"))
        XCTAssertTrue(source.contains("public func disconnect()"))
        XCTAssertFalse(source.contains("public static func connectClicked(\n        button: GTKButtonHandle"))
        XCTAssertFalse(source.contains("public static func connectActivate"))
    }
}
