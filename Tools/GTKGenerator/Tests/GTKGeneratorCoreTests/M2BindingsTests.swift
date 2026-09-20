import Foundation
import XCTest
@testable import UltraGTKGeneratorCore

final class M2BindingsTests: XCTestCase {
    private func analysis() throws -> M2ProductionAnalysis { try T04BindingFixture.productionAnalysis() }

    private func bundle() throws -> M2BindingBundle {
        try M2BindingEmitter.render(analysis: analysis(), generatorSourceIdentity: "fixture-source")
    }

    private func source(_ bundle: M2BindingBundle, _ path: String) -> String {
        String(decoding: bundle.files[path]!, as: UTF8.self)
    }

    private func treeIdentity(_ records: [M2GeneratedFileRecord]) -> String {
        ProjectSHA256.hash(CanonicalValue.object(["files": .array(records.sorted { $0.logicalPath < $1.logicalPath }.map(\.canonicalValue))]).encodedData())
    }

    private func fixturePackageRootPath() -> String {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .path
    }

    private func isMeaningfulPhysicalIdentity(_ value: String) -> Bool {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.count >= 3 && value != "/" && value != "." && value != ".." && !value.contains(where: { $0.isWhitespace })
    }

    private func temporaryBindingDirectory(_ bundle: M2BindingBundle) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("uikitultra-m2-t04-c02-bindings-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for path in M2BindingEmitter.logicalPaths { try bundle.files[path]!.write(to: directory.appendingPathComponent(path)) }
        return directory
    }

    func testH01RenderedBundleHasExactlyThreeLogicalFiles() throws {
        let rendered = try bundle()
        XCTAssertEqual(Set(rendered.files.keys), Set(M2BindingEmitter.logicalPaths))
        XCTAssertEqual(rendered.records.map(\.logicalPath), M2BindingEmitter.logicalPaths.sorted())
        XCTAssertEqual(rendered.files.count, 3)
    }

    func testH02IdenticalAnalysisAndSourceIdentityRenderIdenticalBytes() throws {
        let first = try bundle()
        let second = try bundle()
        XCTAssertEqual(first.files, second.files)
        XCTAssertEqual(first.records, second.records)
        XCTAssertEqual(first.treeIdentity, second.treeIdentity)
    }

