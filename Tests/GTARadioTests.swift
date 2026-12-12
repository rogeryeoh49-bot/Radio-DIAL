import Foundation

@MainActor
private final class TestAdapter: GTARadioPlaybackAdapter {
    private(set) var started: GTARadioSource.Kind?
    private(set) var startPosition: Double?
    private(set) var pauseCount = 0
    private(set) var stopCount = 0

    func start(_ source: GTARadioSource, at position: Double?, acquireAudioFocus: @MainActor () -> Void) async throws {
        acquireAudioFocus()
        started = source.type
        startPosition = position
    }

    func pause() { pauseCount += 1 }
    func stop() { stopCount += 1 }
}

@main
@MainActor
struct Test {
    static func main() async throws {
        testNavigation()
        testShortcutVehicleArrow()
        testVehicleKeys()
        testOnDemandHighlight()
        testScrollNavigation()
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let catalog = try GTARadioCatalog(directory: directory)
        precondition(catalog.stations.count == 25)
        precondition(Set(catalog.stations.map(\.id)).count == catalog.stations.count)
        precondition(catalog.stations.allSatisfy { $0.logoFilename != nil })
        precondition(Set(catalog.stations.compactMap(\.logoFilename)).count == catalog.stations.count)
        precondition(catalog.stations.allSatisfy { !$0.name.isEmpty })
        let viceCity = catalog.stations.first { $0.id == "vice-city-fm" }
        precondition(viceCity?.sources.count == 1 && viceCity?.sources.first?.type == .youtube)
        precondition(viceCity?.sources.first?.url.absoluteString == "https://www.youtube.com/watch?v=ZF_ae0Nyb5A")
        var videoURLs = Set<URL>()
        for station in catalog.stations {
            guard station.sources.count == 1, let source = station.sources.first,
                  source.type == .youtube, let name = source.trackList else {
                preconditionFailure("Missing YouTube source for \(station.name)")
            }
            precondition(videoURLs.insert(source.url).inserted)
            _ = try GTARadioTrackList(url: directory.appendingPathComponent(name + ".json"))
        }
        let radioOnU = try GTARadioTrackList(url: directory.appendingPathComponent("radio-on-u-tracks.json"))
        let vcrr = try GTARadioTrackList(url: directory.appendingPathComponent("vcrr-tracks.json"))
        precondition(vcrr.track(at: 967.999)?.title == "Off My Chest")
        precondition(vcrr.track(at: 1212)?.title == "T-Shirt")
        precondition(vcrr.track(at: 1248)?.title == "Count Up")
        precondition(radioOnU.track(at: 11.999)?.title == "Radio On-U")
        precondition(radioOnU.tracks.count == 17)
        precondition(radioOnU.track(at: 160)?.title == "Silly Games")
        precondition(radioOnU.track(at: 12)?.title == "Ragnampaiza Version")
        let worldwide = try GTARadioTrackList(url: directory.appendingPathComponent("worldwide-fm-tracks.json"))
        precondition(worldwide.track(at: 4474)?.title == "The First Time")
        precondition(worldwide.track(at: 4618)?.title == "Star Chasers")
        let kaleidoscope = try GTARadioTrackList(url: directory.appendingPathComponent("kaleidoscope-fm-tracks.json"))
        precondition(kaleidoscope.track(at: 2923)?.title == (GTARadioStation.usesChinese ? "敢爱敢做" : "Gan Ai Gan Zuo"))
        precondition(catalog.stations.first { $0.id == "thrillbilly-mud-club-radio" }?.name ==
                     (GTARadioStation.usesChinese ? "嗨土泥地俱乐部" : "Thrillbilly Mud Club Radio"))
        precondition(catalog.stations.contains { $0.name == "WorldWide FM" })
        precondition(catalog.stations.contains { $0.name == "The Chamber 106.6" })
        guard let trackListName = viceCity?.sources.first?.trackList else {
            preconditionFailure("Missing Vice City FM track list")
        }
        let trackList = try GTARadioTrackList(url: directory.appendingPathComponent(trackListName + ".json"))
        precondition(trackList.tracks.count == 72)
        precondition(trackList.track(at: 0)?.artist == "Howard Jones")
        precondition(trackList.track(at: 215.999)?.title == "Things Can Only Get Better")
        precondition(trackList.track(at: 216)?.title == "Head Over Heels")
        precondition(trackList.track(at: 2297)?.artist == "Gloria Estefan & Miami Sound Machine")
        precondition(trackList.track(at: 21373)?.title == "Money For Nothing")
        precondition(trackList.track(at: 22136)?.artist == "Fox the Fox")
        precondition(trackList.track(at: .nan) == nil)


        if CommandLine.arguments.contains("--with-logos") {
            for station in catalog.stations where station.logoFilename != nil {
                guard let logo = catalog.logoURL(for: station) else {
                    preconditionFailure("Missing bundled logo for \(station.name)")
                }
                precondition(logo.deletingLastPathComponent().lastPathComponent == "Logos")
                let image = try await Catalog.artworkThumbnail(from: logo, maxPixels: 512)
                precondition(image != nil, "Unreadable bundled logo for \(station.name)")
            }
        } else {
            precondition(catalog.stations.allSatisfy { catalog.logoURL(for: $0) == nil })
        }

        let unavailable = GTARadioStation(id: "unavailable", name: "Unavailable", logoFilename: nil,
            description: nil, sources: [])
        try await testPlayback(unavailable)
        print("VI Radio category wrapping, separate cursors, catalog, logo variants and playback coordination passed")
    }

