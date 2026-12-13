# Halo for iPhone

The iPhone companion to the notch app. One living sky (the Mac's palettes, sun path, stars and
city skylines) with light text and clear glass over it.

- **Today**: the next prayer counting down, the day's six times on the horizon, the Asr madhab flip.
- **Niyyah**: one intention for a set time. Drag the ring for the length, hold its middle to begin.
- **Tasbih**: every tap drops water into a pool that rises over the city; 33 · 33 · 34 after salah, or free.
- **Sunnah**: today's sunnah prayers as dots that light when ticked, and the week underneath.
- **Qibla**: a halo with one dot; ticks come closer as you turn, a firm tap when you face it.
- **Reminders**: one quiet notification per prayer, on time or a few minutes early.
- **Widgets**: Next prayer (home and lock screen), the Mac's Sunnah widget, and a Dynamic Island
  countdown to the next prayer or the end of a Niyyah.

## Run

```sh
brew install xcodegen   # once
cd ios && xcodegen && open HaloPhone.xcodeproj
```

Pick your team under Signing & Capabilities for HaloPhone and HaloPhoneWidgets, then run on an
iPhone or a simulator. The compass and haptics need a real iPhone.

The shared code lives in `../Sources/Shared` and `../Sources/HaloWidget`; this folder only adds
the iPhone app, its widgets, and nothing the Mac app builds.
