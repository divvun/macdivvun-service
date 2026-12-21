import XCTest

/// Installs, updates and removals are taken in while the service runs.
final class WatcherTests: XCTestCase {
    func testInstallsUpdatesAndRemovalsAreSeen() throws {
        let disk = try TestDisk()
        // The folders need not be there when the service starts.
        let proofers = Proofers(folders: disk.servicesFolders, ignoredErrors: { _ in [] })
        var changed: XCTestExpectation?
        let watcher = BundlesWatcher(folders: disk.servicesFolders, settling: 0.3) {
            proofers.refresh()
            changed?.fulfill()
        }
        watcher.start()
        defer { watcher.stop() }

        func after(_ what: String, _ change: () throws -> Void) rethrows {
            let expectation = expectation(description: what)
            expectation.assertForOverFulfill = false
            changed = expectation
            try change()
            wait(for: [expectation], timeout: 10)
            changed = nil
        }

        let bundle = "/Library/Services/no.divvun.proofing.et-x-plamk.bundle"
        let archive = "\(bundle)/Contents/Resources/et-x-plamk.drb"
        try after("install") { try disk.install("broken-grammar.drb", at: archive) }
        XCTAssertEqual(proofers["et-x-plamk"]?.language.bundle?.mayCheckGrammar, true)

        try after("update") {
            try FileManager.default.removeItem(at: disk.on(bundle))
            try disk.install("speller.drb", at: archive)
        }
        XCTAssertEqual(proofers["et-x-plamk"]?.language.bundle?.mayCheckGrammar, false)

        try after("removal") { try FileManager.default.removeItem(at: disk.on(bundle)) }
        XCTAssertNil(proofers["et-x-plamk"])
    }
}
