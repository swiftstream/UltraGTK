import XCTest
import UltraCGTK
import UltraGTK
import UltraGTKBridge

final class ExternalGTKView: GTKView {}
final class StatefulExternalGTKView: GTKView {
    let marker: Int

    init?(nativeWidget: OpaquePointer, marker: Int) {
        self.marker = marker
        super.init(sinkingFloatingNativeWidget: nativeWidget)
    }
}
final class ExternalGTKButton: GTKButton {}

final class UltraGTKTests: XCTestCase {
    override func setUp() {
        super.setUp()
        gtk_init()
    }

    func testExternalSubclassingAndBasicHierarchy() {
        MainActor.assumeIsolated {
            let view = ExternalGTKView()
            let button = ExternalGTKButton("Hello")
            let label = GTKLabel("World")
            let box = GTKBox(orientation: .vertical, spacing: 7)

            XCTAssertEqual(button.label, "Hello")
            button.label = "Updated"
            XCTAssertEqual(button.label, "Updated")
            XCTAssertEqual(label.text, "World")
            box.append(view)
            box.append(button)
            box.append(label)
            XCTAssertEqual(box.children.count, 3)
            XCTAssertEqual(box.spacing, 7)
            box.remove(view)
            XCTAssertEqual(box.children.count, 2)
        }
    }

    func testSameObjectNativeEscapeAndButtonOperationAfterInsertion() {
        MainActor.assumeIsolated {
            let button = GTKButton("before")
            let box = GTKBox()
            let wrapperPointer = button.withNativeButton { $0 }
            box.append(button)
            let insertedPointer = button.withNativeButton { $0 }
            XCTAssertEqual(wrapperPointer, insertedPointer)
            button.label = "after-insertion"
            XCTAssertEqual(button.label, "after-insertion")
        }
    }

