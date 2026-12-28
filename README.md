<img src="site/icon.png" alt="GetN2n app icon" width="96" align="right">

# GetN2n for iPhone and iPad

Get in tune. GetN2n is a guitar tuner: pick a tuning, play a string, and turn the peg until the needle sits in the green.

- **Eight tunings:** Standard, Drop D, Half Step Down, Whole Step Down, DADGAD, Open D, Open G and Open E. Each one uses its own sharps or flats. Your choice is remembered.
- **Tune for a song:** find one of 41 well-known songs by title or artist, and GetN2n switches to its tuning and shows its capo.
- **A dial that shows how far off you are,** in cents, with the note and octave above it. When the string goes quiet, the last reading dims instead of vanishing.
- **A check on each string** once it has held in tune. Tune them all and GetN2n celebrates.
- **A chime when a string comes into tune,** which you can turn off in the tuning menu. With VoiceOver on, GetN2n also says which string: "E on the sixth string is now in tune."
- **12-string guitars:** turn on 12-String in the tuning menu, and every tuning gets its 12-string version, with the four low pairs in octaves and the B and E pairs in unison. The string row shows each pair stacked. The tuner can't tell apart strings tuned to the same note, so each pluck held in tune checks off one of them: pluck each string of a unison pair in turn.
- **Private:** the audio is analyzed on the phone and never recorded, saved or sent anywhere. There are no accounts, analytics or ads. See the [privacy policy](https://dcgrayllc.com/privacy/).

The pitch detection and tuner logic live in [TunerKit](https://github.com/dcgray85/TunerKit), a Swift package that's also the core of [GetN2n for Android](https://github.com/dcgray85/getn2n-android). This repo is the SwiftUI app around it.

Support and FAQ: [dcgrayllc.com/support](https://dcgrayllc.com/support/)

## Building

Requires Xcode 27. The app runs on iOS 27 and later, on iPhone (portrait) and iPad.

Open `Tuner.xcodeproj` and run the `Tuner` scheme. Xcode fetches TunerKit from GitHub at the commit pinned in `Package.resolved`.

From the command line:

```sh
xcodebuild -project Tuner.xcodeproj -scheme Tuner -destination 'platform=iOS Simulator,name=iPhone 17' build
xcodebuild -project Tuner.xcodeproj -scheme Tuner -destination 'platform=iOS Simulator,name=iPhone 17' test
```

The Simulator has no guitar to hear. SwiftUI previews and screenshot mode play a synthetic string instead.

## Screenshot mode

Debug builds can replace the microphone with a script of pitches, so screenshots show exact states:

```sh
# E and A tuned, D 18 cents flat
xcrun simctl launch booted com.dcgray.getn2n -screenshot "40:0,45:0,50:-18"
```

Each step is `<MIDI note>:<cents>`, played for 1.5 seconds; the last one holds. `-tuningName "Drop D"` starts in another tuning, and `-twelveString YES` on a 12-string. `scripts/screenshots.sh` captures a set of App Store screenshots this way.

## The repo

| Path | What |
|---|---|
| `Tuner/` | The app: the tuner screen, the dial, the sunburst background, and the microphone permission screens. |
| `TunerTests/` | Tests of the view model (Swift Testing). TunerKit has its own, much larger, test suite. |
| `site/` | The support page and privacy policy, published to GitHub Pages by `.github/workflows/pages.yml`. |
| `scripts/` | `screenshots.sh`. |
| `docs/plans/` | Design notes and the plan for sharing the code with Android. |

[CLAUDE.md](CLAUDE.md) explains the architecture and the concurrency model.
