import Foundation

public enum DiagnosticSeverity: String, Codable, Sendable { case error, warning, info }
public struct Diagnostic: Codable, Hashable, Equatable, Sendable, Error {
    public let severity: DiagnosticSeverity
    public let code: String
    public let subjectID: String
    public let detail: String
    public let logicalInputID: String?
    public init(severity: DiagnosticSeverity, code: String, subjectID: String, detail: String, logicalInputID: String? = nil) { self.severity = severity; self.code = code; self.subjectID = subjectID; self.detail = detail; self.logicalInputID = logicalInputID }
    public var canonicalValue: CanonicalValue { .object([
        "code": .string(code), "detail": .string(detail), "logicalInputID": logicalInputID.map(CanonicalValue.string) ?? .null,
        "severity": .string(severity.rawValue), "subjectID": .string(subjectID)
    ]) }
}

public struct ResolutionTable: Sendable {
    public let documents: [GIRDocument]
    public let types: [String: NativeType]
    public let typeInputs: [String: String]
    public let imports: [String: [String]]
    public let diagnostics: [Diagnostic]

    public init(documents: [GIRDocument]) {
        self.documents = documents.sorted { $0.identity.logicalID < $1.identity.logicalID }
        let grouped = Dictionary(grouping: self.documents, by: { $0.identity.namespace })
        var typeMap: [String: NativeType] = [:]
        var inputMap: [String: String] = [:]
        var importMap: [String: [String]] = [:]
        var tableDiagnostics: [Diagnostic] = []
        for namespace in grouped.keys.sorted() {
            guard let namespaceDocuments = grouped[namespace] else { continue }
            guard namespaceDocuments.count == 1, let document = namespaceDocuments.first else {
                let versions = Set(namespaceDocuments.map { $0.identity.version })
                let inputs = namespaceDocuments.map { "\($0.identity.logicalID.value)=\($0.identity.namespace)-\($0.identity.version)" }.sorted().joined(separator: ",")
                if versions.count == 1, let version = versions.first {
                    tableDiagnostics.append(Diagnostic(severity: .error, code: "DUPLICATE_PARSED_NAMESPACE_IDENTITY", subjectID: namespace, detail: "parsed namespace/version \(namespace)-\(version) is provided by multiple logical inputs: \(inputs)"))
                } else {
                    let parsedVersions = namespaceDocuments.map { "\($0.identity.namespace)-\($0.identity.version)" }.sorted().joined(separator: ",")
                    tableDiagnostics.append(Diagnostic(severity: .error, code: "CONFLICTING_PARSED_NAMESPACE_VERSION", subjectID: namespace, detail: "parsed namespace has conflicting versions: \(parsedVersions); logical inputs: \(inputs)"))
                }
                continue
            }
            let parsedNamespace = document.identity.namespace
            importMap[parsedNamespace] = document.includes.map(\.namespace).sorted()
            for type in document.types {
                let key = type.subjectID
                typeMap[key] = type; inputMap[key] = document.identity.logicalID.value
            }
        }
        self.types = typeMap; self.typeInputs = inputMap; self.imports = importMap
        self.diagnostics = tableDiagnostics.sorted { lexicographicallyPrecedes([$0.code, $0.subjectID, $0.detail], [$1.code, $1.subjectID, $1.detail]) }
    }

    public func resolve(_ reference: TypeReference, from declaringNamespace: String) -> Result<NativeType, Diagnostic> {
        let candidates = candidateNames(reference, from: declaringNamespace)
        let matches = candidates.compactMap { types[$0] }
        let unique = Dictionary(grouping: matches, by: \.subjectID).values.compactMap(\.first)
        if unique.count == 1, let value = unique.first { return .success(value) }
        if unique.count > 1 { return .failure(Diagnostic(severity: .error, code: "AMBIGUOUS_TYPE", subjectID: reference.qualifiedName, detail: "reference resolves to multiple selected namespaces")) }
        return .failure(Diagnostic(severity: .error, code: "MISSING_TYPE", subjectID: reference.qualifiedName, detail: "unable to resolve type from \(declaringNamespace)"))
    }

    public func resolveQualified(_ name: String) -> NativeType? { types[name] }

