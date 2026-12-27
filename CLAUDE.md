# Wavetile

Native Jellyfin music + podcast player for iPhone (iOS 26.1+, Swift 6, SwiftUI; adapts to iPhone Duo on iOS 27.1). Bundle `com.derrellwilliams.wavetile`.

## Build & run
- `Wavetile.xcodeproj` is generated: edit `project.yml`, then `xcodegen generate` (also after adding/removing files in `App/`).
- `.claude/settings.json` lets Claude run the build, test, `xcresulttool`, `xcodegen generate` and everyday `simctl` commands below without a prompt. `simctl spawn` is allowed only for `spawn booted log ...`; any other `spawn` asks, because it runs a process outside the sandbox. TestFlight archive and export still ask.
- Feature development: use the Xcode MCP (`xcode` server) for building (`BuildProject`), running (`RunProject`), previews (`RenderPreview`), tests (`RunSomeTests`, `RunAllTests`), build logs and issue checks (`GetBuildLog`, `XcodeRefreshCodeIssuesInFile`), and docs search (`DocumentationSearch`). Its tools take a workspace identifier: get it from `XcodeListWorkspaces`, or open `Wavetile.xcodeproj` with `XcodeOpenWorkspace`. Run `xcodegen generate` first when `project.yml` or the files in `App/` changed. The `xcodebuild`/`xcrun simctl` commands below are the fallback (MCP not available, background UI test runs) and are still how TestFlight archives are made.
- Build (fallback): `xcodebuild build -project Wavetile.xcodeproj -scheme Wavetile -destination 'platform=iOS Simulator,name=iPhone 18 Pro Max' -derivedDataPath build` (the action comes first so the command matches the no-prompt rule)
- Run (two separate commands; an `&&` chain keeps them in the sandbox, where they fail): `xcrun simctl install booted build/Build/Products/Debug-iphonesimulator/Wavetile.app`, then `xcrun simctl launch booted com.derrellwilliams.wavetile [flags]`
- Check the screen: `xcrun simctl io booted screenshot <path>.png`, then read the PNG.
- Tests: package scheme `WavetileKit-Package` (incl. a 50k-track perf suite); UI tests (incl. an accessibility audit) in `UITests/`, run from the `Wavetile` scheme. Claude can run both; use `-derivedDataPath <repo>/build -quiet 2>&1`, one plain command each (a pipe or `$(...)` falls back into the sandbox and fails):
  - Package: `cd <repo>/Packages/WavetileKit` as its own command (the scheme only exists there), then `xcodebuild test -scheme WavetileKit-Package -destination 'platform=iOS Simulator,name=iPhone 18 Pro Max' ...` (~30 s).
  - UI: `xcodebuild test -project <repo>/Wavetile.xcodeproj -scheme Wavetile -destination ... ...` takes ~5 min, past the 10-minute foreground limit if the machine is busy, so run it in the background.
  - `-quiet` hides results. Read them with `xcrun xcresulttool get test-results summary --path <repo>/build/Logs/Test/<newest>.xcresult` and check `runtimeWarnings` as well as failures (SwiftUI warnings such as "Accessing Environment outside of a View" show up only there). To find a warning's source: `xcrun simctl spawn booted log stream --backtrace --predicate 'eventMessage CONTAINS "<text>"'` in the background while launching the app, then `atos -o build/Build/Products/Debug-iphonesimulator/Wavetile.app/Wavetile.debug.dylib -arch arm64 -l 0x0 <offsets>`.
- iPhone Duo: `UITests/DuoTests.swift` screenshots every main screen (also runs on the iPhone 17e simulator, for a small screen; skipped on other iPhones). Shut the Pro Max down first (one simulator at a time). Tests can't fold the simulator: pick the pose with Device Hub's buttons; it persists. `simctl io` needs `--display=1` (outer) or `--display=3` (inner). The Duo simulator is signed in to Jellyfin's public demo server; the Pro Max to a real account, so nothing that follows a show or edits the library may run there. `RenderPreview` with `Display: Inner` checks inner layouts without folding (its bars stay on top).
- TestFlight (only when asked): the steps are in `.claude/skills/testflight/SKILL.md` (`/testflight`). Read it first; archive and export still ask for approval.
- Debug builds link with `-interposable` for hot reload (Inject); Release doesn't.

