import Foundation
import XCTest
@testable import UltraGTKGeneratorCore

final class M2FreezeTests: XCTestCase {
    private let additionalRepresentedFacts: [String: Set<String>] = [
        "Gtk.Box.method:set_spacing": ["child:attribute"],
        "Gtk.Box.method:get_spacing": ["child:attribute"],
        "Gtk.Widget.method:set_margin_top": ["child:attribute"],
        "Gtk.Widget.method:get_margin_top": ["child:attribute"],
        "Gtk.Widget.method:set_margin_bottom": ["child:attribute"],
        "Gtk.Widget.method:get_margin_bottom": ["child:attribute"],
        "Gtk.Widget.method:set_margin_start": ["child:attribute"],
        "Gtk.Widget.method:get_margin_start": ["child:attribute"],
        "Gtk.Widget.method:set_margin_end": ["child:attribute"],
        "Gtk.Widget.method:get_margin_end": ["child:attribute"],
        "Gtk.Window.method:get_title": ["child:attribute"],
        "Gtk.Widget.method:get_halign": ["child:attribute"], "Gtk.Widget.method:set_halign": ["child:attribute"],
        "Gtk.Widget.method:get_valign": ["child:attribute"], "Gtk.Widget.method:set_valign": ["child:attribute"]
    ]

    private let additionalExpectedCIdentifiers: [String: String] = [
        "Gtk.Box.method:set_spacing": "gtk_box_set_spacing",
        "Gtk.Box.method:get_spacing": "gtk_box_get_spacing",
        "Gtk.Widget.method:set_margin_top": "gtk_widget_set_margin_top",
        "Gtk.Widget.method:get_margin_top": "gtk_widget_get_margin_top",
        "Gtk.Widget.method:set_margin_bottom": "gtk_widget_set_margin_bottom",
        "Gtk.Widget.method:get_margin_bottom": "gtk_widget_get_margin_bottom",
        "Gtk.Widget.method:set_margin_start": "gtk_widget_set_margin_start",
        "Gtk.Widget.method:get_margin_start": "gtk_widget_get_margin_start",
        "Gtk.Widget.method:set_margin_end": "gtk_widget_set_margin_end",
        "Gtk.Widget.method:get_margin_end": "gtk_widget_get_margin_end",
        "Gtk.Window.method:get_title": "gtk_window_get_title",
        "Gtk.Widget.method:get_halign": "gtk_widget_get_halign",
        "Gtk.Widget.method:set_halign": "gtk_widget_set_halign",
        "Gtk.Widget.method:get_valign": "gtk_widget_get_valign",
        "Gtk.Widget.method:set_valign": "gtk_widget_set_valign"
    ]

    func testProductionPolicyHasExactAdditionalRepresentedFacts() throws {
        XCTAssertEqual(Set(additionalRepresentedFacts.keys).count, 15)
        for (subject, facts) in additionalRepresentedFacts {
            XCTAssertEqual(M2ProductionPolicy.representedFacts[subject], facts, subject)
            XCTAssertTrue(M2ProductionPolicy.semanticPolicy.represents(subject: subject, facts: ["child:attribute"]), subject)
            XCTAssertFalse(M2ProductionPolicy.semanticPolicy.represents(subject: subject, facts: ["child:attribute", "child:extra"]), subject)
            XCTAssertFalse(M2ProductionPolicy.semanticPolicy.represents(subject: subject, facts: ["child:changed"]), subject)
        }
    }

    func testProductionPolicyPreservesHistoricalAndRejectsUnknownFacts() throws {
        let historical: [String: Set<String>] = [
            "Gtk.Editable.method:get_text": ["child:attribute"],
            "Gtk.Editable.method:set_text": ["child:attribute"],
            "Gtk.ScrolledWindow.method:set_child": ["child:attribute"],
            "Gtk.ScrolledWindow.method:set_min_content_height": ["child:attribute"],
            "Gtk.Widget.method:has_focus": ["child:attribute"],
            "Gtk.Window.method:set_child": ["child:attribute"],
            "Gtk.Window.method:set_title": ["child:attribute"],
            "Gio.Application.method:run.parameter:argv": ["array-shape", "attribute:length=0", "attribute:zero-terminated=0"]
        ]
        for (subject, facts) in historical {
            XCTAssertEqual(M2ProductionPolicy.representedFacts[subject], facts, subject)
            XCTAssertTrue(M2ProductionPolicy.semanticPolicy.represents(subject: subject, facts: Array(facts)), subject)
        }
        XCTAssertFalse(M2ProductionPolicy.semanticPolicy.represents(subject: "Gtk.Unknown.method:missing", facts: ["child:attribute"]))
    }

