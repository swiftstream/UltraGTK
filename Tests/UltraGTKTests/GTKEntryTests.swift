import Foundation
import UltraCGTK
import UltraGTKBridge
import XCTest
@testable import UltraGTK

private final class GTKEntryFinalizationCounter {
    var count = 0
}

private let gtkEntryFinalizationCallback: UltraGTKWeakNotify = { data, _ in
    guard let data else { return }
    Unmanaged<GTKEntryFinalizationCounter>
        .fromOpaque(data)
        .takeUnretainedValue()
        .count += 1
}

private final class GTKEntryCriticalCounter {
    var count = 0
}

private let gtkEntryLogHandler: GLogFunc = { _, level, _, userData in
    guard let userData else { return }
    if level.rawValue & G_LOG_LEVEL_CRITICAL.rawValue != 0 {
        Unmanaged<GTKEntryCriticalCounter>
            .fromOpaque(userData)
            .takeUnretainedValue()
            .count += 1
    }
}

private final class GTKEntryVisibilityDiagnosticCounter {
    var warnings = 0
    var criticals = 0
}

private let gtkEntryVisibilityLogHandler: GLogFunc = { _, level, _, userData in
    guard let userData else { return }
    let counter = Unmanaged<GTKEntryVisibilityDiagnosticCounter>
        .fromOpaque(userData)
        .takeUnretainedValue()
    if level.rawValue & G_LOG_LEVEL_CRITICAL.rawValue != 0 {
        counter.criticals += 1
    } else if level.rawValue & G_LOG_LEVEL_WARNING.rawValue != 0 {
        counter.warnings += 1
    }
}

final class GTKEntryTests: XCTestCase {
    override func setUp() {
        super.setUp()
        gtk_init()
    }

    @MainActor
    func testDefaultConstructionCreatesValidEntryWithEmptyText() {
        let entry = GTKEntry()
        let pointer = entry.withNativeWidget { $0 }
        XCTAssertNotEqual(pointer, OpaquePointer(bitPattern: 0))
        XCTAssertNotEqual(ultra_gtk_is_entry(UnsafeMutableRawPointer(pointer)), 0)
        XCTAssertEqual(entry.text, "")
    }

    @MainActor
    func testASCIITextRoundTrips() {
        let entry = GTKEntry()
        entry.text = "Hello, UltraGTK"
        XCTAssertEqual(entry.text, "Hello, UltraGTK")
    }

    @MainActor
    func testEmptyTextRoundTripsAfterNonEmptyText() {
        let entry = GTKEntry()
        entry.text = "temporary"
        entry.text = ""
        XCTAssertEqual(entry.text, "")
    }

    @MainActor
    func testNULFreeUnicodeTextRoundTrips() {
        let entry = GTKEntry()
        let value = "Привет, 世界 — e\u{301} 👩🏽‍🚀"
        entry.text = value
        XCTAssertEqual(entry.text, value)
    }

    func testRepresentabilityPredicateAcceptsRepresentableValues() {
        XCTAssertTrue(_gtkEntryTextIsRepresentable(""))
        XCTAssertTrue(_gtkEntryTextIsRepresentable("plain ASCII"))
        XCTAssertTrue(_gtkEntryTextIsRepresentable("Привет, 世界 — e\u{301} 👩🏽‍🚀"))
    }

    func testRepresentabilityPredicateRejectsEmbeddedNUL() {
        XCTAssertFalse(_gtkEntryTextIsRepresentable("\0"))
        XCTAssertFalse(_gtkEntryTextIsRepresentable("left\0right"))
    }

    func testSetterPreconditionsRepresentabilityBeforeCStringAndNativeSet() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/UltraGTK/GTKNativeHierarchy.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        let entryStart = try XCTUnwrap(source.range(of: "open class GTKEntry"))
        let entrySource = source[entryStart.lowerBound...]
        let textStart = try XCTUnwrap(entrySource.range(of: "public var text: String"))
        let textSource = entrySource[textStart.lowerBound...]
        let propertyEnd = try XCTUnwrap(textSource.range(of: "\n    }"))
        let propertySource = textSource[..<propertyEnd.lowerBound]

        let preconditionRange = try XCTUnwrap(propertySource.range(of: "precondition("))
        let predicateRange = try XCTUnwrap(
            propertySource.range(of: "_gtkEntryTextIsRepresentable(newValue)")
        )
        let withCStringRange = try XCTUnwrap(propertySource.range(of: "withCString"))
        let nativeSetRange = try XCTUnwrap(propertySource.range(of: "gtk_editable_set_text"))

