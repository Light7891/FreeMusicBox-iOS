import Foundation

/// 下载管理：把歌存到 App 沙盒 Documents/FreeMusicBox，记录到 LibraryStore。
/// 切歌不影响下载；同一首歌在下载中不重复下载。
/// 注：iOS 沙盒外不可写，文件保存在 App 文档目录，可在「文件」App 里查看。
final class DownloadManager {
    static let shared = DownloadManager()

    private var running: Set<String> = []
    private let queue = DispatchQueue(label: "freemusic.download")

    /// 下载目录
    static let dir: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let d = docs.appendingPathComponent("FreeMusicBox", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    private init() {}

    /// 开始下载一首歌（异步）。已有下载记录的直接提示。
    func start(song: Song) {
        queue.async {
            if self.running.contains(song.key) { return }
            self.running.insert(song.key)
        }

        Task {
            // 1. 解析在线地址（本地歌不重复下载）
            var urlString = song.url
            if song.local || !urlString.lowercased().hasPrefix("http") {
                self.finish(song: song)
                return
            }
            // 过期（>8 分钟）就重新取一条
            if Date().timeIntervalSince1970 - song.urlAt > 8 * 60 {
                let fresh: PlayInfo?
                if song.neId > 0 {
                    fresh = await Netease.playInfo(song, wantLyrics: false)
                } else {
                    fresh = try? await Api.resolve(song)
                }
                if let f = fresh, !f.url.isEmpty { urlString = f.url }
            }
            guard let url = URL(string: urlString) else {
                self.finish(song: song)
                return
            }

            // 2. 下载文件
            let name = DownloadManager.safeName(song)
            let dest = DownloadManager.dir.appendingPathComponent(name)
            do {
                let (data, resp) = try await URLSession.shared.data(from: url)
                guard let http = resp as? HTTPURLResponse, http.statusCode < 400 else {
                    self.finish(song: song)
                    return
                }
                try data.write(to: dest, options: .atomic)

                // 3. 封面与歌词存档
                var coverPath = ""
                if !song.image.isEmpty {
                    coverPath = await ImageLoader.shared.prefetch(
                        song.image, to: DownloadManager.dir,
                        fileName: Hash.fnv(song.image) + ".img"
                    )
                }
                var lyrics = song.lyrics
                if lyrics.isEmpty, song.neId > 0 {
                    lyrics = await Netease.lyric(song.neId)
                }

                let rec = DownloadRecord(
                    name: song.name, artist: song.artist, album: song.album,
                    file: dest.path, cover: coverPath, lyrics: lyrics,
                    neId: song.neId, size: Int64(data.count)
                )
                await MainActor.run {
                    LibraryStore.shared.addDownload(rec)
                }
            } catch {
                // 失败不留半截文件
                try? FileManager.default.removeItem(at: dest)
            }
            self.finish(song: song)
        }
    }

    private func finish(song: Song) {
        queue.async { self.running.remove(song.key) }
    }

    /// 文件名安全化：替换非法字符、截断超长 UTF-8
    static func safeName(_ s: Song) -> String {
        var title = s.name
        if title.isEmpty { title = "未命名" }
        if !s.artist.isEmpty { title += " - " + s.artist }
        var cleaned = ""
        for ch in title {
            if "\\\/:*?\"<>|".contains(ch) {
                cleaned.append("_")
            } else {
                cleaned.append(ch)
            }
        }
        var ext = "mp3"
        if s.url.lowercased().contains(".flac") { ext = "flac" }
        else if s.url.lowercased().contains(".aac") { ext = "aac" }
        else if s.url.lowercased().contains(".m4a") { ext = "m4a" }
        return truncate(cleaned, 80) + "." + ext
    }

    static func truncate(_ s: String, _ maxBytes: Int) -> String {
        var out = ""
        for ch in s {
            if (out + String(ch)).utf8.count > maxBytes { break }
            out.append(ch)
        }
        return out.isEmpty ? "song" : out
    }

    /// 删除下载文件（文件 + 记录）
    func delete(_ rec: DownloadRecord) {
        queue.async {
            try? FileManager.default.removeItem(atPath: rec.file)
        }
        Task { @MainActor in
            LibraryStore.shared.removeDownload(rec)
        }
    }
}
