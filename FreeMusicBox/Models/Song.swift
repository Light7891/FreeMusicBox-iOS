import Foundation

/// 歌曲模型。字段与 Android 版保持一致，方便两个平台共用同一套接口逻辑。
/// Codable 全部字段可缺省：接口/旧版本存档缺字段时不炸解析。
struct Song: Identifiable, Codable, Hashable {
    var name: String = ""
    var artist: String = ""
    var album: String = ""
    var rid: String = ""
    var keyword: String = ""
    var n: Int = -1
    var image: String = ""
    var local: Bool = false
    var neId: Int64 = 0
    var url: String = ""
    var urlAt: Double = 0
    var lyrics: String = ""
    var coverPath: String = ""
    var cachePath: String = ""

    init() {}

    init(name: String, artist: String = "", album: String = "") {
        self.name = name
        self.artist = artist
        self.album = album
    }

    enum CodingKeys: String, CodingKey {
        case name, artist, album, rid, keyword, n, image, local, neId, url, urlAt, lyrics, coverPath, cachePath
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        artist = try c.decodeIfPresent(String.self, forKey: .artist) ?? ""
        album = try c.decodeIfPresent(String.self, forKey: .album) ?? ""
        rid = try c.decodeIfPresent(String.self, forKey: .rid) ?? ""
        keyword = try c.decodeIfPresent(String.self, forKey: .keyword) ?? ""
        n = try c.decodeIfPresent(Int.self, forKey: .n) ?? -1
        image = try c.decodeIfPresent(String.self, forKey: .image) ?? ""
        local = try c.decodeIfPresent(Bool.self, forKey: .local) ?? false
        neId = try c.decodeIfPresent(Int64.self, forKey: .neId) ?? 0
        url = try c.decodeIfPresent(String.self, forKey: .url) ?? ""
        urlAt = try c.decodeIfPresent(Double.self, forKey: .urlAt) ?? 0
        lyrics = try c.decodeIfPresent(String.self, forKey: .lyrics) ?? ""
        coverPath = try c.decodeIfPresent(String.self, forKey: .coverPath) ?? ""
        cachePath = try c.decodeIfPresent(String.self, forKey: .cachePath) ?? ""
    }

    /// 有账号体系时用的稳定 ID；没有就退化成 key（key 在 title 改写后会变）
    var stableId: String {
        if neId > 0 { return "ne\(neId)" }
        let r = rid.trimmingCharacters(in: .whitespaces)
        if !r.isEmpty && r.allSatisfy({ $0.isNumber }) { return "rid\(r)" }
        return ""
    }

    var id: String {
        let s = stableId
        return s.isEmpty ? key : s
    }

    var key: String { Song.norm(name) + "|" + Song.norm(artist) }

    var titleKey: String { Song.titleOf(name) }

    var subtitleLine: String {
        var parts: [String] = []
        if !artist.isEmpty { parts.append(artist) }
        if !album.isEmpty { parts.append(album) }
        return parts.isEmpty ? "未知歌手" : parts.joined(separator: " · ")
    }

    /// 大小写/空白归一；保留括号内容（同名不同版本是两首歌）
    static func norm(_ s: String) -> String {
        s.replacingOccurrences(of: "\\s+", with: "", options: .regularExpression).lowercased()
    }

    static func isUnknownArtist(_ a: String) -> Bool {
        let n = norm(a)
        return n.isEmpty || n.hasPrefix("未知") || n == "unknown" || n == "unknownartist" || n == "佚名" || n == "不详"
    }

    /// 去掉括号补充与 “ - 后缀”：《晴天 (Live)》《晴天 - Live》→ 晴天
    static func titleOf(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "[(（\\[【][^)）\\]】]*[)）\\]】]", with: "", options: .regularExpression)
        if let r = t.range(of: " - ") { t = String(t[..<r.lowerBound]) }
        return norm(t)
    }

    static func sameTitle(_ a: String, _ b: String) -> Bool {
        let x = titleOf(a), y = titleOf(b)
        return !x.isEmpty && x == y
    }

    static func artistsMatch(_ a: String, _ b: String) -> Bool {
        let x = norm(a), y = norm(b)
        if x.isEmpty || y.isEmpty { return false }
        if x == y { return true }
        let partsX = artistParts(x), partsY = artistParts(y)
        for p in partsX where p.count >= 2 {
            if partsY.contains(p) { return true }
        }
        return false
    }

    /// 按 /、&，;； 和 独立的 feat/ft/vs 切分歌手
    private static func artistParts(_ s: String) -> [String] {
        guard let re = try? NSRegularExpression(
            pattern: "[/、&,，;；]|(?<![a-z0-9])(?:feat|ft|vs)\\.?(?![a-z0-9])"
        ) else { return [s] }
        let ns = s as NSString
        var out: [String] = []
        var last = 0
        for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            out.append(ns.substring(with: NSRange(location: last, length: m.range.location - last)))
            last = m.range.location + m.range.length
        }
        out.append(ns.substring(from: last))
        return out
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0.count >= 2 }
    }

    /// 本地身份：网易云 id 优先，其次纯数字 rid，最后 key。
    /// 先比稳定 id（准确），再比 titleKey（去括号），最后比完整 key。
    static func matches(_ a: Song, _ b: Song) -> Bool {
        if a.stableId == b.stableId && !a.stableId.isEmpty { return true }
        if sameTitle(a.name, b.name) {
            if artistsMatch(a.artist, b.artist) || (isUnknownArtist(a.artist) && isUnknownArtist(b.artist)) {
                return true
            }
        }
        return a.key == b.key
    }

    /// 优先稳定 id，其次 key
    static func matchesAny(_ a: Song, _ list: [Song]) -> Bool {
        if !a.stableId.isEmpty && list.contains(where: { $0.stableId == a.stableId }) { return true }
        return list.contains(where: { $0.key == a.key })
    }

    static func sameSong(_ a: Song?, _ b: Song?) -> Bool {
        guard let a, let b else { return false }
        return matches(a, b)
    }
}
