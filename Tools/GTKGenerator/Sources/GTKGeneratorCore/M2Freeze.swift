import Foundation

public enum M2FreezeError: Error, CustomStringConvertible, Equatable {
    case invalidConfiguration(String)
    case blocker(String)

    public var description: String {
        switch self {
        case .invalidConfiguration(let detail): return "invalid M2 freeze configuration: \(detail)"
        case .blocker(let detail): return "M2 freeze blocker: \(detail)"
        }
    }
}

public struct M2GIRInput: Codable, Hashable, Sendable {
    public let logicalID: LogicalInputID
    public let namespace: String
    public let version: String
    public let rawSHA256: String
    public let sourcePackage: String
    public let sourcePackageVersion: String

    public init(logicalID: LogicalInputID, namespace: String, version: String, rawSHA256: String, sourcePackage: String, sourcePackageVersion: String) {
        self.logicalID = logicalID
        self.namespace = namespace
        self.version = version
        self.rawSHA256 = rawSHA256
        self.sourcePackage = sourcePackage
        self.sourcePackageVersion = sourcePackageVersion
    }

    public var canonicalValue: CanonicalValue { .object([
        "logicalID": .string(logicalID.value), "namespace": .string(namespace), "rawSHA256": .string(rawSHA256),
        "sourcePackage": .string(sourcePackage), "sourcePackageVersion": .string(sourcePackageVersion), "version": .string(version)
    ]) }

    private enum CodingKeys: String, CodingKey { case logicalID, namespace, version, rawSHA256, sourcePackage, sourcePackageVersion, physicalPath, path }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if c.contains(.physicalPath) || c.contains(.path) { throw M2FreezeError.invalidConfiguration("physical GIR paths are forbidden in source-controlled input freeze") }
        try self.init(
            logicalID: LogicalInputID(try c.decode(String.self, forKey: .logicalID)),
            namespace: try c.decode(String.self, forKey: .namespace), version: try c.decode(String.self, forKey: .version),
            rawSHA256: try c.decode(String.self, forKey: .rawSHA256), sourcePackage: try c.decode(String.self, forKey: .sourcePackage),
            sourcePackageVersion: try c.decode(String.self, forKey: .sourcePackageVersion))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(logicalID.value, forKey: .logicalID)
        try c.encode(namespace, forKey: .namespace)
        try c.encode(version, forKey: .version)
        try c.encode(rawSHA256, forKey: .rawSHA256)
        try c.encode(sourcePackage, forKey: .sourcePackage)
        try c.encode(sourcePackageVersion, forKey: .sourcePackageVersion)
    }
}

public struct M2GIRInputSpec: Codable, Sendable {
    public let schemaVersion: Int
    public let inputs: [M2GIRInput]

    public init(inputs: [M2GIRInput], schemaVersion: Int = 1) throws {
        guard schemaVersion == 1 else { throw M2FreezeError.invalidConfiguration("unsupported GIR input schema version \(schemaVersion)") }
        self.schemaVersion = schemaVersion
        self.inputs = inputs.sorted { $0.logicalID < $1.logicalID }
        try validate()
    }

    public func validate() throws {
        let expected = Self.expectedInputs
        guard inputs.count == expected.count else { throw M2FreezeError.invalidConfiguration("production GIR input count must be exactly four") }
        guard Set(inputs.map { $0.logicalID.value }).count == inputs.count else { throw M2FreezeError.invalidConfiguration("duplicate production GIR logical input") }
        guard Set(inputs.map(\.namespace).filter { $0 == "Adw" }).isEmpty else { throw M2FreezeError.invalidConfiguration("Adw-1 is forbidden in M2 production inputs") }
        for required in expected {
            guard let actual = inputs.first(where: { $0.logicalID == required.logicalID }) else { throw M2FreezeError.invalidConfiguration("missing production GIR input \(required.logicalID.value)") }
            guard actual == required else { throw M2FreezeError.invalidConfiguration("production GIR input \(required.logicalID.value) does not match the frozen Noble identity") }
        }
    }

    public func canonicalBytes() -> Data {
        CanonicalValue.object(["inputs": .array(inputs.map(\.canonicalValue)), "schemaVersion": .integer(Int64(schemaVersion))]).encodedData()
    }