    func testH03RenderedBytesAreCanonicalAndPathIndependent() throws {
        let original = try analysis()
        let physicalRootA = "/tmp/uikitultra-h03-physical-root-A"
        let physicalRootB = "/var/tmp/uikitultra-h03-physical-root-B"
        let physicalURLA = URL(fileURLWithPath: physicalRootA).appendingPathComponent("input.gir")
        let physicalURLB = URL(fileURLWithPath: physicalRootB).appendingPathComponent("input.gir")
        let renderedA = try M2BindingEmitter.render(analysis: T04BindingFixture.replacingPhysicalURL(original, physicalURLA), generatorSourceIdentity: "fixture-source")
        let renderedB = try M2BindingEmitter.render(analysis: T04BindingFixture.replacingPhysicalURL(original, physicalURLB), generatorSourceIdentity: "fixture-source")

        XCTAssertEqual(renderedA.records, renderedB.records)
        XCTAssertEqual(renderedA.treeIdentity, renderedB.treeIdentity)
        XCTAssertEqual(Set(renderedA.files.keys), Set(M2BindingEmitter.logicalPaths))
        for path in M2BindingEmitter.logicalPaths {
            let bytes = renderedA.files[path]!
            XCTAssertEqual(bytes, renderedB.files[path], path)
            XCTAssertNotNil(String(data: bytes, encoding: .utf8), path)
            XCTAssertEqual(bytes.last, 0x0a, path)
            XCTAssertNotEqual(bytes.dropLast().last, 0x0a, path)
            XCTAssertFalse(bytes.contains(0x0d), path)
            let text = String(decoding: bytes, as: UTF8.self)
            for physicalValue in [physicalRootA, physicalRootB, physicalURLA.path, physicalURLB.path, fixturePackageRootPath()] {
                XCTAssertFalse(text.contains(physicalValue), "\(path) contains physical identity \(physicalValue)")
            }
            let conceptualText = text.lowercased()
            for forbidden in ["/tmp/", "physical fixture path", "cwd", "timestamp", "date", "timezone", "hostname", "username", "processid", "random"] {
                XCTAssertFalse(conceptualText.contains(forbidden), "\(path) contains conceptual marker \(forbidden)")
            }
        }

        let actualCWD = FileManager.default.currentDirectoryPath
        if !actualCWD.isEmpty && actualCWD != "/" {
            for path in M2BindingEmitter.logicalPaths {
                XCTAssertFalse(source(renderedA, path).contains(actualCWD), "\(path) contains actual cwd \(actualCWD)")
            }
        }
        let actualUsername = ProcessInfo.processInfo.environment["USER"] ?? NSUserName()
        if isMeaningfulPhysicalIdentity(actualUsername) {
            for path in M2BindingEmitter.logicalPaths {
                XCTAssertFalse(source(renderedA, path).contains(actualUsername), "\(path) contains actual username \(actualUsername)")
            }
        }
        let actualHostname = ProcessInfo.processInfo.hostName
        if isMeaningfulPhysicalIdentity(actualHostname) {
            for path in M2BindingEmitter.logicalPaths {
                XCTAssertFalse(source(renderedA, path).contains(actualHostname), "\(path) contains actual hostname \(actualHostname)")
            }
        }
        XCTAssertTrue(source(renderedA, "M2NativeTypes.swift").hasPrefix("// Generated by UIKitUltra GTK generator.\n// Do not edit manually.\n// Generator source identity: fixture-source\n"))
    }

    func testH04EquivalentReorderedAnalysisRendersIdenticalBytes() throws {
        let original = try analysis()
        let reordered = try T04BindingFixture.reordered(original)
        let first = try M2BindingEmitter.render(analysis: original, generatorSourceIdentity: "fixture-source")
        let second = try M2BindingEmitter.render(analysis: reordered, generatorSourceIdentity: "fixture-source")
        XCTAssertEqual(first.files, second.files)
        XCTAssertEqual(first.records, second.records)
        XCTAssertEqual(first.treeIdentity, second.treeIdentity)
    }

    func testH05AllTwentyNineClosureTypesAreRendered() throws {
        let rendered = try bundle()
        let analysis = try analysis()
        let expected = Set(analysis.closure.types.map(\.subjectID))
        XCTAssertEqual(expected.count, 29)
        let text = source(rendered, "M2NativeTypes.swift")
        for subjectID in expected { XCTAssertTrue(text.contains("GTKType_\(subjectID.replacingOccurrences(of: ".", with: "_"))"), subjectID) }
    }

