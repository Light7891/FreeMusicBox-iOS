import SwiftUI

/// LRC 歌词解析 + 滚动跟随高亮 + 点击跳转
struct LyricsView: View {
    @EnvironmentObject var player: PlayerManager
    let lrc: String
    var onSeek: (Int) -> Void = { _ in }

    var body: some View {
        let lines = LyricsParser.parse(lrc)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    if lines.isEmpty {
                        Text("暂无歌词")
                            .font(.system(size: 13))
                            .foregroundColor(Color(white: 0.5))
                            .padding(.vertical, 40)
                    }
                    ForEach(Array(lines.enumerated()), id: \.offset) { idx, line in
                        let isCur = LyricsParser.currentIndex(lines, ms: player.positionMs) == idx
                        Text(line.text.isEmpty ? " " : line.text)
                            .font(.system(size: isCur ? 17 : 15, weight: isCur ? .semibold : .regular))
                            .foregroundColor(isCur ? .white : Color(white: 0.62))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .id(idx)
                            .onTapGesture { onSeek(line.ms) }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .onChange(of: player.positionMs) { ms in
                let idx = LyricsParser.currentIndex(lines, ms: ms)
                withAnimation(.easeOut(duration: 0.25)) {
                    proxy.scrollTo(idx, anchor: .center)
                }
            }
        }
    }
}

struct LyricLine: Hashable {
    var ms: Int
    var text: String
}

enum LyricsParser {
    static func parse(_ lrc: String) -> [LyricLine] {
        var out: [LyricLine] = []
        // [mm:ss.xx] / [mm:ss] / [mm:ss.xxx]
        guard let re = try? NSRegularExpression(pattern: "\\[(\\d{1,2}):(\\d{2})(?:\\.(\\d{1,3}))?\\]") else {
            return []
        }
        for rawLine in lrc.components(separatedBy: .newlines) {
            let ns = rawLine as NSString
            let matches = re.matches(in: rawLine, range: NSRange(location: 0, length: ns.length))
            guard !matches.isEmpty else { continue }
            let text = re.stringByReplacingMatches(
                in: rawLine, range: NSRange(location: 0, length: ns.length), withTemplate: ""
            ).trimmingCharacters(in: .whitespaces)

            for m in matches {
                let mm = Int(ns.substring(with: m.range(at: 1))) ?? 0
                let ss = Int(ns.substring(with: m.range(at: 2))) ?? 0
                var frac = 0
                if m.range(at: 3).location != NSNotFound {
                    let f = ns.substring(with: m.range(at: 3))
                    let padded = f.padding(toLength: 3, withPad: "0", startingAt: 0)
                    frac = Int(padded) ?? 0
                }
                out.append(LyricLine(ms: mm * 60_000 + ss * 1000 + frac, text: text))
            }
        }
        return out.sorted { $0.ms < $1.ms }
    }

    static func currentIndex(_ lines: [LyricLine], ms: Int) -> Int {
        var idx = -1
        for (i, line) in lines.enumerated() {
            if line.ms <= ms { idx = i } else { break }
        }
        return max(0, idx)
    }
}