    public func canonicalBytes() -> Data {
        let value: CanonicalValue = .object([
            "documents": .array(documents.map { $0.canonicalValue }),
            "types": .array(types.keys.sorted().map { types[$0]!.canonicalValue })
        ])
        return value.encodedData()
    }

    private func candidateNames(_ reference: TypeReference, from namespace: String) -> [String] {
        if let referenceNamespace = reference.namespace { return ["\(referenceNamespace).\(reference.name)"] }
        var names = ["\(namespace).\(reference.name)"]
        for imported in imports[namespace] ?? [] { names.append("\(imported).\(reference.name)") }
        return names
    }
}

public struct AppliedOverride: Codable, Hashable, Equatable, Sendable {
    public let ruleID: String
    public let target: String
    public let kind: OverrideResolutionKind
    public let rationale: String
    public let payload: String?
    public var canonicalValue: CanonicalValue { .object([
        "kind": .string(kind.rawValue), "payload": payload.map(CanonicalValue.string) ?? .null,
        "rationale": .string(rationale), "ruleID": .string(ruleID), "target": .string(target)
    ]) }
}

public struct ClosureResult: Sendable {
    public let types: [NativeType]
    public let diagnostics: [Diagnostic]
    public let appliedOverrides: [AppliedOverride]
    public var hasErrors: Bool { diagnostics.contains { $0.severity == .error } }
    public func canonicalBytes() -> Data {
        let overrideValues = appliedOverrides.sorted { $0.ruleID < $1.ruleID }.map { $0.canonicalValue }
        let diagnosticValues = diagnostics.sorted(by: Self.diagnosticOrder).map { $0.canonicalValue }
        let typeValues = types.sorted { $0.subjectID < $1.subjectID }.map { $0.canonicalValue }
        return CanonicalValue.object(["appliedOverrides": .array(overrideValues), "diagnostics": .array(diagnosticValues),
                                      "foundation": .string(GeneratorIdentity.foundation),
                                      "schemaVersion": .integer(Int64(GeneratorIdentity.generatorSchemaVersion)),
                                      "types": .array(typeValues)]).encodedData()
    }
    private static func diagnosticOrder(_ lhs: Diagnostic, _ rhs: Diagnostic) -> Bool {
        let left = [lhs.severity.rawValue, lhs.code, lhs.subjectID, lhs.detail, lhs.logicalInputID ?? ""]
        let right = [rhs.severity.rawValue, rhs.code, rhs.subjectID, rhs.detail, rhs.logicalInputID ?? ""]
        return lexicographicallyPrecedes(left, right)
    }
}

public struct SelectedSemanticPolicy: Sendable {
    public let representedFacts: [String: Set<String>]

    public init(representedFacts: [String: Set<String>] = [:]) {
        self.representedFacts = representedFacts
    }

    public static let strict = Self()

    public func represents(subject: String, facts: [String]) -> Bool {
        guard let expected = representedFacts[subject] else { return false }
        return Set(facts) == expected
    }
}

public struct SelectedClosureResolver {
    public let table: ResolutionTable
    public init(table: ResolutionTable) { self.table = table }

