import Foundation
import UltraGTKGeneratorCore

private enum CLIExitCode {
    static let usage = 1
    static let semantic = 2
    static let drift = 3
}

private struct GIRArgument {
    let id: LogicalInputID
    let path: URL
}

private struct AnalyzeArguments {
    let selection: URL
    let overrides: URL
    let gir: [GIRArgument]
    let output: URL
}

private enum CLIError: Error, CustomStringConvertible {
    case usage(String)
    case input(String)
    case duplicateInput(String)
    var description: String {
        switch self {
        case .usage(let value), .input(let value), .duplicateInput(let value): return value
        }
    }
}

private func parseArguments(_ args: [String]) throws -> AnalyzeArguments {
    guard args.first == "analyze" else { throw CLIError.usage("usage: ultra-gtk-generator analyze --selection <path> --overrides <path> --gir <logical-id>=<path> --output <directory>") }
    var selection: URL?
    var overrides: URL?
    var gir: [GIRArgument] = []
    var output: URL?
    var index = 1
    while index < args.count {
        let flag = args[index]
        guard index + 1 < args.count else { throw CLIError.usage("missing value for \(flag)") }
        let value = args[index + 1]
        switch flag {
        case "--selection": selection = URL(fileURLWithPath: value)
        case "--overrides": overrides = URL(fileURLWithPath: value)
        case "--output": output = URL(fileURLWithPath: value)
        case "--gir":
            guard let equal = value.firstIndex(of: "=") else { throw CLIError.usage("--gir requires <logical-id>=<physical-path>") }
            let rawID = String(value[..<equal])
            let rawPath = String(value[value.index(after: equal)...])
            guard !rawPath.isEmpty else { throw CLIError.usage("--gir physical path is empty for \(rawID)") }
            do { gir.append(GIRArgument(id: try LogicalInputID(rawID), path: URL(fileURLWithPath: rawPath))) }
            catch { throw CLIError.input(error.localizedDescription) }
        default: throw CLIError.usage("unknown option \(flag)")
        }
        index += 2
    }
    guard let selection, let overrides, let output, !gir.isEmpty else { throw CLIError.usage("selection, overrides, gir, and output are required") }
    let logicalIDs = gir.map { $0.id.value }
    guard Set(logicalIDs).count == logicalIDs.count else {
        let duplicate = Dictionary(grouping: logicalIDs, by: { $0 }).first { $0.value.count > 1 }?.key ?? "unknown"
        throw CLIError.duplicateInput("duplicate logical GIR input ID: \(duplicate)")
    }
    return AnalyzeArguments(selection: selection, overrides: overrides, gir: gir.sorted { $0.id < $1.id }, output: output)
}

private func readSelection(_ url: URL) throws -> SelectionSpec {
    do { return try JSONDecoder().decode(SelectionSpec.self, from: Data(contentsOf: url)) }
    catch { throw CLIError.input("invalid selection: \(error)") }
}

private func readOverrides(_ url: URL) throws -> OverrideSpec {
    do { return try JSONDecoder().decode(OverrideSpec.self, from: Data(contentsOf: url)) }
    catch { throw CLIError.input("invalid overrides: \(error)") }
}

private func identityValue(documents: [GIRDocument], selection: SelectionSpec, overrides: OverrideSpec, closure: ClosureResult) -> CanonicalValue {
    let inputs: [CanonicalValue] = documents.sorted { $0.identity.logicalID < $1.identity.logicalID }.map { document in
        .object(["logicalID": .string(document.identity.logicalID.value), "namespace": .string(document.identity.namespace),
                 "rawSHA256": .string(document.identity.rawSHA256), "version": .string(document.identity.version)])
    }
    let closureTypes = CanonicalValue.array(closure.types.sorted { $0.subjectID < $1.subjectID }.map { $0.canonicalValue }).encodedData()
    return .object([
        "foundation": .string(GeneratorIdentity.foundation),
        "generatorSchemaVersion": .integer(Int64(GeneratorIdentity.generatorSchemaVersion)),
        "selectionSchemaVersion": .integer(Int64(GeneratorIdentity.selectionSchemaVersion)),
        "selectionIdentity": .string(ProjectSHA256.hash(selection.canonicalBytes())),
        "overrideSchemaVersion": .integer(Int64(GeneratorIdentity.overrideSchemaVersion)),
        "overrideIdentity": .string(ProjectSHA256.hash(overrides.canonicalBytes())),
        "inputs": .array(inputs),
        "selectedClosureIdentity": .string(ProjectSHA256.hash(closureTypes))
    ])
}

