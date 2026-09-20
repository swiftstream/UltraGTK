import Foundation

public struct M2SourceFileRecord: Codable, Hashable, Sendable {
    public let logicalPath: String
    public let rawSHA256: String
    public var canonicalValue: CanonicalValue { .object(["logicalPath": .string(logicalPath), "rawSHA256": .string(rawSHA256)]) }
}

public struct M2GeneratorSourceIdentity: Codable, Sendable {
    public let files: [M2SourceFileRecord]
    public let identity: String
    public var canonicalBytes: Data { CanonicalValue.object(["files": .array(files.map(\.canonicalValue))]).encodedData() }
}

public struct M2GeneratedFileRecord: Codable, Hashable, Sendable {
    public let logicalPath: String
    public let rawSHA256: String
    public var canonicalValue: CanonicalValue { .object(["logicalPath": .string(logicalPath), "rawSHA256": .string(rawSHA256)]) }
}

public struct M2ProvenanceManifest: Codable, Sendable {
    public let schemaVersion: Int
    public let foundation: String
    public let generatorSchemaVersion: Int
    public let generatorSourceIdentity: String
    public let generatorSourceFiles: [M2SourceFileRecord]
    public let girInputs: [M2GIRInput]
    public let selectionSchemaVersion: Int
    public let selectionIdentity: String
    public let overrideSchemaVersion: Int
    public let overrideIdentity: String
    public let ownershipSchemaVersion: Int
    public let ownershipIdentity: String
    public let selectedClosureIdentity: String
    public let diagnosticsIdentity: String
    public let closureLedgerIdentity: String
    public let generatedFiles: [M2GeneratedFileRecord]
    public let generatedTreeIdentity: String
    public let bindingSchemaVersion: Int?
    public let bindingFiles: [M2GeneratedFileRecord]?
    public let bindingTreeIdentity: String?

    public var canonicalBytes: Data {
        var values: [String: CanonicalValue] = [
            "closureLedgerIdentity": .string(closureLedgerIdentity),
            "diagnosticsIdentity": .string(diagnosticsIdentity),
            "foundation": .string(foundation),
            "generatedFiles": .array(generatedFiles.map(\.canonicalValue)),
            "generatedTreeIdentity": .string(generatedTreeIdentity),
            "generatorSchemaVersion": .integer(Int64(generatorSchemaVersion)),
            "generatorSourceFiles": .array(generatorSourceFiles.map(\.canonicalValue)),
            "generatorSourceIdentity": .string(generatorSourceIdentity),
            "girInputs": .array(girInputs.map(\.canonicalValue)),
            "overrideIdentity": .string(overrideIdentity),
            "overrideSchemaVersion": .integer(Int64(overrideSchemaVersion)),
            "ownershipIdentity": .string(ownershipIdentity),
            "ownershipSchemaVersion": .integer(Int64(ownershipSchemaVersion)),
            "schemaVersion": .integer(Int64(schemaVersion)),
            "selectedClosureIdentity": .string(selectedClosureIdentity),
            "selectionIdentity": .string(selectionIdentity),
            "selectionSchemaVersion": .integer(Int64(selectionSchemaVersion))
        ]
        if let bindingSchemaVersion {
            values["bindingSchemaVersion"] = .integer(Int64(bindingSchemaVersion))
            values["bindingFiles"] = .array((bindingFiles ?? []).sorted { $0.logicalPath < $1.logicalPath }.map(\.canonicalValue))
            values["bindingTreeIdentity"] = .string(bindingTreeIdentity ?? "")
        }
        return CanonicalValue.object(values).encodedData()
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, foundation, generatorSchemaVersion, generatorSourceIdentity, generatorSourceFiles, girInputs
        case selectionSchemaVersion, selectionIdentity, overrideSchemaVersion, overrideIdentity
        case ownershipSchemaVersion, ownershipIdentity, selectedClosureIdentity, diagnosticsIdentity, closureLedgerIdentity
        case generatedFiles, generatedTreeIdentity, bindingSchemaVersion, bindingFiles, bindingTreeIdentity
    }

