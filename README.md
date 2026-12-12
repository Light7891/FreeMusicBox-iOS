# free音乐盒 iOS/iPadOS 版（SwiftUI 工程）

与 Android 版同源的「free音乐盒」iPhone / iPad 通用版。SwiftUI + AVPlayer 实现，
一套代码自适应 iPhone 与 iPad（iPad 为侧边栏 + 详情的分栏布局）。

> 仅实现免费公开链路（酷我主接口 + 网易云免费接口），不含登录解锁、绕过付费。

## 功能

- **搜索**：歌曲名/歌手/专辑搜索，主接口优先、失败自动切网易云兜底；热搜词；分页
- **排行榜**：热歌/新歌/原创/飙升四榜（网易云），分页
- **播放**：播放/暂停/上一首/下一首/进度拖动/单曲循环/播放列表；点当前行=暂停或继续
- **歌词**：LRC 解析、滚动跟随高亮、点击歌词跳转
- **收藏 / 历史**：历史保留 200 首
- **下载**：保存到 App 文档目录（文件 App 可见），记录封面与歌词
- **后台播放**：锁屏封面/歌名/进度、耳机线控、来电中断自动恢复、拔耳机自动暂停
- **我的**：清理缓存、网络诊断（DNS / 主接口 / DoH / CDN 逐条检测）


## 打包 ipa（重点）

本仓库已配好 **GitHub Actions 自动出包**：推到 main 即自动构建，产出的
`FreeMusicBox-unsigned.ipa` 会挂到 **Releases** 页（手机浏览器直接下载）。
其他出包路径详见 [SIGNING.md](SIGNING.md)：

- **没有 Mac**：下载 Releases 里的未签名 ipa → 用爱思助手 / Sideloadly / AltStore 自签安装
  （免费 Apple ID，7 天有效，最多 3 个 App）
- **有 Mac**：`./scripts/build_ipa.sh unsigned` 或 Xcode 里选好 Team 直接 ⌘R
- **有付费开发者账号**：配好 6 个 secret，Actions 里选 `development` / `ad-hoc` 直接出签名包

工程已包含：共享 Scheme、1024 App 图标（本地包内）、CI 工作流、本地打包脚本、签名排错表。

## 构建

1. macOS + **Xcode 15 或更高**（工程 objectVersion 56，最低部署 iOS 16.0）
2. 打开 `FreeMusicBox.xcodeproj`
3. 选中 FreeMusicBox target → Signing & Capabilities → 选你的 Apple ID / Team
   （Bundle ID `com.haoyu.freemusic.ios`，可在 TARGETS → General 里改成自己的）
4. 选模拟器或真机，⌘R 运行

无任何第三方依赖，不需要 CocoaPods / SPM。

## 工程结构

```
FreeMusicBox/
├── App/            入口 + 根布局（iPhone TabView / iPad NavigationSplitView）
├── Models/         Song 模型（身份匹配、歌手归一，与 Android 版同规则）
├── Services/
│   ├── Api.swift          主接口：多线路回退（直连→IP+Host→DoH）、线路记忆、防网关缓存
│   ├── ApiParser.swift    主接口 JSON/纯文本双格式解析
│   ├── Netease.swift      网易云：榜单/搜索/音源/歌词/热搜
│   ├── ImageLoader.swift  封面：内存→磁盘→网络，ImageIO 缩略图解码（不整图进内存）
│   ├── LibraryStore.swift 收藏/历史/下载/元信息：内存权威 + 异步落盘
│   └── DownloadManager.swift 下载到文档目录
├── Player/         PlayerManager：AVPlayer + 音频会话 + 锁屏遥控
└── Views/          搜索/排行/播放/歌词/音乐库/我的 + 迷你条/歌曲行组件
```

## 底层优化说明

| 方向 | 做法 |
|------|------|
| 并发模型 | async/await 结构化并发；切歌自动取消上一次音源加载（`Task` 取消），不再串台 |
| 网络 | 多线路回退 + 记住可用线路 + 60s 熔断 5xx 线路；`Cache-Control: no-cache` + 随机参数防网关缓存假页面 |
| 图片 | ImageIO `CGImageSourceCreateThumbnailAtIndex` 按目标尺寸解码，避免大图整张解码 OOM；NSCache + 磁盘两级缓存 |
| 存档 | 收藏/历史/下载内存持有权威数据，写操作先改内存再异步落盘，列表刷新不重复解析 JSON |
| 播放 | AVAudioSession `.playback` 后台播放；耳机拔出暂停、来电中断恢复；可播性验证失败自动换线路重试一次，再失败自动跳下一首（防死循环） |
| 内存 | 封面缓存 120 张上限；锁屏封面 512px 上限；下载超限/失败不留半截文件 |
| 主线程 | 全部网络/磁盘/解码在后台，UI 状态更新统一回主线程 |

## 与 Android 版的行为对齐

- 歌曲身份匹配规则（stableId → 去括号标题 → 歌手归一）与 Android 版一致
- 音源解析顺序一致：网易云 id 优先，其次主接口 rid，可播性验证不通过换备用地址
- 「点当前行 = 暂停/继续」、翻页、分页大小等交互与 Android v3.8.0 一致
