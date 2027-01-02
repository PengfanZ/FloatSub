# Development

## Build

Use macOS 14.4 or later on Apple silicon, with Swift 6 from Xcode 16 or newer, or the matching Command Line Tools. Install stable Rust with Cargo (edition 2024 support) to build TinyASR.

```sh
bash build.command
open dist/FloatSub.app
```

TinySetup.sh builds the pinned TinyASR Rust library with its C API and checks that the headers match. The first build needs internet access for the pinned llama.cpp framework and Silero detector. The script verifies the framework checksum, compiles a release build and signs it locally. macOS ties the audio permission to the signature. If your keychain has a code signing certificate named "FloatSub Local Signing", the script uses it and macOS keeps the permission across builds. Otherwise a new build may need permission again.

`bash release.command` builds the last commit in a temporary folder and writes `dist/FloatSub.zip` with its checksum.

## Notarizing a release

Run `bash release.command` from the commit you intend to distribute. Check the version and checksum before submitting. The existing ZIP and installed app stay unchanged.

- `bash notarize.command --check` tests hardened runtime signing and ZIP extraction in a temporary directory with an ad-hoc signature. It does not contact Apple or produce a distribution build.
- To submit, install a [Developer ID Application certificate](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/) with its private key. Store notarization credentials locally with `xcrun notarytool store-credentials FloatSub` using the interactive prompts. Keep passwords and private keys out of the repository.
- Run `security find-identity -v -p codesigning` and copy the 40-character fingerprint of the intended Developer ID Application identity. Run `DEVELOPER_ID_SHA1=YOUR_FINGERPRINT bash notarize.command --submit`. If you used another Keychain profile, also set `NOTARY_PROFILE`.

The submission signs the framework and app with secure timestamps, uploads the ZIP to Apple and waits for acceptance. It staples the ticket to the app, repacks it, and checks the extracted app with Gatekeeper. Only publish the resulting ZIP and checksum from the printed `dist/notary-*` directory. Keep the submission record private. The script does not publish to GitHub.

## Tests and libraries

Run `bash build.command` before `bash test.command` on macOS to fetch the native libraries and VAD model. The test script locates Swift Testing on Command Line Tools installations. Linux runs only the portable CaptionCore tests with `swift test`. The macOS GitHub Actions workflow packages an ad-hoc signed app for testing. It is not Apple-notarized.

