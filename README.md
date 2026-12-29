# 斯乐难常 · iOS App（WKWebView 本地壳）

把《斯乐难常 · 夜宴与书信》的 v8 单文件网页封进一个全屏 WKWebView，再通过 GitHub Actions 的 macOS 运行器
构建出 **未签名 `.ipa`**（`dist/Silenanchang-unsigned.ipa`）。在 Windows 上用 Sideloadly 等工具以自己的
Apple ID 签名后，即可安装到 iPhone。

## 关键设计

- **为什么不用 `file://` 直接加载**：iOS 的 WKWebView 用 `file://` 加载本地页面时，`localStorage` 存档在
  进程重启后可能丢失（Apple 开发者论坛有相关反馈）。因此 App 内置一个只监听 `127.0.0.1:47653` 的极简
  HTTP 静态服务（`Sources/LocalWebServer.swift`），页面以 `http://127.0.0.1:47653/index.html` 打开。
  来源固定 ⇒ `localStorage` 跨启动持久可靠。
- 若 47653 端口被占导致服务起不来，会退回 `file://` 直接加载（能玩，但存档可能不持久）。
- 网页正文（351KB）和 1024 图标不进 git 历史：构建时按固定地址取回并做 sha256 校验（见 workflow）。
- 音频：`AVAudioSession` 设为 `.playback`，机身侧边静音键打开时游戏音效依然能响。
- 游戏进行中屏幕常亮（`isIdleTimerDisabled`）；仅 iPhone、仅竖屏，最低 iOS 15.0。
- 网页内「下载 .json 备份」按钮：由 `WKDownload` 保存到「文件」App → 我的 iPhone → 斯乐难常。
- 网页正文 = 已发布的 v8 iOS 适配版 + 4 处 App 内小改：禁用双指缩放、注入 `window.__SLNC_APP__`、
  隐藏标题页「添加到主屏幕」小贴士、把玩法说明里的 Safari 条目换成 App 版说明。

## 目录

```
project.yml                       XcodeGen 工程描述
Sources/AppDelegate.swift         入口：音频会话、屏幕常亮、建 Window
Sources/GameViewController.swift  全屏 WKWebView、导航策略、JS 弹窗、WKDownload
Sources/LocalWebServer.swift      127.0.0.1:47653 极简 HTTP 静态服务（Network.framework）
Assets.xcassets/                  AppIcon（单张 1024，构建时拉取）、LaunchBg 启动底色
Web/index.html                    网页正文（构建时拉取，见 .gitignore）
.github/workflows/build-ios.yml   自动构建未签名 ipa 并回传 dist/ 与 logs/
```

## 构建（GitHub Actions）

push 到 `main` 即自动运行：`xcodegen generate` → `xcodebuild -sdk iphoneos CODE_SIGNING_ALLOWED=NO`
→ 打包 `Payload/` 为 `dist/Silenanchang-unsigned.ipa` → 把 `dist/`、`logs/build.log`、`logs/status.txt`
提交回 `main`（commit message 带 `[skip ci]`，不会再次触发）。

也可在仓库 Actions 页手动 `workflow_dispatch`。

## 本地构建（需要 macOS + Xcode + XcodeGen）

```bash
# 1. 拉取 Web/index.html 与 AppIcon 1024 图（地址与校验值见 workflow 的 Fetch 步骤）
# 2. 生成工程并构建
brew install xcodegen
xcodegen generate
xcodebuild -project Silenanchang.xcodeproj -scheme Silenanchang \
  -configuration Release -sdk iphoneos -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
mkdir -p Payload && cp -R build/Build/Products/Release-iphoneos/Silenanchang.app Payload/
zip -qry Silenanchang-unsigned.ipa Payload
```

## 安装到 iPhone（Windows，免费 Apple ID）

1. 下载 `dist/Silenanchang-unsigned.ipa`。
2. 在 Windows 安装 [Sideloadly](https://sideloadly.io)。
3. iPhone 用数据线连电脑 → 打开 Sideloadly → 把 ipa 拖进去 → 填入自己的 Apple ID → Start。
4. iPhone 首次侧载需开启「开发者模式」：设置 → 隐私与安全性 → 开发者模式 → 打开并重启。
5. 信任开发者：设置 → 通用 → VPN 与设备管理 → 开发者 App → 信任。
6. 免费 Apple ID 的限制：签名 7 天有效，单设备最多 3 个自签 App；到期用 Sideloadly 重新签一次
   即可（存档在 App 沙盒内，不受重签影响）。

## 应用信息

- 显示名：斯乐难常　Bundle ID：`com.huweijdjs.silenanchang`　版本 1.0.0
- 图标：朱印「斯乐难常」1024×1024 无透明；启动屏底色 `#141920`
- 说明：本仓库仅为封装壳，游戏内容版权与免责声明以游戏内文案为准；无内购、无广告、无联网上传。
