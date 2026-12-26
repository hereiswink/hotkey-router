# Contributing · 参与开发

请把修改限制在一个问题内，说明复现步骤、预期行为和验证结果。涉及路由决策时，请用虚构应用身份补充回归测试。提交前运行 `swift test`，界面修改请同时验证预览版。请勿上传真实按键记录、个人规则、未脱敏的诊断报告、签名证书或密钥。

Keep each pull request focused. Include reproduction steps, expected behavior and test results. Use synthetic app identities in regression tests. Run `swift test` and check the preview for UI changes. For event handling changes, describe which permissions and routing modes you tested. Keep personal rules, raw input, private diagnostics and signing material out of issues and commits.

Document the origin and license of new dependencies and assets. Submit only work you can contribute under the [project license](LICENSE).

## 从源码运行

需要 macOS 14 或更高版本，以及包含 Swift Testing 的 Swift 6 工具链。首次构建需要联网下载 Sparkle 2.11.1。以下命令在仓库根目录执行。

```sh
swift test
sh Scripts/build-preview.sh
open .build/preview/热键路由.app
```

预览版只使用示例数据。按 1 或 2 模拟选择，按 Esc 取消，无需授予系统权限。

要测试实际路由，先退出其他版本，再构建菜单栏应用。

```sh
sh Scripts/build-monitor.sh
```

打开脚本最后输出的 .app 路径。默认使用临时签名，重新构建后可能需要再次授权。可设置环境变量 `ROUTER_SIGN_ID` 指定本机签名身份。该构建未经公证。

开发版将规则保存到 `~/Library/Application Support/HotkeyRouterDevelopment/routes.json`。它使用独立的应用标识，不加载发行版更新源。更新请重新构建。提交问题前请检查诊断内容并移除隐私信息。

## Try the preview

Use macOS 14 or later and a Swift 6 toolchain with Swift Testing. SwiftPM downloads Sparkle 2.11.1 on the first build. From the repository root, run

```sh
swift test
sh Scripts/build-preview.sh
open .build/preview/热键路由.app
```

Press 1 or 2 to simulate a choice, or Esc to cancel. The preview uses sample data and needs no privacy permissions.

## Build the menu bar app

Quit other versions first. Run `sh Scripts/build-monitor.sh` and open the .app at the path printed on the last line. The script uses ad hoc signing by default. Set `ROUTER_SIGN_ID` to use a local signing identity. Local builds are unnotarized and may require renewed permissions after a rebuild.

Development builds use a separate bundle identifier and store rules in `~/Library/Application Support/HotkeyRouterDevelopment/routes.json`. They omit the distribution update feed. Rebuild from source to update.
