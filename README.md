# Iggy

An iPhone keyboard with swipe typing, and a voice dictation app that works from that keyboard in any app.

**Status: written and partly tested, not yet run on an iPhone.** The decoding and text-processing core is compiled and tested on Linux (28 tests). The app and keyboard (UIKit, SwiftUI, audio, speech) were written without Xcode, so they have only been syntax-checked. Expect to fix some compile errors and device behaviour on the first build.

## What it does

| Area            | Features                                                                                                                                                                                                                                                                                                      |
| --------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Swipe keyboard  | Swipe decoding over 46,000 English words, three alternatives, learns the words you pick, tap typing with spatial autocorrect and completions, backspace removes a swiped word, undo for autocorrect, auto-capitalization, double-space full stop, caps lock, space-bar cursor, numbers and symbols, dark mode |
| Dictation       | Record in the app or from the keyboard's mic key, live preview, on-device Apple recognition or any Whisper-compatible cloud API, automatic language detection (cloud), transcribe audio and video files                                                                                                       |
| Clean-up        | Filler removal, "new line" / "new paragraph" / "scratch that", optional AI rewrite with Claude                                                                                                                                                                                                                |
| Modes           | Default, Message, Email, Note, Verbatim, plus your own with custom AI instructions                                                                                                                                                                                                                            |
| Command mode    | Select text, tap the wand, say "make this shorter" or "translate to Spanish"; also available in the app                                                                                                                                                                                                       |
| Personalization | Dictionary (recognizer hints, transcript fixes, swipeable on the keyboard), spoken snippets                                                                                                                                                                                                                   |
| History         | Searchable history with the original transcript, word count and words per minute                                                                                                                                                                                                                              |

Swipe accuracy on simulated noisy gestures for the 3,000 most common words: 92% first choice, 99% in the top three, about 1 ms per decode in a debug build. Real fingers will differ; the simulator is in `GestureSimulator.swift`.

## Build

You need a Mac with Xcode 15 or later, and an Apple developer account to run on a phone.

```sh
brew install xcodegen
xcodegen            # creates Iggy.xcodeproj from project.yml
open Iggy.xcodeproj
```

1. In `project.yml`, set `DEVELOPMENT_TEAM` and replace `com.example` with your own identifier. Make the same change to `AppGroup.id` and the `Signal` names in `Shared/AppGroup.swift`, then run `xcodegen` again.
2. Run the `Iggy` scheme on your iPhone.
3. In the app, open Settings › Set up the keyboard and follow the steps.

Run the core tests anywhere Swift is installed:

```sh
cd Packages/IggyCore && swift test
```

## How keyboard dictation works

iOS does not let keyboard extensions use the microphone. The mic key opens the Iggy app, which starts a listening session and keeps the microphone open in the background (iOS shows its orange indicator). You switch back, and from then on the mic key starts and stops recordings through signals between the two processes. The transcript comes back through the shared app group and the keyboard inserts it. This needs Allow Full Access; swipe typing does not.

## Layout

- `Packages/IggyCore/Sources/SwipeCore`: keyboard geometry, lexicon, swipe and tap decoders
- `Packages/IggyCore/Sources/DictationCore`: settings, transcript formatter, AI request building
- `Keyboard/`: the keyboard extension
- `App/`: the dictation app
- `Shared/`: app-group storage and signals used by both

## iPhone Duo

Both targets size themselves from their container, not the screen, so they follow the outer and inner displays as the phone opens, closes and rotates. On the wide inner display the keys stop growing at 560 points and sit in the centre so swipes stay short. This follows Apple's "Preparing your app for iPhone Duo" guidance but has not been run on a Duo or its simulator; the fold region and vertical bars are not handled specially.

## Known gaps

- English only on the keyboard. No emoji page, key-press popups, haptics or long-press accents.
- The decoder uses word frequency but not the previous word, so it cannot tell "put" from "pit" by context.
- Opening the app from the keyboard uses an unofficial route through the responder chain. It may break in an iOS update and may draw App Review questions.
- No on-device Whisper model yet; the best accuracy currently needs the cloud engine.
- API keys are entered by the user and stored in the Keychain. There is no account system or server.

## Word list

`en_words.txt` is derived from the [wordfreq](https://github.com/rspeer/wordfreq) project, whose data is licensed CC BY-SA 4.0. If you distribute the app, keep this attribution and note the share-alike terms for the list.
