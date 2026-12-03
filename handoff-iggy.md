# active-memory handoff: Iggy (iPhone swipe keyboard + dictation app)

**Handoff #1** · 2026-12-03 · Lineage: #1 (2026-12-03): built the Iggy keyboard and dictation app, tested the core, pushed to GitHub, opened draft PR #1; app not yet built in Xcode or run on a phone

## 0. Instructions for Claude (read first)

You are continuing work from a previous chat. That chat is gone; this file is the complete context and the source of truth.

1. Read this whole file before replying.
2. Follow sections 3 (Style), 4 (Hard rules) and 5 (Corrections) in every reply, for the rest of this chat. They override your defaults.
3. Use the values in section 8 exactly. Never round, re-estimate, or "correct" them.
4. Do not suggest anything listed in section 7 (Changed / rejected) again unless the user brings it up.
5. Code word: None active. If the user types /amcodeword, start every reply with the phrase they choose (default "Yes Boss!").
6. Your first reply: at most 5 lines covering the goal, the current state, and the next step (section 11). Mention any files from section 13 that were not attached. Ask the questions in section 12 if there are any. End with "Ready to continue with <next step>?" Then wait for the user's go.

## 1. Mission

- **Goal:** An iPhone swipe keyboard plus a voice dictation app in the style of Wispr Flow / superwhisper, with their other features (modes, command mode, dictionary, snippets, history, file transcription). The project is called Iggy.
- **Done looks like:** The app and keyboard run on the user's iPhone (an iPhone Duo foldable), and the user can swipe-type and dictate in any app.
- **Why it matters / context:** The user asked for "a swipe keyboard that's the best in the world for my iPhone and also an app that's like flow or whisper that has better dictation along with the same capabilities". Neither claim ("best in the world", "better dictation") has been demonstrated; do not state them as achieved.

## 2. About the user (as relevant to this work)

- Non-technical. Said: "I don't know how to do what you are saying" and "Tell me step by step how to do it and if you can please just do it".
- Owns a Mac named "Macbook-Pro-M5-Max" with Xcode installed (user confirmed "yes").
- Owns an iPhone Duo (Apple foldable); cares about the inner display, "When it's open".
- GitHub account `ieperez5993-glitch`; repository `ieperez5993-glitch/Iggy-`.

## 3. Style & communication

- **Language:** English.
- **Tone:** Direct, plain, no jargon without a short explanation.
- **Reply length:** Very short. A hook in the user's setup (Pith) asks for replies under 80 tokens.
- **Formatting:** Minimal; numbered steps when giving instructions.
- **Working style:** Do the work rather than explaining how; ask only when the user's decision is truly needed. The user gives short approvals ("Proceed", "I approve", "Retry").
- **Avoid:** Long explanations, asking the user to run technical steps they could be spared, overclaiming quality.

## 4. Hard rules (word for word)

1. "Also remember the other features the apps have and include that" (features of Wispr Flow / superwhisper-style apps).
2. "Tell me step by step how to do it and if you can please just do it"
3. iPhone Duo support targets the inner display: "When it's open".
4. Treat the user's email address as private; never send it to an external service without explicit approval.
5. No model identifiers in commit messages, PR titles or bodies, or code comments.
6. Develop on branch `claude/determined-davinci-lt05g8`; push to no other branch without explicit permission (the user separately approved creating `main`).
7. Never approve or merge a pull request unless the user asks.
8. Do not skip or disable tests to get green; no force-push over others' work.

## 5. Corrections log

| #   | Claude did                                                          | The user wanted                                                                                                                                                               |
| --- | ------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1   | Built the first version without the comparison apps' extra features | "Also remember the other features the apps have and include that"                                                                                                             |
| 2   | Reported that pushing was blocked and described manual steps        | "Push through the git connector"; then "Yes create and I don't know how to do what you are saying"; then "Tell me step by step how to do it and if you can please just do it" |
| 3   | Asked which iPhone Duo state to support                             | "When it's open"                                                                                                                                                              |
| 4   | Said the Mac could not be reached from the cloud session            | "yes on my computer now" (wants it run on the Mac now)                                                                                                                        |