    func testH06AllTwentyFourEnumValuesAndIRMutationAreRendered() throws {
        let rendered = try bundle()
        let text = source(rendered, "M2NativeTypes.swift")
        let expected = [
            "allowReplacement = Self(rawValue: 128)", "canOverrideAppId = Self(rawValue: 64)", "defaultFlags: Self = []", "flagsNone: Self = []", "handlesCommandLine = Self(rawValue: 8)", "handlesOpen = Self(rawValue: 4)", "isLauncher = Self(rawValue: 2)", "isService = Self(rawValue: 1)", "nonUnique = Self(rawValue: 32)", "replace = Self(rawValue: 256)", "sendEnvironment = Self(rawValue: 16)",
            "case horizontal = 0", "case vertical = 1", "case always = 0", "case automatic = 1", "case external = 3", "case never = 2",
            "package enum GTKAlign: UInt32 {", "case center = 3", "case baseline = 4", "package static let baselineFill: Self = .baseline",
            "\"baselineFill\": \"GTK_ALIGN_BASELINE_FILL\""
        ]
        for value in expected { XCTAssertTrue(text.contains(value), value) }
        XCTAssertEqual(try analysis().closure.types.filter { $0.kind == .enumeration || $0.kind == .bitfield }.flatMap(\.enumValues).count, 24)

        let mutated = T04BindingFixture.replacingTypes(try analysis()) { type in
            guard type.subjectID == "Gio.ApplicationFlags" else { return type }
            let values = type.enumValues.map { value in
                guard value.name == "is_service" else { return value }
                return NativeEnumValue(name: value.name, rawValue: "1024", cIdentifier: value.cIdentifier, glibNick: value.glibNick, introspectable: value.introspectable, unsupportedFacts: value.unsupportedFacts, subjectID: value.subjectID, semanticAttributes: value.semanticAttributes)
            }
            return T04BindingFixture.copiedType(type, enumValues: values)
        }
        let changed = try M2BindingEmitter.render(analysis: mutated, generatorSourceIdentity: "fixture-source")
        XCTAssertNotEqual(source(rendered, "M2NativeTypes.swift"), source(changed, "M2NativeTypes.swift"))
        XCTAssertTrue(source(changed, "M2NativeTypes.swift").contains("isService = Self(rawValue: 1024)"))
    }

    func testH06GTKAlignUsesExactNameAliasesDuplicateRawValuesAndPreservesNativeIdentifiers() throws {
        let rendered = try bundle()
        let types = source(rendered, "M2NativeTypes.swift")
        XCTAssertTrue(types.contains("package enum GTKAlign: UInt32 {"))
        XCTAssertTrue(types.contains("case center = 3"))
        XCTAssertTrue(types.contains("case baseline = 4"))
        XCTAssertTrue(types.contains("package static let baselineFill: Self = .baseline"))
        XCTAssertTrue(types.contains("\"baseline\": \"GTK_ALIGN_BASELINE\""))
        XCTAssertTrue(types.contains("\"baselineFill\": \"GTK_ALIGN_BASELINE_FILL\""))
        XCTAssertFalse(types.contains("case baselineFill = 4"))
    }

    func testH06GTKAlignArgumentAndReturnConversionsAreGenericAndFailClosed() throws {
        let rendered = try bundle()
        let calls = source(rendered, "M2NativeCalls.swift")
        XCTAssertTrue(calls.contains("package static func setHalign(_ widget: any GTKWidgetHandleProtocol, align: GTKAlign)"))
        XCTAssertTrue(calls.contains("package static func setValign(_ widget: any GTKWidgetHandleProtocol, align: GTKAlign)"))
        XCTAssertTrue(calls.contains("gtk_widget_set_halign(widget.nativeWidget, align.native)"))
        XCTAssertTrue(calls.contains("package static func getHalign(_ widget: any GTKWidgetHandleProtocol) -> GTKAlign"))
        XCTAssertTrue(calls.contains("package static func getValign(_ widget: any GTKWidgetHandleProtocol) -> GTKAlign"))
        XCTAssertTrue(calls.contains("let native = gtk_widget_get_halign(widget.nativeWidget)"))
        XCTAssertTrue(calls.contains("GTKAlign(rawValue: native.rawValue)"))
        XCTAssertTrue(calls.contains("GTK enum return contained unknown raw value for GTKAlign"))
    }

    func testH06SyntheticDuplicateRawEnumRendersDeterministicallyWithoutDuplicateCases() throws {
        let original = try analysis()
        let changed = T04BindingFixture.replacingTypes(original) { type in
            guard type.subjectID == "Gtk.PolicyType" else { return type }
            let values = type.enumValues.map { value in
                guard value.name == "never" else { return value }
                return NativeEnumValue(name: value.name, rawValue: "1", cIdentifier: value.cIdentifier, glibNick: value.glibNick, introspectable: value.introspectable, unsupportedFacts: value.unsupportedFacts, subjectID: value.subjectID, semanticAttributes: value.semanticAttributes)
            }
            return T04BindingFixture.copiedType(type, enumValues: values)
        }
        let first = source(try M2BindingEmitter.render(analysis: changed, generatorSourceIdentity: "fixture-source"), "M2NativeTypes.swift")
        let second = source(try M2BindingEmitter.render(analysis: changed, generatorSourceIdentity: "fixture-source"), "M2NativeTypes.swift")
        XCTAssertEqual(first, second)
        XCTAssertTrue(first.contains("package static let never: Self = .automatic"))
        XCTAssertFalse(first.contains("case never = 1"))
    }

