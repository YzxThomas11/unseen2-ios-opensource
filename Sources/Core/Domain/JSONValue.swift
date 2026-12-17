import Foundation

/// 强类型只读 JSON 值树：替代不安全的 `[String: Any]` 强转，安全兼容服务端混合类型与大小写别名
enum JSONValue: Sendable, Hashable, Decodable {
    case object([String: JSONValue])
    case array([JSONValue])
    case string(String)
    case int(Int64)
    case double(Double)
    case bool(Bool)
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let boolVal = try? container.decode(Bool.self) {
            self = .bool(boolVal)
        } else if let intVal = try? container.decode(Int64.self) {
            self = .int(intVal)
        } else if let dblVal = try? container.decode(Double.self) {
            self = .double(dblVal)
        } else if let strVal = try? container.decode(String.self) {
            self = .string(strVal)
        } else if let arrVal = try? container.decode([JSONValue].self) {
            self = .array(arrVal)
        } else if let objVal = try? container.decode([String: JSONValue].self) {
            self = .object(objVal)
        } else {
            self = .null
        }
    }

    static func parse(data: Data) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: data)
    }

    var objectValue: [String: JSONValue]? {
        if case .object(let dict) = self { return dict }
        return nil
    }

    var arrayValue: [JSONValue]? {
        if case .array(let arr) = self { return arr }
        return nil
    }

    var textValue: String? {
        switch self {
        case .string(let s):
            return s.isEmpty ? nil : s
        case .int(let n):
            return String(n)
        case .double(let d):
            if d.rounded() == d, abs(d) < Double(Int64.max) {
                return String(Int64(d))
            }
            return String(d)
        default:
            return nil
        }
    }

    var intValue: Int? {
        switch self {
        case .int(let n): return Int(clamping: n)
        case .double(let d): return Int(d)
        case .string(let s): return Int(s.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    var int64Value: Int64? {
        switch self {
        case .int(let n): return n
        case .double(let d): return Int64(d)
        case .string(let s): return Int64(s.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    var doubleValue: Double? {
        switch self {
        case .double(let d): return d
        case .int(let n): return Double(n)
        case .string(let s): return Double(s.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    subscript(_ key: String) -> JSONValue? {
        objectValue?[key]
    }

    func firstText(_ keys: String...) -> String {
        guard let map = objectValue else { return "" }
        for key in keys {
            if let value = map[key]?.textValue, !value.isEmpty {
                return value
            }
        }
        return ""
    }

    func firstInt(_ keys: String..., fallback: Int = 0) -> Int {
        guard let map = objectValue else { return fallback }
        for key in keys {
            if let value = map[key]?.intValue {
                return value
            }
        }
        return fallback
    }

    func firstInt64(_ keys: String...) -> Int64 {
        guard let map = objectValue else { return 0 }
        for key in keys {
            if let value = map[key]?.int64Value {
                return value
            }
        }
        return 0
    }

    func firstDouble(_ keys: String...) -> Double {
        guard let map = objectValue else { return 0 }
        for key in keys {
            if let value = map[key]?.doubleValue {
                return value
            }
        }
        return 0
    }

    func firstObject(_ keys: String...) -> JSONValue? {
        guard let map = objectValue else { return nil }
        for key in keys {
            if let item = map[key], item.objectValue != nil {
                return item
            }
        }
        return nil
    }

    func firstArray(_ keys: String...) -> [JSONValue]? {
        guard let map = objectValue else { return nil }
        for key in keys {
            if let list = map[key]?.arrayValue {
                return list
            }
        }
        return nil
    }
}
