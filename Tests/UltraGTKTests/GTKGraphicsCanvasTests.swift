import Foundation
import UltraCGTK
import UltraGTKBridge
import XCTest
@_spi(Ultra) @testable import UltraGTK

@MainActor
private final class GTKGraphicsLeaseProbe {
    var events: [(GTKGraphicsCanvasEvent, GTKGraphicsCanvas.HostFacts)] = []
    var frameCount = 0
    var runtimeShutdownCount = 0
    var canvasDisposedCount = 0
    var finalizationCount = 0
    var lease: GTKGraphicsAttachmentLease?
    var retireOnFirstFrame = false
}

@MainActor
private final class GTKReentrantTickProbe {
    var lease: GTKGraphicsAttachmentLease?
    var didReplaceFirstRegistration = false
    var successorCallbacks = 0
    var totalCallbacks = 0
    var callbacksByFrame: [Int: Int] = [:]
}

private final class GTKGraphicsTimeoutFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var storedDidFire = false

    var didFire: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storedDidFire
        }
        set {
            lock.lock()
            storedDidFire = newValue
            lock.unlock()
        }
    }
}

private let gtkGraphicsTimeoutCallback: @convention(c) (UnsafeMutableRawPointer?) -> gboolean = { context in
    guard let context else { return 0 }
    Unmanaged<GTKGraphicsTimeoutFlag>.fromOpaque(context).takeUnretainedValue().didFire = true
    return 0
}

@MainActor
private func pumpGTKGraphics(until condition: () -> Bool, iterations: Int = 500) -> Bool {
    for _ in 0..<iterations {
        _ = g_main_context_iteration(nil, 0)
        if condition() { return true }
        Thread.sleep(forTimeInterval: 0.005)
    }
    return condition()
}

@MainActor
private func processGTKGraphicsEvents(for milliseconds: UInt32) {
    let flag = GTKGraphicsTimeoutFlag()
    let source = g_timeout_add(
        milliseconds,
        gtkGraphicsTimeoutCallback,
        Unmanaged.passUnretained(flag).toOpaque()
    )
    precondition(source != 0, "GLib did not install the graphics qualification timeout")
    while !flag.didFire {
        _ = g_main_context_iteration(nil, 1)
    }
}

final class GTKGraphicsCanvasTests: XCTestCase {
    override func setUp() {
        super.setUp()
        MainActor.assumeIsolated { gtk_init() }
    }

    func testCanvasHasOneNativeWidgetAndPositiveNaturalMeasurement() {
        MainActor.assumeIsolated {
            let canvas = GTKGraphicsCanvas(width: 137, height: 83)
            let widget = canvas.withNativeWidget {
                UnsafeMutableRawPointer($0).assumingMemoryBound(to: GtkWidget.self)
            }
            XCTAssertTrue(ultra_gtk_is_graphics_canvas(widget) != 0)
            XCTAssertTrue(canvas.withNativeWidget { $0 == OpaquePointer(widget) })

            var minimum: Int32 = -1
            var natural: Int32 = -1
            gtk_widget_measure(widget, GTK_ORIENTATION_HORIZONTAL, -1, &minimum, &natural, nil, nil)
            XCTAssertEqual(minimum, 0)
            XCTAssertEqual(natural, 137)
            gtk_widget_measure(widget, GTK_ORIENTATION_VERTICAL, -1, &minimum, &natural, nil, nil)
            XCTAssertEqual(minimum, 0)
            XCTAssertEqual(natural, 83)
        }
    }

    func testCanvasRetainsExactlyOnePublishedNodeAndClearReleasesIt() {
        MainActor.assumeIsolated {
            let canvas = GTKGraphicsCanvas(width: 32, height: 32)
            let snapshot = gtk_snapshot_new()!
            var color = GdkRGBA()
            color.red = 0.9
            color.green = 0.2
            color.blue = 0.1
            color.alpha = 1
            var bounds = graphene_rect_t()
            graphene_rect_init(&bounds, 0, 0, 24, 24)
            gtk_snapshot_append_color(snapshot, &color, &bounds)
            let node = gtk_snapshot_free_to_node(snapshot)!

            let widget = canvas.withNativeWidget {
                UnsafeMutableRawPointer($0).assumingMemoryBound(to: GtkWidget.self)
            }
            XCTAssertTrue(canvas.replaceRenderNode(node))
            XCTAssertEqual(ultra_gtk_graphics_canvas_get_render_node(widget), node)

            // Drop the creator's reference. The canvas's retained reference keeps the
            // immutable GSK node alive and usable until explicit replacement/clear.
            gsk_render_node_unref(node)
            let retained = ultra_gtk_graphics_canvas_get_render_node(widget)!
            XCTAssertNotNil(gsk_render_node_ref(retained))
            gsk_render_node_unref(retained)

            XCTAssertTrue(canvas.replaceRenderNode(nil))
            XCTAssertNil(ultra_gtk_graphics_canvas_get_render_node(widget))
        }
    }

