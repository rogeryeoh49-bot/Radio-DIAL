import Foundation

// Keys are existing Radio Dial station IDs, not names inferred from the upload.
struct BilibiliPartCatalog {
    static let bvid = "BV1ecyez1Ex8"
    static let parts = [
        "afrobank-fm": 2, "back-country-radio": 3, "circoloco-records-radio": 4,
        "cocoteo-fm": 5, "dirty-south-classics": 6, "gloriana-blues-radio": 9,
        "the-sniper-of-la-perle": 10, "honey-fm": 11, "leonida-jazz-radio": 12,
        "la-ola": 13, "radio-on-u": 14, "stockyard-fm": 15, "symphony-fm": 16,
        "the-chamber-106-6": 17, "v-rock": 18, "vcrr": 19, "vice-city-fm": 20,
        "worldwide-fm": 21, "the-vault-radio": 22, "thrillbilly-mud-club-radio": 23,
        "the-wipe": 24, "wktt": 25
    ]

    struct Entry {
        let source: GTARadioSource
        let list: GTARadioTrackList
        let part: Int
        let duration: Int

        var playerURL: URL {
            URL(string: "https://player.bilibili.com/player.html?bvid=\(bvid)&p=\(part)&autoplay=1&muted=1")!
        }

        func accepts(player: URL?, duration seconds: Double) -> Bool {
            guard let player, player.scheme == "https", player.host == "player.bilibili.com", player.path == "/player.html",
                  let query = URLComponents(url: player, resolvingAgainstBaseURL: false)?.queryItems else { return false }
            // Reject redirects, adjacent parts and unrelated media (including short prerolls).
            return query.filter { $0.name == "bvid" }.map(\.value) == [bvid]
                && query.filter { $0.name == "p" }.map(\.value) == [String(part)]
                && abs(seconds - Double(duration)) <= 2
        }
    }

    private struct Archive: Decodable {
        struct Station: Decodable {
            let station_id, bvid, video_url: String
            let part, duration_seconds: Int
            let items: [Item]
        }
        struct Item: Decodable {
            let kind: String
            let start_seconds, end_seconds: Int
            let song_title, artist_name, program_title, episode_label: String?
        }
        let stations: [Station]
    }

    static let bundled: Self? = {
        guard let url = Bundle.main.url(forResource: "gtavi_radio_bilibili_metadata", withExtension: "json",
                                        subdirectory: "Bilibili") else { return nil }
        return try? Self(url: url)
    }()

    let entries: [String: Entry]

    init(url: URL) throws {
        let archive = try JSONDecoder().decode(Archive.self, from: Data(contentsOf: url))
        var entries = [String: Entry]()
        for station in archive.stations {
            let id = station.station_id == "radio-la-ola" ? "la-ola" : station.station_id
            let part = station.part
            guard Self.parts[id] == part, entries[id] == nil, station.bvid == Self.bvid,
                  station.video_url == "https://www.bilibili.com/video/\(Self.bvid)/?p=\(part)",
                  let url = URL(string: station.video_url) else { throw CocoaError(.fileReadCorruptFile) }
            var tracks = [GTARadioTrack]()
            var next = 0
            for item in station.items {
                guard item.start_seconds == next, item.end_seconds > next else { throw CocoaError(.fileReadCorruptFile) }
                let title: String
                let artist: String
                switch (item.kind, item.song_title, item.artist_name) {
                case ("song", let song?, let performer?):
                    title = song
                    artist = performer
                case ("talk_segment", nil, nil):
                    guard let label = item.program_title ?? item.episode_label else { throw CocoaError(.fileReadCorruptFile) }
                    title = label
                    artist = ""
                default: throw CocoaError(.fileReadCorruptFile)
                }
                tracks.append(GTARadioTrack(part: part, start: next, end: item.end_seconds, title: title, artist: artist))
                next = item.end_seconds
            }
            guard next == station.duration_seconds, next > 0 else { throw CocoaError(.fileReadCorruptFile) }
            let source = GTARadioSource(type: .bilibili, url: url, trackList: "\(Self.bvid).p\(part)")
            entries[id] = Entry(source: source, list: GTARadioTrackList(partTracks: tracks), part: part, duration: next)
        }
        guard entries.count == Self.parts.count else { throw CocoaError(.fileReadCorruptFile) }
        self.entries = entries
    }
}
