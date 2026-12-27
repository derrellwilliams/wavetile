# Wavetile QA evidence

Dated evidence for each release since 1.0.1, oldest first. The 1.0 records are in [archive/qa-1.0.md](archive/qa-1.0.md). Append new records here; status is in [LAUNCH.md](LAUNCH.md) and open work in [TODO.md](TODO.md). Results are historical, not certification of the latest build.

Result bundles named here (`build/….xcresult`) were deleted in the December 27, 2026 cleanup; the counts are what remains.

## 1.0.1 prep regression run — November 16, 2026

Code at `ac64f04` plus the uncommitted player-link fixes (`MainTabView.openLibraryRoute` dedupes by album/artist id; `NowPlayingView` links the artist only when the route's name matches the displayed performer). Xcode build (incl. test targets) passed. Package tests: 222 tests, 313 runs, 0 failures, no runtime warnings (`build/Logs/Test/Test-WavetileKit-Package-2026.11.16_19-51-14--0700.xcresult`). UI tests: 21 of 21 passed, including the accessibility audit, no runtime warnings (`build/Logs/Test/Test-Wavetile-2026.11.16_19-52-20--0700.xcresult`).

Dependency advisories rechecked Nov 16: all 10 pins queried against OSV (SwiftURL batch), no advisories; the query was confirmed live by swift-nio 2.99.0 returning GHSA-cq87-8r7h-962v.

Reviewer access Nov 16: `https://demo.jellyfin.org/stable` answers (Jellyfin 12.4.0) and `demo` with a blank password authenticates (HTTP 200).

Not checked: Organizer crash and hang reports (Xcode reports the app isn't connected in Organizer).

Device check Nov 18: the user tested build 202611162050 (`d9f38c3`) from TestFlight, covering the player links and connectivity changes, and added it for review.

## Offline redesign — November 21, 2026

Code at `7f95e68` (`a48ce10`, `258e4ab`, `83f8213`, `7f95e68`): download mark on downloaded tiles; dimming only with no network; "Can't reach your server" only after a real request failure confirmed by a probe 1 s later; guessing rules removed (see CLAUDE.md, Offline design). A medium code review of `83f8213` found 9 issues, all fixed in `7f95e68`, including one security fix: an HTTP server marked unreachable skipped re-verification after a same-interface Wi-Fi hop.

- Package tests: 234/234, no runtime warnings.
- App build: succeeds (iPhone 18 Pro Max simulator, iOS 27.0).
- Simulator: download mark shown on a downloaded album on Home; autoplay at launch streams at once (HTTP LAN server); nothing dimmed while online.
- UI tests: 18/21. The 3 failures are accessibility audit "Potentially inaccessible text" on Album, Now Playing and Settings. They still fail with the download mark disabled; most report no element, and the first album on the simulator (Hail to the Thief) has a text-covered cover. Not yet run on the pre-redesign code, so not confirmed as pre-existing. The Album audit also reports a clipped track title ("Sail to the Moon…").

Not checked: Airplane Mode, server stopped while on Wi-Fi, leaving home, CarPlay, VoiceOver on the new mark.


## Dependency recheck — November 24, 2026

All 10 pins in `Packages/WavetileKit/Package.resolved` queried against OSV (SwiftURL batch, `api.osv.dev`): no advisories. Applied the same day (no advisory behind them; pins edited in `Package.resolved` because `swift package update` can't run in the sandbox): swift-nio 2.105.0 → 2.105.2, swift-collections 1.7.4 → 1.7.6, swift-system 1.8.1 → 1.9.0. Package tests after the bump: 242/242 passed, no runtime warnings. Not applied: Nuke 13.2.3 → 14.0.0 (major, needs a migration review). Get, GRDB 7.12.0, Inject, swift-atomics and swift-nio-transport-services are current. jellyfin-sdk-swift is pinned at 3.4.0, ahead of its latest GitHub release (3.3.0), so it is pinned to a tag or revision that is not a published release. Not checked: changelogs, Dependabot settings.


## 1.0.3 review (high) — December 5, 2026

Code review (high) of everything since 1.0.2 (`b196d39..00de809`), with these fixes applied (uncommitted):
- Stop reports read the shared clock while the item is still current, so stopping an episode before its stream loads no longer saves 0 over its resume point. The item's own clock is used once the player has moved past it.
- The rating prompt asks only after a real end (gapless advance, end of queue, loop, end-of-episode timer), not after a skip in the last 2 s. The on-screen clock resets at sign-out. Day keys follow time-zone changes (`autoupdatingCurrent`).
- HLS streams keep playing through a same-interface path update while the server is re-checked, like progressive streams (dropping them restarted transcoded songs on every update). The transcode DELETE is sent only for streams known to be HLS.
- Refuted: the token in HLS URLs. Jellyfin builds `main.m3u8` and its segment URLs from our query string, which has no token. It adds `ApiKey` only to subtitle and trickplay playlists.

Results:
- Package tests: 252/252, no runtime warnings.
- UI tests on iPhone 18 Pro Max: 20/21, no runtime warnings (`build/Logs/Test/Test-Wavetile-2026.12.05_14-31-09--0700.xcresult`). The one failure is `testAlbumAudit` "Text clipped", the clipped track title already recorded Nov 21.
- Simulator, transcoding forced (temporary 96k cap, reverted) with `-askForReview`:
  - Scrubbing to 1:43 of 1:44 held, and the song advanced on its own.
  - The rating sheet appeared about 3 s after that natural end.
  - Paused at 5:44 of 5:44 and tapped Next: no sheet.

Not checked: episode resume after a stop before load, a same-interface network change while HLS plays, and anything on a device.

## 1.0.4 prep — December 15, 2026

Code review (high) of everything since 1.0.3 (`c03112b..HEAD`): no blockers, six nits, all fixed (uncommitted): stale design-system gallery regenerated; an album removed from Recently Played no longer returns in Heavy Rotation; the Downloaded grid and Storage sheet read a playlist's or collection's record once with the downloads observation (`DownloadedCollection.playlist` / `.libraryCollection`), not from each tile's `body`; `rediscoverAlbums` and `spotlightArtists` added to the 50k-track perf suite; `tidyEpisodes` reads the paused position after its write; the "If 1.0.3 misbehaves" table in `LAUNCH.md` no longer cites a log line and a DELETE call that don't exist.

Results:
- Package tests: 258/258, no runtime warnings (`build/Logs/Test/Test-WavetileKit-Package-2026.12.15_10-09-58--0700.xcresult`). New upgrade tests start from 1.0.3's schema: library v9 to v11 (content, lists, downloads and search survive; v10 and v11 objects exist and are empty; the next launch resyncs) and podcasts v6 to v7 (escaped titles decoded once, listening state kept, validators dropped). They run in Debug, where `eraseDatabaseOnSchemaChange` is on; v10 and v11 only add, so it can't fire. The simulator's own install was already at v11, so no install-over of the shipped 1.0.3 binary was done.
- Dependency advisories: all 10 pins in `Package.resolved` queried against OSV (SwiftURL by package and version, plus commit hashes; 20 queries, `api.osv.dev`): no advisories. GRDB 7.12.1, swift-nio 2.105.2. The queries came back empty without a known-vulnerable control query, so this is "nothing returned", not proof of coverage.
- UI tests on iPhone 18 Pro Max: 18/21, no runtime warnings (`Test-Wavetile-2026.12.15_10-17-28--0700.xcresult`). Three accessibility audits failed, with the same results on a rerun of those three:
  - `testAlbumAudit` (first album "Orbweaving"): "Text clipped" on the artist link ('Midwife & Vyva Melinkolya', 254 × 24 pt; `DetailSubtitle` in a `NavigationLink`, not changed since 1.0.3) and "Contrast failed" on the track number '1' (10 × 20 pt).
  - `testHomeAudit`: "Contrast failed" on two Heavy Rotation titles, 'To Cy & Lee: Instrumentals, Vol. 1' and 'American Favorite Ballads, Vol. 1' (the ones truncated with an ellipsis).
  - `testStorageSheetAudit`: "Text clipped" with no element, a sheet that wasn't failing on Dec 5.
  - Assessment: the contrast failures are not real on the tokens: `textPrimary` #ECE4D2 and `textSecondary` #989388 on #1A1A1A are about 13:1 and 5.7:1 (AA is 4.5:1), and the element screenshots show them readable. All three failures are in categories already recorded (clipped one-line text; contrast the audit can't explain), but on different elements than Dec 5, when the first album and Home's shelves were other ones, so they may depend on the simulator library and not on the code. **Not confirmed against 1.0.3's code** (that would need the old build on the same simulator data, and its Debug build could erase the v11 database), so whether any of the three is a 1.0.4 regression is open. Device check: Light theme and the largest text sizes on Home, an album page and the Storage sheet.

Light theme at the largest accessibility text size (AX5, `-themeID light`, simulator, Dec 15; Debug build):
- Home (with `-gridOverlay`): readable; section titles and Recently Played fit. The Heavy Rotation tile titles wrap mid-word ("America / n Favori…", "To Cy & / Lee: I…"). This is a likely source of the Home audit reports on the truncated Heavy Rotation titles; I did not check whether it also happens on 1.0.3. Fixed the same day: `AlbumTile` captions stop growing at `xxxLarge` (`.dynamicTypeSize(...xxxLarge)`), so they wrap on whole words (rechecked at AX5 in Light: "To Cy & Lee: / Instrumentals, Vol. / 1", artist visible). The UI audit was not rerun, so the Home contrast reports are unconfirmed.
- Album page (Orbweaving): title, artist, year and length, Play and Shuffle all wrap cleanly with no clipping. The track list was below the fold and not checked.
- Not checked: Now Playing, Downloaded, Storage in Light at this size; anything on a device.

## iPhone Duo — December 26, 2026 (simulator only)

Build 202612262037 (`f9eb26b`). iPhone Duo simulator (iOS 27.1, demo server) and iPhone 18 Pro Max (iOS 27.0). Nobody on the project has a real Duo, so none of this is confirmed on hardware.

| Check | Result |
|---|---|
| Every main screen: closed, open upright, open landscape | Pass, no runtime warnings (`DuoTests`) |
| Light and largest text: closed, open upright | Pass after fixes: Settings labels, the filter, Shuffle and the mini player were cut off at the largest size on every iPhone |
| Now Playing: closed, open, partly folded in both orientations | Pass: artwork and controls on either side of the fold; the player stays up through folding, opening and rotating |
| Recent searches | Fixed on every iPhone: iOS drew the list in its own colors (white in Light) without the title and filter; it's now part of the page |
| Sign out while playing, relaunch, sign back in, twice (`testSignOutAndBackIn`) | Pass |
| iPhone 17e (iOS 27.0, 390 points wide, demo server) | Pass at normal and largest text: every main screen, both settings screens, sign-out twice, recent searches (`build/17e-2.xcresult`) |
| Package tests | 285 of 285 after the review fixes (`build/pkg-7.xcresult`) |
| 18 Pro Max | Screens unchanged at normal size apart from Search; 13 of 13 UI tests that don't write to the account passed before the last label and Search edits |

Not checked: two Wavetile windows side by side (skipped by the user), folding on hardware, iOS 26, and widgets and CarPlay with this build. Known: podcast tile captions truncate at the largest text sizes, on every iPhone.

## iPhone Duo fold layouts — December 27, 2026 (previews and simulator only, uncommitted)

Album, playlist, collection, artist and episode pages split at the fold on the inner display in landscape (`DetailSpread`); Now Playing shows the queue and chapters in the art's half; the Music tab's sections sit in the cover columns; Songs and Favorites rows stop at `formWidth` when wide. No real Duo.

| Check | Result |
|---|---|
| Album page, Duo inner landscape (Xcode preview) | Pass: iPhone hero filling the left half to the screen edge (after Apple Music's Duo screenshots), tracks right, bar buttons shown |
| Album page, Duo inner portrait (preview) and outer (simulator) | Unchanged |
| Album page, iPhone 18 Pro Max (simulator) | Unchanged |
| Now Playing queue inline, Duo inner landscape and portrait (preview, queue forced open) | Pass after fixes: right margin at the fold, empty note as a row (a plain list's footer is black outside a sheet) |
| Queue sheet, iPhone 18 Pro Max (preview) | Unchanged |
| Music tab, Duo inner landscape (preview) | Pass: 7 sections in 4 columns |
| Package tests | 288 of 288, no runtime warnings (`build/duo-spread-pkg-3.xcresult`) |
| Package tests after the hero change, Duo | 288 of 288; one runtime warning inside GRDB's `Pool` (QoS inversion, third-party) (`build/duo-spread-pkg-4.xcresult`) |
| `DuoTests`, inner landscape, build before the hero change | 9 of 9, no runtime warnings (`build/duo-spread-tour.xcresult`) |
| `DuoTests`, inner landscape, committed build (fa6221d) | 9 of 9, no runtime warnings (`build/duo-spread-tour-2.xcresult`) |
| Code review (medium) fixes, album page inner landscape (preview) | Pass: the right page starts below the bars (only the left page runs under the top), the title and buttons clear the left corner while the art reaches the edge |
| Package tests after the review fixes | 288 of 288, no runtime warnings (`build/duo-spread-pkg-5.xcresult`) |
| `DuoTests`, iPhone 17e (iOS 27.0, demo server), 5035883: the regular iPhone layout | 5 of 9 first run (`build/iphone-17e-duotests.xcresult`): Tour and sign-out stuck at the demo server's sign-in, largest-text Settings checked the gear before it was ready. Rerun of the 4 (`build/iphone-17e-duotests-rerun.xcresult`): 3 pass; `testDrawerAndTabs` fails both times on test code, not the app (Search focuses its field, the keyboard collapses the tab bar, the test then taps Search's own Podcasts scope and finds no Downloads tab). No runtime warnings |
| `testDrawerAndTabs` fixed (taps tab bar buttons, Search's Close first when the keyboard is up), iPhone 17e | Pass, no runtime warnings (`build/iphone-17e-drawer-tabs.xcresult`); so all 9 have passed on the 17e |

Not checked: episode, artist, playlist and collection pages on screen (no previews; same component as the album page), the side bar in landscape on the simulator (Device Hub pose needed), real folding, the outer Now Playing art card (previews draw bars on top, so it needs the closed simulator).

## Pull to refresh left the page down — December 27, 2026

Seen on a device with build 202612271319: after a tab-tap refresh on Podcasts the page stayed pulled down with the mark in the gap, until it was scrolled. Fixed in `0275fdc` (`PullSettler` in `MarkRefresh.swift`).

- **Not reproduced by itself:** 26 tab-tap refreshes on iPhone 18 Pro Max / iOS 27.0 all settled: 4 with a 0.9 s stand-in refresh, 10 with real feeds, and 12 in a Release build going Home, Music, Podcasts. The scroll view's log showed the refresh control stays on until the action finishes, so it doesn't end early.
- **Forced stuck state** (temporary code, removed): without the fix the page stayed 60 pt down, 3 of 3, looking like the recording. With it the page settled 3 of 3, and 3 of 3 when the refresh control was never ended. A normal refresh needed no correction, 3 of 3.
- **Regression:** package tests 292/292 and `PodcastsTests` 1/1, no runtime warnings. Results: `build/Logs/Test/settle-pkg.xcresult`, `build/Logs/Test/settle-ui.xcresult`.
- **Device:** the user confirmed the fix on their iPhone with build 202612271349 on December 27.
