import Foundation

/// 主接口（freemusic.php）响应解析：优先 JSON，接口升级/降级返回 text 时自动切换解析。
enum ApiParser {

    /// `{"title": "...", "song": "...", "singer": "...", "rid": "..."}` 或 `[ {...} ]`
    /// 或纯文本 `歌名 - 歌手|rid;歌名2 - 歌手2|rid2`
    static func searchPrimary(_ body: String, _ keyword: String) -> [Song] {
        var out: [Song] = []
        if let data = body.data(using: .utf8),
           let root = try? JSONSerialization.jsonObject(with: data) {
            if let dict = root as? [String: Any] {
                if let list = parseArray(dict["data"]), !list.isEmpty {
                    out.append(contentsOf: list)
                } else {
                    appendJsonSong(dict, &out, keyword)
                }
            } else if let arr = root as? [Any] {
                for item in arr {
                    if let dict = item as? [String: Any] {
                        appendJsonSong(dict, &out, keyword)
                    }
                }
            }
        }
        if out.isEmpty {
            out = parseText(body, keyword)
        }
        // 过滤非法行，去重（同名同歌手只留第一条）
        var seen = Set<String>()
        var result: [Song] = []
        for s in out where !s.name.isEmpty && s.name.count <= 300 {
            if seen.insert(s.key).inserted {
                result.append(s)
            }
        }
        return result
    }

    private static func parseArray(_ value: Any?) -> [Song]? {
        guard let arr = value as? [Any] else { return nil }
        var out: [Song] = []
        for item in arr {
            if let dict = item as? [String: Any] {
                appendJsonSong(dict, &out, "")
            }
        }
        return out.isEmpty ? nil : out
    }

    private static func appendJsonSong(_ dict: [String: Any], _ out: inout [Song], _ keyword: String) {
        var s = Song()
        s.name = firstString(dict, ["title", "song", "name"])
        s.artist = firstString(dict, ["singer", "artist"])
        s.album = firstString(dict, ["album"])
        s.rid = firstString(dict, ["rid", "id"])
        s.image = firstString(dict, ["pic", "pic240", "pic300", "pic500", "image"])
            .replacingOccurrences(of: "http://", with: "https://")
        s.keyword = keyword
        if !s.name.isEmpty && !s.rid.isEmpty {
            out.append(s)
        }
    }

    private static func firstString(_ dict: [String: Any], _ keys: [String]) -> String {
        for k in keys {
            if let v = dict[k] as? String, !v.isEmpty, v != "null" { return v }
            if let n = dict[k] as? NSNumber { return n.stringValue }
        }
        return ""
    }

    static func parseText(_ body: String, _ keyword: String) -> [Song] {
        var out: [Song] = []
        for piece in body.split(whereSeparator: { $0 == ";" || $0 == "\n" }) {
            let line = piece.trimmingCharacters(in: .whitespaces)
            guard let bar = line.range(of: "|") else { continue }
            let rid = String(line[bar.upperBound...]).trimmingCharacters(in: .whitespaces)
            let left = String(line[..<bar.lowerBound])
            guard !rid.isEmpty, !left.isEmpty, left.count <= 300 else { continue }
            var s = Song()
            s.rid = rid
            if let dash = left.range(of: " - ") {
                s.name = String(left[..<dash.lowerBound]).trimmingCharacters(in: .whitespaces)
                s.artist = String(left[dash.upperBound...]).trimmingCharacters(in: .whitespaces)
            } else {
                s.name = left
            }
            s.keyword = keyword
            out.append(s)
        }
        return out
    }

    /// `{"code":200,"url":"https://...mp3","picture":"https://...","format":"mp3"}`
    /// 或 `{"result":100,"url":"...","pic":"..."}`
    static func parsePlay(_ body: String) -> PlayInfo? {
        guard let data = body.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        // 不写成 a ?? b ?? -1 的链式，避免可选链推导出 Int? 的歧义
        let codeNum = (root["code"] as? NSNumber) ?? (root["result"] as? NSNumber)
        let code = codeNum?.intValue ?? -1
        guard code == 200 || code == 100 else { return nil }
        var p = PlayInfo()
        p.url = (root["url"] as? String) ?? ""
        if p.url.isEmpty { return nil }
        p.picture = ((root["picture"] as? String) ?? (root["pic"] as? String) ?? "")
            .replacingOccurrences(of: "http://", with: "https://")
        p.format = ((root["format"] as? String) ?? "").lowercased()
        p.lyrics = (root["lrc"] as? String) ?? ""
        return p
    }
}
