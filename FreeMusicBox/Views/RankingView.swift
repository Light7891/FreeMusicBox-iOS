import SwiftUI

/// 排行榜页：榜单切换 + 歌曲列表（分页）。
struct RankingView: View {
    @EnvironmentObject var player: PlayerManager
    @State private var chart = 0
    @State private var all: [Song] = []
    @State private var page = 1
    @State private var loading = false
    @State private var errorMsg = ""

    private let pageSize = 15

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    chartPicker
                    statRow
                    content
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("排行榜")
        }
        .onAppear {
            if all.isEmpty && !loading {
                load()
            }
        }
    }

    private var chartPicker: some View {
        HStack(spacing: 8) {
            ForEach(Netease.CHART_NAMES.indices, id: \.self) { i in
                Button {
                    guard i != chart else { return }
                    chart = i
                    all = []
                    page = 1
                    errorMsg = ""
                    load()
                } label: {
                    Text(Netease.CHART_NAMES[i])
                        .font(.system(size: 13, weight: i == chart ? .semibold : .regular))
                        .foregroundColor(i == chart ? .black : .white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(
                            Capsule().fill(i == chart ? .white : Color(white: 0.11))
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var statRow: some View {
        HStack {
            Text(Netease.CHART_NAMES[chart])
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
            Spacer()
            if !all.isEmpty {
                Text("共 \(all.count) 首")
                    .font(.system(size: 12))
                    .foregroundColor(Color(white: 0.5))
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if loading {
            HStack(spacing: 10) {
                ProgressView().tint(.white)
                Text("正在获取榜单…")
                    .font(.system(size: 12))
                    .foregroundColor(Color(white: 0.6))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
        } else if !errorMsg.isEmpty {
            VStack(spacing: 12) {
                Text(errorMsg)
                    .font(.system(size: 13))
                    .foregroundColor(Color(white: 0.6))
                Button {
                    load()
                } label: {
                    Text("重试")
                        .font(.system(size: 13))
                        .foregroundColor(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color(white: 0.14)))
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
        } else {
            let end = min(page * pageSize, all.count)
            ForEach(0..<end, id: \.self) { i in
                SongRowView(song: all[i], index: i + 1) {
                    self.player.setQueue(self.all, startAt: i, from: "排行榜·" + Netease.CHART_NAMES[self.chart])
                }
            }
            if end < all.count {
                Button {
                    withAnimation { page += 1 }
                } label: {
                    Text("下一页（还有 \(all.count - end) 首）")
                        .font(.system(size: 13))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.11)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func load() {
        loading = true
        errorMsg = ""
        Task {
            do {
                let list = try await Netease.chart(self.chart)
                await MainActor.run {
                    self.all = list
                    self.loading = false
                    if list.isEmpty { self.errorMsg = "榜单获取失败，接口可能暂时不稳" }
                }
            } catch {
                await MainActor.run {
                    self.loading = false
                    self.errorMsg = (error as? ApiError)?.errorDescription ?? "榜单获取失败，请检查网络"
                }
            }
        }
    }
}