    public init(schemaVersion: Int, foundation: String, generatorSchemaVersion: Int, generatorSourceIdentity: String, generatorSourceFiles: [M2SourceFileRecord], girInputs: [M2GIRInput], selectionSchemaVersion: Int, selectionIdentity: String, overrideSchemaVersion: Int, overrideIdentity: String, ownershipSchemaVersion: Int, ownershipIdentity: String, selectedClosureIdentity: String, diagnosticsIdentity: String, closureLedgerIdentity: String, generatedFiles: [M2GeneratedFileRecord], generatedTreeIdentity: String, bindingSchemaVersion: Int? = nil, bindingFiles: [M2GeneratedFileRecord]? = nil, bindingTreeIdentity: String? = nil) {
        self.schemaVersion = schemaVersion
        self.foundation = foundation
        self.generatorSchemaVersion = generatorSchemaVersion
        self.generatorSourceIdentity = generatorSourceIdentity
        self.generatorSourceFiles = generatorSourceFiles.sorted { $0.logicalPath < $1.logicalPath }
        self.girInputs = girInputs.sorted { $0.logicalID < $1.logicalID }
        self.selectionSchemaVersion = selectionSchemaVersion
        self.selectionIdentity = selectionIdentity
        self.overrideSchemaVersion = overrideSchemaVersion
        self.overrideIdentity = overrideIdentity
        self.ownershipSchemaVersion = ownershipSchemaVersion
        self.ownershipIdentity = ownershipIdentity
        self.selectedClosureIdentity = selectedClosureIdentity
        self.diagnosticsIdentity = diagnosticsIdentity
        self.closureLedgerIdentity = closureLedgerIdentity
        self.generatedFiles = generatedFiles.sorted { $0.logicalPath < $1.logicalPath }
        self.generatedTreeIdentity = generatedTreeIdentity
        self.bindingSchemaVersion = bindingSchemaVersion
        self.bindingFiles = bindingFiles?.sorted { $0.logicalPath < $1.logicalPath }
        self.bindingTreeIdentity = bindingTreeIdentity
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            schemaVersion: try c.decode(Int.self, forKey: .schemaVersion), foundation: try c.decode(String.self, forKey: .foundation),
            generatorSchemaVersion: try c.decode(Int.self, forKey: .generatorSchemaVersion), generatorSourceIdentity: try c.decode(String.self, forKey: .generatorSourceIdentity),
            generatorSourceFiles: try c.decode([M2SourceFileRecord].self, forKey: .generatorSourceFiles), girInputs: try c.decode([M2GIRInput].self, forKey: .girInputs),
            selectionSchemaVersion: try c.decode(Int.self, forKey: .selectionSchemaVersion), selectionIdentity: try c.decode(String.self, forKey: .selectionIdentity),
            overrideSchemaVersion: try c.decode(Int.self, forKey: .overrideSchemaVersion), overrideIdentity: try c.decode(String.self, forKey: .overrideIdentity),
            ownershipSchemaVersion: try c.decode(Int.self, forKey: .ownershipSchemaVersion), ownershipIdentity: try c.decode(String.self, forKey: .ownershipIdentity),
            selectedClosureIdentity: try c.decode(String.self, forKey: .selectedClosureIdentity), diagnosticsIdentity: try c.decode(String.self, forKey: .diagnosticsIdentity),
            closureLedgerIdentity: try c.decode(String.self, forKey: .closureLedgerIdentity), generatedFiles: try c.decode([M2GeneratedFileRecord].self, forKey: .generatedFiles),
            generatedTreeIdentity: try c.decode(String.self, forKey: .generatedTreeIdentity), bindingSchemaVersion: try c.decodeIfPresent(Int.self, forKey: .bindingSchemaVersion),
            bindingFiles: try c.decodeIfPresent([M2GeneratedFileRecord].self, forKey: .bindingFiles), bindingTreeIdentity: try c.decodeIfPresent(String.self, forKey: .bindingTreeIdentity))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion); try c.encode(foundation, forKey: .foundation)
        try c.encode(generatorSchemaVersion, forKey: .generatorSchemaVersion); try c.encode(generatorSourceIdentity, forKey: .generatorSourceIdentity)
        try c.encode(generatorSourceFiles, forKey: .generatorSourceFiles); try c.encode(girInputs, forKey: .girInputs)
        try c.encode(selectionSchemaVersion, forKey: .selectionSchemaVersion); try c.encode(selectionIdentity, forKey: .selectionIdentity)
        try c.encode(overrideSchemaVersion, forKey: .overrideSchemaVersion); try c.encode(overrideIdentity, forKey: .overrideIdentity)
        try c.encode(ownershipSchemaVersion, forKey: .ownershipSchemaVersion); try c.encode(ownershipIdentity, forKey: .ownershipIdentity)
        try c.encode(selectedClosureIdentity, forKey: .selectedClosureIdentity); try c.encode(diagnosticsIdentity, forKey: .diagnosticsIdentity)
        try c.encode(closureLedgerIdentity, forKey: .closureLedgerIdentity); try c.encode(generatedFiles, forKey: .generatedFiles)
        try c.encode(generatedTreeIdentity, forKey: .generatedTreeIdentity)
        try c.encodeIfPresent(bindingSchemaVersion, forKey: .bindingSchemaVersion); try c.encodeIfPresent(bindingFiles, forKey: .bindingFiles); try c.encodeIfPresent(bindingTreeIdentity, forKey: .bindingTreeIdentity)
    }
}

