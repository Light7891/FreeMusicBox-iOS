import SwiftUI

/// 迷你播放条：封面 + 歌名 + 播放/暂停。点击展开播放页。
struct MiniPlayerBar: View {
    @EnvironmentObject var player: PlayerManager
    var onTap: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            CoverImage(url: coverURL, side: 44, radius: 10)

            VStack(alignment: .leading, spacing: 2) {
                Text(player.current?.name ?? "")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundColor(Color(white: 0.62))
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button {
                player.toggle()
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            Color(red: 0.05, green: 0.05, blue: 0.05)
                .overlay(Rectangle().fill(Color(white: 0.12)).frame(height: 1), alignment: .top)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }

    private var coverURL: String {
        guard let s = player.current else { return "" }
        return s.coverPath.isEmpty ? s.image : s.coverPath
    }

    private var subtitle: String {
        guard let s = player.current else { return "" }
        if player.isPreparing { return "正在加载音源…" }
        return s.artist.isEmpty ? "未知歌手" : s.artist
    }
}
