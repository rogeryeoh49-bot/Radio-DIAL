import Foundation

struct GTARadioStation: Identifiable, Codable {
    let id: String
    private let originalName: String
    private var nameZH: String?
    var name: String { Self.usesChinese ? nameZH ?? originalName : originalName }

    static var usesChinese: Bool { InterfaceLanguage.isChinese }

    private enum CodingKeys: String, CodingKey {
        case id, originalName = "name", nameZH, logoFilename, description, sources
    }

    init(id: String, name: String, logoFilename: String?, description: String?, sources: [GTARadioSource]) {
        self.id = id
        originalName = name
        self.logoFilename = logoFilename
        self.description = description
        self.sources = sources
    }
    let logoFilename: String?
    let description: String?
    let sources: [GTARadioSource]
}

struct GTARadioSource: Codable {
    enum Kind: String, Codable {
        case youtube, bilibili, directStream, localAudio
    }

    let type: Kind
    let url: URL
    var trackList: String? = nil
    var requiresAgeVerification: Bool? = nil
}

struct GTARadioTrack: Decodable, Equatable {
    let start: Int
    private let originalTitle: String
    private let originalArtist: String
    let titleZH: String?
    let artistZH: String?
    private(set) var bilibiliPart: Int?
    private(set) var end: Int?

    init(part: Int, start: Int, end: Int, title: String, artist: String) {
        self.start = start
        self.end = end
        bilibiliPart = part
        originalTitle = title
        originalArtist = artist
        titleZH = nil
        artistZH = nil
    }

    private var isTalkSegment: Bool { bilibiliPart != nil && originalArtist.isEmpty }

    var title: String { GTARadioStation.usesChinese ? titleZH ?? originalTitle : originalTitle }
    var artist: String { GTARadioStation.usesChinese ? artistZH ?? originalArtist : originalArtist }

    private enum CodingKeys: String, CodingKey {
        case start, originalTitle = "title", originalArtist = "artist", titleZH, artistZH
    }

    var appleMusicURL: URL? {
        guard !isTalkSegment else { return nil }
        return Catalog.verifiedOnDemandMatch(title: title, artist: artist)?.appleMusicURL
            ?? GTARadioMusicLinks.links[GTARadioMusicLinks.Key(title: title, artist: artist)]
    }

    var appleMusicSearchURL: URL? {
        guard !isTalkSegment, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        var url = URLComponents()
        url.scheme = "https"
        url.host = "music.apple.com"
        url.path = "/search"
        url.queryItems = [URLQueryItem(name: "term", value: "\(artist) \(title)")]
        return url.url
    }

    var displayTrack: Self? {
        if artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           title.trimmingCharacters(in: .whitespacesAndNewlines)
            .range(of: #"(?i)^track\s+[0-9]+$"#, options: .regularExpression) != nil {
            return nil
        }
        return self
    }
}

private enum GTARadioMusicLinks {
    struct Key: Hashable {
        let title: String
        let artist: String
    }

    private struct Entry: Decodable {
        let title: String
        let artist: String
        let url: URL
    }

    static let links: [Key: URL] = {
        guard let resource = Bundle.main.url(forResource: "apple-music-links", withExtension: "json",
                                             subdirectory: "GTARadio"),
              let data = try? Data(contentsOf: resource),
              let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [:] }
        return entries.reduce(into: [:]) { links, entry in
            guard entry.url.scheme == "https", entry.url.host == "music.apple.com",
                  entry.url.path.contains("/song/") || entry.url.path.contains("/album/") else { return }
            links[Key(title: entry.title, artist: entry.artist)] = entry.url
        }
    }()
}

struct GTARadioTrackList {
    let tracks: [GTARadioTrack]

    init(partTracks: [GTARadioTrack]) { tracks = partTracks }

    init(url: URL) throws {
        tracks = try JSONDecoder().decode([GTARadioTrack].self, from: Data(contentsOf: url))
        guard let first = tracks.first, first.start >= 0,
              zip(tracks, tracks.dropFirst()).allSatisfy({ $0.start < $1.start }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
    }

    func program(at time: TimeInterval) -> GTARadioTrack? {
        guard time.isFinite, time >= 0 else { return nil }
        guard let program = tracks.last(where: { Double($0.start) <= time }) else { return nil }
        if let end = program.end, time >= Double(end) { return nil }
        return program
    }

    func track(at time: TimeInterval) -> GTARadioTrack? {
        program(at: time)?.displayTrack
    }
}

struct GTARadioCatalog {
    let stations: [GTARadioStation]
    private let directory: URL

    static let bundled: Self? = {
        guard let url = Bundle.main.url(forResource: "stations", withExtension: "json", subdirectory: "GTARadio") else {
            return nil
        }
        return try? Self(directory: url.deletingLastPathComponent())
    }()

    init(directory: URL) throws {
        self.directory = directory
        stations = try JSONDecoder().decode([GTARadioStation].self,
            from: Data(contentsOf: directory.appendingPathComponent("stations.json")))
    }

    func logoURL(for station: GTARadioStation) -> URL? {
        guard let name = station.logoFilename, !name.isEmpty, name != ".", name != "..",
              !name.contains("/") else { return nil }
        let url = directory.appendingPathComponent("Logos", isDirectory: true).appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}