private func nativeIRValue(selection: SelectionSpec, closure: ClosureResult) -> CanonicalValue {
    let roots: [CanonicalValue] = selection.roots.map { root in
        .object(["members": .array(root.members.map { .object(["kind": .string($0.kind.rawValue), "name": .string($0.name)]) }),
                 "typeName": .string(root.typeName), "typeOnly": .bool(root.typeOnly)])
    }
    return .object([
        "foundation": .string(GeneratorIdentity.foundation),
        "schemaVersion": .integer(Int64(GeneratorIdentity.generatorSchemaVersion)),
        "roots": .array(roots),
        "types": .array(closure.types.sorted { $0.subjectID < $1.subjectID }.map { $0.canonicalValue }),
        "appliedOverrides": .array(closure.appliedOverrides.sorted { $0.ruleID < $1.ruleID }.map { $0.canonicalValue })
    ])
}

private func diagnosticsValue(_ closure: ClosureResult) -> CanonicalValue {
    .object([
        "diagnostics": .array(closure.diagnostics.map { $0.canonicalValue }),
        "appliedOverrides": .array(closure.appliedOverrides.sorted { $0.ruleID < $1.ruleID }.map { $0.canonicalValue }),
        "schemaVersion": .integer(Int64(GeneratorIdentity.generatorSchemaVersion))
    ])
}

private func writeOutputs(output: URL, documents: [GIRDocument], selection: SelectionSpec, overrides: OverrideSpec, closure: ClosureResult) throws {
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    let identity = identityValue(documents: documents, selection: selection, overrides: overrides, closure: closure).encodedData()
    let nativeIR = nativeIRValue(selection: selection, closure: closure).encodedData()
    let diagnostics = diagnosticsValue(closure).encodedData()
    try nativeIR.write(to: output.appendingPathComponent("native-ir.json"), options: .atomic)
    try identity.write(to: output.appendingPathComponent("identity.json"), options: .atomic)
    try diagnostics.write(to: output.appendingPathComponent("diagnostics.json"), options: .atomic)
}

private func analyze(_ arguments: AnalyzeArguments) throws -> Int32 {
    let selection = try readSelection(arguments.selection)
    let overrides = try readOverrides(arguments.overrides)
    let parser = GIRParser()
    var documents: [GIRDocument] = []
    for input in arguments.gir {
        do {
            documents.append(try parser.parse(data: Data(contentsOf: input.path), logicalID: input.id, physicalURL: input.path))
        } catch {
            throw CLIError.input("GIR input \(input.id.value) could not be parsed: \(error)")
        }
    }
    let closure = SelectedClosureResolver(table: ResolutionTable(documents: documents)).discover(selection: selection, overrides: overrides)
    try writeOutputs(output: arguments.output, documents: documents, selection: selection, overrides: overrides, closure: closure)
    return closure.hasErrors ? Int32(CLIExitCode.semantic) : 0
}

private struct M2Arguments {
    let configuration: URL
    let generatorRoot: URL
    let gir: [GIRArgument]
    let output: URL?
    let frozen: URL?
    let bindings: URL?
}

private func parseM2Arguments(_ args: [String], command: String) throws -> M2Arguments {
    var configuration: URL?
    var generatorRoot: URL?
    var gir: [GIRArgument] = []
    var output: URL?
    var frozen: URL?
    var bindings: URL?
    var index = 1
    while index < args.count {
        guard index + 1 < args.count else { throw CLIError.usage("missing value for \(args[index])") }
        let flag = args[index]
        let value = args[index + 1]
        switch flag {
        case "--configuration": configuration = URL(fileURLWithPath: value)
        case "--generator-root": generatorRoot = URL(fileURLWithPath: value)
        case "--output": output = URL(fileURLWithPath: value)
        case "--frozen": frozen = URL(fileURLWithPath: value)
        case "--bindings": bindings = URL(fileURLWithPath: value)
        case "--gir":
            guard let equal = value.firstIndex(of: "=") else { throw CLIError.usage("--gir requires <logical-id>=<physical-path>") }
            let rawID = String(value[..<equal])
            let rawPath = String(value[value.index(after: equal)...])
            guard !rawPath.isEmpty else { throw CLIError.usage("--gir physical path is empty for \(rawID)") }
            gir.append(GIRArgument(id: try LogicalInputID(rawID), path: URL(fileURLWithPath: rawPath)))
        default: throw CLIError.usage("unknown option \(flag)")
        }
        index += 2
    }
    guard let configuration, let generatorRoot, !gir.isEmpty else { throw CLIError.usage("configuration, generator-root, and gir are required") }
    guard Set(gir.map { $0.id.value }).count == gir.count else { throw CLIError.duplicateInput("duplicate logical GIR input") }
    switch command {
    case "m2-freeze":
        guard output != nil, frozen == nil, bindings == nil else { throw CLIError.usage("m2-freeze requires output and does not accept frozen or bindings") }
    case "m2-bindings":
        guard output != nil, frozen != nil, bindings == nil else { throw CLIError.usage("m2-bindings requires output and frozen and does not accept bindings") }
    case "m2-bindings-verify":
        guard frozen != nil, output == nil, bindings != nil else { throw CLIError.usage("m2-bindings-verify requires frozen and bindings and does not accept output") }
    default:
        guard frozen != nil, output == nil, bindings == nil else { throw CLIError.usage("m2-verify requires frozen and does not accept output or bindings") }
    }
    return M2Arguments(configuration: configuration, generatorRoot: generatorRoot, gir: gir.sorted { $0.id < $1.id }, output: output, frozen: frozen, bindings: bindings)
}

