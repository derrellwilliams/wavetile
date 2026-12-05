import Foundation
import Get

/// A resolved audio stream. Auth travels in `headers` (not the URL) so the token never lands
/// in server/proxy access logs or crash reports that capture URLs.
public struct StreamRequest: Sendable {
    public let url: URL
    public let headers: [String: String]
    public let playSessionID: String
}

/// What became of a play reported after the fact.
public enum PlayReport: Sendable {
    case recorded
    /// The server no longer has the song (deleted, or re-added under a new ID): there's nothing
    /// to count the play against, now or later.
    case itemGone
    /// Didn't reach the server, or it couldn't answer: worth another try.
    case failed
}

public extension LibraryClient {
    /// Formats AVFoundation decodes natively. Jellyfin direct-plays these and transcodes the rest.
    static let directPlayContainers = ["mp3", "aac", "m4a|aac", "m4a|alac", "m4b|aac", "flac", "alac", "wav", "aiff"]

    /// Universal audio endpoint: the server picks direct play when the file is in
    /// `directPlayContainers` and under `maxBitrate` (and the server's own remote bitrate limit),
    /// otherwise transcodes to 320k MP3, or 320k AAC over HLS when `seekable`.
    /// `seekable` is for playback: a transcode over plain HTTP only runs a little ahead of the
    /// listener, so seeking past it restarted the song from 0:00 (seen over a VPN, where the server likely
    /// sees a remote client and transcodes everything). HLS segments seek anywhere; the
    /// `Authorization` header reaches the playlist and segment requests too. Downloads keep one
    /// progressive MP3 file.
    /// Nil while an HTTP server hasn't proved its identity on this network (see `ServerIdentity`).
    func streamRequest(trackID: String, maxBitrate: Int = 140_000_000, seekable: Bool = false) -> StreamRequest? {
        guard ServerIdentity.shared.allowsToken(to: session.serverURL) else { return nil }
        let playSessionID = UUID().uuidString
        let params = Paths.GetUniversalAudioStreamParameters(
            container: Self.directPlayContainers,
            deviceID: identity.deviceID,
            userID: session.userID,
            audioCodec: seekable ? "aac" : "mp3",
            maxStreamingBitrate: maxBitrate,
            audioBitRate: 320_000,
            transcodingContainer: seekable ? "ts" : "mp3",
            transcodingProtocol: seekable ? .hls : .http,
            // No redirects: for items with a remote path Jellyfin would answer 302 to another host,
            // and AVFoundation may carry the Authorization header (the token) along with it.
            // Without redirection the server streams the item itself.
            enableRedirection: false
        )
        guard var url = client.url(with: Paths.getUniversalAudioStream(itemID: trackID, parameters: params)) else { return nil }
        url.append(queryItems: [URLQueryItem(name: "PlaySessionId", value: playSessionID)])
        return StreamRequest(url: url, headers: ["Authorization": authorizationHeader], playSessionID: playSessionID)
    }

    /// `Authorization: MediaBrowser ...` header with this session's token.
    var authorizationHeader: String {
        func quote(_ value: String) -> String { "\"\(value.replacingOccurrences(of: "\"", with: ""))\"" }
        return "MediaBrowser Client=\(quote(identity.clientName)), Device=\(quote(identity.deviceName)), "
            + "DeviceId=\(quote(identity.deviceID)), Version=\(quote(identity.version)), Token=\(quote(token))"
    }

    // MARK: Session reporting (drives play counts, Recently Played, and the server dashboard)

    func reportStart(trackID: String, playSessionID: String, positionSeconds: Double, isPaused: Bool) async {
        let info = PlaybackStateInfo(
            canSeek: true,
            isPaused: isPaused,
            itemID: trackID,
            playMethod: .directPlay,
            playSessionID: playSessionID,
            positionTicks: Self.ticks(positionSeconds)
        )
        try? await client.send(Paths.reportPlaybackStart(info))
    }

    func reportProgress(trackID: String, playSessionID: String, positionSeconds: Double, isPaused: Bool) async {
        let info = PlaybackStateInfo(
            canSeek: true,
            isPaused: isPaused,
            itemID: trackID,
            playMethod: .directPlay,
            playSessionID: playSessionID,
            positionTicks: Self.ticks(positionSeconds)
        )
        try? await client.send(Paths.reportPlaybackProgress(info))
    }

    /// Returns false when the report didn't reach the server (offline), so the play can be
    /// recorded later with `markPlayed`.
    @discardableResult
    func reportStopped(trackID: String, playSessionID: String, positionSeconds: Double) async -> Bool {
        let info = PlaybackStopInfo(itemID: trackID, playSessionID: playSessionID, positionTicks: Self.ticks(positionSeconds))
        do {
            try await client.send(Paths.reportPlaybackStopped(info))
            return true
        } catch {
            return false
        }
    }

    /// Ends the server's transcode for a stream the player dropped before reporting it stopped
    /// (a preloaded next song, or streams dropped for a network change). An HLS transcode keeps
    /// running until its ping timeout (about a minute) otherwise; a stop report ends it too, but
    /// would count as a play attempt. Like every API call, it waits for the server's ID.
    func endTranscode(playSessionID: String) async {
        let request = Request<Void>(
            path: "/Videos/ActiveEncodings",
            method: .delete,
            query: [("deviceId", identity.deviceID), ("playSessionId", playSessionID)]
        )
        _ = try? await client.send(request)
    }

    /// Records a play that happened earlier (offline), at the time it happened. Jellyfin bumps the
    /// play count and last-played date, which drive Recently Played and Most Played.
    func markPlayed(trackID: String, at date: Date) async -> PlayReport {
        do {
            _ = try await client.send(Paths.markPlayedItem(itemID: trackID, userID: session.userID, datePlayed: date))
            return .recorded
        } catch is DecodingError {
            // The server took the play (2xx) and only its reply didn't parse. Sending it again
            // at every sync would count it again each time.
            return .recorded
        } catch APIError.unacceptableStatusCode(404) {
            return .itemGone
        } catch {
            return .failed
        }
    }

    private static func ticks(_ seconds: Double) -> Int {
        Int((seconds.isFinite ? max(0, seconds) : 0) * 10_000_000)
    }
}
