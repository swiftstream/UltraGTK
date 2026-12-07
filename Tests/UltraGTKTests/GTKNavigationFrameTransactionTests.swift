import Foundation
import UltraCGTK
import XCTest
@_spi(Ultra) @testable import UltraGTK

@MainActor
private final class GTKNavigationFrameTickRecorder {
    var ticks: [GTKNavigationFrameTick] = []
    var callbackCount = 0
}

@MainActor
private func pumpGTKNavigationFrames(until condition: () -> Bool, iterations: Int = 160) -> Bool {
    for _ in 0..<iterations {
        _ = g_main_context_iteration(nil, 0)
        if condition() { return true }
        Thread.sleep(forTimeInterval: 0.01)
    }
    return condition()
}

@MainActor
private func gtkNavigationWidgetIsMapped(_ view: GTKView) -> Bool {
    view.withNativeWidget {
        gtk_widget_get_mapped(
            UnsafeMutableRawPointer($0).assumingMemoryBound(to: GtkWidget.self)
        ) != 0
    }
}

@MainActor
private func gtkNavigationWidgetHeight(_ view: GTKView) -> Int32 {
    view.withNativeWidget {
        gtk_widget_get_height(
            UnsafeMutableRawPointer($0).assumingMemoryBound(to: GtkWidget.self)
        )
    }
}

@MainActor
private func gtkNavigationWidgetSetVisible(_ view: GTKView, _ visible: Bool) {
    view.withNativeWidget {
        gtk_widget_set_visible(
            UnsafeMutableRawPointer($0).assumingMemoryBound(to: GtkWidget.self),
            visible ? 1 : 0
        )
    }
}

final class GTKNavigationFrameTransactionTests: XCTestCase {
    override func setUp() {
        super.setUp()
        gtk_init()
    }

    @MainActor
    func testFrameTransactionKeepsOneClockLeaseThroughCompletion() async {
        let recorder = GTKNavigationFrameTickRecorder()
        var transaction: GTKNavigationFrameTransaction?

        let application = GTKApplication(
            applicationID: "com.swiftstream.ultragtk.navigation.frame.complete",
            nonUnique: true
        )
        _ = application.onActivate { activeApplication in
            let window = activeApplication.makeWindow()
            let root = GTKBox()
            root.append(GTKLabel("frame transaction"))
            window.setDefaultSize(width: 360, height: 180)
            window.setChild(root)
            window.present()

            XCTAssertTrue(pumpGTKNavigationFrames(until: {
                gtkNavigationWidgetIsMapped(root) && gtkNavigationWidgetHeight(root) > 0
            }))

            let runtime = activeApplication.runtime
            XCTAssertTrue(runtime.isActive)
            transaction = runtime.scheduleNavigationFrameTransaction(on: root) { tick in
                recorder.ticks.append(tick)
                return recorder.ticks.count < 8
            }
            XCTAssertNotNil(transaction)
            XCTAssertEqual(runtime._activeNavigationFrameTransactionCountForTesting, 1)
            XCTAssertTrue(transaction?._isLeaseActiveForTesting == true)
            XCTAssertEqual(transaction?._beginCountForTesting, 1)
            XCTAssertEqual(transaction?._endCountForTesting, 0)

            let completed = pumpGTKNavigationFrames(until: {
                transaction?._isActiveForTesting == false
            }, iterations: 400)
            XCTAssertTrue(
                completed,
                "frame transaction stalled after \(recorder.ticks.count) ticks; "
                    + "active=\(transaction?._isActiveForTesting ?? false), "
                    + "lease=\(transaction?._isLeaseActiveForTesting ?? false), "
                    + "frame=\(String(describing: recorder.ticks.last?.frameCounter))"
            )
            XCTAssertEqual(recorder.ticks.count, 8)
            XCTAssertTrue(zip(recorder.ticks, recorder.ticks.dropFirst()).allSatisfy {
                $0.frameCounter < $1.frameCounter
            })
            XCTAssertTrue(recorder.ticks.allSatisfy {
                $0.frameClockIdentity == transaction?._initialFrameClockIdentityForTesting
            })
            XCTAssertFalse(transaction?._isLeaseActiveForTesting ?? true)
            XCTAssertEqual(transaction?._endCountForTesting, 1)
            XCTAssertEqual(
                transaction?._releasedFrameClockIdentityForTesting,
                transaction?._initialFrameClockIdentityForTesting
            )
            XCTAssertEqual(runtime._activeNavigationFrameTransactionCountForTesting, 0)
            transaction?.cancel()
            XCTAssertEqual(transaction?._endCountForTesting, 1)
            XCTAssertEqual(
                transaction?._releasedFrameClockIdentityForTesting,
                transaction?._initialFrameClockIdentityForTesting,
                "cancel after GTK destroy-notify must not end the lease a second time"
            )

            window.destroy()
            activeApplication.quit()
        }

        XCTAssertEqual(application.run(), 0)
    }

