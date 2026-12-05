import AVFoundation
import Foundation
import Testing
@testable import Playback

/// Downloaded MP3s are Jellyfin transcodes that ffmpeg wrote as it streamed, so their Xing header
/// still says 0 frames and 0 bytes (`Fixtures/piped-transcode.mp3` is a 10 s tone with the same
/// header). AVFoundation trusted it, timed the song at 0 s, and every scrub went back to 0:00.
@MainActor
struct DownloadedFileSeekTests {
    let url = Bundle.module.url(forResource: "piped-transcode", withExtension: "mp3", subdirectory: "Fixtures")!

    @Test func fixtureHasTheBrokenHeader() throws {
        let data = try Data(contentsOf: url)
        let xing = try #require(data.range(of: Data("Xing".utf8))).lowerBound
        // Flags, then the frame and byte counts: both still 0.
        #expect(data[(xing + 8) ..< (xing + 16)].allSatisfy { $0 == 0 })
    }

    @Test func localAssetReadsTheRealDuration() async throws {
        let duration = try await AudioPlayer.localAsset(url).load(.duration).seconds
        #expect(abs(duration - 10) < 0.5)
    }

    @Test func scrubbingADownloadHolds() async throws {
        let asset = AudioPlayer.localAsset(url)
        _ = try await asset.load(.duration)
        let item = AVPlayerItem(asset: asset)
        let player = AVPlayer(playerItem: item)
        player.volume = 0
        player.play()
        defer { player.pause() }
        for _ in 0 ..< 50 where item.status != .readyToPlay {
            try await Task.sleep(for: .milliseconds(100))
        }
        try #require(item.status == .readyToPlay)
        let finished = await player.seek(to: CMTime(seconds: 7, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        #expect(finished)
        #expect(player.currentTime().seconds >= 6.5)
    }
}
