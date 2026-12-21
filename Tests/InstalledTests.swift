import XCTest

/// Where languages are found. The path is a contract with the installers in
/// divvun-actions (`actions/proofing/bundle.ts`), so it is written out here.
final class InstalledTests: XCTestCase {
    private var disk: TestDisk!

    override func setUpWithError() throws { disk = try TestDisk() }

    private func installed() -> [ProofingBundle] { ProofingBundle.installed(in: disk.servicesFolders) }

    func testFindsWhatTheProofingInstallerWrites() throws {
        for tag in ["se", "kl", "crk", "et-x-plamk"] {
            try disk.install("speller.drb", at: "/Library/Services/no.divvun.proofing.\(tag).bundle/Contents/Resources/\(tag).drb")
        }
        XCTAssertEqual(installed().map(\.tag), ["crk", "et-x-plamk", "kl", "se"])
        XCTAssertEqual(InstalledLanguage.all(in: disk.servicesFolders).map(\.tag), ["crk", "et-x-plamk", "kl", "se"])
    }

    func testReadsTheUsersFolderAndThenTheSystems() {
        XCTAssertEqual(
            ServicesFolder.all.map(\.path),
            [NSHomeDirectory() + "/Library/Services", "/Library/Services"]
        )
    }

    func testTheUsersOwnCopyWins() throws {
        try disk.install("speller.drb", at: "/Library/Services/no.divvun.proofing.se.bundle/Contents/Resources/se.drb")
        let own = try disk.install("speller.drb", at: "\(NSHomeDirectory())/Library/Services/no.divvun.proofing.se.bundle/Contents/Resources/se.drb")
        XCTAssertEqual(installed().map(\.url.standardizedFileURL), [own.standardizedFileURL])
    }

    func testLeavesOtherBundlesAlone() throws {
        for path in [
            // Not a proofing bundle's name.
            "/Library/Services/se.bundle/Contents/Resources/se.drb",
            "/Library/Services/com.example.proofing.se.bundle/Contents/Resources/se.drb",
            "/Library/Services/no.divvun.proofing.se.bundle.old/Contents/Resources/se.drb",
            // Not where a proofing bundle has its archive.
            "/Library/Services/no.divvun.proofing.se.bundle/Contents/se.drb",
            "/Library/Services/no.divvun.proofing.se.bundle/Contents/Resources/old/se.drb",
            "/Library/Services/se.drb",
            // Inside something else.
            "/Library/Services/Other.service/Contents/no.divvun.proofing.se.bundle/Contents/Resources/se.drb",
        ] {
            try disk.install("speller.drb", at: path)
        }
        XCTAssertEqual(installed(), [])
        XCTAssertEqual(InstalledLanguage.all(in: disk.servicesFolders), [])
    }

    func testLeavesOutAnArchiveThatIsStillBeingCopied() throws {
        let archive = disk.on("/Library/Services/no.divvun.proofing.se.bundle/Contents/Resources/se.drb")
        XCTAssertNoThrow(try FileManager.default.createDirectory(at: archive.deletingLastPathComponent(), withIntermediateDirectories: true))
        XCTAssertEqual(installed(), [], "a bundle with no archive in it yet")

        let whole = try Data(contentsOf: TestDisk.fixture("speller.drb"))
        for length in [0, 1, whole.count / 2, whole.count - 1] {
            try whole.prefix(length).write(to: archive)
            XCTAssertEqual(installed(), [], "\(length) of \(whole.count) bytes")
        }
        try whole.write(to: archive)
        XCTAssertEqual(installed().map(\.tag), ["se"])
    }

    func testAnInstallThatFailsHalfwayLeavesTheOtherCopyInUse() throws {
        let system = try disk.install("speller.drb", at: "/Library/Services/no.divvun.proofing.se.bundle/Contents/Resources/se.drb")
        let own = try disk.install("speller.drb", at: "\(NSHomeDirectory())/Library/Services/no.divvun.proofing.se.bundle/Contents/Resources/se.drb")
        try Data(contentsOf: own).prefix(100).write(to: own)
        XCTAssertEqual(installed().map(\.url.standardizedFileURL), [system.standardizedFileURL])
    }

    func testReadsWhatTheArchiveSaysOfItself() throws {
        try disk.install("speller.drb", at: "/Library/Services/no.divvun.proofing.se.bundle/Contents/Resources/se.drb")
        try disk.install("broken-grammar.drb", at: "/Library/Services/no.divvun.proofing.kl.bundle/Contents/Resources/kl.drb")
        XCTAssertEqual(installed().map(\.mayCheckGrammar), [true, false])
    }