    public static let expectedInputs: [M2GIRInput] = [
        M2GIRInput(logicalID: LogicalInputID(namespace: "GLib", version: "2.0"), namespace: "GLib", version: "2.0", rawSHA256: "e5d3b01430bc08b4bc762c552699c3491cd08cbd82adee6b880b8d3508636f2d", sourcePackage: "gir1.2-glib-2.0-dev", sourcePackageVersion: "2.80.0-6ubuntu3.8"),
        M2GIRInput(logicalID: LogicalInputID(namespace: "GObject", version: "2.0"), namespace: "GObject", version: "2.0", rawSHA256: "8807430926020aa17e055e322959773cf15dc9b9be3026a42b229719796f9608", sourcePackage: "gir1.2-glib-2.0-dev", sourcePackageVersion: "2.80.0-6ubuntu3.8"),
        M2GIRInput(logicalID: LogicalInputID(namespace: "Gio", version: "2.0"), namespace: "Gio", version: "2.0", rawSHA256: "52a1f58bde5b17afc16a6cb7564201a890a15156170c803e1ed08a16d72c1675", sourcePackage: "gir1.2-glib-2.0-dev", sourcePackageVersion: "2.80.0-6ubuntu3.8"),
        M2GIRInput(logicalID: LogicalInputID(namespace: "Gtk", version: "4.0"), namespace: "Gtk", version: "4.0", rawSHA256: "0f70cca5179a55bec0805024a6d088a152b8758917926ea2a832b3ceb41ad26d", sourcePackage: "libgtk-4-dev", sourcePackageVersion: "4.14.5+ds-0ubuntu0.10")
    ]

    private enum CodingKeys: String, CodingKey { case schemaVersion, inputs }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        try self.init(inputs: container.decode([M2GIRInput].self, forKey: .inputs), schemaVersion: version)
    }
}

public enum M2OwnershipCategory: String, Codable, Sendable {
    case transferFullAlreadyOwnedNonFloating
    case transferNoneActuallyFloating
    case transferNoneNonFloatingBorrowed
    case ambiguousSelectedResult
}

public enum M2AdoptionAction: String, Codable, Sendable {
    case adoptExactlyOneOwnedNativeRef
    case gObjectRefSinkExactlyOnce
    case gObjectRefExactlyOnce
    case noProductionCodegen
}

public struct M2ConstructorOwnershipRow: Codable, Hashable, Sendable {
    public let subjectID: String
    public let cIdentifier: String
    public let resultType: String
    public let resultCType: String
    public let girTransfer: TransferOwnership
    public let floatingInitial: Bool
    public let ownershipCategory: M2OwnershipCategory
    public let adoptionAction: M2AdoptionAction
    public let runtimeDecisionRequired: Bool
    public let rationale: String

    public var canonicalValue: CanonicalValue { .object([
        "adoptionAction": .string(adoptionAction.rawValue), "cIdentifier": .string(cIdentifier), "floatingInitial": .bool(floatingInitial),
        "girTransfer": .string(girTransfer.rawValue), "ownershipCategory": .string(ownershipCategory.rawValue), "rationale": .string(rationale),
        "resultCType": .string(resultCType), "resultType": .string(resultType), "runtimeDecisionRequired": .bool(runtimeDecisionRequired), "subjectID": .string(subjectID)
    ]) }
}

public struct M2ConstructorOwnershipMatrix: Codable, Sendable {
    public let schemaVersion: Int
    public let constructors: [M2ConstructorOwnershipRow]

    public init(constructors: [M2ConstructorOwnershipRow], schemaVersion: Int = 1) throws {
        guard schemaVersion == 1 else { throw M2FreezeError.invalidConfiguration("unsupported ownership schema version \(schemaVersion)") }
        self.schemaVersion = schemaVersion
        self.constructors = constructors.sorted { $0.subjectID < $1.subjectID }
        guard Set(self.constructors.map(\.subjectID)).count == self.constructors.count else { throw M2FreezeError.invalidConfiguration("duplicate constructor ownership row") }
    }

