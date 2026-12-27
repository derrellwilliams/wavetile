---
paths:
  - "Packages/WavetileKit/Sources/Features/Home/**"
  - "Packages/WavetileKit/Sources/Features/Podcasts/**"
  - "Packages/WavetileKit/Sources/Podcasts/Recommendations.swift"
  - "Packages/WavetileKit/Sources/Persistence/Discovery.swift"
---

## Home feed (`Features/Home`)
Shelves are read from the local DB on init (first frame, works offline), then `load()` refreshes the history shelves from the server. Pull to refresh syncs music and enabled podcast feeds first; launch and foreground do the same when stale (>1h).
- Order: Recently Played (up to 14 artwork-only `CompactAlbumTile`s in two rows that scroll sideways as one, filled down each column: 1 over 2, 3 over 4; 3½ columns on screen; one row with 3, left out below 3; `HomeModel.recentsLayout(count:)`) → Heavy Rotation (most played of all time, minus anything Recently Played shows; `HomeModel.arrangeHistoryShelves`) → Latest Podcast Episodes (if enabled) → Your Playlists & Collections → Recently Added → up to 3 Artist Spotlights, with Rediscover (favorited or 3+ play albums unplayed for 30 days, a shuffle of the 40 longest unplayed, local only) after the first. A new listener (`HomeModel.isNewListener`) also gets a first-visit welcome card on top and 2 genre shelves after Recently Added. Offline puts the offline notice and a Downloaded row first.
- Random picks change on launch and pull to refresh, not on the server refresh.
- If shelf names or their order change, update `README.md`, `site/llms.txt` and the CarPlay page once that version is live.

## Podcasts tab (`PodcastsView`)
Continue Listening → New Episodes → Your Top Shows (followed shows ranked by episodes listened to, `PodcastDatabase.topShows`) → the library links, the last of which is Recommended for You (`RecommendedShowsView`; `PodcastRecommender` refreshes after each feed refresh and again when the page opens; scoring and caching are documented in `Podcasts/Recommendations.swift`). Only show titles and genre IDs may leave the device.
