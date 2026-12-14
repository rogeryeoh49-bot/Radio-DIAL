# VI radio guide

[Back to README](../README.md) · [中文](#中文)

The global shortcut works from any app. In the default hold mode, navigating immediately plays the selected station; releasing the shortcut closes the full-screen selector. Favorites appear first and display a gold star to the left of the station name; a loading spinner appears on the right while connecting. VI radio uses a short selection tone and trackpad haptics instead of loading static; favorite stations give stronger feedback. Turn Off pauses playback and closes the selector. Song titles and artists appear on separate lines with matching typography. The current station remains available.

#### Shortcuts and playback modes

In **Settings → VI radio**, enable or disable the global shortcut, record a custom shortcut, or choose toggle mode. Station switching can play immediately (the default) or wait for Space, Return or a logo click. In confirmation mode, releasing the opening shortcut closes without confirming the preview. In press mode, press the shortcut once to open and again to close without changing playback; Return or click confirms a station.  

#### Navigation and artwork

Shift-Tab also browses backward. Previous/next keys are customizable in VI radio settings. Navigation hints appear after 5 seconds without key presses, clicks or scrolling. The hints hide again on those actions. Moving the mouse does not reset the timer. Caps Lock can still be assigned as a custom navigation key and retains its normal macOS behavior. Station logos preload around the current selection and stay cached between openings. You can also open the selector from **View** or the **VI radio** card in Themes.

#### macOS compatibility

The shortcut uses native macOS hotkey registration and requires no Accessibility or Input Monitoring permission. If another app or macOS has reserved the shortcut, choose another combination; the View and Themes entries remain available. The overlay opens on the screen containing the pointer and can join Spaces and full-screen apps where macOS permits it; protected system screens are excluded.

### VI radio backdrop

VI radio uses a live, full-window dark HUD material behind a separate black dimming layer. Settings → VI radio includes independent Blur strength and Darkness sliders, a live preview, and Reset background. Both values are remembered across launches; the defaults are 100% material strength and 0% darkness. Blur strength blends the native material with the desktop rather than setting a Gaussian radius. Station artwork and text stay in an independent, sharp foreground layer. Opening and closing use a 220 ms transition; Reduce Motion disables the foreground scale effect.

No screen capture, screen-recording permission or continuous screenshot loop is used. The blur strength belongs to macOS's native material and cannot be set to an exact Gaussian radius. Its appearance can vary with the macOS version and accessibility settings; Reduce Transparency may make the background opaque. This is the permission-free native implementation, not a guaranteed 30–50-point Gaussian defocus.

## 中文

[返回 README](../README.zh-CN.md)

全局快捷键在任何应用中均可使用。在默认的按住模式下，切换到某个电台时会立即播放，松开快捷键就会关闭全屏选择器。收藏电台排在最前面，名称左侧有金色星标，连接时右侧会显示加载动画。选择电台时会有短提示音和触控板触感反馈，取代加载时的静电杂音，收藏电台的反馈更强。选择「Turn Off」会暂停播放并关闭选择器。歌名和艺人分行显示，使用一致的排版。当前电台仍可选择。

#### 快捷键和播放模式

在 **设置 → VI radio** 中，可以开关全局快捷键、录制自定义组合键，或选择切换模式。切台可以立即播放（默认），也可以等按下空格、回车或点击标志后再播放。在确认模式下，松开用于打开选择器的快捷键会关闭界面，预览中的电台不会被选中。在按键切换模式下，按一次打开，再按一次关闭，原有播放不受影响。用回车或点击确认电台。

#### 浏览和电台标志

Shift + Tab 也可向后浏览。前进和后退键可在 VI radio 设置中修改。连续 5 秒没有按键、点击或滚动时会显示导航提示，执行其中任一操作后提示会再次隐藏。移动鼠标不会重置计时。Caps Lock 可设为自定义导航键，并保留 macOS 原有行为。选择器会预加载当前电台附近的标志，并在关闭后保留缓存。你也可以通过 **View（视图）** 菜单或主题设置里的 **VI radio** 卡片打开选择器。

#### macOS 兼容性

快捷键使用 macOS 原生注册机制，无需辅助功能或输入监控权限。如果组合键已被其他应用或 macOS 占用，可以换一个，也可以继续从 View 菜单或主题设置打开选择器。界面在鼠标指针所在的屏幕上打开。在 macOS 允许的情况下，也可以覆盖其他桌面空间和全屏应用。受保护的系统界面除外。

### VI radio 背景

VI radio 使用覆盖整个窗口的实时深色 HUD 材质，上方叠有独立的黑色调暗层。「设置 → VI radio」提供独立的模糊强度和暗度滑块、实时预览和背景重置。两项数值会在应用重启后保留，默认分别为 100% 材质强度和 0% 暗度。模糊强度控制原生材质与桌面画面的混合比例。电台封面和文字位于独立的清晰前景层。打开和关闭时有 220 毫秒的过渡动画，启用「减弱动态效果」会关闭前景缩放。

背景无需截屏、屏幕录制权限或持续截图。模糊程度由 macOS 原生材质决定，无法指定精确的高斯模糊半径，也无法保证达到 30–50 点的高斯模糊效果。外观可能随 macOS 版本和辅助功能设置而变化，启用「降低透明度」可能使背景变成不透明。
