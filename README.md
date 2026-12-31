<div align="center">

# 🎙️ TinyVoice

### Hold a key. Speak. It's typed. ✨

**Free, open-source dictation for Mac.** A tiny [Wispr Flow](https://wisprflow.ai) alternative that runs on your Mac.<br>
🔒 No cloud · 💸 No subscription · 👤 No account · 🪶 43 MB

[![Tests](https://github.com/PGHQdev/TinyVoice/actions/workflows/test.yml/badge.svg)](https://github.com/PGHQdev/TinyVoice/actions/workflows/test.yml)
[![Latest release](https://img.shields.io/github/v/release/PGHQdev/TinyVoice?color=ff9f0a&label=release)](https://github.com/PGHQdev/TinyVoice/releases/latest)
[![MIT license](https://img.shields.io/github/license/PGHQdev/TinyVoice?color=141414)](LICENSE)
![macOS 13 or later](https://img.shields.io/badge/macOS-13%2B%20·%20Apple%20silicon-141414?logo=apple)
[![GitHub stars](https://img.shields.io/github/stars/PGHQdev/TinyVoice?style=social)](https://github.com/PGHQdev/TinyVoice)

[🌐 Website and live demo](https://pghqdev.github.io/TinyVoice/) · [⚡ Install](#-install) · [⌨️ Use](#%EF%B8%8F-use) · [❓ FAQ](#-faq)

<img src="docs/demo.svg" alt="TinyVoice demo: hold Right Option, speak, release, and the text appears at the cursor" width="820">

</div>

## ⚡ Install

Paste this in Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/PGHQdev/TinyVoice/main/install.sh | sh
```

You need an Apple silicon Mac (M1 or later) with macOS 13 or later. TinyVoice opens and guides you through two permissions, your key and a first test:

- 🎤 **Microphone**, to hear you.
- ♿ **Accessibility**, to see the hold key and paste the text.

Then hold your key, speak, and release. 🎉 The app lives in the menu bar, and Settings can open the guide again.

<details>
<summary>🔄 Update or uninstall</summary>

TinyVoice checks GitHub once a day and installs a new version after your Mac is unused for five minutes. It does not restart by itself while you have dictations that are not saved. In Settings, you can check now, turn off automatic installs, or turn off the daily check. An update installs only if it has the same signature as your copy.

Version 0.1.0 cannot update itself. Run the install command again, and allow the two permissions one more time.

To uninstall, turn off Open at Login, quit TinyVoice and delete it from Applications. Your history and dictionary stay in `~/Library/Application Support/TinyVoice` until you delete that folder.

</details>

## 💛 Why TinyVoice

- 🔒 **Private.** Speech recognition runs on your Mac. The app goes online only for updates from GitHub and for a language that you choose to download. You can turn off the automatic checks.
- ✈️ **Works offline.** The speech model is inside the app.
- 🌍 **77 languages.** English, Russian and Ukrainian are inside. Others are one download of 30 to 40 MB.
- 🗣️ **Spoken commands.** Say "new line", "new paragraph" or "scratch that".
- ⚡ **Fast.** On an M1, text is typically ready about 0.25 s after you release the key.
- 🪶 **Tiny.** 43 MB with the model, and about 67 MB of memory while it waits.
- 🧹 **Clean text.** It removes fillers like "um" and doubled small words. It does not rewrite your sentences.
- 📖 **Learns your words.** A dictionary for names, plus corrections it can repeat for you.
- 🎧 **Keeps your music at full quality.** If your default microphone is a Bluetooth headset, it uses the Mac's own microphone when the lid is open.
- 🔄 **Updates itself.** New versions install while you are away from your Mac, or when you choose.
- 🔴 **Microphone off by default.** It runs only while you dictate.

## 🥊 TinyVoice vs Wispr Flow

| | 🎙️ TinyVoice | Wispr Flow |
| --- | --- | --- |
| 💸 Price | Free | Free with a weekly word limit, or $15 a month |
| 🧠 Transcription | On your Mac | In the cloud |
| 🔓 Source code | Open, MIT | Closed |
| 💻 Platforms | Mac with Apple silicon | Mac, Windows, Linux, iPhone, iPad, Android |
| 🌍 Languages | 77, you choose one at a time | 100+, with automatic detection |
| ✍️ AI rewriting | No, it removes filler words | Yes |

<sub>From Wispr Flow's [pricing](https://wisprflow.ai/pricing) and [data controls](https://wisprflow.ai/data-controls) pages, December 2026. TinyVoice is not affiliated with Wispr Flow.</sub>

## ⌨️ Use

| Action | Keys |
| --- | --- |
| Dictate | Hold Right Option, speak, release |
| Dictate hands-free | Double-tap Right Option. Press it once to finish |
| Discard | Esc |
| Paste the last dictation again | Control + Command + V |
| Correct the last dictation | Control + Command + E |

The bubble shows when to speak:

- Small circle that turns: the microphone starts. Wait.
- White bars: speak. Orange bars: hands-free mode is on.
- Dots with a moving light: TinyVoice transcribes.

If a dictation goes wrong, the bubble says it in words, for example when it hears no speech or when no text field is active.

The menu bar icon has your last five dictations. **Settings…** has the hold key (Option or Control on either side, Right Command, Right Shift, Fn, or F13 to F19), the language, the microphone, spoken commands, Open at Login, history and updates. If you choose Fn, set "Press 🌐 key to" to "Do Nothing" in System Settings > Keyboard.

In English, TinyVoice removes "um", "uh" and doubled small words, such as "the the". It does not rewrite your sentences.

### 🗣️ Spoken commands

In English, say a command with a short pause before and after it:

| Say | Result |
| --- | --- |
| "new line" | Starts a new line |
| "new paragraph" | Leaves an empty line |
| "scratch that" | Removes the sentence before it |

Without the pauses, the words stay text: "we launched a new line of products". You can turn off the commands in Settings.

### 🌍 Languages

Choose a language in Settings. TinyVoice downloads its model from [Hugging Face](https://huggingface.co/TelegramMessenger/TinyASR), checks it, and keeps it in `~/Library/Application Support/TinyVoice/Languages`. After that, it works offline. The menu lists the languages you used, for a quick change.

TinyVoice uses one language at a time. The accuracy is different for each language: see the [TinyASR results](https://github.com/dkaraush/tinyasr#readme).

### 🕘 History

TinyVoice saves your last 1,000 dictations in `~/Library/Application Support/TinyVoice/history.json`. The file is not encrypted. Turn off Save History in Settings to keep new dictations in memory only.

Press Control + Command + E to fix your last dictation, or choose Correct on any dictation in the history. For a fix of one to three words, TinyVoice offers to make the same replacement in every future dictation.

### 📖 Dictionary

Add entries in the window, or edit `dictionary.txt` in the same folder. Use one entry per line:

```
Supabase
my email -> me@example.com
```

The first form helps TinyVoice hear a name. At most 32 such words have an effect. The second replaces spoken text with written text.

## ❓ FAQ

**Is TinyVoice free?**<br>
Yes. It is MIT-licensed, with no paid plan and no word limit.

**Does it send my voice anywhere?**<br>
No. Audio is processed in memory on your Mac and is not saved. The app goes online only for updates from GitHub and for a language that you choose to download. You can turn off the automatic checks.

**How accurate is it?**<br>
In English, it got about 95 of 100 words right in our test on 60 LibriSpeech recordings. We did not measure the other languages. It uses [TinyASR](https://huggingface.co/TelegramMessenger/TinyASR), a small open speech model.

**Does it work on Intel Macs, Windows or Linux?**<br>
No. It needs a Mac with Apple silicon.

**Is it safe to run the install command?**<br>
You can read [`install.sh`](install.sh) first. It downloads the latest release, checks it against its checksum, and puts it in Applications. The app is not notarized by Apple.

## 🛠️ Develop

To build from source, you need the Xcode Command Line Tools and [Rust](https://rustup.rs). `make install` builds the app and puts it in Applications. The first build downloads about 36 MB. Without an Apple Development certificate, macOS asks for the permissions again after each rebuild.

To release, raise both version numbers in `Info.plist` and run `make dist`. Then attach `TinyVoice.zip`, `TinyVoice.zip.sha256` and `version.txt` from `build/dist` to a GitHub release. This needs the self-signed `TinyVoice` certificate in your keychain. Builds from source do not update themselves.

`make test` runs the tests. To run audio files through the dictation path:

```sh
build/TinyVoice.app/Contents/MacOS/TinyVoice --transcribe speech.wav
```

Put `--language de` before the files for another language that you downloaded in Settings.

## 🚧 Limits

- If the default microphone is a Bluetooth headset, TinyVoice uses the built-in one, unless you choose the headset in Settings. This keeps your media at full quality. With the lid closed, or on a Mac without a built-in microphone, it uses the headset.
- Paste sends Cmd+V by key position, so it fails on the plain Dvorak layout.

## ⭐ Like it?

Star the repo, so more people can find it. Found a bug? [Open an issue](https://github.com/PGHQdev/TinyVoice/issues).

## 📄 License

MIT. TinyASR and its models are Apache-2.0. Silero VAD is MIT.
