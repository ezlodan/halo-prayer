# Halo for iPhone

Five tabs under one night sky. The prayer you're in colours it; everything else is glass, stars
and white type in one rounded face.

- **Prayer Times**: the current prayer and the time left in it, the sun's path over the city (drag it to
  scrub the day, hold a time to send the sun there), and the day's times, in the place's own time
  zone. Before Fajr it counts down to Fajr.
- **Niyyah**: write what the time is for, drag the sun for its length, hold to begin. The hold
  builds under the finger; holding to end fizzles out.
- **Tasbih**: clear glass water that rises with each count and leans as you tilt, or the moon
  waxing to full. 33, 33 and 34, or a free count without end.
- **Qibla**: a drop of glass among the stars, round facing away and growing towards Makkah, warming as you
  face it. Turning feels like a vault's dial: a click every 5°, 2° within 30° and 1° within 10°, a heavy
  clunk as it lands within 2°, silence while you hold it, and a soft release past 4°.
- **Sunnah**: the week as seven rings, then a row for each of today's sunnah prayers, no streaks
  and no tally. Hold a row, or tap ⓘ, for why it matters (Quran and hadith, with sources).
- **Around the Dynamic Island**: **Detailed** (name and time left in wings, a bar under the
  island), **Minimal** (one line of light traced around it) or **Rings** (one small ring beside it). An
  intention adds its own in amber. The gear on every tab opens Settings, where the style is first.
- **Settings**: the island, reminders, the Live Activity, and place, method and skyline.
- **Widgets and Live Activity**: the current prayer on the Home and Lock Screens, the Sunnah tab
  as a widget, and a Live Activity that shows a running intention in its own words.

## Standard

Every screen and sheet is set to `HaloPhone/Layout.swift`; none sets a size, weight or margin of its own.

- **Header** (`ScreenHeader`): the tab's name in small capitals, one title saying what the tab is for
  or what it shows, and the gear in the top right. A tab's own control sits to the gear's left, the
  same 48 pt glass. Nothing in the header moves from tab to tab.
- **Type** (`HaloType`): eyebrow 12, title 30, number 72, unit 20, body 17, detail 13, and label 17.
- **Weight**: bold is the one title; semibold is a button, a card's heading or the current row; the
  number is light because it's large; everything else is regular. White for what's read first, 60%
  white (`.quiet`) for what supports it.
- **Space** (`HaloLayout`): 20 at the sides, 14 above the header, 18 between groups, 16 inside a card,
  24 above the tab bar. Content starts under the header; the control you press is at the bottom.
- **Motion**: tabs dissolve on the app's one curve (`TabFade`), with the stars in the same place on each.
- **Words**: say it once. No tallies, no line that repeats the one above it, no instructions for what
  a button already shows.

Launch arguments for checking: `-HaloTab today|niyyah|tasbih|qibla|sunnah`,
`-HaloStyle detailed|minimal|rings`, `-HaloTabTour YES` (walks the tabs), `-HaloSettings YES`, `-HaloPlaceSheet YES`, `-HaloPlace <city>`, `-HaloHours <ahead>`,
`-HaloTasbih water|moon`, `-HaloFree YES`, `-HaloDemoTaps N`, `-HaloAutoTap N` (counts on, for
recording), `-HaloQiblaTurn <degrees>`, `-HaloQiblaSweep <degrees>`, `-HaloHapticLog YES`,
`-HaloNiyyah <minutes elapsed>`, `-HaloArrival YES`.

## Run

The glass is a Metal shader, so Xcode needs Apple's Metal Toolchain once:
`xcodebuild -downloadComponent MetalToolchain`.

```sh
brew install xcodegen   # once
cd ios && xcodegen && open HaloPhone.xcodeproj
```

Pick your team under Signing & Capabilities for HaloPhone and HaloPhoneWidgets, then run on an
iPhone or a simulator. The compass and haptics need a real iPhone.

The shared code lives in `../Sources/Shared` and `../Sources/HaloWidget`; this folder only adds
the iPhone app, its widgets, and nothing the Mac app builds.

## Credits

The moon is NASA's public-domain LROC colour map, made greyscale and cut to the near side:
NASA's Scientific Visualization Studio, CGI Moon Kit, https://svs.gsfc.nasa.gov/4720