    func testRealWaylandMapAllocationTickReentrantRetirementAndRuntimeShutdown() {
        MainActor.assumeIsolated {
            let application = GTKApplication(
                applicationID: "com.swiftstream.ultragtk.graphics.canvas.lifecycle",
                nonUnique: true
            )
            let recorder = GTKGraphicsLeaseProbe()
            var testPassed = false

            _ = application.onActivate { activeApplication in
                var canvas: GTKGraphicsCanvas? = GTKGraphicsCanvas(width: 180, height: 110)
                canvas!.installFinalizationHandler { recorder.finalizationCount += 1 }
                let window = activeApplication.makeWindow()
                window.setDefaultSize(width: 360, height: 220)
                let runtime = activeApplication.runtime
                recorder.retireOnFirstFrame = true
                let first = runtime.installGraphicsAttachment(
                    on: canvas!,
                    lifecycleHandler: { event, facts in recorder.events.append((event, facts)) },
                    frameHandler: { facts in
                        XCTAssertTrue(facts.isMapped)
                        recorder.frameCount += 1
                        if recorder.retireOnFirstFrame {
                            recorder.retireOnFirstFrame = false
                            recorder.lease?.retire()
                        }
                        return true
                    },
                    runtimeShutdownHandler: { XCTFail("Manual frame retirement is not runtime shutdown") },
                    canvasDisposedHandler: { recorder.canvasDisposedCount += 1 }
                )
                recorder.lease = first
                XCTAssertNotNil(first)
                window.setChild(canvas)
                window.present()
                XCTAssertTrue(pumpGTKGraphics(until: {
                    canvas!.hostFacts.isMapped && canvas!.hostFacts.width > 0
                        && recorder.events.contains(where: { $0.0 == .allocated })
                }))
                XCTAssertTrue(recorder.events.contains(where: { $0.0 == .mapped && $0.1.isMapped }))
                XCTAssertTrue(first?.requestFrame() == true)
                XCTAssertTrue(pumpGTKGraphics(until: { first?.isActive == false }))
                XCTAssertEqual(recorder.frameCount, 1)
                XCTAssertEqual(runtime._activeGraphicsAttachmentCountForTesting, 0)

                recorder.lease = nil
                let second = runtime.installGraphicsAttachment(
                    on: canvas!,
                    lifecycleHandler: { event, facts in recorder.events.append((event, facts)) },
                    frameHandler: { _ in
                        recorder.frameCount += 1
                        return true
                    },
                    runtimeShutdownHandler: { recorder.runtimeShutdownCount += 1 },
                    canvasDisposedHandler: { recorder.canvasDisposedCount += 1 }
                )
                recorder.lease = second
                XCTAssertNotNil(second)
                XCTAssertTrue(second?.requestFrame() == true)
                XCTAssertTrue(pumpGTKGraphics(until: { recorder.frameCount == 2 }))

                canvas!.withNativeWidget { native in
                    gtk_widget_set_visible(
                        UnsafeMutableRawPointer(native).assumingMemoryBound(to: GtkWidget.self),
                        0
                    )
                }
                XCTAssertTrue(pumpGTKGraphics(until: {
                    recorder.events.contains(where: { $0.0 == .unmapped })
                }))
                let framesWhileUnmapped = recorder.frameCount
                processGTKGraphicsEvents(for: 100)
                XCTAssertEqual(recorder.frameCount, framesWhileUnmapped)
                XCTAssertFalse(second?.requestFrame() ?? true)

                canvas!.withNativeWidget { native in
                    gtk_widget_set_visible(
                        UnsafeMutableRawPointer(native).assumingMemoryBound(to: GtkWidget.self),
                        1
                    )
                }
                XCTAssertTrue(pumpGTKGraphics(until: {
                    canvas!.hostFacts.isMapped && canvas!.hostFacts.width > 0
                        && recorder.events.contains(where: { $0.0 == .mapped && $0.1.isMapped })
                }))
                XCTAssertTrue(second?.requestFrame() == true)
                XCTAssertTrue(pumpGTKGraphics(until: { recorder.frameCount == 3 }))

                canvas!.withNativeWidget { native in
                    gtk_widget_allocate(
                        UnsafeMutableRawPointer(native).assumingMemoryBound(to: GtkWidget.self),
                        0,
                        0,
                        -1,
                        nil
                    )
                }
                XCTAssertEqual(canvas!.hostFacts.width, 0)
                XCTAssertEqual(canvas!.hostFacts.height, 0)
                XCTAssertFalse(second?.requestFrame() ?? true)
                XCTAssertTrue(recorder.events.contains(where: {
                    $0.0 == .allocated && $0.1.width == 0 && $0.1.height == 0
                }))
                let framesAfterZeroAllocation = recorder.frameCount
                processGTKGraphicsEvents(for: 120)
                XCTAssertEqual(
                    recorder.frameCount,
                    framesAfterZeroAllocation,
                    "A zero-sized allocation must retire the existing native frame tick"
                )

                runtime.shutdown()
                XCTAssertFalse(second?.isActive ?? true)
                XCTAssertEqual(recorder.runtimeShutdownCount, 1)
                XCTAssertEqual(runtime._activeGraphicsAttachmentCountForTesting, 0)

                window.setChild(nil)
                window.destroy()
                recorder.lease = nil
                canvas = nil
                XCTAssertTrue(pumpGTKGraphics(until: { recorder.finalizationCount == 1 }))
                XCTAssertEqual(recorder.canvasDisposedCount, 0)
                testPassed = true
                activeApplication.quit()
            }

            XCTAssertEqual(application.run(), 0)
            XCTAssertTrue(testPassed)
            application.runtime.shutdown()
        }
    }

