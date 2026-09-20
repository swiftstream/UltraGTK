import Foundation
import XCTest
@testable import UltraGTKGeneratorCore

final class GeneratorCoreTests: XCTestCase {
    private var fixtureRoot: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures") }
    private func fixture(_ name: String) throws -> Data { try Data(contentsOf: fixtureRoot.appendingPathComponent(name)) }
    private func parsedDocuments() throws -> [GIRDocument] {
        let parser = GIRParser()
        let mainURL = fixtureRoot.appendingPathComponent("Gtk-4.0.gir")
        let depURL = fixtureRoot.appendingPathComponent("Dep-1.0.gir")
        return [try parser.parse(data: try fixture("Gtk-4.0.gir"), logicalID: LogicalInputID(namespace: "Gtk", version: "4.0"), physicalURL: mainURL),
                try parser.parse(data: try fixture("Dep-1.0.gir"), logicalID: LogicalInputID(namespace: "Dep", version: "1.0"), physicalURL: depURL)]
    }

    private func parsed(_ name: String, namespace: String, version: String) throws -> GIRDocument {
        let parser = GIRParser()
        return try parser.parse(data: fixture(name), logicalID: LogicalInputID(namespace: namespace, version: version), physicalURL: fixtureRoot.appendingPathComponent(name))
    }

