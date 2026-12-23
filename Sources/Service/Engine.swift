import DivvunRuntime
import Foundation

/// Checks each word of a text, suggesting others for the misspelled ones only if
/// asked to: that takes thousands of times as long as the check.
typealias WordCheck = (_ text: String, _ suggesting: Bool) throws -> [SpelledWord]

/// Runs a bundle's default pipeline, which finds misspellings and grammar errors
/// in one go. It leaves out the errors named by `ignoring`.
typealias TextCheck = (_ text: String) throws -> [TextError]
typealias TextCheckStart = (_ ignoring: Set<String>) throws -> TextCheck

/// How a language's installed files are opened. The tests have another.
struct Engine {
    var words: (ProofingBundle) throws -> WordCheck
    var text: (ProofingBundle) throws -> TextCheckStart
    var oldSpeller: (OldSpellerBundle) throws -> WordCheck

    static var runtime: Engine { Engine(
        words: { bundle in
            let speller = try PipelineBundle.fromBundle(bundle.url.path, pipeline: "speller")
            // Both share the models. The key is the pipeline's one command. Looking
            // for suggestions without a limit can take a second and hundreds of
            // megabytes in Lule Sámi, whose words are long, and macOS does not wait
            // that long. This one takes a tenth of both and finds the same best ones.
            let checking = try speller.create(config: ["speller": ["suggestions": "none"]])
            let suggesting = try speller.create(config: [
                "speller": ["suggestions": "incorrect", "max_concurrent_searches": 1, "search_budget": 60_000],
            ])
            return { text, suggest in
                try (suggest ? suggesting : checking).forward(text).decode([SpelledWord].self)
            }
        },
        text: { bundle in
            let checker = try PipelineBundle.fromBundle(bundle.url.path)
            return { ignoring in
                let pipeline = try checker.create(config: [
                    "suggestions": [
                        "encoding": "utf-16",
                        "locales": messageLocales(),
                        "ignore": ignoring.sorted(),
                    ],
                ])
                return { text in try pipeline.forward(text).decode(TextErrors.self).errors }
            }
        },
        oldSpeller: { bundle in try OldSpeller(archive: bundle.url).check }
    ) }
}

/// The reader for the old spellers, which `Native/` adds to the runtime.
private final class OldSpeller {
    private let handle: OpaquePointer

    init(archive: URL) throws {
        var answer = Data()
        var path = archive.path
        let handle = path.withUTF8 { path in
            withUnsafeMutablePointer(to: &answer) { old_speller_open(path.baseAddress!, path.count, Self.keep, $0) }
        }
        guard let handle = handle else {
            throw DivvunRuntimeError(message: String(decoding: answer, as: UTF8.self))
        }
        self.handle = handle
    }

    deinit { old_speller_free(handle) }

    func check(_ text: String, suggesting: Bool) throws -> [SpelledWord] {
        if text.isEmpty { return [] }
        var answer = Data()
        var text = text
        let checked = text.withUTF8 { text in
            withUnsafeMutablePointer(to: &answer) {
                old_speller_check(handle, text.baseAddress!, text.count, suggesting, Self.keep, $0)
            }
        }
        guard checked else { throw DivvunRuntimeError(message: String(decoding: answer, as: UTF8.self)) }
        return try JSONDecoder().decode([SpelledWord].self, from: answer)
    }

    private static let keep: old_speller_reply = { answer, length, context in
        context!.assumingMemoryBound(to: Data.self).pointee = Data(bytes: answer, count: length)
    }
}
