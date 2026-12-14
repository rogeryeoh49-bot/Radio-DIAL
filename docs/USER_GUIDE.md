# Radio DIAL user guide

[Back to README](../README.md) · [中文](#中文)

## Using Radio DIAL

- Select a station to play it. Right-click for stream tests, favorites, podcast downloads and other actions.
- Use the record button to choose a format and optional track-based splitting when metadata is available.
- Open the top-right menu for the sleep timer, schedules, playlists and Settings.
- In **Settings → Player**, preview themes and choose equalizer presets. Stream Monitor is under Network.
- In **Settings → Shortcuts**, customize playback, recording, volume, mute and mini-player keys, or restore defaults.
- Keep the app running and your Mac awake for scheduled actions. Radio DIAL does not wake a sleeping Mac.
- Settings and downloaded podcasts are stored in `~/Library/Application Support/Radio Dial`; recordings default to `~/Music/Radio Dial`.

### VI radio selector

A GTA-inspired way to browse radio without leaving your current app.

![VI radio keyboard controls: Option + Q opens the selector; grave, Tab and left/right arrows browse stations; W cycles HUD pages; up/down arrows switch categories.](../assets/keyboard-controls.svg)

> The diagram previews the upcoming HUD controls. In the current release, W is not assigned to HUD navigation and the up/down arrows also browse stations.

Hold the global shortcut from any app to open the selector. In default hold mode, browsing plays the selected station immediately and releasing the shortcut closes the overlay. Favorites appear first with a gold star, and station changes give audible and trackpad feedback.

**Settings → VI radio** lets you customize the global shortcut and navigation keys, use press-to-toggle mode, or require confirmation with Space, Return or a logo click. Shift-Tab also browses backward. In confirmation mode, closing without confirming preserves playback. Turn Off pauses playback and closes the selector.

The native shortcut does not require Accessibility or Input Monitoring permission. You can also open VI radio from View or Themes. Full-screen and Spaces support is subject to macOS restrictions.

[More about VI radio navigation and background](VI_RADIO.md)

### Self Radio

Enable **Settings → Self Radio** to follow audio from other apps. Music and Spotify can provide track information and artwork. System audio detection requires macOS 14.2+ and System Audio Recording permission; supported players may also request Automation access. See [implementation and limitations](../SELF_RADIO.md).

### Getting started

The interactive tour introduces station search, themes, Cover Flow and VI radio controls. Replay it via **Help → Getting Started…** or **Settings → General → Getting Started…**.

## 中文

[返回 README](../README.zh-CN.md)

## 使用 Radio DIAL

- 选择电台即可播放；右键可测试音频流、收藏或下载播客。
- 录音按钮支持选择格式，并在有曲目信息时按曲目分段。
- 右上角菜单提供睡眠定时器、定时任务、播放列表和设置。
- 在「设置 → 播放器」预览主题与均衡器预设；音频流监视器位于「网络」。
- 在「设置 → 快捷键」修改播放、录音、音量、静音和迷你播放器按键，也可恢复默认设置。
- 定时任务需保持应用运行及 Mac 唤醒，应用无法唤醒睡眠中的 Mac。
- 设置和已下载的播客保存在 `~/Library/Application Support/Radio Dial`，默认录音目录为 `~/Music/Radio Dial`。

### VI radio 电台选择器

在不离开当前应用的情况下，体验 GTA 风格的电台切换。

![VI radio 键盘操作：Option + Q 打开选择器，反引号、Tab 和左右方向键切换电台，W 循环切换 HUD 页面，上下方向键切换类别。](../assets/keyboard-controls.svg)

> 图中展示了即将推出的 HUD 操作方式。目前发布的版本中，W 尚未用于 HUD 页面切换，上下方向键仍用于切换电台。

在任何应用中按住全局快捷键即可打开选择器。默认按住模式下，切台立即播放，松开快捷键即关闭界面。收藏电台置顶并显示金色星标，切台伴有提示音与触控板反馈。

在「设置 → VI radio」中可以自定义全局快捷键和导航键，选择按键切换模式，或使用空格、回车及点击标志确认播放。Shift + Tab 也可向后浏览。确认模式下，未确认便关闭界面会保留原播放状态。Turn Off 会暂停播放并关闭选择器。

原生快捷键无需辅助功能或输入监控权限，也可以从视图菜单或主题设置打开 VI radio。全屏与桌面空间支持取决于 macOS 系统限制。

[更多 VI radio 导航及背景说明](VI_RADIO.md#中文)

### Self Radio

在「设置 → Self Radio」开启后，即可跟随其他应用播放的音频。音乐和 Spotify 可提供曲目信息及封面。系统音频检测需要 macOS 14.2 或更新版本及系统音频录制权限，部分播放器也需要自动化权限。参见 [实现与限制](../SELF_RADIO.md)。

### 入门引导

交互式引导介绍电台搜索、主题、Cover Flow 和 VI radio 操作。可通过 Help → Getting Started… 或 Settings → General → Getting Started… 重新查看。