    public func discover(selection: SelectionSpec, overrides: OverrideSpec = try! OverrideSpec(rules: []), policy: SelectedSemanticPolicy = .strict) -> ClosureResult {
        var found: [String: NativeType] = [:]
        var diagnostics: [Diagnostic] = table.diagnostics
        var applied: [AppliedOverride] = []
        for rule in overrides.rules where rule.kind == .mapType || rule.kind == .classifySemantic {
            diagnostics.append(Diagnostic(severity: .error, code: "UNSUPPORTED_OVERRIDE_BEHAVIOR", subjectID: rule.target, detail: rule.kind.rawValue))
        }
        if !diagnostics.isEmpty {
            return ClosureResult(types: [], diagnostics: diagnostics.sorted {
                lexicographicallyPrecedes([$0.severity.rawValue, $0.code, $0.subjectID, $0.detail, $0.logicalInputID ?? ""], [$1.severity.rawValue, $1.code, $1.subjectID, $1.detail, $1.logicalInputID ?? ""])
            }, appliedOverrides: [])
        }
        var queue: [(NativeType, SelectionRoot?)] = []
        for root in selection.roots {
            guard let type = table.resolveQualified(root.typeName) else {
                diagnostics.append(Diagnostic(severity: .error, code: "MISSING_SELECTED_TYPE", subjectID: root.typeName, detail: "selected root type is unresolved"))
                continue
            }
            queue.append((type, root))
        }
        var visited: Set<String> = []
        while !queue.isEmpty {
            let (type, root) = queue.removeFirst()
            if visited.contains(type.subjectID) { continue }
            visited.insert(type.subjectID)
            if !accept(subject: type.subjectID, unsupported: !type.introspectable || !type.unsupportedFacts.isEmpty, facts: type.unsupportedFacts, overrides: overrides, policy: policy, diagnostics: &diagnostics, applied: &applied, inputID: table.typeInputs[type.subjectID], depth: .type) { continue }
            enqueue(type.parent, from: type.namespace, queue: &queue, diagnostics: &diagnostics)
            for interface in type.interfaces { enqueue(interface, from: type.namespace, queue: &queue, diagnostics: &diagnostics) }
            if type.kind == .enumeration || type.kind == .bitfield {
                if type.enumValues.isEmpty {
                    diagnostics.append(Diagnostic(severity: .error, code: "EMPTY_SELECTED_ENUM_DEFINITION", subjectID: type.subjectID, detail: "selected enumeration/bitfield has no parsed direct GIR member values", logicalInputID: table.typeInputs[type.subjectID]))
                }
                for value in type.enumValues {
                    _ = accept(subject: value.subjectID, unsupported: !value.introspectable || !value.unsupportedFacts.isEmpty, facts: value.unsupportedFacts, overrides: overrides, policy: policy, diagnostics: &diagnostics, applied: &applied, inputID: table.typeInputs[type.subjectID], depth: .enumValue)
                }
                found[type.subjectID] = type.selectingMembers([])
                continue
            }
            if type.kind == .callback {
                for parameter in type.callbackParameters {
                    _ = accept(subject: "\(type.subjectID).parameter:\(parameter.name)", unsupported: !parameter.unsupportedFacts.isEmpty, facts: parameter.unsupportedFacts, overrides: overrides, policy: policy, diagnostics: &diagnostics, applied: &applied, inputID: table.typeInputs[type.subjectID], depth: .parameter)
                    enqueue(parameter.type, from: type.namespace, queue: &queue, diagnostics: &diagnostics)
                }
                if let returnValue = type.callbackReturnValue {
                    _ = accept(subject: "\(type.subjectID).return", unsupported: !returnValue.unsupportedFacts.isEmpty, facts: returnValue.unsupportedFacts, overrides: overrides, policy: policy, diagnostics: &diagnostics, applied: &applied, inputID: table.typeInputs[type.subjectID], depth: .returnValue)
                    enqueue(returnValue.type, from: type.namespace, queue: &queue, diagnostics: &diagnostics)
                }
            }
            let selectedMembers = root?.typeOnly == true ? [] : (root?.members.isEmpty == false ? root!.members : type.members.map { SelectionMember(kind: $0.kind, name: $0.name) })
            var emittedMembers: [NativeMember] = []
            for selected in selectedMembers {
                guard let member = type.members.first(where: { $0.kind == selected.kind && $0.name == selected.name }) else {
                    diagnostics.append(Diagnostic(severity: .error, code: "MISSING_SELECTED_MEMBER", subjectID: "\(type.subjectID).\(selected.kind.rawValue):\(selected.name)", detail: "selected member is unresolved", logicalInputID: table.typeInputs[type.subjectID]))
                    continue
                }
                if !accept(subject: member.subjectID, unsupported: !member.introspectable || !member.unsupportedFacts.isEmpty, facts: member.unsupportedFacts, overrides: overrides, policy: policy, diagnostics: &diagnostics, applied: &applied, inputID: table.typeInputs[type.subjectID], depth: .member) { continue }
                emittedMembers.append(member)
                for parameter in member.parameters {
                    _ = accept(subject: "\(member.subjectID).parameter:\(parameter.name)", unsupported: !parameter.unsupportedFacts.isEmpty, facts: parameter.unsupportedFacts, overrides: overrides, policy: policy, diagnostics: &diagnostics, applied: &applied, inputID: table.typeInputs[type.subjectID], depth: .parameter)
                    enqueue(parameter.type, from: type.namespace, queue: &queue, diagnostics: &diagnostics)
                }
                if let returnValue = member.returnValue {
                    _ = accept(subject: "\(member.subjectID).return", unsupported: !returnValue.unsupportedFacts.isEmpty, facts: returnValue.unsupportedFacts, overrides: overrides, policy: policy, diagnostics: &diagnostics, applied: &applied, inputID: table.typeInputs[type.subjectID], depth: .returnValue)
                    enqueue(returnValue.type, from: type.namespace, queue: &queue, diagnostics: &diagnostics)
                }
            }
            found[type.subjectID] = type.selectingMembers(emittedMembers)
        }
        let sortedDiagnostics = diagnostics.sorted {
            lexicographicallyPrecedes([$0.severity.rawValue, $0.code, $0.subjectID, $0.detail], [$1.severity.rawValue, $1.code, $1.subjectID, $1.detail])
        }
        return ClosureResult(types: found.values.sorted { $0.subjectID < $1.subjectID }, diagnostics: sortedDiagnostics, appliedOverrides: applied.sorted { $0.ruleID < $1.ruleID })
    }