    func testParentRemoveAndExactFinalization() {
        MainActor.assumeIsolated {
            let counter = FinalizationCounter()
            var child: GTKLabel? = GTKLabel("child")
            child!.withNativeWidget { pointer in
                ultra_gtk_object_weak_ref(
                    UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: GObject.self),
                    finalizationCallback,
                    Unmanaged.passUnretained(counter).toOpaque()
                )
            }
            let box = GTKBox()
            box.append(child!)
            box.remove(child!)
            child = nil
            XCTAssertEqual(counter.count, 1)
        }
    }

    func testFloatingAndBorrowedOwnershipRoutesFinalizeOnce() {
        MainActor.assumeIsolated {
            let floatingCounter = FinalizationCounter()
            do {
                guard let raw = gtk_label_new("floating") else { XCTFail(); return }
                ultra_gtk_object_weak_ref(UnsafeMutableRawPointer(raw).assumingMemoryBound(to: GObject.self), finalizationCallback, Unmanaged.passUnretained(floatingCounter).toOpaque())
                XCTAssertNotNil(GTKLabel(sinkingFloatingNativeLabel: OpaquePointer(raw)))
            }
            XCTAssertEqual(floatingCounter.count, 1)

            let borrowedCounter = FinalizationCounter()
            guard let raw = gtk_label_new("borrowed") else { XCTFail(); return }
            _ = g_object_ref_sink(raw)
            ultra_gtk_object_weak_ref(UnsafeMutableRawPointer(raw).assumingMemoryBound(to: GObject.self), finalizationCallback, Unmanaged.passUnretained(borrowedCounter).toOpaque())
            do {
                XCTAssertNotNil(GTKLabel(retainingBorrowedNativeLabel: OpaquePointer(raw)))
                g_object_unref(raw)
            }
            XCTAssertEqual(borrowedCounter.count, 1)
        }
    }

    func testWrongConcreteNativeTypesAreRejectedWithoutCriticals() {
        MainActor.assumeIsolated {
            guard let label = gtk_label_new("wrong-button") else { XCTFail(); return }
            XCTAssertNil(GTKButton(sinkingFloatingNativeButton: OpaquePointer(label)))
            _ = g_object_ref_sink(label)
            g_object_unref(label)

            guard let button = gtk_button_new() else { XCTFail(); return }
            XCTAssertNil(GTKLabel(sinkingFloatingNativeLabel: OpaquePointer(button)))
            _ = g_object_ref_sink(button)
            g_object_unref(button)
        }
    }

    func testWrongGTKBoxTypeIsRejectedAndFixtureFinalizesOnce() {
        MainActor.assumeIsolated {
            let counter = FinalizationCounter()
            guard let label = gtk_label_new("wrong-box") else { XCTFail(); return }

            XCTAssertNil(GTKBox(sinkingFloatingNativeBox: OpaquePointer(label)))
            _ = g_object_ref_sink(label)
            ultra_gtk_object_weak_ref(
                UnsafeMutableRawPointer(label).assumingMemoryBound(to: GObject.self),
                finalizationCallback,
                Unmanaged.passUnretained(counter).toOpaque()
            )
            g_object_unref(label)

            XCTAssertEqual(counter.count, 1)
        }
    }

    func testWrongGTKWindowTypeIsRejectedAndFixtureFinalizesOnce() {
        MainActor.assumeIsolated {
            let counter = FinalizationCounter()
            guard let button = gtk_button_new() else { XCTFail(); return }

            XCTAssertNil(GTKWindow(sinkingFloatingNativeWindow: OpaquePointer(button)))
            _ = g_object_ref_sink(button)
            ultra_gtk_object_weak_ref(
                UnsafeMutableRawPointer(button).assumingMemoryBound(to: GObject.self),
                finalizationCallback,
                Unmanaged.passUnretained(counter).toOpaque()
            )
            g_object_unref(button)

            XCTAssertEqual(counter.count, 1)
        }
    }

    func testValidGTKViewNativeAdoptionPreservesIdentityAndFinalizesOnce() {
        MainActor.assumeIsolated {
            let counter = FinalizationCounter()
            guard let label = gtk_label_new("valid-view") else { XCTFail(); return }
            ultra_gtk_object_weak_ref(
                UnsafeMutableRawPointer(label).assumingMemoryBound(to: GObject.self),
                finalizationCallback,
                Unmanaged.passUnretained(counter).toOpaque()
            )

            do {
                guard let wrapper = GTKView(sinkingFloatingNativeWidget: OpaquePointer(label)) else {
                    XCTFail("valid GtkLabel was rejected by GTKView")
                    return
                }
                let adoptedPointer = wrapper.withNativeWidget { $0 }
                XCTAssertEqual(adoptedPointer, OpaquePointer(label))
            }

            XCTAssertEqual(counter.count, 1)
        }
    }

    func testExternalSubclassNativeAdoptionPreservesIdentityAndFinalizesOnce() {
        MainActor.assumeIsolated {
            let counter = FinalizationCounter()
            guard let label = gtk_label_new("external-subclass") else { XCTFail(); return }
            ultra_gtk_object_weak_ref(
                UnsafeMutableRawPointer(label).assumingMemoryBound(to: GObject.self),
                finalizationCallback,
                Unmanaged.passUnretained(counter).toOpaque()
            )

            do {
                guard let wrapper = ExternalGTKView(sinkingFloatingNativeWidget: OpaquePointer(label)) else {
                    XCTFail("external GTKView subclass rejected valid native widget")
                    return
                }
                XCTAssertTrue(type(of: wrapper) == ExternalGTKView.self)
                let adoptedPointer = wrapper.withNativeWidget { $0 }
                XCTAssertEqual(adoptedPointer, OpaquePointer(label))
            }

            XCTAssertEqual(counter.count, 1)
        }
    }

    func testStatefulExternalSubclassNativeAdoptionPreservesStateIdentityAndFinalizesOnce() {
        MainActor.assumeIsolated {
            let counter = FinalizationCounter()
            guard let label = gtk_label_new("stateful-external-subclass") else { XCTFail(); return }
            ultra_gtk_object_weak_ref(
                UnsafeMutableRawPointer(label).assumingMemoryBound(to: GObject.self),
                finalizationCallback,
                Unmanaged.passUnretained(counter).toOpaque()
            )

            do {
                guard let wrapper = StatefulExternalGTKView(nativeWidget: OpaquePointer(label), marker: 42) else {
                    XCTFail("stateful external GTKView subclass rejected valid native widget")
                    return
                }
                XCTAssertEqual(wrapper.marker, 42)
                let adoptedPointer = wrapper.withNativeWidget { $0 }
                XCTAssertEqual(adoptedPointer, OpaquePointer(label))
            }

            XCTAssertEqual(counter.count, 1)
        }
    }

    func testExternalGTKButtonConcreteNativeAdoptionPreservesIdentityAndFinalizesOnce() {
        MainActor.assumeIsolated {
            let counter = FinalizationCounter()
            guard let button = gtk_button_new() else { XCTFail(); return }
            ultra_gtk_object_weak_ref(
                UnsafeMutableRawPointer(button).assumingMemoryBound(to: GObject.self),
                finalizationCallback,
                Unmanaged.passUnretained(counter).toOpaque()
            )

            do {
                guard let wrapper = ExternalGTKButton(sinkingFloatingNativeButton: OpaquePointer(button)) else {
                    XCTFail("external GTKButton subclass rejected valid native button")
                    return
                }
                XCTAssertTrue(type(of: wrapper) == ExternalGTKButton.self)
                let adoptedPointer = wrapper.withNativeButton { $0 }
                XCTAssertEqual(adoptedPointer, OpaquePointer(button))
            }

            XCTAssertEqual(counter.count, 1)
        }
    }

    func testNonWidgetNativeObjectIsRejectedByGTKView() {
        MainActor.assumeIsolated {
            guard let object = ultra_gtk_plain_object_new() else { XCTFail(); return }
            XCTAssertNil(GTKView(sinkingFloatingNativeWidget: OpaquePointer(object)))
            g_object_unref(object)
        }
    }

    func testAllConcreteProvenanceRoutesValidateAndFinalizeOnce() {
        MainActor.assumeIsolated {
            let ownedCounter = FinalizationCounter()
            guard let owned = gtk_label_new("owned") else { XCTFail(); return }
            _ = g_object_ref_sink(owned)
            ultra_gtk_object_weak_ref(UnsafeMutableRawPointer(owned).assumingMemoryBound(to: GObject.self), finalizationCallback, Unmanaged.passUnretained(ownedCounter).toOpaque())
            do {
                guard let wrapper = GTKLabel(adoptingOwnedNativeLabel: OpaquePointer(owned)) else {
                    XCTFail("owned GtkLabel was rejected by GTKLabel adoption")
                    return
                }
                let adoptedPointer = wrapper.withNativeWidget { $0 }
                XCTAssertEqual(adoptedPointer, OpaquePointer(owned))
            }
            XCTAssertEqual(ownedCounter.count, 1)

            let borrowedCounter = FinalizationCounter()
            guard let borrowed = gtk_label_new("borrowed-again") else { XCTFail(); return }
            _ = g_object_ref_sink(borrowed)
            ultra_gtk_object_weak_ref(UnsafeMutableRawPointer(borrowed).assumingMemoryBound(to: GObject.self), finalizationCallback, Unmanaged.passUnretained(borrowedCounter).toOpaque())
            XCTAssertNotNil(GTKLabel(retainingBorrowedNativeLabel: OpaquePointer(borrowed)))
            g_object_unref(borrowed)
            XCTAssertEqual(borrowedCounter.count, 1)
        }
    }

    func testGTKApplicationWindowLifecycleOnRealDisplay() {
        MainActor.assumeIsolated {
            var activated = false
            var presented = false
            let app = GTKApplication(applicationID: "com.uikitultra.c01.lifecycle")
                .onActivate { application in
                    activated = true
                    let window = application.makeWindow()
                    window.title = "UltraGTK C01"
                    window.setDefaultSize(width: 320, height: 180)
                    let box = GTKBox()
                    box.append(GTKLabel("native label"))
                    box.append(GTKButton("native button"))
                    window.setChild(box)
                    window.present()
                    presented = true
                    application.quit()
                }

            let status = app.run()
            XCTAssertEqual(status, 0)
            XCTAssertTrue(activated)
            XCTAssertTrue(presented)
        }
    }

    func testRepeatedRunDoesNotAccumulateActivationHandlers() {
        MainActor.assumeIsolated {
            let app = GTKApplication(applicationID: "com.uikitultra.c01.repeated", nonUnique: true)
            var activationCount = 0
            _ = app.onActivate { application in
                activationCount += 1
                application.quit()
            }
            XCTAssertEqual(app.run(), 0)
            XCTAssertEqual(app.run(), 0)
            XCTAssertEqual(activationCount, 1)
        }
    }
}

private final class FinalizationCounter {
    var count = 0
}

private let finalizationCallback: UltraGTKWeakNotify = { data, _ in
    guard let data else { return }
    Unmanaged<FinalizationCounter>.fromOpaque(data).takeUnretainedValue().count += 1
}
