<div align="center">
  <img src="docs/icon.png" width="76" alt="">
  <h1>Hotkey Router</h1>
  <p>Keep your shortcuts. Choose what they do in each Mac app.</p>
  <p><strong><a href="https://github.com/hereiswink/HotkeyRouter-Releases/releases/tag/v26.2.12">Download the Mac trial ↗</a></strong>　·　<a href="https://github.com/hereiswink/hotkey-router/issues">Report an issue</a>　·　<a href="README.md">简体中文</a></p>
  <p><sub>Apple Silicon　·　macOS 14 or later　·　26.2.12　·　Chinese interface</sub></p>
</div>

## Trying to find a command, but getting a screenshot instead?

Suppose your editor and a screenshot tool both use <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>A</kbd>. Once Hotkey Router confirms the conflict, press that shortcut again to choose an action.

<p align="center">
  <img src="docs/shortcut-en.gif" width="900" alt="The chooser lists Find Action first and Capture Area second. Capture once, then make Find Action the default for the editor.">
  <br><sub>Illustration with translated labels · Press a number once, or hold Command to remember the choice.</sub>
</p>

**Take a screenshot just this once**<br>
Press <kbd>2</kbd> in the chooser. The next time you use the shortcut, you’ll get both options again.

**Always find commands in this editor**<br>
Press <kbd>⌘</kbd> + <kbd>1</kbd> in the chooser. Find Action opens now and whenever you press <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>A</kbd> in this editor. Other apps keep their own settings.

## Get started

1. **Install the app.** Download the DMG from the [release page](https://github.com/hereiswink/HotkeyRouter-Releases/releases/tag/v26.2.12), verify it against the matching SHA-256 file and drag the app into Applications. This locally signed trial is not notarized, so macOS may block it.
2. **Check for conflicts.** The app starts in read-only mode. Open Shortcut Checkup (快捷键体检) to see which menu commands share a shortcut with a global action.
3. **Enable automatic routing.** Grant the requested permissions in System Settings → Privacy & Security. The first keypress goes through and can trigger the original action. Try again once the conflict is confirmed.

## Frequently asked questions

<details>
<summary><strong>How do I cancel, change a preference or pause routing?</strong></summary>

Press <kbd>Esc</kbd> to cancel. Select Ask Every Time (每次询问) for the conflict on the home screen to clear a preference. Option-click the menu bar icon to pause or resume routing.

</details>

<details>
<summary><strong>Why doesn’t the chooser appear for every shortcut?</strong></summary>

Hotkey Router needs a unique menu command in the active app and a verifiable recipient for the global shortcut. Commands hidden inside an editor may be undetectable. Conflicts involving switching between two input sources are also supported.

The development build lists matching settings separately, including the launcher shortcuts of Skydive and uTools when both are running. A match or a delivery notification alone cannot establish a conflict. Verification requires an actual keypress, a unique foreground menu command and a verified external response or input source change.

In the development build, “仅读菜单” means key listening is unavailable and only menus can be read. Once listening resumes, Shortcut Lab can detect shortcuts containing Command or Control, function keys and Option-Space directly. Other combinations such as Option-Tab require a unique matching command in the frontmost app’s menu.

Start a check in Shortcut Lab (快捷键实验室), switch to the target app and press the combination within 30 seconds. Choose a harmless shortcut because the original action can still run. Return to the home screen for results. Routing history shows where an action was sent, which doesn’t guarantee it completed.

</details>

<details>
<summary><strong>What permissions and network access does the app use?</strong></summary>

In the development build, open the permission guide from Home or Settings. It follows System Settings and checks access as you go. If Hotkey Router is missing from the list, drag its icon from the guide or add the app using the plus button. You control each permission and can dismiss the guide at any time.

Accessibility lets the app read menus and perform actions. Input Monitoring lets it detect shortcuts. Routing happens on your Mac. The trial uses Sparkle to check for updates online. You can turn this off in Settings.

</details>

---

Created and maintained by [@hereiswink](https://github.com/hereiswink) · AI collaborator **GPT (OpenAI Codex)**

[Contributing](CONTRIBUTING.md) · [MIT license](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.md)