    public func validate(selection: SelectionSpec, table: ResolutionTable) throws {
        let selected = selection.roots.flatMap { root in
            root.members.filter { $0.kind == .constructor }.map { "\(root.typeName).constructor:\($0.name)" }
        }.sorted()
        guard constructors.map(\.subjectID) == selected else { throw M2FreezeError.invalidConfiguration("constructor ownership rows must match selected constructors exactly") }
        for row in constructors {
            guard let split = row.subjectID.range(of: ".constructor:") else { throw M2FreezeError.invalidConfiguration("invalid constructor subject \(row.subjectID)") }
            let typeName = String(row.subjectID[..<split.lowerBound])
            let memberName = String(row.subjectID[split.upperBound...])
            guard let type = table.resolveQualified(typeName), let member = type.members.first(where: { $0.kind == .constructor && $0.name == memberName }) else { throw M2FreezeError.invalidConfiguration("ownership constructor is absent from parsed GIR: \(row.subjectID)") }
            guard member.cIdentifier == row.cIdentifier else { throw M2FreezeError.invalidConfiguration("constructor c:identifier mismatch for \(row.subjectID)") }
            guard let returnValue = member.returnValue else { throw M2FreezeError.invalidConfiguration("constructor has no return value: \(row.subjectID)") }
            let resolvedResultType: String
            switch table.resolve(returnValue.type, from: type.namespace) {
            case .success(let result): resolvedResultType = result.subjectID
            case .failure: resolvedResultType = returnValue.type.qualifiedName
            }
            guard resolvedResultType == row.resultType, returnValue.type.cType == row.resultCType, returnValue.transfer == row.girTransfer else { throw M2FreezeError.invalidConfiguration("constructor result metadata mismatch for \(row.subjectID)") }
            guard !row.rationale.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !row.runtimeDecisionRequired else { throw M2FreezeError.blocker("runtime ownership decision remains required for \(row.subjectID)") }
            switch row.ownershipCategory {
            case .transferFullAlreadyOwnedNonFloating:
                guard row.girTransfer == .full, !row.floatingInitial, row.adoptionAction == .adoptExactlyOneOwnedNativeRef else { throw M2FreezeError.invalidConfiguration("category/action mismatch for \(row.subjectID)") }
            case .transferNoneActuallyFloating:
                guard row.girTransfer == .none, row.floatingInitial, row.adoptionAction == .gObjectRefSinkExactlyOnce else { throw M2FreezeError.invalidConfiguration("category/action mismatch for \(row.subjectID)") }
            case .transferNoneNonFloatingBorrowed:
                guard row.girTransfer == .none, !row.floatingInitial, row.adoptionAction == .gObjectRefExactlyOnce else { throw M2FreezeError.invalidConfiguration("category/action mismatch for \(row.subjectID)") }
            case .ambiguousSelectedResult:
                throw M2FreezeError.blocker("ambiguous constructor ownership for \(row.subjectID)")
            }
        }
    }

    public func canonicalBytes() -> Data {
        CanonicalValue.object(["constructors": .array(constructors.map(\.canonicalValue)), "schemaVersion": .integer(Int64(schemaVersion))]).encodedData()
    }
}

public enum M2LedgerDecision: String, Codable, Sendable { case represented, notGeneratedAuthoritative, overrideApplied, blocker }
public enum M2LedgerSubjectKind: String, Codable, Sendable { case input, importDependency, type, member, enumValue, parameter, returnValue, ownership, diagnostic, fundamental }

public struct M2LedgerRow: Codable, Hashable, Sendable {
    public let subjectID: String
    public let kind: M2LedgerSubjectKind
    public let decision: M2LedgerDecision
    public let detail: String
    public let logicalInputID: String?
    public var canonicalValue: CanonicalValue { .object([
        "decision": .string(decision.rawValue), "detail": .string(detail), "kind": .string(kind.rawValue),
        "logicalInputID": logicalInputID.map(CanonicalValue.string) ?? .null, "subjectID": .string(subjectID)
    ]) }
}

public struct M2ClosureLedger: Codable, Sendable {
    public let schemaVersion: Int
    public let rows: [M2LedgerRow]
    public var blockers: [M2LedgerRow] { rows.filter { $0.decision == .blocker } }
    public var decisionCounts: [M2LedgerDecision: Int] { Dictionary(grouping: rows, by: \.decision).mapValues(\.count) }
    public var hasBlockers: Bool { !blockers.isEmpty }
    public func requireNoBlockers() throws { if let blocker = blockers.first { throw M2FreezeError.blocker(blocker.subjectID) } }
    public func canonicalBytes() -> Data { CanonicalValue.object(["rows": .array(rows.sorted { $0.subjectID < $1.subjectID }.map(\.canonicalValue)), "schemaVersion": .integer(Int64(schemaVersion))]).encodedData() }
}

