import Foundation
import Testing
@testable import JellyfinKit

struct PreferencesAPITests {
    /// What Jellyfin returns for a client's record: it adds Jellyfin Web's settings to every
    /// CustomPrefs, null when unset.
    @Test func nullCustomPrefsFromTheServerAreDropped() throws {
        let json = Data("""
            {"Id":"wavetile-podcasts","Client":"wavetile","SortOrder":"Ascending","CustomPrefs":{
              "chromecastVersion":"stable","skipForwardLength":"30000","dashboardTheme":null,"tvhome":null,
              "wavetile.played":"{}"}}
            """.utf8)
        let record = try LibraryClient.decodeDisplayPreferences(json)
        #expect(record.customPrefs == ["chromecastVersion": "stable", "skipForwardLength": "30000", "wavetile.played": "{}"])
        #expect(record.client == "wavetile")
        #expect(record.sortOrder == .ascending)
    }

    @Test func aRecordWithoutCustomPrefsStillDecodes() throws {
        let record = try LibraryClient.decodeDisplayPreferences(Data(#"{"Id":"x","Client":"wavetile"}"#.utf8))
        #expect(record.customPrefs == nil)
    }
}
