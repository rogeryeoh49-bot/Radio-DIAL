import Foundation
import Observation

@Observable
final class InterfaceLanguage {
    static let preferenceKey = "RadioDialInterfaceLanguage"
    static let shared = InterfaceLanguage()

    var selection = AppData.string(forKey: preferenceKey) ?? "" {
        didSet { AppData.set(selection, forKey: Self.preferenceKey) }
    }

    static var isChinese: Bool {
        let selected = shared.selection
        let language = selected.isEmpty ? Locale.preferredLanguages.first ?? "en" : selected
        return Locale.Language(identifier: language).maximalIdentifier.hasPrefix("zh-Hans")
    }

    private static let translations: [String: String] = {
        guard let url = Bundle.main.url(forResource: "Interface", withExtension: "strings", subdirectory: nil, localization: "zh-Hans"),
              let data = try? Data(contentsOf: url),
              let table = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String] else {
            return [:]
        }
        return table
    }()

    static func text(_ english: String) -> String {
        guard isChinese else { return english }
        return translations[english] ?? english
    }
}

func uiText(_ english: String) -> String {
    InterfaceLanguage.text(english)
}

func localizedVIKeyHints(_ hints: String) -> String {
    let actions = ["CATEGORY", "PREVIOUS", "NEXT", "ACTIVATE", "PLAY / PAUSE", "PLAY", "CLOSE"]
    return actions.reduce(hints) { localized, action in
        let key = "VI hint: " + action
        let translation = uiText(key)
        return translation == key ? localized : localized.replacingOccurrences(of: "  " + action, with: "  " + translation)
    }
}

func localizedPlaybackStatus(_ status: String) -> String {
    guard InterfaceLanguage.isChinese else { return status }
    let templates = [
        (prefix: "Playing ", suffix: "", format: "Playing %@"),
        (prefix: "Connecting to ", suffix: "…", format: "Connecting to %@…"),
        (prefix: "Reconnecting to ", suffix: "…", format: "Reconnecting to %@…"),
        (prefix: "Stream interrupted. Reconnecting in ", suffix: "s…", format: "Stream interrupted. Reconnecting in %@s…")
    ]
    for template in templates where status.hasPrefix(template.prefix) && status.hasSuffix(template.suffix) {
        let station = status.dropFirst(template.prefix.count).dropLast(template.suffix.count)
        return String(format: uiText(template.format), uiText(String(station)))
    }
    return uiText(status)
}

extension Source {
    var interfaceTitle: String {
        isSelfRadio ? uiText(title) : title
    }
}

private let chineseCountryLocale = Locale(identifier: "zh-Hans")
private let englishCountryLocale = Locale(identifier: "en")
private let countryCodeByName: [String: String] = {
    var codes = [
        "uk": "GB", "usa": "US", "united states of america": "US",
        "republic of korea": "KR", "korea, republic of": "KR",
        "russian federation": "RU", "viet nam": "VN", "czech republic": "CZ",
        "iran, islamic republic of": "IR", "bolivia, plurinational state of": "BO",
        "taiwan, province of china": "TW", "moldova, republic of": "MD"
    ]
    for region in Locale.Region.isoRegions {
        let code = region.identifier
        codes[code.lowercased()] = code
        if let name = englishCountryLocale.localizedString(forRegionCode: code) {
            codes[name.lowercased()] = code
        }
    }
    return codes
}()

func interfaceCountryName(_ name: String, code: String? = nil, directory: [Catalog.Country] = []) -> String {
    guard InterfaceLanguage.isChinese else { return name }
    let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let region = code ?? countryCodeByName[key] ?? directory.first {
        $0.name.replacingOccurrences(of: "_", with: " ").lowercased() == key
    }?.id
    guard let region, !region.isEmpty else { return name }
    let commonNames = ["GB": "英国", "US": "美国", "KR": "韩国", "KP": "朝鲜", "CZ": "捷克"]
    return commonNames[region] ?? chineseCountryLocale.localizedString(forRegionCode: region) ?? name
}

func interfaceCountryOrder(_ lhs: Catalog.Country, _ rhs: Catalog.Country) -> Bool {
    guard InterfaceLanguage.isChinese else {
        return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
    }
    let left = interfaceCountryName(lhs.name, code: lhs.id)
    let right = interfaceCountryName(rhs.name, code: rhs.id)
    let comparison = left.compare(right, options: .caseInsensitive, locale: Locale(identifier: "zh-Hans-u-co-pinyin"))
    return comparison == .orderedSame ? lhs.id < rhs.id : comparison == .orderedAscending
}
