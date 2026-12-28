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
| Older build-by-build notes, incl. 1.0.5's builds and device checklist | [archive/launch-history.md](archive/launch-history.md) |

## Now — December 28, 2026

| | |
|---|---|
| Live | 1.0.5, build 202612271349, approved and released Dec 28 |
| In review | Nothing |
| Next step | "A week later" in [release-checklist.md](release-checklist.md) |

## Versions

| Version | Submitted build | Commit | Submitted | Approved | Main change |
|---|---|---|---|---|---|
| 1.0.5 | 202612271349 | `0275fdc` | Dec 27 | Dec 28 | iPhone Duo, new sign-in, Podcasts tab reorganized |
| 1.0.4 | 202612151330 | `13cea07` | Dec 15 | By Dec 26 (exact date not recorded) | Grid layout, generated covers, podcast sync fixed |
| 1.0.3 | 202612051812 | `e776a50` | Dec 6 | Dec 15 | Scrubbing fixed for downloads and transcodes, rating prompt |
| 1.0.2 | 202611211910 | `b196d39` | By Nov 28 | By Dec 4 | Offline redesign, downloads no longer stall |
| 1.0.1 | 202611162050 | `d9f38c3` | Nov 18 | By Nov 21 | Player links, connectivity fixes |
| 1.0 | 202611110730 | `8f83647` | Nov 11 | Nov 12 | First release |

Each approved version has a Git tag (`v1.0` to `v1.0.5`) on the commit its build came from.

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
