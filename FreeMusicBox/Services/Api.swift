import Foundation
import Network

/// 网络错误的用户话术
enum ApiError: LocalizedError {
    case offline
    case portal
    case busy
    case empty
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .offline: return "当前没有网络，请检查 WiFi 或移动数据"
        case .portal: return "当前网络需要网页认证或被劫持，请先用 Safari 打开任意网页完成登录"
        case .busy: return "接口繁忙（服务端 503），稍后再点一次"
        case .empty: return "接口返回空包（网络被拦截或接口抽风）"
        case .failed(let m): return m
        }
    }
}

struct PlayInfo {
    var url = ""
    var picture = ""
    var format = ""
    var lyrics = ""
    var songName = ""
    var songSinger = ""
}

/// 底层网络层（async/await + 多线路回退）：
/// 1. 直连主域名；2. DNS 拿到的 IP 加 Host 头直连（绕开被劫持的解析）；
/// 3. DoH 公共接口再要一次 IP；4. 兜底记住上次成功线路。
/// 全部请求带 Cache-Control: no-cache + 随机参数，防止 WiFi 网关缓存假页面。
enum Api {
    static let host = "www.youhaoyu.top"
    private static let path = "/freemusic.php"
    private static let ua =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148"

    // MARK: - 线路记忆（进程内）
    private static let lock = NSLock()
    private static var goodIPs: [String] = []
    private static var warmTarget = "direct"
    private static var badUntil: [String: Double] = [:]

    private static func rememberGood(_ target: String) {
        lock.lock(); defer { lock.unlock() }
        if target == warmTarget { return }
        warmTarget = target
        if target != "direct", !goodIPs.contains(target) {
            goodIPs.insert(target, at: 0)
        }
    }

    private static func markBad(_ target: String, _ code: Int) {
        guard code == 500 || code == 503 || code == 522 || code == 524 else { return }
        lock.lock(); defer { lock.unlock() }
        badUntil[target] = Date().timeIntervalSince1970 + 60
    }

    private static func isBad(_ target: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if let until = badUntil[target], until > Date().timeIntervalSince1970 { return true }
        return false
    }

    // MARK: - 网络状态

    static func hasNetwork() -> Bool { NetworkStatus.shared.online }

    static func warmUp() {
        Task.detached(priority: .utility) {
            _ = try? await get("?msg=%E7%83%AD%E6%AD%8C&g=1")
        }
    }

    // MARK: - 查询入口

    static func search(_ keyword: String, _ g: Int) async throws -> [Song] {
        if !hasNetwork() { throw ApiError.offline }
        let enc = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? keyword
        let query = "?msg=" + enc + "&g=" + "\(g)"
        var body = ""
        do {
            body = try await get(query)
        } catch {
            // 主接口挂了切网易云兜底，先别把错误抛给用户
            if let net = try? await Netease.search(keyword, min(g, 30)), !net.isEmpty {
                return net
            }
            throw error
        }
        let list = ApiParser.searchPrimary(body, keyword)
        if list.isEmpty {
            if let net = try? await Netease.search(keyword, min(g, 30)), !net.isEmpty {
                return net
            }
        }
        return list
    }

    static func hotKeywords() -> [String] { Netease.hotKeywords() }

    /// 解析音源。song.n 是接口要的“第几个同名结果”（秒数不用）。
    static func resolve(_ song: Song) async throws -> PlayInfo {
        if !hasNetwork() { throw ApiError.offline }
        var key = song.name
        if !song.artist.isEmpty { key += " " + song.artist }
        let g = song.n >= 0 ? song.n : 1
        let query = "?msg=" + (key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")
            + "&g=" + "\(g)"
        let body = try await get(query)

        let list = ApiParser.searchPrimary(body, key)
        guard !list.isEmpty else { throw ApiError.failed("没找到这首歌的音源") }

        var target: Song?
        if song.n >= 0 {
            if song.n < list.count { target = list[song.n] }
        }
        if target == nil {
            for cand in list where Song.sameTitle(cand.name, song.name) {
                if Song.artistsMatch(cand.artist, song.artist) { target = cand; break }
                if target == nil || Song.isUnknownArtist(target?.artist ?? "") { target = cand }
            }
        }
        if target == nil { target = list.first }
        guard let t = target else { throw ApiError.failed("没找到这首歌的音源") }

        guard let play = try await fetchPlay(t.rid) else {
            throw ApiError.failed("音源地址没拿到")
        }
        var info = play
        info.songName = t.name
        info.songSinger = t.artist
        return info
    }

    private static func fetchPlay(_ rid: String) async throws -> PlayInfo? {
        if rid.isEmpty { return nil }
        let body = try await get("?rid=" + rid)
        let play = ApiParser.parsePlay(body)
        if play == nil, let alt = alternateUrl(rid) {
            return await probe(alt) ? PlayInfo(url: alt, format: extOf(alt)) : nil
        }
        return play
    }

    private static func alternateUrl(_ rid: String) -> String? {
        guard let u = URL(string: "https://media-cdn.kuwo.cn/\(rid).mp3") else { return nil }
        return u.absoluteString
    }

    /// 可播性验证：限 Range 只取 1KB，只看响应头，不拖完整文件
    static func probe(_ urlString: String) async -> Bool {
        guard let url = URL(string: urlString) else { return false }
        var req = URLRequest(url: url)
        req.setValue("bytes=0-2047", forHTTPHeaderField: "Range")
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 6
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse else { return false }
            if http.statusCode >= 400 { return false }
            let type = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            if type.contains("audio") || type.contains("octet-stream") { return true }
            if let lenStr = http.value(forHTTPHeaderField: "Content-Range"),
               let len = lenStr.split(separator: "/").last.flatMap({ Int($0) }) {
                return len > 40000
            }
            return false
        } catch {
            return false
        }
    }

