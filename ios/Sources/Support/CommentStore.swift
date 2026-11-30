import Foundation

struct LocalComment: Identifiable, Codable {
    let id: UUID
    let trackID: Int
    let author: String
    let text: String
    let at: Date
    var replyTo: String? = nil
}

enum CommentStore {
    private static let key = "youyou.localComments"

    static func all() -> [LocalComment] {
        guard let d = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([LocalComment].self, from: d) else { return [] }
        return list
    }

    static func forTrack(_ id: Int) -> [LocalComment] {
        all().filter { $0.trackID == id }.sorted { $0.at > $1.at }
    }

    static func add(_ comment: LocalComment) {
        var list = all()
        list.insert(comment, at: 0)
        if list.count > 500 { list = Array(list.prefix(500)) }
        if let d = try? JSONEncoder().encode(list) { UserDefaults.standard.set(d, forKey: key) }
    }

    /// 反垃圾校验：只允许文字与自带表情，不允许链接、联系方式、图片、违规内容。
    static func validate(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return "说点什么再发吧" }
        if text.count > 200 { return "评论最多 200 个字" }

        let lower = text.lowercased()

        let links = ["http://", "https://", "www.", ".com", ".cn", ".net", ".org", ".xyz", ".top", "t.cn", "b23.tv"]
        if links.contains(where: { lower.contains($0) }) { return "评论里不能发链接" }

        let contact = ["微信", "威信", "vx", "qq群", "加qq", "加我", "私聊", "联系方式", "电话", "手机号", "扫码", "二维码", "v：", "v:"]
        if contact.contains(where: { lower.contains($0) }) { return "评论里不能留联系方式" }

        let banned = ["黄", "色情", "约炮", "裸聊", "嫖", "赌", "博彩", "六合彩", "毒品", "冰毒", "大麻", "枪支", "代购", "刷单", "贷款", "发票", "办证"]
        if banned.contains(where: { lower.contains($0) }) { return "评论包含违规内容" }

        // 连续 5 位以上数字视作电话/QQ/账号
        var run = 0
        for ch in text {
            if ch.isNumber {
                run += 1
                if run >= 5 { return "评论里不能留数字联系方式" }
            } else {
                run = 0
            }
        }
        return nil
    }
}
