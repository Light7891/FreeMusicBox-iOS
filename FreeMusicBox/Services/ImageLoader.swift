import Foundation
import UIKit
import ImageIO

/// 封面加载：内存 NSCache → 磁盘缓存 → 网络。
/// 全部解码在后台完成，回到主线程交付；用 ImageIO 缩略图方式解码，
/// 不会把 3000px 原图整张读进内存再缩小（低端设备 OOM 的常见原因）。
final class ImageLoader {
    static let shared = ImageLoader()

    private let cache = NSCache<NSString, UIImage>()
    private let ioQueue = DispatchQueue(label: "freemusic.imageloader", qos: .utility)
    private let diskDir: URL
    /// 屏幕 scale 在 init（主线程）取好，后台线程不再碰 UIScreen
    private let scale: CGFloat

    private init() {
        cache.countLimit = 120
        scale = UIScreen.main.scale
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        diskDir = caches.appendingPathComponent("Covers", isDirectory: true)
        try? FileManager.default.createDirectory(at: diskDir, withIntermediateDirectories: true)
    }

    private func diskPath(_ url: String) -> URL {
        diskDir.appendingPathComponent(Hash.fnv(url) + ".img")
    }

    /// 取图（异步）。maxPixel 是目标边长上限，按需解码缩略图。
    func image(for url: String, maxPixel: CGFloat = 220) async -> UIImage? {
        if url.isEmpty { return nil }
        let key = url as NSString
        if let hit = cache.object(forKey: key) { return hit }

        if url.hasPrefix("/") || url.hasPrefix("file://") {
            let path = url.hasPrefix("file://") ? String(url.dropFirst(7)) : url
            let img = await decodeFile(path, maxPixel: maxPixel)
            if let img { cache.setObject(img, forKey: key) }
            return img
        }
        guard url.lowercased().hasPrefix("http") else { return nil }

        let file = diskPath(url)
        if let disk = await decodeFile(file.path, maxPixel: maxPixel) {
            cache.setObject(disk, forKey: key)
            return disk
        }
        guard let data = await download(url) else { return nil }
        // 入磁盘
        ioQueue.async { try? data.write(to: file, options: .atomic) }
        let img = decode(data, maxPixel: maxPixel)
        if let img { cache.setObject(img, forKey: key) }
        return img
    }

    /// 下载封面原图到指定目录（下载列表/收藏用），返回本地路径
    func prefetch(_ url: String, to dir: URL, fileName: String) async -> String {
        if url.isEmpty { return "" }
        if url.hasPrefix("/") { return url }
        guard url.lowercased().hasPrefix("http") else { return "" }
        let dest = dir.appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: dest.path) { return dest.path }
        guard let data = await download(url) else { return "" }
        var ok = false
        let sem = DispatchSemaphore(value: 0)
        ioQueue.async {
            ok = (try? data.write(to: dest, options: .atomic)) != nil
            sem.signal()
        }
        _ = sem.wait(timeout: .now() + 10)
        return ok ? dest.path : ""
    }

    func clearDisk() -> Int {
        let sem = DispatchSemaphore(value: 0)
        var files = 0
        ioQueue.async {
            let fm = FileManager.default
            if let list = try? fm.contentsOfDirectory(atPath: self.diskDir.path) {
                for f in list {
                    try? fm.removeItem(atPath: (self.diskDir.path as NSString).appendingPathComponent(f))
                    files += 1
                }
            }
            sem.signal()
        }
        _ = sem.wait(timeout: .now() + 20)
        cache.removeAllObjects()
        return files
    }

    // MARK: - 内部

    private func download(_ url: String) async -> Data? {
        guard let u = URL(string: url) else { return nil }
        var req = URLRequest(url: u)
        req.timeoutInterval = 10
        req.setValue("Mozilla/5.0 (iPhone)", forHTTPHeaderField: "User-Agent")
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode < 400 else { return nil }
            // 超过 12MB 的“封面”肯定是异常响应，不存
            return data.count <= 12 * 1024 * 1024 ? data : nil
        } catch {
            return nil
        }
    }

    private func decodeFile(_ path: String, maxPixel: CGFloat) async -> UIImage? {
        await withCheckedContinuation { cont in
            ioQueue.async {
                cont.resume(returning: self.decodeFileData(path, maxPixel: maxPixel))
            }
        }
    }

    private func decodeFileData(_ path: String, maxPixel: CGFloat) -> UIImage? {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        return downsample(path: path, maxPixel: maxPixel)
    }

    /// ImageIO 缩略图解码：只解需要的像素量，内存占用 ≈ 输出图大小
    private func downsample(path: String, maxPixel: CGFloat) -> UIImage? {
        let srcOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, srcOptions) else {
            return nil
        }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel * scale,
        ] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, options) else { return nil }
        return UIImage(cgImage: cg)
    }

    private func decode(_ data: Data, maxPixel: CGFloat) -> UIImage? {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent(Hash.fnv(String(data.count)) + ".tmp")
        do {
            try data.write(to: tmp, options: .atomic)
            defer { try? FileManager.default.removeItem(at: tmp) }
            return downsample(path: tmp.path, maxPixel: maxPixel)
        } catch {
            return nil
        }
    }
}

/// 轻量 FNV-1a 哈希（文件名用）
enum Hash {
    static func fnv(_ s: String) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 {
            h ^= UInt64(b)
            h = h &* 0x100000001b3
        }
        return String(h, radix: 16)
    }
}
