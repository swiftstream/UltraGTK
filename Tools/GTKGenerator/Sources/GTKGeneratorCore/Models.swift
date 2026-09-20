import Foundation

public struct LogicalInputID: Codable, Hashable, Comparable, Sendable {
    public let namespace: String
    public let version: String
    public init(namespace: String, version: String) { self.namespace = namespace; self.version = version }
    public init(_ value: String) throws {
        let parts = value.split(separator: "-", maxSplits: 1).map(String.init)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { throw GeneratorError.invalidInputID(value) }
        self.init(namespace: parts[0], version: parts[1])
    }
    public var value: String { "\(namespace)-\(version)" }
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.value < rhs.value }
}

public struct GIRInputIdentity: Codable, Equatable, Sendable {
    public let logicalID: LogicalInputID
    public let namespace: String
    public let version: String
    public let rawSHA256: String
    public init(logicalID: LogicalInputID, namespace: String, version: String, rawSHA256: String) {
        self.logicalID = logicalID; self.namespace = namespace; self.version = version; self.rawSHA256 = rawSHA256
    }
    public var canonicalValue: CanonicalValue { .object([
        "logicalID": .string(logicalID.value), "namespace": .string(namespace),
        "rawSHA256": .string(rawSHA256), "version": .string(version)
    ]) }
    public var canonicalBytes: Data { canonicalValue.encodedData() }
}

public enum NativeTypeKind: String, Codable, Sendable { case `class`, interface, enumeration, bitfield, callback, other }
public enum NativeMemberKind: String, Codable, Sendable { case constructor, method, function, property, signal, virtualMethod }
public enum ParameterDirection: String, Codable, Sendable { case `in`, out, `inout` }
public enum TransferOwnership: String, Codable, Sendable { case none, container, full, unspecified }

extension NativeTypeKind {
    public static func constructible(kind: Self, abstract: Bool) -> Bool {
        kind == .class && !abstract
    }
}

public struct TypeReference: Codable, Hashable, Equatable, Sendable {
    public let name: String
    public let namespace: String?
    public let cType: String?
    public let nullable: Bool
    public let unsupportedShape: String?
    public let unsupportedFacts: [String]
    public let semanticAttributes: [String: String]
    public init(name: String, namespace: String? = nil, nullable: Bool = false, unsupportedShape: String? = nil, cType: String? = nil, unsupportedFacts: [String] = [], semanticAttributes: [String: String] = [:]) {
        self.name = name; self.namespace = namespace; self.cType = cType; self.nullable = nullable; self.unsupportedShape = unsupportedShape
        self.unsupportedFacts = Array(Set(unsupportedFacts)).sorted(); self.semanticAttributes = semanticAttributes
    }
    public var qualifiedName: String { namespace.map { "\($0).\(name)" } ?? name }
}

public struct NativeReturnValue: Codable, Hashable, Equatable, Sendable {
    public let type: TypeReference
    public let transfer: TransferOwnership
    public let nullable: Bool
    public let allowNone: Bool
    public let unsupportedFacts: [String]
    public let semanticAttributes: [String: String]
    public init(type: TypeReference, transfer: TransferOwnership = .unspecified, nullable: Bool = false, allowNone: Bool = false, unsupportedFacts: [String] = [], semanticAttributes: [String: String] = [:]) {
        self.type = type; self.transfer = transfer; self.nullable = nullable; self.allowNone = allowNone
        self.unsupportedFacts = Array(Set(unsupportedFacts)).sorted(); self.semanticAttributes = semanticAttributes
    }
}

public struct NativeParameter: Codable, Hashable, Equatable, Sendable {
    public let name: String
    public let type: TypeReference
    public let direction: ParameterDirection
    public let transfer: TransferOwnership
    public let nullable: Bool
    public let allowNone: Bool
    public let callerAllocates: Bool
    public let closureIndex: Int?
    public let destroyIndex: Int?
    public let scope: String?
    public let unsupportedFacts: [String]
    public let semanticAttributes: [String: String]
    public init(name: String, type: TypeReference, direction: ParameterDirection = .in, transfer: TransferOwnership = .unspecified, nullable: Bool = false, allowNone: Bool = false, callerAllocates: Bool = false, closureIndex: Int? = nil, destroyIndex: Int? = nil, scope: String? = nil, unsupportedFacts: [String] = [], semanticAttributes: [String: String] = [:]) {
        self.name = name; self.type = type; self.direction = direction; self.transfer = transfer; self.nullable = nullable; self.allowNone = allowNone; self.callerAllocates = callerAllocates; self.closureIndex = closureIndex; self.destroyIndex = destroyIndex; self.scope = scope
        self.unsupportedFacts = Array(Set(unsupportedFacts)).sorted(); self.semanticAttributes = semanticAttributes
    }
}