public struct M2SelectedSubject: Codable, Hashable, Sendable {
    public let subjectID: String
    public let typeName: String
    public let kind: NativeMemberKind?
    public let name: String?
    public let cIdentifier: String?
    public let semanticAttributes: [String: String]
    public var canonicalValue: CanonicalValue { .object([
        "cIdentifier": cIdentifier.map(CanonicalValue.string) ?? .null, "kind": kind.map { .string($0.rawValue) } ?? .null,
        "name": name.map(CanonicalValue.string) ?? .null, "semanticAttributes": .object(semanticAttributes.mapValues(CanonicalValue.string)),
        "subjectID": .string(subjectID), "typeName": .string(typeName)
    ]) }
}

public enum M2ProductionPolicy {
    public static let representedFacts: [String: Set<String>] = [
        "Gio.Application.method:run.parameter:argv": ["array-shape", "attribute:length=0", "attribute:zero-terminated=0"],
        "Gtk.Editable.method:get_text": ["child:attribute"], "Gtk.Editable.method:set_text": ["child:attribute"],
        "Gtk.ScrolledWindow.method:set_child": ["child:attribute"], "Gtk.ScrolledWindow.method:set_min_content_height": ["child:attribute"],
        "Gtk.Widget.method:has_focus": ["child:attribute"], "Gtk.Window.method:set_child": ["child:attribute"], "Gtk.Window.method:set_title": ["child:attribute"],
        "Gtk.Box.method:set_spacing": ["child:attribute"], "Gtk.Box.method:get_spacing": ["child:attribute"],
        "Gtk.Widget.method:set_margin_top": ["child:attribute"], "Gtk.Widget.method:get_margin_top": ["child:attribute"],
        "Gtk.Widget.method:set_margin_bottom": ["child:attribute"], "Gtk.Widget.method:get_margin_bottom": ["child:attribute"],
        "Gtk.Widget.method:set_margin_start": ["child:attribute"], "Gtk.Widget.method:get_margin_start": ["child:attribute"],
        "Gtk.Widget.method:set_margin_end": ["child:attribute"], "Gtk.Widget.method:get_margin_end": ["child:attribute"],
        "Gtk.Window.method:get_title": ["child:attribute"],
        "Gtk.Widget.method:get_halign": ["child:attribute"], "Gtk.Widget.method:set_halign": ["child:attribute"],
        "Gtk.Widget.method:get_valign": ["child:attribute"], "Gtk.Widget.method:set_valign": ["child:attribute"]
    ]
    public static let expectedCIdentifiers: [String: String] = [
        "Gio.Application.method:quit": "g_application_quit", "Gio.Application.method:run": "g_application_run",
        "Gtk.Application.constructor:new": "gtk_application_new", "Gtk.ApplicationWindow.constructor:new": "gtk_application_window_new", "Gtk.Box.constructor:new": "gtk_box_new", "Gtk.Box.method:append": "gtk_box_append",
        "Gtk.Button.constructor:new_with_label": "gtk_button_new_with_label", "Gtk.Editable.method:get_text": "gtk_editable_get_text", "Gtk.Editable.method:set_text": "gtk_editable_set_text",
        "Gtk.Entry.constructor:new": "gtk_entry_new", "Gtk.Label.constructor:new": "gtk_label_new", "Gtk.Label.method:set_text": "gtk_label_set_text",
        "Gtk.ScrolledWindow.constructor:new": "gtk_scrolled_window_new", "Gtk.ScrolledWindow.method:set_child": "gtk_scrolled_window_set_child", "Gtk.ScrolledWindow.method:set_min_content_height": "gtk_scrolled_window_set_min_content_height", "Gtk.ScrolledWindow.method:set_policy": "gtk_scrolled_window_set_policy",
        "Gtk.Widget.method:get_height": "gtk_widget_get_height", "Gtk.Widget.method:get_width": "gtk_widget_get_width", "Gtk.Widget.method:grab_focus": "gtk_widget_grab_focus", "Gtk.Widget.method:has_focus": "gtk_widget_has_focus",
        "Gtk.Window.method:present": "gtk_window_present", "Gtk.Window.method:set_child": "gtk_window_set_child", "Gtk.Window.method:set_default_size": "gtk_window_set_default_size", "Gtk.Window.method:set_title": "gtk_window_set_title",
        "Gtk.Box.method:set_spacing": "gtk_box_set_spacing", "Gtk.Box.method:get_spacing": "gtk_box_get_spacing",
        "Gtk.Widget.method:set_margin_top": "gtk_widget_set_margin_top", "Gtk.Widget.method:get_margin_top": "gtk_widget_get_margin_top",
        "Gtk.Widget.method:set_margin_bottom": "gtk_widget_set_margin_bottom", "Gtk.Widget.method:get_margin_bottom": "gtk_widget_get_margin_bottom",
        "Gtk.Widget.method:set_margin_start": "gtk_widget_set_margin_start", "Gtk.Widget.method:get_margin_start": "gtk_widget_get_margin_start",
        "Gtk.Widget.method:set_margin_end": "gtk_widget_set_margin_end", "Gtk.Widget.method:get_margin_end": "gtk_widget_get_margin_end",
        "Gtk.Window.method:get_title": "gtk_window_get_title",
        "Gtk.Widget.method:get_halign": "gtk_widget_get_halign", "Gtk.Widget.method:set_halign": "gtk_widget_set_halign",
        "Gtk.Widget.method:get_valign": "gtk_widget_get_valign", "Gtk.Widget.method:set_valign": "gtk_widget_set_valign"
    ]
    public static let semanticPolicy = SelectedSemanticPolicy(representedFacts: representedFacts)
}

