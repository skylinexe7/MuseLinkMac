import Foundation

enum L10n {
    static func text(_ key: String, chinese: Bool) -> String {
        let language = chinese ? "zh-Hans" : "en"
        guard let path = Bundle.main.path(forResource: language, ofType: "lproj"), let bundle = Bundle(path: path) else { return key }
        return bundle.localizedString(forKey: key, value: key, table: "Localizable")
    }
}
