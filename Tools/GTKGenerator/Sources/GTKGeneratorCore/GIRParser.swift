import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

private final class XMLNode {
    let name: String
    let attributes: [String: String]
    var children: [XMLNode] = []
    init(name: String, attributes: [String: String]) { self.name = name; self.attributes = attributes }
    func children(named name: String) -> [XMLNode] { children.filter { $0.name == name } }
    func first(named name: String) -> XMLNode? { children.first { $0.name == name } }
}

private final class XMLTreeBuilder: NSObject, XMLParserDelegate {
    var root: XMLNode?
    private var stack: [XMLNode] = []
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let localName = elementName.split(separator: ":", maxSplits: 1).last.map(String.init) ?? elementName
        let node = XMLNode(name: localName, attributes: attributeDict)
        if let parent = stack.last { parent.children.append(node) } else { root = node }
        stack.append(node)
    }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) { _ = stack.popLast() }
}

private struct SemanticAudit {
    let attributes: [String: String]
    let unsupportedFacts: [String]
}

public struct GIRParser {
    public init() {}

    public func parse(data: Data, logicalID: LogicalInputID, physicalURL: URL) throws -> GIRDocument {
        let delegate = XMLTreeBuilder()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse(), let root = delegate.root else { throw GeneratorError.malformedXML(parser.parserError?.localizedDescription ?? "unknown XML parser error") }
        guard let namespace = root.first(named: "namespace"), let parsedName = namespace.attributes["name"], !parsedName.isEmpty else { throw GeneratorError.malformedXML("missing namespace name") }
        let namespaceName = parsedName
        let version = namespace.attributes["version"] ?? logicalID.version
        var includes: [LogicalInputID] = []
        for include in root.children(named: "include") + namespace.children(named: "include") {
            if let name = include.attributes["name"], let version = include.attributes["version"] ?? include.attributes["ver"] {
                includes.append(LogicalInputID(namespace: name, version: version))
            }
        }
        let types = try namespace.children.compactMap { try parseType($0, namespace: namespaceName) }
        let functions = namespace.children.filter { $0.name == "function" }.compactMap { node -> NativeMember? in
            guard let name = node.attributes["name"] else { return nil }
            let parsed = parseMember(node, namespace: namespaceName, owner: "namespace")
            return parsed.map { NativeMember(name: $0.name, kind: .function, cIdentifier: $0.cIdentifier, parameters: $0.parameters, returnValue: $0.returnValue, introspectable: $0.introspectable, unsupportedFacts: $0.unsupportedFacts, subjectID: "\(namespaceName).function:\(name)", semanticAttributes: $0.semanticAttributes) }
        }
        let identity = GIRInputIdentity(logicalID: logicalID, namespace: namespaceName, version: version, rawSHA256: ProjectSHA256.hash(data))
        return GIRDocument(identity: identity, physicalURL: physicalURL, includes: Array(Set(includes)).sorted(), types: types.sorted { $0.subjectID < $1.subjectID }, functions: functions.sorted { $0.subjectID < $1.subjectID })
    }

    private func parseType(_ node: XMLNode, namespace: String) throws -> NativeType? {
        let kind: NativeTypeKind
        switch node.name {
        case "class": kind = .class
        case "interface": kind = .interface
        case "enumeration": kind = .enumeration
        case "bitfield": kind = .bitfield
        case "callback": kind = .callback
        case "record", "union": kind = .other
        default: return nil
        }
        guard let name = node.attributes["name"], !name.isEmpty else { return nil }
        let audit = audit(node, attributes: Self.typeAttributes, children: Self.typeChildren)
        let parent = node.attributes["parent"].map(typeReference)
        let interfaces = (node.children(named: "implements") + node.children(named: "prerequisite")).compactMap { $0.attributes["name"] }.map(typeReference)
        var unsupported = audit.unsupportedFacts
        let introspectable = boolean(node.attributes["introspectable"], attribute: "introspectable", defaultValue: true, facts: &unsupported)
        if !introspectable { unsupported.append("introspectable=0") }
        _ = boolean(node.attributes["abstract"], attribute: "abstract", defaultValue: false, facts: &unsupported)
        let abstract = node.attributes["abstract"] == "1"
        let members = node.children.compactMap { parseMember($0, namespace: namespace, owner: name) }
        let enumValues: [NativeEnumValue]
        if kind == .enumeration || kind == .bitfield {
            enumValues = try node.children.filter { $0.name == "member" }.map { try parseEnumValue($0, namespace: namespace, owner: name) }
        } else {
            enumValues = []
        }
        var callbackParameters: [NativeParameter] = []
        if let parametersNode = node.first(named: "parameters") { callbackParameters = parseParameters(parametersNode, unsupported: &unsupported) }
        let callbackReturnValue = node.first(named: "return-value").flatMap(parseReturn)
        return NativeType(namespace: namespace, name: name, kind: kind, cType: node.attributes["c:type"], cIdentifier: node.attributes["c:identifier"], parent: parent, interfaces: interfaces, abstract: abstract, constructible: NativeTypeKind.constructible(kind: kind, abstract: abstract), introspectable: introspectable, members: members, enumValues: enumValues, callbackParameters: callbackParameters, callbackReturnValue: callbackReturnValue, unsupportedFacts: Array(Set(unsupported)).sorted(), semanticAttributes: audit.attributes)
    }

