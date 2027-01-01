# FloatSub

**给 Mac 上的视频加上实时翻译字幕。** 没有字幕的外语视频，也能看懂。FloatSub 会听取 Mac 正在播放的声音，识别其中的语音，并把译文显示在视频上方的悬浮字幕框里。FloatSub 完全免费，所有处理都在你的 Mac 上完成，不需要账号、API 密钥或订阅。

[English](README.md) | **简体中文** | [网站](https://pengfanz.github.io/FloatSub/zh/)

[**下载 Mac 版**](https://github.com/PengfanZ/FloatSub/releases/latest/download/FloatSub.zip)（Apple 芯片，macOS 14.4 或更高版本）

![FloatSub 为日语视频显示实时中文字幕](docs/media/demo-zh.gif)

*这是 FloatSub 快速模式在 M1 Pro 上的实际字幕，未加速。语音为电脑合成，视频画面为插画。*

### 真实影片演示

[![FloatSub 为英语影片显示实时简体中文字幕](docs/media/film-demo-play.webp)](https://pengfanz.github.io/FloatSub/zh/#film)

*[观看 20 秒有声片段](https://pengfanz.github.io/FloatSub/zh/#film)。下方是 FloatSub 的实时字幕，上方是影片自带的中文字幕。在 M1 Pro 上使用快速模式回放，按实际字幕出现时间展示。影片：[Tears of Steel](https://mango.blender.org/)，(CC) Blender Foundation | mango.blender.org，[CC BY 3.0](https://creativecommons.org/licenses/by/3.0/)。内容为节选，并添加了字幕。*

## 功能

- **悬浮在播放器上方。** 可用于 YouTube、本地视频或通话，鼠标点击会穿过字幕，不影响操作。
- **边说边显示。** 先显示原文，译文随后在下方逐步出现。
- **支持 19 种语音语言。** 可以手动选择，也可以自动检测，字幕有 21 种语言可选。
- **保护隐私。** 语音识别和翻译都在本机运行，不保存录音或字幕文本。
- **设置完成后可离线使用。** 每个语音包只需联网下载一次。
- **无需安装虚拟声卡。** 直接使用 macOS 自带的音频捕获功能。

## 安装

1. [下载 FloatSub.zip](https://github.com/PengfanZ/FloatSub/releases/latest/download/FloatSub.zip)，解压后把 FloatSub 移到“应用程序”文件夹。
2. 打开 FloatSub。由于它没有经过 Apple 公证，macOS 会提示无法验证，请先关闭提示。
3. 打开**系统设置 → 隐私与安全**，向下滚动并点按**仍要打开**。macOS 会再问一次：确认要打开 FloatSub，再用触控 ID 或密码验证。每次下载新版本后只需做一次。详细说明见 Apple 的[打开来自未知开发者的 Mac App](https://support.apple.com/zh-cn/guide/mac-help/mh40616/mac)。

你也可以用一条命令[从源码构建](DEVELOPMENT.md)（英文）。

模型大约占用 3 GB 磁盘空间，运行时需要数 GB 内存。已在 16 GB 内存的 M1 Pro 上测试。

## 首次使用

<img src="docs/media/menu-zh.webp" width="300" align="right" alt="FloatSub 菜单，可设置语音语言、字幕语言、文字大小和背景">

1. 点按菜单栏里的字幕气泡图标。FloatSub 不会出现在程序坞中。
2. 在**语音**中选择视频里说的语言，在**字幕**中选择想看的字幕语言。字幕默认使用 Mac 的语言。
3. 点按**预览并调整位置**，把示例字幕拖到播放器上，然后点按**完成调整**。
4. 点按**开始字幕**，并在 macOS 询问时允许访问。如有需要，请在**系统设置 → 隐私与安全 → 录屏与系统录音**中启用 FloatSub，然后退出并重新打开。
5. 选定语音语言后，默认使用**快速**模式，由 TinyASR 识别语音。**混合**模式先用 TinyASR 显示草稿，再由 Qwen3-ASR 校正。也可全程使用 **Qwen3-ASR**。自动检测使用 Qwen3-ASR。每个 TinyASR 语音包约 30–40 MB，已有的翻译模型可继续使用。
6. 在普通窗口中播放视频。切换语言前请先点按**停止**。

想让下次启动更快，可以打开**启动时加载已保存的模型**，但空闲时也会占用数 GB 内存。

菜单会跟随 Mac 的语言，有简体中文、繁体中文和英文。想单独设置，请打开**系统设置 → 通用 → 语言与地区**，在“应用程序”中添加 FloatSub 并选择语言，然后重新打开它。

## 支持的语言

日语、英语、中文、韩语、粤语、西班牙语、法语、德语、意大利语、葡萄牙语、俄语、阿拉伯语、印地语、印尼语、越南语、泰语、荷兰语、波兰语和土耳其语。乌克兰语仅支持字幕输出。

中文字幕可选简体或繁体。在**字幕**中选择**仅显示原文**，则不翻译。准确度因语言和录音而异。遇到短句、音乐或口音时，手动选择语言比自动检测更准确。

## 使用须知

- **速度：** 在 M1 Pro 上的测试片段中，快速模式在 24 段合成语音中有 23 段显示了目标短语，延迟中位数约 1.5 秒。
- **译文显示时机。** 默认边说边译，随着上下文增多，译文可能会改变。关闭**翻译未说完的语句**后，原文仍会立即显示，短暂停顿或连续说话四秒后再显示完整译文。
- **音乐和噪音**可能导致错误字幕，Mac 繁忙时可能会漏掉几句。
- **受版权保护（DRM）的视频：** FloatSub 只捕获声音，不会捕获屏幕，因此画面会正常显示。已在 Safari 中用直播比赛验证，其他播放器可能有所不同。
- **全屏：** 独占全屏和某些桌面空间可能会遮住字幕，请先尝试普通窗口。
- **会听取所有声音。** 包括其他 App 和通话，请只在需要字幕时启动。

## 帮助与反馈

遇到问题或想增加语言？请[提交 issue](https://github.com/PengfanZ/FloatSub/issues)，用中文也可以。如果 FloatSub 对你有帮助，点一颗星能让更多人找到它。

## 许可证

FloatSub 以 [MIT 许可证](LICENSE)免费开源，使用了 [Silero VAD](https://github.com/snakers4/silero-vad)、[MLX](https://github.com/ml-explore/mlx) 和 [llama.cpp](https://github.com/ggml-org/llama.cpp)，通过 [TinyASR](https://github.com/dkaraush/tinyasr) 和 Qwen3-ASR 0.6B 识别语音，通过 Qwen3 4B 翻译。各依赖库和模型遵循各自的许可证。
