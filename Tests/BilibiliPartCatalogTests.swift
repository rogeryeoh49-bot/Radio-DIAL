import Foundation

@MainActor
private final class Adapter: GTARadioPlaybackAdapter {
    var active: GTARadioSource?
    var position: Double?
    func start(_ source: GTARadioSource, at position: Double?, acquireAudioFocus: @MainActor () -> Void) async throws {
        active = source
        self.position = position
    }
    func pause() {}
    func stop() { active = nil; position = nil }
}

@main
@MainActor
struct BilibiliPartCatalogTests {
    static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let url = root.appendingPathComponent("Bilibili/gtavi_radio_bilibili_metadata.json")
        let entries = try BilibiliPartCatalog(url: url).entries
        let directory = root.appendingPathComponent("GTARadio")
        let stations = try GTARadioCatalog(directory: directory).stations
        precondition(entries.count == 22 && stations.count == 25)
        precondition(Set(stations.map(\.id)).subtracting(entries.keys) == ["flash-fm", "emotion-98-3", "kaleidoscope-fm"])
        precondition(entries["la-ola"]?.part == 13)
        precondition(Set(entries.values.compactMap { $0.source.trackList }).count == 22)
        let raw = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        let parts = raw["stations"] as! [[String: Any]]
        var songs = 0, talks = 0
        let youtube = Adapter(), bili = Adapter()
        let manager = GTARadioPlaybackManager(adapters: [.youtube: youtube, .bilibili: bili])
        for station in stations {
            let yt = station.sources.first!
            precondition(yt.type == .youtube)
            let ytList = try GTARadioTrackList(url: directory.appendingPathComponent(yt.trackList! + ".json"))
            precondition(ytList.tracks.allSatisfy { $0.bilibiliPart == nil && $0.end == nil })
            guard let entry = entries[station.id] else { continue }
            let part = entry.part
            let source = entry.source
            precondition(source.url.absoluteString == "https://www.bilibili.com/video/BV1ecyez1Ex8/?p=\(part)")
            precondition(entry.playerURL.absoluteString == "https://player.bilibili.com/player.html?bvid=BV1ecyez1Ex8&p=\(part)&autoplay=1&muted=1")
            let duration = Double(entry.duration)
            precondition(entry.accepts(player: entry.playerURL, duration: duration))
            precondition(!entry.accepts(player: nil, duration: duration))
            precondition(!entry.accepts(player: entry.playerURL, duration: duration + 10))
            for other in entries.values where other.part != part {
                precondition(!entry.accepts(player: other.playerURL, duration: duration))
            }
            let list = entry.list
            let rows = parts.first { $0["part"] as? Int == part }!["items"] as! [[String: Any]]
            precondition(rows.count == list.tracks.count)
            precondition(list.track(at: .nan) == nil && list.track(at: -1) == nil && list.track(at: duration) == nil)
            for (row, track) in zip(rows, list.tracks) {
                let start = row["start_seconds"] as! Int, end = row["end_seconds"] as! Int
                precondition(track.start == start && track.end == end && track.bilibiliPart == part)
                precondition(list.track(at: Double(start)) == track)
                precondition(list.track(at: Double(end).nextDown) == track && list.track(at: Double(end)) != track)
                if part == 24 || part == 25 {
                    precondition(row["kind"] as? String == "talk_segment" && row["song_title"] is NSNull && row["artist_name"] is NSNull)
                    precondition(track.title == row["program_title"] as? String && track.artist.isEmpty)
                    precondition(track.appleMusicURL == nil && track.appleMusicSearchURL == nil)
                    talks += 1
                } else {
                    precondition(track.title == row["song_title"] as? String && track.artist == row["artist_name"] as? String)
                    songs += 1
                }
            }
            let time = Double(list.tracks.last!.start)
            manager.requestPlayback(for: station, at: time, selectedSource: source) {}
            await Task.yield()
            precondition(bili.active?.url == source.url && bili.position == time && youtube.active == nil)
            manager.requestPlayback(for: station) {}
            await Task.yield()
            precondition(bili.active == nil && bili.position == nil && youtube.active?.url == yt.url && youtube.position == nil)
            manager.stop()
        }
        func check(_ part: Int, _ title: String, _ artist: String) {
            let list = entries.values.first { $0.part == part }!.list
            precondition(list.tracks.contains { $0.title == title && $0.artist == artist })
        }
        precondition(entries["afrobank-fm"]?.list.track(at: 0)?.title == "Accuse")
        check(2, "Accuse", "ALASKA")
        check(2, "Do I (Remix)", "PHYNO & BURNA BOY")
        check(11, "Lady", "D'ANGELO")
        check(19, "FE!N", "TRAVIS SCOTT FT. PLAYBOI CARTI")
        precondition(songs == 692 && talks == 46)
        print("22 parts, 692 songs, 46 talk segments, interval boundaries and source isolation passed")
    }
}
