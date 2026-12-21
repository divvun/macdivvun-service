import XCTest

/// The same, through Divvun Runtime and small models of its own.
final class RuntimeTests: XCTestCase {
    private var disk: TestDisk!
    private var proofers: Proofers!

    override func setUpWithError() throws {
        disk = try TestDisk()
        proofers = Proofers(folders: disk.servicesFolders, limits: .patient, ignoredErrors: { _ in [] })
    }

    private func install(_ fixture: String, as tag: String) throws -> Proofer {
        try disk.install(fixture, at: "/Library/Services/no.divvun.proofing.\(tag).bundle/Contents/Resources/\(tag).drb")
        proofers.refresh()
        return try XCTUnwrap(proofers[tag])
    }

    func testSpellsWithTheSpellerPipeline() throws {
        let se = try install("speller.drb", as: "se")
        XCTAssertEqual(try se.misspellings(in: "Mun lean čáhci."), [])
        // The word comes after letters of two bytes, and one of two UTF-16 units.
        let text = "čáhci 𐐷 – čáhcu, lean"
        let misspelled = try XCTUnwrap(se.misspellings(in: text)).map((text as NSString).substring(with:))
        XCTAssertEqual(misspelled, ["𐐷", "čáhcu"])
        XCTAssertEqual(try se.guesses(for: "čáhcu"), ["čáhci"])
        XCTAssertEqual(try se.guesses(for: "čáhci"), [])
    }

    func testAGrammarThatDoesNotLoadLeavesSpelling() throws {
        let kl = try install("broken-grammar.drb", as: "kl")
        XCTAssertEqual(try kl.grammarErrors(in: "mun lena")?.count, 0)
        XCTAssertEqual(try kl.misspellings(in: "mun lena"), [NSRange(location: 4, length: 4)])
    }

    func testReadsAnOldSpeller() throws {
        try disk.installOldSpeller("sma")
        proofers.refresh()
        let sma = try XCTUnwrap(proofers["sma"])
        XCTAssertEqual(try sma.misspellings(in: "mun boares"), [])
        XCTAssertEqual(try sma.misspellings(in: "mun bøares"), [NSRange(location: 4, length: 6)])
        XCTAssertEqual(try sma.guesses(for: "boarus"), ["boares"])
    }

    func testADamagedOldSpellerIsNoSpeller() throws {
        try disk.installOldSpeller("sma")
        let archive = disk.on("/Library/Services/sma.bundle/Contents/Resources/speller.bhfst")
        try Data(contentsOf: archive).prefix(300).write(to: archive)
        proofers.refresh()
        XCTAssertEqual(try XCTUnwrap(proofers["sma"]).misspellings(in: "xyz"), [])
    }
}
