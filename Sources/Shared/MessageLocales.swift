import Foundation

/// The tags to ask a bundle for messages in, most wanted first.
///
/// macOS gives the user's languages with their regions, such as `nb-NO`, and
/// bundles mostly have messages for `nb`, which the runtime takes for another
/// language. So each language is followed by its shorter forms.
func messageLocales(for languages: [String] = Locale.preferredLanguages) -> [String] {
    var seen = Set<String>()
    return languages.flatMap { language -> [String] in
        let parts = language.split(separator: "-")
        return parts.indices.reversed().map { parts[...$0].joined(separator: "-") }
    }.filter { seen.insert($0).inserted }
}
