import DivvunRuntime
import Foundation
import OSLog

/// Checks texts in one language.
///
/// Each answer is nil when it is not there in time (`Worker`). Checking,
/// guessing and grammar do not wait for each other: a word is checked while its
/// language's grammar is still loading.
final class Proofer {
    let language: InstalledLanguage
    private let engine: Engine
    private let spelling: Once<Spelling?>
    /// Of the bundle, if there is one.
    private let checker: TextChecker?
    private let checking: Worker
    private let guessing: Worker
    private let proofreading: Worker
    /// Only touched while checking.
    private var lastSpelled: Checked<NSRange>?
    /// Only touched while guessing.
    private var lastGuessed: (word: String, guesses: [String])?

    init(language: InstalledLanguage, engine: Engine, ignoring errors: Set<String>, limits: Limits) {
        self.language = language
        self.engine = engine
        let checker = language.bundle.map {
            TextChecker($0, ignoring: errors, idleLimit: limits.idle, open: engine.text)
        }
        self.checker = checker
        spelling = Once { Spelling(language, engine, checker) }
        checking = Worker("checking", patience: limits.patience)
        guessing = Worker("guessing", patience: limits.patience)
        proofreading = Worker("grammar", patience: limits.patience)
    }

    func ignore(_ errors: Set<String>) {
        guard let checker = checker else { return }
        proofreading.later { checker.ignore(errors) }
    }

    /// Where the misspelled words of `text` are, in UTF-16 code units.
    func misspellings(in text: String) throws -> [NSRange]? {
        try checking.answer { [self] in
            if let known = lastSpelled?.findings(in: text) { return known }
            let misspellings = try spelling.value?.misspellings(in: text) ?? []
            lastSpelled = Checked(text: text, findings: misspellings, range: \.self)
            return misspellings
        }
    }

    /// What `word` may have been meant to be, best first.
    func guesses(for word: String) throws -> [String]? {
        try guessing.answer { [self] in
            if let last = lastGuessed, last.word == word { return last.guesses }
            var seen = Set<String>()
            let all = try spelling.value?.guesses(for: word) ?? []
            let guesses = Array(all.filter { seen.insert($0).inserted }.prefix(5))
            lastGuessed = (word, guesses)
            return guesses
        }
    }

    /// The grammar errors of `text`, among them the words that are spelled as
    /// other words are.
    func grammarErrors(in text: String) throws -> [TextError]? {
        guard language.bundle?.mayCheckGrammar == true, let checker = checker else { return [] }
        return try proofreading.answer { [self] in
            let errors = try checker.errors(in: text)
            guard case .words(let check) = spelling.value else { return errors.filter { !$0.isAboutSpelling } }
            // The speller has pointed out what it does not accept.
            return try errors.filter { error in
                guard error.isAboutSpelling else { return true }
                guard error.id != TextError.unknownWord else { return false }
                return try check((text as NSString).substring(with: error.range), false).allSatisfy(\.isCorrect)
            }
        }
    }

    struct Limits {
        /// How long the main thread waits for an answer.
        var patience = Worker.patience
        /// How long a grammar checker stays loaded unused.
        var idle: TimeInterval = 10 * 60
    }
}

/// What a language's words are checked with: the best of what is installed for
/// it that opens.
private enum Spelling {
    /// The bundle's `speller` pipeline, or an old speller.
    case words(WordCheck)
    /// The bundle's default pipeline, in a bundle with no `speller`.
    case text(TextChecker)

    init?(_ language: InstalledLanguage, _ engine: Engine, _ checker: TextChecker?) {
        let tag = language.tag
        if let bundle = language.bundle, let checker = checker {
            do {
                self = .words(try engine.words(bundle))
                return
            } catch {
                log.notice("\(tag, privacy: .public): spelling cannot use the speller pipeline of \(bundle.url.path, privacy: .public), so tries the default one: \(error.localizedDescription, privacy: .public)")
            }
            if checker.isUsable {
                self = .text(checker)
                return
            }
        }
        if let old = language.oldSpeller {
            do {
                self = .words(try engine.oldSpeller(old))
                log.info("\(tag, privacy: .public): spelling uses the old speller \(old.url.path, privacy: .public)")
                return
            } catch {
                log.error("\(tag, privacy: .public): cannot open \(old.url.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
        log.error("\(tag, privacy: .public): spelling is off, as nothing installed for it opens")
        return nil
    }

    func misspellings(in text: String) throws -> [NSRange] {
        switch self {
        case .words(let check):
            return try check(text, false)
                .filter { !$0.isCorrect }
                .compactMap { $0.range(in: text).map { NSRange($0, in: text) } }
        case .text(let checker):
            return try checker.errors(in: text).filter(\.isAboutSpelling).map(\.range)
        }
    }

    func guesses(for word: String) throws -> [String] {
        switch self {
        case .words(let check):
            guard let wrong = try check(word, true).first(where: { !$0.isCorrect }),
                  let range = wrong.range(in: word) else { return [] }
            return wrong.suggestions.filter { !$0.value.isEmpty }
                .map { word.replacingCharacters(in: range, with: $0.value) }
        case .text(let checker):
            return try checker.errors(in: word).first(where: \.isAboutSpelling)?.suggestions ?? []
        }
    }
}

/// A value made when first asked for, by whichever thread that is.
private final class Once<Value> {
    private let lock = NSLock()
    private let make: () -> Value
    private var made: Value?

    init(_ make: @escaping () -> Value) { self.make = make }

    var value: Value {
        lock.withLock {
            if let made = made { return made }
            let value = make()
            made = value
            return value
        }
    }
}
