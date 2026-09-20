import Foundation
import XCTest
@testable import UltraGTKGeneratorCore

final class M2ProvenanceTests: XCTestCase {
    private var packageRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private var scratchRoot: URL {
        URL(fileURLWithPath: ProcessInfo.processInfo.environment["M2_T03_TASK02_ROOT"] ?? "/tmp/uikitultra-m2-t03-task02-test")
            .appendingPathComponent("provenance-tests")
    }

    func testGeneratorSourceIdentityUsesLogicalSortedGenerationFilesOnly() throws {
        let fm = FileManager.default
        let left = scratchRoot.appendingPathComponent("left")
        let right = scratchRoot.appendingPathComponent("right")
        try fm.createDirectory(at: scratchRoot, withIntermediateDirectories: true)
        try fm.copyItem(at: packageRoot, to: left)
        try fm.copyItem(at: packageRoot, to: right)
        defer { try? fm.removeItem(at: scratchRoot) }
        let first = try M2Provenance.generatorSourceIdentity(root: left)
        let second = try M2Provenance.generatorSourceIdentity(root: right)
        XCTAssertEqual(first.identity, second.identity)
        XCTAssertEqual(first.files.map(\.logicalPath), first.files.map(\.logicalPath).sorted())
        XCTAssertFalse(first.files.contains { $0.logicalPath.contains("Tests") })
        XCTAssertFalse(first.files.contains { $0.logicalPath.contains("Configuration") })
        try Data("excluded README drift".utf8).write(to: right.appendingPathComponent("README.md"))
        try Data("excluded test drift".utf8).write(to: right.appendingPathComponent("Tests/GTKGeneratorCoreTests/GeneratorCoreTests.swift"))
        XCTAssertEqual(first.identity, try M2Provenance.generatorSourceIdentity(root: right).identity)
    }

    func testProvenanceCanonicalBytesAreInsertionOrderIndependentAndNonRecursive() {
        let files = [
            M2GeneratedFileRecord(logicalPath: "native-ir.json", rawSHA256: "a"),
            M2GeneratedFileRecord(logicalPath: "diagnostics.json", rawSHA256: "b"),
            M2GeneratedFileRecord(logicalPath: "closure-ledger.json", rawSHA256: "c")
        ]
        let sourceFiles = [
            M2SourceFileRecord(logicalPath: "Sources/GTKGeneratorCLI/main.swift", rawSHA256: "d"),
            M2SourceFileRecord(logicalPath: "Package.swift", rawSHA256: "e")
        ]
        let first = M2ProvenanceManifest(schemaVersion: 1, foundation: "foundation", generatorSchemaVersion: 1, generatorSourceIdentity: "source", generatorSourceFiles: sourceFiles, girInputs: M2GIRInputSpec.expectedInputs, selectionSchemaVersion: 1, selectionIdentity: "selection", overrideSchemaVersion: 1, overrideIdentity: "override", ownershipSchemaVersion: 1, ownershipIdentity: "ownership", selectedClosureIdentity: "closure", diagnosticsIdentity: "diagnostics", closureLedgerIdentity: "ledger", generatedFiles: files, generatedTreeIdentity: "tree")
        let second = M2ProvenanceManifest(schemaVersion: 1, foundation: "foundation", generatorSchemaVersion: 1, generatorSourceIdentity: "source", generatorSourceFiles: sourceFiles.reversed(), girInputs: M2GIRInputSpec.expectedInputs.reversed(), selectionSchemaVersion: 1, selectionIdentity: "selection", overrideSchemaVersion: 1, overrideIdentity: "override", ownershipSchemaVersion: 1, ownershipIdentity: "ownership", selectedClosureIdentity: "closure", diagnosticsIdentity: "diagnostics", closureLedgerIdentity: "ledger", generatedFiles: files.reversed(), generatedTreeIdentity: "tree")
        XCTAssertEqual(first.canonicalBytes, second.canonicalBytes)
        XCTAssertEqual(first.generatedFiles.map(\.logicalPath), ["closure-ledger.json", "diagnostics.json", "native-ir.json"])
        XCTAssertFalse(first.canonicalBytes.contains(Data("provenance.json".utf8)))
        for forbidden in ["outputRoot", "generatorRoot", "timestamp", "hostname", "cwd", "timezone", "locale", "/tmp/"] {
            XCTAssertFalse(first.canonicalBytes.contains(Data(forbidden.utf8)), "forbidden canonical field: \(forbidden)")
        }
    }

    func testGeneratedTreeIdentityInputIsExactlyThreePreProvenanceFiles() {
        let paths = M2Provenance.generatedLogicalPaths
        XCTAssertEqual(paths, ["closure-ledger.json", "diagnostics.json", "native-ir.json"])
        XCTAssertFalse(paths.contains("provenance.json"))
    }

