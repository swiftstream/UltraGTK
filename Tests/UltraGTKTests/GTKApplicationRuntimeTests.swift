import UltraCGTK
import XCTest
@testable import UltraGTK

final class GTKApplicationRuntimeTests: XCTestCase {
    override func setUp() {
        super.setUp()
        gtk_init()
    }

    func testRuntimeIdentityIsStableAndInactiveBeforeRun() {
        MainActor.assumeIsolated {
            let application = GTKApplication(applicationID: "com.uikitultra.a04.identity")
            XCTAssertTrue(application.runtime === application.runtime)
            XCTAssertFalse(application.runtime.isActive)
        }
    }

    func testFirstRunInstallsRuntimeAndActivationUsesThatRuntime() {
        MainActor.assumeIsolated {
            let application = GTKApplication(applicationID: "com.uikitultra.a04.install")
            let runtime = application.runtime
            var activationCount = 0
            var windowCreated = false
            _ = application.onActivate { application in
                XCTAssertTrue(application.runtime === runtime)
                XCTAssertTrue(application.runtime.isActive)
                let window = application.makeWindow()
                XCTAssertNotNil(window.withNativeWidget { $0 })
                window.present()
                windowCreated = true
                activationCount += 1
                application.quit()
            }

            XCTAssertEqual(application.run(), 0)
            XCTAssertEqual(activationCount, 1)
            XCTAssertTrue(windowCreated)
            XCTAssertTrue(runtime.isActive)
            runtime.shutdown()
        }
    }

    func testSuccessfulRunLeavesRuntimeActiveAndRepeatedRunDoesNotReinstall() {
        MainActor.assumeIsolated {
            let application = GTKApplication(applicationID: "com.uikitultra.a04.repeat")
            let runtime = application.runtime
            var activationCount = 0
            _ = application.onActivate { application in
                activationCount += 1
                application.quit()
            }

            XCTAssertEqual(application.run(), 0)
            XCTAssertTrue(runtime.isActive)
            XCTAssertEqual(activationCount, 1)
            XCTAssertEqual(application.run(), 0)
            XCTAssertEqual(activationCount, 1)
            XCTAssertTrue(runtime.isActive)
            runtime.shutdown()
        }
    }

    func testApplicationReleaseShutsDownRuntimeAndPreventsLaterActivation() {
        MainActor.assumeIsolated {
            var application: GTKApplication? = GTKApplication(applicationID: "com.uikitultra.a04.release")
            let runtime = application!.runtime
            var activationCount = 0
            _ = application!.onActivate { application in
                activationCount += 1
                application.quit()
            }

            XCTAssertEqual(application!.run(), 0)
            XCTAssertEqual(activationCount, 1)

            application = nil

            XCTAssertFalse(runtime.isActive)
            XCTAssertEqual(activationCount, 1)
        }
    }

    func testBootstrapFailureLeavesRuntimeTerminalWithoutNativeRun() {
        MainActor.assumeIsolated {
            let application = GTKApplication(applicationID: "com.uikitultra.a04.failure")
            let runtime = application.runtime
            runtime.shutdown()

            XCTAssertEqual(application.run(), -1)
            XCTAssertFalse(runtime.isActive)
        }
    }
}