    private static func testVehicleKeys() {
        for key: UInt16 in [50, 123] { precondition(VehicleKeyAction(keyCode: key) == .select(-1)) }
        for key: UInt16 in [48, 124] { precondition(VehicleKeyAction(keyCode: key) == .select(1)) }
        for key: UInt16 in [1, 36, 49, 76] { precondition(VehicleKeyAction(keyCode: key) == .trigger) }
        for key: UInt16 in [13, 53, 125, 126] { precondition(VehicleKeyAction(keyCode: key) == nil) }

        var cursor = VIRadioCursor()
        cursor.move(-1)
        precondition(cursor.index(count: 5) == 4)
        cursor.move(1)
        precondition(cursor.index(count: 5) == 0)
        precondition((-2...2).compactMap { cursor.index(count: 5, offset: $0) } == [3, 4, 0, 1, 2])
    }

    private static func testShortcutVehicleArrow() {
        var navigation = VIRadioNavigation()
        navigation.category = .vehicle
        navigation.rememberCategoryOnClose()
        for arrow: UInt16 in [123, 124, 125, 126] {
            navigation.open(radioIndex: 0, openedByShortcut: true)
            precondition(navigation.category == .vehicle)
            precondition(!navigation.takeFirstVehicleArrow(keyCode: 48))
            precondition(navigation.takeFirstVehicleArrow(keyCode: arrow))
            precondition(!navigation.takeFirstVehicleArrow(keyCode: arrow))
        }
        navigation.open(radioIndex: 4, onDemandIndex: 7, openedByShortcut: true, playingCategory: .onDemand)
        precondition(navigation.category == .onDemand)
        precondition(navigation[.onDemand].index(count: 25) == 7)
        navigation.open(radioIndex: 0, onDemandIndex: 7, openedByShortcut: true, playingCategory: .radio)
        precondition(navigation.category == .radio)
        precondition(navigation[.radio].index(count: 25) == 0)
        navigation.open(radioIndex: 0, openedByShortcut: true)
        precondition(navigation.category == .vehicle)
        navigation.open(radioIndex: 0)
        precondition(!navigation.takeFirstVehicleArrow(keyCode: 123))
        navigation.open(radioIndex: 0, openedByShortcut: true)
        navigation.category = .radio
        navigation.category = .vehicle
        precondition(!navigation.takeFirstVehicleArrow(keyCode: 123))
        navigation.category = .onDemand
        navigation.rememberCategoryOnClose()
        navigation.open(radioIndex: 0, openedByShortcut: true)
        precondition(navigation.category == .onDemand)
        precondition(!navigation.takeFirstVehicleArrow(keyCode: 123))
    }

