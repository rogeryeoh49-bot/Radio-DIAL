import Foundation

enum VIRadioPlayedStation: Codable, Equatable {
    case radio(String)
    case onDemand(String)
}

enum VIRadioCategory: Int, CaseIterable, Identifiable {
    case vehicle, radio, onDemand

    var id: Self { self }

    var title: String {
        switch self {
        case .vehicle: "VEHICLE"
        case .radio: "RADIO"
        case .onDemand: "ON DEMAND"
        }
    }

    func neighbor(_ offset: Int) -> Self {
        let count = Self.allCases.count
        return Self.allCases[(rawValue + offset % count + count) % count]
    }
}

struct VIRadioCursor {
    private(set) var position = 0
    private(set) var placementID = 0
    private var recentTargets: [(slot: Int, time: TimeInterval)] = []

    var retainedSlots: ClosedRange<Int> {
        let slots = recentTargets.map(\.slot)
        return (min(position, slots.min() ?? position) - 4)...(max(position, slots.max() ?? position) + 4)
    }

    init(position: Int = 0) { self.position = position }

    func index(count: Int, offset: Int = 0) -> Int? {
        guard count > 0 else { return nil }
        return (((position + offset) % count) + count) % count
    }

    mutating func move(_ offset: Int, at time: TimeInterval? = nil) {
        if let time, offset != 0 {
            // Keep the previous target alive while the eased strip catches up.
            recentTargets.removeAll { time - $0.time > 0.45 }
            recentTargets.append((position, time))
        }
        position += offset
    }

    mutating func place(at target: Int, count: Int) {
        guard let offset = distance(to: target, count: count), offset != 0 else { return }
        position += offset
        recentTargets.removeAll()
        placementID += 1
    }

    func distance(to target: Int, count: Int) -> Int? {
        guard (0..<count).contains(target), let index = index(count: count) else { return nil }
        let distance = target - index
        if distance > count / 2 { return distance - count }
        if distance < -count / 2 { return distance + count }
        return distance
    }
}

struct VIRadioNavigation {
    var category = VIRadioCategory.radio {
        didSet { if category != .vehicle { firstVehicleArrowPending = false } }
    }
    private var cursors: [VIRadioCategory: VIRadioCursor] = [:]
    private var visitedOnDemand = false
    private var lastClosedCategory: VIRadioCategory?
    private var firstVehicleArrowPending = false

    subscript(category: VIRadioCategory) -> VIRadioCursor {
        get { cursors[category] ?? VIRadioCursor() }
        set { cursors[category] = newValue }
    }

    mutating func rememberCategoryOnClose() {
        lastClosedCategory = category
    }

    mutating func open(radioIndex: Int, onDemandIndex: Int? = nil, preserveOnDemandHighlight: Bool = false,
                       restoreCategory: Bool = true, openedByShortcut: Bool = false,
                       playingCategory: VIRadioCategory? = nil) {
        category = restoreCategory
            ? playingCategory ?? lastClosedCategory ?? (onDemandIndex == nil ? .radio : .onDemand)
            : .radio
        firstVehicleArrowPending = openedByShortcut && category == .vehicle
        visitedOnDemand = onDemandIndex != nil || (preserveOnDemandHighlight && visitedOnDemand)
        self[.radio] = VIRadioCursor(position: radioIndex)
        if let onDemandIndex {
            self[.onDemand] = VIRadioCursor(position: onDemandIndex)
        }
    }

    mutating func takeFirstVehicleArrow(keyCode: UInt16) -> Bool {
        guard firstVehicleArrowPending, (123...126).contains(keyCode) else { return false }
        firstVehicleArrowPending = false
        return true
    }

    mutating func enterOnDemand(activeIndex: Int?, playableIndices: [Int], stationCount: Int) {
        let current = self[.onDemand].index(count: stationCount)
        let target = activeIndex ?? (visitedOnDemand ? nil
            : playableIndices.filter { $0 != current }.randomElement() ?? playableIndices.randomElement())
        if let target {
            self[.onDemand].place(at: target, count: stationCount)
        }
        visitedOnDemand = true
        category = .onDemand
    }
}

struct VIRadioScrollNavigation {
    enum Step: Equatable {
        case category(Int)
        case station(Int)
    }

    private enum Axis { case horizontal, vertical }

    private var axis: Axis?
    private var accumulated = 0.0
    private var lastTime: Double?
    private var changedCategory = false

    mutating func step(horizontal: Double, vertical: Double, precise: Bool,
                       inGesture: Bool, at time: Double) -> Step? {
        guard horizontal != 0 || vertical != 0 else { return nil }

        if !inGesture, let lastTime, time - lastTime > 0.18 {
            self = Self()
        }
        lastTime = time
        let dominantAxis: Axis = abs(horizontal) > abs(vertical) ? .horizontal : .vertical
        if !inGesture, dominantAxis != axis { accumulated = 0 }
        let direction = inGesture ? axis ?? dominantAxis : dominantAxis
        axis = direction

        accumulated += direction == .horizontal ? horizontal : vertical
        let threshold = precise ? (direction == .vertical ? 20.0 : 35.0) : 1.0
        guard abs(accumulated) >= threshold else { return nil }
        let offset = accumulated > 0 ? -1 : 1
        accumulated = 0

        if direction == .horizontal { return .station(offset) }
        guard !inGesture || !changedCategory else { return nil }
        changedCategory = true
        return .category(offset)
    }
}

enum VehicleKeyAction: Equatable {
    case select(Int)
    case trigger

    init?(keyCode: UInt16) {
        switch keyCode {
        case 50, 123: self = .select(-1)
        case 48, 124: self = .select(1)
        case 1, 36, 49, 76: self = .trigger
        default: return nil
        }
    }
}
