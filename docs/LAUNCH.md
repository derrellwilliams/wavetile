# Wavetile release & launch plan

The working checklist for engineering, App Store preparation, launch and follow-up. Version 1.0 (build 202611110730) was submitted to App Review on 2026-11-11 and approved on 2026-11-12 ("eligible for distribution", automatic release). Version 1.0.1 (build 202611162050) was submitted to App Review on 2026-11-18. Version 1.0.3 (build 202612051812) was submitted to App Review on 2026-12-06. Update status here with a date and evidence; don't keep competing checklists in agent memory. An unchecked item is unfinished or unverified, not necessarily a known defect.

- Evidence behind the gates: [qa-evidence.md](qa-evidence.md) (security, privacy, Release/config, sanitizer records).
- App Store, web search and LLM discoverability notes (ASO, SEO, GEO): [search-optimization.md](search-optimization.md).
- Submission copy: [app-review-notes.md](app-review-notes.md) (pasted into App Store Connect Nov 11), [privacy-answers.md](privacy-answers.md). The listing text lives in App Store Connect; the old `app-store-listing.md` was removed Nov 11 (git history keeps it).
- Reviewer server plan (fallback only; the public demo is in use): [reviewer-server.md](reviewer-server.md).
- Device checks: signed off 2026-11-08 (build 202611072135); build 202611110730 device-checked by the user 2026-11-11 before submitting; 1.0.1 build 202611162050 tested on TestFlight by the user before submitting Nov 18.

Consolidated 2026-11-06 and reorganized 2026-11-07 (tiers below, evidence and search notes split out). Historical test results are preserved, not rerun or certification of the latest build. This plan doesn't itself authorize uploads, CI setup, delegation, commits or public posts.

## Current status — 2026-11-28

