# Playback troubleshooting

Where to look first when playback misbehaves. Written for 1.0.3 (compared with 1.0.2, `b196d39`); the "way back" column names those commits, so check the current code before reverting anything.

**Logs.** Connect the phone, open Console.app and filter on subsystem `com.derrellwilliams.wavetile`, category `playback`. On the server: Jellyfin Dashboard → Activity, Active Devices (shows "Transcoding"), and Logs (`FFmpeg.Transcode-*`).

| Symptom | Likely cause | Clues | Quick way back |
|---|---|---|---|
| Transcoded songs won't play, stall, or a scrub still restarts at 0:00 | Playback asks Jellyfin for HLS (ts/AAC 320k) when it transcodes (`streamRequest(seekable: true)`) | The app logs nothing for this. Jellyfin Dashboard → Active Devices shows "Transcoding" for a transcode, and its FFmpeg log (`FFmpeg.Transcode-*`) has the session | In `AudioPlayer.makeItem`, `seekable: true` → `false` (1.0.2 behavior: progressive MP3, seeks past the transcode restart). Commits: `2d64fff`, `233cc47`, HLS parts of `bcc123b` |
| Transcoded songs louder or quieter than others | Levelling on HLS is the player's volume (`segmentedVolume`), since audio mixes don't apply to HLS | Not logged; compare with Volume Levelling off | Turn off Volume Levelling to compare |
| Small gap between two transcoded songs | Known, accepted: HLS items don't play gaplessly | Only between transcoded songs | None needed |
| Playback hiccups when the network changes | A real network change drops and reloads server streams; a same-Wi-Fi update keeps them playing while the server is re-checked (`networkChanged`) | Log "Dropping streams for a network change at N s" should appear only for real changes or a failed re-check | Plain-HTTP servers only; HTTPS skips all of this |
| Server busy with leftover transcodes | The app sends no call to end a dropped stream's transcode (removed in `53538d4`); the stop report ends the current one | Jellyfin Active Devices after skipping around | Jellyfin ends idle transcodes on its own after about a minute |
| An episode loses its place | Stop position comes from `stoppedClock` (`bcc123b`) | Was it stopped or skipped before the stream loaded, or right after a seek? | Compare `stoppedClock` with the shared `currentTime` |
| Play counts missing | `reportStopped` with the item's own clock after a gapless advance (`stoppedClock`) | Jellyfin Activity; offline plays are queued (`onUnreportedPlay`) | — |
| Rating prompt too often, or never | Rules in `Features/ReviewPrompt.swift`; iOS also caps it (3 a year, never in TestFlight, off if the user disabled it) | UserDefaults keys `reviewPrompt.firstUse`, `.listeningDayKeys`, `.askedVersion`, `.askedAt`; test with `-askForReview` in a Debug run | Remove `.reviewPrompt(app.reviewPrompt)` in `MainTabView.swift` (Rate Wavetile in Settings stays) |
