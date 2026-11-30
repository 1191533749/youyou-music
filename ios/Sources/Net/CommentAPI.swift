import Foundation

struct RemoteComment: Identifiable, Equatable {
    let id: String
    let uid: Int
    let name: String
    let text: String
    let at: TimeInterval
}

enum CommentAPI {
    /// 服务端存的是毫秒，统一转成秒，避免日期显示错乱
    static func seconds(_ raw: Any?) -> TimeInterval {
        let v = (raw as? NSNumber)?.doubleValue ?? 0
        return v > 10_000_000_000 ? v / 1000 : v
    }

    static func fetch(trackId: Int) async -> [RemoteComment] {
        guard let d = try? await YouyouAPI.request("/auth/comments?trackId=" + String(trackId)),
              let items = d["items"] as? [[String: Any]] else { return [] }
        return items.compactMap { i in
            guard let id = i["id"] as? String, let text = i["text"] as? String else { return nil }
            return RemoteComment(id: id,
                                 uid: i["uid"] as? Int ?? 0,
                                 name: i["name"] as? String ?? "悠悠用户",
                                 text: text,
                                 at: Self.seconds(i["at"]))
        }
    }

    static func post(trackId: Int, text: String, token: String) async throws -> RemoteComment {
        let d = try await YouyouAPI.request("/auth/comment", method: "POST",
                                            body: ["trackId": trackId, "text": text], token: token)
        guard let item = d["item"] as? [String: Any],
              let id = item["id"] as? String else {
            throw NSError(domain: "cmt", code: -1, userInfo: [NSLocalizedDescriptionKey: "发送失败"])
        }
        return RemoteComment(id: id, uid: item["uid"] as? Int ?? 0,
                             name: item["name"] as? String ?? "我",
                             text: item["text"] as? String ?? text,
                             at: Self.seconds(item["at"]))
    }
}