## Layout
| Path | What |
|---|---|
| `App/` | Thin app target |
| `Widgets/`, `Shared/` | Widget extension (Now Playing, Recently Played, download Live Activity); playback intents shared with the app |
| `site/` | Marketing site for wavetile.com (static, Vercel root directory `site`; see `site/README.md`) |
| `scripts/` | `testflight.sh`, `fetch-icons.sh` (adds Phosphor icons to the DesignSystem asset catalog), `design-system.py` (writes the gallery), `grid-lint.py` (finds literal sizes in views) |
| `docs/` | `design-system.html` (the generated design system gallery), `LAUNCH.md` (release status), `TODO.md` (all open work), `release-checklist.md`, `qa-evidence.md` (dated QA records), `troubleshooting.md` (playback), `app-review-notes.md`, `privacy-answers.md`, `search-optimization.md` (ASO, SEO, GEO; local only, not in Git), `archive/` (1.0 QA and old launch notes; history, not current) |
| `Packages/WavetileKit/Sources/JellyfinKit` | API client (jellyfin-sdk-swift), auth, Quick Connect, Keychain, Instant Mix |
| `Persistence` | GRDB library mirror; read queries in `Queries.swift`, `Genres.swift`, `Discovery.swift` |
| `Library` | Full library sync, record → UI mapping |
| `Playback` | `PlaybackQueue` + gapless `AudioPlayer` (AVQueuePlayer) |
| `Downloads` | Background downloads (MP3 256 kbps default, or Original) |
| `Podcasts` | Feeds, own GRDB db, directory search, chapters, transcripts, OPML, Jellyfin-synced subscriptions |
| `DesignSystem` | `Theme` tokens (Dark default, Light), `Glyph`, `Motion`, components |
| `WidgetShared` | Lightweight types for the widget extension (snapshots, command center, Live Activity attributes) |
| `PreviewSupport` | Preview fixtures |
| `Features` | Screens and view models, one folder per area. Tabs: Home, Music, Podcasts, Downloaded, Search; Settings is a side drawer |

## Rules files
- Design tokens, the layout grid, the generated gallery and how to change them: `.claude/rules/design-system.md` (loads when you touch `DesignSystem/` or `Features/`). Views read tokens via `@Environment(\.theme)`, set text with `.textStyle(_:)` and size covers with `.gridSpan(_:)`; no literal sizes, spacing, radii or hex colors in views (`scripts/grid-lint.py` checks `Features/`). The gallery is generated: run `scripts/design-system.py`, never hand-edit `docs/design-system.html`.
- Offline and server-unreachable behavior (what dims, what never dims): `.claude/rules/offline-design.md` (loads in `Features/`, `Downloads/`, `Persistence/`, `Playback/`). Never dim, disable or hide on a guess about the server.
- Networking and token safety, untrusted server data, and download relinking after Jellyfin re-IDs: `.claude/rules/server-data.md` (loads in `JellyfinKit/`, `Playback/`, `Downloads/`, `Persistence/`, `Podcasts/`, `Library/`).
- Home's shelves and the Podcasts tab, what they show and in what order: `.claude/rules/home-feed.md` (loads in `Features/Home/`, `Features/Podcasts/`).

