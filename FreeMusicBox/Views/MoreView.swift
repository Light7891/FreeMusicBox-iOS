import SwiftUI

/// 我的：关于 / 缓存清理 / 网络诊断。
struct MoreView: View {
    @EnvironmentObject var store: LibraryStore

    @State private var cacheMsg = ""
    @State private var diagLines: [String] = []
    @State private var diagRunning = false
    @State private var showDiag = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    brandCard

                    Text("使用提示")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                    tipCard(
                        "免费收听全网歌曲\n优先酷我线路，网易云免费链路做备选\n支持后台播放、锁屏控制、下载到本地\n遇到失败可点「网络诊断」看看是哪条线路不通"
                    )

                    Text("工具")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)

                    actionRow(icon: "trash", title: "清理缓存", subtitle: "封面、歌词元信息") {
                        clearCache()
                    }
                    actionRow(icon: "stethoscope", title: "网络诊断", subtitle: "检查各线路是否可用") {
                        showDiag = true
                        runDiag()
                    }

                    if !cacheMsg.isEmpty {
                        Text(cacheMsg)
                            .font(.system(size: 12))
                            .foregroundColor(Color(white: 0.62))
                    }

                    Text("版本 1.0（iOS/iPadOS 通用版）\n与 Android 版同源接口逻辑，SwiftUI + AVPlayer 实现")
                        .font(.system(size: 11))
                        .foregroundColor(Color(white: 0.42))
                        .padding(.top, 8)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("我的")
        }
        .sheet(isPresented: $showDiag) {
            diagSheet
        }
    }

    private var brandCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("free音乐盒")
                .font(.system(size: 28, weight: .bold))
                .foregroundColor(.white)
            Text("免费收听全网歌曲 · iOS/iPadOS 版")
                .font(.system(size: 13))
                .foregroundColor(Color(white: 0.62))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color(white: 0.09)))
    }

    private func tipCard(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12.5))
            .foregroundColor(Color(white: 0.72))
            .lineSpacing(5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.09)))
    }

    private func actionRow(icon: String, title: String, subtitle: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 17))
                    .foregroundColor(.white)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.white)
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(Color(white: 0.55))
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12))
                    .foregroundColor(Color(white: 0.4))
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.09)))
        }
        .buttonStyle(.plain)
    }

    private var diagSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(diagLines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 12))
                            .foregroundColor(Color(white: 0.82))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if diagRunning {
                        HStack(spacing: 8) {
                            ProgressView().tint(.white)
                            Text("检测中…")
                                .font(.system(size: 12))
                                .foregroundColor(Color(white: 0.6))
                        }
                    }
                }
                .padding(16)
            }
            .background(Color(white: 0.05).ignoresSafeArea())
            .navigationTitle("网络诊断")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { showDiag = false }
                }
            }
        }
    }

    // MARK: 行为

    private func clearCache() {
        cacheMsg = "正在清理缓存…"
        Task { @MainActor in
            let files = await store.clearAllCache()
            self.cacheMsg = files > 0 ? "已清理缓存（\(files) 个封面文件）" : "没有需要清理的缓存"
        }
    }

    private func runDiag() {
        diagRunning = true
        diagLines = []
        Task {
            await diag("网络状态", ok: Api.hasNetwork(), detail: Api.hasNetwork() ? "有网" : "无网")
            let ips = Api.resolveHostIPs()
            await diag("DNS 解析主域名", ok: !ips.isEmpty, detail: ips.isEmpty ? "没解析到 IP（可能被劫持）" : ips.prefix(3).joined(separator: ", "))

            let directOK = await Api.probe("http://www.youhaoyu.top/freemusic.php?msg=test&g=1")
            await diag("主接口直连", ok: directOK, detail: directOK ? "正常" : "不通")

            let doh = Api.dohIPs()
            await diag("DoH 备用解析", ok: !doh.isEmpty, detail: doh.isEmpty ? "没有备用 IP" : doh.prefix(3).joined(separator: ", "))

            let kuwo = await Api.probe("https://img1.kuwo.cn/star/upload/25/66/1362971937.jpg")
            await diag("酷我图片/CDN", ok: kuwo, detail: kuwo ? "正常" : "不通")

            await MainActor.run {
                self.diagLines.append("")
                self.diagLines.append("结论：全部 ✅ 说明网络正常；若播放仍失败，是接口暂时不稳，稍后重试。")
                self.diagRunning = false
            }
        }
    }

    private func diag(_ name: String, ok: Bool, detail: String) async {
        await MainActor.run {
            self.diagLines.append((ok ? "✅ " : "❌ ") + name + "：" + detail)
        }
    }
}
