import Foundation

struct LyricLine: Identifiable {
    let id: Int
    let time: Double
    let text: String
}

enum LyricParser {
    static func parse(_ lrc: String) -> [LyricLine] {
        var out: [LyricLine] = []
        var i = 0
        for line in lrc.components(separatedBy: "\n") {
            var rest = line
            var times: [Double] = []
            while rest.hasPrefix("[") {
                guard let close = rest.firstIndex(of: "]") else { break }
                let tag = String(rest[rest.index(after: rest.startIndex)..<close])
                if let t = time(tag) { times.append(t) }
                rest = String(rest[rest.index(after: close)...])
            }
            for t in times {
                out.append(LyricLine(id: i, time: t, text: rest.trimmingCharacters(in: .whitespaces)))
                i += 1
            }
        }
        return out.sorted { $0.time < $1.time }
    }

    private static func time(_ tag: String) -> Double? {
        let parts = tag.components(separatedBy: ":")
        guard parts.count == 2, let min = Double(parts[0]) else { return nil }
        let secPart = parts[1].replacingOccurrences(of: ".", with: ":")
        let secParts = secPart.components(separatedBy: ":")
        guard let sec = Double(secParts[0]) else { return nil }
        var total = min * 60 + sec
        if secParts.count > 1, let frac = Double(String(secParts[1].prefix(3))) {
            total += frac / pow(10.0, Double(secParts[1].prefix(3).count))
        }
        return total
    }
}