    private static func testNavigation() {
        var navigation = VIRadioNavigation()
        navigation.open(radioIndex: 17)
        precondition(navigation.category == .radio)
        precondition(VIRadioCategory.vehicle.neighbor(-1) == .onDemand)
        precondition(VIRadioCategory.vehicle.neighbor(1) == .radio)
        precondition(VIRadioCategory.radio.neighbor(1) == .onDemand)
        precondition(VIRadioCategory.onDemand.neighbor(1) == .vehicle)

        navigation.category = .onDemand
        navigation[.onDemand].move(-1)
        precondition(navigation[.onDemand].index(count: 23) == 22)
        precondition(navigation[.onDemand].distance(to: 0, count: 23) == 1)
        precondition(navigation[.onDemand].index(count: 23, offset: 1) == 0)
        navigation.category = .radio
        precondition(navigation[.radio].index(count: 40) == 17)
        precondition(navigation[.vehicle].index(count: 0) == nil)
        precondition(navigation[.vehicle].distance(to: 0, count: 0) == nil)

        var burst = VIRadioCursor(position: 22)
        for step in 0..<12 { burst.move(1, at: Double(step) * 0.025) }
        precondition(burst.retainedSlots == 18...38)
        burst.move(-2, at: 0.31)
        precondition(burst.retainedSlots == 18...38)
        precondition(burst.index(count: 25) == 7)
        burst.move(1, at: 0.8)
        precondition(burst.retainedSlots == 28...37)
        navigation[.onDemand] = burst
        navigation.enterOnDemand(activeIndex: 8, playableIndices: [], stationCount: 25)
        precondition(navigation[.onDemand].position == 33)
        precondition(navigation[.onDemand].placementID == 0)
        navigation.enterOnDemand(activeIndex: 9, playableIndices: [], stationCount: 25)
        precondition(navigation[.onDemand].position == 34)
        precondition(navigation[.onDemand].placementID == 1)
        precondition(navigation[.onDemand].retainedSlots == 30...38)
        navigation[.onDemand] = VIRadioCursor(position: -1)

        navigation.open(radioIndex: 3)
        precondition(navigation.category == .radio)
        precondition(navigation[.radio].index(count: 40) == 3)
        precondition(navigation[.onDemand].index(count: 23) == 22)

        navigation.open(radioIndex: 3, onDemandIndex: 20)
        precondition(navigation.category == .onDemand)
        precondition(navigation[.onDemand].index(count: 23) == 20)
        precondition(navigation[.radio].index(count: 40) == 3)

        for category in VIRadioCategory.allCases {
            navigation.category = category
            navigation.rememberCategoryOnClose()
            navigation.open(radioIndex: 11, onDemandIndex: 5)
            precondition(navigation.category == category)
            navigation.open(radioIndex: 11)
            precondition(navigation.category == category)
            navigation.open(radioIndex: 0, restoreCategory: false)
            precondition(navigation.category == .radio)
            navigation.open(radioIndex: 11)
            precondition(navigation.category == category)
        }
    }

    private static func testScrollNavigation() {
        var scroll = VIRadioScrollNavigation()
        precondition(scroll.step(horizontal: 0, vertical: 1, precise: false, inGesture: false, at: 0) == .category(-1))
        precondition(scroll.step(horizontal: 0, vertical: -1, precise: false, inGesture: false, at: 0.1) == .category(1))
        precondition(scroll.step(horizontal: -1, vertical: 0, precise: false, inGesture: false, at: 0.2) == .station(1))

        scroll = VIRadioScrollNavigation()
        precondition(scroll.step(horizontal: 2, vertical: -14, precise: true, inGesture: true, at: 1) == nil)
        precondition(scroll.step(horizontal: -32, vertical: -6, precise: true, inGesture: true, at: 1.1) == .category(1))
        precondition(scroll.step(horizontal: 0, vertical: -70, precise: true, inGesture: true, at: 1.2) == nil)

        scroll = VIRadioScrollNavigation()
        precondition(scroll.step(horizontal: 37, vertical: 9, precise: true, inGesture: true, at: 2) == .station(-1))
        precondition(scroll.step(horizontal: 38, vertical: 2, precise: true, inGesture: true, at: 2.1) == .station(-1))
    }

