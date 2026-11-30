import Foundation

enum YouyouAPI {
    static let base = "https://yy.ytw.asia/player-api"
    static let appKey = "b9ae8468c1c32ab0e1aa0223807791ef"
    /// 登录后由 Session 写入，供播放引擎取官方音源使用
    static var authToken: String?

    static func request(_ path: String, method: String = "GET", body: [String: Any]? = nil, token: String? = nil) async throws -> [String: Any] {
        guard URL(string: base + path) != nil else {
            throw NSError(domain: "youyou", code: -1, userInfo: [NSLocalizedDescriptionKey: "地址错误"])
        }
        var lastError: Error?
        for attempt in 0..<3 {
            do {
                return try await requestOnce(path, method: method, body: body, token: token)
            } catch let e as URLError {
                lastError = e
                if attempt < 2 { try? await Task.sleep(nanoseconds: 600_000_000) }
            } catch {
                throw error
            }
        }
        _ = lastError
        throw NSError(domain: "youyou", code: -3, userInfo: [NSLocalizedDescriptionKey: "网络超时，请检查网络后重试"])
    }

    private static func requestOnce(_ path: String, method: String, body: [String: Any]?, token: String?, timeout: TimeInterval = 12) async throws -> [String: Any] {
        do {
            return try await requestRaw(path, method: method, body: body, token: token, timeout: timeout)
        } catch let e as URLError {
            let msg: String
            switch e.code {
            case .timedOut: msg = "网络超时，请检查网络后重试"
            case .notConnectedToInternet, .networkConnectionLost: msg = "网络连接中断，请重试"
            default: msg = "网络请求失败，请重试"
            }
            throw NSError(domain: "youyou", code: -3, userInfo: [NSLocalizedDescriptionKey: msg])
        }
    }