public struct NativeMember: Codable, Hashable, Equatable, Sendable {
    public let name: String
    public let kind: NativeMemberKind
    public let cIdentifier: String?
    public let parameters: [NativeParameter]
    public let returnValue: NativeReturnValue?
    public let introspectable: Bool
    public let unsupportedFacts: [String]
    public let semanticAttributes: [String: String]
    public var subjectID: String
    public init(name: String, kind: NativeMemberKind, cIdentifier: String? = nil, parameters: [NativeParameter] = [], returnValue: NativeReturnValue? = nil, introspectable: Bool = true, unsupportedFacts: [String] = [], subjectID: String = "", semanticAttributes: [String: String] = [:]) {
        self.name = name; self.kind = kind; self.cIdentifier = cIdentifier; self.parameters = parameters; self.returnValue = returnValue; self.introspectable = introspectable; self.unsupportedFacts = Array(Set(unsupportedFacts)).sorted(); self.subjectID = subjectID; self.semanticAttributes = semanticAttributes
    }
    public var returnType: TypeReference? { returnValue?.type }
}

public struct NativeEnumValue: Codable, Hashable, Equatable, Sendable {
    public let name: String
    public let rawValue: String
    public let cIdentifier: String?
    public let glibNick: String?
    public let introspectable: Bool
    public let unsupportedFacts: [String]
    public let subjectID: String
    public let semanticAttributes: [String: String]

    public init(name: String, rawValue: String, cIdentifier: String? = nil, glibNick: String? = nil, introspectable: Bool = true, unsupportedFacts: [String] = [], subjectID: String = "", semanticAttributes: [String: String] = [:]) {
        self.name = name
        self.rawValue = rawValue
        self.cIdentifier = cIdentifier
        self.glibNick = glibNick
        self.introspectable = introspectable
        self.unsupportedFacts = Array(Set(unsupportedFacts)).sorted()
        self.subjectID = subjectID
        self.semanticAttributes = semanticAttributes
    }
}

public struct NativeType: Codable, Hashable, Equatable, Sendable {
    public let namespace: String
    public let name: String
    public let kind: NativeTypeKind
    public let cType: String?
    public let cIdentifier: String?
    public let parent: TypeReference?
    public let interfaces: [TypeReference]
    public let abstract: Bool
    public let constructible: Bool
    public let introspectable: Bool
    public let members: [NativeMember]
    public let enumValues: [NativeEnumValue]
    public let callbackParameters: [NativeParameter]
    public let callbackReturnValue: NativeReturnValue?
    public let unsupportedFacts: [String]
    public let semanticAttributes: [String: String]
    public var subjectID: String { "\(namespace).\(name)" }
    public init(namespace: String, name: String, kind: NativeTypeKind, cType: String? = nil, cIdentifier: String? = nil, parent: TypeReference? = nil, interfaces: [TypeReference] = [], abstract: Bool = false, constructible: Bool = true, introspectable: Bool = true, members: [NativeMember] = [], enumValues: [NativeEnumValue] = [], callbackParameters: [NativeParameter] = [], callbackReturnValue: NativeReturnValue? = nil, unsupportedFacts: [String] = [], semanticAttributes: [String: String] = [:]) {
        self.namespace = namespace; self.name = name; self.kind = kind; self.cType = cType; self.cIdentifier = cIdentifier; self.parent = parent; self.interfaces = interfaces.sorted { $0.qualifiedName < $1.qualifiedName }; self.abstract = abstract; self.constructible = NativeTypeKind.constructible(kind: kind, abstract: abstract); self.introspectable = introspectable; self.members = members; self.enumValues = enumValues.sorted { $0.subjectID < $1.subjectID }; self.callbackParameters = callbackParameters; self.callbackReturnValue = callbackReturnValue; self.unsupportedFacts = Array(Set(unsupportedFacts)).sorted(); self.semanticAttributes = semanticAttributes
    }
    public var callbackReturnType: TypeReference? { callbackReturnValue?.type }
    public func selectingMembers(_ selected: [NativeMember]) -> NativeType {
        NativeType(namespace: namespace, name: name, kind: kind, cType: cType, cIdentifier: cIdentifier, parent: parent, interfaces: interfaces, abstract: abstract, constructible: constructible, introspectable: introspectable, members: selected, enumValues: enumValues, callbackParameters: callbackParameters, callbackReturnValue: callbackReturnValue, unsupportedFacts: unsupportedFacts, semanticAttributes: semanticAttributes)
    }
}

public struct GIRDocument: Equatable, Sendable {
    public let identity: GIRInputIdentity
    public let physicalURL: URL
    public let includes: [LogicalInputID]
    public let types: [NativeType]
    public let functions: [NativeMember]
    public init(identity: GIRInputIdentity, physicalURL: URL, includes: [LogicalInputID], types: [NativeType], functions: [NativeMember] = []) { self.identity = identity; self.physicalURL = physicalURL; self.includes = includes; self.types = types; self.functions = functions }
    public var canonicalValue: CanonicalValue { .object([
        "identity": identity.canonicalValue,
        "includes": .array(includes.sorted().map { .string($0.value) }),
        "types": .array(types.sorted { $0.subjectID < $1.subjectID }.map { $0.canonicalValue }),
        "functions": .array(functions.sorted { $0.subjectID < $1.subjectID }.map { $0.canonicalValue })
    ]) }
    public var canonicalBytes: Data { canonicalValue.encodedData() }
}