    private static func testOnDemandHighlight() {
        var navigation = VIRadioNavigation()
        navigation.open(radioIndex: 0)
        navigation.enterOnDemand(activeIndex: nil, playableIndices: [2], stationCount: 5)
        precondition(navigation[.onDemand].index(count: 5) == 2)
        let placementID = navigation[.onDemand].placementID
        precondition(placementID == 1)
        navigation[.onDemand].move(1, at: 1)
        precondition(navigation[.onDemand].placementID == placementID)
        navigation.category = .radio
        navigation.enterOnDemand(activeIndex: nil, playableIndices: [0], stationCount: 5)
        precondition(navigation[.onDemand].index(count: 5) == 3)

        navigation.open(radioIndex: 0, preserveOnDemandHighlight: true)
        precondition(navigation.category == .radio)
        navigation.enterOnDemand(activeIndex: nil, playableIndices: [1], stationCount: 5)
        precondition(navigation[.onDemand].index(count: 5) == 3)

        navigation.open(radioIndex: 0)
        navigation.enterOnDemand(activeIndex: nil, playableIndices: [1], stationCount: 5)
        precondition(navigation[.onDemand].index(count: 5) == 1)

        navigation.open(radioIndex: 0, onDemandIndex: 4)
        navigation.category = .radio
        navigation.enterOnDemand(activeIndex: nil, playableIndices: [1], stationCount: 5)
        precondition(navigation[.onDemand].index(count: 5) == 4)
    }

    private static func testPlayback(_ station: GTARadioStation) async throws {
        let manager = GTARadioPlaybackManager()
        manager.requestPlayback(for: station) { preconditionFailure("Unavailable sources cannot interrupt live radio") }
        precondition(manager.state == .idle && manager.failure?.stationID == station.id)

        let configured = GTARadioStation(id: station.id, name: station.name, logoFilename: nil,
            description: nil, sources: [.init(type: .youtube, url: URL(string: "https://example.invalid/playlist")!)])
        manager.requestPlayback(for: configured) { preconditionFailure("Missing adapters cannot take audio focus") }
        precondition(manager.state == .idle && manager.failure?.message.contains("supported") == true)

        let adapter = TestAdapter()
        let supported = GTARadioPlaybackManager(adapters: [.youtube: adapter])
        var audioFocusRequests = 0
        supported.requestPlayback(for: configured, at: 193) { audioFocusRequests += 1 }
        precondition(supported.state == .starting(stationID: station.id) && supported.wantsToPlay)
        for _ in 0..<100 where supported.state != .playing(stationID: station.id) {
            try await Task.sleep(for: .milliseconds(1))
        }
        precondition(audioFocusRequests == 1 && adapter.started == .youtube && adapter.startPosition == 193)
        precondition(supported.state == .playing(stationID: station.id))
        supported.requestPlayback(for: station) { preconditionFailure("Unavailable sources cannot take audio focus") }
        precondition(supported.state == .playing(stationID: station.id))
        supported.reportPlayback(false)
        precondition(supported.state == .paused(stationID: station.id))
        supported.reportPlayback(true)
        precondition(supported.state == .playing(stationID: station.id))
        supported.pause()
        precondition(supported.state == .paused(stationID: station.id) && adapter.pauseCount == 1)
        supported.stop()
        precondition(supported.state == .idle && supported.failure == nil && adapter.stopCount == 1)

        supported.requestPlayback(for: configured) { audioFocusRequests += 1 }
        supported.stop()
        await Task.yield()
        precondition(supported.state == .idle && audioFocusRequests == 1)

        supported.requestPlayback(for: configured) {}
        supported.pause()
        precondition(supported.state == .starting(stationID: station.id) && !supported.wantsToPlay)
        precondition(adapter.pauseCount == 2)
        for _ in 0..<100 where supported.state == .starting(stationID: station.id) {
            try await Task.sleep(for: .milliseconds(1))
        }
        precondition(supported.state == .paused(stationID: station.id) && !supported.wantsToPlay)
        supported.requestResume()
        precondition(supported.wantsToPlay)
        supported.stop()
    }
}
