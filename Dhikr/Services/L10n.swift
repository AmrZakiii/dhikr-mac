import Foundation

// OWNER: H3. Runtime language switch: reads <lang>.lproj/<table>.strings from the app bundle.
enum L10n {
    /// Set by AppEnvironment whenever settings.language changes.
    nonisolated(unsafe) static var language: AppLanguage = .ar
    nonisolated(unsafe) private static var cache: [String: [String: String]] = [:]

    static func t(_ key: String, _ table: String = "Common", _ args: CVarArg...) -> String {
        let format = lookup(key, table: table, lang: language) ?? lookup(key, table: table, lang: language == .ar ? .en : .ar) ?? key
        return args.isEmpty ? format : String(format: format, locale: Locale(identifier: language.rawValue), arguments: args)
    }

    private static func lookup(_ key: String, table: String, lang: AppLanguage) -> String? {
        let cacheKey = "\(lang.rawValue)/\(table)"
        if cache[cacheKey] == nil {
            if let url = Bundle.main.url(forResource: table, withExtension: "strings", subdirectory: nil, localization: lang.rawValue)
                ?? Bundle.main.url(forResource: table, withExtension: "strings", subdirectory: "\(lang.rawValue).lproj"),
               let dict = NSDictionary(contentsOf: url) as? [String: String] {
                cache[cacheKey] = dict
            } else {
                cache[cacheKey] = [:]
            }
        }
        return cache[cacheKey]?[key]
    }
}
