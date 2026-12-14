# Changelog

All notable changes to NB Sound Mobile are documented in this file. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses [Semantic Versioning](https://semver.org/).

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
