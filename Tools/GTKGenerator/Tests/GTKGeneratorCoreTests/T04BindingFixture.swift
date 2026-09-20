import Foundation
@testable import UltraGTKGeneratorCore

enum T04BindingFixture {
    private struct NativeTypeFixture: Decodable {
        let value: NativeType

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            value = NativeType(
                namespace: try c.decode(String.self, forKey: .namespace),
                name: try c.decode(String.self, forKey: .name),
                kind: try c.decode(NativeTypeKind.self, forKey: .kind),
                cType: try c.decodeIfPresent(String.self, forKey: .cType),
                cIdentifier: try c.decodeIfPresent(String.self, forKey: .cIdentifier),
                parent: try c.decodeIfPresent(TypeReference.self, forKey: .parent),
                interfaces: try c.decode([TypeReference].self, forKey: .interfaces),
                abstract: try c.decode(Bool.self, forKey: .abstract),
                introspectable: true,
                members: try c.decode([NativeMember].self, forKey: .members),
                enumValues: try c.decode([NativeEnumValue].self, forKey: .enumValues),
                callbackParameters: try c.decode([NativeParameter].self, forKey: .callbackParameters),
                callbackReturnValue: try c.decodeIfPresent(NativeReturnValue.self, forKey: .callbackReturnValue),
                unsupportedFacts: try c.decode([String].self, forKey: .unsupportedFacts),
                semanticAttributes: try c.decode([String: String].self, forKey: .semanticAttributes))
        }

