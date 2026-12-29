# BloodDive

Use your Mac by talking to it. An independent take on OpenAI's [Skydive](https://openai.com/index/meet-skydive/), written
in [Blood](https://blood-lang.org), with Objective-C where it talks to macOS and Claude as the model.

Say "open my notes and start a packing list for Lisbon", and keep talking while it works: "actually, make it three days".

> Early and experimental. Blood itself is pre-alpha. Watch what it does, and don't leave it alone with anything you can't undo.

## Start

You need an Apple silicon Mac with macOS 15 or later, Xcode's command line tools, [Blood](https://github.com/anomalyco/blood)
0.0.26 and a [Claude API key](https://platform.claude.com).

```sh
sh build.sh
open dist/BloodDive.app
```

The first time, macOS asks for the microphone, speech recognition, Accessibility (to use your apps) and Screen Recording (to
see them). BloodDive asks for the API key and keeps it in your Keychain.

macOS ties those permissions to the app's signature, which changes with every build. To keep them, sign with a certificate
of your own: `SIGN_AS="Apple Development: …" sh build.sh`.

## Use

| | |
| --- | --- |
| Tell it something | Speak, or type in the panel. Switch whenever you like |
| Change course | Just say so, while it is thinking or working |
| Stop what it is doing | Say "stop" |
| End the session | Escape twice, the Stop button, or ⌃⌥Space |
| Begin again | ⌃⌥Space, or the icon in the Dock |
| Forget the conversation | Say "start over" |
| Have it teach you | "Show me how to add a layer mask": it draws on the screen |
| Change its words | "Make your text yellow and bigger", "stop reading aloud" |

It works in windows behind the one you are in, with a pointer of its own, so your mouse and keyboard stay yours. When an app
only listens in front, it brings that app up and does use your pointer.

Before something is sent, bought, published or deleted it waits for you to say **allow**, or to click it. This goes by the
names of buttons, so it is a help and no guarantee.

One thing without the microphone: `dist/BloodDive.app/Contents/MacOS/BloodDive --say "what windows are open?"`, with
the key in `ANTHROPIC_API_KEY` or already in the Keychain.

## Settings

```sh
defaults write io.github.nom-chief.blooddive model claude-sonnet-5-6   # claude-opus-5-6 unless set
defaults write io.github.nom-chief.blooddive effort medium             # low unless set
defaults write io.github.nom-chief.blooddive language de-DE            # that of your Mac unless set
defaults write io.github.nom-chief.blooddive online_speech -bool true  # for languages your Mac can't recognize itself
```

## What goes where

- **Your voice** is turned into words on your Mac, and is not kept. Only with `online_speech` can it go to Apple.
- **Your words, and what is in the windows it uses**, as text and sometimes as pictures, go to Anthropic's API under your key.
- The microphone hears everyone. Someone else in the room, or a video, can give orders too.

## How it differs from Skydive

- Skydive streams live video and audio into its model. Claude has no such input, so BloodDive sends text it recognized, and
  reads windows through accessibility, with pictures only when words are not enough. It learns what changed after each group
  of steps, not during them.
- It is not as fast, and nobody has measured by how much.
- Moving your mouse does not pause it, since it has its own pointer. That pointer's speed can't be set.

## How it is made

| | |
| --- | --- |
| `src/dive.blood` | The loop: hear, think, do, and give way when the person speaks |
| `src/words.blood` | "Stop", "allow", and telling the Mac's own voice from yours |
| `src/stream.blood`, `src/talk.blood` | Claude's answers as they arrive, and the conversation |
| `src/drawing.blood` | Where on the screen to draw |
| `src/body.blood` | What Blood asks of macOS, and hands that stop in between steps |
| `mac/` | Microphone, voice, panel, drawings, Keychain and network |

Clicking and typing is done by [blood-computer-use](https://github.com/robzilla1738/blood-computer-use) (MIT). Requests go
through Apple's networking and not Blood's, whose TLS is not audited yet.

```sh
blood check && blood test   # anywhere Blood runs
python3 e2e/check.py        # on a Mac, after build.sh: the real app against a stand-in for Claude
```
