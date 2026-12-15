import Foundation
import GRDB
import Testing
@testable import Persistence

/// An update must open a database written by an older release. The library is a re-downloadable
/// cache, but downloads, pending plays and the schema itself still have to survive an upgrade.
struct LibraryMigrationTests {
    func tempPath() -> String {
        FileManager.default.temporaryDirectory.appending(path: "library-migration-\(UUID().uuidString).sqlite").path(percentEncoded: false)
    }

    /// A database as the first release left it (schema v1) with one artist, album and track.
    func makeV1Database(at path: String) throws {
        var config = Configuration()
        config.foreignKeysEnabled = true
        let pool = try DatabasePool(path: path, configuration: config)
        try LibraryDatabase.migrator.migrate(pool, upTo: "v1")
        try pool.write { db in
            try db.execute(sql: "INSERT INTO artist (id, name, sortName, generation) VALUES ('ar1', 'Radiohead', 'radiohead', 1)")
            try db.execute(sql: """
                INSERT INTO album (id, title, sortTitle, artistName, artistID, year, generation)
                VALUES ('a1', 'In Rainbows', 'in rainbows', 'Radiohead', 'ar1', 2007, 1)
                """)
            try db.execute(sql: """
                INSERT INTO track (id, title, sortTitle, albumID, albumTitle, artistName, albumArtistName, playCount, generation)
                VALUES ('t1', 'Nude', 'nude', 'a1', 'In Rainbows', 'Radiohead', 'Radiohead', 7, 1)
                """)
        }
    }

