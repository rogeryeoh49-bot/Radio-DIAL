# Release Radio DIAL

[Back to README](../README.md) · [中文](#中文)

### Sparkle update releases

Radio Dial uses Sparkle for update checks. The General settings option controls automatic download and installation; automatic checks remain enabled when it is off. Before distributing the first Sparkle-enabled version, publish `appcast.xml` on the repository's `main` branch. Existing installations need to install that version once before they can receive Sparkle updates.

Keep only the latest published version in the What's new section of both READMEs; link to GitHub Releases for older versions.

For every later release, increment both `CFBundleShortVersionString` and the numeric `CFBundleVersion` in `Info.plist`. Write release notes as an HTML fragment, then run `./prepare-update.sh path/to/notes.html`. Attach `Radio-Dial-macOS.zip`, `Radio-Dial-macOS.zip.sha256` and `install.sh` from the output directory to the matching draft GitHub release before publishing it. For a new stable version, set the release as latest, verify that all three assets are available under `/releases/latest/download/`, then publish the generated `appcast.xml` to `main`. The Sparkle signing key is stored in the macOS Keychain under account `org.radiodial.macos`; preserve a secure backup of this private key. Never commit it to the repository. Build and test the update from an older installed Sparkle-enabled release before announcing it.

## 中文

### 通过 Sparkle 发布更新

Radio DIAL 使用 Sparkle 检查更新。「通用」设置中的选项控制是否自动下载和安装。关闭该选项后，应用仍会自动检查更新。分发首个支持 Sparkle 的版本前，请先将 `appcast.xml` 发布到仓库的 `main` 分支。现有用户需要先安装一次该版本，之后才能收到 Sparkle 更新。

每次发布时，中英文 README 的更新内容仅保留最新正式版本，历史版本通过 GitHub Releases 查看。

以后每次发布新版本时，都要递增 `Info.plist` 里的 `CFBundleShortVersionString` 和数字版的 `CFBundleVersion`。将发布说明写成 HTML 片段，再运行 `./prepare-update.sh path/to/notes.html`。发布前，将输出目录中的 `Radio-Dial-macOS.zip`、`Radio-Dial-macOS.zip.sha256` 和 `install.sh` 上传到对应的 GitHub Release 草稿。正式版发布时设为最新版本，确认三份附件均可通过 `/releases/latest/download/` 下载后，再将生成的 `appcast.xml` 发布到 `main`。Sparkle 签名密钥保存在 macOS 钥匙串的 `org.radiodial.macos` 账户下。请安全备份私钥，切勿提交到仓库。对外发布前，请从已安装的较旧 Sparkle 版本实际测试一次更新。
