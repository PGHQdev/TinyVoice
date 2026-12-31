# TinyVoice

Dictation for Mac. Hold a key, speak, release: the text appears at your cursor, in any app.

- Free and open source. No account and no subscription.
- Private. Speech recognition runs on your Mac, and the app makes no network requests.
- Small. The app is about 41 MB, model included.
- Fast. On an M1, text is typically ready about 0.25 s after you release the key.

English only for now. It uses [TinyASR](https://huggingface.co/TelegramMessenger/TinyASR).

## Install

You need an Apple silicon Mac with macOS 13 or later.

```sh
curl -fsSL https://raw.githubusercontent.com/PGHQdev/TinyVoice/main/install.sh | sh
```

Then allow two permissions when macOS asks:

- Microphone, to hear you.
- Accessibility, to see the hold key and paste the text.

Run the same command to update. macOS asks for the two permissions again after an update, because the release has no Apple developer certificate. To uninstall, turn off Open at Login, quit TinyVoice and delete it from Applications. Your history and dictionary stay in `~/Library/Application Support/TinyVoice` until you delete that folder.

## Use

| Action | Keys |
| --- | --- |
| Dictate | Hold Right Option, speak, release |
| Dictate hands-free | Double-tap Right Option. Press it once to finish |
| Discard | Esc |

The bubble shows when to speak:

- Small circle that turns: the microphone starts. Wait.
- White bars: speak. Orange bars: hands-free mode is on.
- Dots with a moving light: TinyVoice transcribes.

The menu bar icon has your last five dictations, the history and dictionary window, the choice of hold key (Right Option, Right Command or Fn), and Open at Login. If you choose Fn, set "Press 🌐 key to" to "Do Nothing" in System Settings > Keyboard.

TinyVoice removes "um", "uh" and doubled small words, such as "the the". It does not rewrite your sentences.

### History

TinyVoice saves your last 1,000 dictations in `~/Library/Application Support/TinyVoice/history.json`. The file is not encrypted. Turn off Save History in the menu to keep new dictations in memory only.

Choose Correct on a dictation to fix its text. TinyVoice then offers to make the same replacement in every future dictation.

### Dictionary

Add entries in the window, or edit `dictionary.txt` in the same folder. Use one entry per line:

```
Supabase
my email -> me@example.com
```

The first form helps TinyVoice hear a name. At most 32 such words have an effect. The second replaces spoken text with written text.

## Develop

To build from source, you need the Xcode Command Line Tools and [Rust](https://rustup.rs). `make install` builds the app and puts it in Applications. The first build downloads about 36 MB. Without an Apple Development certificate, macOS asks for the permissions again after each rebuild.

`make dist` makes the two files to attach to a GitHub release: `TinyVoice.zip` and `TinyVoice.zip.sha256`.

`make test` runs the tests. To run audio files through the dictation path:

```sh
build/TinyVoice.app/Contents/MacOS/TinyVoice --transcribe speech.wav
```

## Limits

- If the default microphone is a Bluetooth headset, TinyVoice uses the built-in one. This keeps your media at full quality. With the lid closed, or on a Mac without a built-in microphone, it uses the headset.
- Paste sends Cmd+V by key position, so it fails on the plain Dvorak layout.

## License

MIT. TinyASR and its models are Apache-2.0. Silero VAD is MIT.
