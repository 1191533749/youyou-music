import Foundation

struct SocialUser: Identifiable, Equatable {
    let id: Int
    let nickname: String
    let avatar: String
    let remark: String
    let followed: Bool
    let mutual: Bool
    var displayName: String { remark.isEmpty ? nickname : remark }
}

struct SocialMe: Equatable {
    var id: Int = 0
    var nickname: String = ""
    var avatar: String = ""
    var balance: Double = 0
    var cover: String = ""
    var frame: String = ""
    var frameUnlocked: Bool = false
    var following: Int = 0
    var followers: Int = 0
    var mutual: Int = 0
}

/// 我（登录用户）与目标用户的关系：查别人主页时由服务端返回
struct SocialRelation: Equatable {
    var followed: Bool = false
    var blocked: Bool = false
    var remark: String = ""
}

/// 黑名单条目（带昵称头像，不是光秃秃的 id）
struct SocialBlocked: Identifiable, Equatable {
    let id: Int
    let nickname: String
    let avatar: String
}

enum SocialAPI {
    static func summary(token: String, uid: Int? = nil) async -> (me: SocialMe, relation: SocialRelation, friends: [SocialUser], fans: [SocialUser], blocked: [SocialBlocked])? {
        let path = uid == nil ? "/auth/social" : "/auth/social?uid=\(uid!)"
        guard let d = try? await YouyouAPI.request(path, token: token),
              let meDict = d["me"] as? [String: Any] else { return nil }
        var me = SocialMe()
        me.id = meDict["id"] as? Int ?? 0
        me.nickname = meDict["nickname"] as? String ?? ""
        me.avatar = meDict["avatar"] as? String ?? ""
        me.balance = (meDict["balance"] as? NSNumber)?.doubleValue ?? 0
        me.cover = meDict["cover"] as? String ?? ""
        me.frame = meDict["frame"] as? String ?? ""
        me.frameUnlocked = meDict["frameUnlocked"] as? Bool ?? false
        me.following = meDict["following"] as? Int ?? 0
        me.followers = meDict["followers"] as? Int ?? 0
        me.mutual = meDict["mutual"] as? Int ?? 0

        var relation = SocialRelation()
        if let r = d["relation"] as? [String: Any] {
            relation.followed = r["followed"] as? Bool ?? false
            relation.blocked = r["blocked"] as? Bool ?? false
            relation.remark = r["remark"] as? String ?? ""
        }

        func parse(_ arr: Any?) -> [SocialUser] {
            (arr as? [[String: Any]] ?? []).compactMap { u in
                guard let id = u["id"] as? Int else { return nil }
                return SocialUser(id: id,
                                  nickname: u["nickname"] as? String ?? "",
                                  avatar: u["avatar"] as? String ?? "",
                                  remark: u["remark"] as? String ?? "",
                                  followed: u["followed"] as? Bool ?? false,
                                  mutual: u["mutual"] as? Bool ?? false)
            }
        }
        let blockedList = (d["blocked"] as? [[String: Any]] ?? []).compactMap { u -> SocialBlocked? in
            guard let id = u["id"] as? Int else { return nil }
            return SocialBlocked(id: id, nickname: u["nickname"] as? String ?? "", avatar: u["avatar"] as? String ?? "")
        }
        return (me, relation, parse(d["friends"]), parse(d["fans"]), blockedList)
    }

    static func follow(token: String, id: Int, on: Bool) async {
        _ = try? await YouyouAPI.request("/auth/follow", method: "POST", body: ["id": id, "on": on], token: token)
    }
    static func remark(token: String, id: Int, name: String) async {
        _ = try? await YouyouAPI.request("/auth/remark", method: "POST", body: ["id": id, "name": name], token: token)
    }
    static func block(token: String, id: Int, on: Bool) async {
        _ = try? await YouyouAPI.request("/auth/block", method: "POST", body: ["id": id, "on": on], token: token)
    }
    static func setFrame(token: String, frame: String) async -> String? {
        do {
            _ = try await YouyouAPI.request("/auth/frame", method: "POST", body: ["frame": frame], token: token)
            return nil
        } catch { return error.localizedDescription }
    }
    static func logPlay(token: String, name: String, artist: String) async {
        _ = try? await YouyouAPI.request("/auth/plays", method: "POST", body: ["name": name, "artist": artist], token: token)
    }

    static func searchUsers(token: String, q: String) async -> [(id: Int, nickname: String, avatar: String, email: String, uniq: String)] {
        let encoded = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? q
        guard let d = try? await YouyouAPI.request("/auth/search-user?q=" + encoded, token: token) else { return [] }
        return (d["items"] as? [[String: Any]] ?? []).compactMap { u in
            guard let id = u["id"] as? Int else { return nil }
            return (id, u["nickname"] as? String ?? "", u["avatar"] as? String ?? "",
                    u["email"] as? String ?? "", u["uniq"] as? String ?? "")
        }
    }

    static func report(token: String) async -> (total: Int, top: [(name: String, count: Int)], recent: [String]) {
        guard let d = try? await YouyouAPI.request("/auth/report", token: token) else { return (0, [], []) }
        let top = (d["top"] as? [[String: Any]] ?? []).compactMap { item -> (String, Int)? in
            guard let n = item["name"] as? String else { return nil }
            return (n, item["count"] as? Int ?? 0)
        }
        let recent = (d["recent"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
        return (d["total"] as? Int ?? 0, top, recent)
    }

    static func payURL(token: String, amount: Int, to: String) async -> String? {
        var path = "/auth/pay-url?amount=\(amount)"
        if !to.isEmpty { path += "&to=" + (to.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? to) }
        guard let d = try? await YouyouAPI.request(path, token: token),
              let url = d["url"] as? String else { return nil }
        return url
    }

    static func uploadCover(token: String, data: Data) async -> String? {
        guard let d = try? await YouyouAPI.request("/auth/cover-upload", method: "POST",
                                                   body: ["data": data.base64EncodedString()], token: token),
              let url = d["cover"] as? String else { return nil }
        return url
    }

    static func changeEmail(token: String, email: String, code: String) async -> String? {
        do {
            _ = try await YouyouAPI.request("/auth/email", method: "POST", body: ["email": email, "code": code], token: token)
            return nil
        } catch { return error.localizedDescription }
    }

    static func payQR(token: String, amount: Int, to: String) async -> (qr: String, outTradeNo: String)? {
        var path = "/auth/pay-qr?amount=\(amount)"
        if !to.isEmpty { path += "&to=" + (to.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? to) }
        guard let d = try? await YouyouAPI.request(path, token: token),
              let qr = d["qr"] as? String, let no = d["outTradeNo"] as? String else { return nil }
        return (qr, no)
    }

    static func payStatus(token: String, outTradeNo: String) async -> (paid: Bool, balance: Double) {
        guard let d = try? await YouyouAPI.request("/auth/pay-status?outTradeNo=" + outTradeNo, token: token) else { return (false, 0) }
        return (d["paid"] as? Bool ?? false, (d["balance"] as? NSNumber)?.doubleValue ?? 0)
    }

    static func recharge(token: String, to: String, amount: Int) async -> String? {
        do {
            _ = try await YouyouAPI.request("/auth/recharge", method: "POST", body: ["to": to, "amount": amount], token: token)
            return nil
        } catch { return error.localizedDescription }
    }
}
