# FloatSub

A macOS menu bar prototype for watching Japanese videos with floating Simplified Chinese or English subtitles. Recognition and translation run on your Mac. No API key, microphone, Python service or separate model server is needed.

## Build on Apple silicon

Use macOS 14 or later with Xcode 16 or newer. Open Xcode once to complete setup. In Terminal, from the unzipped project directory, run

```sh
bash build.command
open dist/FloatSub.app
```

The first build needs internet access for Swift packages and the pinned llama.cpp framework. The script verifies the framework checksum, compiles a release build and signs it locally. You can move the app to Applications before launching. It has no Dock icon. Look for the captions bubble in the menu bar.

## First use

1. Click the captions bubble. Choose **简体中文** (default) or **English**. Click **Preview and position**, drag the sample over your player, then click **Finish positioning**. Adjust text size, background opacity and the Japanese line as desired.
2. Click **Start translating** while online. Reserve several GB for the first model download and Core ML compilation. Reopen the menu to see progress. Models stay in `~/Library/Application Support/FloatSub`.
3. Allow system audio capture when macOS prompts you. If necessary, enable FloatSub under System Settings → Privacy & Security → Screen & System Audio Recording, then quit and reopen the app.
4. Play Japanese dialogue. Live captions pass clicks through to the player. Click **Stop** before switching languages. Quit to release model memory.

After setup, quit and relaunch with Wi-Fi off to check offline operation. If a download was interrupted, reconnect and retry. To reset the model cache, quit and move the FloatSub application support folder aside.

## Privacy and limitations

ScreenCaptureKit captures the system mix, including other apps and calls. Start only when you want to caption that audio. FloatSub subscribes to audio buffers only and does not save recordings or transcript files. It downloads model files from Hugging Face and runs inference locally. The last two Japanese lines provide context until you stop.

The app waits for a short pause or four seconds of speech, then transcribes and translates each phrase. It keeps at most two pending clips so it may skip lines on a busy Mac. Background music can trigger incorrect captions. DRM, exclusive full screen and some Spaces may prevent capture or display. Try windowed video first. Audio capture, latency and translation accuracy need testing on actual Mac hardware.

## Development

Run `bash build.command` before `swift test -c release` on macOS to fetch the framework. Linux runs only the portable CaptionCore tests with `swift test`. The macOS GitHub Actions workflow packages an ad-hoc signed app for testing. It is not Apple-notarized.

- [WhisperKit](https://github.com/argmaxinc/WhisperKit) with the [Core ML Whisper Large v3 Turbo 632 MB variant](https://huggingface.co/argmaxinc/whisperkit-coreml)
- [llama.cpp](https://github.com/ggml-org/llama.cpp) with [Qwen3 4B Q4_K_M](https://huggingface.co/Qwen/Qwen3-4B-GGUF), using Metal and non-thinking prompts

The project license covers the FloatSub source. Dependencies and model weights retain their respective licenses.
