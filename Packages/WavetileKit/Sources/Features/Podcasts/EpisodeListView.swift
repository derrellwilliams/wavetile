import DesignSystem
import Podcasts
import SwiftUI

/// Latest, Saved, Downloaded and Recently Played episodes.
struct EpisodeListView: View {
    @Environment(\.theme) private var theme
    @Environment(PodcastsStore.self) private var podcasts
    let list: EpisodeList
    @State private var items: [EpisodeItem] = []
    @State private var didLoad = false

    var body: some View {
        ScrollView {
            if list == .downloaded {
                PodcastDownloadsList(items: items)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(items) { item in
                        EpisodeRow(item: item)
                    }
                }
                .padding(.horizontal, theme.spacing.screenInset)
            }
        }
        .overlay {
            if didLoad && items.isEmpty { emptyState }
        }
        .environment(\.episodePlaySource, list == .latest ? .latest : nil)
        .themedBackground()
        .navigationTitle(list.title)
        .listBar()
        .markRefreshable { if list == .latest { await podcasts.refreshAll() } }
        .task {
            let observation = switch list {
            case .latest: podcasts.database.latestEpisodes(limit: 200)
            case .saved: podcasts.database.saved()
            case .downloaded: podcasts.database.downloads()
            case .history: podcasts.database.history()
            }
            do {
                for try await value in podcasts.observe(observation) {
                    withAnimation(didLoad ? theme.motion.smooth : nil) { items = value }
                    didLoad = true
                }
            } catch { Log.observationFailed(error) }
        }
    }

    @ViewBuilder private var emptyState: some View {
        switch list {
        case .latest: EmptyState("No New Episodes", message: "New episodes from shows you follow appear here.")
        case .saved: EmptyState("No Saved Episodes", message: "Save episodes to find them here later.")
        case .downloaded: EmptyState("No Downloads", message: "Download episodes to listen offline.")
        case .history: EmptyState("Nothing Played Yet", message: "Episodes you listen to appear here.")
        }
    }
}

/// Downloaded episodes, most recently downloaded first: one flat list of the same rows as
/// Latest (art, date and show, title, play pill), as Apple Podcasts and Spotify list them.
/// Removal is in each row's menu. Shared by the Podcasts tab's Downloaded list and the
/// Downloaded tab's Podcasts filter.
struct PodcastDownloadsList: View {
    @Environment(\.theme) private var theme
    let items: [EpisodeItem]

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(items) { item in
                EpisodeRow(item: item)
            }
        }
        .padding(.horizontal, theme.spacing.screenInset)
        // With the first row's own top padding, one module under the filter or bar.
        .padding(.top, theme.spacing.sm)
        .padding(.bottom, theme.grid.tailSpace)
    }
}

/// Paste a feed link (RSS URL, or a `feed://` / `podcast://` link) to follow any show,
/// including private feeds that aren't in Apple's directory.
struct AddFeedSheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(PodcastsStore.self) private var podcasts
    @Environment(\.pushPodcastRoute) private var push
    @State private var text = ""
    @State private var isWorking = false
    @State private var errorMessage: String?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: theme.grid.lines(1)) {
                Text("Paste the show's RSS feed link. Private feeds (Patreon, Supercast and others) work too and stay on this device.")
                    .textStyle(.itemSubtitle)
                    .foregroundStyle(theme.palette.textSecondary)
                TextField("https://example.com/feed.xml", text: $text)
                    .textContentType(.URL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focused)
                    .padding(theme.spacing.md)
                    .background(theme.palette.surface, in: .rect(cornerRadius: theme.radius.field))
                    .onSubmit(add)
                if let errorMessage {
                    Label(errorMessage, glyph: .warning)
                        .textStyle(.caption)
                        .foregroundStyle(theme.palette.textSecondary)
                }
                PrimaryButton("Follow", isWorking: isWorking, action: add)
                    .disabled(feedURL == nil || isWorking)
                Spacer()
            }
            .padding(theme.spacing.screenInset)
            .themedBackground()
            .navigationTitle("Add by Link")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                TintedSheetButton("Cancel", glyph: .close, placement: .cancellationAction) { dismiss() }
            }
            // No automatic clipboard read: it would trigger the system paste prompt.
            .onAppear { focused = true }
            // Brand bar titles and the tinted Back (SwiftUI's own bar appearances ignore the proxy).
            .tintedSystemBack()
        }
        .presentationDetents([.medium])
        .presentationBackground(theme.palette.background)
    }

    private var feedURL: URL? {
        URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap(PodcastNetwork.secure)
    }

    private func add() {
        guard let url = feedURL, !isWorking else { return }
        isWorking = true
        errorMessage = nil
        Task {
            do {
                let show = try await podcasts.follow(feedURL: url)
                dismiss()
                push(.show(ShowRoute(show)))
            } catch {
                errorMessage = error.localizedDescription
            }
            isWorking = false
        }
    }
}

/// Shown the first time podcasts are turned on: where shows come from, privacy, and how to start.
struct PodcastsIntroSheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(PodcastsStore.self) private var podcasts
    var onFindShows: () -> Void
    var onImport: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Podcasts, Next to Your Music")
                .textStyle(.largeTitle)
                .tracking(theme.typography.displayTracking)
                .foregroundStyle(theme.palette.textPrimary)
                .padding(.top, theme.grid.sectionSpace)
                .padding(.bottom, theme.grid.sectionSpace)
            // Rows set apart by space alone, icons in their own column.
            VStack(alignment: .leading, spacing: 0) {
                point(.search, "Find any show", "Search, browse the charts or paste a feed link.")
                point(.address, "Straight from the source", "Episodes download from each publisher, who can see your IP address.")
                point(.server, "Synced with Jellyfin", "Shows and progress follow you. Server admins can see what you follow.")
            }
            Spacer(minLength: theme.grid.sectionSpace)
            VStack(spacing: theme.spacing.sm) {
                PrimaryButton("Find Shows") {
                    finish()
                    onFindShows()
                }
                Button("Import from Another App") {
                    finish()
                    onImport()
                }
                .textStyle(.body)
                .foregroundStyle(theme.palette.accent)
                .frame(maxWidth: .infinity, minHeight: theme.grid.minTapTarget)
                Button("Not Now") { finish() }
                    .textStyle(.body)
                    .foregroundStyle(theme.palette.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: theme.grid.minTapTarget)
            }
        }
        .padding(.horizontal, theme.spacing.screenInset)
        .padding(.bottom, theme.spacing.lg)
        .background(theme.palette.background.ignoresSafeArea())
        .interactiveDismissDisabled()
    }

    private func finish() {
        podcasts.hasSeenIntro = true
        dismiss()
    }

    private func point(_ glyph: Glyph, _ title: String, _ message: String) -> some View {
        HStack(alignment: .top, spacing: 0) {
            glyph.image
                .foregroundStyle(theme.palette.accent)
                .frame(width: theme.spacing.lg * 2, alignment: .leading)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: theme.spacing.xs) {
                Text(title)
                    .textStyle(.body)
                    .foregroundStyle(theme.palette.textPrimary)
                Text(message)
                    .textStyle(.itemTitle)
                    .foregroundStyle(theme.palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, theme.spacing.lg)
        .accessibilityElement(children: .combine)
    }
}
