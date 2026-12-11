import Foundation
import GRDB

/// Library-wide counts for Home's welcome card.
public struct LibraryStats: Hashable, Sendable {
    public var albums: Int
    public var artists: Int
    public var tracks: Int
}

// MARK: - Home discovery shelves (no play history needed)

public extension LibraryDatabase {
    func libraryStats() throws -> LibraryStats {
        try pool.read { db in
            try LibraryStats(
                albums: AlbumRecord.fetchCount(db),
                artists: ArtistRecord.inLibrary().fetchCount(db),
                tracks: TrackRecord.fetchCount(db)
            )
        }
    }

    /// Random albums tagged with any spelling of `genre`.
    func randomAlbums(genre: String, limit: Int = 16) throws -> [AlbumRecord] {
        let key = GenreTag.keySQL("albumGenre.genre")
        return try pool.read { db in
            try AlbumRecord.fetchAll(db, sql: """
                SELECT album.* FROM album
                WHERE album.id IN (SELECT albumID FROM albumGenre WHERE \(key) = \(GenreTag.keySQL("?")))
                ORDER BY random() LIMIT ?
                """, arguments: [genre, limit])
        }
    }

    /// Albums the listener used to love and hasn't played in a while: favorited, or 3+ plays,
    /// with nothing played since `before`. The longest-unplayed first, so the caller can shuffle
    /// a pick that leans toward the most forgotten.
    func rediscoverAlbums(before: Date, minPlays: Int = 3, limit: Int = 40) throws -> [AlbumRecord] {
        try pool.read { db in
            try AlbumRecord.fetchAll(db, sql: """
                SELECT album.* FROM album
                JOIN (SELECT albumID, SUM(playCount) AS plays, MAX(lastPlayed) AS played FROM track
                      WHERE albumID IS NOT NULL GROUP BY albumID) t ON t.albumID = album.id
                WHERE t.played IS NOT NULL AND t.played < ? AND (album.isFavorite OR t.plays >= ?)
                ORDER BY t.played LIMIT ?
                """, arguments: [before, minPlays, limit])
        }
    }

    /// The genres with the most albums, largest first, spellings merged as in `genres()`.
    func topGenres(limit: Int) throws -> [GenreSummary] {
        let key = GenreTag.keySQL("genre")
        return try pool.read { db in
            try GenreSummary.fetchAll(db, sql: """
                WITH spelling AS (
                    SELECT \(key) AS k, genre, COUNT(*) AS n FROM albumGenre GROUP BY genre
                ), ranked AS (
                    SELECT k, genre, ROW_NUMBER() OVER (
                        PARTITION BY k ORDER BY unicode(genre) BETWEEN 65 AND 90 DESC, n DESC, genre
                    ) AS r FROM spelling
                ), counts AS (
                    SELECT \(key) AS k, COUNT(DISTINCT albumID) AS albumCount FROM albumGenre GROUP BY k
                )
                SELECT ranked.genre AS genre, counts.albumCount AS albumCount
                FROM ranked JOIN counts USING (k)
                WHERE r = 1
                ORDER BY albumCount DESC LIMIT ?
                """, arguments: [limit])
        }
    }

    /// Random artists with three or more albums for the spotlights, ones with a photo first.
    /// Each lists its own albums, then the ones it appears on.
    /// Fewer (or none) when the library doesn't have enough.
    func spotlightArtists(limit: Int) throws -> [(artist: ArtistRecord, albums: [AlbumRecord])] {
        try pool.read { db in
            let artists = try ArtistRecord.fetchAll(db, sql: """
                SELECT artist.* FROM artist
                JOIN (SELECT artistID, COUNT(*) AS n FROM album WHERE artistID IS NOT NULL GROUP BY artistID) a
                  ON a.artistID = artist.id
                WHERE a.n >= 3
                ORDER BY artist.imageTag IS NOT NULL DESC, random()
                LIMIT ?
                """, arguments: [limit])
            return try artists.map { artist in
                let albums = try AlbumRecord.filter(Column("artistID") == artist.id)
                    .order(Column("year").desc, Column("sortTitle"))
                    .fetchAll(db)
                // Their own albums, then up to ten they appear on, so a prolific guest's shelf
                // stays a shelf.
                return (artist, albums + (try Self.appearsOnAlbums(artistID: artist.id, limit: 10, in: db)))
            }
        }
    }
}