    private func enqueue(_ reference: TypeReference?, from namespace: String, queue: inout [(NativeType, SelectionRoot?)], diagnostics: inout [Diagnostic]) {
        guard let reference else { return }
        if reference.namespace == nil && Self.fundamentalTypes.contains(reference.name) { return }
        switch table.resolve(reference, from: namespace) {
        case .success(let type): queue.append((type, try! SelectionRoot(typeName: type.subjectID, members: [], typeOnly: true)))
        case .failure(let diagnostic): diagnostics.append(diagnostic)
        }
    }

    private static let fundamentalTypes: Set<String> = [
        "none", "void", "utf8", "filename", "gboolean", "gint", "guint", "gint8", "guint8", "gint16", "guint16", "gint32", "guint32", "gint64", "guint64", "gfloat", "gdouble", "gpointer", "GCallback", "GDestroyNotify"
    ]

    private enum SubjectDepth { case type, member, enumValue, parameter, returnValue }

    private func accept(subject: String, unsupported: Bool, facts: [String], overrides: OverrideSpec, policy: SelectedSemanticPolicy, diagnostics: inout [Diagnostic], applied: inout [AppliedOverride], inputID: String? = nil, depth: SubjectDepth) -> Bool {
        if let rule = overrides.rule(for: subject) {
            guard rule.kind == .excludeFromSelectedOutput || rule.kind == .acknowledgeUnavailable else {
                diagnostics.append(Diagnostic(severity: .error, code: "UNSUPPORTED_OVERRIDE_BEHAVIOR", subjectID: subject, detail: rule.kind.rawValue, logicalInputID: inputID))
                return false
            }
            guard depth == .type || depth == .member || depth == .enumValue else {
                diagnostics.append(Diagnostic(severity: .error, code: "UNSUPPORTED_OVERRIDE_BEHAVIOR", subjectID: subject, detail: "\(rule.kind.rawValue) cannot resolve nested selected semantics", logicalInputID: inputID))
                return false
            }
            guard unsupported || rule.kind == .excludeFromSelectedOutput else {
                diagnostics.append(Diagnostic(severity: .error, code: "UNSUPPORTED_OVERRIDE_BEHAVIOR", subjectID: subject, detail: "acknowledgeUnavailable has no unsupported fact to acknowledge", logicalInputID: inputID))
                return false
            }
            applied.append(AppliedOverride(ruleID: rule.id, target: rule.target, kind: rule.kind, rationale: rule.rationale, payload: rule.payload))
            return rule.kind != .excludeFromSelectedOutput
        }
        guard unsupported else { return true }
        if policy.represents(subject: subject, facts: facts) { return true }
        diagnostics.append(Diagnostic(severity: .error, code: "UNSUPPORTED_SELECTED_SEMANTIC", subjectID: subject, detail: facts.sorted().joined(separator: ","), logicalInputID: inputID))
        return false
    }
}

private func lexicographicallyPrecedes(_ lhs: [String], _ rhs: [String]) -> Bool {
    for (left, right) in zip(lhs, rhs) { if left != right { return left < right } }
    return lhs.count < rhs.count
}