    private func parseEnumValue(_ node: XMLNode, namespace: String, owner: String) throws -> NativeEnumValue {
        guard let name = node.attributes["name"], !name.isEmpty else {
            throw GeneratorError.malformedXML("enum/bitfield member is missing mandatory name in \(namespace).\(owner)")
        }
        guard let rawValue = node.attributes["value"] else {
            throw GeneratorError.malformedXML("enum/bitfield member \(namespace).\(owner).value:\(name) is missing mandatory value")
        }
        let audit = audit(node, attributes: Self.enumValueAttributes, children: Self.enumValueChildren)
        var unsupported = audit.unsupportedFacts
        let introspectable = boolean(node.attributes["introspectable"], attribute: "introspectable", defaultValue: true, facts: &unsupported)
        if !introspectable { unsupported.append("introspectable=0") }
        return NativeEnumValue(name: name, rawValue: rawValue, cIdentifier: node.attributes["c:identifier"], glibNick: node.attributes["glib:nick"], introspectable: introspectable, unsupportedFacts: unsupported, subjectID: "\(namespace).\(owner).value:\(name)", semanticAttributes: audit.attributes)
    }

    private func parseMember(_ node: XMLNode, namespace: String, owner: String) -> NativeMember? {
        let kind: NativeMemberKind
        switch node.name {
        case "constructor": kind = .constructor
        case "method": kind = .method
        case "function": kind = .function
        case "property": kind = .property
        case "signal": kind = .signal
        case "virtual-method": kind = .virtualMethod
        default: return nil
        }
        guard let name = node.attributes["name"] else { return nil }
        let audit = audit(node, attributes: Self.memberAttributes, children: Self.memberChildren)
        var unsupported = audit.unsupportedFacts
        let introspectable = boolean(node.attributes["introspectable"], attribute: "introspectable", defaultValue: true, facts: &unsupported)
        if !introspectable { unsupported.append("introspectable=0") }
        let parameters = node.first(named: "parameters").map { parseParameters($0, unsupported: &unsupported) } ?? []
        let returnValue: NativeReturnValue?
        if let returnNode = node.first(named: "return-value") {
            returnValue = parseReturn(returnNode)
            if returnValue == nil { unsupported.append("return-value-missing-type") }
        } else if node.name == "property", let typeNode = node.first(named: "type") {
            returnValue = NativeReturnValue(type: typeReference(typeNode, nullable: false))
        } else {
            returnValue = nil
        }
        let subjectID = "\(namespace).\(owner).\(kind.rawValue):\(name)"
        return NativeMember(name: name, kind: kind, cIdentifier: node.attributes["c:identifier"], parameters: parameters, returnValue: returnValue, introspectable: introspectable, unsupportedFacts: Array(Set(unsupported)).sorted(), subjectID: subjectID, semanticAttributes: audit.attributes)
    }

    private func parseParameters(_ node: XMLNode, unsupported: inout [String]) -> [NativeParameter] {
        for child in node.children where child.name != "parameter" && child.name != "instance-parameter" && !Self.ignoredMetadataChildren.contains(child.name) {
            unsupported.append("child:parameters/\(child.name)")
        }
        return node.children.filter { $0.name == "parameter" || $0.name == "instance-parameter" }.compactMap { parseParameter($0) }
    }

    private func parseParameters(_ node: XMLNode) -> [NativeParameter] {
        var ignored: [String] = []
        return parseParameters(node, unsupported: &ignored)
    }

    private func parseReturn(_ node: XMLNode) -> NativeReturnValue? {
        let audit = audit(node, attributes: Self.returnAttributes, children: Self.returnChildren)
        guard let typeNode = node.first(named: "type") ?? node.first(named: "array") else {
            return nil
        }
        var facts = audit.unsupportedFacts
        if typeNode.name == "array" { facts.append("array-shape") }
        let nullable = boolean(node.attributes["nullable"], attribute: "nullable", defaultValue: false, facts: &facts)
        let allowNoneValue = boolean(node.attributes["allow-none"], attribute: "allow-none", defaultValue: false, facts: &facts)
        _ = boolean(node.attributes["caller-allocates"], attribute: "caller-allocates", defaultValue: false, facts: &facts)
        let introspectable = boolean(node.attributes["introspectable"], attribute: "introspectable", defaultValue: true, facts: &facts)
        if !introspectable { facts.append("introspectable=0") }
        let ownership = transfer(node.attributes["transfer-ownership"], facts: &facts)
        let type = typeReference(typeNode, nullable: nullable || allowNoneValue)
        facts.append(contentsOf: type.unsupportedFacts)
        return NativeReturnValue(type: type, transfer: ownership, nullable: nullable, allowNone: allowNoneValue || nullable, unsupportedFacts: facts, semanticAttributes: audit.attributes)
    }

