import AppKit
import XCTest

/// What macOS is told, in its own terms.
final class SpellServerDelegateTests: XCTestCase {
    private var disk: TestDisk!
    private var fake: FakeEngine!
    private var delegate: SpellServerDelegate!
    private let server = NSSpellServer()

    override func setUpWithError() throws {
        disk = try TestDisk()
        fake = FakeEngine()
        try disk.install("broken-grammar.drb", at: "/Library/Services/no.divvun.proofing.se.bundle/Contents/Resources/se.drb")
        let proofers = Proofers(folders: disk.servicesFolders, engine: fake.engine, limits: .patient, ignoredErrors: { _ in [] })
        proofers.refresh()
        delegate = SpellServerDelegate(proofers: proofers)
    }

    private func find(_ text: String, language: String = "se", countOnly: Bool = false) -> (range: NSRange, words: Int) {
        var words = 0
        let range = delegate.spellServer(server, findMisspelledWordIn: text, language: language, wordCount: &words, countOnly: countOnly)
        return (range, words)
    }

    /// As `NSSpellChecker` does: again from where the last sentence ended.
    private func grammar(_ text: String) -> [(unit: String, marked: [String])] {
        var found: [(String, [String])] = [], start = 0
        while start < (text as NSString).length {
            var details: NSArray?
            let rest = (text as NSString).substring(from: start) as NSString
            let unit = delegate.spellServer(server, checkGrammarIn: rest as String, language: "se", details: &details)
            if unit.length == 0 { break }
            let sentence = rest.substring(with: unit) as NSString
            found.append((sentence as String, (details as! [[String: Any]]).map {
                sentence.substring(with: ($0[NSGrammarRange] as! NSValue).rangeValue)
            }))
            start += NSMaxRange(unit)
        }
        return found
    }

    func testMisspellings() {
        XCTAssertEqual(find("mun lean leann mun").range, NSRange(location: 9, length: 5))
        XCTAssertEqual(find("mun lean leann mun").words, 3, "up to the misspelled word")
        XCTAssertEqual(find("mun lean").range.location, NSNotFound)
        XCTAssertEqual(find("mun xyz", countOnly: true).range.location, NSNotFound)
        XCTAssertEqual(find("mun xyz", countOnly: true).words, 2)
    }

    func testALanguageThatIsNotInstalledHasNoErrors() {
        XCTAssertEqual(find("xyz", language: "sma").range.location, NSNotFound)
        XCTAssertNil(delegate.spellServer(server, suggestGuessesForWord: "xyz", inLanguage: "sma"))
    }

    func testGrammarErrorsComeSentenceBySentence() {
        let text = "Mun lean. Mun leat dáppe, mun leat. Čáhci. Dat leat."
        func at(_ word: String, after: Int = 0) -> (id: String, start: Int, end: Int) {
            let range = (text as NSString).range(of: word, range: NSRange(location: after, length: (text as NSString).length - after))
            return ("agreement", range.location, NSMaxRange(range))
        }
        fake.errors = textErrors(at("Dat leat"), at("Mun leat"), at("mun leat"))
        let found = grammar(text)
        XCTAssertEqual(found.map(\.unit), ["Mun leat dáppe, mun leat. ", "Dat leat."])
        XCTAssertEqual(found.map(\.marked), [["Mun leat", "mun leat"], ["Dat leat"]])
        XCTAssertEqual(fake.checkedTexts, ["default: \(text)"], "the text is checked once")
    }

    func testAnErrorAcrossTwoSentencesIsWhole() {
        let text = "Mun lean. Dáppe. Mun."
        fake.errors = textErrors(("space", 4, 15))
        XCTAssertEqual(grammar(text).map(\.unit), ["Mun lean. Dáppe"])
        XCTAssertEqual(grammar(text).map(\.marked), [["lean. Dáppe"]])
    }

    func testGrammarDetails() throws {
        fake.errors = try JSONDecoder().decode(TextErrors.self, from: Data("""
        {"errors": [
            {"error_id": "a", "start": 0, "end": 3, "title": "Title", "description": "Why", "suggestions": ["Mii"]},
            {"error_id": "b", "start": 4, "end": 8, "title": "Title", "description": "", "suggestions": []},
            {"error_id": "c", "start": 4, "end": 8}
        ]}
        """.utf8)).errors
        var details: NSArray?
        _ = delegate.spellServer(server, checkGrammarIn: "Mun lean", language: "se", details: &details)
        let found = try XCTUnwrap(details as? [[String: Any]])
        XCTAssertEqual(found.map { $0[NSGrammarUserDescription] as? String }, ["Why", "Title", "c"])
        XCTAssertEqual(found.map { $0[NSGrammarCorrections] as? [String] }, [["Mii"], nil, nil])
    }
}
