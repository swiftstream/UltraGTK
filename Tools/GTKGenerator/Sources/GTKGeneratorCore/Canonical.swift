import Foundation

public enum CanonicalValue: Equatable {
    case null
    case bool(Bool)
    case integer(Int64)
    case string(String)
    case array([CanonicalValue])
    case object([String: CanonicalValue])

    public func encodedData() -> Data {
        var output = String()
        append(to: &output)
        output.append("\n")
        return Data(output.utf8)
    }

    public func encodedString() -> String { String(decoding: encodedData(), as: UTF8.self) }

    private func append(to output: inout String) {
        switch self {
        case .null: output += "null"
        case .bool(let value): output += value ? "true" : "false"
        case .integer(let value): output += String(value)
        case .string(let value): output += Self.escape(value)
        case .array(let values):
            output += "["
            for (index, value) in values.enumerated() { if index > 0 { output += "," }; value.append(to: &output) }
            output += "]"
        case .object(let values):
            output += "{"
            for (index, key) in values.keys.sorted().enumerated() {
                if index > 0 { output += "," }
                output += Self.escape(key); output += ":"; values[key]!.append(to: &output)
            }
            output += "}"
        }
    }

    private static func escape(_ value: String) -> String {
        var result = "\""
        for scalar in value.unicodeScalars {
            switch scalar.value {
            case 0x22: result += "\\\""
            case 0x5c: result += "\\\\"
            case 0x08: result += "\\b"
            case 0x0c: result += "\\f"
            case 0x0a: result += "\\n"
            case 0x0d: result += "\\r"
            case 0x09: result += "\\t"
            case 0...0x1f: result += String(format: "\\u%04x", scalar.value)
            default: result.unicodeScalars.append(scalar)
            }
        }
        result += "\""
        return result
    }
}

public enum GeneratorIdentity {
    public static let foundation = "UltraGTKGeneratorCore"
    public static let generatorSchemaVersion = 1
    public static let selectionSchemaVersion = 1
    public static let overrideSchemaVersion = 1
    public static let canonicalOrdering = "Unicode scalar lexical String order; caller-provided array order"
}