extension NativeType {
    public var canonicalValue: CanonicalValue { .object([
        "abstract": .bool(abstract), "constructible": .bool(constructible), "cIdentifier": cIdentifier.map(CanonicalValue.string) ?? .null,
        "cType": cType.map(CanonicalValue.string) ?? .null, "interfaces": .array(interfaces.map { $0.canonicalValue }), "kind": .string(kind.rawValue),
        "members": .array(members.sorted { $0.subjectID < $1.subjectID }.map { $0.canonicalValue }), "enumValues": .array(enumValues.sorted { $0.subjectID < $1.subjectID }.map { $0.canonicalValue }), "name": .string(name), "namespace": .string(namespace),
        "callbackParameters": .array(callbackParameters.map { $0.canonicalValue }), "callbackReturnValue": callbackReturnValue.map { $0.canonicalValue } ?? .null,
        "parent": parent.map { $0.canonicalValue } ?? .null, "semanticAttributes": .object(semanticAttributes.mapValues(CanonicalValue.string)), "subjectID": .string(subjectID), "unsupportedFacts": .array(unsupportedFacts.sorted().map(CanonicalValue.string))
    ]) }
}
extension NativeEnumValue {
    public var canonicalValue: CanonicalValue { .object([
        "cIdentifier": cIdentifier.map(CanonicalValue.string) ?? .null,
        "glibNick": glibNick.map(CanonicalValue.string) ?? .null,
        "introspectable": .bool(introspectable), "name": .string(name),
        "rawValue": .string(rawValue), "semanticAttributes": .object(semanticAttributes.mapValues(CanonicalValue.string)),
        "subjectID": .string(subjectID), "unsupportedFacts": .array(unsupportedFacts.sorted().map(CanonicalValue.string))
    ]) }
}
extension TypeReference {
    public var canonicalValue: CanonicalValue { .object(["cType": cType.map(CanonicalValue.string) ?? .null, "name": .string(name), "namespace": namespace.map(CanonicalValue.string) ?? .null, "nullable": .bool(nullable), "semanticAttributes": .object(semanticAttributes.mapValues(CanonicalValue.string)), "unsupportedFacts": .array(unsupportedFacts.sorted().map(CanonicalValue.string)), "unsupportedShape": unsupportedShape.map(CanonicalValue.string) ?? .null]) }
}
extension NativeReturnValue {
    public var canonicalValue: CanonicalValue { .object(["allowNone": .bool(allowNone), "semanticAttributes": .object(semanticAttributes.mapValues(CanonicalValue.string)), "nullable": .bool(nullable), "transfer": .string(transfer.rawValue), "type": type.canonicalValue, "unsupportedFacts": .array(unsupportedFacts.sorted().map(CanonicalValue.string))]) }
}
extension NativeMember {
    public var canonicalValue: CanonicalValue { .object([
        "cIdentifier": cIdentifier.map(CanonicalValue.string) ?? .null, "introspectable": .bool(introspectable), "kind": .string(kind.rawValue),
        "name": .string(name), "parameters": .array(parameters.map { $0.canonicalValue }), "returnValue": returnValue.map { $0.canonicalValue } ?? .null,
        "semanticAttributes": .object(semanticAttributes.mapValues(CanonicalValue.string)), "subjectID": .string(subjectID), "unsupportedFacts": .array(unsupportedFacts.sorted().map(CanonicalValue.string))
    ]) }
}
extension NativeParameter {
    public var canonicalValue: CanonicalValue { .object([
        "allowNone": .bool(allowNone), "callerAllocates": .bool(callerAllocates), "closureIndex": closureIndex.map { .integer(Int64($0)) } ?? .null,
        "destroyIndex": destroyIndex.map { .integer(Int64($0)) } ?? .null, "direction": .string(direction.rawValue), "name": .string(name),
        "nullable": .bool(nullable), "scope": scope.map(CanonicalValue.string) ?? .null, "semanticAttributes": .object(semanticAttributes.mapValues(CanonicalValue.string)), "transfer": .string(transfer.rawValue), "type": type.canonicalValue,
        "unsupportedFacts": .array(unsupportedFacts.sorted().map(CanonicalValue.string))
    ]) }
}

public enum GeneratorError: Error, CustomStringConvertible, Equatable {
    case invalidInputID(String), malformedXML(String), invalidSelection(String), invalidOverride(String)
    public var description: String { switch self { case .invalidInputID(let v): return "invalid logical input ID: \(v)"; case .malformedXML(let v): return "malformed GIR XML: \(v)"; case .invalidSelection(let v): return "invalid selection: \(v)"; case .invalidOverride(let v): return "invalid override: \(v)" } }
}