## 6. Decisions

| Decision                                                                    | Why                                                                   |
| --------------------------------------------------------------------------- | --------------------------------------------------------------------- |
| Push the code to GitHub, create `main`, open a PR                           | User approved ("Proceed", "Yes create", "I approve")                  |
| Set `RECAP_ALLOW_DESTRUCTIVE_GIT=1` on the user's Default cloud environment | A hook blocked `git push`; user approved the environment change       |
| Add iPhone Duo (open, inner display) support                                | User asked                                                            |
| Keys stop growing at 560 points wide and are centred on wide displays       | Claude's design choice for the Duo inner display; user did not object |
| Core logic in a pure-Swift package tested on Linux                          | Claude's choice; no Mac was available in the cloud session            |

## 7. Changed / rejected

- Pushing by writing `.claude/settings.local.json` → environment variable set through the environment settings (the first route was denied; not worked around).
- Writing files to GitHub through the API contents endpoint → normal `git push` (the API write was refused).
- Attaching the Mac to the cloud session → a session started on the Mac itself (the Mac's folders are listed but not offered to cloud sessions).
- ❌ Clean "hello" swipe decoding as "help" (fixed by adding an endpoint error term).

## 8. Data & facts (exact)

| Item                                               | Value                                                                                                                      |
| -------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------- |
| Repository                                         | `ieperez5993-glitch/Iggy-`                                                                                                 |
| Working branch                                     | `claude/determined-davinci-lt05g8`                                                                                         |
| Pull request                                       | #1, draft, https://github.com/ieperez5993-glitch/Iggy-/pull/1                                                              |
| PR head commit                                     | `06b83b5387a7c03c39c55354242eea0faf3ab5f4`                                                                                 |
| `main` created at commit                           | `dc27886`                                                                                                                  |
| PR state on 2026-12-03                             | open draft, `mergeable_state: clean`, 0 checks, 0 reviews, 0 comments                                                      |
| Commits                                            | `dc27886` core; `9e2f740` keyboard extension and app; `bf9c625` ignore plugin folder; `06b83b5` wide displays / iPhone Duo |
| Core tests                                         | 28 pass (11 SwipeCore, 17 DictationCore)                                                                                   |
| Word list                                          | 46,727 words, from wordfreq, CC BY-SA 4.0                                                                                  |
| Simulated swipe accuracy (3,000 most common words) | 92% first choice, 99% top three, about 1 ms per decode (debug build)                                                       |
| Test thresholds                                    | top1 > 0.85, top3 > 0.95                                                                                                   |
| Decoder defaults                                   | sampleCount 24, locationSigma 0.4, shapeSigma 0.18, frequencyWeight 0.25, endpointSigma 0.7, endpointRadius 1.35           |
| Tap decoder                                        | sigma 0.5, frequencyWeight 0.25, maxKeyDistance 1.5                                                                        |
| Max keyboard key-area width                        | 560 points                                                                                                                 |
| iOS target                                         | iOS 17, SWIFT_VERSION 5.0                                                                                                  |
| Bundle id (placeholder)                            | `com.example.iggy`                                                                                                         |
| App group (placeholder)                            | `group.com.example.iggy`                                                                                                   |
| URL scheme                                         | `iggy://dictate`                                                                                                           |
| Default clean-up model                             | `claude-haiku-5-5`                                                                                                         |
| Anthropic endpoint / version                       | `https://api.anthropic.com/v1/messages`, `2023-06-01`                                                                      |
| Pending-result freshness                           | 60 s                                                                                                                       |
| Linux test command                                 | `docker run --rm -v "$PWD":/pkg -w /pkg swift:6.0-noble swift test` (run in `Packages/IggyCore`)                           |
| Mac build commands                                 | `brew install xcodegen`, `xcodegen`, `open Iggy.xcodeproj`                                                                 |
| Queued Mac task card                               | "Build Iggy in Xcode and install on iPhone", task_4fb0cdc4                                                                 |
| Environment flag still set                         | `RECAP_ALLOW_DESTRUCTIVE_GIT=1` on the Default environment                                                                 |

## 9. People, terms & names

- **People:** The user: owner of the project and the devices.
- **Terms & nicknames:** "flow" = Wispr Flow; "whisper" = superwhisper / Whisper-style dictation; "iPhone duo" = Apple's foldable iPhone; "the git connector" = the GitHub connection used to push.
- **Names in use:** Project `Iggy`; targets `Iggy` (app) and `IggyKeyboard` (keyboard extension); package `IggyCore` with `SwipeCore` and `DictationCore`; folders `App/`, `Keyboard/`, `Shared/`, `Packages/IggyCore/`; `project.yml`; `README.md`; `en_words.txt`.

## 10. Work state

| Item                                                                                | Status                  | Version / location      | Notes                                                           |
| ----------------------------------------------------------------------------------- | ----------------------- | ----------------------- | --------------------------------------------------------------- |
| `Packages/IggyCore` (swipe + tap decoders, lexicon, formatter, AI request building) | Final, tested           | commit `dc27886` onward | 28 tests pass on Linux                                          |
| `Keyboard/` (keyboard extension)                                                    | Written, never compiled | `9e2f740`, `06b83b5`    | Syntax-checked only; expect compile errors on first Xcode build |
| `App/` (dictation app: Dictate, History, Modes, Dictionary, Settings)               | Written, never compiled | `9e2f740`, `06b83b5`    | Same                                                            |
| `Shared/AppGroup.swift`                                                             | Written, never compiled | `9e2f740`               | Placeholder ids must be replaced                                |
| `project.yml`                                                                       | Written                 | repo root               | `DEVELOPMENT_TEAM: ""` and `com.example` must be set            |
| `README.md`                                                                         | Final                   | repo root               | States status, build steps, known gaps                          |
| Draft PR #1                                                                         | Open                    | link in section 8       | Scheduled check-ins have stopped                                |
| Build and install on iPhone                                                         | Not started             | user's Mac              | Needs a Claude Code session on the Mac                          |

Known gaps (from the README): English only; no emoji page, key popups, haptics or long-press accents; decoder ignores the previous word; opening the app from the keyboard uses an unofficial route; no on-device Whisper model; the Duo fold region is not handled specially; never run on a Duo or its simulator.

## 11. Next steps

1. **Next action:** In a Claude Code session running on the user's Mac, clone `ieperez5993-glitch/Iggy-`, check out `claude/determined-davinci-lt05g8`, run `brew install xcodegen` and `xcodegen`, set `DEVELOPMENT_TEAM` and replace `com.example` in `project.yml` and `Shared/AppGroup.swift`, then build the `Iggy` scheme in Xcode and fix compile errors.
2. Install on the iPhone connected by cable; in the app open Settings › Set up the keyboard.
3. Test swipe typing and keyboard dictation on the phone, including the Duo inner display.
4. Push fixes to the branch; mark PR #1 ready only when the user asks.

## 12. Open questions ⚠️

- Apple developer team id and the real bundle identifier to replace `com.example`: not given.
- Whether to remove `RECAP_ALLOW_DESTRUCTIVE_GIT=1` from the Default environment: offered, not answered.
- Which cloud transcription service and API keys the user wants, if any: not given.

## 13. Re-attach checklist

Nothing to attach. The code is in the GitHub repository; the new chat needs access to `ieperez5993-glitch/Iggy-`.

---

<sub>Audit: 13/13 sections · 8 rules · 4 corrections · 26 data points · secrets removed: none found · generated by active-memory</sub>
