import Foundation

/// A speller that an installer from before the proofing bundles left: any
/// `.bundle` in a Services folder that holds a `.zhfst` or `.bhfst` archive and
/// whose Info.plist offers macOS its languages in MacDivvun's name.
///
/// macOS goes on offering such a language, so MacDivvun goes on checking it,
/// until the language has a proofing bundle.
struct OldSpellerBundle: Hashable, Sendable {
    /// The languages, as the Info.plist has them.
    let languages: [String]
    let url: URL
    private let revision: FileRevision

    static func installed(in folders: [URL] = ServicesFolder.all) -> [OldSpellerBundle] {
        folders.flatMap(ServicesFolder.bundles).compactMap(OldSpellerBundle.init)
    }

    private init?(bundle: URL) {
        let archive = ServicesFolder.resources(of: bundle)
            .first { $0.pathExtension == "zhfst" || $0.pathExtension == "bhfst" }
        languages = ServicesFolder.languagesOffered(by: bundle)
        guard !languages.isEmpty, let archive = archive, let revision = try? FileRevision(of: archive) else { return nil }
        url = archive
        self.revision = revision
    }
}
