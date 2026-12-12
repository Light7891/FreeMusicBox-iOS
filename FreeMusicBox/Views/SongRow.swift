import SwiftUI

/// 异步封面图：内存/磁盘缓存 + 后台缩略图解码，圆角裁切。
struct CoverImage: View {
    let url: String
    var side: CGFloat = 44
    var radius: CGFloat = 10
    var placeholderIcon = "music.note"

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: radius)
                .fill(Color(white: 0.11))
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: placeholderIcon)
                    .font(.system(size: side * 0.4))
                    .foregroundColor(.white.opacity(0.18))
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: radius))
        .task(id: url) {
            image = await ImageLoader.shared.image(for: url, maxPixel: max(side * 3, 220))
        }
    }
}

/// 歌曲行（搜索/排行/收藏/历史/下载共用）。
/// 当前行按真实播放状态显示图标：播放中=暂停键，暂停/加载=播放键；
/// 点当前行 = 暂停/继续（不再从头重放）。
struct SongRowView: View {
    @EnvironmentObject var player: PlayerManager
    let song: Song
    var index: Int? = nil
    var onPlay: () -> Void

    private var isCurrent: Bool {
        guard let cur = player.current else { return false }
        return Song.matches(cur, song)
    }

    private var isPlayingNow: Bool { isCurrent && player.isPlaying }

    var body: some View {
        HStack(spacing: 12) {
            if let index {
                Text(String(format: "%02d", index))
                    .font(.system(size: 12, weight: isCurrent ? .bold : .regular))
                    .foregroundColor(isCurrent ? accent : Color(white: 0.36))
                    .frame(width: 28)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(song.name)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(isCurrent ? accent : .white)
                    .lineLimit(1)
                Text(song.subtitleLine)
                    .font(.system(size: 11.5))
                    .foregroundColor(Color(white: 0.62))
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Image(systemName: isPlayingNow ? "pause.fill" : "play.fill")
                .font(.system(size: 15))
                .foregroundColor(isCurrent ? accent : Color(white: 0.5))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(white: 0.1))
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Color(white: 0.14), lineWidth: 1)
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            if isCurrent {
                player.toggle()
            } else {
                onPlay()
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isPlayingNow ? "暂停 \(song.name)" : "播放 \(song.name)")
    }

    private var accent: Color { Color(red: 0.976, green: 0.259, blue: 0.322) }
}
