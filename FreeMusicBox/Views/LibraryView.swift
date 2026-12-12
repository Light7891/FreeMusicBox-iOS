import SwiftUI

/// 音乐库：收藏 / 历史 / 下载 三个分段。
struct LibraryView: View {
    @EnvironmentObject var player: PlayerManager
    @EnvironmentObject var store: LibraryStore

    @State private var segment = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("", selection: $segment) {
                        Text("收藏（\(store.favorites.count)）").tag(0)
                        Text("历史（\(store.history.count)）").tag(1)
                        Text("下载（\(store.downloads.count)）").tag(2)
                    }
                    .pickerStyle(.segmented)

                    switch segment {
                    case 0: favList
                    case 1: historyList
                    default: downloadList
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("音乐")
        }
    }

    // MARK: 收藏

    @ViewBuilder
    private var favList: some View {
        if store.favorites.isEmpty {
            emptyTip("还没有收藏，播放页点「收藏」就能存到这里")
        } else {
            ForEach(Array(store.favorites.enumerated()), id: \.offset) { i, s in
                SongRowView(song: s, index: i + 1) {
                    self.player.setQueue(self.store.favorites, startAt: i, from: "收藏")
                }
                .contextMenu {
                    Button(role: .destructive) {
                        self.store.removeFavorite(s)
                    } label: {
                        Label("取消收藏", systemImage: "heart.slash")
                    }
                }
            }
            clearButton("清空收藏") { store.clearFavorites() }
        }
    }

    // MARK: 历史

    @ViewBuilder
    private var historyList: some View {
        if store.history.isEmpty {
            emptyTip("还没有播放记录")
        } else {
            ForEach(Array(store.history.enumerated()), id: \.offset) { i, s in
                SongRowView(song: s, index: i + 1) {
                    self.player.setQueue(self.store.history, startAt: i, from: "历史")
                }
            }
            clearButton("清空播放历史") { store.clearHistory() }
        }
    }

    // MARK: 下载

    @ViewBuilder
    private var downloadList: some View {
        if store.downloads.isEmpty {
            emptyTip("还没有下载歌曲，播放页点「下载」保存到本地")
        } else {
            ForEach(store.downloads) { rec in
                SongRowView(song: rec.song) {
                    self.player.setQueue([rec.song], startAt: 0, from: "下载")
                }
                .contextMenu {
                    Button(role: .destructive) {
                        DownloadManager.shared.delete(rec)
                    } label: {
                        Label("删除本地文件", systemImage: "trash")
                    }
                }
            }
            clearButton("清空下载记录（保留文件）") {
                store.clearDownloads()
            }
        }
    }

    // MARK: 通用

    private func emptyTip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundColor(Color(white: 0.55))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 50)
    }

    private func clearButton(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(role: .destructive, action: action) {
            Text(title)
                .font(.system(size: 13))
                .foregroundColor(Color(white: 0.7))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.1)))
        }
        .buttonStyle(.plain)
        .padding(.top, 4)
    }
}
