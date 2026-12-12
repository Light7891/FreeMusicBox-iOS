import Foundation
import Combine

/// 下载记录
struct DownloadRecord: Codable, Identifiable, Hashable {
    var id: String { file }
    var name: String = ""
    var artist: String = ""
    var album: String = ""
    var file: String = ""
    var cover: String = ""
    var lyrics: String = ""
    var neId: Int64 = 0
    var size: Int64 = 0

    var song: Song {
        var s = Song()
        s.name = name
        s.artist = artist
        s.album = album
        s.local = true
        s.url = file
        s.coverPath = cover
        s.lyrics = lyrics
        s.neId = neId
        return s
    }
}

/// 收藏 / 历史 / 下载 / 封面歌词元信息的统一存档。
/// 设计要点（对应 Android 版 v3.8.0 的内存缓存优化）：
/// 内存持有权威数据，UI 只读 @Published；任何写操作先改内存、再异步落盘，
/// 避免每次读全量 JSON（200 条历史在列表刷新路径上反复解析会掉帧）。
@MainActor
final class LibraryStore: ObservableObject {
    static let shared = LibraryStore()

    static let maxHistory = 200

    @Published private(set) var favorites: [Song] = []
    @Published private(set) var history: [Song] = []
    @Published private(set) var downloads: [DownloadRecord] = []

    private var meta: [String: LibraryStoreMetaEntry] = [:]

    private init() {}

    // MARK: - 加载（启动时一次，后台读盘后回主线程）

    func load() {
        Task.detached(priority: .utility) { [weak self] in
            let favs = Disk.readSongs("favorites.json")
            let his = Disk.readSongs("history.json")
            let downs = Disk.readRecords("downloads.json")
            let meta = Disk.readMeta("meta.json")
            await MainActor.run {
                guard let self else { return }
                self.favorites = favs
                self.history = his
                self.downloads = downs
                self.meta = meta
            }
        }
    }

    // MARK: - 收藏

    func isFavorite(_ s: Song) -> Bool {
        Song.matchesAny(s, favorites)
    }

    @discardableResult
    func toggleFavorite(_ s: Song) -> Bool {
        if let idx = favorites.firstIndex(where: { Song.matches($0, s) }) {
            favorites.remove(at: idx)
            persistFavorites()
            return false
        }
        favorites.insert(s, at: 0)
        persistFavorites()
        return true
    }

    func removeFavorite(_ s: Song) {
        favorites.removeAll { Song.matches($0, s) }
        persistFavorites()
    }

    func clearFavorites() {
        favorites = []
        persistFavorites()
    }

    private func persistFavorites() {
        let snapshot = favorites
        Task.detached(priority: .utility) { Disk.writeSongs(snapshot, "favorites.json") }
    }

    // MARK: - 历史

    func addHistory(_ s: Song) {
        history.removeAll { Song.matches($0, s) }
        history.insert(s, at: 0)
        if history.count > LibraryStore.maxHistory {
            history = Array(history.prefix(LibraryStore.maxHistory))
        }
        let snapshot = history
        Task.detached(priority: .utility) { Disk.writeSongs(snapshot, "history.json") }
    }

    func clearHistory() {
        history = []
        Task.detached(priority: .utility) { Disk.writeSongs([], "history.json") }
    }

    // MARK: - 下载记录

    func addDownload(_ r: DownloadRecord) {
        downloads.insert(r, at: 0)
        persistDownloads()
    }

    func removeDownload(_ r: DownloadRecord) {
        downloads.removeAll { $0.file == r.file }
        persistDownloads()
    }

    func clearDownloads() {
        downloads = []
        persistDownloads()
    }

    /// 该歌是不是已下载过（同标题/歌手或同 stableId）
    func findDownload(_ s: Song) -> DownloadRecord? {
        downloads.first { rec in
            let rs = rec.song
            return Song.matches(rs, s) || (!s.stableId.isEmpty && rec.neId == s.neId && s.neId > 0)
        }
    }

