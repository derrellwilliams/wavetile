# Wavetile release status

What is live, what is in review, and what each build contained. Keep this file short: one table row per build, one device checklist per version.

| Looking for | Go to |
|---|---|
| Open work, all of it | [TODO.md](TODO.md) |
| Steps for every release | [release-checklist.md](release-checklist.md) |
| Test and review evidence | [qa-evidence.md](qa-evidence.md) |
| Text for the App Review team | [app-review-notes.md](app-review-notes.md) |
| App privacy answers | [privacy-answers.md](privacy-answers.md) |
| Debugging playback in the field | [troubleshooting.md](troubleshooting.md) |
| App Store search, SEO, metrics | `search-optimization.md` (local only, not in Git) |
| Older build-by-build notes | [archive/launch-history.md](archive/launch-history.md) |

## Now — December 27, 2026

| | |
|---|---|
| Live | 1.0.4 |
| In review | 1.0.5, build 202612271349, submitted Dec 27 at 1:58 PM (Waiting for Review) |
| Next step | When Apple answers: "After approval" in [release-checklist.md](release-checklist.md) |

## Versions

| Version | Submitted build | Commit | Submitted | Approved | Main change |
|---|---|---|---|---|---|
| 1.0.5 | 202612271349 | `0275fdc` | Dec 27 | Waiting | iPhone Duo, new sign-in, Podcasts tab reorganized |
| 1.0.4 | 202612151330 | `13cea07` | Dec 15 | By Dec 26 (exact date not recorded) | Grid layout, generated covers, podcast sync fixed |
| 1.0.3 | 202612051812 | `e776a50` | Dec 6 | Dec 15 | Scrubbing fixed for downloads and transcodes, rating prompt |
| 1.0.2 | 202611211910 | `b196d39` | By Nov 28 | By Dec 4 | Offline redesign, downloads no longer stall |
| 1.0.1 | 202611162050 | `d9f38c3` | Nov 18 | By Nov 21 | Player links, connectivity fixes |
| 1.0 | 202611110730 | `8f83647` | Nov 11 | Nov 12 | First release |

Each approved version has a Git tag (`v1.0` to `v1.0.4`) on the commit its build came from.

## 1.0.5

### Builds

Newest first. All were uploaded to TestFlight.

| Build | Commit | Date | What changed | Package tests |
|---|---|---|---|---|
| **202612271349** (submitted) | `0275fdc` | Dec 27 | A page left pulled down after a refresh is moved back up; replaces the two earlier attempts | 292/292 |
| 202612271319 | `eb7251f` | Dec 27 | Second attempt at the stuck refresh (didn't fix it) | 292/292 |
| 202612271249 | `e9fe54b` | Dec 27 | Review fixes: refresh doesn't wait for recommendations, safer failed sign-out, Now Playing height on Duo | 292/292 |
| 202612271241 | `b63a05a` | Dec 27 | The Recommended page title fits the screen | 291/291 |
| 202612271212 | `05e91b1` | Dec 27 | No new-episode badge on Your Top Shows | 291/291 |
| 202612271129 | `f34f8c8` | Dec 27 | Duo pages split at the fold; Podcasts tab reorganized; Recommended for You gets its own page | 291/291 |
| 202612262105 | `722d125` | Dec 26 | Review fixes: late offline notice, sign-out, sign-in over http | 288/288 |
| 202612262037 | `f9eb26b` | Dec 26 | iPhone Duo support, text at the largest sizes, recent searches | 285/285 |
| 202612261621 | `b136db1` | Dec 26 | New sign-in, plain-words connection errors, long titles keep their buttons on the first line | 274/274 |

### Device checklist

Checked means the user confirmed it on a real iPhone. All done as of Dec 27. There is no real iPhone Duo to test on.

- [x] Pull to refresh and tab-tap refresh on Podcasts: the page goes back up (Dec 27)
- [x] Refresh: pull by hand and scroll during a refresh; the page doesn't jump
- [x] Update over 1.0.4: Home loads its shelves
- [x] Sign-in: open the keyboard on the first screen; tap inside typed text, double-tap a word, tap a field's padding; Next on Username moves to Password
- [x] Sign-in: deny Local Network access, enter a home address; the message points to that setting
- [x] Sign-in: a bare home IP for an http-only server connects
- [x] Sign out and back in; widgets update after closing and reopening the app
- [x] CarPlay
- [x] Album page: Play and Shuffle look right
- [x] A long title in a song, episode and download row keeps its buttons on the first line
- [x] Recent searches: tap one, clear the field
- [x] VoiceOver in Settings at the largest text size
- [x] Offline: lock the phone while a stream drops, play a download from the Lock Screen, open the app, pause, open Control Center; no late offline alert
- [x] Podcasts: Your Top Shows lists the shows you listen to most, has no numbers, and stays put while an episode plays
- [x] Podcasts: Recommended opens online and in airplane mode, its whole title shows, and it fills in after a refresh

### What's New (as submitted)

```
• iPhone Duo support: unfold for side bars, wider grids and pages that split at the fold, with the queue and chapters next to the art in Now Playing
• Podcasts, reorganized: Continue Listening and New Episodes come first, then Your Top Shows (the ones you actually listen to), and Recommended for You has its own page
• Easier sign-in: a new look, a quick intro if you're new to Jellyfin, and plain-language errors when Wavetile can't connect
• Text fits at the largest sizes
• Pull to refresh no longer gets stuck
• Fixes for http servers, long titles and stray offline alerts
```

## Accepted risk: token on plain-HTTP servers

Accepted by the user on 2026-11-10. Code: `Connectivity.pathChanged`, `AudioPlayer.networkChanged(strict:)`.

A same-interface network update no longer drops the playing stream. It keeps its open connection while the server is re-verified (about 0.5 s plus one probe). If the listener moves from home Wi-Fi to another network with the same address range, and someone there runs a look-alike server at the old address, that server could receive the Jellyfin session token in that window. The token can be revoked and is not the password. Not planned; serving Jellyfin over HTTPS removes the risk.

## Standing facts

| | |
|---|---|
| App Store | "Wavetile Music", <https://apps.apple.com/app/wavetile-music/id6826722664>, free, 13+, live since Nov 12, 2026 |
| Privacy | Data Not Collected; policy at <https://wavetile.com/privacy> |
| Reviewer access | Jellyfin's public demo, `https://demo.jellyfin.org/stable`, user `demo`, blank password; fallback plan in [reviewer-server.md](reviewer-server.md) |
| CarPlay | Audio entitlement granted Oct 30, 2026 |
| Website | Deploys from `main` when `site/` changes |
| Contact | realslimscrawny@gmail.com |
