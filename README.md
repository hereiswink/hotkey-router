<div align="center">
  <img src="docs/icon.png" width="76" alt="">
  <h1>热键路由</h1>
  <p>不用改快捷键，也能让它在不同应用里执行不同的操作。</p>
  <p><strong><a href="https://github.com/hereiswink/HotkeyRouter-Releases/releases/tag/v26.2.12">下载 Mac 试用版 ↗</a></strong>　·　<a href="https://github.com/hereiswink/hotkey-router/issues">反馈问题</a>　·　<a href="README_EN.md">English</a></p>
  <p><sub>Apple 芯片 Mac　·　macOS 14 及以上　·　26.2.12</sub></p>
</div>

## 想在编辑器里查找命令，却弹出了截图框？

假设这两个动作都用了 <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>A</kbd>。热键路由确认冲突后，再按这个快捷键，你就能选这次要做什么。

<p align="center">
  <img src="docs/shortcut-zh.gif" width="900" alt="选择器中第一项是查找操作，第二项是截取区域。先截图一次，再把查找操作设为编辑器的默认选择。">
  <br><sub>交互示意　·　按数字只执行一次，按住 Command 再选就会记住。</sub>
</p>

**这次想截图**<br>
在弹窗里按 <kbd>2</kbd>。截完图，下次按原来的快捷键，仍会问你选哪一个。

**以后在编辑器里都想查找命令**<br>
在弹窗里按 <kbd>⌘</kbd> + <kbd>1</kbd>。这次立即打开「查找操作」，以后在编辑器里按 <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>A</kbd> 也会直接打开它。其他应用不受影响。

## 开始使用

1. **安装应用**　从[发布页](https://github.com/hereiswink/HotkeyRouter-Releases/releases/tag/v26.2.12)下载 DMG，核对同名 SHA-256 校验文件后，将热键路由拖入「应用程序」。试用版采用本地签名，未经 Apple 公证，macOS 可能阻止启动。
2. **检查冲突**　应用默认只读。打开「快捷键体检」，查看菜单命令和全局快捷键的同键设置。
3. **开启自动路由**　按提示在「系统设置 → 隐私与安全性」中授权。第一次按键会照常放行，原来的动作仍可能执行。等应用确认冲突后，再按一次试试。

## 常见问题

<details>
<summary><strong>怎样取消选择、修改偏好或暂停路由？</strong></summary>

按 <kbd>Esc</kbd> 取消本次选择。想改回每次都问，在首页找到对应的路由规则，选择「每次询问」。按住 <kbd>⌥</kbd> 点菜单栏图标可以暂停或恢复路由。

</details>

<details>
<summary><strong>为什么有些快捷键没有弹出选择框？</strong></summary>

热键路由需要能从前台应用菜单中找到唯一对应的命令，并确认哪个应用接收全局快捷键。只在编辑器内部定义、没有列在菜单里的命令可能无法识别。热键路由也支持双输入源切换时的快捷键冲突。

开发版的「查看同键设置」只列出相同的设置，包括同时运行的 Skydive 和 uTools 的唤起快捷键。看到相同的设置或单个应用的接收通知，都无法确认两个启动器发生了冲突。只有实际按键对应唯一的前台菜单命令，并核实了外部应用响应或输入源切换，才会显示本次冲突。

开发版显示「仅读菜单」时，键盘监听尚未恢复，暂时无法检测实际按键。监听恢复后，实验室可以直接检测含 ⌘ 或 ⌃ 的组合键、功能键和 ⌥空格。其他组合键（如 ⌥Tab）需要在前台应用菜单中匹配到唯一命令。

想检查某个组合键，在「快捷键实验室」点击检测，切回目标应用，在 30 秒内按一次，再回首页查看。原动作仍可能执行，请选无副作用的组合键。「路由记录」可以查看动作发给了谁，收到通知不一定代表执行成功。

</details>

<details>
<summary><strong>需要哪些权限？会联网吗？</strong></summary>

开发版可在首页或设置中打开「权限引导」。引导窗口会跟随系统设置，显示授权进度。找不到「热键路由」时，可以把引导中的图标拖入列表，也可以点「＋」添加当前应用。授权由你决定，随时可关闭引导。

「辅助功能」用于读取菜单和执行操作，「输入监控」用于识别按键。快捷键在本机处理。试用版通过 Sparkle 联网检查更新，可在设置中关闭。

</details>

---

由 [@hereiswink](https://github.com/hereiswink) 开发与维护 · AI 协作者 **GPT（OpenAI Codex）**

[参与贡献](CONTRIBUTING.md) · [MIT 许可](LICENSE) · [第三方声明](THIRD_PARTY_NOTICES.md)