    private func parseParameter(_ node: XMLNode) -> NativeParameter? {
        guard let name = node.attributes["name"] else { return nil }
        let audit = audit(node, attributes: Self.parameterAttributes, children: Self.parameterChildren)
        var facts = audit.unsupportedFacts
        let direction = direction(node.attributes["direction"], facts: &facts)
        let ownership = transfer(node.attributes["transfer-ownership"], facts: &facts)
        let nullable = boolean(node.attributes["nullable"], attribute: "nullable", defaultValue: false, facts: &facts)
        let allowNoneValue = boolean(node.attributes["allow-none"], attribute: "allow-none", defaultValue: false, facts: &facts)
        let allowNone = allowNoneValue || nullable
        let closureIndex = nonNegativeInteger(node.attributes["closure"], attribute: "closure", facts: &facts)
        let destroyIndex = nonNegativeInteger(node.attributes["destroy"], attribute: "destroy", facts: &facts)
        let scope = node.attributes["scope"]
        if let scope, !Self.scopes.contains(scope) { facts.append("invalid:scope=\(scope)") }
        let callerAllocates = boolean(node.attributes["caller-allocates"], attribute: "caller-allocates", defaultValue: false, facts: &facts)
        let introspectable = boolean(node.attributes["introspectable"], attribute: "introspectable", defaultValue: true, facts: &facts)
        if !introspectable { facts.append("introspectable=0") }
        guard let typeNode = node.first(named: "type") ?? node.first(named: "array") else {
            facts.append("parameter-missing-type")
            return NativeParameter(name: name, type: TypeReference(name: "unknown"), direction: direction, transfer: ownership, nullable: nullable, allowNone: allowNone, callerAllocates: callerAllocates, closureIndex: closureIndex, destroyIndex: destroyIndex, scope: scope, unsupportedFacts: facts, semanticAttributes: audit.attributes)
        }
        if typeNode.name == "array" { facts.append("array-shape") }
        let type = typeReference(typeNode, nullable: nullable || allowNone)
        facts.append(contentsOf: type.unsupportedFacts)
        return NativeParameter(name: name, type: type, direction: direction, transfer: ownership, nullable: nullable, allowNone: allowNone, callerAllocates: callerAllocates, closureIndex: closureIndex, destroyIndex: destroyIndex, scope: scope, unsupportedFacts: facts, semanticAttributes: audit.attributes)
    }

    private func typeReference(_ node: XMLNode, nullable: Bool) -> TypeReference {
        let outerAudit = audit(node, attributes: Self.typeReferenceAttributes, children: Self.typeReferenceChildren)
        var facts = outerAudit.unsupportedFacts
        _ = boolean(node.attributes["introspectable"], attribute: "introspectable", defaultValue: true, facts: &facts)
        if node.name == "array" {
            let elementNode = node.first(named: "type")
            let element = elementNode?.attributes["name"] ?? "unknown"
            if let elementNode {
                _ = boolean(elementNode.attributes["introspectable"], attribute: "introspectable", defaultValue: true, facts: &facts)
            }
            return TypeReference(name: element, namespace: nil, nullable: nullable, unsupportedShape: "array", cType: node.attributes["c:type"] ?? elementNode?.attributes["c:type"], unsupportedFacts: facts, semanticAttributes: outerAudit.attributes)
        }
        let raw = node.attributes["name"] ?? "unknown"
        let parts = raw.split(separator: ".", maxSplits: 1).map(String.init)
        return TypeReference(name: parts.count == 2 ? parts[1] : raw, namespace: parts.count == 2 ? parts[0] : nil, nullable: nullable, cType: node.attributes["c:type"], unsupportedFacts: facts, semanticAttributes: outerAudit.attributes)
    }

    private func typeReference(_ raw: String) -> TypeReference {
        let parts = raw.split(separator: ".", maxSplits: 1).map(String.init)
        return TypeReference(name: parts.count == 2 ? parts[1] : raw, namespace: parts.count == 2 ? parts[0] : nil)
    }

    private func direction(_ raw: String?, facts: inout [String]) -> ParameterDirection {
        guard let raw else { return .in }
        guard let value = ParameterDirection(rawValue: raw) else {
            facts.append("invalid:direction=\(raw)")
            return .in
        }
        return value
    }

