import Foundation

/// The installed languages' proofers, by each name macOS may ask for them by.
final class Proofers {
    private let folders: [URL]
    private let engine: Engine
    private let limits: Proofer.Limits
    private let ignoredErrors: (_ tag: String) -> Set<String>
    private var byTag: [String: Proofer] = [:]
    private var byName: [String: Proofer] = [:]

    init(
        folders: [URL] = ServicesFolder.all,
        engine: Engine = .runtime,
        limits: Proofer.Limits = Proofer.Limits(),
        ignoredErrors: @escaping (_ tag: String) -> Set<String>
    ) {
        self.folders = folders
        self.engine = engine
        self.limits = limits
        self.ignoredErrors = ignoredErrors
    }

    var names: Set<String> { Set(byName.keys) }

    subscript(name: String) -> Proofer? { byName[name] }

    /// Takes in what is installed now. A language whose files are as they were
    /// keeps what it has open; one that was updated opens the new files when
    /// next asked about, and one that is gone lets go of its own.
    func refresh() {
        let installed = InstalledLanguage.all(in: folders)
        let old = byTag
        byTag = [:]
        byName = [:]
        for language in installed {
            let proofer: Proofer
            if let same = old[language.tag], same.language == language {
                proofer = same
            } else {
                proofer = Proofer(
                    language: language, engine: engine, ignoring: ignoredErrors(language.tag), limits: limits
                )
                let source = language.bundle?.url ?? language.oldSpeller?.url
                log.info("\(language.tag, privacy: .public) is at \(source?.path ?? "", privacy: .public)")
            }
            byTag[language.tag] = proofer
            for name in language.names { byName[name] = proofer }
        }
        for tag in old.keys where byTag[tag] == nil {
            log.info("\(tag, privacy: .public) is no longer installed")
        }
    }

    func updateIgnoredErrors() {
        for (tag, proofer) in byTag { proofer.ignore(ignoredErrors(tag)) }
    }
}