- [TinyASR](https://github.com/dkaraush/tinyasr) on the CPU for speech recognition, with its `tinylid` model for Auto-detect. Both are in the same static library and the app downloads their models.
- System audio comes from a [Core Audio tap](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps). Do not use ScreenCaptureKit for it, even with the video discarded: it registers a screen capture, and protected video can go blank while one is running. A tap without permission reports no error and delivers only silence.
- [Silero VAD v6](https://huggingface.co/FluidInference/silero-vad-coreml) on the CPU. Each 32 ms frame reuses 4 ms of context. The detector keeps up to 680 ms of leading audio, clears its state after every 2 s without speech and finishes speech after 224 ms of inactivity.
- [llama.cpp](https://github.com/ggml-org/llama.cpp) with [Qwen3 4B Q4_K_M](https://huggingface.co/Qwen/Qwen3-4B-GGUF), using Metal and non-thinking prompts

The project license covers the FloatSub source. Dependencies and model weights retain their respective licenses.

## Translate the menu

The app's text lives in `Resources/<language>.lproj`, with the English text as the key. To add a language, copy `zh-Hans.lproj`, translate the right side of each line and add the language code to `CFBundleLocalizations` in `Info.plist` and to `languages` in `LocalizationTests.swift`. The tests fail if any text is missing or no longer used. Language names come from macOS.

To see the app in another language, quit it and run `open dist/FloatSub.app --args -AppleLanguages '(zh-Hans)'`.

## Local checks on macOS

Quit FloatSub first. To check Japanese to Simplified Chinese and English without capturing system audio, generate a short Japanese sample and run the app from the repository root.

```sh
mkdir -p .build/checks
say -v Kyoko -o .build/checks/sample.aiff '今日はいい天気ですね。明日は東京に行きます。'
afconvert -f WAVE -d LEI16@16000 .build/checks/sample.aiff .build/checks/sample.wav
app=dist/FloatSub.app/Contents/MacOS/FloatSub
"$app" --check-file .build/checks/sample.wav
```

For a different pair, append the audio and subtitle codes. For example, use `"$app" --check-file .build/checks/sample.wav auto fr` for automatic detection and French subtitles. Use `original` for transcription only. See [language codes](Sources/CaptionCore/Languages.swift) for choices including `zh` for Chinese audio and `zh-Hans` or `zh-Hant` for subtitles.

The file check accepts up to 30 seconds of mono 16 kHz audio. It prints the transcript and translations so you can check the meaning. Expect good weather today and a trip to Tokyo tomorrow. It checks for nonempty output, a visible click-through panel and automatic dismissal. A failed check exits with a nonzero status. After setup, repeat with networking disabled to verify the cache.

To replay a selected file in real time through the caption pipeline and print timestamped JSON updates, use `"$app" --replay-file .build/checks/sample.wav ja en`. Use `auto` instead of `ja` to include language detection. It starts without a last language unless you set `FLOATSUB_SEED_LANGUAGE=ja`, and it never changes the one saved by the app. Only the supplied file is read. This diagnostic never opens the audio tap.

For system audio, run `open -n dist/FloatSub.app --args --check-capture` and play Japanese speech from another app. The check stops capturing after one phrase or 12 seconds, then displays both translations and exits. It does not print live dialogue.

## Startup and model files

All speech streams through TinyASR for drafts and finals. TinyASR needs to know the language, so Auto-detect asks `tinylid` first. `LanguageDetection` holds the rule:

- Check each phrase after 1, 2 and 4 seconds of speech. Never rely on 1 second alone, because `tinylid` is often wrong that early.
- First choice: accept the language of the last session at 30% after 1 second. Accept any other at 65% after 2 seconds, or the best guess at 4.
- Change: it takes one check of at least 95% after 2 seconds, two checks of a phrase that add up to 150%, or agreement with the phrases just before it that adds up to 130%. Each earlier phrase counts once, because its checks hear the same words again.

Auto-detect remembers the last language in the app's settings and starts decoding with that speech pack at once, if it is cached. Nothing is shown until `tinylid` agrees. `TinyStream` keeps the latest 12 seconds of sound. If the guess was wrong, or the language changes, it decodes the unfinished part again with the right pack, so the opening words are not lost.

`tinylid` was right on 91% of 803 real recordings in 19 languages (FLEURS and VoxLingua107) after 2 seconds of speech, and on 98.5% after 4. Cantonese is the weakest: 15 of 20 after 4 seconds. The rule on those recordings:

| | 0.3.0 | 0.3.1 |
| --- | ---: | ---: |
| First choice right, no last language | 712 of 717 | 754 of 770 |
| First choice right, last language the same | | 777 of 791 |
| Wrong changes in 140 minutes of one language at a time | 0 | 4 |
| The same with film background 5 dB below the speech | 2 | 2 |
| Real changes found, of 90 | 89 | 88 |
| Median time to find them | 10.1 s | 4.6 s |

Test a new rule on long single-language speech as well as on changes. An earlier version changed on one sure check after 1 second. It looked better on short scripted clips, but made 20 wrong changes in the same 140 minutes.

The app downloads TinyASR packs and `tinylid` from a pinned GitHub commit and verifies their SHA-256 digests before caching. All modes use Qwen3 4B when translation is needed. For a faster Start button, enable **Load saved models at launch** after first setup. On subsequent launches FloatSub prepares the models in the background. This option is off by default because it uses several GB of memory while idle. Capture still requires Start. Stop keeps the translation model in memory for the next session, including language changes. Quit to free the memory.

System or app changes may cause the Metal kernels to compile again. The elapsed timer includes preparation time. The file check above reports model setup, recognition and translation times separately from the deliberate waits for subtitle dismissal.

After setup, quit and relaunch with Wi-Fi off to check offline operation. When a pack is missing, FloatSub names the language instead of captioning it with another pack. It keeps detecting, so captions return when the language changes back or the download succeeds. A download gives up after 10 seconds without data.

To test a missing pack without changing your own cache, copy the application support folder to another home, leave the pack out, and replay a file with `CFFIXED_USER_HOME` set to that home. Block the network with `sandbox-exec`. Denying `network*` alone makes downloads time out. Also denying the Mach service `com.apple.dnssd.service` makes them fail at once, as with Wi-Fi off. Send stderr to a file, because an unread pipe fills up and blocks the app.

If a download was interrupted, reconnect and retry. To reset the model cache, quit and move the FloatSub application support folder aside.