private func m2InputURLs(_ arguments: M2Arguments) -> [String: URL] {
    Dictionary(uniqueKeysWithValues: arguments.gir.map { ($0.id.value, $0.path) })
}

private func m2Analysis(_ arguments: M2Arguments) throws -> M2ProductionAnalysis {
    let configuration = arguments.configuration
    return try M2ProductionAnalyzer.analyze(
        inputData: Data(contentsOf: configuration.appendingPathComponent("gir-inputs.json")),
        selectionData: Data(contentsOf: configuration.appendingPathComponent("selection.json")),
        overridesData: Data(contentsOf: configuration.appendingPathComponent("overrides.json")),
        ownershipData: Data(contentsOf: configuration.appendingPathComponent("constructor-ownership.json")),
        girFiles: m2InputURLs(arguments))
}

private func writeM2Bundle(_ bundle: M2FreezeBundle, to directory: URL) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for name in ["native-ir.json", "diagnostics.json", "closure-ledger.json", "provenance.json"] {
        guard let data = bundle.files[name] else { throw M2FreezeError.invalidConfiguration("missing canonical output \(name)") }
        try data.write(to: directory.appendingPathComponent(name), options: .atomic)
    }
}

private func m2Freeze(_ arguments: M2Arguments) throws -> Int32 {
    let analysis = try m2Analysis(arguments)
    try analysis.ledger.requireNoBlockers()
    let bundle = try M2Provenance.render(analysis: analysis, generatorRoot: arguments.generatorRoot)
    try writeM2Bundle(bundle, to: arguments.output!)
    return 0
}

private struct M2Drift: Error { let code: String }

private func validatedM2Bundle(_ arguments: M2Arguments) throws -> (manifest: M2ProvenanceManifest, expected: M2FreezeBundle) {
    let frozen = arguments.frozen!
    let manifestData = try Data(contentsOf: frozen.appendingPathComponent("provenance.json"))
    let manifest: M2ProvenanceManifest
    do { manifest = try JSONDecoder().decode(M2ProvenanceManifest.self, from: manifestData) }
    catch { throw M2Drift(code: "PROVENANCE_DRIFT") }
    guard try M2Provenance.generatorSourceIdentityMatches(manifest, root: arguments.generatorRoot) else {
        throw M2Drift(code: "GENERATOR_SOURCE_DRIFT")
    }
    let configuration = arguments.configuration
    let inputSpec: M2GIRInputSpec
    do {
        inputSpec = try JSONDecoder().decode(M2GIRInputSpec.self, from: Data(contentsOf: configuration.appendingPathComponent("gir-inputs.json")))
    } catch {
        throw M2Drift(code: "GIR_INPUT_DRIFT")
    }
    guard inputSpec.inputs == manifest.girInputs else {
        throw M2Drift(code: "GIR_INPUT_DRIFT")
    }
    for input in inputSpec.inputs {
        guard let url = m2InputURLs(arguments)[input.logicalID.value], try ProjectSHA256.hash(fileAt: url) == input.rawSHA256 else {
            throw M2Drift(code: "GIR_INPUT_DRIFT")
        }
    }
    let selectionData = try Data(contentsOf: configuration.appendingPathComponent("selection.json"))
    let selection: SelectionSpec
    do { selection = try JSONDecoder().decode(SelectionSpec.self, from: selectionData) } catch {
        throw M2Drift(code: "SELECTION_INPUT_DRIFT")
    }
    guard ProjectSHA256.hash(selection.canonicalBytes()) == manifest.selectionIdentity else {
        throw M2Drift(code: "SELECTION_INPUT_DRIFT")
    }
    let overrides: OverrideSpec
    do { overrides = try JSONDecoder().decode(OverrideSpec.self, from: Data(contentsOf: configuration.appendingPathComponent("overrides.json"))) } catch {
        throw M2Drift(code: "OVERRIDE_INPUT_DRIFT")
    }
    guard ProjectSHA256.hash(overrides.canonicalBytes()) == manifest.overrideIdentity else {
        throw M2Drift(code: "OVERRIDE_INPUT_DRIFT")
    }
    let ownership: M2ConstructorOwnershipMatrix
    do { ownership = try JSONDecoder().decode(M2ConstructorOwnershipMatrix.self, from: Data(contentsOf: configuration.appendingPathComponent("constructor-ownership.json"))) } catch {
        throw M2Drift(code: "OWNERSHIP_INPUT_DRIFT")
    }
    guard ProjectSHA256.hash(ownership.canonicalBytes()) == manifest.ownershipIdentity else {
        throw M2Drift(code: "OWNERSHIP_INPUT_DRIFT")
    }
    let analysis: M2ProductionAnalysis
    do { analysis = try m2Analysis(arguments) } catch {
        throw M2Drift(code: "SELECTION_INPUT_DRIFT")
    }
    let expected = try M2Provenance.render(analysis: analysis, generatorRoot: arguments.generatorRoot)
    for name in ["native-ir.json", "diagnostics.json", "closure-ledger.json"] {
        let actual = try Data(contentsOf: frozen.appendingPathComponent(name))
        if actual != expected.files[name]! {
            throw M2Drift(code: "GENERATED_OUTPUT_DRIFT")
        }
    }
    let actualManifest = try Data(contentsOf: frozen.appendingPathComponent("provenance.json"))
    guard actualManifest == expected.manifestData else {
        throw M2Drift(code: "PROVENANCE_DRIFT")
    }
    return (manifest, expected)
}

