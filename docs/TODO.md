# To do

The only list of open work. Other docs link here instead of keeping their own. Delete an item when it's done; Git keeps the history.

Gathered on December 27, 2026 from the launch plan, the QA log and the search notes. Items marked † come from November reviews and weren't rechecked against today's code, so confirm them before starting.

## Next

- [ ] Push the `v1.0.5` tag and the site and doc updates for 1.0.5 (waiting on the user)
- [ ] Podcasts screenshots (README and site) still say "Latest Episodes"; 1.0.5 says "New Episodes". Retake them
- [ ] Around Jan 4: "A week later" for 1.0.5 in [release-checklist.md](release-checklist.md)
- [ ] Around Dec 29: compare App Store metrics (impression to page view: above 5% means the new images help; near 3.5% means test another image or first screenshot)

## Accounts and settings (user)

- [ ] App Store Connect: expire the public TestFlight link and stop that group
- [ ] App Store Connect: look at App Accessibility
- [ ] App Store Connect: check the approved header image in the iPad and landscape crops
- [ ] Domain: transfer lock, DNSSEC, Cloudflare two-factor sign-in
- [ ] Vercel: check who has access and the deploy protection setting
- [ ] GitHub: confirm Dependabot alerts and secret scanning are on
- [ ] Trademark search (USPTO classes 9 and 41), then decide on filing

## App

- [ ] Watch for reports of the page staying down after a refresh; why iOS does it is unknown (fix: `PullSettler`)
- [ ] Podcast captions are cut off at the largest text sizes
- [ ] Three accessibility audits failed on 1.0.4 (album, Home, Storage); confirm whether they still do and whether they're real
- [ ] Tell the user when a database couldn't be opened, instead of only logging it †
- [ ] A manual refresh killed partway isn't retried for an hour †
- [ ] Recheck shuffle history and queue restoration †
- [ ] Incremental library sync (today every sync is full)
- [ ] More than one account
- [ ] Sync a generated cover's shuffle through Jellyfin

### Downloads
- [ ] Check free space before queueing a large album †
- [ ] Clean up files with no database row after a crash (music and episodes); needs a grace period †
- [ ] The cellular setting doesn't reach transfers already queued †
- [ ] Starting a running download again can add a second Live Activity †
- [ ] Two servers cloned from one setup would share a database and download folder; needs a migration †

### Podcasts
- [ ] New-episode notifications
- [ ] Trim silence
- [ ] Episodes without a `guid` lose their played state when the publisher changes audio addresses †
- [ ] Episodes under 30 seconds count as finished at once †
- [ ] Episode downloads have no size limit or automatic retry †

### CarPlay
- [ ] Show what plays offline; today a row that can't play does nothing †
- [ ] Lists don't refresh while a sync or download keeps writing †

## Code health

- [ ] Run the package tests in GitHub Actions
- [ ] Tests for the `AudioPlayer` engine, `DownloadManager` and `EpisodeDownloadManager`
- [ ] Nuke 13 to 14 (major version; review the migration first)
- [ ] `getAlbumArtists(parameters:)` is deprecated in the Jellyfin SDK (`LibrarySync.swift`)
- [ ] SwiftLint rules
- [ ] Two outdated comments: the recents grid in `HomeView.swift` says six tiles (it's up to 14), and `DownloadManager.swift` points to CLAUDE.md for the accepted token risk (it's in LAUNCH.md)

## Not tested yet

- [ ] Any of the iPhone Duo work on a real one, and two Wavetile windows side by side
- [ ] iOS 26 with the 1.0.5 code
- [ ] Same-Wi-Fi network change while a transcoded song plays

## Growth

- [ ] Search consoles: Bing sitemap status; Google Pages and Performance reports
- [ ] Reply to every App Store review
- [ ] Monthly: ask ChatGPT, Claude, Perplexity and Gemini for the "best Jellyfin music app for iPhone" and log the answers
- [ ] Listings: awesome-jellyfin and AlternativeTo (drafts in `search-optimization.md`); check each one's rules on AI-assisted code first
- [ ] jellyfin.org client list: from October 2027, when the project is a year old, or sooner with clear user interest
- [ ] An In-App Event for a big update
- [ ] Confirm the release months of 1.0.1 and 1.0.2 on the website changelog

## Decided against

- Predicting whether the server is reachable (removed Nov 21 after repeated bugs)
- Relinking single songs after a server re-ID (album downloads only)
- Posting on r/jellyfin
- iPad and landscape layouts for regular iPhones