    private func transfer(_ raw: String?, facts: inout [String]) -> TransferOwnership {
        guard let raw else { return .unspecified }
        guard let value = TransferOwnership(rawValue: raw), value != .unspecified else {
            facts.append("invalid:transfer-ownership=\(raw)")
            return .unspecified
        }
        return value
    }

    private func boolean(_ raw: String?, attribute: String, defaultValue: Bool, facts: inout [String]) -> Bool {
        guard let raw else { return defaultValue }
        switch raw {
        case "0": return false
        case "1": return true
        default:
            facts.append("invalid:\(attribute)=\(raw)")
            return defaultValue
        }
    }

    private func nonNegativeInteger(_ raw: String?, attribute: String, facts: inout [String]) -> Int? {
        guard let raw else { return nil }
        guard let value = Int(raw), value >= 0 else {
            facts.append("invalid:\(attribute)=\(raw)")
            return nil
        }
        return value
    }

    private func audit(_ node: XMLNode, attributes: Set<String>, children: Set<String>) -> SemanticAudit {
        var represented: [String: String] = [:]
        var unsupported: [String] = []
        for key in node.attributes.keys.sorted() {
            guard let value = node.attributes[key] else { continue }
            if attributes.contains(key) { represented[key] = value }
            else if !Self.isIgnorableMetadata(key) { unsupported.append("attribute:\(key)=\(value)") }
        }
        for child in node.children where !children.contains(child.name) && !Self.ignoredMetadataChildren.contains(child.name) {
            unsupported.append("child:\(child.name)")
        }
        return SemanticAudit(attributes: represented, unsupportedFacts: unsupported.sorted())
    }

    private static func isIgnorableMetadata(_ key: String) -> Bool {
        key == "xmlns" || key.hasPrefix("xmlns:") || ignoredMetadataAttributes.contains(key)
    }

    private static let ignoredMetadataAttributes: Set<String> = ["xml:space", "filename", "file", "line", "column", "start-line", "start-column", "end-line", "end-column"]
    private static let ignoredMetadataChildren: Set<String> = ["doc", "doc-deprecated", "source-position"]
    private static let scopes: Set<String> = ["call", "async", "notified", "forever"]
    private static let typeAttributes: Set<String> = [
        "name", "c:type", "c:identifier", "c:symbol-prefix", "parent", "abstract", "introspectable", "version", "since", "deprecated", "deprecated-version", "unavailable",
        "glib:type-name", "glib:get-type", "glib:type-struct", "glib:fundamental", "glib:ref-func", "glib:unref-func", "glib:ref-sink-func", "glib:class-struct", "glib:interface", "glib:boxed", "glib:element-type", "glib:foreign", "glib:has-copy-function", "glib:has-release-function", "glib:shared-library", "error-domain"
    ]
    private static let typeChildren: Set<String> = ["method", "constructor", "function", "property", "signal", "virtual-method", "implements", "prerequisite", "parameters", "return-value", "member", "field", "constant", "doc", "doc-deprecated", "source-position"]
    private static let enumValueAttributes: Set<String> = ["name", "value", "c:identifier", "glib:nick", "glib:name", "introspectable", "version", "since", "deprecated", "deprecated-version", "unavailable", "shadowed-by", "moved-to"]
    private static let enumValueChildren: Set<String> = ["doc", "doc-deprecated", "source-position"]
    private static let memberAttributes: Set<String> = [
        "name", "c:identifier", "introspectable", "version", "since", "deprecated", "deprecated-version", "unavailable", "shadowed-by", "moved-to", "throws", "action", "when", "invoker", "glib:finish-func", "glib:sync-func", "glib:async-func", "glib:set-property", "glib:get-property", "glib:signal-name"
    ]
    private static let memberChildren: Set<String> = ["parameters", "return-value", "type", "doc", "doc-deprecated", "source-position"]
    private static let parameterAttributes: Set<String> = [
        "name", "direction", "transfer-ownership", "nullable", "allow-none", "caller-allocates", "closure", "destroy", "scope", "introspectable", "optional", "skip", "zero-terminated", "length", "fixed-size", "instance-parameter", "element-type", "may-be-null"
    ]
    private static let parameterChildren: Set<String> = ["type", "array", "varargs", "doc", "doc-deprecated", "source-position"]
    private static let returnAttributes: Set<String> = ["transfer-ownership", "nullable", "allow-none", "introspectable", "caller-allocates", "skip", "zero-terminated", "length", "fixed-size", "optional"]
    private static let returnChildren: Set<String> = ["type", "array", "doc", "doc-deprecated", "source-position"]
    private static let typeReferenceAttributes: Set<String> = ["name", "c:type", "introspectable"]
    private static let typeReferenceChildren: Set<String> = ["type", "array", "doc", "doc-deprecated", "source-position"]
}
