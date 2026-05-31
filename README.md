# SlackGif

Keyboard-driven screen capture for macOS. Recordings, GIFs, and screenshots land straight on the clipboard — no mouse, no save dialog, no upload step. Built for the case where you record something and immediately ⌘V it into Slack.

## What it does

Six hotkeys, all under ⌃⌥⌘ + right-hand letter. Each recording hotkey toggles (press once to start, again to stop). Screenshots fire instantly.

| Hotkey | Action | Output | Delivery |
| --- | --- | --- | --- |
| ⌃⌥⌘J | Full-screen video | `.mp4` | Clipboard |
| ⌃⌥⌘I | Region video (drag crosshair) | `.mp4` | Clipboard |
| ⌃⌥⌘L | Full-screen GIF | `.gif` | Floating preview to drag |
| ⌃⌥⌘P | Region GIF | `.gif` | Floating preview to drag |
| ⌃⌥⌘K | Full-screen screenshot | `.png` | Clipboard |
| ⌃⌥⌘O | Region screenshot (native macOS crosshair) | `.png` | Clipboard |

GIFs get a floating preview window instead of the clipboard because Slack flattens pasted animated GIFs to a single frame. The preview is draggable, and a real drag-drop into Slack animates inline.

All output goes to `~/SlackGifs/`. The folder is a rolling buffer of the last 5 captures; older files are pruned automatically. No archive.

## Build

```sh
./build.sh
open SlackGif.app
```

Requires macOS 14+, Xcode command-line tools, Swift 5.9+. Output is `SlackGif.app` in the project root.

## Permissions

First launch prompts for Screen Recording (System Settings → Privacy & Security → Screen & System Audio Recording). The binary is ad-hoc signed, so every rebuild produces a new code signature and macOS will re-prompt. Build once and leave it.

## License

MIT.