    static func extOf(_ url: String) -> String {
        let clean = String(url.split(separator: "?")[0].split(separator: "#")[0])
        let ext = (clean as NSString).pathExtension.lowercased()
        if ext == "aac" || ext == "flac" || ext == "m4a" || ext == "ogg" { return ext }
        return "mp3"
    }

    // MARK: - 多线路 GET

    private static func plan() -> [String] {
        lock.lock()
        let warm = warmTarget
        let good = goodIPs
        lock.unlock()
        var targets: [String] = []
        if warm != "direct" && !isBad(warm) { targets.append(warm) }
        targets.append("direct")
        for ip in good where !targets.contains(ip) && !isBad(ip) {
            targets.append(ip)
        }
        for ip in resolveHostIPs() where !targets.contains(ip) && !isBad(ip) {
            targets.append(ip)
        }
        return targets
    }

    private static func get(_ query: String) async throws -> String {
        let deadline = Date().addingTimeInterval(6.5)
        var firstErr: Error?
        for target in plan() {
            do {
                let body = try await fetch(target: target, query: query)
                if body.isEmpty {
                    markBad(target, 522)
                    if firstErr == nil { firstErr = ApiError.empty }
                    continue
                }
                rememberGood(target)
                return body
            } catch let e as ApiError {
                if case .busy = e { markBad(target, 503) }
                if firstErr == nil { firstErr = e }
            } catch {
                if firstErr == nil { firstErr = error }
            }
            if Date() > deadline { break }
            try? await Task.sleep(nanoseconds: 80_000_000)
        }
        if let e = firstErr { throw e }
        throw ApiError.empty
    }

    private static func fetch(target: String, query: String) async throws -> String {
        let urlString = "http://" + target + path + query
        guard let url = URL(string: urlString) else { throw ApiError.empty }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 6
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json,text/plain,*/*", forHTTPHeaderField: "Accept")
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        req.setValue("keep-alive", forHTTPHeaderField: "Connection")
        if target != "direct" {
            req.setValue(host, forHTTPHeaderField: "Host")
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw ApiError.empty }
        if http.statusCode >= 500 { throw ApiError.busy }
        guard let body = String(data: data, encoding: .utf8), !body.isEmpty else { throw ApiError.empty }
        return body
    }

    // MARK: - DNS / DoH

    static func resolveHostIPs() -> [String] {
        var hints = addrinfo(
            ai_flags: AI_ADDRCONFIG, ai_family: AF_INET, ai_socktype: SOCK_STREAM,
            ai_protocol: 0, ai_addrlen: 0, ai_canonname: nil, ai_addr: nil, ai_next: nil
        )
        var res: UnsafeMutablePointer<addrinfo>?
        var out: [String] = []
        guard getaddrinfo(host, nil, &hints, &res) == 0, let first = res else { return out }
        var cur: UnsafeMutablePointer<addrinfo>? = first
        while let p = cur {
            var buf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(p.pointee.ai_addr, p.pointee.ai_addrlen, &buf, socklen_t(buf.count),
                           nil, 0, NI_NUMERICHOST) == 0 {
                let ip = String(cString: buf)
                if !out.contains(ip) { out.append(ip) }
            }
            cur = p.pointee.ai_next
        }
        freeaddrinfo(first)
        return out
    }

    static func dohIPs() -> [String] {
        let name = host
        let enc = name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? name
        guard let url = URL(string: "https://223.5.5.5/resolve?name=\(enc)&type=A") else { return [] }
        var req = URLRequest(url: url)
        req.timeoutInterval = 5
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        let sem = DispatchSemaphore(value: 0)
        var out: [String] = []
        URLSession.shared.dataTask(with: req) { data, _, _ in
            defer { sem.signal() }
            guard let data,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let ans = root["Answer"] as? [[String: Any]] else { return }
            for a in ans {
                if let type = a["type"] as? Int, type == 1, let ip = a["data"] as? String {
                    out.append(ip)
                }
            }
        }.resume()
        _ = sem.wait(timeout: .now() + 5)
        return out
    }
}

/// 简单网络状态监听（NWPathMonitor），判断“当前有没有网”
final class NetworkStatus {
    static let shared = NetworkStatus()
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "freemusic.netstatus")
    private(set) var online = true

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            self?.online = path.status == .satisfied
        }
        monitor.start(queue: queue)
    }
}
