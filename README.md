<p align="center"><img src="docs/banner.png" alt="Yield" width="720"></p>

<p align="center">
  <a href="https://github.com/YesD3v/Yield">Yield for Windows and Linux</a> ·
  <a href="https://github.com/YesD3v/yield-android">Yield for Android</a> ·
  <a href="https://yesdev.net/yield/">Website</a> ·
  <a href="https://discord.gg/P2DFbPX3Qh">Discord</a>
</p>

Yield for iPhone: a native music player, all in Swift.

All of YouTube Music, and your playlists from Spotify, Apple Music, YouTube Music, Amazon Music, SoundCloud and Deezer. No
account, no ads, unlimited skips. It does what [Yield for Android](https://github.com/YesD3v/yield-android) does, in the iPhone's own
Liquid Glass; the flat Halftone look is there too.

The interface is SwiftUI. Songs are played by an engine of Yield's own: it takes YouTube's files apart, has the iPhone decode them, and
does the rest itself (speed, pitch, equalizer, reverb, 8D, the same loudness for every song, no gap between two songs). No web view, no
code of anybody else.

**Device Sync:** attach your iPhone and your PC once, and your likes, playlists and history stay the same on both, and your look too if you want. The iPhone can
control what plays on the PC, and the PC can control the iPhone. It goes straight from device to device in your own Wi-Fi, encrypted, without a server and
without an account. An iPhone takes part while Yield is open or plays something.

Everything can go over to another device of yours: Settings, Your data sends your library, history and settings to Yield on a PC or phone in the
same Wi-Fi, or keeps them in a file.

## Getting it

An iPhone with iOS 26 or newer. `Yield.ipa` isn't signed: a tool on a computer, like iLoader, signs it with your own Apple ID and puts it on
your iPhone. With a free Apple ID it has to be done again every 7 days; your library stays.

## Building it

On a Mac with Xcode 26 or newer and [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```
xcodegen generate
open Yield.xcodeproj
```

- `Core/` is everything that doesn't need a phone: finding and fetching songs, lyrics, links, recommendations, the covers Yield draws,
  taking files apart, the effects. `swift test` tests it, on Linux too.
- `App/Sound` is the engine, `App/State` what Yield knows and does, `App/UI` what's on the screen.
- `Widget/` is the widget with the song and its keys, `Shared/` what it and the app both know.
- `Touch/` tests Yield with a finger on a simulator: what's swiped moves, what's tapped opens, and the player comes down from anywhere.
- `.github/workflows/build.yml` builds the app without a Mac of your own, when it's started by hand.
- `Tools/` has two small programs for a computer, made of `Core/`: `probe` fetches songs the way the app does, `carry` moves everything to and
  from another Yield.
- `scripts/screens.sh` runs it on a simulator with a made-up library and takes pictures of its screens.

## Releasing

Yield looks for newer versions in this repository's releases. Each needs

- a tag with its version: `v2026.12.24`, or `v2026.12.24.2` for a second one that day,
- the app as `Yield.ipa`, built with the same version (`YIELD_VERSION` and `MARKETING_VERSION` in `project.yml`),
- its news under a heading that starts with "New in".

## License

Copyright © 2026 YesD3v. All rights reserved. What's allowed is in the [Yield License 3.0](LICENSE). Yield is
source-available, not Open Source:

- **Look, learn, fork and edit** it freely, in private. Forks to send improvements here are welcome.
- **Don't publish** Yield, a rebranded version, a competing product made from it, or its code in another app.
- **No money**: no paid or ad-supported apps.
- Breaking the rules ends your rights at once, and all copies must be destroyed.

More in [NOTICE.md](NOTICE.md). What it's built with is credited in [THIRD-PARTY-NOTICES.txt](THIRD-PARTY-NOTICES.txt).