public struct M2ProductionAnalysis {
    public let inputSpec: M2GIRInputSpec
    public let documents: [GIRDocument]
    public let table: ResolutionTable
    public let selection: SelectionSpec
    public let overrides: OverrideSpec
    public let closure: ClosureResult
    public let selectedSubjects: [M2SelectedSubject]
    public let ownership: M2ConstructorOwnershipMatrix
    public let ledger: M2ClosureLedger
}

public enum M2ProductionAnalyzer {
    public static func analyze(inputData: Data, selectionData: Data, overridesData: Data, ownershipData: Data, girFiles: [String: URL]) throws -> M2ProductionAnalysis {
        let inputSpec = try JSONDecoder().decode(M2GIRInputSpec.self, from: inputData)
        guard Set(girFiles.keys) == Set(inputSpec.inputs.map { $0.logicalID.value }) else { throw M2FreezeError.invalidConfiguration("physical GIR arguments must contain exactly the four frozen logical IDs") }
        for input in inputSpec.inputs {
            guard let url = girFiles[input.logicalID.value], try ProjectSHA256.hash(fileAt: url) == input.rawSHA256 else { throw M2FreezeError.blocker("raw GIR hash mismatch for \(input.logicalID.value)") }
        }
        let selection = try JSONDecoder().decode(SelectionSpec.self, from: selectionData)
        let overrides = try JSONDecoder().decode(OverrideSpec.self, from: overridesData)
        guard overrides.rules.isEmpty else { throw M2FreezeError.blocker("production M2 override input is not empty") }
        let ownership = try JSONDecoder().decode(M2ConstructorOwnershipMatrix.self, from: ownershipData)
        let parser = GIRParser()
        let documents = try inputSpec.inputs.map { input in
            guard let url = girFiles[input.logicalID.value] else { throw M2FreezeError.invalidConfiguration("missing physical GIR for \(input.logicalID.value)") }
            return try parser.parse(data: Data(contentsOf: url), logicalID: input.logicalID, physicalURL: url)
        }
        let table = ResolutionTable(documents: documents)
        let closure = SelectedClosureResolver(table: table).discover(selection: selection, overrides: overrides, policy: M2ProductionPolicy.semanticPolicy)
        let selectedSubjects = try auditSelection(selection: selection, table: table)
        try ownership.validate(selection: selection, table: table)
        let ledger = buildLedger(inputSpec: inputSpec, selection: selection, overrides: overrides, table: table, closure: closure, selectedSubjects: selectedSubjects, ownership: ownership)
        return M2ProductionAnalysis(inputSpec: inputSpec, documents: documents, table: table, selection: selection, overrides: overrides, closure: closure, selectedSubjects: selectedSubjects, ownership: ownership, ledger: ledger)
    }