    func testReentrantFrameTickReplacementKeepsSuccessorRegistration() {
        MainActor.assumeIsolated {
            let application = GTKApplication(
                applicationID: "com.swiftstream.ultragtk.graphics.canvas.reentrant-tick",
                nonUnique: true
            )
            let probe = GTKReentrantTickProbe()
            var testPassed = false

            _ = application.onActivate { activeApplication in
                let canvas = GTKGraphicsCanvas(width: 180, height: 110)
                let window = activeApplication.makeWindow()
                window.setDefaultSize(width: 360, height: 220)
                let runtime = activeApplication.runtime
                probe.lease = runtime.installGraphicsAttachment(
                    on: canvas,
                    lifecycleHandler: { _, _ in },
                    frameHandler: { facts in
                        XCTAssertTrue(facts.isMapped)
                        probe.totalCallbacks += 1
                        let frameCounter: Int? = canvas.withNativeWidget { native -> Int? in
                            let widget = UnsafeMutableRawPointer(native).assumingMemoryBound(to: GtkWidget.self)
                            guard let frameClock = gtk_widget_get_frame_clock(widget) else { return nil }
                            return gdk_frame_clock_get_frame_counter(frameClock)
                        }
                        guard let frameCounter else {
                            XCTFail("The live canvas tick must expose its native frame clock")
                            return false
                        }
                        probe.callbacksByFrame[frameCounter, default: 0] += 1

                        if !probe.didReplaceFirstRegistration {
                            probe.didReplaceFirstRegistration = true
                            probe.lease?.parkFrame()
                            XCTAssertTrue(probe.lease?.requestFrame() == true)
                            return false
                        }

                        probe.successorCallbacks += 1
                        for _ in 0..<5 {
                            XCTAssertTrue(probe.lease?.requestFrame() == true)
                        }
                        return true
                    },
                    runtimeShutdownHandler: { XCTFail("The lease is retired explicitly") },
                    canvasDisposedHandler: { XCTFail("The canvas remains live through callback retirement") }
                )
                XCTAssertNotNil(probe.lease)
                window.setChild(canvas)
                window.present()
                XCTAssertTrue(pumpGTKGraphics(until: {
                    canvas.hostFacts.isMapped
                        && canvas.hostFacts.width > 0
                        && canvas.hostFacts.height > 0
                }))

                XCTAssertTrue(probe.lease?.requestFrame() == true)
                XCTAssertTrue(pumpGTKGraphics(until: { probe.successorCallbacks >= 4 }))
                XCTAssertEqual(runtime._activeGraphicsAttachmentCountForTesting, 1)
                XCTAssertLessThanOrEqual(
                    probe.callbacksByFrame.values.max() ?? 0,
                    1,
                    "Repeated requests after the reentrant replacement must not install a duplicate callback"
                )

                probe.lease?.parkFrame()
                let callbacksAtPark = probe.totalCallbacks
                processGTKGraphicsEvents(for: 100)
                XCTAssertEqual(probe.totalCallbacks, callbacksAtPark, "Parking the successor must stop every registration for this lease")

                probe.lease?.retire()
                XCTAssertFalse(probe.lease?.isActive ?? true)
                XCTAssertEqual(runtime._activeGraphicsAttachmentCountForTesting, 0)
                window.setChild(nil)
                window.destroy()
                testPassed = true
                activeApplication.quit()
            }

            XCTAssertEqual(application.run(), 0)
            XCTAssertTrue(testPassed)
            application.runtime.shutdown()
        }
    }
}
