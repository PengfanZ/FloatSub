# FloatSub

A macOS menu bar prototype for watching Japanese videos with floating Simplified Chinese or English subtitles. Recognition and translation run on your Mac. No API key, microphone, Python service or separate model server is needed.

## Build on Apple silicon

Use macOS 14 or later with Swift 6 from Xcode 16 or newer, or the matching Command Line Tools. In Terminal, from the unzipped project directory, run

```sh
bash build.command
open dist/FloatSub.app
```

The first build needs internet access for Swift packages and the pinned llama.cpp framework. The script verifies the framework checksum, compiles a release build and signs it locally. You can move the app to Applications before launching. It has no Dock icon. Look for the captions bubble in the menu bar.

## First use

1. Click the captions bubble. Choose **简体中文** (default) or **English**. Click **Preview and position**, drag the sample over your player, then click **Finish positioning**. Adjust text size, background opacity and the Japanese line as desired.
2. Click **Start translating** while online. Allow capture when macOS prompts you. If necessary, enable FloatSub under System Settings → Privacy & Security → Screen & System Audio Recording, then quit and reopen the app. A new ad-hoc build may require permission again.
3. Reserve several GB for the first model download and Core ML compilation. The first Core ML setup can take over 10 minutes on an M1 Pro. Reopen the menu to see elapsed time. Models and the tokenizer stay in `~/Library/Application Support/FloatSub`. Capture starts after model loading.
4. Play Japanese dialogue. Live captions pass clicks through to the player. Click **Stop** before switching languages. Quit to release model memory.

### Faster startup

FloatSub loads local Whisper and Qwen3 models concurrently. For a faster Start button, enable **Load saved models at launch** after first setup. On subsequent launches FloatSub prepares the models in the background. This option is off by default because it uses several GB of memory while idle. Capture still requires Start. Stop keeps both models in memory for the next session, including language changes. Quit to free the memory.

Core ML can recompile models after system or app changes. The elapsed timer includes preparation time. The file check below reports model setup, reuse, recognition and translation times separately from the deliberate waits for subtitle dismissal.

After setup, quit and relaunch with Wi-Fi off to check offline operation. If a download was interrupted, reconnect and retry. To reset the model cache, quit and move the FloatSub application support folder aside.

## Privacy and limitations

ScreenCaptureKit captures the system mix, including other apps and calls. Start only when you want to caption that audio. FloatSub subscribes to audio buffers only and does not save recordings or transcript files. It downloads model files from Hugging Face and runs inference locally. The last two Japanese lines provide context until you stop.

The app waits for a short pause or four seconds of speech, then transcribes and translates each phrase. It keeps at most two pending clips so it may skip lines on a busy Mac. Background music can trigger incorrect captions. DRM, exclusive full screen and some Spaces may prevent capture or display. Try windowed video first. Latency and translation quality depend on the hardware and audio source.

## Development

Run `bash build.command` before `bash test.command` on macOS to fetch the framework. The test script locates Swift Testing on Command Line Tools installations. Linux runs only the portable CaptionCore tests with `swift test`. The macOS GitHub Actions workflow packages an ad-hoc signed app for testing. It is not Apple-notarized.

- [WhisperKit](https://github.com/argmaxinc/WhisperKit) with the [Core ML Whisper Large v3 Turbo 632 MB variant](https://huggingface.co/argmaxinc/whisperkit-coreml)
- [llama.cpp](https://github.com/ggml-org/llama.cpp) with [Qwen3 4B Q4_K_M](https://huggingface.co/Qwen/Qwen3-4B-GGUF), using Metal and non-thinking prompts

The project license covers the FloatSub source. Dependencies and model weights retain their respective licenses.

## Local checks on macOS

Quit FloatSub first. To check both languages without capturing system audio, generate a short Japanese sample and run the app from the repository root.

```sh
mkdir -p .build/checks
say -v Kyoko -o .build/checks/sample.aiff '今日はいい天気ですね。明日は東京に行きます。'
afconvert -f WAVE -d LEI16@16000 .build/checks/sample.aiff .build/checks/sample.wav
app=dist/FloatSub.app/Contents/MacOS/FloatSub
"$app" --check-file .build/checks/sample.wav
```

The file check accepts up to 30 seconds of mono 16 kHz audio. It prints the transcript and translations so you can check the meaning. Expect good weather today and a trip to Tokyo tomorrow. It checks for nonempty output, a visible click-through panel and automatic dismissal. A failed check exits with a nonzero status. After setup, repeat with networking disabled to verify the cache.

For system audio, run `open -n dist/FloatSub.app --args --check-capture` and play Japanese speech from another app. The check stops capturing after one phrase or 12 seconds, then displays both translations and exits. It does not print live dialogue.