    static func validateExpectedCIdentifier(subjectID: String, actual: String?) throws {
        guard let expected = M2ProductionPolicy.expectedCIdentifiers[subjectID] else {
            throw M2FreezeError.blocker("missing expected C identifier policy for \(subjectID)")
        }
        guard actual == expected else { throw M2FreezeError.blocker("c:identifier mismatch for \(subjectID)") }
    }

    private static func auditSelection(selection: SelectionSpec, table: ResolutionTable) throws -> [M2SelectedSubject] {
        var subjects: [M2SelectedSubject] = []
        for root in selection.roots {
            guard !root.typeName.hasPrefix("Adw.") else { throw M2FreezeError.blocker("Adw selected subject") }
            guard let type = table.resolveQualified(root.typeName) else { throw M2FreezeError.blocker("unresolved selected type \(root.typeName)") }
            subjects.append(M2SelectedSubject(subjectID: type.subjectID, typeName: type.subjectID, kind: nil, name: nil, cIdentifier: type.cIdentifier, semanticAttributes: type.semanticAttributes))
            for selected in root.members {
                let subjectID = "\(type.subjectID).\(selected.kind.rawValue):\(selected.name)"
                guard let member = type.members.first(where: { $0.kind == selected.kind && $0.name == selected.name }) else { throw M2FreezeError.blocker("unresolved selected member \(subjectID)") }
                if selected.kind != .signal { try validateExpectedCIdentifier(subjectID: subjectID, actual: member.cIdentifier) }
                if selected.kind == .signal, type.name == "Button", selected.name == "clicked" { guard member.semanticAttributes["action"] == "1" else { throw M2FreezeError.blocker("Gtk.Button clicked action metadata was not retained") } }
                if selected.kind == .signal, type.name == "Application", selected.name == "activate" { guard member.semanticAttributes["when"] == "last" else { throw M2FreezeError.blocker("GApplication activate signal metadata was not retained") } }
                subjects.append(M2SelectedSubject(subjectID: member.subjectID, typeName: type.subjectID, kind: member.kind, name: member.name, cIdentifier: member.cIdentifier, semanticAttributes: member.semanticAttributes))
            }
        }
        return subjects.sorted { $0.subjectID < $1.subjectID }
    }