    func testSchemaOneManifestRemainsDecodableWithoutBindingFields() throws {
        let manifest = M2ProvenanceManifest(schemaVersion: 1, foundation: "foundation", generatorSchemaVersion: 1, generatorSourceIdentity: "source", generatorSourceFiles: [], girInputs: M2GIRInputSpec.expectedInputs, selectionSchemaVersion: 1, selectionIdentity: "selection", overrideSchemaVersion: 1, overrideIdentity: "override", ownershipSchemaVersion: 1, ownershipIdentity: "ownership", selectedClosureIdentity: "closure", diagnosticsIdentity: "diagnostics", closureLedgerIdentity: "ledger", generatedFiles: [], generatedTreeIdentity: "tree")
        let decoded = try JSONDecoder().decode(M2ProvenanceManifest.self, from: manifest.canonicalBytes)
        XCTAssertEqual(decoded.schemaVersion, 1)
        XCTAssertNil(decoded.bindingSchemaVersion)
        XCTAssertNil(decoded.bindingFiles)
        XCTAssertNil(decoded.bindingTreeIdentity)
    }

    func testSchemaOneManifestSourceDriftReachesSourceClassification() throws {
        let manifest = M2ProvenanceManifest(schemaVersion: 1, foundation: "foundation", generatorSchemaVersion: 1, generatorSourceIdentity: "old-source", generatorSourceFiles: [], girInputs: M2GIRInputSpec.expectedInputs, selectionSchemaVersion: 1, selectionIdentity: "selection", overrideSchemaVersion: 1, overrideIdentity: "override", ownershipSchemaVersion: 1, ownershipIdentity: "ownership", selectedClosureIdentity: "closure", diagnosticsIdentity: "diagnostics", closureLedgerIdentity: "ledger", generatedFiles: [], generatedTreeIdentity: "tree")
        let decoded = try JSONDecoder().decode(M2ProvenanceManifest.self, from: manifest.canonicalBytes)
        XCTAssertFalse(try M2Provenance.generatorSourceIdentityMatches(decoded, root: packageRoot))
    }

    func testSchemaTwoManifestCarriesBindingIdentity() throws {
        let bindings = [
            M2GeneratedFileRecord(logicalPath: "M2NativeTypes.swift", rawSHA256: "fixture-hash-C"),
            M2GeneratedFileRecord(logicalPath: "M2NativeCalls.swift", rawSHA256: "fixture-hash-A"),
            M2GeneratedFileRecord(logicalPath: "M2NativeHandles.swift", rawSHA256: "fixture-hash-B")
        ]
        let expectedPaths = M2BindingEmitter.logicalPaths.sorted()
        let expectedRecords = [
            M2GeneratedFileRecord(logicalPath: "M2NativeCalls.swift", rawSHA256: "fixture-hash-A"),
            M2GeneratedFileRecord(logicalPath: "M2NativeHandles.swift", rawSHA256: "fixture-hash-B"),
            M2GeneratedFileRecord(logicalPath: "M2NativeTypes.swift", rawSHA256: "fixture-hash-C")
        ]
        let makeManifest: ([M2GeneratedFileRecord]) -> M2ProvenanceManifest = { records in
            M2ProvenanceManifest(schemaVersion: 2, foundation: "foundation", generatorSchemaVersion: 1, generatorSourceIdentity: "source", generatorSourceFiles: [], girInputs: M2GIRInputSpec.expectedInputs, selectionSchemaVersion: 1, selectionIdentity: "selection", overrideSchemaVersion: 1, overrideIdentity: "override", ownershipSchemaVersion: 1, ownershipIdentity: "ownership", selectedClosureIdentity: "closure", diagnosticsIdentity: "diagnostics", closureLedgerIdentity: "ledger", generatedFiles: [], generatedTreeIdentity: "tree", bindingSchemaVersion: 1, bindingFiles: records, bindingTreeIdentity: "fixture-binding-tree")
        }
        let manifest = makeManifest(bindings)
        let decoded = try JSONDecoder().decode(M2ProvenanceManifest.self, from: manifest.canonicalBytes)
        XCTAssertEqual(decoded.schemaVersion, 2)
        XCTAssertEqual(decoded.bindingSchemaVersion, 1)
        let decodedBindings = try XCTUnwrap(decoded.bindingFiles)
        XCTAssertEqual(decodedBindings.count, 3)
        XCTAssertEqual(decodedBindings.map(\.logicalPath), expectedPaths)
        XCTAssertEqual(decodedBindings, expectedRecords)
        XCTAssertEqual(decoded.bindingTreeIdentity, "fixture-binding-tree")

        let reordered = makeManifest([bindings[1], bindings[2], bindings[0]])
        XCTAssertEqual(manifest.canonicalBytes, reordered.canonicalBytes)
    }
}
