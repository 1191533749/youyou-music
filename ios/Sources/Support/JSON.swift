import Foundation

enum J {
    static func dict(_ v: Any?) -> [String: Any]? { v as? [String: Any] }
    static func arr(_ v: Any?) -> [[String: Any]]? { v as? [[String: Any]] }
    static func str(_ v: Any?, _ k: String) -> String? { (v as? [String: Any])?[k] as? String }
    static func int(_ v: Any?, _ k: String) -> Int? { (v as? [String: Any])?[k] as? Int }
    static func obj(_ v: Any?, _ k: String) -> [String: Any]? { (v as? [String: Any])?[k] as? [String: Any] }
    static func arr(_ v: Any?, _ k: String) -> [[String: Any]]? { (v as? [String: Any])?[k] as? [[String: Any]] }
}