public struct M2FreezeBundle: Sendable {
    public let files: [String: Data]
    public let manifest: M2ProvenanceManifest
    public let manifestData: Data
}

public enum M2Provenance {
    public static let sourceRelativePaths = ["Package.swift"]
    public static let generatedLogicalPaths = ["closure-ledger.json", "diagnostics.json", "native-ir.json"]
    public static let bindingLogicalPaths = M2BindingEmitter.logicalPaths

    public static func generatorSourceIdentity(root: URL) throws -> M2GeneratorSourceIdentity {
        var logicalPaths = sourceRelativePaths
        for directory in ["Sources/GTKGeneratorCore", "Sources/GTKGeneratorCLI"] {
            let url = root.appendingPathComponent(directory)
            let names = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])
            logicalPaths += names.filter { $0.pathExtension == "swift" }.map { "\(directory)/\($0.lastPathComponent)" }
        }
        let records = try logicalPaths.sorted().map { logicalPath -> M2SourceFileRecord in
            let url = root.appendingPathComponent(logicalPath)
            guard FileManager.default.fileExists(atPath: url.path) else { throw M2FreezeError.invalidConfiguration("missing generator source file \(logicalPath)") }
            return M2SourceFileRecord(logicalPath: logicalPath, rawSHA256: try ProjectSHA256.hash(fileAt: url))
        }
        let canonical = CanonicalValue.object(["files": .array(records.map(\.canonicalValue))]).encodedData()
        return M2GeneratorSourceIdentity(files: records, identity: ProjectSHA256.hash(canonical))
    }

    public static func generatorSourceIdentityMatches(_ manifest: M2ProvenanceManifest, root: URL) throws -> Bool {
        try generatorSourceIdentity(root: root).identity == manifest.generatorSourceIdentity
    }

    public static func render(analysis: M2ProductionAnalysis, generatorRoot: URL) throws -> M2FreezeBundle {
        let source = try generatorSourceIdentity(root: generatorRoot)
        let nativeIR = nativeIRBytes(selection: analysis.selection, closure: analysis.closure)
        let diagnostics = diagnosticsBytes(closure: analysis.closure)
        let ledger = analysis.ledger.canonicalBytes()
        let generatedRecords = [
            M2GeneratedFileRecord(logicalPath: "native-ir.json", rawSHA256: ProjectSHA256.hash(nativeIR)),
            M2GeneratedFileRecord(logicalPath: "diagnostics.json", rawSHA256: ProjectSHA256.hash(diagnostics)),
            M2GeneratedFileRecord(logicalPath: "closure-ledger.json", rawSHA256: ProjectSHA256.hash(ledger))
        ].sorted { $0.logicalPath < $1.logicalPath }
        let treeBytes = CanonicalValue.object(["files": .array(generatedRecords.map(\.canonicalValue))]).encodedData()
        let selectionIdentity = ProjectSHA256.hash(analysis.selection.canonicalBytes())
        let overrideIdentity = ProjectSHA256.hash(analysis.overrides.canonicalBytes())
        let ownershipIdentity = ProjectSHA256.hash(analysis.ownership.canonicalBytes())
        let closureBytes = CanonicalValue.array(analysis.closure.types.sorted { $0.subjectID < $1.subjectID }.map(\.canonicalValue)).encodedData()
        let diagnosticsIdentity = ProjectSHA256.hash(diagnostics)
        let bindings = try M2BindingEmitter.render(analysis: analysis, generatorSourceIdentity: source.identity)
        let manifest = M2ProvenanceManifest(
            schemaVersion: 2, foundation: GeneratorIdentity.foundation, generatorSchemaVersion: GeneratorIdentity.generatorSchemaVersion,
            generatorSourceIdentity: source.identity, generatorSourceFiles: source.files, girInputs: analysis.inputSpec.inputs,
            selectionSchemaVersion: GeneratorIdentity.selectionSchemaVersion, selectionIdentity: selectionIdentity,
            overrideSchemaVersion: GeneratorIdentity.overrideSchemaVersion, overrideIdentity: overrideIdentity,
            ownershipSchemaVersion: analysis.ownership.schemaVersion, ownershipIdentity: ownershipIdentity,
            selectedClosureIdentity: ProjectSHA256.hash(closureBytes), diagnosticsIdentity: diagnosticsIdentity,
            closureLedgerIdentity: ProjectSHA256.hash(ledger), generatedFiles: generatedRecords,
            generatedTreeIdentity: ProjectSHA256.hash(treeBytes), bindingSchemaVersion: 1, bindingFiles: bindings.records, bindingTreeIdentity: bindings.treeIdentity)
        var files = ["native-ir.json": nativeIR, "diagnostics.json": diagnostics, "closure-ledger.json": ledger, "provenance.json": manifest.canonicalBytes]
        files.merge(bindings.files) { current, _ in current }
        return M2FreezeBundle(files: files, manifest: manifest, manifestData: manifest.canonicalBytes)
    }

    public static func nativeIRBytes(selection: SelectionSpec, closure: ClosureResult) -> Data {
        let roots: [CanonicalValue] = selection.roots.map { root in
            .object(["members": .array(root.members.map { .object(["kind": .string($0.kind.rawValue), "name": .string($0.name)]) }), "typeName": .string(root.typeName), "typeOnly": .bool(root.typeOnly)])
        }
        return CanonicalValue.object([
            "appliedOverrides": .array(closure.appliedOverrides.sorted { $0.ruleID < $1.ruleID }.map(\.canonicalValue)),
            "foundation": .string(GeneratorIdentity.foundation), "roots": .array(roots),
            "schemaVersion": .integer(Int64(GeneratorIdentity.generatorSchemaVersion)),
            "types": .array(closure.types.sorted { $0.subjectID < $1.subjectID }.map(\.canonicalValue))
        ]).encodedData()
    }

    public static func diagnosticsBytes(closure: ClosureResult) -> Data {
        CanonicalValue.object([
            "appliedOverrides": .array(closure.appliedOverrides.sorted { $0.ruleID < $1.ruleID }.map(\.canonicalValue)),
            "diagnostics": .array(closure.diagnostics.sorted { lexicographicallyPrecedes([$0.severity.rawValue, $0.code, $0.subjectID, $0.detail], [$1.severity.rawValue, $1.code, $1.subjectID, $1.detail]) }.map(\.canonicalValue)),
            "hardErrorCount": .integer(Int64(closure.diagnostics.filter { $0.severity == .error }.count)),
            "schemaVersion": .integer(Int64(GeneratorIdentity.generatorSchemaVersion))
        ]).encodedData()
    }
}

private func lexicographicallyPrecedes(_ lhs: [String], _ rhs: [String]) -> Bool {
    for (left, right) in zip(lhs, rhs) { if left != right { return left < right } }
    return lhs.count < rhs.count
}
