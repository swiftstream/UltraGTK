import Foundation

public struct SelectionMember: Codable, Hashable, Equatable, Sendable {
    public let kind: NativeMemberKind
    public let name: String
    public init(kind: NativeMemberKind, name: String) { self.kind = kind; self.name = name }
}

public struct SelectionRoot: Codable, Hashable, Equatable, Sendable {
    public let typeName: String
    public let members: [SelectionMember]
    public let typeOnly: Bool
    public init(typeName: String, members: [SelectionMember] = [], typeOnly: Bool = false) throws {
        guard typeName.split(separator: ".").count == 2 else { throw GeneratorError.invalidSelection(typeName) }
        guard !(typeOnly && !members.isEmpty) else { throw GeneratorError.invalidSelection("type-only root cannot select members: \(typeName)") }
        let keys = members.map { "\($0.kind.rawValue):\($0.name)" }
        guard Set(keys).count == keys.count else { throw GeneratorError.invalidSelection("duplicate member in \(typeName)") }
        self.typeName = typeName; self.members = members.sorted { "\($0.kind.rawValue):\($0.name)" < "\($1.kind.rawValue):\($1.name)" }; self.typeOnly = typeOnly
    }
}

extension SelectionRoot {
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(typeName: container.decode(String.self, forKey: .typeName),
                      members: container.decodeIfPresent([SelectionMember].self, forKey: .members) ?? [],
                      typeOnly: container.decodeIfPresent(Bool.self, forKey: .typeOnly) ?? false)
    }
    private enum CodingKeys: String, CodingKey { case typeName, members, typeOnly }
}

public struct SelectionSpec: Codable, Hashable, Equatable, Sendable {
    public let roots: [SelectionRoot]
    public init(roots: [SelectionRoot]) throws {
        let sorted = roots.sorted { $0.typeName < $1.typeName }
        guard Set(sorted.map(\.typeName)).count == sorted.count else { throw GeneratorError.invalidSelection("duplicate root") }
        self.roots = sorted
    }
    public func canonicalBytes() -> Data {
        let rootValues: [CanonicalValue] = roots.map { root in
            let memberValues: [CanonicalValue] = root.members.map { member in
                .object(["kind": .string(member.kind.rawValue), "name": .string(member.name)])
            }
            return .object(["members": .array(memberValues), "typeName": .string(root.typeName), "typeOnly": .bool(root.typeOnly)])
        }
        return CanonicalValue.object(["schemaVersion": .integer(Int64(GeneratorIdentity.selectionSchemaVersion)), "roots": .array(rootValues)]).encodedData()
    }
}

extension SelectionSpec {
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let roots = try container.decode([SelectionRoot].self, forKey: .roots)
        try self.init(roots: roots)
    }
    private enum CodingKeys: String, CodingKey { case roots }
}

public enum OverrideResolutionKind: String, Codable, Hashable, Sendable { case excludeFromSelectedOutput, mapType, classifySemantic, acknowledgeUnavailable }
public struct OverrideRule: Codable, Hashable, Equatable, Sendable {
    public let id: String
    public let target: String
    public let kind: OverrideResolutionKind
    public let rationale: String
    public let payload: String?
    public init(id: String, target: String, kind: OverrideResolutionKind, rationale: String, payload: String? = nil) throws {
        guard !id.isEmpty, !target.isEmpty, !rationale.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw GeneratorError.invalidOverride("rule fields must be non-empty") }
        if (kind == .mapType || kind == .classifySemantic) && (payload ?? "").isEmpty { throw GeneratorError.invalidOverride("\(kind.rawValue) requires payload") }
        self.id = id; self.target = target; self.kind = kind; self.rationale = rationale; self.payload = payload
    }
}

extension OverrideRule {
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(id: container.decode(String.self, forKey: .id), target: container.decode(String.self, forKey: .target),
                      kind: container.decode(OverrideResolutionKind.self, forKey: .kind),
                      rationale: container.decode(String.self, forKey: .rationale), payload: container.decodeIfPresent(String.self, forKey: .payload))
    }
    private enum CodingKeys: String, CodingKey { case id, target, kind, rationale, payload }
}

public struct OverrideSpec: Codable, Hashable, Equatable, Sendable {
    public let rules: [OverrideRule]
    public init(rules: [OverrideRule]) throws {
        guard Set(rules.map(\.id)).count == rules.count else { throw GeneratorError.invalidOverride("duplicate rule ID") }
        guard Set(rules.map(\.target)).count == rules.count else { throw GeneratorError.invalidOverride("duplicate override target") }
        self.rules = rules.sorted { $0.id < $1.id }
    }
    public func rule(for target: String) -> OverrideRule? { rules.first { $0.target == target } }
    public func canonicalBytes() -> Data {
        let values: [CanonicalValue] = rules.map { rule in
            .object(["id": .string(rule.id), "kind": .string(rule.kind.rawValue), "payload": rule.payload.map(CanonicalValue.string) ?? .null,
                     "rationale": .string(rule.rationale), "target": .string(rule.target)])
        }
        return CanonicalValue.object(["rules": .array(values), "schemaVersion": .integer(Int64(GeneratorIdentity.overrideSchemaVersion))]).encodedData()
    }
}

extension OverrideSpec {
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(rules: container.decode([OverrideRule].self, forKey: .rules))
    }
    private enum CodingKeys: String, CodingKey { case rules }
}
