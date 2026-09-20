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