        private enum CodingKeys: String, CodingKey {
            case namespace, name, kind, cType, cIdentifier, parent, interfaces, abstract, members, enumValues
            case callbackParameters, callbackReturnValue, unsupportedFacts, semanticAttributes
        }
    }

    private struct NativeIRFixture: Decodable {
        let types: [NativeTypeFixture]
        let appliedOverrides: [AppliedOverride]
    }

    private static var packageRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private static var configurationRoot: URL {
        packageRoot.appendingPathComponent("Configuration/M2")
    }

    private static func data(_ name: String) throws -> Data {
        try Data(contentsOf: configurationRoot.appendingPathComponent(name))
    }

    static func productionAnalysis() throws -> M2ProductionAnalysis {
        let decoder = JSONDecoder()
        let ir = try decoder.decode(NativeIRFixture.self, from: data("Frozen/native-ir.json"))
        let selection = try decoder.decode(SelectionSpec.self, from: data("selection.json"))
        let overrides = try decoder.decode(OverrideSpec.self, from: data("overrides.json"))
        let ownership = try decoder.decode(M2ConstructorOwnershipMatrix.self, from: data("constructor-ownership.json"))
        let inputSpec = try decoder.decode(M2GIRInputSpec.self, from: data("gir-inputs.json"))
        let ledger = try decoder.decode(M2ClosureLedger.self, from: data("Frozen/closure-ledger.json"))
        let types = ir.types.map(\.value)
        let closure = ClosureResult(types: types, diagnostics: [], appliedOverrides: ir.appliedOverrides)
        let identity = GIRInputIdentity(logicalID: try LogicalInputID("Fixture-1.0"), namespace: "Fixture", version: "1.0", rawSHA256: "fixture")
        let document = GIRDocument(identity: identity, physicalURL: packageRoot.appendingPathComponent("Tests/Fixtures/fixture.gir"), includes: [], types: types)
        let table = ResolutionTable(documents: [document])
        let selectedSubjects = selection.roots.flatMap { root -> [M2SelectedSubject] in
            guard let type = table.resolveQualified(root.typeName) else { return [] }
            let typeSubject = M2SelectedSubject(subjectID: type.subjectID, typeName: type.subjectID, kind: nil, name: nil, cIdentifier: type.cIdentifier, semanticAttributes: type.semanticAttributes)
            let members = root.members.compactMap { selected -> M2SelectedSubject? in
                guard let member = type.members.first(where: { $0.kind == selected.kind && $0.name == selected.name }) else { return nil }
                return M2SelectedSubject(subjectID: member.subjectID, typeName: type.subjectID, kind: member.kind, name: member.name, cIdentifier: member.cIdentifier, semanticAttributes: member.semanticAttributes)
            }
            return [typeSubject] + members
        }
        return M2ProductionAnalysis(inputSpec: inputSpec, documents: [document], table: table, selection: selection, overrides: overrides, closure: closure, selectedSubjects: selectedSubjects, ownership: ownership, ledger: ledger)
    }

    static func replacingPhysicalURL(_ analysis: M2ProductionAnalysis, _ physicalURL: URL) -> M2ProductionAnalysis {
        let original = analysis.documents[0]
        let document = GIRDocument(identity: original.identity, physicalURL: physicalURL, includes: original.includes, types: original.types, functions: original.functions)
        return M2ProductionAnalysis(inputSpec: analysis.inputSpec, documents: [document], table: ResolutionTable(documents: [document]), selection: analysis.selection, overrides: analysis.overrides, closure: analysis.closure, selectedSubjects: analysis.selectedSubjects, ownership: analysis.ownership, ledger: analysis.ledger)
    }

    static func reordered(_ analysis: M2ProductionAnalysis) throws -> M2ProductionAnalysis {
        let types = analysis.closure.types.reversed()
        let document = GIRDocument(identity: analysis.documents[0].identity, physicalURL: analysis.documents[0].physicalURL, includes: analysis.documents[0].includes, types: Array(types))
        let table = ResolutionTable(documents: [document])
        let closure = ClosureResult(types: Array(types), diagnostics: analysis.closure.diagnostics.reversed(), appliedOverrides: analysis.closure.appliedOverrides.reversed())
        let ownership = try M2ConstructorOwnershipMatrix(constructors: analysis.ownership.constructors.reversed())
        return M2ProductionAnalysis(inputSpec: analysis.inputSpec, documents: [document], table: table, selection: analysis.selection, overrides: analysis.overrides, closure: closure, selectedSubjects: analysis.selectedSubjects.reversed(), ownership: ownership, ledger: analysis.ledger)
    }

    static func replacingTypes(_ analysis: M2ProductionAnalysis, _ transform: (NativeType) -> NativeType) -> M2ProductionAnalysis {
        let types = analysis.closure.types.map(transform)
        let document = GIRDocument(identity: analysis.documents[0].identity, physicalURL: analysis.documents[0].physicalURL, includes: analysis.documents[0].includes, types: types)
        let table = ResolutionTable(documents: [document])
        let closure = ClosureResult(types: types, diagnostics: analysis.closure.diagnostics, appliedOverrides: analysis.closure.appliedOverrides)
        return M2ProductionAnalysis(inputSpec: analysis.inputSpec, documents: [document], table: table, selection: analysis.selection, overrides: analysis.overrides, closure: closure, selectedSubjects: analysis.selectedSubjects, ownership: analysis.ownership, ledger: analysis.ledger)
    }

    static func replacingOwnership(_ analysis: M2ProductionAnalysis, _ rows: [M2ConstructorOwnershipRow]) throws -> M2ProductionAnalysis {
        let ownership = try M2ConstructorOwnershipMatrix(constructors: rows)
        return M2ProductionAnalysis(inputSpec: analysis.inputSpec, documents: analysis.documents, table: analysis.table, selection: analysis.selection, overrides: analysis.overrides, closure: analysis.closure, selectedSubjects: analysis.selectedSubjects, ownership: ownership, ledger: analysis.ledger)
    }

    static func copiedType(_ type: NativeType, members: [NativeMember]? = nil, enumValues: [NativeEnumValue]? = nil) -> NativeType {
        NativeType(namespace: type.namespace, name: type.name, kind: type.kind, cType: type.cType, cIdentifier: type.cIdentifier, parent: type.parent, interfaces: type.interfaces, abstract: type.abstract, constructible: type.constructible, introspectable: type.introspectable, members: members ?? type.members, enumValues: enumValues ?? type.enumValues, callbackParameters: type.callbackParameters, callbackReturnValue: type.callbackReturnValue, unsupportedFacts: type.unsupportedFacts, semanticAttributes: type.semanticAttributes)
    }
}