    func testH06SyntheticGtkOrientationGetterUsesTheSameGenericEnumReturnConversion() throws {
        let original = try analysis()
        let widget = try XCTUnwrap(original.table.resolveQualified("Gtk.Widget"))
        let extra = NativeMember(
            name: "get_orientation", kind: .method, cIdentifier: "gtk_widget_get_orientation",
            parameters: [NativeParameter(name: "widget", type: TypeReference(name: "Widget", namespace: "Gtk", cType: "GtkWidget*"))],
            returnValue: NativeReturnValue(type: TypeReference(name: "Orientation", namespace: "Gtk", cType: "GtkOrientation")),
            subjectID: "Gtk.Widget.method:get_orientation")
        let withMember = T04BindingFixture.replacingTypes(original) { type in
            type.subjectID == widget.subjectID ? T04BindingFixture.copiedType(type, members: type.members + [extra]) : type
        }
        let selected = M2SelectedSubject(subjectID: extra.subjectID, typeName: widget.subjectID, kind: .method, name: extra.name, cIdentifier: extra.cIdentifier, semanticAttributes: extra.semanticAttributes)
        let expanded = M2ProductionAnalysis(
            inputSpec: withMember.inputSpec, documents: withMember.documents, table: withMember.table,
            selection: withMember.selection, overrides: withMember.overrides, closure: withMember.closure,
            selectedSubjects: withMember.selectedSubjects + [selected], ownership: withMember.ownership, ledger: withMember.ledger)
        let emitter = source(try M2BindingEmitter.render(analysis: expanded, generatorSourceIdentity: "fixture-source"), "M2NativeCalls.swift")
        XCTAssertTrue(emitter.contains("package static func getOrientation(_ widget: any GTKWidgetHandleProtocol) -> GTKOrientation"))
        XCTAssertTrue(emitter.contains("let native = gtk_widget_get_orientation(widget.nativeWidget)"))
        XCTAssertTrue(emitter.contains("GTKOrientation(rawValue: native.rawValue)"))
        XCTAssertTrue(emitter.contains("GTK enum return contained unknown raw value for GTKOrientation"))

        let implementation = try String(contentsOf: URL(fileURLWithPath: fixturePackageRootPath()).appendingPathComponent("Sources/GTKGeneratorCore/M2Bindings.swift"), encoding: .utf8)
        let methodStart = try XCTUnwrap(implementation.range(of: "private static func method"))
        let nextFunction = try XCTUnwrap(implementation.range(of: "private static func swiftArgument", range: methodStart.upperBound..<implementation.endIndex))
        let methodSource = String(implementation[methodStart.lowerBound..<nextFunction.lowerBound])
        for forbidden in ["GtkAlign", "getHalign", "getValign", "Gtk.Widget.method:get_halign", "Gtk.Widget.method:get_valign"] {
            XCTAssertFalse(methodSource.contains(forbidden), forbidden)
        }
    }

    func testH07SevenOwnershipActionsAreConsumedExactly() throws {
        let text = source(try bundle(), "M2NativeCalls.swift")
        XCTAssertTrue(text.contains("GTKApplicationHandle(nativeGtkApplication: raw, adoption: .adoptExactlyOneOwnedNativeRef)"))
        XCTAssertTrue(text.contains("GTKApplicationWindowHandle(nativeWidget: raw, adoption: .gObjectRefExactlyOnce)"))
        XCTAssertEqual(text.components(separatedBy: "adoption: .gObjectRefSinkExactlyOnce").count - 1, 5)
    }

