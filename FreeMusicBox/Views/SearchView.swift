import SwiftUI

/// 搜索页：搜索框 + 热搜词 + 结果列表（分页）。
struct SearchView: View {
    @EnvironmentObject var player: PlayerManager
    @State private var keyword = ""
    @State private var all: [Song] = []
    @State private var page = 1
    @State private var loading = false
    @State private var searched = false
    @State private var errorMsg = ""
    @State private var hot: [String] = []

    private let pageSize = 12

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    searchBox
                    if !searched {
                        hotSection
                    } else {
                        resultSection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("free音乐盒")
        }
        .onAppear {
            if hot.isEmpty {
                Task.detached(priority: .utility) {
                    let list = Api.hotKeywords()
                    await MainActor.run { self.hot = list }
                }
            }
        }
    }

    // MARK: 搜索框

    private var searchBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("免费收听全网歌曲")
                .font(.system(size: 13))
                .foregroundColor(Color(white: 0.55))

            HStack(spacing: 10) {
                TextField("输入歌曲名、歌手或专辑", text: $keyword)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 24)
                            .fill(Color(white: 0.11))
                            .overlay(
                                RoundedRectangle(cornerRadius: 24)
                                    .stroke(Color(white: 0.2), lineWidth: 1)
                            )
                    )
                    .onSubmit { submit() }

                Button("搜索") { submit() }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(.white))
            }
        }
    }

    private func submit() {
        let k = keyword.trimmingCharacters(in: .whitespaces)
        guard !k.isEmpty, !loading else { return }
        loading = true
        errorMsg = ""
        searched = true
        page = 1
        all = []
        Task {
            do {
                let list = try await Api.search(k, 60)
                await MainActor.run {
                    self.all = list
                    self.loading = false
                    if list.isEmpty { self.errorMsg = "没搜到这首歌，换个关键词试试" }
                }
            } catch {
                await MainActor.run {
                    self.loading = false
                    self.errorMsg = (error as? ApiError)?.errorDescription ?? "搜索失败，请检查网络后再试"
                }
            }
        }
    }

    // MARK: 热搜

    private var hotSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("热门搜索")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                Spacer()
                Text("网易云热搜")
                    .font(.system(size: 11))
                    .foregroundColor(Color(white: 0.45))
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
                ForEach(hot, id: \.self) { word in
                    Button {
                        keyword = word
                        submit()
                    } label: {
                        Text(word)
                            .font(.system(size: 13))
                            .foregroundColor(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(Capsule().fill(Color(white: 0.11)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: 结果

    private var resultSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("搜索结果")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                Spacer()
                if !all.isEmpty {
                    Text("共 \(all.count) 首")
                        .font(.system(size: 12))
                        .foregroundColor(Color(white: 0.5))
                    Button("关闭") {
                        searched = false
                        all = []
                        errorMsg = ""
                    }
                    .font(.system(size: 12))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color(white: 0.12)))
                    .buttonStyle(.plain)
                }
            }

            if loading {
                HStack(spacing: 10) {
                    ProgressView().tint(.white)
                    Text("正在搜索歌曲，请保持网络通畅")
                        .font(.system(size: 12))
                        .foregroundColor(Color(white: 0.6))
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 30)
            } else if !errorMsg.isEmpty {
                Text(errorMsg)
                    .font(.system(size: 13))
                    .foregroundColor(Color(white: 0.6))
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 30)
            }

            let start = 0
            let end = min(page * pageSize, all.count)
            if !all.isEmpty {
                ForEach(start..<end, id: \.self) { i in
                    SongRowView(song: all[i], index: i + 1) {
                        self.player.setQueue(self.all, startAt: i, from: "搜索：" + (self.all[i].keyword.isEmpty ? self.all[i].name : self.all[i].keyword))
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
    }
}
