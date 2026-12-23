import DivvunRuntime
import Foundation
import OSLog
import XCTest

/// The service has its own, beside its entry point.
let log = Logger(subsystem: "no.divvun.MacDivvun", category: "tests")

extension Proofer.Limits {
    /// Long enough for an answer always to come, however busy the machine is.
    static let patient = Proofer.Limits(patience: 60)
}

/// A disk of its own, to install languages on.
final class TestDisk {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("MacDivvunTests-\(UUID().uuidString)", isDirectory: true)

    init() throws { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: root) }

    /// The folders the programs read, on this disk, in the order they read them.
    var servicesFolders: [URL] { ServicesFolder.all.map { on($0.path) } }

    func on(_ path: String) -> URL { root.appendingPathComponent(path) }

    @discardableResult
    func install(_ fixture: String, at path: String) throws -> URL {
        let url = on(path)
        try? FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: Self.fixture(fixture), to: url)
        return url
    }

    /// As the proofing installers do it: an archive for each of `names`, beside
    /// an Info.plist that offers those, or `offering`.
    func installProofingBundle(
        _ tag: String, archives names: [String], offering: [String]? = nil, fixture: String = "speller.drb"
    ) throws {
        let bundle = "/Library/Services/no.divvun.proofing.\(tag).bundle"
        try? FileManager.default.removeItem(at: on(bundle))
        for name in names { try install(fixture, at: "\(bundle)/Contents/Resources/\(name).drb") }
        try offer(offering ?? names, vendor: "MacDivvun", in: bundle)
    }

    /// As the installers before the proofing bundles did it.
    func installOldSpeller(_ language: String, vendor: String = "MacDivvun", in folder: String = "/Library/Services") throws {
        let bundle = "\(folder)/\(language).bundle"
        try install("old.bhfst", at: "\(bundle)/Contents/Resources/speller.bhfst")
        try offer([language], vendor: vendor, in: bundle)
    }

    private func offer(_ languages: [String], vendor: String, in bundle: String) throws {
        let info: [String: Any] = ["NSServices": [["NSSpellChecker": vendor, "NSLanguages": languages]]]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: on("\(bundle)/Contents/Info.plist"))
    }

    static func fixture(_ name: String) -> URL {
        Bundle(for: TestDisk.self).resourceURL!.appendingPathComponent(name)
    }
}

/// An engine that opens nothing, and notes what it was asked to open.
final class FakeEngine {
    struct Refusal: Error, LocalizedError { let errorDescription: String? }

    var opened: [String] = []
    var checkedTexts: [String] = []
    /// What the words are checked against, by who checks them.
    var words: Set<String>? = ["mun", "lean", "čáhci"]
    var oldWords: Set<String>? = ["mun", "boares"]
    /// The default pipeline's answer to every text, or nil if it does not load.
    var errors: [TextError]? = []
    /// Run while the default pipeline loads.
    var whileLoading: () -> Void = {}
    /// A text the default pipeline fails on, and on every text after it until it
    /// is opened again.
    var deadlyText: String?

    lazy var engine = Engine(
        words: { [unowned self] _ in
            opened.append("speller")
            return try check("speller", words)
        },
        text: { [unowned self] _ in
            opened.append("default")
            whileLoading()
            guard errors != nil else { throw Refusal(errorDescription: "the grammar is of another version") }
            var isDead = false
            return { ignoring in
                self.opened.append("start ignoring \(ignoring.sorted())")
                return { text in
                    self.checkedTexts.append("default: \(text)")
                    isDead = isDead || text == self.deadlyText
                    if isDead { throw Refusal(errorDescription: "worker thread is no longer running") }
                    return self.errors!.filter { !ignoring.contains($0.id) }
                }
            }
        },
        oldSpeller: { [unowned self] _ in
            opened.append("old speller")
            return try check("old speller", oldWords)
        }
    )

    private func check(_ who: String, _ words: Set<String>?) throws -> WordCheck {
        guard let words = words else { throw Refusal(errorDescription: "no \(who)") }
        return { text, suggesting in
            self.checkedTexts.append("\(who)\(suggesting ? " suggesting" : ""): \(text)")
            var checked: [[String: Any]] = []
            (text as NSString).enumerateSubstrings(
                in: NSRange(location: 0, length: (text as NSString).length), options: .byWords
            ) { word, range, _, _ in
                let isCorrect = words.contains(word!)
                checked.append([
                    "index": (text as NSString).substring(to: range.location).utf8.count,
                    "word": word!,
                    "is_correct": isCorrect,
                    "suggestions": suggesting && !isCorrect
                        ? ["", "\(who) 1", "\(who) 1", "\(who) 2"].map { ["value": $0, "weight": 1] } : [],
                ])
            }
            return try JSONDecoder().decode([SpelledWord].self, from: JSONSerialization.data(withJSONObject: checked))
        }
    }
}

func textErrors(_ errors: (id: String, start: Int, end: Int)...) -> [TextError] {
    let json = errors.map { ["error_id": $0.id, "start": $0.start, "end": $0.end, "title": $0.id, "suggestions": ["\($0.id)!"]] as [String: Any] }
    return try! JSONDecoder().decode([TextError].self, from: JSONSerialization.data(withJSONObject: json))
}