    private static func requestRaw(_ path: String, method: String, body: [String: Any]?, token: String?, timeout: TimeInterval = 12) async throws -> [String: Any] {
        let url = URL(string: base + path)!
        var req = URLRequest(url: url)
        req.httpMethod = method
        // 超时从 30 秒降到 12 秒：网络抖动时快速发现并重试，而不是让用户干等半分钟
        req.timeoutInterval = timeout
        req.setValue(appKey, forHTTPHeaderField: "x-yy-app")
        req.setValue("application/json", forHTTPHeaderField: "accept")
        if let token { req.setValue(token, forHTTPHeaderField: "x-yy-auth") }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "content-type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        yyBreadcrumb("req start " + path)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        yyBreadcrumb("req status " + String(status))
        yyBreadcrumb("req bytes " + String(data.count))
        let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if status >= 400 || (dict["ok"] as? Bool) == false {
            let msg = dict["message"] as? String ?? "请求失败（\(status)）"
            throw NSError(domain: "youyou", code: status, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        return dict
    }

    static func sendCode(_ email: String) async throws -> Int {
        // 验证码发送不做自动重试（重发会覆盖上一封的验证码、也容易触发频率限制），
        // 但给足 20 秒超时，避免网络慢一点就判超时
        let d = try await requestRaw("/auth/code", method: "POST", body: ["email": email], token: nil, timeout: 20)
        return d["ttlSeconds"] as? Int ?? 600
    }

    static func verify(_ email: String, _ code: String) async throws -> (token: String, profile: UserProfile) {
        let d = try await request("/auth/verify", method: "POST", body: ["email": email, "code": code])
        guard let token = d["token"] as? String, !token.isEmpty else {
            throw NSError(domain: "youyou", code: -1, userInfo: [NSLocalizedDescriptionKey: "登录失败：服务器没有返回令牌"])
        }
        return (token, parseProfile(d["profile"]))
    }

    static func me(token: String) async throws -> UserProfile {
        let d = try await request("/auth/me", token: token)
        return parseProfile(d["profile"])
    }

    static func favorites(token: String) async throws -> [FavoriteRef] {
        let d = try await request("/auth/favorites", token: token)
        return (d["items"] as? [[String: Any]] ?? []).compactMap(parseFavorite)
    }

    static func playlists(token: String) async throws -> [YouyouPlaylist] {
        let d = try await request("/auth/playlists", token: token)
        return (d["items"] as? [[String: Any]] ?? []).compactMap(parsePlaylist)
    }

    static func playlistDetail(token: String, id: Int) async throws -> [FavoriteRef] {
        let d = try await request("/auth/playlist?id=\(id)", token: token)
        let pl = d["playlist"] as? [String: Any] ?? [:]
        return (pl["items"] as? [[String: Any]] ?? []).compactMap(parseFavorite)
    }

    static func setFavorite(token: String, item: FavoriteRef, like: Bool) async throws {
        _ = try await request("/auth/favorite", method: "POST", body: ["item": item.dict(), "like": like], token: token)
    }

    static func createPlaylist(token: String, name: String) async throws {
        _ = try await request("/auth/playlist/create", method: "POST", body: ["name": name], token: token)
    }

    static func deletePlaylist(token: String, id: Int) async throws {
        _ = try await request("/auth/playlist/delete", method: "POST", body: ["id": id], token: token)
    }

    static func addToPlaylist(token: String, playlistId: Int, track: Track) async throws {
        let ref = FavoriteRef(key: "\(track.source):\(track.sourceId)", source: track.source, sourceId: track.sourceId,
                              name: track.name, artist: track.artistText, album: track.album,
                              cover: track.coverURL, durationMs: track.durationMs)
        _ = try await request("/auth/playlist/tracks", method: "POST",
                              body: ["id": playlistId, "action": "add", "items": [ref.dict()]], token: token)
    }

    static func deleteAccount(token: String, mode: String) async throws {
        _ = try await request("/auth/delete", method: "POST", body: ["mode": mode], token: token)
    }

    static func logout(token: String) async throws {
        _ = try await request("/auth/logout", method: "POST", token: token)
    }

    static func parseProfile(_ v: Any?) -> UserProfile {
        let d = v as? [String: Any] ?? [:]
        let id = d["id"] as? Int ?? 0
        let email = d["email"] as? String ?? ""
        let nickname = d["nickname"] as? String ?? ""
        var avatar = d["avatar"] as? String
        if let av = avatar, !av.hasPrefix("http") {
            avatar = "https://yy.ytw.asia" + (av.hasPrefix("/") ? av : "/" + av)
        }
        return UserProfile(id: id, email: email, nickname: nickname, avatar: avatar)
    }

    static func parseFavorite(_ d: [String: Any]) -> FavoriteRef? {
        let source = d["source"] as? String ?? ""
        let sourceId = d["sourceId"] == nil ? "" : String(describing: d["sourceId"]!)
        if source.isEmpty || sourceId.isEmpty { return nil }
        return FavoriteRef(
            key: (d["key"] as? String) ?? "\(source):\(sourceId)",
            source: source,
            sourceId: sourceId,
            name: d["name"] as? String ?? "",
            artist: d["artist"] as? String ?? "",
            album: d["album"] as? String,
            cover: d["cover"] as? String,
            durationMs: d["durationMs"] as? Int
        )
    }

    static func parsePlaylist(_ d: [String: Any]) -> YouyouPlaylist? {
        guard let id = d["id"] as? Int else { return nil }
        let name = d["name"] as? String ?? ""
        let count = d["count"] as? Int ?? (d["trackCount"] as? Int ?? 0)
        return YouyouPlaylist(id: id, name: name, count: count)
    }
}

extension FavoriteRef {
    func dict() -> [String: Any] {
        var d: [String: Any] = [
            "key": key, "source": source, "sourceId": sourceId, "name": name, "artist": artist
        ]
        if let album { d["album"] = album }
        if let cover { d["cover"] = cover }
        if let durationMs { d["durationMs"] = durationMs }
        return d
    }
}