    private func parsedInvalidValues() throws -> GIRDocument {
        let xml = #"""
        <?xml version="1.0"?>
        <repository xmlns:c="http://www.gtk.org/introspection/c/1.0">
          <namespace name="Invalid" version="1.0">
            <class name="Sample">
              <method name="bad-direction"><parameters><parameter name="value" direction="sideways"><type name="gint"/></parameter></parameters><return-value><type name="none"/></return-value></method>
              <method name="bad-transfer"><parameters><parameter name="value" transfer-ownership="borrowed"><type name="gint"/></parameter></parameters><return-value transfer-ownership="borrowed"><type name="none"/></return-value></method>
              <method name="bad-indices"><parameters><parameter name="value" closure="-1" destroy="not-an-index"><type name="gint"/></parameter></parameters><return-value><type name="none"/></return-value></method>
              <method name="bad-booleans"><parameters><parameter name="value" nullable="maybe" allow-none="2" caller-allocates="yes" introspectable="truth"><type name="gint"/></parameter></parameters><return-value nullable="wat" allow-none="3" caller-allocates="perhaps" introspectable="truth"><type name="none"/></return-value></method>
            </class>
            <class name="BadAbstract" abstract="maybe" introspectable="maybe"/>
            <callback name="BadCallback"><parameters><parameter name="handler" scope="sometimes"><type name="gpointer"/></parameter></parameters><return-value><type name="none"/></return-value></callback>
          </namespace>
        </repository>
        """#
        return try GIRParser().parse(data: Data(xml.utf8), logicalID: LogicalInputID(namespace: "Invalid", version: "1.0"), physicalURL: URL(fileURLWithPath: "/tmp/invalid-values.gir"))
    }

    func testSHA256VectorsAndFileIdentity() throws {
        XCTAssertEqual(ProjectSHA256.hash(Data()), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(ProjectSHA256.hash(Data("abc".utf8)), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        let multi = "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"
        XCTAssertEqual(ProjectSHA256.hash(Data(multi.utf8)), "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
        let expected = ProjectSHA256.hash(Data("identical bytes".utf8))
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("gtk-generator-sha-test-\(UUID().uuidString)")
        try Data("identical bytes".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(try ProjectSHA256.hash(fileAt: url), expected)
    }

    func testCanonicalObjectNormalizesInsertionOrderAndEscaping() {
        let first = CanonicalValue.object(["z": .integer(2), "a": .string("line\n\"quote"), "b": .array([.bool(true), .null])]).encodedData()
        let second = CanonicalValue.object(["b": .array([.bool(true), .null]), "a": .string("line\n\"quote"), "z": .integer(2)]).encodedData()
        XCTAssertEqual(first, second)
        XCTAssertEqual(String(decoding: first, as: UTF8.self).last, "\n")
    }

    func testLogicalInputIdentityIgnoresPhysicalRoot() throws {
        let bytes = try fixture("Gtk-4.0.gir")
        let parser = GIRParser()
        let left = try parser.parse(data: bytes, logicalID: LogicalInputID(namespace: "Gtk", version: "4.0"), physicalURL: URL(fileURLWithPath: "/tmp/first/Gtk-4.0.gir"))
        let right = try parser.parse(data: bytes, logicalID: LogicalInputID(namespace: "Gtk", version: "4.0"), physicalURL: URL(fileURLWithPath: "/var/tmp/second/Gtk-4.0.gir"))
        XCTAssertEqual(left.identity, right.identity)
        XCTAssertEqual(left.canonicalBytes, right.canonicalBytes)
        XCTAssertFalse(left.canonicalBytes.contains(Data("/tmp/first".utf8)))
    }

    func testMalformedOrUnshapedGIRFailsExplicitly() {
        XCTAssertThrowsError(try GIRParser().parse(data: Data("<repository><namespace".utf8), logicalID: LogicalInputID(namespace: "Bad", version: "1.0"), physicalURL: URL(fileURLWithPath: "/tmp/bad.gir")))
    }

    func testParserPreservesSelectedMetadata() throws {
        let gtk = try parsedDocuments().first { $0.identity.namespace == "Gtk" }!
        let button = try XCTUnwrap(gtk.types.first { $0.name == "Button" })
        XCTAssertEqual(button.parent?.qualifiedName, "Gtk.Widget")
        XCTAssertEqual(button.interfaces.first?.qualifiedName, "Gtk.Clickable")
        let setLabel = try XCTUnwrap(button.members.first { $0.name == "set-label" })
        XCTAssertEqual(setLabel.parameters.first?.allowNone, true)
        XCTAssertEqual(setLabel.parameters.first?.transfer, TransferOwnership.none)
        XCTAssertTrue(button.members.contains { $0.unsupportedFacts.contains("introspectable=0") })
        let callback = try XCTUnwrap(gtk.types.first { $0.name == "Handler" })
        XCTAssertEqual(callback.callbackParameters.first?.closureIndex, 1)
        XCTAssertEqual(callback.callbackParameters.first?.destroyIndex, 2)
        XCTAssertEqual(callback.callbackParameters.first?.scope, "notified")
        XCTAssertEqual(gtk.functions.first?.subjectID, "Gtk.function:get-major-version")
    }

    func testEnumerationAndBitfieldValuesPreserveSemanticFields() throws {
        let document = try parsed("EnumFlags-1.0.gir", namespace: "Synthetic", version: "1.0")
        let mode = try XCTUnwrap(document.types.first { $0.name == "Mode" })
        let flags = try XCTUnwrap(document.types.first { $0.name == "Flags" })
        XCTAssertEqual(mode.members, [])
        XCTAssertEqual(mode.enumValues.map(\.name), ["first", "second"])
        XCTAssertEqual(mode.enumValues.first?.rawValue, "-2")
        XCTAssertEqual(mode.enumValues.first?.cIdentifier, "SYNTHETIC_MODE_FIRST")
        XCTAssertEqual(mode.enumValues.first?.glibNick, "first-nick")
        XCTAssertEqual(mode.enumValues.first?.semanticAttributes["since"], "1.2")
        XCTAssertEqual(flags.enumValues.map(\.name), ["fast", "none"])
        XCTAssertEqual(flags.enumValues.first?.rawValue, "1<<3")
        XCTAssertEqual(flags.enumValues.first?.cIdentifier, "SYNTHETIC_FLAGS_FAST")
        XCTAssertEqual(flags.enumValues.first?.glibNick, "fast-nick")
        XCTAssertEqual(flags.enumValues.first?.semanticAttributes["deprecated-version"], "1.5")
    }

    func testConstructibilityIsKindAwareAndSelectionPreservesIt() throws {
        let xml = #"<?xml version="1.0"?><repository xmlns:c="http://www.gtk.org/introspection/c/1.0"><namespace name="Synthetic" version="1.0"><class name="Concrete"/><class name="Abstract" abstract="1"/><interface name="Interface"/><enumeration name="Enumeration"><member name="value" value="0"/></enumeration><bitfield name="Bitfield"><member name="value" value="1"/></bitfield><callback name="Callback"><return-value><type name="none"/></return-value></callback><record name="Record"/><union name="Union"/></namespace></repository>"#
        let document = try GIRParser().parse(data: Data(xml.utf8), logicalID: LogicalInputID(namespace: "Synthetic", version: "1.0"), physicalURL: URL(fileURLWithPath: "/tmp/constructibility.gir"))
        let types = Dictionary(uniqueKeysWithValues: document.types.map { ($0.name, $0) })

        XCTAssertTrue(types["Concrete"]?.constructible == true)
        XCTAssertFalse(types["Abstract"]?.constructible == true)
        for name in ["Interface", "Enumeration", "Bitfield", "Callback", "Record", "Union"] {
            XCTAssertFalse(types[name]?.constructible == true, "non-class type unexpectedly constructible: \(name)")
        }

        let selected = try XCTUnwrap(types["Enumeration"]).selectingMembers([])
        XCTAssertFalse(selected.constructible)
        XCTAssertEqual(selected.enumValues, types["Enumeration"]?.enumValues)
        XCTAssertTrue(try XCTUnwrap(types["Concrete"]).selectingMembers([]).constructible)
    }

    func testInvalidAbstractValueFailsClosedWithoutTrustingConstructibility() throws {
        let xml = #"<?xml version="1.0"?><repository><namespace name="Synthetic" version="1.0"><class name="InvalidAbstract" abstract="maybe"/></namespace></repository>"#
        let document = try GIRParser().parse(data: Data(xml.utf8), logicalID: LogicalInputID(namespace: "Synthetic", version: "1.0"), physicalURL: URL(fileURLWithPath: "/tmp/invalid-abstract.gir"))
        let type = try XCTUnwrap(document.types.first)
        XCTAssertTrue(type.constructible)
        XCTAssertTrue(type.unsupportedFacts.contains("invalid:abstract=maybe"))
        let selection = try SelectionSpec(roots: [try SelectionRoot(typeName: type.subjectID, typeOnly: true)])
        let result = SelectedClosureResolver(table: ResolutionTable(documents: [document])).discover(selection: selection)
        XCTAssertTrue(result.hasErrors)
        XCTAssertTrue(result.types.isEmpty)
        XCTAssertTrue(result.diagnostics.contains { $0.code == "UNSUPPORTED_SELECTED_SEMANTIC" && $0.subjectID == type.subjectID })
    }

    func testConstructibilityChangesCanonicalNativeIRBytes() throws {
        let concreteXML = #"<?xml version="1.0"?><repository><namespace name="Synthetic" version="1.0"><class name="Sample"/></namespace></repository>"#
        let abstractXML = #"<?xml version="1.0"?><repository><namespace name="Synthetic" version="1.0"><class name="Sample" abstract="1"/></namespace></repository>"#
        let concrete = try GIRParser().parse(data: Data(concreteXML.utf8), logicalID: LogicalInputID(namespace: "Synthetic", version: "1.0"), physicalURL: URL(fileURLWithPath: "/tmp/constructibility-concrete.gir")).types[0]
        let abstract = try GIRParser().parse(data: Data(abstractXML.utf8), logicalID: LogicalInputID(namespace: "Synthetic", version: "1.0"), physicalURL: URL(fileURLWithPath: "/tmp/constructibility-abstract.gir")).types[0]
        XCTAssertTrue(concrete.constructible)
        XCTAssertFalse(abstract.constructible)
        XCTAssertNotEqual(concrete.canonicalValue.encodedData(), abstract.canonicalValue.encodedData())
    }

    func testEnumValueCanonicalOrderAndSelectionPreservationAreDeterministic() throws {
        let fixture = try fixture("EnumFlags-1.0.gir")
        let reversed = Data(String(decoding: fixture, as: UTF8.self).replacingOccurrences(of: "      <member name=\"first\" value=\"-2\" c:identifier=\"SYNTHETIC_MODE_FIRST\" glib:nick=\"first-nick\" since=\"1.2\"/>\n      <member name=\"second\" value=\"7\" c:identifier=\"SYNTHETIC_MODE_SECOND\" glib:nick=\"second-nick\"/>", with: "      <member name=\"second\" value=\"7\" c:identifier=\"SYNTHETIC_MODE_SECOND\" glib:nick=\"second-nick\"/>\n      <member name=\"first\" value=\"-2\" c:identifier=\"SYNTHETIC_MODE_FIRST\" glib:nick=\"first-nick\" since=\"1.2\"/>").utf8)
        let parser = GIRParser()
        let left = try parser.parse(data: fixture, logicalID: LogicalInputID(namespace: "Synthetic", version: "1.0"), physicalURL: URL(fileURLWithPath: "/tmp/enum-left.gir"))
        let right = try parser.parse(data: reversed, logicalID: LogicalInputID(namespace: "Synthetic", version: "1.0"), physicalURL: URL(fileURLWithPath: "/tmp/enum-right.gir"))
        let leftMode = try XCTUnwrap(left.types.first { $0.name == "Mode" })
        let rightMode = try XCTUnwrap(right.types.first { $0.name == "Mode" })
        XCTAssertEqual(leftMode.enumValues, rightMode.enumValues)
        XCTAssertEqual(leftMode.canonicalValue.encodedData(), rightMode.canonicalValue.encodedData())
        XCTAssertEqual(leftMode.selectingMembers([]).enumValues, leftMode.enumValues)
    }

    func testSelectedEnumValueUnknownAttributeHardDiagnoses() throws {
        let xml = #"<?xml version="1.0"?><repository xmlns:c="http://www.gtk.org/introspection/c/1.0"><namespace name="Synthetic" version="1.0"><enumeration name="Mode"><member name="first" value="0" c:identifier="SYNTHETIC_MODE_FIRST" semantic-mystery="retained-as-unsupported"/></enumeration></namespace></repository>"#
        let document = try GIRParser().parse(data: Data(xml.utf8), logicalID: LogicalInputID(namespace: "Synthetic", version: "1.0"), physicalURL: URL(fileURLWithPath: "/tmp/enum-unknown.gir"))
        let selection = try SelectionSpec(roots: [try SelectionRoot(typeName: "Synthetic.Mode", typeOnly: true)])
        let result = SelectedClosureResolver(table: ResolutionTable(documents: [document])).discover(selection: selection)
        XCTAssertTrue(result.diagnostics.contains { $0.code == "UNSUPPORTED_SELECTED_SEMANTIC" && $0.subjectID == "Synthetic.Mode.value:first" && $0.detail.contains("attribute:semantic-mystery=retained-as-unsupported") })
    }

    func testIntrospectableZeroEnumValueIsExplicitAndNotRepresented() throws {
        let xml = #"<?xml version="1.0"?><repository xmlns:c="http://www.gtk.org/introspection/c/1.0"><namespace name="Synthetic" version="1.0"><enumeration name="Mode"><member name="hidden" value="0" introspectable="0" c:identifier="SYNTHETIC_MODE_HIDDEN"/></enumeration></namespace></repository>"#
        let document = try GIRParser().parse(data: Data(xml.utf8), logicalID: LogicalInputID(namespace: "Synthetic", version: "1.0"), physicalURL: URL(fileURLWithPath: "/tmp/enum-hidden.gir"))
        let value = try XCTUnwrap(document.types.first { $0.name == "Mode" }?.enumValues.first)
        XCTAssertFalse(value.introspectable)
        XCTAssertTrue(value.unsupportedFacts.contains("introspectable=0"))
        let selection = try SelectionSpec(roots: [try SelectionRoot(typeName: "Synthetic.Mode", typeOnly: true)])
        let result = SelectedClosureResolver(table: ResolutionTable(documents: [document])).discover(selection: selection)
        XCTAssertTrue(result.hasErrors)
        XCTAssertTrue(result.diagnostics.contains { $0.subjectID == value.subjectID })
    }

    func testMissingMandatoryEnumValueNameOrRawValueFailsClosed() {
        let missingName = #"<?xml version="1.0"?><repository><namespace name="Synthetic" version="1.0"><enumeration name="Mode"><member value="0"/></enumeration></namespace></repository>"#
        let missingValue = #"<?xml version="1.0"?><repository><namespace name="Synthetic" version="1.0"><enumeration name="Mode"><member name="first"/></enumeration></namespace></repository>"#
        for xml in [missingName, missingValue] {
            XCTAssertThrowsError(try GIRParser().parse(data: Data(xml.utf8), logicalID: LogicalInputID(namespace: "Synthetic", version: "1.0"), physicalURL: URL(fileURLWithPath: "/tmp/enum-missing.gir")))
        }
    }

    func testEnumValueLedgerRowsAreCompleteAndBlockingDefinitionsAreCaught() throws {
        let document = try parsed("EnumFlags-1.0.gir", namespace: "Synthetic", version: "1.0")
        let table = ResolutionTable(documents: [document])
        let selection = try SelectionSpec(roots: [try SelectionRoot(typeName: "Synthetic.Mode", typeOnly: true)])
        let closure = SelectedClosureResolver(table: table).discover(selection: selection)
        let ledger = M2ProductionAnalyzer.buildLedger(inputSpec: try M2GIRInputSpec(inputs: M2GIRInputSpec.expectedInputs), selection: selection, overrides: try OverrideSpec(rules: []), table: table, closure: closure, selectedSubjects: [], ownership: try M2ConstructorOwnershipMatrix(constructors: []))
        let valueRows = ledger.rows.filter { $0.kind == .enumValue }
        XCTAssertEqual(valueRows.count, 2)
        XCTAssertTrue(valueRows.allSatisfy { $0.decision == .represented })
        XCTAssertTrue(valueRows.contains { $0.detail.contains("rawValue=-2") && $0.detail.contains("SYNTHETIC_MODE_FIRST") })

        let badXML = #"<?xml version="1.0"?><repository xmlns:c="http://www.gtk.org/introspection/c/1.0"><namespace name="Synthetic" version="1.0"><enumeration name="Mode"><member name="first" value="0" semantic-mystery="blocking"/></enumeration></namespace></repository>"#
        let badDocument = try GIRParser().parse(data: Data(badXML.utf8), logicalID: LogicalInputID(namespace: "Synthetic", version: "1.0"), physicalURL: URL(fileURLWithPath: "/tmp/enum-blocking.gir"))
        let badTable = ResolutionTable(documents: [badDocument])
        let badClosure = SelectedClosureResolver(table: badTable).discover(selection: selection)
        let badLedger = M2ProductionAnalyzer.buildLedger(inputSpec: try M2GIRInputSpec(inputs: M2GIRInputSpec.expectedInputs), selection: selection, overrides: try OverrideSpec(rules: []), table: badTable, closure: badClosure, selectedSubjects: [], ownership: try M2ConstructorOwnershipMatrix(constructors: []))
        XCTAssertTrue(badLedger.rows.contains { $0.kind == .enumValue && $0.decision == .blocker })
        XCTAssertTrue(badLedger.hasBlockers)
    }

    func testSelectedEmptyEnumDefinitionIsBlocking() throws {
        let xml = #"<?xml version="1.0"?><repository><namespace name="Synthetic" version="1.0"><enumeration name="Empty"/></namespace></repository>"#
        let document = try GIRParser().parse(data: Data(xml.utf8), logicalID: LogicalInputID(namespace: "Synthetic", version: "1.0"), physicalURL: URL(fileURLWithPath: "/tmp/enum-empty.gir"))
        let selection = try SelectionSpec(roots: [try SelectionRoot(typeName: "Synthetic.Empty", typeOnly: true)])
        let result = SelectedClosureResolver(table: ResolutionTable(documents: [document])).discover(selection: selection)
        XCTAssertTrue(result.diagnostics.contains { $0.code == "EMPTY_SELECTED_ENUM_DEFINITION" })
    }

    func testParserPreservesReturnOwnershipNestedCTypeAndCallbackReturnModel() throws {
        let gtk = try parsedDocuments().first { $0.identity.namespace == "Gtk" }!
        let button = try XCTUnwrap(gtk.types.first { $0.name == "Button" })
        let constructor = try XCTUnwrap(button.members.first { $0.kind == .constructor && $0.name == "new" })
        XCTAssertEqual(constructor.returnValue?.transfer, .full)
        XCTAssertEqual(constructor.returnValue?.type.cType, "GtkButton*")
        let show = try XCTUnwrap(gtk.types.first { $0.name == "Widget" }?.members.first { $0.name == "show" })
        XCTAssertEqual(show.returnValue?.transfer, TransferOwnership.none)
        XCTAssertEqual(show.returnValue?.type.cType, "void")
        let setLabel = try XCTUnwrap(button.members.first { $0.name == "set-label" })
        XCTAssertEqual(setLabel.returnValue?.transfer, TransferOwnership.none)
        XCTAssertEqual(setLabel.returnValue?.type.cType, "void")
        XCTAssertEqual(setLabel.parameters.first?.type.cType, "const gchar*")
        let callback = try XCTUnwrap(gtk.types.first { $0.name == "Handler" })
        XCTAssertEqual(callback.callbackReturnValue?.transfer, .unspecified)
        XCTAssertEqual(callback.callbackReturnValue?.type.cType, "void")
        XCTAssertEqual(callback.callbackReturnValue?.type, TypeReference(name: "none", cType: "void", semanticAttributes: ["name": "none", "c:type": "void"]))
    }

    func testCanonicalReturnTransferIsMeaningful() throws {
        let original = try parsed("Gtk-4.0.gir", namespace: "Gtk", version: "4.0")
        let changedBytes = Data(String(decoding: try fixture("Gtk-4.0.gir"), as: UTF8.self).replacingOccurrences(of: "transfer-ownership=\"full\"", with: "transfer-ownership=\"none\"").utf8)
        let changed = try GIRParser().parse(data: changedBytes, logicalID: LogicalInputID(namespace: "Gtk", version: "4.0"), physicalURL: URL(fileURLWithPath: "/tmp/changed.gir"))
        let originalReturn = try XCTUnwrap(original.types.first { $0.name == "Button" }?.members.first { $0.name == "new" }?.returnValue)
        let changedReturn = try XCTUnwrap(changed.types.first { $0.name == "Button" }?.members.first { $0.name == "new" }?.returnValue)
        XCTAssertNotEqual(originalReturn.canonicalValue.encodedData(), changedReturn.canonicalValue.encodedData())
    }

    func testSelectionAndOverrideValidation() throws {
        XCTAssertThrowsError(try SelectionRoot(typeName: "Button"))
        let member = SelectionMember(kind: .method, name: "unsupported")
        let root = try SelectionRoot(typeName: "Gtk.Button", members: [member])
        XCTAssertThrowsError(try SelectionRoot(typeName: "Gtk.Button", members: [member], typeOnly: true))
        XCTAssertThrowsError(try SelectionSpec(roots: [root, root]))
        XCTAssertThrowsError(try OverrideRule(id: "x", target: "Gtk.Button", kind: .mapType, rationale: ""))
        XCTAssertThrowsError(try OverrideSpec(rules: [try OverrideRule(id: "x", target: "Gtk.Button", kind: .acknowledgeUnavailable, rationale: "known") , try OverrideRule(id: "x", target: "Gtk.Widget", kind: .acknowledgeUnavailable, rationale: "duplicate")]))
        XCTAssertThrowsError(try OverrideSpec(rules: [try OverrideRule(id: "one", target: "Gtk.Button", kind: .acknowledgeUnavailable, rationale: "first"), try OverrideRule(id: "two", target: "Gtk.Button", kind: .acknowledgeUnavailable, rationale: "conflict")]))
        let invalidJSON = Data(#"{"roots":[{"typeName":"Gtk.Button","members":[{"kind":"method","name":"set-label"},{"kind":"method","name":"set-label"}]}]}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(SelectionSpec.self, from: invalidJSON))
        let conflictingSelectionJSON = Data(#"{"roots":[{"typeName":"Gtk.Button","members":[{"kind":"method","name":"set-label"}],"typeOnly":true}]}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(SelectionSpec.self, from: conflictingSelectionJSON))
        let invalidOverrideJSON = Data(#"{"rules":[{"id":"bad","target":"Gtk.Button","kind":"mapType","rationale":"missing payload"}]}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(OverrideSpec.self, from: invalidOverrideJSON))
        let conflictingTargetJSON = Data(#"{"rules":[{"id":"one","target":"Gtk.Button","kind":"acknowledgeUnavailable","rationale":"first"},{"id":"two","target":"Gtk.Button","kind":"acknowledgeUnavailable","rationale":"conflict"}]}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(OverrideSpec.self, from: conflictingTargetJSON))
        let duplicateIDJSON = Data(#"{"rules":[{"id":"same","target":"Gtk.Button","kind":"acknowledgeUnavailable","rationale":"first"},{"id":"same","target":"Gtk.Widget","kind":"acknowledgeUnavailable","rationale":"duplicate"}]}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(OverrideSpec.self, from: duplicateIDJSON))
    }

    func testResolutionIsIndependentOfInputOrder() throws {
        let documents = try parsedDocuments()
        let first = ResolutionTable(documents: documents)
        let second = ResolutionTable(documents: documents.reversed())
        XCTAssertEqual(first.canonicalBytes(), second.canonicalBytes())
        let result = first.resolve(TypeReference(name: "Code", namespace: "Dep"), from: "Gtk")
        XCTAssertEqual(try result.get().subjectID, "Dep.Code")
    }

    func testSelectedClosureIncludesParentInterfaceAndCallbackAndIsCycleSafe() throws {
        let documents = try parsedDocuments()
        let table = ResolutionTable(documents: documents)
        let selection = try SelectionSpec(roots: [try SelectionRoot(typeName: "Gtk.Button", members: [
            SelectionMember(kind: .signal, name: "clicked")
        ])])
        let result = SelectedClosureResolver(table: table).discover(selection: selection)
        XCTAssertTrue(result.types.contains { $0.subjectID == "Gtk.Button" })
        XCTAssertTrue(result.types.contains { $0.subjectID == "Gtk.Widget" })
        XCTAssertTrue(result.types.contains { $0.subjectID == "Gtk.Clickable" })
        XCTAssertTrue(result.types.contains { $0.subjectID == "Gtk.Handler" })
        XCTAssertEqual(result.types.first { $0.subjectID == "Gtk.Button" }?.members.map(\.name), ["clicked"])
        XCTAssertFalse(result.hasErrors)
        XCTAssertEqual(result.types.map(\.subjectID), result.types.map(\.subjectID).sorted())
    }

    func testUnsupportedSelectedSemanticRequiresNarrowOverrideAndRemainsAuditable() throws {
        let table = ResolutionTable(documents: try parsedDocuments())
        let selection = try SelectionSpec(roots: [try SelectionRoot(typeName: "Gtk.Button", members: [SelectionMember(kind: .method, name: "unsupported")])])
        let without = SelectedClosureResolver(table: table).discover(selection: selection)
        XCTAssertTrue(without.diagnostics.contains { $0.code == "UNSUPPORTED_SELECTED_SEMANTIC" && $0.subjectID.contains("unsupported") })
        let override = try OverrideSpec(rules: [try OverrideRule(id: "ack-unsupported", target: "Gtk.Button.method:unsupported", kind: .acknowledgeUnavailable, rationale: "Synthetic fixture deliberately marks this member unavailable")])
        let with = SelectedClosureResolver(table: table).discover(selection: selection, overrides: override)
        XCTAssertFalse(with.hasErrors)
        XCTAssertEqual(with.appliedOverrides.first?.ruleID, "ack-unsupported")
        XCTAssertTrue(with.canonicalBytes().contains(Data("ack-unsupported".utf8)))
    }

    func testSemanticAuditFailsClosedForUnknownSelectedAttributeAndUnsupportedShapes() throws {
        let table = ResolutionTable(documents: try parsedDocuments())
        let unknown = try SelectionSpec(roots: [try SelectionRoot(typeName: "Gtk.Button", members: [SelectionMember(kind: .method, name: "unknown-attribute")])])
        let unknownResult = SelectedClosureResolver(table: table).discover(selection: unknown)
        XCTAssertTrue(unknownResult.diagnostics.contains { $0.code == "UNSUPPORTED_SELECTED_SEMANTIC" && $0.subjectID == "Gtk.Button.method:unknown-attribute" && $0.detail.contains("attribute:semantic-mystery=retained-as-unsupported") })
        let shaped = try SelectionSpec(roots: [try SelectionRoot(typeName: "Gtk.Button", members: [SelectionMember(kind: .method, name: "unsupported-shape")])])
        let shapedResult = SelectedClosureResolver(table: table).discover(selection: shaped)
        XCTAssertTrue(shapedResult.diagnostics.contains { $0.code == "UNSUPPORTED_SELECTED_SEMANTIC" && $0.subjectID.contains("unsupported-shape.parameter:items") })
        XCTAssertTrue(shapedResult.diagnostics.contains { $0.code == "UNSUPPORTED_SELECTED_SEMANTIC" && $0.subjectID.contains("unsupported-shape.return") })
    }

    func testNestedUnsupportedValuesUseStableOverrideAwareSubjects() throws {
        let table = ResolutionTable(documents: try parsedDocuments())
        let selection = try SelectionSpec(roots: [try SelectionRoot(typeName: "Gtk.Button", members: [SelectionMember(kind: .method, name: "unsupported-shape")])])
        let without = SelectedClosureResolver(table: table).discover(selection: selection)
        XCTAssertTrue(without.diagnostics.contains { $0.code == "UNSUPPORTED_SELECTED_SEMANTIC" && $0.subjectID == "Gtk.Button.method:unsupported-shape.parameter:items" })
        XCTAssertTrue(without.diagnostics.contains { $0.code == "UNSUPPORTED_SELECTED_SEMANTIC" && $0.subjectID == "Gtk.Button.method:unsupported-shape.return" })

        let parameterRule = try OverrideRule(id: "nested-parameter", target: "Gtk.Button.method:unsupported-shape.parameter:items", kind: .acknowledgeUnavailable, rationale: "Nested shape is intentionally not executable in T02.")
        let returnRule = try OverrideRule(id: "nested-return", target: "Gtk.Button.method:unsupported-shape.return", kind: .excludeFromSelectedOutput, rationale: "Nested shape is intentionally not executable in T02.")
        let nested = SelectedClosureResolver(table: table).discover(selection: selection, overrides: try OverrideSpec(rules: [parameterRule, returnRule]))
        XCTAssertTrue(nested.diagnostics.contains { $0.code == "UNSUPPORTED_OVERRIDE_BEHAVIOR" && $0.subjectID == parameterRule.target })
        XCTAssertTrue(nested.diagnostics.contains { $0.code == "UNSUPPORTED_OVERRIDE_BEHAVIOR" && $0.subjectID == returnRule.target })
        XCTAssertFalse(nested.appliedOverrides.contains { $0.target == parameterRule.target || $0.target == returnRule.target })
    }

    func testT02MappingAndClassificationOverridesNeverSilentlySucceed() throws {
        let table = ResolutionTable(documents: try parsedDocuments())
        let selection = try SelectionSpec(roots: [try SelectionRoot(typeName: "Gtk.Button", members: [SelectionMember(kind: .constructor, name: "new")])])
        let map = try OverrideRule(id: "map-supported", target: "Gtk.Button.method:new", kind: .mapType, rationale: "T02 canary", payload: "Gtk.Widget")
        let mapResult = SelectedClosureResolver(table: table).discover(selection: selection, overrides: try OverrideSpec(rules: [map]))
        XCTAssertTrue(mapResult.diagnostics.contains { $0.code == "UNSUPPORTED_OVERRIDE_BEHAVIOR" && $0.subjectID == map.target })

        let classify = try OverrideRule(id: "classify-unsupported", target: "Gtk.Button.method:unsupported", kind: .classifySemantic, rationale: "T02 canary", payload: "unavailable")
        let classifyResult = SelectedClosureResolver(table: table).discover(selection: try SelectionSpec(roots: [try SelectionRoot(typeName: "Gtk.Button", members: [SelectionMember(kind: .method, name: "unsupported")])]), overrides: try OverrideSpec(rules: [classify]))
        XCTAssertTrue(classifyResult.diagnostics.contains { $0.code == "UNSUPPORTED_OVERRIDE_BEHAVIOR" && $0.subjectID == classify.target })

        let exclude = try OverrideRule(id: "exclude-supported", target: "Gtk.Button.constructor:new", kind: .excludeFromSelectedOutput, rationale: "T02 canary")
        let excluded = SelectedClosureResolver(table: table).discover(selection: selection, overrides: try OverrideSpec(rules: [exclude]))
        XCTAssertFalse(excluded.hasErrors)
        XCTAssertEqual(excluded.appliedOverrides.map(\.ruleID), [exclude.id])
    }

    func testInterpretedSemanticValuesFailClosedAndRetainRawValues() throws {
        let document = try parsedInvalidValues()
        let sample = try XCTUnwrap(document.types.first { $0.name == "Sample" })
        let direction = try XCTUnwrap(sample.members.first { $0.name == "bad-direction" }?.parameters.first)
        XCTAssertEqual(direction.direction, .in)
        XCTAssertEqual(direction.semanticAttributes["direction"], "sideways")
        let transfer = try XCTUnwrap(sample.members.first { $0.name == "bad-transfer" })
        XCTAssertEqual(transfer.parameters.first?.transfer, .unspecified)
        XCTAssertEqual(transfer.returnValue?.transfer, .unspecified)
        let indices = try XCTUnwrap(sample.members.first { $0.name == "bad-indices" }?.parameters.first)
        XCTAssertNil(indices.closureIndex)
        XCTAssertNil(indices.destroyIndex)
        let scope = try XCTUnwrap(document.types.first { $0.name == "BadCallback" }?.callbackParameters.first)
        XCTAssertEqual(scope.scope, "sometimes")

        let members = sample.members.map { SelectionMember(kind: $0.kind, name: $0.name) }
        let selection = try SelectionSpec(roots: [try SelectionRoot(typeName: "Invalid.Sample", members: members),
                                                    try SelectionRoot(typeName: "Invalid.BadAbstract", typeOnly: true),
                                                    try SelectionRoot(typeName: "Invalid.BadCallback", typeOnly: true)])
        let result = SelectedClosureResolver(table: ResolutionTable(documents: [document])).discover(selection: selection)
        let facts = result.diagnostics.filter { $0.code == "UNSUPPORTED_SELECTED_SEMANTIC" }.map { "\($0.subjectID)|\($0.detail)" }.joined(separator: "\n")
        for expected in [
            "invalid:direction=sideways", "invalid:transfer-ownership=borrowed", "invalid:closure=-1", "invalid:destroy=not-an-index",
            "invalid:nullable=maybe", "invalid:allow-none=2", "invalid:caller-allocates=yes", "invalid:introspectable=truth",
            "invalid:scope=sometimes", "invalid:abstract=maybe", "invalid:introspectable=maybe", "invalid:nullable=wat", "invalid:allow-none=3", "invalid:caller-allocates=perhaps"
        ] {
            XCTAssertTrue(facts.contains(expected), "missing invalid semantic fact: \(expected)")
        }
        XCTAssertTrue(result.hasErrors)

        let otherRoot = try GIRParser().parse(data: Data(#"<?xml version="1.0"?><repository xmlns:c="http://www.gtk.org/introspection/c/1.0"><namespace name="Invalid" version="1.0"><class name="Sample"><method name="bad-direction"><parameters><parameter name="value" direction="sideways"><type name="gint"/></parameter></parameters><return-value><type name="none"/></return-value></method><method name="bad-transfer"><parameters><parameter name="value" transfer-ownership="borrowed"><type name="gint"/></parameter></parameters><return-value transfer-ownership="borrowed"><type name="none"/></return-value></method><method name="bad-indices"><parameters><parameter name="value" closure="-1" destroy="not-an-index"><type name="gint"/></parameter></parameters><return-value><type name="none"/></return-value></method><method name="bad-booleans"><parameters><parameter name="value" nullable="maybe" allow-none="2" caller-allocates="yes" introspectable="truth"><type name="gint"/></parameter></parameters><return-value nullable="wat" allow-none="3" caller-allocates="perhaps" introspectable="truth"><type name="none"/></return-value></method></class><class name="BadAbstract" abstract="maybe" introspectable="maybe"/><callback name="BadCallback"><parameters><parameter name="handler" scope="sometimes"><type name="gpointer"/></parameter></parameters><return-value><type name="none"/></return-value></callback></namespace></repository>"#.utf8), logicalID: LogicalInputID(namespace: "Invalid", version: "1.0"), physicalURL: URL(fileURLWithPath: "/tmp/deep/invalid-values.gir"))
        let other = SelectedClosureResolver(table: ResolutionTable(documents: [otherRoot])).discover(selection: selection)
        XCTAssertEqual(result.canonicalBytes(), other.canonicalBytes())
    }

    func testUnselectedUnsupportedMetadataAndDocumentationDoNotBlock() throws {
        let table = ResolutionTable(documents: try parsedDocuments())
        let selection = try SelectionSpec(roots: [try SelectionRoot(typeName: "Gtk.Button", members: [SelectionMember(kind: .constructor, name: "new")])])
        let result = SelectedClosureResolver(table: table).discover(selection: selection)
        XCTAssertFalse(result.hasErrors)
        let widget = try XCTUnwrap(try parsedDocuments().first { $0.identity.namespace == "Gtk" }?.types.first { $0.name == "Widget" })
        XCTAssertTrue(widget.members.first { $0.name == "show" }?.unsupportedFacts.isEmpty == true)
    }

    func testUnsupportedDiagnosticsRemainByteIdenticalAcrossPhysicalRoots() throws {
        let bytes = try fixture("Gtk-4.0.gir")
        let parser = GIRParser()
        let left = try parser.parse(data: bytes, logicalID: LogicalInputID(namespace: "Gtk", version: "4.0"), physicalURL: URL(fileURLWithPath: "/tmp/root-a/Gtk-4.0.gir"))
        let right = try parser.parse(data: bytes, logicalID: LogicalInputID(namespace: "Gtk", version: "4.0"), physicalURL: URL(fileURLWithPath: "/tmp/deep/root-b/Gtk-4.0.gir"))
        let selection = try SelectionSpec(roots: [try SelectionRoot(typeName: "Gtk.Button", members: [SelectionMember(kind: .method, name: "unknown-attribute")])])
        let leftResult = SelectedClosureResolver(table: ResolutionTable(documents: [left])).discover(selection: selection)
        let rightResult = SelectedClosureResolver(table: ResolutionTable(documents: [right])).discover(selection: selection)
        XCTAssertEqual(leftResult.canonicalBytes(), rightResult.canonicalBytes())
        XCTAssertFalse(leftResult.canonicalBytes().contains(Data("root-a".utf8)))
        XCTAssertFalse(leftResult.canonicalBytes().contains(Data("root-b".utf8)))
    }

    func testMissingAndAmbiguousReferencesAreStructuredErrors() throws {
        let dep = try parsed("Dep-1.0.gir", namespace: "Dep", version: "1.0")
        let alt = try parsed("Alt-1.0.gir", namespace: "Alt", version: "1.0")
        let hostIdentity = GIRInputIdentity(logicalID: LogicalInputID(namespace: "Host", version: "1.0"), namespace: "Host", version: "1.0", rawSHA256: String(repeating: "0", count: 64))
        let host = GIRDocument(identity: hostIdentity, physicalURL: URL(fileURLWithPath: "/tmp/host.gir"), includes: [dep.identity.logicalID, alt.identity.logicalID], types: [])
        let table = ResolutionTable(documents: [alt, host, dep])
        let missing = table.resolve(TypeReference(name: "Missing", namespace: "Dep"), from: "Host")
        if case .failure(let diagnostic) = missing { XCTAssertEqual(diagnostic.code, "MISSING_TYPE") } else { XCTFail("missing reference unexpectedly resolved") }
        let ambiguous = table.resolve(TypeReference(name: "Code"), from: "Host")
        if case .failure(let diagnostic) = ambiguous { XCTAssertEqual(diagnostic.code, "AMBIGUOUS_TYPE") } else { XCTFail("ambiguous reference unexpectedly resolved") }
    }

    func testDuplicateParsedNamespaceIdentityIsRejectedDeterministically() throws {
        let bytes = try fixture("Dep-1.0.gir")
        let parser = GIRParser()
        let first = try parser.parse(data: bytes, logicalID: LogicalInputID(namespace: "LogicalA", version: "1.0"), physicalURL: URL(fileURLWithPath: "/tmp/a/dep.gir"))
        let second = try parser.parse(data: bytes, logicalID: LogicalInputID(namespace: "LogicalB", version: "1.0"), physicalURL: URL(fileURLWithPath: "/tmp/b/dep.gir"))
        let left = ResolutionTable(documents: [first, second])
        let right = ResolutionTable(documents: [second, first])
        XCTAssertEqual(left.canonicalBytes(), right.canonicalBytes())
        XCTAssertEqual(left.diagnostics, right.diagnostics)
        XCTAssertEqual(left.diagnostics.first?.code, "DUPLICATE_PARSED_NAMESPACE_IDENTITY")
        XCTAssertTrue(left.types.isEmpty)
        XCTAssertTrue(left.imports.isEmpty)
        let selection = try SelectionSpec(roots: [try SelectionRoot(typeName: "Dep.Code", typeOnly: true)])
        let closure = SelectedClosureResolver(table: left).discover(selection: selection)
        XCTAssertTrue(closure.hasErrors)
        XCTAssertTrue(closure.diagnostics.contains { $0.code == "DUPLICATE_PARSED_NAMESPACE_IDENTITY" })
        XCTAssertEqual(closure.canonicalBytes(), SelectedClosureResolver(table: right).discover(selection: selection).canonicalBytes())

        let versionedBytes = Data(String(decoding: bytes, as: UTF8.self).replacingOccurrences(of: "<namespace name=\"Dep\" version=\"1.0\">", with: "<namespace name=\"Dep\" version=\"2.0\">").utf8)
        let versioned = try parser.parse(data: versionedBytes, logicalID: LogicalInputID(namespace: "LogicalC", version: "2.0"), physicalURL: URL(fileURLWithPath: "/tmp/c/dep.gir"))
        let versionConflict = ResolutionTable(documents: [first, versioned])
        XCTAssertEqual(versionConflict.diagnostics.first?.code, "CONFLICTING_PARSED_NAMESPACE_VERSION")
        XCTAssertTrue(versionConflict.types.isEmpty)
        XCTAssertTrue(versionConflict.imports.isEmpty)
    }

    func testInheritanceCycleTerminatesDeterministically() throws {
        let a = NativeType(namespace: "Cycle", name: "A", kind: .class, parent: TypeReference(name: "B", namespace: "Cycle"))
        let b = NativeType(namespace: "Cycle", name: "B", kind: .class, parent: TypeReference(name: "A", namespace: "Cycle"))
        let identity = GIRInputIdentity(logicalID: LogicalInputID(namespace: "Cycle", version: "1.0"), namespace: "Cycle", version: "1.0", rawSHA256: String(repeating: "1", count: 64))
        let document = GIRDocument(identity: identity, physicalURL: URL(fileURLWithPath: "/tmp/cycle.gir"), includes: [], types: [a, b])
        let selection = try SelectionSpec(roots: [try SelectionRoot(typeName: "Cycle.A", typeOnly: true)])
        let result = SelectedClosureResolver(table: ResolutionTable(documents: [document])).discover(selection: selection)
        XCTAssertEqual(result.types.map(\.subjectID), ["Cycle.A", "Cycle.B"])
        XCTAssertFalse(result.hasErrors)
    }
}
