# CueTiles

An instant-play soundboard for live events, for iPhone, iPad and Mac. Every sound is a big coloured tile: touch it and it plays the moment your finger lands.

I was planning to put on a little show and could not find a good sound player that was free and had no ads. So I built my own.

Free, no ads, no accounts, nothing collected. MIT licensed.

![Playback, Soft look](docs/img/1-playback-soft.jpg)

| Tron | Old Pad | Settings |
|---|---|---|
| ![Tron look](docs/img/5-tron.jpg) | ![Old Pad look](docs/img/6-oldpad.jpg) | ![Settings](docs/img/4-settings.jpg) |

## Download

**Mac** (macOS 14 or later, Apple silicon and Intel): get `CueTiles-1.0-mac.zip` from the [latest release](https://github.com/nurked/cuetiles/releases/latest), unzip it and drag CueTiles to Applications. The app is signed and notarized, so it opens with a normal double click.

**iPhone and iPad** (iOS 17 or later): the App Store version is on its way. Until then, build it from source with Xcode, see below.

## What it does

Decks
- Arrange tiles anywhere on a grid of 3 to 8 columns and 2 to 6 rows.
- Keep as many decks as you like and switch between them with one tap.
- Save sets of decks, such as "New Year" or "Summer", and bring a whole set back in one tap.
- Turn on Play through for a background-music deck that runs track after track.

Tracks and effects
- Tracks play one at a time and can crossfade into each other.
- Effects play on top of everything: applause over the music, a sad trombone over the applause.
- Per tile: volume, loop, fade in, fade out, and what a second tap does.
- Trim the start and end of any sound on its waveform. The original file is never changed.

Your own sounds
- Import many files at once: AAC, M4A, MP3, WAV, AIFF, FLAC and more.
- Number tiles automatically, or give each one any emoji.

Made for the stage
- Three looks: Soft, Old Pad and Tron.
- Stop all and Fade out are always one tap away.
- The screen stays awake, and sound plays even with the mute switch on.
- On a Mac: play tiles from the keyboard, send sound to more than one output, listen to a tile on headphones before it goes to the hall, and mix in a microphone.

Linking
- One device plays the sound (the playback surface, usually a Mac at the mixing desk) and another one controls it (the control surface, usually an iPad in your hands) over the local network.
- Any phone, tablet or computer can also control a playback surface from its browser, with nothing to install.
- Linking is done once with a six-digit code. The wire format is written down in [docs/PROTOCOL.md](docs/PROTOCOL.md).

Twelve music tracks and nine sound effects under free licences are included to get you started; see [CREDITS.md](CREDITS.md).

## Build from source

You need a Mac with Xcode 16 or later. There are no dependencies to fetch.

```bash
git clone https://github.com/nurked/cuetiles.git
```

### Mac

```bash
cd cuetiles/app && ./build-mac.sh
```

This builds `app/build/mac/Build/Products/Release-maccatalyst/CueTiles.app` and signs it for the Mac that built it. No Apple developer account is needed. Drag the app to Applications.

### iPhone and iPad

1. Open `app/CueTiles.xcodeproj` in Xcode.
2. Select the CueTiles target, then Signing & Capabilities. Pick your own team (a free Apple ID works) and change the bundle identifier to one of your own, for example `com.yourname.cuetiles`.
3. Connect the iPhone or iPad, choose it as the run destination and press Run.

With a free Apple ID the app runs for seven days and then has to be installed again; a paid developer account removes that limit.

The app also runs in the simulator: choose any iPhone or iPad simulator as the destination and press Run.

## Tests

```bash
cd cuetiles/app && ./test.sh
```

The tests need one booted iPad simulator. They make no sound: the sound engine renders offline, and the linking tests run a real playback surface and a real control surface as two processes.

## Layout

| Path | What is there |
|---|---|
| `app/CueTiles/` | The app: SwiftUI views, the sound engine (AVAudioEngine), linking, the bundled sounds in `Seed/` |
| `app/CueTiles.xcodeproj` | One project for iPhone, iPad and Mac (Mac Catalyst) |
| `app/web/control.html` | The browser control page; `WebPage.swift` is generated from it |
| `app/Tests/main.swift`, `app/test.sh` | The silent tests |
| `app/build-mac.sh`, `app/release-mac.sh` | Mac build, and the signed and notarized release build |
| `docs/PROTOCOL.md` | How a control surface talks to a playback surface |
| `docs/STATES.md` | The state machines for voices, app modes and instances |

## Status

Version 1.0. Playback, decks, trimming and import have been used at real events on an iPad. Linking between devices, several outputs, the preview and the microphone are newer: they pass the tests but have seen little use on real hardware. Reports and pull requests are welcome.

The tip section in Settings uses In-App Purchase; it shows only in an App Store build that has tips set up.

## Support the project

CueTiles is free and stays free. If it saved your show and you would like to support my development work, you can pay any amount you choose, starting at $50:

**[Support CueTiles](https://buy.stripe.com/28E9AM04l5kF75l7RE67S00)**

## Privacy

CueTiles collects nothing. See [PRIVACY.md](PRIVACY.md).

## Licence

The code is under the [MIT License](LICENSE). The bundled music and effects keep their own licences, listed in [CREDITS.md](CREDITS.md).
