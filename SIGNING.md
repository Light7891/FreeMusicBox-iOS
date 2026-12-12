# iOS 签名与打包指南

本项目在 Linux/Windows 上**无法**直接编译出 ipa（编译 iOS 必须 macOS + Xcode）。
下面 4 条路都能拿到可安装的包，按「有没有 Mac / 愿不愿意花钱」选一条。

## 方案对比

| 方案 | 需要什么 | 有效期 | 成本 | 适合谁 |
|------|----------|--------|------|--------|
| **A. GitHub Actions 出未签名 ipa** | 一个 GitHub 账号 | 签名后才有效 | 免费（public 仓库 macOS 分钟数免费） | 没有 Mac，先要个包 |
| **B. 免费 Apple ID 自签** | iPhone/iPad + 自签工具（爱思助手/Sideloadly/AltStore/SideStore） | **7 天**，需续签 | 免费 | 自己用 |
| **C. 付费开发者账号（$99/年）** | Apple Developer Program | 1 年 | $99/年 | 长期用 / 多设备 |
| **D. TestFlight** | 付费账号 | 每个构建 90 天 | 含在 $99 里 | 分发给朋友测试 |

## A. GitHub Actions 一键出包（推荐先走这条）

工程里已经放好 `.github/workflows/ios-build.yml`，不需要你写任何配置：

1. 新建一个 GitHub 仓库，把 `FreeMusicBox-iOS` 整个目录推上去
   ```bash
   cd FreeMusicBox-iOS
   git init && git add . && git commit -m "init"
   git remote add origin https://github.com/<你的账号>/freemusicbox-ios.git
   git push -u origin main
   ```
2. 打开仓库的 **Actions** 标签 → 左侧 **Build IPA** → **Run workflow**
3. `mode` 选 `unsigned` → 运行完在页面底部 **Artifacts** 下载 `FreeMusicBox-unsigned-ipa`
4. 这个 ipa **没有签名**，用下面 B 的方法签名后即可安装

> 公共仓库每月有免费 macOS 构建额度；私有仓库按分钟计费，macOS 机器单价更高。

## B. 免费 Apple ID 自签（不需要 Mac）

拿 A 产出的 `FreeMusicBox-unsigned.ipa`，任选一种工具：

- **爱思助手（Windows）**：工具箱 → IPA 签名 → 添加 ipa → 填 Apple ID → 签名 → 安装
- **Sideloadly（Windows/Mac）**：拖入 ipa → 填 Apple ID → Start
- **AltStore / SideStore（iPhone 上）**：需要一台电脑常驻 AltServer（或 SideStore 的配对文件），
  装好后在 App 里选 ipa 安装

要点（都是 Apple 的限制，不是 App 的问题）：

- 免费证书 **7 天过期**，过期后 App 打不开，需要重新签一次
- 同一设备最多同时装 **3 个**免费签名的 App
- 首次安装后要在「设置 → 通用 → VPN 与设备管理」里**信任**你的 Apple ID
- 想免手动续签：AltServer 常开且手机与电脑在同一 WiFi，会自动后台续签；
  路由器开了 AP 隔离会导致续签失败

## C / D. 付费账号：CI 里直接签好

到 [developer.apple.com](https://developer.apple.com) 花 $99 开通后，在仓库 **Settings → Secrets and variables → Actions** 里加 5 个 secret：

| Secret | 内容 | 怎么拿 |
|--------|------|--------|
| `P12_BASE64` | 开发/发布证书导出的 .p12，转 base64 | 钥匙串导出 p12 后：`base64 -i cert.p12 \| pbcopy` |
| `P12_PASSWORD` | 导出 p12 时设的密码 | 自己设 |
| `MOBILEPROVISION_BASE64` | 描述文件，转 base64 | `base64 -i xxx.mobileprovision \| pbcopy` |
| `TEAM_ID` | 10 位团队 ID | 开发者后台 Membership 页 |
| `PROFILE_NAME` | 描述文件名称 | 就是你给 profile 起的名字 |
| `BUNDLE_ID` | `com.haoyu.freemusic.ios`（可改） | 与描述文件里一致 |

加完后 Actions 里 `mode` 选 `development`（开发证书，7 天~1 年）或 `ad-hoc`（需先在后台登记设备 UDID）。

## 有 Mac 的话：本地一条命令

```bash
cd FreeMusicBox-iOS
./scripts/build_ipa.sh unsigned      # 未签名
./scripts/build_ipa.sh development   # 用 Xcode 里登录的账号自动签名
```

或者在 Xcode 里：打开工程 → Target → Signing & Capabilities → 勾 Automatically manage signing →
选 Team（免费 Apple ID 也能选）→ 真机 ⌘R。

## 常见报错

| 报错 | 原因 | 处理 |
|------|------|------|
| `No signing certificate "iOS Development" found` | 钥匙串里没有有效证书 | Xcode → Settings → Accounts 重新登录 Apple ID，Manage Certificates 里点 + |
| `Provisioning profile doesn't include signing certificate` | p12 和描述文件不配对 | 重新导出配套的一对 |
| `The device does not support wireless debugging` | 无线连接受限 | 换 USB 数据线 |
| `Unable to install "FreeMusicBox"` | 免费证书已过期 / 未信任 | 重新签名 + 设置里信任 |
| `Untrusted Developer` | 首次装未信任 | 设置 → 通用 → VPN 与设备管理 → 信任 |
| Actions 报 `xcodebuild: error: Unable to find a destination` | Xcode 版本不匹配 | 把 workflow 里 `xcode-version` 改成 `latest-stable` |
