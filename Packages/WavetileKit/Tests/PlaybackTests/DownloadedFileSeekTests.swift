import AVFoundation
import Testing
@testable import Playback

/// Downloaded MP3s are Jellyfin transcodes that ffmpeg wrote as it streamed, so their Xing header
/// still says 0 frames and 0 bytes (`Fixtures/piped-transcode.mp3` is a 10 s tone made the same
/// way). Trusting that header made the song 0 s long, and every scrub went back to 0:00.
@MainActor
struct DownloadedFileSeekTests {
    let url = Bundle.module.url(forResource: "piped-transcode", withExtension: "mp3", subdirectory: "Fixtures")!

    @Test func fixtureHasTheBrokenHeader() async throws {
        // Without reading the file, AVFoundation believes the header: this is the bug.
        let duration = try await AVURLAsset(url: url).load(.duration).seconds
        #expect(!(duration > 9))
    }

    @Test func localAssetReadsTheRealDuration() async throws {
        let duration = try await AudioPlayer.localAsset(url).load(.duration).seconds
        #expect(abs(duration - 10) < 0.5)
    }

    @Test func scrubbingADownloadHolds() async throws {
        let player = AVPlayer(playerItem: AVPlayerItem(asset: AudioPlayer.localAsset(url)))
        player.volume = 0
        player.play()
        defer { player.pause() }
        try await Task.sleep(for: .seconds(0.5))
        await player.seek(to: CMTime(seconds: 7, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        try await Task.sleep(for: .seconds(0.5))
        #expect(player.currentTime().seconds >= 6.5)
    }
}
