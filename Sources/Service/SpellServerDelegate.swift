import AppKit
import OSLog

final class SpellServerDelegate: NSObject, NSSpellServerDelegate {
    private let proofers: Proofers

    init(proofers: Proofers) {
        self.proofers = proofers
        super.init()
    }

    func spellServer(
        _ sender: NSSpellServer,
        suggestGuessesForWord word: String,
        inLanguage language: String
    ) -> [String]? {
        attempt("suggestions", in: language) { try $0.guesses(for: word) }
    }

    func spellServer(
        _ sender: NSSpellServer,
        findMisspelledWordIn stringToCheck: String,
        language: String,
        wordCount: UnsafeMutablePointer<Int>,
        countOnly: Bool
    ) -> NSRange {
        let misspellings = countOnly ? nil : attempt("spelling", in: language) { try $0.misspellings(in: stringToCheck) }
        let misspelling = misspellings?.first {
            let word = (stringToCheck as NSString).substring(with: $0)
            return !sender.isWord(inUserDictionaries: word, caseSensitive: true)
        }
        let read = misspelling.map { (stringToCheck as NSString).substring(to: NSMaxRange($0)) } ?? stringToCheck
        wordCount.pointee = read.split(whereSeparator: { !$0.isLetter }).count
        return misspelling ?? .none
    }

    func spellServer(
        _ sender: NSSpellServer,
        checkGrammarIn stringToCheck: String,
        language: String?,
        details outDetails: AutoreleasingUnsafeMutablePointer<NSArray?>?
    ) -> NSRange {
        guard let language = language,
              let errors = attempt("grammar", in: language, { try $0.grammarErrors(in: stringToCheck) }),
              let first = errors.first
        else { return .none }
        // macOS takes the errors one sentence at a time, and asks again about what
        // follows it. Their places are counted from where the sentence starts.
        var sentence = (stringToCheck as NSString).sentence(holding: first.range)
        var details: [[String: Any]] = []
        for error in errors where error.range.location < NSMaxRange(sentence) {
            sentence = NSUnionRange(sentence, error.range)
            details.append(error.detail(from: sentence.location))
        }
        outDetails?.pointee = details as NSArray
        return sentence
    }

    private func attempt<T>(_ what: String, in language: String, _ check: (Proofer) throws -> T?) -> T? {
        guard let proofer = proofers[language] else { return nil }
        do {
            return try check(proofer)
        } catch {
            log.error("\(language, privacy: .public): \(what, privacy: .public) failed: \(error.localizedDescription, privacy: .private)")
            return nil
        }
    }
}

private extension NSRange {
    static let none = NSRange(location: NSNotFound, length: 0)
}

private extension NSString {
    func sentence(holding range: NSRange) -> NSRange {
        var sentence = range
        enumerateSubstrings(
            in: NSRange(location: 0, length: length),
            options: [.bySentences, .substringNotRequired]
        ) { _, _, enclosing, stop in
            guard NSLocationInRange(range.location, enclosing) else { return }
            sentence = NSUnionRange(sentence, enclosing)
            stop.pointee = true
        }
        return sentence
    }
}

private extension TextError {
    func detail(from start: Int) -> [String: Any] {
        let description = [description, title].compactMap { $0 }.first { !$0.isEmpty }
        var detail: [String: Any] = [
            NSGrammarRange: NSValue(range: NSRange(location: range.location - start, length: range.length)),
            NSGrammarUserDescription: description ?? id,
        ]
        if !suggestions.isEmpty { detail[NSGrammarCorrections] = suggestions }
        return detail
    }
}
