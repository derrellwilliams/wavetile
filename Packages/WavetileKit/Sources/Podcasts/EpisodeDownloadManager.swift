import Downloads
import Foundation
import os

/// Downloads episodes with a background `URLSession`, like music downloads, but straight from
/// the podcast's host.
///
/// Security: requests carry no Jellyfin headers or cookies. Files live in a per-account folder
/// that's protected until first unlock and excluded from backups (they can be re-downloaded).
public final class EpisodeDownloadManager: NSObject, Sendable {
    public let directory: URL
    private let database: PodcastDatabase
    private let identifier: String
    private let state = OSAllocatedUnfairLock(initialState: MutableState())
    private let log = Logger(subsystem: "com.derrellwilliams.wavetile", category: "podcast-downloads")

    private struct MutableState {
        var session: URLSession?
        var lastProgressWrite: [String: Double] = [:]
    }

    /// The most one episode download may write. Real episodes (even long audiobook-style feeds)
    /// are far smaller; a host that keeps sending would otherwise fill the phone.
    static let maxBytes: Int64 = 2 * 1024 * 1024 * 1024

    static func exceedsLimit(written: Int64) -> Bool { written > maxBytes }

    public static func sessionIdentifier(serverID: String, userID: String) -> String {
        "com.derrellwilliams.wavetile.podcasts.\(serverID).\(userID)"
    }

    public init(serverID: String, userID: String, database: PodcastDatabase) throws {
        self.database = database
        self.identifier = Self.sessionIdentifier(serverID: serverID, userID: userID)
        self.directory = try Self.makeDirectory(serverID: serverID, userID: userID)
        super.init()
        _ = session  // Reconnect to transfers started in a previous launch.
    }

    private var session: URLSession {
        state.withLock { state in
            if let session = state.session { return session }
            let config = URLSessionConfiguration.background(withIdentifier: identifier)
            config.sessionSendsLaunchEvents = true
            config.isDiscretionary = false
            config.httpCookieAcceptPolicy = .never
            config.httpShouldSetCookies = false
            config.urlCredentialStorage = nil
            config.httpMaximumConnectionsPerHost = 2
            let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
            state.session = session
            return session
        }
    }

    // MARK: - Public API

    public func download(_ episode: EpisodeRecord, automatic: Bool, allowCellular: Bool) async throws {
        guard try await database.requestDownload(episodeID: episode.id, automatic: automatic) else { return }
        enqueue(episodeID: episode.id, url: episode.audioURL, allowCellular: allowCellular)
    }

    public func remove(episodeID: String) async throws {
        for task in await session.allTasks where task.taskDescription == episodeID { task.cancel() }
        if let name = try await database.removeDownload(episodeID: episodeID) { deleteFiles([name]) }
    }

    public func removeAll() async throws {
        for task in await session.allTasks { task.cancel() }
        deleteFiles(try await database.removeAllDownloads())
    }

    public func resumePending(allowCellular: Bool) async {
        await requeueMissingFiles()
        let running = Set(await session.allTasks.compactMap(\.taskDescription))
        // Sign-out cancels this before it closes the database and deletes the account's files.
        guard !Task.isCancelled else { return }
        for item in (try? database.pendingDownloads()) ?? [] where !running.contains(item.id) {
            enqueue(episodeID: item.id, url: item.episode.audioURL, allowCellular: allowCellular)
        }
    }