    func testProductionPolicyHasExactAdditionalExpectedCIdentifiersAndHistoricalCoverage() throws {
        for (subject, identifier) in additionalExpectedCIdentifiers {
            XCTAssertEqual(M2ProductionPolicy.expectedCIdentifiers[subject], identifier, subject)
        }
        let historical: [String: String] = [
            "Gio.Application.method:quit": "g_application_quit", "Gio.Application.method:run": "g_application_run",
            "Gtk.Application.constructor:new": "gtk_application_new", "Gtk.ApplicationWindow.constructor:new": "gtk_application_window_new",
            "Gtk.Box.constructor:new": "gtk_box_new", "Gtk.Box.method:append": "gtk_box_append",
            "Gtk.Button.constructor:new_with_label": "gtk_button_new_with_label", "Gtk.Editable.method:get_text": "gtk_editable_get_text",
            "Gtk.Editable.method:set_text": "gtk_editable_set_text", "Gtk.Entry.constructor:new": "gtk_entry_new",
            "Gtk.Label.constructor:new": "gtk_label_new", "Gtk.Label.method:set_text": "gtk_label_set_text",
            "Gtk.ScrolledWindow.constructor:new": "gtk_scrolled_window_new", "Gtk.ScrolledWindow.method:set_child": "gtk_scrolled_window_set_child",
            "Gtk.ScrolledWindow.method:set_min_content_height": "gtk_scrolled_window_set_min_content_height", "Gtk.ScrolledWindow.method:set_policy": "gtk_scrolled_window_set_policy",
            "Gtk.Widget.method:get_height": "gtk_widget_get_height", "Gtk.Widget.method:get_width": "gtk_widget_get_width",
            "Gtk.Widget.method:grab_focus": "gtk_widget_grab_focus", "Gtk.Widget.method:has_focus": "gtk_widget_has_focus",
            "Gtk.Window.method:present": "gtk_window_present", "Gtk.Window.method:set_child": "gtk_window_set_child",
            "Gtk.Window.method:set_default_size": "gtk_window_set_default_size", "Gtk.Window.method:set_title": "gtk_window_set_title"
        ]
        for (subject, identifier) in historical { XCTAssertEqual(M2ProductionPolicy.expectedCIdentifiers[subject], identifier, subject) }
        XCTAssertEqual(M2ProductionPolicy.expectedCIdentifiers.count, 39)
    }

    func testSelectedNonSignalCIdentifierPolicyFailsClosed() throws {
        XCTAssertThrowsError(try M2ProductionAnalyzer.validateExpectedCIdentifier(subjectID: "Gtk.Box.method:unlisted", actual: "gtk_box_unlisted")) { error in
            guard case M2FreezeError.blocker = error else { return XCTFail("unexpected error: \(error)") }
        }
        XCTAssertThrowsError(try M2ProductionAnalyzer.validateExpectedCIdentifier(subjectID: "Gtk.Box.method:set_spacing", actual: "gtk_box_get_spacing")) { error in
            guard case M2FreezeError.blocker = error else { return XCTFail("unexpected error: \(error)") }
        }
        XCTAssertNoThrow(try M2ProductionAnalyzer.validateExpectedCIdentifier(subjectID: "Gtk.Box.method:set_spacing", actual: "gtk_box_set_spacing"))
    }

    func testProductionFixtureRetainsSignalSpecificSelectionPath() throws {
        let analysis = try T04BindingFixture.productionAnalysis()
        let clicked = try XCTUnwrap(analysis.selectedSubjects.first { $0.subjectID == "Gtk.Button.signal:clicked" })
        let activate = try XCTUnwrap(analysis.selectedSubjects.first { $0.subjectID == "Gio.Application.signal:activate" })
        XCTAssertEqual(clicked.semanticAttributes["action"], "1")
        XCTAssertEqual(activate.semanticAttributes["when"], "last")
    }