    func testH08EverySelectedCallableAndTwoSignalsAreRepresented() throws {
        let analysis = try analysis()
        let callableSubjects = analysis.selectedSubjects.filter { $0.kind != nil && $0.kind != .signal }
        let signalSubjects = analysis.selectedSubjects.filter { $0.kind == .signal }
        XCTAssertEqual(signalSubjects.count, 2)
        let calls = source(try bundle(), "M2NativeCalls.swift")
        for subject in callableSubjects { XCTAssertTrue(calls.contains(subject.cIdentifier!), subject.subjectID) }
        let types = source(try bundle(), "M2NativeTypes.swift")
        for subject in signalSubjects { XCTAssertTrue(types.contains("package static let \(subject.name!)"), subject.subjectID) }
    }

    func testSelectionDrivenAdditionalSupportedMethodIsEmitted() throws {
        let original = try analysis()
        let box = try XCTUnwrap(original.table.resolveQualified("Gtk.Box"))
        let extra = NativeMember(
            name: "set_spacing_extra", kind: .method, cIdentifier: "gtk_box_set_spacing_extra",
            parameters: [
                NativeParameter(name: "box", type: TypeReference(name: "Box", namespace: "Gtk", cType: "GtkBox*")),
                NativeParameter(name: "spacing", type: TypeReference(name: "gint", cType: "int"))
            ], returnValue: NativeReturnValue(type: TypeReference(name: "none", cType: "void")),
            subjectID: "Gtk.Box.method:set_spacing_extra")
        let withMember = T04BindingFixture.replacingTypes(original) { type in
            type.subjectID == box.subjectID ? T04BindingFixture.copiedType(type, members: type.members + [extra]) : type
        }
        let selected = M2SelectedSubject(subjectID: extra.subjectID, typeName: box.subjectID, kind: .method, name: extra.name, cIdentifier: extra.cIdentifier, semanticAttributes: extra.semanticAttributes)
        let expanded = M2ProductionAnalysis(
            inputSpec: withMember.inputSpec, documents: withMember.documents, table: withMember.table,
            selection: withMember.selection, overrides: withMember.overrides, closure: withMember.closure,
            selectedSubjects: withMember.selectedSubjects + [selected], ownership: withMember.ownership, ledger: withMember.ledger)
        let calls = source(try M2BindingEmitter.render(analysis: expanded, generatorSourceIdentity: "fixture-source"), "M2NativeCalls.swift")
        XCTAssertTrue(calls.contains("gtk_box_set_spacing_extra"))
    }

    func testDuplicateSelectedSubjectIDsFailClosed() throws {
        let original = try analysis()
        let selected = try XCTUnwrap(original.selectedSubjects.first { $0.kind != nil })
        let duplicate = M2ProductionAnalysis(
            inputSpec: original.inputSpec, documents: original.documents, table: original.table,
            selection: original.selection, overrides: original.overrides, closure: original.closure,
            selectedSubjects: original.selectedSubjects + [selected], ownership: original.ownership, ledger: original.ledger)
        XCTAssertThrowsError(try M2BindingEmitter.render(analysis: duplicate, generatorSourceIdentity: "fixture-source")) { error in
            guard case M2FreezeError.blocker = error else { return XCTFail("unexpected error: \(error)") }
        }
    }

    func testH09UnselectedMemberDoesNotEnterEmittedCallSurface() throws {
        let original = try analysis()
        let button = try XCTUnwrap(original.table.resolveQualified("Gtk.Button"))
        let extra = NativeMember(name: "unselected", kind: .method, cIdentifier: "gtk_button_unselected", parameters: [NativeParameter(name: "self", type: TypeReference(name: "Button", namespace: "Gtk", cType: "GtkButton*"))], subjectID: "Gtk.Button.method:unselected")
        let changed = T04BindingFixture.replacingTypes(original) { type in
            type.subjectID == button.subjectID ? T04BindingFixture.copiedType(type, members: type.members + [extra]) : type
        }
        XCTAssertFalse(source(try M2BindingEmitter.render(analysis: changed, generatorSourceIdentity: "fixture-source"), "M2NativeCalls.swift").contains("gtk_button_unselected"))
    }

