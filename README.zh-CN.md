# FloatSub

**给 Mac 上的视频加上实时翻译字幕。** FloatSub 会听取 Mac 正在播放的声音，识别其中的语音，并把译文显示在视频上方的悬浮字幕框里。所有处理都在你的 Mac 上完成，不需要账号、API 密钥或订阅。

[English](README.md) | **简体中文** | [网站](https://pengfanz.github.io/FloatSub/zh/)

[**下载 Mac 版**](https://github.com/PengfanZ/FloatSub/releases/latest/download/FloatSub.zip)（Apple 芯片，macOS 14 或更高版本）

![FloatSub 为日语视频显示实时中文字幕](docs/media/demo-zh.gif)

*这是 FloatSub 在 M1 Pro 上的真实字幕，未加速。语音为电脑合成，视频画面为插画。*

## 功能

- **悬浮在播放器上方。** 可用于 YouTube、本地视频或通话，鼠标点击会穿过字幕，不影响操作。
- **边说边显示。** 先显示原文，译文随后在下方逐步出现。
- **支持 20 种语音语言。** 可以手动选择，也可以自动检测，字幕有 21 种语言可选。
- **保护隐私。** 语音识别和翻译都在本机运行，不保存录音或字幕文本。
- **设置完成后可离线使用。** 只有首次下载模型时需要联网。
- **无需安装虚拟声卡。** 直接使用 macOS 自带的音频捕获功能。

## 安装

1. [下载 FloatSub.zip](https://github.com/PengfanZ/FloatSub/releases/latest/download/FloatSub.zip)，解压后把 FloatSub 移到“应用程序”文件夹。
2. 打开 FloatSub。由于它没有经过 Apple 公证，macOS 会提示无法验证，请先关闭提示。
3. 打开**系统设置 → 隐私与安全**，向下滚动并点按**仍要打开**。详细说明见 Apple 的[打开来自未知开发者的 Mac App](https://support.apple.com/zh-cn/guide/mac-help/mh40616/mac)。

你也可以用一条命令[从源码构建](DEVELOPMENT.md)（英文）。

模型大约占用 3 GB 磁盘空间，运行时需要数 GB 内存。已在 16 GB 内存的 M1 Pro 上测试。

## 首次使用

<img src="docs/media/menu.webp" width="300" align="right" alt="FloatSub 菜单，可设置语音语言、字幕语言、文字大小和背景">

App 界面目前是英文，下面保留了按钮的英文名称。

1. 点按菜单栏里的字幕气泡图标。FloatSub 不会出现在程序坞中。
2. 在 **Audio** 中选择视频里说的语言，在 **Subtitles** 中选择想看的字幕语言。
3. 点按 **Preview and position**，把示例字幕拖到播放器上，然后点按 **Finish positioning**。
4. 点按 **Start captions**，并在 macOS 询问时允许访问。如有需要，请在**系统设置 → 隐私与安全**的屏幕与系统音频录制选项中启用 FloatSub，然后退出并重新打开。
5. 等待首次设置完成。FloatSub 会下载模型并为你的 Mac 做准备，在 M1 Pro 上可能需要 10 分钟以上。
6. 在普通窗口中播放视频。切换语言前请先点按 **Stop**。

想让下次启动更快，可以打开 **Load saved models at launch**，但空闲时也会占用数 GB 内存。

## 支持的语言

日语、英语、中文、韩语、粤语、西班牙语、法语、德语、意大利语、葡萄牙语、俄语、阿拉伯语、印地语、印尼语、越南语、泰语、荷兰语、波兰语、土耳其语和乌克兰语。

中文字幕可选简体或繁体。在 **Subtitles** 中选择 **Original**，则只显示原文，不翻译。准确度因语言和录音而异。遇到短句、音乐或口音时，手动选择语言比自动检测更准确。

## 使用须知

- **速度：** 在 M1 Pro 上的测试片段中，开始说话后约 2 到 3 秒出现第一批文字。
- **草稿可能有误。** 说话过程中的译文只是推测，有时甚至意思相反。短暂停顿或连续说话四秒后，完整的译文会替换草稿，下一句开始时再上移并变暗。
- **音乐和噪音**可能导致错误字幕，Mac 繁忙时可能会漏掉几句。
- **部分视频无法使用。** 受版权保护（DRM）的视频、独占全屏和某些桌面空间可能会阻止音频捕获或字幕显示，请先尝试普通窗口。
- **会听取所有声音。** 包括其他 App 和通话，请只在需要字幕时启动。

## 帮助与反馈

遇到问题或想增加语言？请[提交 issue](https://github.com/PengfanZ/FloatSub/issues)，用中文也可以。如果 FloatSub 对你有帮助，点一颗星能让更多人找到它。

## 许可证

FloatSub 以 [MIT 许可证](LICENSE)免费开源，使用了 [WhisperKit](https://github.com/argmaxinc/WhisperKit) 和 [llama.cpp](https://github.com/ggml-org/llama.cpp)，以及 Whisper Large v3 Turbo 和 Qwen3 4B 模型。各依赖库和模型遵循各自的许可证。