## Conventions
- Icons: Phosphor Bold via `Glyph` only. Never SF Symbols.
- Type: Inter Regular and Geist Mono Regular only, regular weight for text (hierarchy is size, color and mono); the playback-speed control is the one Geist Mono Bold. Seven sizes in `Theme.Typography.scale`; use the theme tokens. Metadata (years, counts, durations, times, dates, sizes) is mono via `itemMetadata` or `typography.mono(_:)`; names under an item (artist, author, show) are Inter via `itemSubtitle` everywhere, including the Downloads grid (only its status lines are mono). Bar titles and tab labels are styled in `applyNavigationBarAppearance` (SwiftUI's per-bar appearances ignore the proxy, so the back-chevron controller in `Bars.swift` copies titles onto them). No red in the brand.
- Logo: the wave (`WaveMark`) is centered in Home's top bar (`BarWave`: ripples gently while playing, follows a pull to refresh via `RefreshPulse` and ripples briskly while it runs; taps to Now Playing, or to the top with nothing queued) and is the sign-in mark; Home has no on-screen title and its bar is just the profile button and the wave. Tabs are icon only, and Home's is the cube (`WavetileMark`, also `LoadingMark` and pull to refresh). `App/Assets.xcassets/LaunchSplash` is `SplashScreen`'s first frame, rendered from the same `Lockup` numbers; re-render it if they change.
- Match the surrounding code's comment style; screens observe GRDB via `store.observe(...)`.
- Bar buttons hide the bar's glass and draw their own (`TintedBar.drawsGlass`; the types are in `Main/Bars.swift`). Keep the system Back, drawn tinted; never hide it for a custom one (on iOS 27 that kills the swipe back inside UIKit, past any gesture delegate).
- Song/album/artist actions (favorite, add to playlist, Start Radio = Jellyfin Instant Mix replacing the queue) live in `Features/Library/LibraryActions.swift`.
- Swift 6: closures handed to MediaPlayer/AVFoundation must be built nonisolated.
- CarPlay (`Features/CarPlay`, `App/CarPlaySceneDelegate.swift`) uses the `com.apple.developer.carplay-audio` entitlement (set in `project.yml`, which writes `App/Wavetile.entitlements`). Device signing needs CarPlay Audio enabled on the App ID. Test with the CarPlay simulator (I/O → External Displays → CarPlay). Siri phrases live in `App/MusicIntents.swift`.
- Account data lifecycle: sign-out (`AppModel.signOut`) stops each store (`LibraryStore.shutdown()`, `PodcastsStore.shutdown()`: cancel and await running work, close the pool), and only then deletes databases and files; credentials are cleared last. New background work in a store must stop at its shutdown flag, and nothing may write to a database after sign-out. A stand-in database (`isTemporary`, used when the real one won't open) gets no download managers, because they delete finished files that have no row.
- Two windows can be open (iPhone Duo; multiple scenes stay on for CarPlay): work that must run once for the account goes in `SessionWork` (started by the first window, stopped in `signOut`, restarted if that fails), not in a view's `.task`. Navigation, search and Now Playing are per window; the player and stores are shared.
- Siri's spoken names refresh through `AppModel.onLibraryVocabularyChanged` (after a sync, sign-in and sign-out); widgets and download Live Activities are cleared and ended at sign-out.
- Debug launch flags (`DebugFlags` in `MainTabView.swift`, compiled out of Release; the doc comments list them all). Most useful: `-gridOverlay` (draws the layout grid), `-freshHome` (Home as a new listener sees it), `-showSignIn` (the sign-in screen without signing out), `-tab <name>`, `-openFirstAlbum [-autoplay]`, `-enablePodcasts`, `-followFeed <url>`.

## Releases and docs
Live on the App Store since 2026-11-12 ("Wavetile Music", id6826722664).
- `docs/LAUNCH.md` says what is live and in review, with one row per build and one device checklist per version. Read it when resuming release work; add rows, not paragraphs.
- `docs/TODO.md` is the only list of open work. Add new to-dos there, not in other docs or GitHub issues, and delete them when done.
- `docs/release-checklist.md` covers each release from before submitting to a week after.
- Dated test and review evidence goes in `docs/qa-evidence.md`.
- Text about a version (site, README) waits until Apple approves it: the site deploys from `main`.

## Git
Work lands on `main` (merge any branch into it) and `main` is pushed, when asked. Each approved version is tagged (`v1.0.4`) on the commit its build came from.
