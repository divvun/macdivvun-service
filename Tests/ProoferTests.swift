import XCTest

/// Which of what is installed checks what, and when it is opened.
final class ProoferTests: XCTestCase {
    private var disk: TestDisk!
    private var fake: FakeEngine!

    override func setUpWithError() throws {
        disk = try TestDisk()
        fake = FakeEngine()
    }

    private func installSpeller() throws {
        try disk.install("speller.drb", at: "/Library/Services/no.divvun.proofing.se.bundle/Contents/Resources/se.drb")
    }

    private func installGrammar() throws {
        try disk.install("broken-grammar.drb", at: "/Library/Services/no.divvun.proofing.se.bundle/Contents/Resources/se.drb")
    }

    private func proofers(
        limits: Proofer.Limits = .patient, ignoring: @escaping (String) -> Set<String> = { _ in [] }
    ) -> Proofers {
        let proofers = Proofers(folders: disk.servicesFolders, engine: fake.engine, limits: limits, ignoredErrors: ignoring)
        proofers.refresh()
        return proofers
    }

    func testNothingIsOpenedUntilItIsAskedFor() throws {
        try installGrammar()
        let se = try XCTUnwrap(proofers()["se"])
        XCTAssertEqual(fake.opened, [])
        _ = try se.misspellings(in: "mun lean")
        _ = try se.guesses(for: "leann")
        XCTAssertEqual(fake.opened, ["speller"], "spelling must not open the grammar checker")
        _ = try se.grammarErrors(in: "mun lean")
        XCTAssertEqual(fake.opened, ["speller", "default", "start ignoring []"])
    }

    func testABundleMarkedAsASpellerIsNotOpenedForGrammar() throws {
        try installSpeller()
        XCTAssertEqual(try XCTUnwrap(proofers()["se"]).grammarErrors(in: "mun")?.count, 0)
        XCTAssertEqual(fake.opened, [])
    }

    func testCheckingNeverSuggests() throws {
        try installGrammar()
        let se = try XCTUnwrap(proofers()["se"])
        XCTAssertEqual(try se.misspellings(in: "mun leann"), [NSRange(location: 4, length: 5)])
        XCTAssertEqual(try se.guesses(for: "leann"), ["speller 1", "speller 2"])
        XCTAssertEqual(fake.checkedTexts, ["speller: mun leann", "speller suggesting: leann"])
    }

    /// macOS asks again about what follows each misspelling.
    func testATextIsCheckedOnceForAllItsMisspellings() throws {
        try installGrammar()
        let se = try XCTUnwrap(proofers()["se"])
        let text = "muna 🙂 čáhcci lean gielaa" as NSString
        var found: [String] = [], start = 0
        while let range = try XCTUnwrap(se.misspellings(in: text.substring(from: start))).first {
            found.append(text.substring(with: NSRange(location: start + range.location, length: range.length)))
            start += NSMaxRange(range)
        }
        XCTAssertEqual(found, ["muna", "čáhcci", "gielaa"])
        XCTAssertEqual(fake.checkedTexts, ["speller: \(text)"])
    }

    func testDeletingTheStartOfAWordChecksWhatIsLeft() throws {
        try installGrammar()
        let se = try XCTUnwrap(proofers()["se"])
        XCTAssertEqual(try se.misspellings(in: "xmunx"), [NSRange(location: 0, length: 5)])
        XCTAssertEqual(try se.misspellings(in: "munx"), [NSRange(location: 0, length: 4)])
    }

    func testABundleWithNoSpellerPipelineSpellsWithItsDefaultOne() throws {
        try installGrammar()
        fake.words = nil
        fake.errors = textErrors(("typo", 4, 9), ("agreement", 0, 3))
        let se = try XCTUnwrap(proofers()["se"])
        XCTAssertEqual(try se.misspellings(in: "mun leann"), [NSRange(location: 4, length: 5)])
        XCTAssertEqual(try se.grammarErrors(in: "mun leann")?.map(\.id), ["agreement"])
        XCTAssertEqual(fake.checkedTexts, ["default: mun leann"], "one run answers both")
        XCTAssertEqual(try se.guesses(for: "leann leann"), ["typo!"])
    }