    private func persistDownloads() {
        let snapshot = downloads
        Task.detached(priority: .utility) { Disk.writeRecords(snapshot, "downloads.json") }
    }

    // MARK: - 封面 / 歌词元信息

    /// 稳定 ID 优先，其次 key；同 titleKey、对方是“未知歌手”也算命中（下载文件解析出来的歌往往缺歌手）
    func resolveMeta(_ song: Song) -> (cover: String, lyrics: String) {
        if !song.stableId.isEmpty, let m = meta["id:" + song.stableId] {
            return (m.cover, m.lyrics)
        }
        if let m = meta["key:" + song.key] {
            return (m.cover, m.lyrics)
        }
        if Song.isUnknownArtist(song.artist) {
            for (k, m) in meta {
                if k.hasPrefix("key:"),
                   Song.sameTitle(String(k.dropFirst(4)).components(separatedBy: "|").first ?? "", song.name) {
                    return (m.cover, m.lyrics)
                }
            }
        }
        return (song.coverPath.isEmpty ? song.image : song.coverPath, song.lyrics)
    }

    func saveMeta(for song: Song, cover: String, lyrics: String) {
        if cover.isEmpty && lyrics.isEmpty { return }
        var entry = LibraryStoreMetaEntry()
        entry.cover = cover
        entry.lyrics = lyrics
        if !song.stableId.isEmpty { meta["id:" + song.stableId] = entry }
        else { meta["key:" + song.key] = entry }
        let snapshot = meta
        Task.detached(priority: .utility) { Disk.writeMeta(snapshot, "meta.json") }
    }

    /// 清理缓存（封面/歌词元信息 + 封面磁盘文件），返回释放的文件数。
    /// 磁盘删除放后台线程，不卡 UI。
    func clearAllCache() async -> Int {
        meta = [:]
        Task.detached(priority: .utility) { Disk.writeMeta([:], "meta.json") }
        return await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .utility).async {
                cont.resume(returning: ImageLoader.shared.clearDisk())
            }
        }
    }
}

/// 磁盘 JSON 存档（Application Support/FreeMusicBox），只在后台队列调用
enum Disk {
    static let dir: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let d = base.appendingPathComponent("FreeMusicBox", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    static func url(_ name: String) -> URL { dir.appendingPathComponent(name) }

    static func readSongs(_ name: String) -> [Song] {
        guard let data = try? Data(contentsOf: url(name)) else { return [] }
        return (try? JSONDecoder().decode([Song].self, from: data)) ?? []
    }

    static func writeSongs(_ list: [Song], _ name: String) {
        if let data = try? JSONEncoder().encode(list) {
            try? data.write(to: url(name), options: .atomic)
        }
    }

    static func readRecords(_ name: String) -> [DownloadRecord] {
        guard let data = try? Data(contentsOf: url(name)) else { return [] }
        return (try? JSONDecoder().decode([DownloadRecord].self, from: data)) ?? []
    }

    static func writeRecords(_ list: [DownloadRecord], _ name: String) {
        if let data = try? JSONEncoder().encode(list) {
            try? data.write(to: url(name), options: .atomic)
        }
    }

    static func readMeta(_ name: String) -> [String: LibraryStoreMetaEntry] {
        guard let data = try? Data(contentsOf: url(name)) else { return [:] }
        return (try? JSONDecoder().decode([String: LibraryStoreMetaEntry].self, from: data)) ?? [:]
    }

    static func writeMeta(_ dict: [String: LibraryStoreMetaEntry], _ name: String) {
        if let data = try? JSONEncoder().encode(dict) {
            try? data.write(to: url(name), options: .atomic)
        }
    }
}

/// 存档里的元信息条目（跨类型边界，独立声明）
struct LibraryStoreMetaEntry: Codable {
    var cover: String = ""
    var lyrics: String = ""
}
