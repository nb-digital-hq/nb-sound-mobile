# Changelog

All notable changes to NB Sound Mobile are documented in this file. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses [Semantic Versioning](https://semver.org/).

## [1.1.1] - 2026-12-30

### Fixed

- A widget pressed with the app closed changes to pause while the song plays. It kept offering play.
- When the queue ends, the player no longer looks like it is still playing, and play starts the queue again. It did nothing.
- Starting the audio from a widget or the headphones with the app closed no longer leaves the app stuck on its loading
  screen, and the first tap plays what was on.
- A downloaded song could play the audio of another one, with the new title and cover, when the PC reused its number or
  replaced its file. Downloads are now compared with the PC: what differs stops counting as downloaded and is fetched
  again. Everything already on the phone is checked once.
- Pairing another PC, or the same one after starting over or restoring a backup, no longer mixes songs or leaves the
  library without updates. Your phone playlists, history, pending favourites and downloads follow each song to its place in
  the new library.
- The widget previews in Android's picker show how each widget looks. They were almost blank.
- The action in brief notices is readable in every theme.
- Theme names are shown in English and Portuguese, as on the PC.
- Every icon button says its name to screen readers, including those of both players. TalkBack only read “button”.
- The sync summary reads correctly with a single change.
- Updating from inside the app works for those who installed the universal APK. Android rejected it because the APK for
  each architecture carried a lower number.

## [1.1.0] - 2026-12-27

### Added

- A fourth home-screen widget, **Large cover** (3x3 to 5x5), next to the compact, card and quick-actions widgets.
- Every widget shows where the music is playing (this phone or the PC) and follows the active suite theme.
- **Radio**, with its own button in the bottom bar. Your own stations (by genre, decade, favourites, or any playlist or
  artist with 20 songs or more), always on air: the phone and the PC compute the same song at the same second without
  talking to each other. A tuner with the same FM band as the PC (88.1 to 107.9 MHz, the same frequency for each
  station, a knob and a scale to tune continuously, a signal meter and optional static between stations), up next and
  "What just played?". Tunes in on the PC or on this phone.
- **Live AM/FM radio** from the open Radio Browser directory, off by default: search, bands, favourite stations and
  saving the title on air. Encrypted streams only.
- **Lyrics modes:** classic, emphasis (the line playing, huge; the rest almost disappears), current line only, two
  lines, progressive karaoke, teleprompter, pulse, no lyrics (challenge) and bilingual (the translation or
  romanization prepared on the PC under each line), with a Translate button next to the mode selector as on the PC.
- Stations resolved by the PC (energy, calm, rediscovery and time-of-day programming) sound identical on the phone.
- **NB Digital suite:** integration with NB Hub Mobile on the same phone (dashboard, playback orders, Spotlight
  search, continuity that never competes with the Connect notification), the single NB Mesh QR code handed over to
  NB Hub, automatic backups of what only lives on the phone with frequency and rotation, and removable modules.
- **Party**, with its own button in the bottom bar. Join the PC's party by scanning its QR code or pasting its link,
  and everything a guest can do is native: request songs with a dedication, sign up for karaoke (solo or as a duet)
  with your colour, follow the lyrics painted by who is singing, play Blind Test and react to what is playing. The
  view closes by itself when the party ends, has a Leave the party button and never stores the link on the phone.
- **Design languages** Tonal, Soft and Crisp, the same three as NB Sound on the PC: shapes, cards, fields, chips and
  the bottom bar follow the one you choose in Settings.
- Two more view modes in Library and Playlists: large grid and cover mosaic.
- Home opens with a large "Keep listening" card and bigger carousels. With something in progress (playing or paused,
  on this phone or on the PC) the card resumes it where it was and says what and where it is; with nothing loaded it
  plays the last song you heard.
- **A player for each mode**, as on the PC: normal music, own radio, live radio, Private DJ, DJ MashUps and Blind
  Test each show only the controls that make sense. The radio is a clock (progress without seeking or skipping, and
  resuming goes back to what is on air now), a live station has no progress or lyrics, a Private DJ performance skips
  between its songs and a mashup playing on the PC has no previous or next. The sleep timer, the track menu, the
  notification, the lock screen and the headphones follow the same rules.
- The mini player and the player always say what is playing and where: a phone or computer icon for the place and,
  next to it, the mode and its name ("Radio · 98.5 · Rock", "Private DJ · Night session"), or "On this phone" for
  plain music. Screen readers hear both. A Private DJ performance shows the song in charge right now, with its
  artist and cover, instead of the session name; a mashup no longer repeats its own name underneath.
- **Lyrics inside a Private DJ performance:** the words of the song in charge, in time with the mix, changing by
  themselves at each transition. Sessions prepared by an older NB Sound on the PC show a notice until they sync.
- Opt-in playlist sharing with NB SelfCare and NB Books; nothing happens if those apps are missing.

### Changed

- The bottom bar is now Home, Library, Playlists, Radio and Party; Search is the magnifier button at the top right of
  every tab.
- The Stage lyrics mode was removed on the phone: it added nothing over "Current line only" on a small screen. If it
  was selected, lyrics open in Classic.
- The home-screen widgets were redesigned: rounded cover, blurred cover ambience on the larger sizes, accent play
  button and theme colours instead of the system palette.
- Own radio stops being "on air" as soon as something else plays, on the phone or on the PC.
- Tuning a station while controlling the PC puts the PC itself on the radio (its radio player, clock and host)
  instead of sending it a plain queue; leaving the radio on the phone leaves it on the PC too.
- Moving a Private DJ performance to the PC plays its session there from the same song and second, with its live
  mixes, instead of leaving the PC on its previous queue; bringing a PC session back to the phone resumes its
  performance at the same point instead of the PC's previous queue.

### Fixed

- Opening a party link while the app was already running showed a routing error on top of the party. Links now reach
  the party directly, and an unknown address opens Home.
- An open or already visited album, artist or playlist did not change with a sync until the app was restarted; a Private
  DJ performance kept saying the PC was preparing it when it was ready. They now follow the library live.
- Opening the party lyrics with the song already under way stayed on the first lines. They now go to the line being
  sung, also while paused.
- The four buttons of a playlist fit in one row on narrow phones.
- Text and icons on the accent colour are dark in the 24 themes where white was hard to read.
- With the PC as the destination, the app stayed silent if that PC was gone (switched off, NB Sound closed or another
  network). It now notices, even when the PC vanishes without closing the connection, returns to this phone with the
  same queue and position, and says so; pressing play no longer goes nowhere.
- Tuning a station while a song was playing could leave the radio paused: the tune button and the dial asked for
  the same station twice, and a cover arriving during the load made the player think another queue had replaced it.
- The playback destination (phone or PC) is kept by the audio service and survives the app being closed by the
  system: when the session was on the PC, it reconnects to the PC instead of falling back to the phone.
- A song deleted on the PC and imported again with the same id could disappear from the phone for good: the old
  deletion was applied after the new song in the same sync. Deletions now respect versions, and the first sync after
  updating fetches the whole catalogue once to bring back anything this removed.
- Library and Playlists briefly showed the default view before switching to the saved one. The saved view, sort and
  section are now read before the first frame.
- While playing on the PC, the notification, lock screen, headphones, widgets and volume keys could show the paused
  phone music and resume it on the phone. They now always reflect and control the PC, and the phone never plays on
  its own while the PC is the destination (including after a call or another app's interruption).
- Phone music without a duration in the system index (common on Android 12 and earlier) did not appear in the
  library.
- The home-screen widgets could not load on Android 11 and earlier.

### Security

- Each NB suite app is published with its own signing key, so a plain signature permission would never let them
  reach each other: the suite provider permission is now `signature|knownSigner` with the certificates of the
  NB mobile apps, including the upcoming NB Capital, NB Vault and NB Memory (Android 12 or later).

## [1.0.0] - 2026-12-11

First release of NB Sound Mobile.

### Added

- Pairing with NB Sound on the PC by QR code or by address and code, with the PC certificate pinned by its
  fingerprint. Paginated delta sync over the local network, with no account and no cloud.
- Library with Home sections from your history, typo-tolerant search, albums, artists, tracks, and PC and phone
  playlists.
- Background player with queue, shuffle, repeat, autoplay, synced lyrics, karaoke, speed, sleep timer, notification
  and lock-screen controls. Instant track changes and preloaded covers.
- Play on your PC: full control of the PC player and two-way handoff of queue, track and position; the phone volume
  keys drive the PC.
- Complete downloads (audio, cover, lyrics and instrumental) for offline listening, saved playlists kept up to date
  and an optional full mirror.
- Private DJ performances: the playlists of a session play with their mixes as a single audio with chapters, download
  for offline listening and update when the PC changes the session. PC mashups arrive as DJ MashUps songs with their
  cover and composed lyrics.
- Lyrics always end in a clear state (no lyrics, no PC or no connection) with a retry action.
- Music stored on the phone next to the PC library (Android).
- The 100 suite themes, equalizer, alternative app icon and three home-screen widgets (Android).
- Spanish, English and Portuguese interface.
- One network exit, with no telemetry and no logs.
- Signed Android APKs (`arm64-v8a`, `armeabi-v7a`, `x86_64` and universal) and in-app updates. The iOS edition is
  **untested on a real device** and has no Apple signature.
