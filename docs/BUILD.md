# Build Radio DIAL

[Back to README](../README.md) · [中文](#中文)

### Build and run

Run `./build.sh` with Xcode 26 or later selected as the developer toolchain. The build compiles the light and dark Dock icons for macOS 26 and later. It builds and locally signs `build/Radio Dial.app` for the current Mac. Use `./build.sh --universal` to build for Apple silicon and Intel. For a source build, install FFmpeg with Homebrew or set `FFMPEG_PATH`.

Use `./build.sh --debug` or `RADIO_DIAL_USAGE_URL= ./build.sh` for development builds without the shared usage endpoint.

Song identification can use the optional recognition environment. Install it with the two commands below. Without it, the app tries ShazamKit, which requires catalog access in the app’s signing configuration.

```sh
python3.12 -m venv "$HOME/Library/Application Support/Radio Dial/Recognition"
"$HOME/Library/Application Support/Radio Dial/Recognition/bin/python" -m pip install shazamio==0.8.1 truststore==0.10.4
```

## 中文

### 构建和运行

将开发工具链设为 Xcode 26 或更新版本后，运行 `./build.sh`。构建脚本会编译用于 macOS 26 及以上版本的浅色和深色程序坞图标，并为当前 Mac 构建及本地签名 `build/Radio Dial.app`。运行 `./build.sh --universal` 可同时支持 Apple 芯片和 Intel。若从源码构建，请通过 Homebrew 安装 FFmpeg，或设置 `FFMPEG_PATH`。

如果开发构建无需连接共享的使用统计端点，可以运行 `./build.sh --debug` 或 `RADIO_DIAL_USAGE_URL= ./build.sh`。

歌曲识别可以使用可选的识别环境。运行下面两条命令即可安装。未安装时，应用会尝试使用 ShazamKit，这要求应用的签名配置有曲库访问权限。

```sh
python3.12 -m venv "$HOME/Library/Application Support/Radio Dial/Recognition"
"$HOME/Library/Application Support/Radio Dial/Recognition/bin/python" -m pip install shazamio==0.8.1 truststore==0.10.4
```
