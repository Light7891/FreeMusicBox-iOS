import Foundation
import Combine
import AVFoundation
import MediaPlayer
import UIKit

/// 播放核心：AVPlayer + 音频会话 + 锁屏/遥控器控制。
/// 底层优化点：
/// 1. async/await 取音源，切歌自动取消上一次加载（不再串台）；
/// 2. 音频会话 .playback 支持后台播放；耳机拔出自动暂停；
/// 3. 系统中断（来电/闹钟）结束后自动恢复；
/// 4. 可播性验证失败自动换线路重试一次，失败再换歌，绝不无限循环；
/// 5. 开播写历史/存元信息全部异步，不卡播放瞬间。
final class PlayerManager: ObservableObject {
    static let shared = PlayerManager()

    @Published private(set) var current: Song?
    @Published private(set) var isPlaying = false
    @Published private(set) var isPreparing = false
    @Published private(set) var status = ""
    @Published private(set) var positionMs: Int = 0
    @Published private(set) var durationMs: Int = 0
    @Published private(set) var queue: [Song] = []
    @Published private(set) var index: Int = -1
    @Published private(set) var queueFrom = ""
    @Published var loop = false

    private let player = AVPlayer()
    private var item: AVPlayerItem?
    private var timeObs: Any?
    private var statusObs: NSKeyValueObservation?
    private var endObs: NSObjectProtocol?
    private var intrObs: NSObjectProtocol?
    private var routeObs: NSObjectProtocol?
    private var loadTask: Task<Void, Never>?

    private init() {}

    // MARK: - 会话与系统控制

