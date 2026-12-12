import SwiftUI
import MediaPlayer

/// 播放页：封面 + 信息 + 进度 + 控制 + 收藏/下载/歌词/队列。
/// iPad 上内容居中限宽，横竖屏都舒服。
struct PlayerView: View {
    @EnvironmentObject var player: PlayerManager
    @EnvironmentObject var store: LibraryStore

    @State private var dragging = false
    @State private var dragMs = 0
    @State private var showLyrics = false
    @State private var showQueue = false
    @State private var showVolume = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    coverSection
                    infoSection
                    progressSection
                    controlSection
                    actionSection
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 30)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("播放")
            .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(isPresented: $showLyrics) {
            LyricsSheet()
        }
        .sheet(isPresented: $showQueue) {
            QueueSheet()
        }
        .sheet(isPresented: $showVolume) {
            VolumeSheet()
        }
    }

    // MARK: 封面

    private var coverSection: some View {
        ZStack {
            if let s = player.current {
                CoverImage(url: s.coverPath.isEmpty ? s.image : s.coverPath,
                           side: 276, radius: 18)
                    .shadow(color: .white.opacity(0.06), radius: 30)
            } else {
                RoundedRectangle(cornerRadius: 18)
                    .fill(Color(white: 0.09))
                    .frame(width: 276, height: 276)
                    .overlay(
                        Image(systemName: "music.note")
                            .font(.system(size: 64))
                            .foregroundColor(.white.opacity(0.12))
                    )
            }
        }
        .padding(.top, 8)
    }

    // MARK: 信息

    private var infoSection: some View {
        VStack(spacing: 6) {
            Text(player.current?.name ?? "还没有开始播放")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(.white)
                .lineLimit(1)
            Text(player.current?.subtitleLine ?? "搜索一首歌开始听")
                .font(.system(size: 13))
                .foregroundColor(Color(white: 0.62))
                .lineLimit(1)
            if !player.status.isEmpty {
                Text(player.status)
                    .font(.system(size: 11.5))
                    .foregroundColor(Color(white: 0.7))
                    .lineLimit(1)
            }
        }
    }

    // MARK: 进度

    private var progressSection: some View {
        VStack(spacing: 6) {
            Slider(
                value: Binding(
                    get: { dragging ? Double(dragMs) : Double(player.positionMs) },
                    set: { dragMs = Int($0) }
                ),
                in: 0...Double(max(player.durationMs, 1000)),
                onEditingChanged: { editing in
                    dragging = editing
                    if !editing {
                        player.seek(to: dragMs)
                    }
                }
            )
            .tint(.white)

            HStack {
                Text(timeString(dragging ? dragMs : player.positionMs))
                Spacer()
                Text(timeString(player.durationMs))
            }
            .font(.system(size: 11))
            .foregroundColor(Color(white: 0.62))
            .monospacedDigit()
        }
    }

    // MARK: 控制

    private var controlSection: some View {
        HStack(spacing: 28) {
            Button {
                player.loop.toggle()
            } label: {
                Image(systemName: player.loop ? "repeat.1" : "repeat")
                    .font(.system(size: 18))
                    .foregroundColor(player.loop ? accent : Color(white: 0.62))
            }
            .accessibilityLabel("单曲循环")

            Button { player.prev() } label: {
                Image(systemName: "backward.fill").font(.system(size: 24))
            }
            .accessibilityLabel("上一首")

            Button { player.toggle() } label: {
                ZStack {
                    Circle().fill(.white).frame(width: 64, height: 64)
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundColor(.black)
                }
            }
            .accessibilityLabel(player.isPlaying ? "暂停" : "播放")

            Button { player.next() } label: {
                Image(systemName: "forward.fill").font(.system(size: 24))
            }
            .accessibilityLabel("下一首")

            Button { showQueue = true } label: {
                Image(systemName: "list.bullet").font(.system(size: 18))
            }
            .accessibilityLabel("播放列表")
        }
        .foregroundColor(.white)
        .frame(maxWidth: .infinity)
    }

    // MARK: 动作

    private var actionSection: some View {
        HStack(spacing: 14) {
            actionButton(
                icon: isFav ? "heart.fill" : "heart",
                label: isFav ? "已收藏" : "收藏",
                active: isFav
            ) {
                guard let s = player.current else { return }
                store.toggleFavorite(s)
            }

            actionButton(icon: "arrow.down.circle", label: "下载") {
                guard let s = player.current else { return }
                DownloadManager.shared.start(song: s)
            }

            actionButton(icon: "text.quote", label: "歌词") {
                player.hydrateLyrics()
                showLyrics = true
            }

            actionButton(icon: "speaker.wave.2", label: "音量") {
                showVolume = true
            }
        }
    }

    private var isFav: Bool {
        guard let s = player.current else { return false }
        return store.isFavorite(s)
    }

    private func actionButton(icon: String, label: String, active: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 19))
                Text(label).font(.system(size: 10.5))
            }
            .foregroundColor(active ? accent : Color(white: 0.8))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.1)))
        }
        .buttonStyle(.plain)
    }

    private func timeString(_ ms: Int) -> String {
        let total = max(0, ms / 1000)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private var accent: Color { Color(red: 0.976, green: 0.259, blue: 0.322) }
}

// MARK: - 歌词面板

private struct LyricsSheet: View {
    @EnvironmentObject var player: PlayerManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            LyricsView(lrc: player.current?.lyrics ?? "") { ms in
                player.seek(to: ms)
            }
            .background(Color(white: 0.05).ignoresSafeArea())
            .navigationTitle(player.current?.name ?? "歌词")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}

// MARK: - 队列面板

private struct QueueSheet: View {
    @EnvironmentObject var player: PlayerManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 6) {
                        if player.queue.isEmpty {
                            Text("播放列表是空的")
                                .font(.system(size: 13))
                                .foregroundColor(Color(white: 0.55))
                                .padding(.vertical, 40)
                        }
                        ForEach(Array(player.queue.enumerated()), id: \.offset) { i, s in
                            SongRowView(song: s) {
                                player.playAt(i)
                                dismiss()
                            }
                            .id(i)
                        }
                    }
                    .padding(16)
                }
                .onAppear {
                    if player.index >= 0 {
                        proxy.scrollTo(player.index, anchor: .center)
                    }
                }
            }
            .background(Color(white: 0.05).ignoresSafeArea())
            .navigationTitle("播放列表（\(player.queue.count)）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}

// MARK: - 系统音量面板

private struct VolumeSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 18) {
            Text("音量")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
            SystemVolumeView()
                .frame(height: 40)
            Text("也可以用手机侧边音量键调节")
                .font(.system(size: 11))
                .foregroundColor(Color(white: 0.5))
            Button("关闭") { dismiss() }
                .font(.system(size: 14))
                .foregroundColor(.white)
                .padding(.horizontal, 28)
                .padding(.vertical, 10)
                .background(Capsule().fill(Color(white: 0.16)))
        }
        .padding(28)
        .frame(maxWidth: .infinity)
        .background(Color(white: 0.07).ignoresSafeArea())
        .presentationDetents([.height(220)])
    }
}

/// 包一层系统的 MPVolumeView（iOS 没有直接设置系统音量的公开 API）
struct SystemVolumeView: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let v = MPVolumeView()
        v.backgroundColor = .clear
        return v
    }

    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}
