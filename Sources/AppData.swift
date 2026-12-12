import Foundation

enum AppData {
    #if RADIO_DIAL_ISOLATED_TEST
    static let testDirectory = Bundle.main.bundleURL.deletingLastPathComponent()
        .appendingPathComponent("isolated-data", isDirectory: true)

    private static var testDefaultsFile: URL { testDirectory.appendingPathComponent("defaults.plist") }

    private static func testDefaults() -> [String: Any] {
        guard let data = try? Data(contentsOf: testDefaultsFile),
              let values = try? PropertyListSerialization.propertyList(from: data, format: nil)
        else { return [:] }
        return values as? [String: Any] ?? [:]
    }
    #endif

    static var temporaryDirectory: URL {
        #if RADIO_DIAL_ISOLATED_TEST
        let directory = testDirectory.appendingPathComponent("tmp", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
        #else
        return FileManager.default.temporaryDirectory
        #endif
    }

    static func string(forKey key: String) -> String? {
        #if RADIO_DIAL_ISOLATED_TEST
        testDefaults()[key] as? String
        #else
        UserDefaults.standard.string(forKey: key)
        #endif
    }

    static func data(forKey key: String) -> Data? {
        #if RADIO_DIAL_ISOLATED_TEST
        testDefaults()[key] as? Data
        #else
        UserDefaults.standard.data(forKey: key)
        #endif
    }

    static func set(_ value: Any, forKey key: String) {
        #if RADIO_DIAL_ISOLATED_TEST
        var values = testDefaults()
        values[key] = value
        guard let data = try? PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
        else { return }
        try? FileManager.default.createDirectory(at: testDirectory, withIntermediateDirectories: true)
        try? data.write(to: testDefaultsFile, options: .atomic)
        #else
        UserDefaults.standard.set(value, forKey: key)
        #endif
    }
}