    func testAGrammarThatDoesNotLoadLeavesSpellingAsItIs() throws {
        try installGrammar()
        fake.errors = nil
        let se = try XCTUnwrap(proofers()["se"])
        XCTAssertEqual(try se.grammarErrors(in: "mun leann")?.count, 0)
        XCTAssertEqual(try se.misspellings(in: "mun leann"), [NSRange(location: 4, length: 5)])
        XCTAssertEqual(try se.grammarErrors(in: "mun leann")?.count, 0)
        XCTAssertEqual(fake.opened, ["default", "speller"], "it is not tried again at every check")
    }

    func testAnOldSpellerIsUsedForALanguageWithNothingElse() throws {
        try disk.installOldSpeller("sma")
        let sma = try XCTUnwrap(proofers()["sma"])
        XCTAssertEqual(try sma.misspellings(in: "boares lean"), [NSRange(location: 7, length: 4)])
        XCTAssertEqual(try sma.guesses(for: "lean"), ["old speller 1", "old speller 2"])
        XCTAssertEqual(try sma.grammarErrors(in: "lean")?.count, 0)
        XCTAssertEqual(fake.opened, ["old speller"])
    }

    func testTheBundleComesBeforeTheOldSpeller() throws {
        try disk.installOldSpeller("se")
        try installGrammar()
        let se = try XCTUnwrap(proofers()["se"])
        XCTAssertEqual(try se.misspellings(in: "lean"), [])
        XCTAssertEqual(fake.opened, ["speller"])
    }

    func testTheOldSpellerStandsInForABundleThatCannotSpell() throws {
        try disk.installOldSpeller("se")
        try installGrammar()
        fake.words = nil
        fake.errors = nil
        let se = try XCTUnwrap(proofers()["se"])
        XCTAssertEqual(try se.misspellings(in: "boares"), [])
        XCTAssertEqual(fake.opened, ["speller", "default", "old speller"])
    }

    func testNothingIsWrongInALanguageThatCannotBeChecked() throws {
        try installGrammar()
        fake.words = nil
        fake.errors = nil
        let se = try XCTUnwrap(proofers()["se"])
        XCTAssertEqual(try se.misspellings(in: "xyz"), [])
        XCTAssertEqual(try se.guesses(for: "xyz"), [])
        XCTAssertEqual(try se.grammarErrors(in: "xyz")?.count, 0)
    }

    func testGrammarLeavesOutWhatTheSpellerMarks() throws {
        try installGrammar()
        fake.errors = textErrors(("typo", 0, 5), ("orth-x", 0, 5), ("typo", 6, 9), ("real-lean-leat", 10, 14), ("agreement", 6, 14))
        let se = try XCTUnwrap(proofers()["se"])
        XCTAssertEqual(
            try se.grammarErrors(in: "leann mun lean")?.map(\.id), ["agreement", "real-lean-leat"],
            "a real word in the wrong place is an error the speller cannot see"
        )
    }

    func testErrorsOutsideTheTextAreDropped() throws {
        try installGrammar()
        fake.errors = textErrors(("agreement", 1, 40), ("agreement", 2, 2))
        XCTAssertEqual(try XCTUnwrap(proofers()["se"]).grammarErrors(in: "mun")?.count, 0)
    }

    func testIgnoredErrorsAreLeftOutAndCanChange() throws {
        try installGrammar()
        fake.errors = textErrors(("agreement", 0, 3), ("comma", 0, 3))
        var ignored: Set<String> = ["comma"]
        let proofers = proofers { tag in tag == "se" ? ignored : [] }
        let se = try XCTUnwrap(proofers["se"])
        XCTAssertEqual(try se.grammarErrors(in: "mun")?.map(\.id), ["agreement"])
        ignored = ["agreement"]
        proofers.updateIgnoredErrors()
        XCTAssertEqual(try se.grammarErrors(in: "mun")?.map(\.id), ["comma"])
        XCTAssertEqual(fake.opened.filter { $0 == "default" }.count, 1, "the models stay loaded")
    }