    @MainActor
    func testCancellationAndRuntimeShutdownReleaseEachLeaseExactlyOnce() async {
        let recorder = GTKNavigationFrameTickRecorder()
        var cancelledTransaction: GTKNavigationFrameTransaction?
        var replacedTransaction: GTKNavigationFrameTransaction?
        var shutdownTransaction: GTKNavigationFrameTransaction?
        let application = GTKApplication(
            applicationID: "com.swiftstream.ultragtk.navigation.frame.cancel",
            nonUnique: true
        )
        _ = application.onActivate { activeApplication in
            let window = activeApplication.makeWindow()
            let root = GTKBox()
            root.append(GTKLabel("frame cancellation"))
            window.setDefaultSize(width: 360, height: 180)
            window.setChild(root)
            window.present()

            XCTAssertTrue(pumpGTKNavigationFrames(until: {
                gtkNavigationWidgetIsMapped(root) && gtkNavigationWidgetHeight(root) > 0
            }))

            let runtime = activeApplication.runtime
            XCTAssertNil(runtime.scheduleNavigationFrameTransaction(on: GTKView()) { _ in false })
            cancelledTransaction = runtime.scheduleNavigationFrameTransaction(on: root) { _ in
                recorder.callbackCount += 1
                return true
            }
            XCTAssertNotNil(cancelledTransaction)
            cancelledTransaction?.cancel()
            cancelledTransaction?.cancel()
            XCTAssertTrue(pumpGTKNavigationFrames(until: {
                runtime._activeNavigationFrameTransactionCountForTesting == 0
            }))
            XCTAssertEqual(cancelledTransaction?._beginCountForTesting, 1)
            XCTAssertEqual(cancelledTransaction?._endCountForTesting, 1)
            XCTAssertEqual(recorder.callbackCount, 0)
            XCTAssertEqual(
                cancelledTransaction?._releasedFrameClockIdentityForTesting,
                cancelledTransaction?._initialFrameClockIdentityForTesting
            )

            replacedTransaction = runtime.scheduleNavigationFrameTransaction(on: root) { _ in true }
            XCTAssertNotNil(replacedTransaction)
            XCTAssertTrue(replacedTransaction?._isLeaseActiveForTesting == true)
            replacedTransaction?.cancel()
            XCTAssertEqual(replacedTransaction?._beginCountForTesting, 1)
            XCTAssertEqual(replacedTransaction?._endCountForTesting, 1)
            XCTAssertFalse(replacedTransaction?._isLeaseActiveForTesting ?? true)

            shutdownTransaction = runtime.scheduleNavigationFrameTransaction(on: root) { _ in true }
            XCTAssertNotNil(shutdownTransaction)
            XCTAssertEqual(runtime._activeNavigationFrameTransactionCountForTesting, 1)
            runtime.shutdown()
            XCTAssertEqual(runtime._activeNavigationFrameTransactionCountForTesting, 0)
            XCTAssertFalse(shutdownTransaction?._isLeaseActiveForTesting ?? true)
            XCTAssertEqual(shutdownTransaction?._endCountForTesting, 1)
            XCTAssertEqual(
                shutdownTransaction?._releasedFrameClockIdentityForTesting,
                shutdownTransaction?._initialFrameClockIdentityForTesting
            )

            window.destroy()
            activeApplication.quit()
        }

        XCTAssertEqual(application.run(), 0)
    }

    @MainActor
    func testListPresentationGenerationTracksMapAndUnmap() async {
        let application = GTKApplication(
            applicationID: "com.swiftstream.ultragtk.navigation.map-generation",
            nonUnique: true
        )
        _ = application.onActivate { activeApplication in
            let list = GTKListScrollView { _ in GTKLabel("unused") }
            let window = activeApplication.makeWindow()
            window.setDefaultSize(width: 360, height: 180)
            window.setChild(list)
            let initial = list._navigationPresentationState()
            XCTAssertFalse(initial.scrollerMapped)
            XCTAssertFalse(initial.listMapped)
            window.present()

            XCTAssertTrue(pumpGTKNavigationFrames(until: {
                let state = list._navigationPresentationState()
                return state.scrollerMapped && state.listMapped
                    && state.scrollerWidth > 0 && state.scrollerHeight > 0
                    && state.listWidth > 0 && state.listHeight > 0
                    && state.verticalPageSize > 0 && state.frameClockIdentity != nil
            }))
            let mapped = list._navigationPresentationState()
            XCTAssertGreaterThan(mapped.mapGeneration, initial.mapGeneration)
            XCTAssertTrue(mapped.scrollerMapped)
            XCTAssertTrue(mapped.listMapped)
            XCTAssertGreaterThan(mapped.verticalPageSize, 0)
            XCTAssertNotNil(mapped.frameClockIdentity)

            gtkNavigationWidgetSetVisible(window, false)
            XCTAssertTrue(pumpGTKNavigationFrames(until: {
                let state = list._navigationPresentationState()
                return !state.scrollerMapped && !state.listMapped
            }))
            let unmapped = list._navigationPresentationState()
            XCTAssertGreaterThan(unmapped.mapGeneration, mapped.mapGeneration)

            window.present()
            XCTAssertTrue(pumpGTKNavigationFrames(until: {
                let state = list._navigationPresentationState()
                return state.scrollerMapped && state.listMapped
                    && state.mapGeneration > unmapped.mapGeneration
                    && state.verticalPageSize > 0
            }))
            let remapped = list._navigationPresentationState()
            XCTAssertGreaterThan(remapped.mapGeneration, unmapped.mapGeneration)
            XCTAssertTrue(remapped.scrollerMapped)
            XCTAssertTrue(remapped.listMapped)

            window.destroy()
            activeApplication.quit()
        }

        XCTAssertEqual(application.run(), 0)
    }
}
