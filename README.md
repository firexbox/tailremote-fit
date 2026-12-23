<div align="center">

<img src="docs/assets/logo.png" width="88" height="88" alt="TailRemote Fit" />

# TailRemote Fit · 随窗

**TailRemote 的非官方增强分支：让虚拟显示器贴合当前浏览器窗口，并立即连接。**

[下载 Release](https://github.com/firexbox/tailremote-fit/releases/latest) ·
[上游项目](https://github.com/LewisOrton/tailremote) ·
[功能提交 `d35a11f`](https://github.com/firexbox/tailremote-fit/commit/d35a11f)

</div>

> [!IMPORTANT]
> **TailRemote Fit（随窗）是社区维护的非官方派生版本，不是 Lewis Orton / TailRemote 官方发行版。**
> 本项目基于上游 `v2.4.0`（`f35f252`），默认分支为 `feature/window-fit-virtual-display`。上游原有的 Tailscale / LAN、WebRTC、编解码、文件传输等能力均来自原项目；本分支的改动集中在一个目标：**按浏览器窗口大小使用虚拟显示器**。

## 为什么需要这个分支

上游 TailRemote 的“匹配屏幕”虚拟显示器会按照查看端整块屏幕的尺寸自动调整。远程办公时，浏览器往往只占屏幕的一部分；即使预先用 CLI 把虚拟屏设成别的尺寸，在网页里选中虚拟屏或刷新页面时，自动匹配仍可能把它改回接近查看端屏幕的尺寸（例如 `1600×900`）。

TailRemote Fit 在显示器控制菜单里增加了一个面向当前浏览器窗口的入口。选择一次，主机就把虚拟显示器调整到当前网页可视区域，并让正在观看的会话切换到该虚拟屏；刷新或重新选择后也保持这个尺寸，直到用户显式重新匹配屏幕或重新设置。

## 功能与交互

### 1. 两个入口并存

打开网页查看器上方悬浮工具栏里的**显示器控制菜单**，菜单底部会新增：

> **新建适合当前窗口大小的显示器**

按钮右侧直接显示将要使用的尺寸与缩放，例如 `1000 × 820 · 1×`。鼠标悬停可看到完整尺寸与缩放说明；窗口小于虚拟屏下限时按钮禁用并提示窗口过小。

原来的 **`+ 添加虚拟显示器`** 完整保留，位置和触发条件不变：仅在主机当前没有虚拟显示器时出现，仍然走上游的“匹配查看端屏幕”逻辑。两个入口的职责分别是：

| 入口 | 作用 |
| :--- | :--- |
| `+ 添加虚拟显示器`（原有） | 没有虚拟屏时增加一个；尺寸遵循上游的查看端屏幕匹配规则 |
| `新建适合当前窗口大小的显示器`（新增，位于菜单下方） | 按**当前浏览器内容区**设置尺寸，保存手动尺寸策略，更新显示列表并立即选中、连接 |

### 2. 点击之后发生什么

1. 在点击瞬间重新读取浏览器当前窗口尺寸，不使用打开菜单时的旧预览值。
2. 向主机发送带有 `manualSize: true` 的 `POST /api/displays`。
3. 主机沿用上游的**单虚拟显示器**模型：不存在就创建；已经存在 `TailRemote Display` 时就地调整/重建同一个 `virtual` 显示器，而不是再叠加第二块虚拟屏。
4. 主机对正在捕获虚拟屏的活动会话调用 `refreshDisplayGeometry`，让编码画面随之更新，避免桌面已经变大而视频流仍停在旧几何尺寸。
5. 网页把返回的新显示器信息写回列表，选中它并进入正常的 WebRTC 连接/重连流程。此时不会再用“查看端屏幕”尺寸把它覆盖回去。

因此，“新建”在交互上意味着“得到一块可直接使用的窗口尺寸虚拟屏”；因为上游 macOS 实现只维护一块虚拟屏，已有虚拟屏时实际是**重建/调整为当前窗口大小**。

### 3. 尺寸计算规则

| 项目 | 行为 |
| :--- | :--- |
| 测量对象 | `#stage` 的 `getBoundingClientRect()`，即网页控制栏下方的远端桌面内容区，不含浏览器标签页、地址栏等自身外框；取不到时回退到 `window.innerWidth / innerHeight` |
| 普通精度 | 宽高向下对齐到偶数像素，匹配编码器的像素对齐要求 |
| Retina / HiDPI | `devicePixelRatio >= 1.5` 时请求 HiDPI 虚拟屏：尺寸是逻辑 CSS 尺寸，主机以 2× 输出物理像素 |
| Windows 查看端 | 按物理像素计算：`round(内容区宽高 × devicePixelRatio)` 后向下对齐偶数，`hiDPI: false` |
| 非 Windows 范围检查 | 逻辑宽高至少 `640×600`；HiDPI 每边不超过 `4096`，非 HiDPI 每边不超过 `8192` |
| 示例 | `799×825 @1× → 798×824`；`1201×801 @2× → 1201×801 HiDPI`；Windows `801×601 @2× → 1602×1202` 物理像素 |

查看器在窄屏或手机模式下不会把这种手动尺寸模式强行改回自动匹配。

### 4. `manualSize`：刷新后保持窗口尺寸

这是让功能真正可用的关键，而不仅是多加一个按钮。

- 主机在 `settings.json` 的 `virtualDisplay` 中持久化 `manualSize: true`；恢复虚拟屏时一并恢复该标记。
- `/api/status` 顶层新增能力标记 `virtualManualSize: true`，虚拟显示器行新增 `manualSize`。
- 网页 `selectDisplay` 只有在 `!next.manualSize` 时才执行原来的“选中虚拟屏 → 根据查看端屏幕 POST `/mode` 自动调整”。因此手动窗口尺寸在**选中、刷新、自动重连**后保持稳定。
- 当用户明确要求匹配屏幕（例如上游的 `Match my screen`，最终调用 `/api/displays/virtual/mode`）时，主机清除 `manualSize` 并回到自动匹配；即使新旧尺寸相同也会清除标记。
- 不带 `manualSize` 的旧式 `POST /api/displays` 调用（包括原 CLI / 上方旧入口）默认 `manualSize = false`，保持对上游调用方和行为的兼容。
- 会话仍可正常切换、缩放、断开与重连；手动尺寸只影响虚拟屏的自动几何策略。

## 修改内容

相对上游 `v2.4.0`（`f35f252`）共修改 9 个文件，新增 362 行、删除 17 行。

| 文件 | 改动 |
| :--- | :--- |
| [`web/display-mode.js`](web/display-mode.js) | 新增 `viewerWindowSize`、`viewerWindowTarget`、`viewerWindowTargetSupported`：测量内容区，处理 HiDPI、偶数对齐和可支持范围 |
| [`web/panels.js`](web/panels.js) | 旧入口保留；在同一显示器面板底部增加窗口入口、尺寸实时预览、过小提示、统一的忙碌/禁用状态；点击后创建或重配、写回主机缓存、选中并连接且不触发自动匹配 |
| [`web/app.js`](web/app.js) | `selectDisplay` 尊重虚拟屏的 `manualSize`，避免重新选中或刷新时被查看端屏幕尺寸覆盖 |
| [`web/style.css`](web/style.css) | 新按钮的左右布局：左侧文字可省略，右侧尺寸/缩放不换行并保持数字对齐 |
| [`web/i18n.js`](web/i18n.js) | 新增中、英、繁中、日、韩、德、法、西、葡语内置文案与标题/错误提示；不改动外部语言包清单和资源哈希 |
| [`macos/Sources/TailRemote/Platform/PlatformDisplays.swift`](macos/Sources/TailRemote/Platform/PlatformDisplays.swift) | `VirtualSpec`、`setVirtual`、恢复/应用/保存路径传递 `manualSize`；状态行暴露该标记；显式 `/mode` 清除手动策略并回到自动模式 |
| [`macos/Sources/TailRemote/HostControllerRoutes.swift`](macos/Sources/TailRemote/HostControllerRoutes.swift) | `POST /api/displays` 接受 `manualSize`；`/api/status` 宣告能力；设置虚拟屏后刷新活动会话的捕获几何尺寸 |
| [`macos/Tests/HostHTTPServerTests/PlatformDisplaysTests.swift`](macos/Tests/HostHTTPServerTests/PlatformDisplaysTests.swift) | 新增手动尺寸持久化、显式匹配清除策略、旧调用清除策略的 XCTest 用例 |
| [`tests/display-window-target.test.mjs`](tests/display-window-target.test.mjs) | 新增 6 个 Node 测试：内容区优先、回退窗口、奇数向下对齐、Retina HiDPI、Windows 物理像素、过小窗口拒绝 |

### API 约定速览

```http
POST /api/displays
Content-Type: application/json

{"width": 1000, "height": 820, "hiDPI": false, "manualSize": true}
```

- 省略 `manualSize`：沿用上游自动匹配语义。
- `POST /api/displays/virtual/mode`：显式模式选择，清除 `manualSize`。
- `GET /api/status`：`virtualManualSize: true` 表示主机支持此能力；`displays` 中虚拟屏行的 `manualSize` 表示当前策略。

## 下载与安装

预构建包发布在 **[GitHub Releases](https://github.com/firexbox/tailremote-fit/releases/latest)**：

| 文件 | 说明 |
| :--- | :--- |
| `TailRemote-Fit-2.4.0-arm64.zip` | 可直接解压的 `TailRemote.app`，适用于 Apple Silicon Mac |
| `TailRemote-Fit-2.4.0-arm64.dmg` | 磁盘映像，可拖入“应用程序” |
| `SHA256SUMS.txt` | 上述产物的 SHA-256 校验值 |

解压后把 `TailRemote.app` 放到 `~/Applications`（推荐，与可能仍需要的上游原版隔离）或 `/Applications`，然后启动。本分支与上游共用 bundle identifier `com.reddawn.tailremote`，macOS 会按应用路径和签名分别管理录屏/辅助功能权限，请不要把两个不同签名的副本当成同一个应用。

首次运行按上游要求，在「系统设置 → 隐私与安全性」中为这一个 `TailRemote.app` 开启：

- **屏幕录制**：捕获桌面并输出视频所必需。
- **辅助功能**：注入鼠标/键盘所必需。

### 关于签名与 Gatekeeper

本发布包是**本机编译的社区版**：只做了 ad-hoc 签名，没有 Apple Developer ID，也没有经过 Apple 公证。它不会继承官方 TailRemote 的 TCC 授权。首次打开若被 macOS 拦截，请在「系统设置 → 隐私与安全性」里选择“仍要打开”，或确认来源可信后移除该文件的隔离属性：

```bash
xattr -dr com.apple.quarantine /path/to/TailRemote.app
```

只用你自己构建或从本仓库 Releases 下载的包。若需要分发给他人的正式公证版本，应配置自己的 Developer ID 与公证流程，而不是沿用上游签名身份。

## 从源码构建

```bash
git clone https://github.com/firexbox/tailremote-fit.git
cd tailremote-fit
git switch feature/window-fit-virtual-display

./macos/build.sh --release
# 产物：macos/.build/TailRemote.app（macOS 13+，Apple Silicon）
```

说明：`Packaging/Info.plist` 在上游仓库中是模板；发布流水线会注入版本号。Release 资产中的 bundle 版本已标记为基础版本 `2.4.0`，发布标签 `v2.4.0-fit.1` 表示随窗分支的构建号。应用保留上游 bundle identifier、CLI 名称和内部标识，以维持兼容性。

## 验证状态

- `node --test tests/*.test.mjs`：**43 项全部通过**，其中 6 项为本次窗口目标计算新增。
- `python3 scripts/minify-web.py --check`：自检通过，21 个前端 JS 文件的一致性检查通过。
- `./macos/build.sh --release`：Release 构建成功；产物为 arm64、已做 ad-hoc 签名并通过 `codesign --verify --deep --strict`。
- 功能已在本机 macOS 主机上通过远程网页实际使用验证：能从控制菜单创建/调整窗口尺寸的虚拟屏、保持手动尺寸并正常输出远程画面。
- 局限：当前环境只有 Xcode Command Line Tools，没有完整 Xcode/XCTest，因此 Swift 侧新增的 XCTest 用例未在此环境执行；它们会随上游测试目标在具备完整 Xcode 的环境中运行。

## 已知边界

- 仅一块虚拟显示器；窗口尺寸模式会复用并重建/调整 `TailRemote Display`，不会创建多块虚拟屏。
- 几何调整瞬间当前虚拟屏会话会经历一次捕获重建，网页可能短暂重新协商或重新缩放画面；物理主屏和主机系统不受影响。
- 最小逻辑尺寸 `640×600`；过小窗口不会强行创建不合法的虚拟屏。
- 预构建 Release 仅包含 macOS arm64 应用；网页端尺寸计算虽然包含 Windows 分支，但未发布 Windows 安装包，也未在 Windows 上做本分支的实机验证。
- 上游可能继续演进；本项目不承诺自动合并上游更新，不带 `manualSize` 的接口保持兼容。

## 许可与致谢

基于 [Lewis Orton 的 TailRemote](https://github.com/LewisOrton/tailremote) 修改，遵循上游 [AGPL-3.0](LICENSE) 许可。TailRemote、TailRTC、TailHTTP 及上游图标/文档资产归原作者所有。本分支与 Lewis Orton、Tailscale Inc. 均无隶属或背书关系；上游官方下载、文档与支持渠道请访问 [tailremote.com](https://tailremote.com)。

---

**English summary:** TailRemote Fit is an unofficial, window-aware fork of TailRemote. Its bottom display-menu action sizes the single virtual display to the browser viewer's content area, persists that manual geometry across selection and reload, refreshes the active capture, and connects immediately while retaining the upstream screen-fit add button.
