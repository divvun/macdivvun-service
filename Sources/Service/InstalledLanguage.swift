import Foundation

/// A language there is something installed to check it with.
struct InstalledLanguage: Hashable, Sendable {
    /// Its BCP 47 tag, in canonical form.
    let tag: String
    /// The names macOS may ask for it by. An installed bundle's Info.plist
    /// chooses one, and the service only hears of the language under that one.
    var names: Set<String>
    /// Comes before the old speller, which is for when this has no spelling.
    let bundle: ProofingBundle?
    var oldSpeller: OldSpellerBundle?

    static func all(in folders: [URL] = ServicesFolder.all) -> [InstalledLanguage] {
        let bundles = ProofingBundle.installed(in: folders)
        var languages: [String: InstalledLanguage] = [:]
        // Which language answers to a canonical tag.
        var owners: [String: String] = [:]
        for bundle in bundles {
            languages[bundle.tag] = InstalledLanguage(tag: bundle.tag, names: [bundle.name, bundle.tag], bundle: bundle)
            owners[bundle.tag] = bundle.tag
        }
        for bundle in bundles {
            for name in bundle.offeredNames where [nil, bundle.tag].contains(owners[canonicalTag(name)]) {
                languages[bundle.tag]?.names.insert(name)
                owners[canonicalTag(name)] = bundle.tag
            }
        }
        for old in OldSpellerBundle.installed(in: folders) {
            for name in old.languages {
                let tag = owners[canonicalTag(name)] ?? canonicalTag(name)
                owners[canonicalTag(name)] = tag
                var language = languages[tag] ?? InstalledLanguage(tag: tag, names: [], bundle: nil)
                language.names.insert(name)
                language.oldSpeller = language.oldSpeller ?? old
                languages[tag] = language
            }
        }
        return languages.values.sorted { $0.tag < $1.tag }
    }
}