        XCTAssertLessThan(preconditionRange.lowerBound, predicateRange.lowerBound)
        XCTAssertLessThan(predicateRange.lowerBound, withCStringRange.lowerBound)
        XCTAssertLessThan(withCStringRange.lowerBound, nativeSetRange.lowerBound)
    }

    @MainActor
    func testNativePointerIdentityIsStableAcrossTextOperations() {
        let entry = GTKEntry()
        let before = entry.withNativeWidget { $0 }
        entry.text = "first mutation"
        XCTAssertEqual(entry.text, "first mutation")
        XCTAssertEqual(entry.withNativeWidget { $0 }, before)
        entry.text = ""
        XCTAssertEqual(entry.text, "")
        XCTAssertEqual(entry.withNativeWidget { $0 }, before)
    }

    @MainActor
    func testOwnedNativeEntryAdoptionPreservesIdentityAndFinalizesOnce() {
        let counter = GTKEntryFinalizationCounter()
        guard let raw = gtk_entry_new() else { XCTFail("gtk_entry_new failed"); return }
        _ = g_object_ref_sink(raw)
        ultra_gtk_object_weak_ref(
            UnsafeMutableRawPointer(raw).assumingMemoryBound(to: GObject.self),
            gtkEntryFinalizationCallback,
            Unmanaged.passUnretained(counter).toOpaque()
        )

        do {
            guard let entry = GTKEntry(adoptingOwnedNativeEntry: OpaquePointer(raw)) else {
                XCTFail("owned GtkEntry was rejected")
                return
            }
            XCTAssertEqual(entry.withNativeWidget { $0 }, OpaquePointer(raw))
        }

        XCTAssertEqual(counter.count, 1)
    }

    @MainActor
    func testBorrowedNativeEntryAdoptionPreservesIdentityAndFinalizesOnce() {
        let counter = GTKEntryFinalizationCounter()
        guard let raw = gtk_entry_new() else { XCTFail("gtk_entry_new failed"); return }
        _ = g_object_ref_sink(raw)
        ultra_gtk_object_weak_ref(
            UnsafeMutableRawPointer(raw).assumingMemoryBound(to: GObject.self),
            gtkEntryFinalizationCallback,
            Unmanaged.passUnretained(counter).toOpaque()
        )

        do {
            guard let entry = GTKEntry(retainingBorrowedNativeEntry: OpaquePointer(raw)) else {
                XCTFail("borrowed GtkEntry was rejected")
                return
            }
            XCTAssertEqual(entry.withNativeWidget { $0 }, OpaquePointer(raw))
            g_object_unref(raw)
            XCTAssertEqual(counter.count, 0)
        }

        XCTAssertEqual(counter.count, 1)
    }

    @MainActor
    func testFloatingNativeEntryAdoptionPreservesIdentityAndFinalizesOnce() {
        let counter = GTKEntryFinalizationCounter()
        guard let raw = gtk_entry_new() else { XCTFail("gtk_entry_new failed"); return }
        ultra_gtk_object_weak_ref(
            UnsafeMutableRawPointer(raw).assumingMemoryBound(to: GObject.self),
            gtkEntryFinalizationCallback,
            Unmanaged.passUnretained(counter).toOpaque()
        )

        do {
            guard let entry = GTKEntry(sinkingFloatingNativeEntry: OpaquePointer(raw)) else {
                XCTFail("floating GtkEntry was rejected")
                return
            }
            XCTAssertEqual(entry.withNativeWidget { $0 }, OpaquePointer(raw))
        }

        XCTAssertEqual(counter.count, 1)
    }

    @MainActor
    func testWrongConcreteNativeWidgetIsRejectedWithoutGTKCriticals() {
        let criticals = GTKEntryCriticalCounter()
        let handlerID = g_log_set_handler(
            "Gtk",
            GLogLevelFlags(
                rawValue: G_LOG_LEVEL_CRITICAL.rawValue | G_LOG_LEVEL_WARNING.rawValue
            ),
            gtkEntryLogHandler,
            Unmanaged.passUnretained(criticals).toOpaque()
        )

        guard let label = gtk_label_new("wrong-entry") else {
            XCTFail("gtk_label_new failed")
            g_log_remove_handler("Gtk", handlerID)
            return
        }
        XCTAssertNil(GTKEntry(sinkingFloatingNativeEntry: OpaquePointer(label)))
        _ = g_object_ref_sink(label)
        g_object_unref(label)

        g_log_remove_handler("Gtk", handlerID)
        XCTAssertEqual(criticals.count, 0)
    }

    @MainActor
    private func nativeVisibility(of entry: GTKEntry) -> Bool {
        entry.withNativeWidget { pointer in
            gtk_entry_get_visibility(
                UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: GtkEntry.self)
            ) != 0
        }
    }

    @MainActor
    func testDefaultTextVisibilityIsTrueAndAgreesWithNativeGetter() {
        let entry = GTKEntry()
        XCTAssertTrue(entry.isTextVisible)
        XCTAssertTrue(nativeVisibility(of: entry))
    }

    @MainActor
    func testTextVisibilityRoundTripsAgreeWithNativeGetterAndPreservePointerAndText() {
        let entry = GTKEntry()
        let value = "Привет, 世界 — e\u{301} 👩🏽‍🚀"
        entry.text = value
        let before = entry.withNativeWidget { $0 }

        entry.isTextVisible = false
        XCTAssertFalse(entry.isTextVisible)
        XCTAssertFalse(nativeVisibility(of: entry))
        XCTAssertEqual(entry.withNativeWidget { $0 }, before)
        XCTAssertEqual(entry.text, value)

        entry.isTextVisible = true
        XCTAssertTrue(entry.isTextVisible)
        XCTAssertTrue(nativeVisibility(of: entry))
        XCTAssertEqual(entry.withNativeWidget { $0 }, before)
        XCTAssertEqual(entry.text, value)
    }

    @MainActor
    func testTextVisibilityTransitionsProduceNoCandidateDiagnostics() {
        let diagnostics = GTKEntryVisibilityDiagnosticCounter()
        let handlerID = g_log_set_handler(
            "Gtk",
            GLogLevelFlags(
                rawValue: G_LOG_LEVEL_WARNING.rawValue | G_LOG_LEVEL_CRITICAL.rawValue
            ),
            gtkEntryVisibilityLogHandler,
            Unmanaged.passUnretained(diagnostics).toOpaque()
        )

        let entry = GTKEntry()
        entry.text = "visibility-diagnostics"
        entry.isTextVisible = false
        XCTAssertFalse(entry.isTextVisible)
        entry.isTextVisible = true
        XCTAssertTrue(entry.isTextVisible)

        g_log_remove_handler("Gtk", handlerID)
        XCTAssertEqual(diagnostics.warnings, 0)
        XCTAssertEqual(diagnostics.criticals, 0)
    }
}