    /// A download marked done whose file is gone would show as downloaded and not play: queue it again.
    private func requeueMissingFiles() async {
        guard FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)),
              let finished = try? database.finishedDownloads() else { return }
        let missing = finished.filter { record in
            guard let name = record.fileName else { return true }
            return !FileManager.default.fileExists(atPath: directory.appending(path: name).path(percentEncoded: false))
        }
        guard !missing.isEmpty else { return }
        log.error("\(missing.count, privacy: .public) finished episode downloads lost their file; queueing them again")
        try? await database.requeueDownloads(episodeIDs: missing.map(\.episodeID))
    }

    public func localFile(episodeID: String) -> URL? {
        guard let name = database.downloadedFileName(episodeID: episodeID) else { return nil }
        let url = directory.appending(path: name)
        return FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) ? url : nil
    }

    public func deleteFiles(_ names: [String]) {
        for name in names {
            try? FileManager.default.removeItem(at: directory.appending(path: name))
        }
    }

    /// Deletes this account's podcast downloads folder (sign out, remove all podcast data).
    public func deleteEverything() {
        session.invalidateAndCancel()
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: - Internals

    private func enqueue(episodeID: String, url: URL, allowCellular: Bool) {
        // Background transfers obey App Transport Security, so try HTTPS for http:// enclosures.
        guard let secure = PodcastNetwork.secure(url) else {
            markFailed(episodeID, FeedError.insecure.localizedDescription)
            return
        }
        var request = URLRequest(url: secure)
        request.allowsCellularAccess = allowCellular
        let task = session.downloadTask(with: request)
        task.taskDescription = episodeID
        task.resume()
    }

    private static func makeDirectory(serverID: String, userID: String) throws -> URL {
        let safe = { (id: String) in id.filter { $0.isLetter || $0.isNumber || $0 == "-" } }
        var url = try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "PodcastDownloads/\(safe(serverID))-\(safe(userID))", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: url, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        )
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return url
    }

    /// AVFoundation picks a decoder from the file extension.
    static func fileExtension(for response: URLResponse?) -> String {
        switch response?.mimeType?.lowercased() {
        case "audio/mp4", "audio/x-m4a", "audio/m4a", "audio/aac", "audio/aacp": "m4a"
        case "audio/ogg", "audio/opus": "ogg"
        case "audio/wav", "audio/x-wav": "wav"
        default:
            switch response?.url?.pathExtension.lowercased() {
            case "m4a", "mp4", "aac", "m4b": "m4a"
            default: "mp3"
            }
        }
    }

    private func markFailed(_ episodeID: String, _ message: String) {
        Task {
            try? await database.updateDownload(episodeID: episodeID) {
                $0.state = .failed
                $0.error = message
            }
        }
    }
}

// MARK: - URLSessionDownloadDelegate

extension EpisodeDownloadManager: URLSessionDownloadDelegate {
    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData _: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let episodeID = downloadTask.taskDescription else { return }
        // The host's stated size counts too: refuse at once rather than after gigabytes.
        if Self.exceedsLimit(written: max(totalBytesWritten, totalBytesExpectedToWrite)) {
            downloadTask.cancel()
            markFailed(episodeID, "This episode is too large to download.")
            return
        }
        let progress = totalBytesExpectedToWrite > 0 ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite) : 0.05
        let shouldWrite = state.withLock { state in
            let last = state.lastProgressWrite[episodeID] ?? -1
            guard progress - last >= 0.05 else { return false }
            state.lastProgressWrite[episodeID] = progress
            return true
        }
        guard shouldWrite else { return }
        Task {
            try? await database.updateDownload(episodeID: episodeID) {
                $0.state = .downloading
                $0.progress = progress
            }
        }
    }

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let episodeID = downloadTask.taskDescription else { return }
        if let http = downloadTask.response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
            markFailed(episodeID, "The podcast's server returned \(http.statusCode)")
            return
        }
        // A dead link often answers 200 with a web page: don't keep that as an episode.
        let received = (try? location.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        guard DownloadManager.looksLikeAudio(downloadTask.response, bytes: received) else {
            markFailed(episodeID, "The podcast's server didn't send audio")
            return
        }
        // The temp file is deleted when this method returns, so move it synchronously.
        let name = "\(episodeID).\(Self.fileExtension(for: downloadTask.response))"
        let destination = directory.appending(path: name)
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
            try (destination as NSURL).setResourceValue(FileProtectionType.completeUntilFirstUserAuthentication, forKey: .fileProtectionKey)
            let bytes = (try? destination.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
            state.withLock { _ = $0.lastProgressWrite.removeValue(forKey: episodeID) }
            Task { [directory] in
                let wanted = (try? await database.updateDownload(episodeID: episodeID) {
                    $0.state = .done
                    $0.fileName = name
                    $0.bytes = bytes
                    $0.progress = 1
                    $0.error = nil
                }) ?? true
                // Removed while it finished: don't leave the file behind.
                if !wanted { try? FileManager.default.removeItem(at: directory.appending(path: name)) }
            }
        } catch {
            markFailed(episodeID, error.localizedDescription)
        }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let error, let episodeID = task.taskDescription else { return }
        if (error as? URLError)?.code == .cancelled { return }
        log.error("Episode download failed for \(episodeID, privacy: .public): \(error.localizedDescription, privacy: .public)")
        markFailed(episodeID, error.localizedDescription)
    }

    public func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let completion = BackgroundSessionEvents.finished(identifier)
        DispatchQueue.main.async { completion?() }
    }
}
