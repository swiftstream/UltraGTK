import Foundation
import XCTest
@testable import UltraGTK

private final class GTKRuntimeTestCounter: @unchecked Sendable {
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

private final class GTKRuntimeFakeBridge: GTKMainLoopBridgeControlling, @unchecked Sendable {
    private let lock = NSLock()
    private var active = false
    private(set) var installCount = 0
    private(set) var shutdownCount = 0
    var processEntryThread = true
    var installResult = true

    func install() -> Bool {
        lock.lock()
        installCount += 1
        active = installResult
        let result = installResult
        lock.unlock()
        return result
    }

    func beginShutdown() {
        lock.lock()
        shutdownCount += 1
        active = false
        lock.unlock()
    }

    func isActive() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return active
    }

    func isProcessEntryThread() -> Bool {
        processEntryThread
    }
}

final class GTKRuntimeFoundationTests: XCTestCase {
    func testNewRuntimeIsInactiveBeforeInstall() {
        let bridge = GTKRuntimeFakeBridge()
        let runtime = GTKMainActorRuntime(bridge: bridge)

        XCTAssertFalse(runtime.isActive)
        XCTAssertTrue(runtime.isProcessEntryThread)
        XCTAssertEqual(bridge.installCount, 0)
    }

    func testInstallRequiresEntryThreadAndBridgeSuccess() {
        let wrongThreadBridge = GTKRuntimeFakeBridge()
        wrongThreadBridge.processEntryThread = false
        let wrongThreadRuntime = GTKMainActorRuntime(bridge: wrongThreadBridge)
        XCTAssertFalse(wrongThreadRuntime.install())
        XCTAssertFalse(wrongThreadRuntime.generation.isActive)
        XCTAssertEqual(wrongThreadBridge.shutdownCount, 1)

        let failedBridge = GTKRuntimeFakeBridge()
        failedBridge.installResult = false
        let failedRuntime = GTKMainActorRuntime(bridge: failedBridge)
        XCTAssertFalse(failedRuntime.install())
        XCTAssertFalse(failedRuntime.generation.isActive)
        XCTAssertEqual(failedBridge.shutdownCount, 1)

        let bridge = GTKRuntimeFakeBridge()
        let runtime = GTKMainActorRuntime(bridge: bridge)
        XCTAssertTrue(runtime.install())
        XCTAssertTrue(runtime.isActive)
        XCTAssertEqual(bridge.installCount, 1)
    }

    func testPublicIsActiveTracksGenerationAndBridgeState() {
        let bridge = GTKRuntimeFakeBridge()
        let runtime = GTKMainActorRuntime(bridge: bridge)

        XCTAssertFalse(runtime.isActive)
        XCTAssertTrue(runtime.install())
        XCTAssertTrue(runtime.isActive)
        runtime.shutdown()
        XCTAssertFalse(runtime.isActive)
        XCTAssertFalse(runtime.generation.isActive)
    }

    @MainActor
    func testPublicSubmitExecutesExactlyOnceOnMainActor() async {
        let bridge = GTKRuntimeFakeBridge()
        let runtime = GTKMainActorRuntime(bridge: bridge)
        XCTAssertTrue(runtime.install())
        let counter = GTKRuntimeTestCounter()

        runtime.submit {
            XCTAssertTrue(Thread.isMainThread)
            counter.increment()
        }
        await Task.yield()
        XCTAssertEqual(counter.value, 1)
        runtime.shutdown()
    }

    @MainActor
    func testPublicSubmitAfterShutdownNeverExecutes() async {
        let bridge = GTKRuntimeFakeBridge()
        let runtime = GTKMainActorRuntime(bridge: bridge)
        XCTAssertTrue(runtime.install())
        runtime.shutdown()
        let counter = GTKRuntimeTestCounter()

        runtime.submit { counter.increment() }
        await Task.yield()
        XCTAssertEqual(counter.value, 0)
    }

    @MainActor
    func testShutdownCancelsQueuedOperationBeforeItRuns() async {
        let bridge = GTKRuntimeFakeBridge()
        let runtime = GTKMainActorRuntime(bridge: bridge)
        XCTAssertTrue(runtime.install())
        let body = GTKRuntimeTestCounter()
        let finalizer = GTKRuntimeTestCounter()
        let operation = GTKOwnedOperation(
            generation: runtime.generation,
            body: { body.increment() },
            finalizer: { finalizer.increment() }
        )

        XCTAssertEqual(runtime.submit(operation), .accepted)
        XCTAssertEqual(operation.state, .pending)
        runtime.shutdown()
        await Task.yield()

        XCTAssertEqual(operation.state, .cancelled)
        XCTAssertEqual(body.value, 0)
        XCTAssertEqual(finalizer.value, 1)
    }

    func testLeaseAndFinalizerAreTerminalExactlyOnce() {
        let generation = GTKRuntimeGeneration()
        let finalizer = GTKRuntimeTestCounter()
        let leaseReleases = GTKRuntimeTestCounter()
        let lease = GTKOwnedOperationLease {
            leaseReleases.increment()
        }
        let operation = GTKOwnedOperation(
            generation: generation,
            lease: lease,
            body: {},
            finalizer: { finalizer.increment() }
        )

        for _ in 0..<8 {
            operation.cancel()
            operation.run()
        }

        XCTAssertEqual(operation.state, .cancelled)
        XCTAssertEqual(finalizer.value, 1)
        XCTAssertEqual(leaseReleases.value, 1)
        XCTAssertTrue(lease.isReleased)
    }

    func testRepeatedShutdownIsIdempotent() {
        let bridge = GTKRuntimeFakeBridge()
        let runtime = GTKMainActorRuntime(bridge: bridge)
        XCTAssertTrue(runtime.install())

        runtime.shutdown()
        runtime.shutdown()

        XCTAssertEqual(bridge.shutdownCount, 1)
        XCTAssertFalse(runtime.isActive)
    }

    @MainActor
    func testWithValidatedMainActorSucceedsInValidLane() {
        let bridge = GTKRuntimeFakeBridge()
        let runtime = GTKMainActorRuntime(bridge: bridge)

        let value = runtime.withValidatedMainActor { 42 }
        XCTAssertEqual(value, 42)
    }
}
