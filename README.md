<div align="center">
  <img src="docs/icon.png" width="76" alt="热键路由图标">
  <h1>热键路由 · Hotkey Router</h1>
  <p><strong>不用改快捷键，也能让同一个组合键在不同 Mac 应用里各司其职。</strong></p>
  <p>
    <a href="https://hotkey.peakarea.online"><strong>在线交互体验 ↗</strong></a>
    &nbsp;·&nbsp;
    <a href="https://github.com/hereiswink/hotkey-router/releases"><strong>下载 macOS 公测版 ↗</strong></a>
    &nbsp;·&nbsp;
    <a href="#从源码构建">从源码构建</a>
    &nbsp;·&nbsp;
    <a href="https://github.com/hereiswink/hotkey-router/issues">反馈问题</a>
    &nbsp;·&nbsp;
    <a href="README_EN.md">English</a>
  </p>
  <p>
    <img src="https://img.shields.io/badge/macOS-14%2B-111111?style=flat-square" alt="macOS 14+">
    <img src="https://img.shields.io/badge/Apple_Silicon-arm64-111111?style=flat-square" alt="Apple Silicon">
    <img src="https://img.shields.io/badge/Swift-6-F05138?style=flat-square" alt="Swift 6">
    <img src="https://img.shields.io/badge/License-MIT-544FE0?style=flat-square" alt="MIT License">
  </p>
</div>

<p align="center">
  <img src="docs/hero-banner.png" width="840" alt="热键路由：单个快捷键按当前应用分流至前台菜单或全局操作">
</p>

## 为什么做热键路由？

在 Mac 上装了 IDE、截图、翻译、启动器之后，快捷键打架几乎无法避免——比如在编辑器里按 <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>A</kbd> 想查找命令，屏幕却突然变暗弹出了全局截图。

| 处理方式 | 结果 |
| --- | --- |
| 改掉其中一个快捷键 | 破坏多年肌肉记忆，部分系统或应用热键还改不了 |
| 关掉常驻全局工具 | 每次用都要手动去菜单栏点，效率打折 |
| **热键路由** | **保留原快捷键**：冲突时当场二选一，或按当前应用记住偏好，选前台时全局动作整段不触发 |

## 核心体验

假设编辑器菜单与截图工具都占用了 <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>A</kbd>。确认冲突后，再次按下它并松开修饰键：

<p align="center">
  <img src="docs/shortcut-zh.gif" width="840" alt="冲突选择器交互示意：按数字仅执行一次，按住 Command 再选按当前应用记住">
  <br><sub>交互示意 · 按数字仅本次执行，按住 ⌘ 再选将按当前应用记住，按 Esc 取消（无倒计时催促）</sub>
</p>

- **临时二选一**：按 <kbd>1</kbd> 或 <kbd>2</kbd> 仅本次执行；下次按同一快捷键仍会询问。
- **按应用独立记忆**：按 <kbd>⌘</kbd> + <kbd>1</kbd> / <kbd>2</kbd> 立即执行并记住偏好。例如在编辑器里记住「查找操作」，切到浏览器或访达后，<kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>A</kbd> 仍照常截图，互不干扰。
- **原生支持双输入源冲突**：针对双输入源切换快捷键被占用或撞车的场景提供定向分流。
- **把黑盒快捷键变透明**：
  - **快捷键体检** 将相同的设置收在「查看同键设置」中。仅凭配置相同或收到通知，不会报告冲突。
  - **快捷键实验室** 在开始检测后的 30 秒内切到目标应用按一次组合键，查看前台命令、接收通知和实际响应。
  - **菜单栏无打扰反馈**：菜单栏分叉图标用蓝 / 紫分支指示本次去向；按住 <kbd>⌥</kbd> 单击图标即可随时暂停或恢复。

## 工作原理与安全设计

热键路由采用**零侵入、先核验再接管**的保守策略，宁可少接管，也绝不乱吞正常输入：

1. **默认只读启动**：首次打开不接管任何按键，你可以先做「快捷键体检」或在预览中体验选择器。
2. **首次触发自然放行**：开启自动路由后，遇到新冲突的第一次按键会照常放行。应用在本地核实前台存在唯一可读的菜单命令、且全局热键接收方身份可验证（或检测到双输入源切换）后，才建立该应用的冲突规则。
3. **运行时上下文校验**：每次分流前复核应用签名、进程、窗口与菜单状态；选择前台菜单命令时，在事件层完整阻断全局热键，避免“先弹截图再撤回”。
4. **自动降级兜底**：若事件监听在 1 分钟内连续中断 3 次，自动退回只读模式，绝不卡住键盘。

## 隐私与权限说明

热键路由需要两项 macOS 系统权限，所有源码均以 **MIT 许可**公开，你可以直接审计代码或自行编译运行：

| 权限 | 仅用于 | 明确不做的事 |
| --- | --- | --- |
| **辅助功能** | 读取当前应用菜单命令，并在你选择后执行对应操作 | 不读取窗口正文内容、不碰剪贴板 |
| **输入监控** | 识别实体组合快捷键 | 不记录日常打字内容、不上传任何按键数据 |

