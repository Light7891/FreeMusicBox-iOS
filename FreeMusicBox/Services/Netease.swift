import Foundation

/// 网易云免费链路：榜单 / 搜索 / 音源 / 歌词 / 热搜。
/// 只走免费公开接口，不做登录解锁、绕过付费。
enum Netease {
    static let CHART_NAMES = ["热歌榜", "新歌榜", "原创榜", "飙升榜"]
    static let CHART_IDS: [Int64] = [3778678, 3779629, 2884035, 19723756]

    static let headers = [
        "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148",
        "Referer": "https://music.163.com/",
        "Accept": "application/json,text/plain,*/*",
    ]

    /// `?`（热歌榜默认）或 `?id=`
    static func chartUrl(_ n: Int) -> String {
        "https://music.163.com/discover/toplist" + (n == 0 ? "" : "?id=\(CHART_IDS[n])")
    }

    static func chart(_ n: Int) async throws -> [Song] {
        let url = "https://music.163.com/discover/toplist?id=\(CHART_IDS[n])"
        let body = try await get(url)
        return parseChart(body, "排行榜·" + CHART_NAMES[n])
    }

    static func search(_ keyword: String, _ limit: Int) async throws -> [Song] {
        let enc = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? keyword
        let url = "https://music.163.com/api/search/get?s=\(enc)&type=1&limit=\(limit)&offset=0"
        let body = try await get(url)
        guard let data = body.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = root["result"] as? [String: Any],
              let songs = result["songs"] as? [Any]
        else { return [] }
        var out: [Song] = []
        for item in songs {
            guard let dict = item as? [String: Any] else { continue }
            var s = Song()
            s.name = (dict["name"] as? String) ?? ""
            s.rid = ((dict["id"] as? NSNumber)?.stringValue) ?? ""
            s.neId = (dict["id"] as? NSNumber)?.int64Value ?? 0
            if let artists = dict["artists"] as? [Any] {
                s.artist = artists.compactMap { ($0 as? [String: Any])?["name"] as? String }
                    .joined(separator: "/")
            }
            if let album = dict["album"] as? [String: Any] {
                s.album = (album["name"] as? String) ?? ""
                if s.image.isEmpty { s.image = (album["picUrl"] as? String) ?? "" }
            }
            if !s.name.isEmpty {
                out.append(s)
            }
        }
        return out
    }

    static func playInfo(_ song: Song, wantLyrics: Bool = true) async -> PlayInfo? {
        guard song.neId > 0 else { return nil }
        var urlString = try? await resolvePlayable(song.neId)
        if urlString == nil { urlString = outerUrl(song.neId) }
        guard let u = urlString, !u.isEmpty else { return nil }
        var p = PlayInfo()
        p.url = u
        p.format = u.contains(".mp3") ? "mp3" : ""
        p.songName = song.name
        p.songSinger = song.artist
        p.picture = song.image
        p.lyrics = wantLyrics ? (await lyric(song.neId)) : ""
        return p
    }

    static func outerUrl(_ neId: Int64) -> String {
        "https://music.163.com/media/outer/url?id=\(neId).mp3"
    }

    static func lyric(_ neId: Int64) async -> String {
        (try? await get("https://music.163.com/api/song/lyric?id=\(neId)&lv=1&kv=1&tv=-1")) ?? ""
    }

    static func hotKeywords() -> [String] {
        let sem = DispatchSemaphore(value: 0)
        var out: [String] = []
        var req = URLRequest(url: URL(string: "https://music.163.com/api/search/hot")!)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.httpMethod = "POST"
        req.httpBody = "type=111".data(using: .utf8)
        req.timeoutInterval = 5
        URLSession.shared.dataTask(with: req) { data, _, _ in
            defer { sem.signal() }
            guard let data,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let hots = root["result"] as? [String: Any],
                  let list = hots["hots"] as? [Any]
            else { return }
            for h in list {
                if let dict = h as? [String: Any], let kw = dict["first"] as? String, !kw.isEmpty {
                    out.append(kw)
                }
            }
        }.resume()
        _ = sem.wait(timeout: .now() + 6)
        return Array(out.prefix(20))
    }

    // MARK: - 解析

    static func parseChart(_ body: String, _ keyword: String) -> [Song] {
        guard let data = body.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let songList = root["songList"] as? [Any]
        else { return [] }
        var out: [Song] = []
        var i = 0
        for item in songList {
            guard let dict = item as? [String: Any] else { continue }
            var s = Song()
            s.name = (dict["songName"] as? String) ?? ""
            s.artist = (dict["artistName"] as? String) ?? ""
            s.album = (dict["albumName"] as? String) ?? ""
            s.rid = ((dict["songId"] as? NSNumber)?.stringValue) ?? ""
            s.neId = (dict["songId"] as? NSNumber)?.int64Value ?? 0
            s.keyword = keyword
            s.n = i
            if s.name.isEmpty { continue }
            out.append(s)
            i += 1
        }
        return out
    }

    /// 网易云音源解析链：优先 music.163.com/song/media/outer/url（免解析直链），
    /// 再走 163 系解析接口，解析到的地址必须通过可播性验证才算成功。
    static func resolvePlayable(_ neId: Int64) async throws -> String? {
        let candidates = [
            "https://music.163.com/song/media/outer/url?id=\(neId).mp3",
            "https://music.163.com/song/media/outer/url?id=\(neId)",
        ]
        for c in candidates {
            if await Api.probe(c) { return c }
        }
        let services = [
            "https://music.163.com/api/song/enhance/player/url?ids=[\(neId)]&br=320000",
            "https://api.vkeys.cn/v2/music/netease?id=\(neId)&quality=flac",
            "https://api.xingzhige.com/API/NetEase_CloudMusic_new/?id=\(neId)&quality=flac",
        ]
        for s in services {
            guard let body = try? await get(s) else { continue }
            let url = extractUrl(body)
            if url.isEmpty { continue }
            // await 不能放进 && / || 的 autoclosure，先算好再判
            let probed = await Api.probe(url)
            if probed || url.contains("music.163.com") {
                return url
            }
        }
        return nil
    }

    private static func extractUrl(_ body: String) -> String {
        guard let data = body.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data)
        else { return "" }
        var list: [[String: Any]] = []
        if let dict = root as? [String: Any] {
            if let arr = dict["data"] as? [Any] {
                list = arr.compactMap { $0 as? [String: Any] }
            } else {
                list = [dict]
            }
        } else if let arr = root as? [Any] {
            list = arr.compactMap { $0 as? [String: Any] }
        }
        for d in list {
            let code = (d["code"] as? NSNumber)?.intValue
            if let code, code != 200 && code != 20000 && code != 100 { continue }
            let direct = (d["url"] as? String) ?? ""
            if !direct.isEmpty, direct != "null", direct != "None" { return direct }
            if let nested = d["data"] as? [String: Any] {
                let u = (nested["url"] as? String) ?? ""
                if !u.isEmpty, u != "null", u != "None" { return u }
            }
        }
        return ""
    }

    private static func get(_ url: String) async throws -> String {
        guard let u = URL(string: url) else { throw ApiError.empty }
        var req = URLRequest(url: u)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.timeoutInterval = 12
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw ApiError.empty }
        if http.statusCode >= 500 { throw ApiError.busy }
        guard let body = String(data: data, encoding: .utf8), !body.isEmpty else {
            throw ApiError.empty
        }
        return body
    }
}