    func testH10GeneratedOutputHasNoPublicAPI() throws {
        let rendered = try bundle()
        for path in M2BindingEmitter.logicalPaths { XCTAssertFalse(source(rendered, path).contains("public "), path) }
    }

    func testH11GeneratedOutputHasNoUnsafeGTKCastStrategy() throws {
        let rendered = try bundle()
        for path in M2BindingEmitter.logicalPaths {
            let text = source(rendered, path)
            for forbidden in ["unsafeBitCast", "assumingMemoryBound", "bindMemory", "withMemoryRebound"] { XCTAssertFalse(text.contains(forbidden), "\(path): \(forbidden)") }
        }
    }

    func testH12GeneratedOutputHasNoDynamicFloatingOrAncestryBranch() throws {
        let rendered = try bundle()
        for path in M2BindingEmitter.logicalPaths {
            let text = source(rendered, path)
            XCTAssertFalse(text.contains("g_object_is_floating"), path)
            XCTAssertFalse(text.lowercased().contains("ancestry"), path)
        }
    }

    func testH13ChangedOwnershipActionChangesConstructorEmission() throws {
        let original = try analysis()
        let row = try XCTUnwrap(original.ownership.constructors.first { $0.subjectID == "Gtk.Entry.constructor:new" })
        let changedRow = M2ConstructorOwnershipRow(subjectID: row.subjectID, cIdentifier: row.cIdentifier, resultType: row.resultType, resultCType: row.resultCType, girTransfer: row.girTransfer, floatingInitial: row.floatingInitial, ownershipCategory: row.ownershipCategory, adoptionAction: .gObjectRefExactlyOnce, runtimeDecisionRequired: row.runtimeDecisionRequired, rationale: row.rationale)
        let changed = try T04BindingFixture.replacingOwnership(original, original.ownership.constructors.map { $0.subjectID == row.subjectID ? changedRow : $0 })
        XCTAssertNotEqual(source(try M2BindingEmitter.render(analysis: original, generatorSourceIdentity: "fixture-source"), "M2NativeCalls.swift"), source(try M2BindingEmitter.render(analysis: changed, generatorSourceIdentity: "fixture-source"), "M2NativeCalls.swift"))
    }

    func testH14MissingAndExtraOwnershipRowsFailDeterministically() throws {
        let original = try analysis()
        XCTAssertThrowsError(try M2BindingEmitter.render(analysis: T04BindingFixture.replacingOwnership(original, Array(original.ownership.constructors.dropLast())), generatorSourceIdentity: "fixture-source"))
        let row = original.ownership.constructors[0]
        let extra = M2ConstructorOwnershipRow(subjectID: "Fixture.constructor:extra", cIdentifier: row.cIdentifier, resultType: row.resultType, resultCType: row.resultCType, girTransfer: row.girTransfer, floatingInitial: row.floatingInitial, ownershipCategory: row.ownershipCategory, adoptionAction: row.adoptionAction, runtimeDecisionRequired: row.runtimeDecisionRequired, rationale: row.rationale)
        XCTAssertThrowsError(try M2BindingEmitter.render(analysis: T04BindingFixture.replacingOwnership(original, original.ownership.constructors + [extra]), generatorSourceIdentity: "fixture-source"))
    }