Dec 4: 1.0.2 shows Ready for Distribution in App Store Connect. Organic-traffic work (rating prompt for the next version, App Store header and search images, three unlinked site pages, keyword options) is recorded in [search-optimization.md](search-optimization.md#baseline-and-changes--2026-12-04); none of it is shipped or deployed yet.
Dec 5: App Store header (21:9) and search-results (3:2) images submitted through Asset Library (Waiting for Review, submission 5dfe4652). Not checked in Preview before submitting: once approved, check the iPad and landscape crops (the header's wave sits about 113 px below Apple's safe area). Final art is in the Figma file, with in-situ iPhone mockups at node 425:190. Dec 5 ~1:20 PM: both images approved and attached to the 1.0.3 product page (Header and Search Results tabs); they go out with 1.0.3 unless App Store Connect offers publishing them on 1.0.2. Version 1.0.3 started in App Store Connect: promotional text and description rewritten (library speed and "free, with no subscription, no in-app purchases and no ads" moved up; no "forever" promise, and no pricing in name, subtitle or images per guideline 2.3.7); What's New: "Rate Wavetile from Settings → About" plus fixes. Before submitting 1.0.3: TestFlight device check of the rating prompt (`-askForReview`).

Nov 28: App Store Connect screenshots show version 1.0.2, build 202611211910, submitted and Waiting for Review. The screenshots do not establish whether the previously listed device and accessibility checks were completed.

| Area | State |
|---|---|
| 1.0.3 | Dec 5: version 1.0.3, build 202612051339 (`235c7f6`, main) uploaded to TestFlight (1.0.2 is Ready for Distribution, so its train is closed). Since 1.0.2 (`b196d39`): Rate Wavetile in Settings → About; a conservative App Store rating prompt (21+ days since first use, plays on 7+ different days, once per version and 180+ days apart; only when a song or episode plays to its end while Wavetile has been on screen 2+ minutes, never with CarPlay connected or a sheet up) (`ac68a41`, review fixes `c1436c4`); a song that ends in a gapless advance is reported to Jellyfin as played from its own clock (the shared clock could already be the next song's). Before submitting: TestFlight device check: play an album through gaplessly and confirm Jellyfin play counts rise; launch with `-askForReview` and let a song end on its own: the rating sheet appears about 3 s later (TestFlight never shows the real sheet, so check this in a Debug run); skip a song: no sheet. Dec 5: build 202612051453 (`bcc123b`) replaces it: scrubbing a song the server transcodes (over a VPN, say) no longer restarts it at 0:00 (HLS instead of a progressive MP3, `2d64fff`, `233cc47`); 1.0.3 review fixes: an episode stopped before it loads keeps its resume point, the rating prompt doesn't count a skip in the last 2 s as an end, transcoded songs keep playing through same-Wi-Fi network chatter (`bcc123b`). Device check before submitting: over the VPN, scrub a song: it holds, and it advances at its end; change Wi-Fi mid-song: playback recovers; open an episode with a saved position and skip away before it loads: the position is kept; Jellyfin play counts rise. Dec 5: build 202612051525 (`53538d4`) replaces it: downloaded songs scrub again (Jellyfin's MP3 downloads have a Xing header saying 0 frames, so AVFoundation timed them at 0 s and every seek went back to 0:00; songs on the device now load with precise timing, which also fixes files already downloaded); the HLS follow-ups are simpler (no transcode DELETE call). Device check before submitting: open a downloaded album and scrub a song several times, also in Airplane Mode: it holds and keeps playing; scrub a streamed song over the VPN: it holds; a downloaded podcast episode starts quickly and resumes where it left off. Dec 5: device check passed on TestFlight 202612051525: downloaded songs scrub and hold, streamed songs scrub over the VPN, downloaded episodes start quickly and resume. Dec 5: build 202612051723 (`38f685c`) replaces it: Home's Recently Played is a compact 2×3 grid (small art and title on a card, like Spotify's recents; `4d3d693`, review fixes `38f685c`); an episode's progress moves into its Play button like Apple Podcasts (short bar and time left; the bar under it read as a scrubber that couldn't be dragged; `8c9acc8`, `1e23f41`). Device check before submitting: Home shows six recents in a 2×3 grid, a tap zooms into the album, long-press offers Remove from Recently Played; a started episode's Play button shows its bar and time left, and the playing episode's counts down live. Dec 5: build 202612051812 (`e776a50`) replaces it: in the recents grid the download mark moves onto the artwork as a smaller disc, top-right like every tile, so titles keep the card's width (`6471088`, `e776a50`). Device check before submitting: a downloaded album in Recently Played shows the small mark on its art's top-right and its title uses the full card. Dec 6 6:11 PM: build 202612051812 submitted to App Review (Ready for Review → Waiting for Review, per App Store Connect History). Dec 10 3:29 PM: still Waiting for Review (~4 days), no further History entries. Dec 11: build 202612111303 (`bea9534`) uploaded to TestFlight while 202612051812 waits for review (not submitted): layouts on a Müller-Brockmann grid with no dividers; artist names in Inter; an artist's page lists the albums they appear on (migration v10); playlists and collections without art get graphite grid covers (six layouts, Wavetile palette in dark mode, Vellum in light) captioned with the list's name and creation date (migration v11); podcast titles with an escaped `&amp;` read "&", fixed once per feed (podcast migration v7); downloaded episodes are one list, newest first (`8166300`, review fixes `bea9534`). Device check before submitting: launch over an existing install (migrations v10, v11 and podcast v7 run once); a playlist without art shows a grid cover with its name and date, in both themes; an artist who guests on others' albums shows Appears On; a podcast whose feed escapes "&" in its title reads "&"; Downloaded episodes sort newest first. Dec 12 (`d5781f9`, review fixes `c8b89f3`; in no build yet): podcast sync with Jellyfin has failed since podcasts shipped (`e7db5f8`), at least against the user's server: Jellyfin adds Jellyfin Web's `dashboardTheme` and `tvhome` to every DisplayPreferences record's CustomPrefs, null when unset, and the SDK's `[String: String]` can't decode that. So listening state and subscriptions didn't sync across devices, and with sync on, the cleanup that marks stopped episodes played never ran. Preferences are now read as raw JSON with the nulls dropped. Also: an episode paused in the player is no longer spared by the cleanup (it stayed in Continue Listening while the app lived); if marked played, it still resumes where it was. Verified in the simulator against the user's server (sync succeeds; an episode paused 35 s from the end leaves Continue Listening and resumes at 27:15 of 27:50). Device check for the next build: with sync on, listen on one device and see the position on another; pause an episode under a minute from the end, leave the app in the background over an hour, return: it's gone from Continue Listening and the mini player still resumes it. Dec 12: build 202612121122 (`d8bab7f`) uploaded to TestFlight while 202612051812 waits for review (not submitted): podcast listening state and subscriptions sync across devices again, and an episode stopped near its end (or left 4 days) leaves Continue Listening. Device check before submitting: the Dec 12 checks above, plus everything listed for 202612111303. |
| 1.0.2 | Nov 21: version 1.0.2, build 202611211125 (`45b4bc9`, main) uploaded to TestFlight (1.0.1 was approved, so its train was closed). Since 1.0.1 (which matches `cc0f5bd` minus the secret-scanner files): Wi-Fi off marks a local server unreachable at once (`4a12ca3`); podcast cleanup marks stopped and stale episodes played and removes played downloads (`9ab58ca`, `f332962`); connectivity fixes (`a48ce10`, `258e4ab`), since reworked by the offline redesign below (`83f8213`, `7f95e68`); AirPlay in every detail page's bar capsule; episodes played from Latest carry on into the next Latest episodes; a finished episode no longer replays. Nov 21: build 202611211236 (`2543c29`) replaces it: album downloads whose album changed ID on the server (renamed or moved folder) move to the new ID and download again; one with no match shows "No Longer on Your Server" with Remove Download (`f300cb9`..`2543c29`). Nov 21: build 202611211910 (`b196d39`) replaces it: downloads no longer stall on a plain-HTTP server (a same-Wi-Fi network update cancelled every transfer, so each song and its Jellyfin conversion restarted and never finished; progress also froze after a restart). Same-interface updates now keep transfers running and stop them only if the server fails its re-check (`152e7dd`, review fixes `b196d39`). Device check: download a playlist while AirPlay plays; every song finishes and received bytes keep rising. Before submitting: TestFlight device check, including the offline checks below |
| Offline redesign (in 1.0.2) | Nov 21 (`83f8213`, `7f95e68`, both before build 202611211910, so it ships in 1.0.2): simpler offline design. Download mark on downloaded albums, playlists and collections; only a lost network dims; an unreachable server only shows the notice with Retry after a confirmed request failure. Before submitting: device check (Airplane Mode, server stopped, leaving home, CarPlay) and confirm the 3 accessibility audit failures predate it (see qa-evidence.md, Nov 21) |
| 1.0.1 | Nov 18: version 1.0.1, build 202611162050 (`d9f38c3`, main) added for review after the user tested it on TestFlight. Changes: Artist • Album player links; connectivity fixes (offline notice at once when Wi-Fi goes off, LAN server comes back over VPN). QA: Nov 16 regression run in qa-evidence.md |
| Submission | Nov 11 ~1:39 PM MST: version 1.0, build 202611110730 (`8f83647`, main) submitted. **Approved Nov 12**: App Store Connect email 3:25 PM, "Review of your submission has been completed. It is now eligible for distribution." App name "Wavetile Music", `https://apps.apple.com/app/wavetile-music/id6826722664`. Automatic release |
| Code | `main` is what the build was cut from; later commits touch only a UI test, docs and the site. Plain-HTTP token risk accepted (see QA-2 / QA-3 remaining) |
| Automated QA | Nov 11: package 214/214, no runtime warnings; UI 20/21, the one failure (Now Playing time-label contrast, measured 4.95:1+) is a false positive now skipped in the audit. Details in qa-evidence.md |
| Dependencies | 10 pins, no OSV advisories (rechecked Nov 11) |
| Review access | Public demo `https://demo.jellyfin.org/stable`, user `demo`, blank password (Password field holds a placeholder). Last checked Nov 10 and again before submitting. Fallback: [reviewer-server.md](reviewer-server.md) |
| Privacy | "Data Not Collected", policy `https://wavetile.com/privacy`; archive privacy report generated by the user Nov 11 |
| Signing / CarPlay | CarPlay Audio granted Oct 30 and enabled |
| Website | App Store link, Smart App Banner and `downloadUrl` live in `site/` (edited Nov 12, not yet deployed or pushed) |
| Public beta | Retired Nov 12: links removed from site, README, SECURITY. Still to do in App Store Connect (user): expire the public link / stop the TestFlight group |
| Contact | realslimscrawny@gmail.com (site, support, privacy) |

**Next steps**
1. Done: live on the App Store Nov 12.
2. Review and deploy the site changes (not committed), then finish the Launch day list.
3. Keep the demo server working until the review fallback is no longer needed.
4. Still open (optional): look at App Accessibility in App Store Connect.

## If 1.0.3 misbehaves

What changed in 1.0.3 (since `b196d39`) and where to look first. Device logs: connect the phone, open Console.app, filter on subsystem `com.derrellwilliams.wavetile`, category `playback`. Server side: Jellyfin Dashboard → Activity, Active Devices (shows "Transcoding"), and Logs (`FFmpeg.Transcode-*`).

| Symptom | Likely cause | Clues | Quick way back |
|---|---|---|---|
| Transcoded songs won't play, stall, or a scrub still restarts at 0:00 | Playback asks Jellyfin for HLS (ts/AAC 320k) when it transcodes (`streamRequest(seekable: true)`) | Log "Stream is HLS (server transcode)" means the server transcoded; none means direct play. Jellyfin's FFmpeg log for that session | In `AudioPlayer.makeItem`, `seekable: true` → `false` (1.0.2 behavior: progressive MP3, seeks past the transcode restart). Commits: `2d64fff`, `233cc47`, HLS parts of `bcc123b` |
| Transcoded songs louder or quieter than others | Levelling on HLS is the player's volume (`segmentedVolume`), since audio mixes don't apply to HLS | Same log line prints the level applied | Turn off Volume Levelling to compare |
| Small gap between two transcoded songs | Known, accepted: HLS items don't play gaplessly | Only between transcoded songs | None needed |
| Playback hiccups when the network changes | A real network change drops and reloads server streams; a same-Wi-Fi update keeps them playing while the server is re-checked (`networkChanged`) | Log "Dropping streams for a network change at N s" should appear only for real changes or a failed re-check | Plain-HTTP servers only; HTTPS skips all of this |
| Server busy with leftover transcodes | Dropped HLS streams end theirs (`DELETE /Videos/ActiveEncodings`); the stop report ends the current one | Jellyfin Active Devices after skipping around | Jellyfin ends idle transcodes on its own after about a minute |
| An episode loses its place | Stop position comes from `stoppedClock` (`bcc123b`) | Was it stopped or skipped before the stream loaded, or right after a seek? | Compare `stoppedClock` with the shared `currentTime` |
| Play counts missing | `reportStopped` with the item's own clock after a gapless advance (`stoppedClock`) | Jellyfin Activity; offline plays are queued (`onUnreportedPlay`) | — |
| Rating prompt too often, or never | Rules in `Features/ReviewPrompt.swift`; iOS also caps it (3 a year, never in TestFlight, off if the user disabled it) | UserDefaults keys `reviewPrompt.firstUse`, `.listeningDayKeys`, `.askedVersion`, `.askedAt`; test with `-askForReview` in a Debug run | Remove `.reviewPrompt(app.reviewPrompt)` in `MainTabView.swift` (Rate Wavetile in Settings stays) |

## Shipped in 1.0

The pre-submission gates are closed; the per-item detail (QA-1 to QA-8, the eight targeted reviews R1-01 to R8-01, rejection risks) is in [qa-evidence.md](qa-evidence.md) and git history (this file before 2026-11-12).

- **Submission (P0):** reviewer access, privacy, listing, 7 screenshots (third-party art risk accepted), age rating 13+, export compliance, free in all territories, review notes, RC build 202611110730 device-checked, submitted Nov 11, approved Nov 12.
- **Quality gates (P1):** sanitizers, Release Analyze, migration and odd-server-data tests, security and code reviews with fixes, device checks signed off 2026-11-08 and again Nov 11. QA-2/QA-3 and QA-8 stay "partial": further resource-exhaustion testing and a second-opinion review are optional.
- **Accepted residual risk (user, 2026-11-10): token on plain-HTTP servers after a same-subnet Wi-Fi hop.** Same-interface path updates no longer drop the playing stream; it keeps its open connection while the server is re-verified (about 0.5 s plus one probe). If the listener hopped from home Wi-Fi to another network using the same address range, and someone there runs a look-alike server at the old address, that server could receive the Jellyfin session token (a revocable session, not the password) in that window. Not planned; serving Jellyfin over HTTPS removes it. Code: `Connectivity.pathChanged`, `AudioPlayer.networkChanged(strict:)`.

### Still open from QA

- [ ] Recheck dependency advisories and the dependency inventory (last: 10 pins, no OSV advisories, Nov 24; updates available, see qa-evidence.md).
- [ ] Device checks for sections 1 and 2 of the targeted reviews (redirect/Keychain/reauth; failure retry, interruption, routing, CarPlay) were signed off in bulk 2026-11-08; revisit shuffle-history and queue restoration behavior (see qa-evidence.md).
- [ ] QA-7: keep checking Organizer crash reports; record build, period and unresolved crashes.

### P2 — Deferred (explicit)

- QA-9: GitHub Actions package-test CI. Revisit after first submission.
- SwiftLint rule set.
- Download manager/engine and AudioPlayer engine tests.
- Offline-play reporting to Jellyfin, incremental library sync, multi-account support, collection rename (see the backlog in qa-evidence.md).

## Launch preparation — can run alongside QA

Supports a good launch; none of it blocks App Review.

- [x] Domain bought, auto-renew on; site live with Home, guides, Privacy, Support, llms.txt, JSON-LD, sitemap (Oct 29).
- [x] AI crawlers allowed in robots.txt; Cloudflare DNS only (Oct 29).
- [x] Public beta ran Oct 29 to Nov 12 (retired at launch).
- [x] GitHub homepage/topics, MPL-2.0 license, user-facing README (Oct 29).
- [ ] Domain hardening: transfer lock, DNSSEC, Cloudflare 2FA (User; quick win above).
- [x] Verified Google Search Console (Domain property, DNS TXT) and submitted the sitemap; imported the site into Bing Webmaster Tools (Nov 24). Home page already indexed. Indexing requested for the 5 guide URLs in Google and submitted to Bing (Nov 24). Still to check: Bing sitemap status, Google Pages and Performance reports.

## Launch day — after the App Store listing is live

- [x] Listing live Nov 12 (seen ~7:54 PM): "Wavetile Music", `https://apps.apple.com/app/wavetile-music/id6826722664`, 13+, 20.3 MB, Data Not Collected. Install result still to record.
- [x] Site CTAs point to the App Store; QR code on /getting-started (the Download page) made Nov 12 (deploy pending).
- [x] Smart App Banner enabled.
- [x] `downloadUrl` added to JSON-LD (offers already present). Ratings only once real reviews exist.
- [ ] Update site guides, llms.txt, README and GitHub links; update sitemap `lastmod` for changed pages.
- [ ] Publish release notes/changelog. Dec 4: `/changelog` written (not deployed; confirm the 1.0.1 and 1.0.2 release months).
- [ ] Check the support inbox and crash reports after release.

## After launch

- [ ] Monitor crashes, reviews and support; prioritize a maintenance update from real findings.
- [ ] Add an in-app rating prompt at a good moment (never first launch); reply to every review. Dec 4: `ReviewPrompt` built (package tests 247/247), ships in the next version; replying to reviews still open.
- [ ] Trademark search (USPTO classes 9, 41) and consider filing (User; planning item, not an Apple requirement).
- [ ] Monthly (GEO): ask ChatGPT, Claude, Perplexity and Gemini "best Jellyfin music app for iPhone" and log the results.