    @Test func upgradeFromV1KeepsContentAndFillsNewColumns() throws {
        let path = tempPath()
        try makeV1Database(at: path)

        let db = try LibraryDatabase(path: path)
        try db.pool.read { db in
            let track = try #require(try Row.fetchOne(db, sql: "SELECT * FROM track WHERE id = 't1'"))
            #expect(track["title"] as String == "Nude")
            #expect(track["playCount"] as Int == 7)
            #expect(track["normalizationGain"] as Double? == nil, "filled by the next sync")
            #expect(track["albumImageTag"] as String? == nil, "filled by the next sync")

            let album = try #require(try Row.fetchOne(db, sql: "SELECT * FROM album WHERE id = 'a1'"))
            #expect(album["isFavorite"] as Bool == false, "v3 default for existing rows")
            #expect(try Bool.fetchOne(db, sql: "SELECT isFavorite FROM artist WHERE id = 'ar1'") == false)

            for table in ["downloadCollection", "downloadMembership", "downloadedTrack", "collection", "collectionAlbum", "pendingPlay"] {
                #expect(try db.tableExists(table), "\(table) exists after upgrade")
            }
            let indexes = Set(try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'index'"))
            for index in ["track_lastPlayed", "track_playCount", "track_favorite", "album_favorite", "artist_favorite"] {
                #expect(indexes.contains(index), "\(index) exists after upgrade")
            }
            #expect(try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
            #expect(try String.fetchOne(db, sql: "PRAGMA integrity_check") == "ok")
        }
    }

    @Test func searchStillWorksAfterUpgrade() throws {
        let path = tempPath()
        try makeV1Database(at: path)
        let db = try LibraryDatabase(path: path)

        #expect(try db.search("nude").tracks.map(\.id) == ["t1"])
        try db.pool.write { db in
            try db.execute(sql: "UPDATE track SET title = 'Big Ideas' WHERE id = 't1'")
        }
        #expect(try db.search("nude").isEmpty, "FTS triggers survive the ALTER TABLE migrations")
        #expect(try db.search("big").tracks.count == 1)
    }

    /// 1.0.3's database (schema v9) with a synced library, a playlist, a collection and a download:
    /// 1.0.4 adds v10 (Appears On) and v11 (list dates) over it.
    @Test func upgradeFrom103KeepsLibraryListsAndDownloads() throws {
        let path = tempPath()
        var config = Configuration()
        config.foreignKeysEnabled = true
        let pool = try DatabasePool(path: path, configuration: config)
        try LibraryDatabase.migrator.migrate(pool, upTo: "v9-sync-started")
        try pool.write { db in
            try db.execute(sql: "INSERT INTO artist (id, name, sortName, generation) VALUES ('ar1', 'Radiohead', 'radiohead', 1)")
            try db.execute(sql: """
                INSERT INTO album (id, title, sortTitle, artistName, artistID, year, generation)
                VALUES ('a1', 'In Rainbows', 'in rainbows', 'Radiohead', 'ar1', 2007, 1)
                """)
            try db.execute(sql: """
                INSERT INTO track (id, title, sortTitle, albumID, albumTitle, artistName, albumArtistName, playCount, generation)
                VALUES ('t1', 'Nude', 'nude', 'a1', 'In Rainbows', 'Radiohead', 'Radiohead', 7, 1)
                """)
            try db.execute(sql: "INSERT INTO playlist (id, name, trackCount, durationMs, generation) VALUES ('p1', 'Road', 1, 255000, 1)")
            try db.execute(sql: "INSERT INTO playlistEntry (playlistID, position, trackID) VALUES ('p1', 0, 't1')")
            try db.execute(sql: "INSERT INTO collection (id, name, sortName, albumCount, generation) VALUES ('c1', 'Favorites 2007', 'favorites 2007', 1, 1)")
            try db.execute(sql: "INSERT INTO collectionAlbum (collectionID, albumID, position) VALUES ('c1', 'a1', 0)")
            try db.execute(sql: "INSERT INTO syncState (id, generation, lastCompleted) VALUES (1, 1, '2026-12-05 00:00:00.000')")
            try db.execute(sql: """
                INSERT INTO downloadCollection (id, kind, name, subtitle, addedAt)
                VALUES ('p1', 'playlist', 'Road', 'Playlist', '2026-12-05 00:00:00.000')
                """)
            try db.execute(sql: "INSERT INTO downloadMembership (collectionID, trackID) VALUES ('p1', 't1')")
        }

        let db = try LibraryDatabase(path: path)
        try db.pool.read { db throws in
            #expect(try Int.fetchOne(db, sql: "SELECT playCount FROM track WHERE id = 't1'") == 7)
            #expect(try String.fetchOne(db, sql: "SELECT name FROM playlist WHERE id = 'p1'") == "Road")
            #expect(try String.fetchOne(db, sql: "SELECT dateCreated FROM playlist WHERE id = 'p1'") == nil, "v11 column, filled by the next sync")
            #expect(try String.fetchOne(db, sql: "SELECT dateCreated FROM collection WHERE id = 'c1'") == nil)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM playlistEntry") == 1)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM collectionAlbum") == 1)
            #expect(try String.fetchOne(db, sql: "SELECT name FROM downloadCollection WHERE id = 'p1'") == "Road", "downloads survive")
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM downloadMembership") == 1)
            #expect(try db.tableExists("trackArtist"), "v10 table")
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM trackArtist") == 0, "filled by the next sync's track pass")
            // v10 and v11 make the library read as stale, so the next launch syncs, but it still
            // counts as synced once (no first-run empty state).
            let completed = try #require(try Date.fetchOne(db, sql: "SELECT lastCompleted FROM syncState WHERE id = 1"))
            #expect(completed == .distantPast)
            #expect(try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
            #expect(try String.fetchOne(db, sql: "PRAGMA integrity_check") == "ok")
        }
        #expect(try db.search("nude").tracks.map(\.id) == ["t1"], "search still works")
    }

    @Test func everyMigrationIsAppliedOnceAndReopeningIsANoOp() throws {
        let path = tempPath()
        try makeV1Database(at: path)
        _ = try LibraryDatabase(path: path)
        let reopened = try LibraryDatabase(path: path)

        let applied = try reopened.pool.read { try LibraryDatabase.migrator.appliedIdentifiers($0) }
        #expect(applied == Set(LibraryDatabase.migrator.migrations))
        #expect(applied.count == LibraryDatabase.migrator.migrations.count, "no migration is registered twice")
        #expect(try reopened.search("nude").tracks.count == 1, "data survives a reopen")
    }
}