    /// The variants that ship, each a language of its own. macOS asks for them
    /// as the Info.plist spells them, which is as their archives are named.
    func testEachSpellerVariantIsALanguageUnderItsExactName() throws {
        let packages = [
            "crk": ["crk", "crk-Cans", "crk-x-macron"],
            "cwd": ["cwd", "cwd-x-cmro"],
            "fkv": ["fkv", "fkv-x-Jok", "fkv-x-Por", "fkv-x-Var"],
            "nn": ["nn", "nn-Runr"],
            "qya": ["qya", "qya-Latn", "qya-Teng"],
            "tt": ["tt", "tt-Latn"],
            "tlh": ["tlh", "tlh-Piqd"],
            "xwo": ["xwo", "xwo-Mong"],
            "et-x-plamk": ["et-x-plamk"],
        ]
        for (tag, names) in packages { try disk.installProofingBundle(tag, archives: names) }
        let languages = InstalledLanguage.all(in: disk.servicesFolders)
        let names = packages.values.flatMap { $0 }
        XCTAssertEqual(languages.count, names.count)
        for name in names {
            let serving = languages.filter { $0.names.contains(name) }
            XCTAssertEqual(serving.map(\.bundle?.url.lastPathComponent), ["\(name).drb"], name)
        }
    }

    func testAnswersToATagThatIsNotInCanonicalForm() throws {
        try disk.installProofingBundle("kpv-x-old", archives: ["kpv-x-old"])
        try disk.installProofingBundle("smj", archives: ["smj-no"], offering: ["smj-No"])
        let languages = InstalledLanguage.all(in: disk.servicesFolders)
        XCTAssertEqual(languages.map(\.tag), ["kv-x-old", "smj-NO"])
        XCTAssertEqual(languages.map(\.names), [["kpv-x-old", "kv-x-old"], ["smj-no", "smj-NO", "smj-No"]])
    }

    func testTheMainArchiveServesWhatHasNoneOfItsOwn() throws {
        try disk.installProofingBundle("fkv", archives: ["fkv", "fkv-x-Jok"], offering: ["fkv", "fkv-x-Jok", "fkv-NO"])
        try disk.installProofingBundle("smj", archives: ["smj"], offering: ["smj", "smj-SE", "smj-NO"])
        let languages = InstalledLanguage.all(in: disk.servicesFolders)
        XCTAssertEqual(languages.map(\.tag), ["fkv", "fkv-x-jok", "smj"])
        XCTAssertEqual(languages.map(\.names), [["fkv", "fkv-NO"], ["fkv-x-Jok", "fkv-x-jok"], ["smj", "smj-SE", "smj-NO"]])
    }

    func testAVariantThatIsStillBeingCopiedIsNotServedByAnother() throws {
        try disk.installProofingBundle("crk", archives: ["crk", "crk-Cans"])
        try Data(count: 10).write(to: disk.on("/Library/Services/no.divvun.proofing.crk.bundle/Contents/Resources/crk-Cans.drb"))
        let languages = InstalledLanguage.all(in: disk.servicesFolders)
        XCTAssertEqual(languages.map(\.names), [["crk"]])
    }

    func testARegionsOwnBundleComesBeforeOneThatOffersItToo() throws {
        try disk.installProofingBundle("smj", archives: ["smj"], offering: ["smj", "smj-SE", "smj-NO"])
        try disk.installProofingBundle("smj-NO", archives: ["smj-NO"])
        let languages = InstalledLanguage.all(in: disk.servicesFolders)
        XCTAssertEqual(languages.map(\.names), [["smj", "smj-SE"], ["smj-NO"]])
    }

    func testFindsTheOldSpellersThatMacOSOffersInOurName() throws {
        try disk.installOldSpeller("sma")
        try disk.installOldSpeller("sv", vendor: "Someone")
        try disk.install("old.bhfst", at: "/Library/Services/fo.bundle/Contents/Resources/fo.bhfst")
        let languages = InstalledLanguage.all(in: disk.servicesFolders)
        XCTAssertEqual(languages.map(\.tag), ["sma"])
        XCTAssertNil(languages.first?.bundle)
        XCTAssertNotNil(languages.first?.oldSpeller)
    }

    func testALanguageWithBothKeepsBothUnderEveryName() throws {
        try disk.installOldSpeller("sme")
        try disk.installProofingBundle("se", archives: ["se"])
        let languages = InstalledLanguage.all(in: disk.servicesFolders)
        XCTAssertEqual(languages.map(\.tag), ["se"])
        XCTAssertEqual(languages.first?.names, ["se", "sme"])
        XCTAssertNotNil(languages.first?.bundle)
        XCTAssertNotNil(languages.first?.oldSpeller)
    }
}
