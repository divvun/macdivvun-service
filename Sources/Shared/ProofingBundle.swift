import DivvunRuntime
import Foundation
import OSLog

/// The folders macOS keeps services in, and where languages are installed.
enum ServicesFolder {
    /// In the order they are read. A language in both is taken from the first,
    /// the user's own. The installers use the second.
    static let all = [
        URL(fileURLWithPath: "\(NSHomeDirectory())/Library/Services", isDirectory: true),
        URL(fileURLWithPath: "/Library/Services", isDirectory: true),
    ]

    static let log = Logger(subsystem: "no.divvun.MacDivvun", category: "installed")

    /// The `.bundle` folders lying directly in `folder`, by name.
    static func bundles(in folder: URL) -> [URL] {
        contents(of: folder).filter { $0.pathExtension == "bundle" }
    }

    /// The files in a bundle's `Contents/Resources`, by name.
    static func resources(of bundle: URL) -> [URL] {
        contents(of: bundle.appendingPathComponent("Contents/Resources", isDirectory: true))
    }

    /// The languages a bundle's Info.plist offers macOS in MacDivvun's name, as
    /// it spells them. macOS asks for those, spelled the same, and no others.
    static func languagesOffered(by bundle: URL) -> [String] {
        guard let data = try? Data(contentsOf: bundle.appendingPathComponent("Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let services = info["NSServices"] as? [[String: Any]]
        else { return [] }
        return services
            .filter { $0["NSSpellChecker"] as? String == "MacDivvun" }
            .flatMap { $0["NSLanguages"] as? [String] ?? [] }
    }

    private static func contents(of folder: URL) -> [URL] {
        let contents = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        return (contents ?? []).sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}

/// Differs between a file and the one an update puts in its place.
struct FileRevision: Hashable, Sendable {
    private let file: Int
    private let size: Int
    private let modified: Date

    init(of url: URL) throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.resolvingSymlinksInPath().path)
        file = attributes[.systemFileNumber] as? Int ?? 0
        size = attributes[.size] as? Int ?? 0
        modified = attributes[.modificationDate] as? Date ?? .distantPast
    }
}

/// The canonical form of a BCP 47 tag, such as `smj-NO` for `smj-no`.
func canonicalTag(_ tag: String) -> String {
    NSLocale.canonicalLanguageIdentifier(from: tag)
}

/// A language's archive, in a proofing bundle, where the installers put it:
///
///     <Services folder>/no.divvun.proofing.<tag>.bundle/Contents/Resources/<tag>.drb
///
/// A bundle can hold more of them, such as `crk-Cans.drb` beside `crk.drb`. Each
/// is a language of its own, by its name.
///
/// The service and the preferences app both find languages through this.
struct ProofingBundle: Identifiable, Hashable, Sendable {
    /// The archive's name: its language's BCP 47 tag, as the installer wrote it.
    let name: String
    /// The tag in canonical form.
    let tag: String
    /// The `.drb` archive.
    let url: URL
    /// The names the bundle offers macOS this archive's language under. Those
    /// that no archive has, such as `smj-SE` and `smj-NO`, go to the bundle's
    /// main one.
    let offeredNames: [String]
    /// Whether the archive may hold a grammar checker. Only one marked as a
    /// speller is known not to; many are not marked at all.
    let mayCheckGrammar: Bool
    private let revision: FileRevision

    var id: String { tag }

    /// Every language's archive in `folders`, by tag.
    ///
    /// An archive that does not open is left out, as one still being copied
    /// does not: its index is the last thing in it.
    static func installed(in folders: [URL] = ServicesFolder.all) -> [ProofingBundle] {
        var found: [String: ProofingBundle] = [:]
        for (archive, names) in folders.flatMap(archives) {
            let bundle: ProofingBundle
            do {
                bundle = try ProofingBundle(archive: archive, offeredNames: names)
            } catch {
                ServicesFolder.log.error("Skipping \(archive.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
                continue
            }
            if let first = found[bundle.tag] {
                ServicesFolder.log.notice("Skipping \(archive.path, privacy: .public): \(first.url.path, privacy: .public) is used for \(bundle.tag, privacy: .public)")
            } else {
                found[bundle.tag] = bundle
            }
        }
        return found.values.sorted { $0.tag < $1.tag }
    }

    private static let prefix = "no.divvun.proofing."

    /// The archives in a Services folder, with the names each is offered under.
    private static func archives(in folder: URL) -> [(url: URL, offeredNames: [String])] {
        ServicesFolder.bundles(in: folder)
            .filter { $0.lastPathComponent.hasPrefix(prefix) }
            .flatMap { bundle -> [(URL, [String])] in
                let main = bundle.deletingPathExtension().lastPathComponent.dropFirst(prefix.count)
                let archives = ServicesFolder.resources(of: bundle).filter { $0.pathExtension == "drb" }
                let tags = Set(archives.map { canonicalTag(name(of: $0)) })
                let offered = ServicesFolder.languagesOffered(by: bundle)
                return archives.map { archive in
                    let name = name(of: archive)
                    return (archive, offered.filter {
                        canonicalTag($0) == canonicalTag(name) || name == main && !tags.contains(canonicalTag($0))
                    })
                }
            }
    }

    private static func name(of archive: URL) -> String {
        archive.deletingPathExtension().lastPathComponent
    }

    private init(archive: URL, offeredNames: [String]) throws {
        url = archive
        name = Self.name(of: archive)
        tag = canonicalTag(name)
        self.offeredNames = offeredNames
        revision = try FileRevision(of: archive)
        mayCheckGrammar = try PipelineBundle.metadata(ofBundleAt: archive.path, key: "drb.type") != "spellcheck"
    }
}
