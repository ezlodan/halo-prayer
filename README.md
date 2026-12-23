# Halo (listed as Halo Prayer)

A macOS notch app for the five daily prayers. Minimal when closed, expressive when you hover.

- **Closed:** small wings either side of the notch show the next prayer and a live countdown. A dot tinted for the time of day breathes in the last ten minutes.
- **Hover:** the notch springs open into a live sky. The sun travels a day-long arc (Dhuhr at the peak, horizon at sunrise and sunset), with all five prayers marked on it, drifting layered hills, dust by day and stars by night.
- **Colour by time of day:** Fajr indigo to rose, morning and Dhuhr teal, Asr gold, Maghrib ember, Isha starry navy.
- **Madhab switch:** flip Asr between Shafiʿi (1× shadow) and Hanafi (2×) right in the card.
- **When a prayer arrives** the notch opens for a few seconds with a soft glow.

## Requirements

- macOS 14 Sonoma or later
- Xcode 16 or later (for Swift 6 toolchain used by the Adhan package)

## Build and run

```sh
./build.sh run
```

This builds a release binary with Swift Package Manager, wraps it into `build/Halo Prayer.app`, ad-hoc signs it and launches it. Settings live in the moon icon in the menu bar.

### With the desktop widget

```sh
./install.sh
```

Needs Xcode signed in to an Apple ID (a free one works) and [XcodeGen](https://github.com/yonaskolb/XcodeGen). Builds the app and its Sunnah widget (small, medium, large; click a card to tick it), installs to `/Applications` and launches it. Then right-click the desktop, choose Edit Widgets and search for Halo.

## Releasing an update

```sh
./release.sh 0.2.1 "What's new, in a sentence or two."
```

One command bumps the version, builds, makes `Halo-Prayer.dmg` (the website's download) and the signed update, publishes them as the latest GitHub release and puts the update feed (`appcast.xml`) on `main`. Every copy of Halo from 0.2.0 on finds it within a day (or at once from **Check for Updates…**) and updates itself in place. Updates are signed with a key kept in the login Keychain of the Mac that made them; back it up with `.build/artifacts/sparkle/Sparkle/bin/generate_keys -x <file>` and keep that file private.

The disk image opens on Halo's own install window (drag Halo into Applications). `Tools/InstallWindow` packs it and holds the drawing; `Support/InstallWindow` holds what ships.

## Prayer times

Calculated on-device with [adhan-swift](https://github.com/batoulapps/adhan-swift) (high-precision astronomical equations from Jean Meeus).

- **Method:** “Automatic” picks the authority most used in your country (ISNA in North America, Umm al-Qura in Saudi Arabia, Egyptian, Karachi, Diyanet, MUIS, etc.; Muslim World League elsewhere). Any method can be chosen by hand.
- **High latitudes:** the recommended high-latitude rule is applied automatically.
- **Location:** Location Services, with a “Choose City…” fallback.

## Licence

Copyright © 2026 iz (ezlodan). All rights reserved. This code is shared for viewing and evaluation only, including buildathon judging. It may not be copied, modified, distributed or used without written permission. See [LICENSE](LICENSE).