    /// Without an answer in half a second, an app takes the service for gone.
    func testLoadingAGrammarHoldsUpNothing() throws {
        try installGrammar()
        fake.errors = textErrors(("agreement", 0, 3))
        let canLoad = DispatchSemaphore(value: 0)
        fake.whileLoading = { canLoad.wait() }
        let se = try XCTUnwrap(proofers(limits: .init(patience: 0.2))["se"])

        XCTAssertNil(try se.grammarErrors(in: "mun leann"))
        let asked = Date()
        for text in ["mun", "mun lean", "mun leann"] { XCTAssertNil(try se.grammarErrors(in: text)) }
        XCTAssertLessThan(Date().timeIntervalSince(asked), 0.2, "it waits once, and then not at all")

        let spelled = expectation(description: "spelling answers while the grammar loads")
        spelled.assertForOverFulfill = false
        try ask(until: spelled) { try se.misspellings(in: "mun leann") == [NSRange(location: 4, length: 5)] }
        XCTAssertEqual(fake.opened.filter { $0.hasPrefix("start") }, [])

        canLoad.signal()
        let checked = expectation(description: "the grammar answers once it has loaded")
        checked.assertForOverFulfill = false
        try ask(until: checked) { try se.grammarErrors(in: "mun leann")?.map(\.id) == ["agreement"] }
        XCTAssertEqual(
            fake.checkedTexts.filter { $0.hasPrefix("default") }, ["default: mun leann"],
            "the texts asked about in between are no longer of interest"
        )
    }

    private func ask(until done: XCTestExpectation, _ isAnswered: () throws -> Bool) rethrows {
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline {
            if try isAnswered() { done.fulfill(); break }
            Thread.sleep(forTimeInterval: 0.02)
        }
        wait(for: [done], timeout: 0)
    }

    func testAnIdleGrammarIsLetGoAndLoadedAgainWhenNeeded() throws {
        try installGrammar()
        fake.errors = textErrors(("agreement", 0, 3))
        let se = try XCTUnwrap(proofers(limits: .init(patience: 60, idle: 0.2))["se"])
        XCTAssertEqual(try se.grammarErrors(in: "mun")?.count, 1)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(try se.grammarErrors(in: "mun lean")?.count, 1)
        XCTAssertEqual(fake.opened.filter { $0 == "default" }.count, 2)
    }

    func testAGrammarThatFailsOnATextIsLoadedAgainForTheNext() throws {
        try installGrammar()
        fake.errors = textErrors(("agreement", 0, 3))
        fake.deadlyText = "mun leat"
        let se = try XCTUnwrap(proofers()["se"])
        XCTAssertEqual(try se.grammarErrors(in: "mun")?.count, 1)
        XCTAssertEqual(try se.grammarErrors(in: "mun leat")?.count, 0)
        XCTAssertEqual(try se.grammarErrors(in: "mun leat")?.count, 0)
        XCTAssertEqual(fake.opened.filter { $0 == "default" }.count, 1, "the text is not tried again")
        XCTAssertEqual(try se.grammarErrors(in: "mun lean")?.map(\.id), ["agreement"])
        XCTAssertEqual(try se.grammarErrors(in: "mun lea")?.map(\.id), ["agreement"])
        XCTAssertEqual(fake.opened.filter { $0 == "default" }.count, 2)
    }

    func testAnUpdatedBundleIsOpenedAgainAndOthersAreLeftOpen() throws {
        try installGrammar()
        try disk.install("speller.drb", at: "/Library/Services/no.divvun.proofing.kl.bundle/Contents/Resources/kl.drb")
        let proofers = proofers()
        let (se, kl) = (proofers["se"], proofers["kl"])
        proofers.refresh()
        XCTAssert(proofers["se"] === se)
        try installSpeller()
        proofers.refresh()
        XCTAssertFalse(proofers["se"] === se)
        XCTAssert(proofers["kl"] === kl)
    }

    func testUpdatingABundleReopensEveryLanguageInIt() throws {
        let names = ["crk", "crk-Cans", "crk-x-macron"]
        try disk.installProofingBundle("crk", archives: names)
        let proofers = proofers()
        let before = names.map { proofers[$0] }
        proofers.refresh()
        for (name, old) in zip(names, before) { XCTAssert(proofers[name] === old, name) }

        try disk.installProofingBundle("crk", archives: names)
        proofers.refresh()
        for (name, old) in zip(names, before) {
            XCTAssertNotNil(proofers[name], name)
            XCTAssertFalse(proofers[name] === old, name)
        }

        try disk.installProofingBundle("crk", archives: ["crk"])
        proofers.refresh()
        XCTAssertEqual(proofers.names, ["crk"])
    }

    func testARemovedLanguageIsLetGo() throws {
        try installGrammar()
        let proofers = proofers()
        weak var se = proofers["se"]
        XCTAssertNotNil(se)
        try FileManager.default.removeItem(at: disk.on("/Library/Services/no.divvun.proofing.se.bundle"))
        proofers.refresh()
        XCTAssertNil(proofers["se"])
        XCTAssertNil(se)
        XCTAssertEqual(proofers.names, [])
    }
}