    func testH15UnsupportedSelectedMechanicalShapeThrowsM2FreezeError() throws {
        let original = try analysis()
        let label = try XCTUnwrap(original.table.resolveQualified("Gtk.Label"))
        let member = try XCTUnwrap(label.members.first { $0.subjectID == "Gtk.Label.method:set_text" })
        let badParameter = NativeParameter(name: "str", type: TypeReference(name: "Unsupported", cType: "Unsupported*"))
        let badMember = NativeMember(name: member.name, kind: member.kind, cIdentifier: member.cIdentifier, parameters: [member.parameters[0], badParameter], returnValue: member.returnValue, introspectable: member.introspectable, unsupportedFacts: member.unsupportedFacts, subjectID: member.subjectID, semanticAttributes: member.semanticAttributes)
        let changed = T04BindingFixture.replacingTypes(original) { type in
            type.subjectID == label.subjectID ? T04BindingFixture.copiedType(type, members: type.members.map { $0.subjectID == member.subjectID ? badMember : $0 }) : type
        }
        XCTAssertThrowsError(try M2BindingEmitter.render(analysis: changed, generatorSourceIdentity: "fixture-source")) { error in
            guard case M2FreezeError.blocker = error else { return XCTFail("unexpected error: \(error)") }
        }
    }

    func testH16BindingRecordsAreSortedAndTreeChangesWithBytes() throws {
        let rendered = try bundle()
        XCTAssertEqual(rendered.records.map(\.logicalPath), rendered.records.map(\.logicalPath).sorted())
        XCTAssertEqual(rendered.treeIdentity, treeIdentity(rendered.records))
        let changed = rendered.records.map { record in
            record.logicalPath == "M2NativeCalls.swift" ? M2GeneratedFileRecord(logicalPath: record.logicalPath, rawSHA256: "changed") : record
        }
        XCTAssertNotEqual(rendered.treeIdentity, treeIdentity(changed))
    }

    func testOwnerTiedEditableShapeHasDirectEntryConformanceAndNoDetachedCapability() throws {
        let rendered = try bundle()
        let handles = source(rendered, "M2NativeHandles.swift")
        let calls = source(rendered, "M2NativeCalls.swift")
        XCTAssertTrue(handles.contains("package protocol GTKEditableHandleProtocol: AnyObject, GTKNativeObjectHandleProtocol"))
        XCTAssertTrue(handles.contains("package final class GTKEntryHandle: GTKNativeHandle, GTKType_Gtk_Entry, GTKWidgetHandleProtocol, GTKEditableHandleProtocol"))
        XCTAssertFalse(handles.contains("GTKEditableCapability"))
        XCTAssertTrue(calls.contains("static func getText(_ editable: any GTKEditableHandleProtocol)"))
        XCTAssertTrue(calls.contains("static func setText(_ editable: any GTKEditableHandleProtocol"))
        XCTAssertTrue(handles.contains("ultra_gtk_cast_editable(nativeWidget)!"))
    }

    func testH19ProductionVerifierDetectsManualBindingEdit() throws {
        let rendered = try bundle()
        let directory = try temporaryBindingDirectory(rendered)
        defer { try? FileManager.default.removeItem(at: directory) }
        var bytes = Array(try Data(contentsOf: directory.appendingPathComponent("M2NativeCalls.swift")))
        bytes[bytes.count / 2] ^= 1
        try Data(bytes).write(to: directory.appendingPathComponent("M2NativeCalls.swift"))
        XCTAssertThrowsError(try M2BindingVerifier.verify(expected: rendered.files, directory: directory)) { error in
            XCTAssertEqual(error as? M2BindingVerificationError, .drift)
        }
    }

    func testH20ProductionVerifierDetectsMissingAndExtraBindingFiles() throws {
        let rendered = try bundle()
        let directory = try temporaryBindingDirectory(rendered)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.removeItem(at: directory.appendingPathComponent("M2NativeCalls.swift"))
        XCTAssertThrowsError(try M2BindingVerifier.verify(expected: rendered.files, directory: directory))
        try rendered.files["M2NativeCalls.swift"]!.write(to: directory.appendingPathComponent("M2NativeCalls.swift"))
        try Data("extra".utf8).write(to: directory.appendingPathComponent("Extra.swift"))
        XCTAssertThrowsError(try M2BindingVerifier.verify(expected: rendered.files, directory: directory))
    }
}
