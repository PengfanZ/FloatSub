# FloatSub

**Live translated subtitles for any video on your Mac.** Understand foreign videos that have no subtitles. FloatSub listens to your Mac's sound, writes down what people say and shows a translation in a floating box over your video. It is free and everything runs on your Mac, so there is no account, API key or subscription.

**English** | [简体中文](README.zh-CN.md) | [Website](https://pengfanz.github.io/FloatSub/)

[**Download for Mac**](https://github.com/PengfanZ/FloatSub/releases/latest/download/FloatSub.zip) (Apple silicon, macOS 14.4 or later)

![FloatSub showing live English subtitles over a video with Japanese speech](docs/media/demo-en.gif)

*Auto-detect on an M1 Pro with Japanese remembered from the last session, shown with the original caption timing. The speech is a computer voice and the video is a drawing.*

### On a real film

[![FloatSub showing live Simplified Chinese subtitles over a film with English dialogue](docs/media/film-demo-play.webp)](https://pengfanz.github.io/FloatSub/#film)

*[Watch the 20-second clip with sound](https://pengfanz.github.io/FloatSub/#film). FloatSub's live subtitles are at the bottom and the film's own Chinese subtitles are at the top. Replay on an M1 Pro with measured caption timing, using Auto-detect with English remembered from the last session. Film: [Tears of Steel](https://mango.blender.org/), (CC) Blender Foundation | mango.blender.org, [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/). Excerpt with subtitles added.*

## Features

- **Works over your player.** Captions float above YouTube, a video file or a call, and clicks pass through to the app below.
- **Shows words while people speak.** The original words appear first, then the translation fills in below them.
- **19 spoken languages.** Pick one or let FloatSub detect it, then choose from 21 subtitle languages.
- **Private.** Speech recognition and translation run on your Mac. FloatSub does not save audio or transcripts.
- **Offline after setup.** Each language pack downloads once. If you play a language whose pack is missing while you are offline, FloatSub tells you which one.
- **No extra audio driver.** FloatSub uses the audio capture built into macOS.

## Install

1. [Download FloatSub.zip](https://github.com/PengfanZ/FloatSub/releases/latest/download/FloatSub.zip), open it and move FloatSub to Applications.
2. Open FloatSub. macOS will say it cannot verify the app, because FloatSub is not notarized by Apple. Close the message.
3. Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. macOS asks once more: confirm that you want to open FloatSub, then use Touch ID or your password. You only do this once for each download. Apple explains this step in [Open a Mac app from an unknown developer](https://support.apple.com/guide/mac-help/mh40616/mac).

You can also [build it from source](DEVELOPMENT.md) with one command.

FloatSub needs about 2.5 GB of disk space for its models and several GB of memory while running. It was tested on an M1 Pro with 16 GB.

## First use

<img src="docs/media/menu.webp" width="300" align="right" alt="FloatSub menu with audio language, subtitle language, text size and background settings">

1. Click the captions bubble in the menu bar. FloatSub has no Dock icon.
2. Choose the **Audio** language spoken in the video and the **Subtitles** language you want to read. Subtitles start in your Mac's language.
3. Click **Preview and position**, drag the sample over your player, then click **Finish positioning**.
4. Click **Start captions** and allow access when macOS asks. If you need to, turn FloatSub on under **System Settings → Privacy & Security → Screen & System Audio Recording**, then quit and reopen it.
5. FloatSub downloads the speech pack for your language (about 30–40 MB) and reuses any existing translation model. Auto-detect first listens to a few seconds of speech, then downloads the pack for the language it hears. It remembers that language, so it starts sooner next time.
6. Play your video in a normal window. Click **Stop** before changing languages.

For a faster start next time, turn on **Load saved models at launch**. It uses several GB of memory while idle.

The menu follows your Mac's language and comes in English, Simplified Chinese and Traditional Chinese. To set it only for FloatSub, open **System Settings → General → Language & Region**, add FloatSub under **Applications** and reopen it.

## Languages

Japanese, English, Chinese, Korean, Cantonese, Spanish, French, German, Italian, Portuguese, Russian, Arabic, Hindi, Indonesian, Vietnamese, Thai, Dutch, Polish and Turkish. Ukrainian is also available as a subtitle language.

Subtitles can be Simplified or Traditional Chinese. Choose **Original** to show the speech without translating it. Accuracy varies by language and recording. A fixed audio language works better than auto-detect for short lines, music and accents, and starts sooner when the language is new. Auto-detect is least sure of Cantonese, so choose that one yourself.

## Good to know

- **Speed:** in test clips on an M1 Pro, FloatSub showed a useful translated phrase after about 1.5 seconds at the median across 23 of 24 synthetic clips. One clip missed the reference phrase.
- **Translation timing.** By default, translations appear as you speak and can change as more words arrive. Turn off **Translate unfinished phrases** to see the original immediately and wait for a complete translation after a pause or four seconds of speech.
- **Music and noise** can cause wrong captions, and a busy Mac may skip lines.
- **Protected (DRM) video:** FloatSub captures sound only, never your screen, so the picture stays visible. This was checked with a live game in Safari. Other players may differ.
- **Full screen:** exclusive full screen and some Spaces may hide the captions. Try a normal window first.
- **All sound is included.** FloatSub hears every app, including calls. Start it only when you want captions for what is playing.

## Help and feedback

Found a problem or want the menu in your language? [Open an issue](https://github.com/PengfanZ/FloatSub/issues). If FloatSub helps you, a star makes it easier for others to find.

## License

FloatSub is free under the [MIT license](LICENSE). It is built with [Silero VAD](https://github.com/snakers4/silero-vad) and [llama.cpp](https://github.com/ggml-org/llama.cpp), using [TinyASR](https://github.com/dkaraush/tinyasr) for speech recognition and language detection and Qwen3 4B for translation. Libraries and models keep their own licenses. See [DEVELOPMENT.md](DEVELOPMENT.md) to build, test or change it.
