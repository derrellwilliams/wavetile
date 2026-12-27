# App Store privacy answers

What App Store Connect says about Wavetile's data, and why. Entered and published November 8, 2026. Read it again whenever a release adds an SDK, a service, or anything that leaves the device. The November worksheet with its full reasoning is in Git history (this file before December 27, 2026).

## Answers

| Question | Answer | Why |
|---|---|---|
| Is data collected from this app? | **No** (Data Not Collected) | No analytics, ads, crash reporting or attribution in the app, and no server of ours. Assumes no partner keeps app users' data (the user's confirmation, Nov 8) |
| Tracking | **No** | `NSPrivacyTracking` is false; no tracking domains, IDFA or data brokers |
| Privacy policy | `https://wavetile.com/privacy` | |
| User privacy choices URL | Blank | No account of ours to manage |
| Privacy contact | realslimscrawny@gmail.com | Same as site and support |
| Age rating | 13+ | Podcasts can contain mature themes |
| Export compliance | Exempt encryption only (HTTPS and the system's) | `ITSAppUsesNonExemptEncryption = false` in `project.yml` |
| In-app purchases, ads | None | |

Apple counts data as collected when it leaves the device and the developer or a partner can access it beyond serving the request. Apple's own collection doesn't need disclosing. [Apple's definitions](https://developer.apple.com/app-store/app-privacy-details/).

## What leaves the device

| Destination | What is sent | Who runs it |
|---|---|---|
| The user's Jellyfin server | Username and password (sign-in only), access token, library and playback requests, play reports (offline plays are queued in `pendingPlay` and sent later), favorite, playlist and collection edits, uploaded covers, podcast subscriptions and progress, and a client identity: app name and version, device name, and a random per-install device ID | The user or their host |
| `itunes.apple.com`, `rss.marketingtools.apple.com` | Podcast search text, show lookups by ID, top charts by country and, for Recommended for You, only a show title and genre IDs; plus the IP address | Apple |
| Podcast publishers and their CDNs | Requests for feeds, audio, artwork, chapters and transcripts, with the IP address and a User-Agent. Never Jellyfin credentials. Artwork can load while browsing, before following a show | Third parties |
| Safari | Privacy, support and other links open outside the app | The website uses Vercel Web Analytics; the app has none |

On the device only: library and podcast databases, downloads, preferences, widget snapshots, and Keychain items (session token, device ID). Sign-out clears account data and downloads and tries to delete the token; if iOS refuses, cleanup is retried and that session can't be restored meanwhile. The device ID and some preferences stay, and Keychain items can survive an uninstall. Ending the session on the server is best effort.

## Manifests and SDKs

| Item | Declares |
|---|---|
| `App/PrivacyInfo.xcprivacy` | No tracking, no collected data; UserDefaults `CA92.1`, file timestamps `C617.1`, disk space `85F4.1` |
| `Widgets/PrivacyInfo.xcprivacy` | No API reasons; it shares JSON and artwork files, not UserDefaults |
| GRDB | No collected data |
| NIOPosix (through the Jellyfin SDK) | File timestamps `0A2A.1` |
| Nuke, Get, jellyfin-sdk-swift | Image cache and networking only |
| Inject | Debug builds only |

## If the answer has to change

Adding analytics, crash reporting, or a server of ours that app users reach means redoing these answers in the same release. Candidates to disclose then: user and device ID, listening history, playlists and covers, search text, and support messages. Jellyfin requests carry an account and a stable device ID, so kept data would probably count as linked to the user.
