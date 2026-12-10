---
paths:
  - "Packages/WavetileKit/Sources/JellyfinKit/**"
  - "Packages/WavetileKit/Sources/Playback/**"
  - "Packages/WavetileKit/Sources/Downloads/**"
  - "Packages/WavetileKit/Sources/Persistence/**"
  - "Packages/WavetileKit/Sources/Podcasts/**"
  - "Packages/WavetileKit/Sources/Library/**"
  - "project.yml"
---

## Networking and server data
- Plain HTTP only to LAN hosts; `NSAllowsArbitraryLoadsInMedia` is for podcast audio only. Keep the token off cleartext. A network change or foreground makes an HTTP server prove itself again, and the player drops its loaded streams until it has (`AudioPlayer.networkChanged`); a same-interface path update keeps playing (HLS streams too), and keeps background downloads running, while the server is re-verified, and both stop if it fails (dropping streams on every update stalled playback; cancelling downloads restarted every song so they never finished). Download starts re-check `allowsToken` right before each task is created. Accepted risk (user, 2026-11-10): token exposure for about a second after a same-subnet Wi-Fi hop; details in `docs/LAUNCH.md`, fix is HTTPS. Streams buffer 120 s ahead, 30 s on a metered path (`isMeteredNetwork`). A song the server has to transcode streams as HLS (`streamRequest(seekable:)`), so seeking works anywhere; a progressive transcode restarted at 0:00 on a seek past it. Downloads stay progressive MP3; their Xing header says 0 frames (ffmpeg wrote it while streaming), so downloaded files load with precise timing (`AudioPlayer.localAsset`) or every seek lands at 0:00.
- Server data is untrusted for destructive steps: anything that replaces or prunes cached or server data (playlist and collection membership, library prune, collection rename) reads every page through `completeItems` and fails closed on a missing `Items` or total; a feed that didn't parse to the end (`ParsedFeed.isComplete == false`) never prunes episodes; an unreadable synced subscription list is ignored, not treated as empty; a library mirror with no songs at all never removes or shrinks a download (`syncedDownloadSource`). Numbers from feeds, chapters and the synced podcast record are range-checked before use (`FeedParser.maxDuration`, `PodcastSyncState.isPlausibleDate`): never convert one to `Int` or `Duration` unchecked.
- Jellyfin IDs follow file paths, so a renamed or moved folder re-IDs its album and songs. After a sync, an album download whose ID is gone moves to the only album with the same title and album artist and downloads again (`repairAlbumDownloads` in `Persistence/DownloadRelink.swift`; songs aren't relinked, deliberately: no other client does it and it put fuzzy matching inside the sync). An unmatched one shows "No Longer on Your Server" (`isStaleAlbumDownload`: only when the server also fails, and a complete sync that began after the download didn't see the album; `syncState.lastStarted`).