- **不需要屏幕录制权限**。
- **100% 本地处理**：规则与路由记录仅存于本机；用于排查问题的诊断报告仅在内存中脱敏保留，不会自动上传。
- **联网范围**：公测版安装包仅内置 [Sparkle](https://sparkle-project.org/) 用于检查更新，可在「设置 → 软件更新」中随时关闭；从源码构建的开发版默认不包含更新源。

## 安装与首次打开

**26.2.15 · 构建 132**　权限引导浮窗会跟随系统设置，分步检查辅助功能和输入监控。找不到应用时，展开帮助即可将图标拖进权限列表。体检可在本机比对同时运行的 Skydive 与 uTools 的唤起设置。只有按键对应唯一可用的前台命令，且核实了外部响应或输入源切换，才会报告冲突。

**26.2.14 · 构建 131**　减少「强制退出」等 macOS 通用菜单的冲突误报。多屏打开主页时，窗口激活后会复核点击所在屏幕。

**26.2.13 · 构建 130**　主窗口打开时显示 Dock 图标，右键可暂停、恢复或进入设置。关闭窗口后仍可从菜单栏使用。通过「诊断与反馈」打开 GitHub 表单时，默认不附带摘要。若勾选预填，摘要会随链接发送给 GitHub，可能保留在浏览器历史中。请确认后再公开提交，完整 JSON 仅供私下排查。

> **26.2.11 和 26.2.12 用户** 请从 [Releases](https://github.com/hereiswink/hotkey-router/releases) 下载 26.2.13 或更高版本，校验 DMG 后退出旧版并原位替换一次。

> **系统要求**：Apple 芯片（M 系列）Mac，macOS 14 或更高版本。

1. 前往 [**Releases 页面**](https://github.com/hereiswink/hotkey-router/releases) 下载最新 `.dmg` 安装包。
2. 打开 DMG，将 **「热键路由」** 拖入 **「应用程序」** 文件夹，然后推出磁盘映像再从「应用程序」启动（请勿在 DMG 内直接运行和授权）。
3. 当前公测版采用本地签名，未经 Apple 公证。若 macOS 阻止首次打开，请先核对下载来源和校验值，并参阅 [Apple 的说明](https://support.apple.com/zh-cn/102445)。
4. 从首页打开 **「权限引导」**，按需授权。可先用只读模式核对实际按键响应，需要分流时再从侧栏开启 **「自动路由」**。

<details>
<summary><strong>校验 DMG 的 SHA-256（可选）</strong></summary>

发布页同时提供同名 `.sha256` 校验文件，下载到同一目录后可在终端验证：

```sh
shasum -a 256 -c HotkeyRouter-*.dmg.sha256
```

</details>

## 从源码构建

需要 macOS 14+ 与包含 Swift Testing 的 Swift 6 工具链（首次构建会通过 SwiftPM 拉取 Sparkle 2.11.1）。

```sh
git clone https://github.com/hereiswink/hotkey-router.git
cd hotkey-router

# 1. 运行单元测试
swift test

# 2. 构建免权限预览版（使用示例数据，按 1 / 2 体验选择器）
sh Scripts/build-preview.sh
open .build/preview/热键路由.app

# 3. 构建完整菜单栏应用（开发版使用独立标识与本地配置路径）
sh Scripts/build-monitor.sh
```

> 本地重新编译默认使用临时签名，重编后可能需要重新授权；可设置 `ROUTER_SIGN_ID` 指定本机固定签名身份。完整开发说明见 [CONTRIBUTING.md](CONTRIBUTING.md)。

### 模块结构

| 模块 | 职责 |
| --- | --- |
| [RouterCore](Sources/RouterCore) | 键位模型、规则匹配、上下文状态机与路由决策（无系统 UI 依赖） |
| [RouterDiscovery](Sources/RouterDiscovery) | 按键映射、事件配对、冲突候选与归属判定 |
| [RouterMonitor](Sources/RouterMonitor) | macOS 菜单栏、前台切换、辅助功能菜单读取、事件阻断与受控派发 |
| [RouterStorage](Sources/RouterStorage) | 版本化 JSON 规则持久化、校验与原子写入 |
| [RouterDesign](Sources/RouterDesign) | 设计常量、键帽与通用界面组件 |
| [RouterApp](Sources/RouterApp) | SwiftUI 管理面板与免权限预览入口 |

## 常见问题

<details>
<summary><strong>为什么有些快捷键没有弹出选择框？</strong></summary>

为了避免误拦截，热键路由要求：① 前台应用菜单栏中存在唯一对应的命令；② 全局热键的接收方身份可核验（或属于双输入源切换冲突）。仅定义在编辑器内部、未出现在顶部菜单栏中的快捷键，或非标准注册的全局热键，暂不会强行接管。

你可以在首页打开 **「快捷键实验室」** 点击检测，30 秒内切到目标应用按一次组合键，直观查看系统识别结果（原动作仍可能触发，建议先用无副作用的组合键测试）。

</details>

<details>
<summary><strong>怎么修改已记住的偏好，或临时暂停路由？</strong></summary>

- **临时取消**：选择器弹出时按 <kbd>Esc</kbd>。
- **改回每次询问**：在首页找到对应冲突，将策略切回「每次询问」。
- **一秒暂停 / 恢复**：按住 <kbd>⌥</kbd> 单击菜单栏分叉图标；右击菜单栏图标可打开主面板或退出。

</details>

<details>
<summary><strong>在哪里下载公测版和检查更新？</strong></summary>

在 [Releases](https://github.com/hereiswink/hotkey-router/releases) 选择最新公测版，下载 Assets 中的 DMG 和同名 SHA-256 校验文件。新版本使用本仓库的[签名更新清单](appcast.xml)。

</details>

---

[参与贡献](CONTRIBUTING.md) · [MIT 许可](LICENSE) · [第三方声明](THIRD_PARTY_NOTICES.md)
