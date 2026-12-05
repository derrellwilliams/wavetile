# Wavetile search and LLM discoverability

How Wavetile gets found: App Store search (ASO), web search (SEO) and LLM answers (GEO). Split out of [LAUNCH.md](LAUNCH.md) on 2026-11-07; completion status lives there. Launch marketing (channels, press, community and directory listings, positioning pitch) is deliberately not planned here.

Goal: when someone searches or asks an LLM for "a Jellyfin music app for iPhone", Wavetile is in the answer.

**Wording.** Use one line, word for word, in the App Store description and GitHub: *Wavetile: your Jellyfin music and your podcasts, in one app.* Spell the name **Wavetile**: one word, capital W only ("Wave tile" brings up flooring and acoustic panels).

## App Store (ASO)
The listing text lives in App Store Connect (the old `app-store-listing.md` was removed Nov 11; git history keeps it). Name remains Wavetile Music, with Jellyfin referenced as compatibility in the subtitle and description.

Keyword rules: use comma-separated relevant terms within Apple's byte limit; avoid duplicating the app name or using competitor trademarks. Privacy answers live in [privacy-answers.md](privacy-answers.md) and remain conditional on service relationships and final archive review.

**After launch:**
- Use `SKStoreReviewController` at a good moment, e.g. after the 3rd listening session or a finished download, never on first launch.
- Reply to every review.
- Use In-App Events for big updates (CarPlay, for example).

## Search (SEO) — wavetile.com
| Item | Notes |
|---|---|
| Home page `<title>` | `Wavetile: Jellyfin Music & Podcast Player for iPhone` |
| Pages | Live: Home, Why Wavetile (`/why-wavetile`), Podcasts with Jellyfin (`/jellyfin-podcasts`), Download (`/getting-started`), Support, Privacy. Guides linked from the header nav on every page. Later: Changelog |
| Structured data | `MobileApplication` JSON-LD (live). At launch add `offers`, `downloadUrl`, and rating once reviews exist |
| Smart App Banner | `<meta name="apple-itunes-app" content="app-id=…">` |
| Compare | `/why-wavetile` covers "X vs Y" searches honestly: it names Finamp, Jellify and Manet as good options and says when to pick Wavetile. Don't claim features of other apps without checking them |
| Changelog | Every release on its own dated page. Fresh content for crawlers |
| Search consoles | Submit the sitemap to Google Search Console and Bing Webmaster Tools (Bing also feeds ChatGPT search and Copilot) |

## LLM visibility (GEO)
LLMs recommend what is written about consistently in many places they trust.

1. **Don't block AI crawlers.** Cloudflare can block AI bots (AI Crawl Control / managed robots.txt). Allow GPTBot, OAI-SearchBot, ClaudeBot, PerplexityBot and Google-Extended on wavetile.com.
2. **`/llms.txt`**: a plain-text summary of what Wavetile is, who it's for, its features, the App Store link and FAQs.
3. **Answer questions the way people ask them**, in the first sentence: the guide pages do this ("Podcasts with Jellyfin, on iPhone", "Getting started"). The home page stays short by design.
4. **GitHub**: put the positioning line in the repo description, add topics (`jellyfin`, `ios`, `music-player`, `podcast`, `swiftui`, `selfhosted`), and link the App Store and site.
5. **Check it monthly**: ask ChatGPT, Claude, Perplexity and Gemini "best Jellyfin music app for iPhone" and log the results.

## Baseline and changes — 2026-12-04
App Store Connect, Sep 5–Dec 3 (live since Nov 12):

| Metric | Value |
|---|---|
| Impressions | 2.82K |
| Product page views | 169 (155 through Dec 2) |
| First-time downloads | 29 (redownloads 9, updates 12) |
| Downloads by source | App Store Search 35, Browse 6, App Referrer 2 (web traffic sends almost nothing yet) |
| Active devices | 1–3 a day from Nov 13; "Active last 30 days" 11 on Dec 3 (opt-in only, and the user's own phone doesn't share analytics, so all of it is other people) |
| Deletions | 8 (opt-in, all from search): likely people without a Jellyfin server |

Funnel: impressions → page views about 5.5%, page views → downloads about 19%. Search-result taps are the weak step.

Done Dec 4 (not yet shipped or deployed):
- **App Store header and search-result images** in `scratch/app-store-assets/` (PNG, RGB, no alpha; re-render with `assets.swift`) and as editable frames in the Wavetile Figma file (Wavetile page, "App Store / Header 3840×1646" and "App Store / Search Results 3840×2560"). Specs: header 21:9 3840×1646, safe area 1646×661 at (1097, 493); search 3:2 up to 3840×2560, safe area 2168×1030 at (836, 765); no alpha; needs iOS 27; reviewed through Asset Library, no new version needed. Uses the App Store screenshots only (no third-party podcast logos).
- **In-app rating prompt** (`Features/ReviewPrompt.swift`): 21+ days since first use, plays on 7+ different days, once per version and 180+ days apart, and only when a song or episode ends while the app has been on screen 2+ minutes. Plus a "Rate Wavetile" row in Settings → About. Ships with the next version.
- **Site pages** `/jellyfin-carplay`, `/jellyfin-offline-music`, `/changelog`: in the sitemap and `llms.txt`, linked from Why Wavetile, deliberately not in the header nav or on the home page yet. Comparison now names Finamp, Jellify, Manet, Finer Player, AmpFin and Dee Jellie (names only; no feature claims about them).

**Keyword field** (100 bytes; words in the name and subtitle are already indexed, so don't repeat them). Current: `flac,gapless,offline,self-hosted,carplay,opml,alac,lossless,streaming,player,server,audio,library`. "streaming, player, audio, library" are crowded generic words a new app won't rank for. If the subtitle already has Jellyfin and podcast(s): `flac,gapless,offline,carplay,lossless,alac,opml,selfhosted,homelab,nas,mp3,radio,server,downloads` (97 bytes). If it doesn't: `jellyfin,podcast,flac,gapless,offline,carplay,lossless,alac,selfhosted,homelab,nas,mp3,radio,opml` (97 bytes). No competitor names.

## Outreach drafts
Posting is the user's call; check each community's self-promotion rules first.

**r/jellyfin** (title): *I made Wavetile, a free Jellyfin music + podcast player for iPhone*
> I wanted one app for my Jellyfin music and my podcasts, so I built Wavetile. It keeps a local copy of your library, so browsing is instant and works offline (tested with 50,000 tracks), plays gapless, and downloads albums and playlists as 256 kbps MP3 or the original FLAC. Podcasts are optional: directory search, OPML import, chapters, transcripts, with subscriptions synced through your Jellyfin account. CarPlay, widgets, Siri. No account, no analytics, no tracking. Free, iOS 26.1+. App Store: https://apps.apple.com/app/wavetile-music/id6826722664 · Site: https://wavetile.com · Source: https://github.com/derrellwilliams/wavetile. Feedback and bug reports welcome.

**awesome-jellyfin** (pull request, music clients section; match the list's format):
> [Wavetile](https://wavetile.com) - Native iPhone music and podcast player for Jellyfin, with offline library, gapless playback, FLAC downloads and CarPlay.

**AlternativeTo** (alternative to Finamp, Manet, Plexamp-style players): *Wavetile is a free Jellyfin music player for iPhone with a podcast player built in. It keeps your library on the device for instant, offline browsing, plays gapless, downloads MP3 or original FLAC, and supports CarPlay, widgets and Siri. No account or tracking.*