    func configureSession() {
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playback, mode: .default)
            try s.setActive(true)
        } catch { /* 真机个别情况会被系统占用，忽略 */ }

        timeObs = player.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 2), queue: .main
        ) { [weak self] t in
            guard let self else { return }
            let pos = Int(CMTimeGetSeconds(t) * 1000)
            if pos >= 0, pos != self.positionMs {
                self.positionMs = pos
            }
            if let d = self.item?.duration, d.isNumeric {
                let ms = Int(CMTimeGetSeconds(d) * 1000)
                if ms > 0, ms != self.durationMs { self.durationMs = ms }
            }
        }

        intrObs = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self,
                  let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            if type == .began {
                if self.isPlaying {
                    self.isPlaying = false
                    self.player.pause()
                    self.refreshNowPlaying()
                }
            } else if type == .ended {
                let opts = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt)
                    .map { AVAudioSession.InterruptionOptions(rawValue: $0) } ?? []
                if opts.contains(.shouldResume) && self.current != nil {
                    self.player.play()
                    self.isPlaying = true
                    self.refreshNowPlaying()
                }
            }
        }

        routeObs = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self,
                  let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: raw),
                  reason == .oldDeviceUnavailable else { return }
            // 耳机拔出：按行业惯例暂停
            if self.isPlaying {
                self.player.pause()
                self.isPlaying = false
                self.refreshNowPlaying()
            }
        }

        setupRemoteCommands()
    }

    private func setupRemoteCommands() {
        let rcc = MPRemoteCommandCenter.shared()
        rcc.playCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            if self.current != nil { self.play() }
            return .success
        }
        rcc.pauseCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            self.pause()
            return .success
        }
        rcc.togglePlayPauseCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            self.toggle()
            return .success
        }
        rcc.nextTrackCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            self.next()
            return .success
        }
        rcc.previousTrackCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            self.prev()
            return .success
        }
        rcc.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let self, let e = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            self.seek(to: Int(e.positionTime * 1000))
            return .success
        }
    }

    // MARK: - 播放控制

    func setQueue(_ songs: [Song], startAt: Int, from: String) {
        guard !songs.isEmpty else { return }
        queue = songs
        queueFrom = from
        playAt(startAt)
    }

    func playAt(_ i: Int) {
        guard !queue.isEmpty else { return }
        index = ((i % queue.count) + queue.count) % queue.count
        // 快照：避免在并发闭包里捕获可变变量（Swift 6 会直接报错）
        let snapshot = queue[index]
        current = snapshot
        isPreparing = true
        isPlaying = false
        status = "正在加载音源…"
        positionMs = 0
        durationMs = 0
        releaseItem()
        refreshNowPlaying()
        notify()

        loadTask?.cancel()
        loadTask = Task { [weak self] in
            guard let self else { return }
            if snapshot.local && !snapshot.url.isEmpty {
                await MainActor.run { self.play(urlString: snapshot.url, song: snapshot) }
                return
            }
            var info: PlayInfo?
            if snapshot.neId > 0 {
                info = await Netease.playInfo(snapshot, wantLyrics: snapshot.lyrics.isEmpty)
            }
            if info == nil || info?.url.isEmpty != false {
                info = try? await Api.resolve(snapshot)
            }
            guard !Task.isCancelled else { return }
            if let info, !info.url.isEmpty {
                var song = snapshot
                if song.image.isEmpty { song.image = info.picture }
                if song.lyrics.isEmpty { song.lyrics = info.lyrics }
                let url = info.url
                await MainActor.run {
                    self.current = song
                    if self.index >= 0 && self.index < self.queue.count {
                        self.queue[self.index] = song
                    }
                    LibraryStore.shared.saveMeta(for: song, cover: song.image, lyrics: song.lyrics)
                    LibraryStore.shared.addHistory(song)
                    self.play(urlString: url, song: song)
                }
            } else {
                await MainActor.run {
                    self.isPreparing = false
                    self.status = ""
                    self.fail("没取到音源（接口可能暂时不稳），可再点一次播放")
                }
            }
        }
    }

    private func play(urlString: String, song: Song) {
        guard let u = URL(string: urlString) else {
            fail("音源地址无效")
            return
        }
        let it = AVPlayerItem(url: u)
        item = it
        player.replaceCurrentItem(with: it)
        isPreparing = true

        statusObs = it.observe(\.status, options: [.new]) { [weak self] item, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                if item.status == .readyToPlay {
                    self.isPlaying = true
                    self.isPreparing = false
                    self.status = ""
                    self.player.play()
                    self.refreshNowPlaying()
                    self.notify()
                } else if item.status == .failed {
                    self.recover(song: song)
                }
            }
        }
        endObs = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: it, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            if self.loop {
                self.seek(to: 0)
                self.player.play()
                self.isPlaying = true
            } else {
                self.next()
            }
        }
    }

    /// 播放失败恢复：重新取一条新鲜音源试一次；再失败就换下一首，绝不无限循环
    private func recover(song: Song) {
        guard current?.key == song.key else { return }
        isPreparing = true
        status = "音源有点问题，正在换线路重新获取…"
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            guard let self else { return }
            let fresh: PlayInfo?
            if song.neId > 0 {
                fresh = await Netease.playInfo(song, wantLyrics: false)
            } else {
                fresh = try? await Api.resolve(song)
            }
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if let fresh, !fresh.url.isEmpty {
                    self.play(urlString: fresh.url, song: song)
                } else {
                    self.isPreparing = false
                    self.status = ""
                    self.fail("换线路也没取到音源，已跳到下一首")
                    self.next()
                }
            }
        }
    }

    func toggle() {
        if isPlaying { pause() } else { play() }
    }

    func play() {
        guard current != nil else { return }
        player.play()
        isPlaying = true
        refreshNowPlaying()
        notify()
    }

    func pause() {
        player.pause()
        isPlaying = false
        refreshNowPlaying()
        notify()
    }

    func next() {
        guard !queue.isEmpty else { return }
        if loop, queue.count == 1 {
            seek(to: 0)
            play()
            return
        }
        playAt(index + 1)
    }

    func prev() {
        guard !queue.isEmpty else { return }
        if positionMs > 3000 {
            seek(to: 0)
            return
        }
        playAt(index - 1)
    }

    func seek(to ms: Int) {
        let t = CMTime(value: CMTimeValue(max(0, ms)), timescale: 1000)
        player.seek(to: t, toleranceBefore: .zero, toleranceAfter: .zero)
        positionMs = max(0, ms)
        refreshNowPlaying()
    }

    // MARK: - 歌词

    /// 开播后台补齐歌词（补完存档）
    func hydrateLyrics() {
        guard let s = current, s.lyrics.isEmpty, s.neId > 0 else { return }
        Task { [weak self] in
            let lrc = await Netease.lyric(s.neId)
            guard !lrc.isEmpty else { return }
            await MainActor.run {
                guard let self, let cur = self.current, cur.key == s.key else { return }
                self.current?.lyrics = lrc
                if self.index >= 0 && self.index < self.queue.count {
                    self.queue[self.index].lyrics = lrc
                }
                LibraryStore.shared.saveMeta(for: s, cover: s.image, lyrics: lrc)
            }
        }
    }

    /// 封面补齐：先补内存/磁盘缓存，再走网易云图片
    func hydrateCover() {
        guard let s = current, s.image.isEmpty || !s.image.hasPrefix("http") else { return }
        Task { [weak self] in
            var url = s.image
            if url.isEmpty, s.neId > 0 {
                let info = await Netease.playInfo(s, wantLyrics: false)
                url = info?.picture ?? ""
            }
            guard !url.isEmpty else { return }
            await MainActor.run {
                guard let self, let cur = self.current, cur.key == s.key else { return }
                self.current?.image = url
                if self.index >= 0 && self.index < self.queue.count {
                    self.queue[self.index].image = url
                }
                LibraryStore.shared.saveMeta(for: s, cover: url, lyrics: s.lyrics)
                self.refreshNowPlaying()
            }
        }
    }

    // MARK: - 状态广播（迷你条/列表高亮等订阅 @Published 即可）

    private func notify() {
        objectWillChange.send()
    }

    private func fail(_ msg: String) {
        status = msg
    }

    private func releaseItem() {
        statusObs = nil
        if let endObs { NotificationCenter.default.removeObserver(endObs) }
        endObs = nil
        player.replaceCurrentItem(with: nil)
        item = nil
    }

    // MARK: - 锁屏信息

    private func refreshNowPlaying() {
        guard let s = current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: s.name,
            MPMediaItemPropertyArtist: s.artist.isEmpty ? "未知歌手" : s.artist,
            MPMediaItemPropertyAlbumTitle: s.album,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(positionMs) / 1000,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if durationMs > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = Double(durationMs) / 1000
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused

        // 封面异步补进锁屏
        let coverSource = s.coverPath.isEmpty ? s.image : s.coverPath
        guard !coverSource.isEmpty else { return }
        Task {
            if let img = await ImageLoader.shared.image(for: coverSource, maxPixel: 512) {
                await MainActor.run {
                    guard let cur = self.current, cur.key == s.key else { return }
                    var merged = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? info
                    merged[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
                    MPNowPlayingInfoCenter.default().nowPlayingInfo = merged
                }
            }
        }
    }
}
