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

    /// 读取评论：带上登录令牌（部分环境要求登录才能读），失败返回空，不阻塞界面
    static func fetch(trackId: Int, token: String? = nil) async -> [RemoteComment] {
        guard let d = try? await YouyouAPI.request("/auth/comments?trackId=" + String(trackId), token: token),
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


    /// 把排队中的评论补发出去（回到前台/网络恢复时调用）；返回成功条数
    @discardableResult
    static func flushPending(token: String?) async -> Int {
        guard let token else { return 0 }
        var sent = 0
        for p in PendingCommentStore.all() {
            if (try? await post(trackId: p.trackId, text: p.text, token: token)) != nil {
                PendingCommentStore.remove(id: p.id)
                sent += 1
            } else if Date().timeIntervalSince1970 - p.at > 7 * 24 * 3600 {
                PendingCommentStore.remove(id: p.id)
            }
        }
        return sent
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