private func m2Verify(_ arguments: M2Arguments) throws -> Int32 {
    _ = try validatedM2Bundle(arguments)
    print("M2_VERIFY_PASS")
    return 0
}

private func ensureEmptyOutputDirectory(_ directory: URL) throws {
    let fm = FileManager.default
    if fm.fileExists(atPath: directory.path) {
        let entries = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: [])
        guard entries.isEmpty else { throw M2FreezeError.invalidConfiguration("binding output directory must be absent or empty") }
    } else {
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
    }
}

private func m2Bindings(_ arguments: M2Arguments) throws -> Int32 {
    let validated = try validatedM2Bundle(arguments)
    try ensureEmptyOutputDirectory(arguments.output!)
    for path in M2BindingEmitter.logicalPaths {
        guard let bytes = validated.expected.files[path] else { throw M2FreezeError.invalidConfiguration("missing binding output \(path)") }
        try bytes.write(to: arguments.output!.appendingPathComponent(path), options: .atomic)
    }
    print("M2_BINDINGS_PASS")
    return 0
}

private func m2BindingsVerify(_ arguments: M2Arguments) throws -> Int32 {
    let validated = try validatedM2Bundle(arguments)
    do { try M2BindingVerifier.verify(expected: validated.expected.files, directory: arguments.bindings!) }
    catch is M2BindingVerificationError { throw M2Drift(code: "BINDING_OUTPUT_DRIFT") }
    print("M2_BINDINGS_VERIFY_PASS")
    return 0
}

let commandArguments = Array(CommandLine.arguments.dropFirst())
if commandArguments.first == "m2-freeze" {
    do { exit(try m2Freeze(parseM2Arguments(commandArguments, command: "m2-freeze"))) }
    catch {
        FileHandle.standardError.write(Data(("error: \(error)\n").utf8))
        exit(Int32(CLIExitCode.semantic))
    }
} else if commandArguments.first == "m2-verify" {
    do { exit(try m2Verify(parseM2Arguments(commandArguments, command: "m2-verify"))) }
    catch {
        if let drift = error as? M2Drift { print(drift.code); exit(Int32(CLIExitCode.drift)) }
        FileHandle.standardError.write(Data(("error: \(error)\n").utf8))
        exit(Int32(CLIExitCode.drift))
    }
} else if commandArguments.first == "m2-bindings" {
    do { exit(try m2Bindings(parseM2Arguments(commandArguments, command: "m2-bindings"))) }
    catch {
        if let drift = error as? M2Drift { print(drift.code); exit(Int32(CLIExitCode.drift)) }
        FileHandle.standardError.write(Data(("error: \(error)\n").utf8)); exit(Int32(CLIExitCode.semantic))
    }
} else if commandArguments.first == "m2-bindings-verify" {
    do { exit(try m2BindingsVerify(parseM2Arguments(commandArguments, command: "m2-bindings-verify"))) }
    catch {
        if let drift = error as? M2Drift { print(drift.code); exit(Int32(CLIExitCode.drift)) }
        FileHandle.standardError.write(Data(("error: \(error)\n").utf8)); exit(Int32(CLIExitCode.drift))
    }
} else {
    do {
        let arguments = try parseArguments(commandArguments)
        exit(try analyze(arguments))
    } catch {
        FileHandle.standardError.write(Data(("error: \(error)\n").utf8))
        exit(Int32(CLIExitCode.usage))
    }
}