    static func buildLedger(inputSpec: M2GIRInputSpec, selection: SelectionSpec, overrides: OverrideSpec, table: ResolutionTable, closure: ClosureResult, selectedSubjects: [M2SelectedSubject], ownership: M2ConstructorOwnershipMatrix) -> M2ClosureLedger {
        var rows: [String: M2LedgerRow] = [:]
        func add(_ row: M2LedgerRow) { rows[row.subjectID] = row }
        for input in inputSpec.inputs { add(M2LedgerRow(subjectID: "input:\(input.logicalID.value)", kind: .input, decision: .represented, detail: "\(input.namespace)-\(input.version) \(input.sourcePackage)=\(input.sourcePackageVersion) rawSHA256=\(input.rawSHA256)", logicalInputID: input.logicalID.value)) }
        let inputIDs = Set(inputSpec.inputs.map { $0.logicalID.value })
        for document in table.documents {
            for include in document.includes {
                let inSet = inputIDs.contains(include.value)
                add(M2LedgerRow(subjectID: "import:\(document.identity.logicalID.value)->\(include.value)", kind: .importDependency, decision: inSet ? .represented : .notGeneratedAuthoritative, detail: inSet ? "selected production namespace dependency" : "authoritative GIR import outside the exact four-input production set", logicalInputID: document.identity.logicalID.value))
            }
        }
        for type in closure.types {
            let decision: M2LedgerDecision = closure.appliedOverrides.contains { $0.target == type.subjectID } ? .overrideApplied : .represented
            add(M2LedgerRow(subjectID: "type:\(type.subjectID)", kind: .type, decision: decision, detail: "kind=\(type.kind.rawValue);cType=\(type.cType ?? "");abstract=\(type.abstract);constructible=\(type.constructible);introspectable=\(type.introspectable);interfaces=\(type.interfaces.map(\.qualifiedName).joined(separator: ","))", logicalInputID: table.typeInputs[type.subjectID]))
            for dependencyReference in ([type.parent].compactMap { $0 } + type.interfaces) {
                let dependency: String
                switch table.resolve(dependencyReference, from: type.namespace) {
                case .success(let resolvedType): dependency = resolvedType.subjectID
                case .failure: dependency = dependencyReference.qualifiedName
                }
                let resolved = closure.types.contains { $0.subjectID == dependency }
                add(M2LedgerRow(subjectID: "type-dependency:\(type.subjectID)->\(dependency)", kind: .type, decision: resolved ? .represented : .blocker, detail: resolved ? "transitive parent/interface represented" : "selected transitive parent/interface unresolved", logicalInputID: table.typeInputs[type.subjectID]))
            }
            if type.kind == .enumeration || type.kind == .bitfield {
                for value in type.enumValues {
                    let override = closure.appliedOverrides.first { $0.target == value.subjectID }
                    let decision: M2LedgerDecision
                    if let override {
                        decision = override.kind == .excludeFromSelectedOutput ? .notGeneratedAuthoritative : .overrideApplied
                    } else if value.introspectable && value.unsupportedFacts.isEmpty {
                        decision = .represented
                    } else {
                        decision = .blocker
                    }
                    let semantic = value.semanticAttributes.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: ",")
                    add(M2LedgerRow(subjectID: "enumValue:\(value.subjectID)", kind: .enumValue, decision: decision, detail: "name=\(value.name);rawValue=\(value.rawValue);cIdentifier=\(value.cIdentifier ?? "");glibNick=\(value.glibNick ?? "");introspectable=\(value.introspectable);semantic=\(semantic);unsupported=\(value.unsupportedFacts.sorted().joined(separator: ","))", logicalInputID: table.typeInputs[type.subjectID]))
                }
            }
        }
        for subject in selectedSubjects where subject.kind != nil {
            guard let type = table.resolveQualified(subject.typeName), let member = type.members.first(where: { $0.subjectID == subject.subjectID }) else { add(M2LedgerRow(subjectID: "member:\(subject.subjectID)", kind: .member, decision: .blocker, detail: "selected member disappeared during ledger construction", logicalInputID: table.typeInputs[subject.typeName])); continue }
            let overridden = closure.appliedOverrides.contains { $0.target == member.subjectID }
            add(M2LedgerRow(subjectID: "member:\(member.subjectID)", kind: .member, decision: overridden ? .overrideApplied : .represented, detail: "kind=\(member.kind.rawValue);cIdentifier=\(member.cIdentifier ?? "");semantic=\(member.semanticAttributes.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: ","))", logicalInputID: table.typeInputs[type.subjectID]))
            for parameter in member.parameters {
                let ref = parameter.type.qualifiedName
                let refDecision: M2LedgerDecision = parameter.unsupportedFacts.isEmpty || M2ProductionPolicy.semanticPolicy.represents(subject: "\(member.subjectID).parameter:\(parameter.name)", facts: parameter.unsupportedFacts) ? .represented : .blocker
                add(M2LedgerRow(subjectID: "parameter:\(member.subjectID):\(parameter.name)", kind: .parameter, decision: refDecision, detail: "type=\(ref);cType=\(parameter.type.cType ?? "");direction=\(parameter.direction.rawValue);transfer=\(parameter.transfer.rawValue);nullable=\(parameter.nullable);allowNone=\(parameter.allowNone);callerAllocates=\(parameter.callerAllocates);closure=\(parameter.closureIndex.map(String.init) ?? "");destroy=\(parameter.destroyIndex.map(String.init) ?? "");scope=\(parameter.scope ?? "")", logicalInputID: table.typeInputs[type.subjectID]))
                addReference(ref, from: type.namespace, owner: member.subjectID, table: table, closure: closure, rows: &rows)
            }
            if let returnValue = member.returnValue {
                let ref = returnValue.type.qualifiedName
                let refDecision: M2LedgerDecision = returnValue.unsupportedFacts.isEmpty ? .represented : (M2ProductionPolicy.semanticPolicy.represents(subject: "\(member.subjectID).return", facts: returnValue.unsupportedFacts) ? .represented : .blocker)
                add(M2LedgerRow(subjectID: "return:\(member.subjectID)", kind: .returnValue, decision: refDecision, detail: "type=\(ref);cType=\(returnValue.type.cType ?? "");transfer=\(returnValue.transfer.rawValue);nullable=\(returnValue.nullable);allowNone=\(returnValue.allowNone)", logicalInputID: table.typeInputs[type.subjectID]))
                addReference(ref, from: type.namespace, owner: member.subjectID, table: table, closure: closure, rows: &rows)
            }
        }
        for row in ownership.constructors {
            let typeName = row.subjectID.split(separator: ".").prefix(2).joined(separator: ".")
            add(M2LedgerRow(subjectID: "ownership:\(row.subjectID)", kind: .ownership, decision: .represented, detail: "cIdentifier=\(row.cIdentifier);transfer=\(row.girTransfer.rawValue);floatingInitial=\(row.floatingInitial);category=\(row.ownershipCategory.rawValue);action=\(row.adoptionAction.rawValue)", logicalInputID: table.typeInputs[typeName]))
        }
        for diagnostic in closure.diagnostics where diagnostic.severity == .error { add(M2LedgerRow(subjectID: "diagnostic:\(diagnostic.code):\(diagnostic.subjectID)", kind: .diagnostic, decision: .blocker, detail: diagnostic.detail, logicalInputID: diagnostic.logicalInputID)) }
        for applied in closure.appliedOverrides { add(M2LedgerRow(subjectID: "override:\(applied.target)", kind: .member, decision: .overrideApplied, detail: "rule=\(applied.ruleID);kind=\(applied.kind.rawValue)", logicalInputID: nil)) }
        let required = ["GObject.Object", "GObject.InitiallyUnowned", "Gio.Application", "Gio.ApplicationFlags", "Gtk.Application", "Gtk.ApplicationWindow", "Gtk.Window", "Gtk.Widget", "Gtk.Box", "Gtk.Orientation", "Gtk.Align", "Gtk.Label", "Gtk.Button", "Gtk.Entry", "Gtk.Editable", "Gtk.ScrolledWindow", "Gtk.PolicyType"]
        for subject in required where !closure.types.contains(where: { $0.subjectID == subject }) { add(M2LedgerRow(subjectID: "required:\(subject)", kind: .type, decision: .blocker, detail: "required M2 transitive subject is absent", logicalInputID: nil)) }
        if !overrides.rules.isEmpty { add(M2LedgerRow(subjectID: "override:production", kind: .diagnostic, decision: .blocker, detail: "production override input must remain empty", logicalInputID: nil)) }
        return M2ClosureLedger(schemaVersion: 1, rows: rows.values.sorted { $0.subjectID < $1.subjectID })
    }

    private static func addReference(_ reference: String, from namespace: String, owner: String, table: ResolutionTable, closure: ClosureResult, rows: inout [String: M2LedgerRow]) {
        let parts = reference.split(separator: ".", maxSplits: 1).map(String.init)
        if SelectedClosureResolver.fundamentalTypeNames.contains(reference) { rows["fundamental:\(reference)"] = M2LedgerRow(subjectID: "fundamental:\(reference)", kind: .fundamental, decision: .notGeneratedAuthoritative, detail: "native ABI fundamental type", logicalInputID: nil); return }
        let typeReference = TypeReference(name: parts.count == 2 ? parts[1] : reference, namespace: parts.count == 2 ? parts[0] : nil)
        switch table.resolve(typeReference, from: namespace) {
        case .success(let type): rows["reference:\(owner)->\(type.subjectID)"] = M2LedgerRow(subjectID: "reference:\(owner)->\(type.subjectID)", kind: .type, decision: closure.types.contains { $0.subjectID == type.subjectID } ? .represented : .blocker, detail: "selected parameter/return type dependency", logicalInputID: table.typeInputs[type.subjectID])
        case .failure(let diagnostic): rows["reference:\(owner)->\(reference)"] = M2LedgerRow(subjectID: "reference:\(owner)->\(reference)", kind: .type, decision: .blocker, detail: diagnostic.detail, logicalInputID: diagnostic.logicalInputID)
        }
    }
}

extension SelectedClosureResolver {
    public static let fundamentalTypeNames: Set<String> = ["none", "void", "utf8", "filename", "gboolean", "gint", "guint", "gint8", "guint8", "gint16", "guint16", "gint32", "guint32", "gint64", "guint64", "gfloat", "gdouble", "gpointer", "GCallback", "GDestroyNotify"]
}