    func testExactFourInputConfigAndCanonicalOrdering() throws {
        let encoded = try JSONEncoder().encode(M2GIRInputSpec(inputs: M2GIRInputSpec.expectedInputs.reversed()))
        let decoded = try JSONDecoder().decode(M2GIRInputSpec.self, from: encoded)
        XCTAssertEqual(decoded.inputs.map { $0.logicalID.value }, ["GLib-2.0", "GObject-2.0", "Gio-2.0", "Gtk-4.0"].sorted())
        XCTAssertEqual(decoded.canonicalBytes(), try M2GIRInputSpec(inputs: M2GIRInputSpec.expectedInputs).canonicalBytes())
        XCTAssertEqual(decoded.inputs.count, 4)
    }

    func testInputConfigRejectsDuplicateMissingAdwAndPhysicalPaths() throws {
        let expected = M2GIRInputSpec.expectedInputs
        XCTAssertThrowsError(try M2GIRInputSpec(inputs: Array(expected.dropLast())))
        XCTAssertThrowsError(try M2GIRInputSpec(inputs: expected + [expected[0]]))
        let adw = M2GIRInput(logicalID: LogicalInputID(namespace: "Adw", version: "1"), namespace: "Adw", version: "1", rawSHA256: "0", sourcePackage: "libadwaita-1-dev", sourcePackageVersion: "1")
        XCTAssertThrowsError(try M2GIRInputSpec(inputs: Array(expected.dropLast()) + [adw]))
        let withPath = Data(#"{\"inputs\":[{\"logicalID\":\"GLib-2.0\",\"namespace\":\"GLib\",\"version\":\"2.0\",\"rawSHA256\":\"e5d3b01430bc08b4bc762c552699c3491cd08cbd82adee6b880b8d3508636f2d\",\"sourcePackage\":\"gir1.2-glib-2.0-dev\",\"sourcePackageVersion\":\"2.80.0-6ubuntu3.8\",\"physicalPath\":\"/tmp/forbidden.gir\"}]}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(M2GIRInputSpec.self, from: withPath))
    }

    func testOwnershipMatrixRejectsDuplicateMissingExtraAndCategoryMismatch() throws {
        let table = try ownershipTable()
        let selection = try SelectionSpec(roots: [try SelectionRoot(typeName: "Gtk.Factory", members: [SelectionMember(kind: .constructor, name: "new")])])
        let valid = ownershipRow(category: .transferNoneActuallyFloating, floating: true, action: .gObjectRefSinkExactlyOnce)
        XCTAssertNoThrow(try M2ConstructorOwnershipMatrix(constructors: [valid]).validate(selection: selection, table: table))
        XCTAssertThrowsError(try M2ConstructorOwnershipMatrix(constructors: [valid, valid]))
        let missing = try M2ConstructorOwnershipMatrix(constructors: [])
        XCTAssertThrowsError(try missing.validate(selection: selection, table: table))
        let extra = M2ConstructorOwnershipRow(subjectID: "Gtk.Other.constructor:new", cIdentifier: "gtk_other_new", resultType: "Gtk.Widget", resultCType: "GtkWidget*", girTransfer: .none, floatingInitial: true, ownershipCategory: .transferNoneActuallyFloating, adoptionAction: .gObjectRefSinkExactlyOnce, runtimeDecisionRequired: false, rationale: "synthetic")
        XCTAssertThrowsError(try M2ConstructorOwnershipMatrix(constructors: [extra]).validate(selection: selection, table: table))
        let mismatch = ownershipRow(category: .transferFullAlreadyOwnedNonFloating, floating: false, action: .adoptExactlyOneOwnedNativeRef)
        XCTAssertThrowsError(try M2ConstructorOwnershipMatrix(constructors: [mismatch]).validate(selection: selection, table: table))
    }

    func testOwnershipMatrixRejectsAmbiguousSelectedResult() throws {
        let table = try ownershipTable()
        let selection = try SelectionSpec(roots: [try SelectionRoot(typeName: "Gtk.Factory", members: [SelectionMember(kind: .constructor, name: "new")])])
        let ambiguous = ownershipRow(category: .ambiguousSelectedResult, floating: false, action: .noProductionCodegen)
        XCTAssertThrowsError(try M2ConstructorOwnershipMatrix(constructors: [ambiguous]).validate(selection: selection, table: table))
    }

    func testLedgerCanonicalOrderingAndExplicitDecisionStates() throws {
        let rows = [
            M2LedgerRow(subjectID: "ownership:Gtk.Factory.constructor:new", kind: .ownership, decision: .represented, detail: "category=transferNoneActuallyFloating", logicalInputID: "Gtk-4.0"),
            M2LedgerRow(subjectID: "type:Gtk.Widget", kind: .type, decision: .represented, detail: "abstract=true;constructible=false", logicalInputID: "Gtk-4.0"),
            M2LedgerRow(subjectID: "type:Gtk.Editable", kind: .type, decision: .represented, detail: "kind=interface", logicalInputID: "Gtk-4.0"),
            M2LedgerRow(subjectID: "member:Gtk.Button.signal:clicked", kind: .member, decision: .represented, detail: "action=1;when=first", logicalInputID: "Gtk-4.0"),
            M2LedgerRow(subjectID: "member:Gtk.Hidden.method:gone", kind: .member, decision: .notGeneratedAuthoritative, detail: "introspectable=0", logicalInputID: "Gtk-4.0"),
            M2LedgerRow(subjectID: "override:synthetic", kind: .member, decision: .overrideApplied, detail: "acknowledgeUnavailable", logicalInputID: "Gtk-4.0")
        ]
        let left = M2ClosureLedger(schemaVersion: 1, rows: rows)
        let right = M2ClosureLedger(schemaVersion: 1, rows: rows.reversed())
        XCTAssertEqual(left.canonicalBytes(), right.canonicalBytes())
        XCTAssertEqual(left.decisionCounts[.represented], 4)
        XCTAssertFalse(left.hasBlockers)
    }

    func testLedgerRejectsSelectedOrTransitiveUnresolvedSemantic() throws {
        let ledger = M2ClosureLedger(schemaVersion: 1, rows: [
            M2LedgerRow(subjectID: "diagnostic:UNSUPPORTED_SELECTED_SEMANTIC:Gtk.Widget.method:broken", kind: .diagnostic, decision: .blocker, detail: "unresolved selected semantic", logicalInputID: "Gtk-4.0"),
            M2LedgerRow(subjectID: "type-dependency:Gtk.Entry->Gtk.Editable", kind: .type, decision: .blocker, detail: "unresolved transitive interface", logicalInputID: "Gtk-4.0")
        ])
        XCTAssertTrue(ledger.hasBlockers)
        XCTAssertThrowsError(try ledger.requireNoBlockers())
    }

    private func ownershipRow(category: M2OwnershipCategory, floating: Bool, action: M2AdoptionAction) -> M2ConstructorOwnershipRow {
        M2ConstructorOwnershipRow(subjectID: "Gtk.Factory.constructor:new", cIdentifier: "gtk_factory_new", resultType: "Gtk.Widget", resultCType: "GtkWidget*", girTransfer: category == .transferFullAlreadyOwnedNonFloating ? .full : .none, floatingInitial: floating, ownershipCategory: category, adoptionAction: action, runtimeDecisionRequired: false, rationale: "synthetic ownership evidence")
    }

    private func ownershipTable() throws -> ResolutionTable {
        let xml = #"""
        <?xml version="1.0"?>
        <repository xmlns:c="http://www.gtk.org/introspection/c/1.0">
          <namespace name="Gtk" version="4.0">
            <class name="Widget" c:type="GtkWidget" abstract="1"/>
            <class name="Factory" c:type="GtkFactory" parent="Widget">
              <constructor name="new" c:identifier="gtk_factory_new">
                <return-value transfer-ownership="none"><type name="Widget" c:type="GtkWidget*"/></return-value>
              </constructor>
            </class>
          </namespace>
        </repository>
        """#
        let id = LogicalInputID(namespace: "Gtk", version: "4.0")
        let document = try GIRParser().parse(data: Data(xml.utf8), logicalID: id, physicalURL: URL(fileURLWithPath: "/tmp/m2-freeze-synthetic.gir"))
        return ResolutionTable(documents: [document])
    }
}
