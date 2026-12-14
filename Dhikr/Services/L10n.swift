import Foundation

// OWNER: H3. Runtime language switch: reads <lang>.lproj/<table>.strings from the app bundle.
enum L10n {
    /// Set by AppEnvironment whenever settings.language changes.
    nonisolated(unsafe) static var language: AppLanguage = .ar
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: [String: String]] = [:]

    static func t(_ key: String, _ table: String = "Common", _ args: CVarArg...) -> String {
        let lang = language
        let fallback: AppLanguage = lang == .ar ? .en : .ar
        let format = lookup(key, table: table, lang: lang) ?? lookup(key, table: table, lang: fallback) ?? key
        guard !args.isEmpty else { return format }
        let locale = Locale(identifier: "\(lang.rawValue)-u-nu-latn")
        return String(format: format, locale: locale, arguments: args)
    }

    private static func lookup(_ key: String, table: String, lang: AppLanguage) -> String? {
        let cacheKey = "\(lang.rawValue)/\(table)"
        lock.lock()
        defer { lock.unlock() }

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
