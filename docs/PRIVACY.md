# Privacy & usage statistics

[Back to README](../README.md) · [中文](#中文)

Radio DIAL is a personal, free and open-source project. I use basic usage statistics to understand how many people use the app and to guide continued development.

- **What is shared:** a random installation ID and app version, sent over HTTPS to the configured statistics service. Reports cover app launches, lightweight online status (normally once per minute), and the first successful playback per installation. Failed requests may be retried.
- **What is not shared:** station names, track titles, audio or account details. Servers may receive ordinary connection metadata, such as IP addresses.
- **Performance:** small asynchronous requests are designed to minimize overhead and operate independently of playback.
- **Your choice:** sharing is enabled by default unless you have opted out. Disable it anytime in **Settings → Privacy**; upgrades preserve your choice.

Optional Self Radio permissions are explained in [Self Radio implementation and limitations](../SELF_RADIO.md).

## 中文

[返回 README](../README.zh-CN.md)

Radio DIAL 是我的个人免费开源项目。我只是想了解有多少人在使用它，为后续持续开发和更新提供参考。

- **统计内容：** 通过 HTTPS 向配置的统计服务发送随机安装 ID 和应用版本，记录软件启动、轻量在线状态（通常每分钟一次）及每个安装实例的首次成功播放。失败请求可能重试。
- **隐私保护：** 不上传电台名称、歌曲名称、音频或账号详情。服务器可能接收到 IP 地址等常规网络连接元数据。
- **性能影响：** 使用小型异步网络请求，设计目标是尽量降低资源占用，不影响正常播放。
- **自主选择：** 未设置过偏好时默认开启，可随时在「设置 → 隐私」关闭，软件升级会保留关闭设置。

Self Radio 的可选系统权限参见 [Self Radio 的实现与限制](../SELF_RADIO.md)。
