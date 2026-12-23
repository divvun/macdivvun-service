import Foundation
import OSLog

/// A bundle's default pipeline, which finds a text's grammar errors, and its
/// misspellings besides.
///
/// It can take hundreds of megabytes and some seconds to load. So it is loaded
/// when it is first needed, and let go of when it has not been for a while.
final class TextChecker {
    private let bundle: ProofingBundle
    private let open: (ProofingBundle) throws -> TextCheckStart
    private let idleLimit: TimeInterval
    private let lock = NSLock()
    // All below is only touched with the lock held.
    private var ignored: Set<String>
    private var start: TextCheckStart?
    private var isUnusable = false
    private var check: TextCheck?
    private var last: Checked<TextError>?
    private var lettingGo: DispatchWorkItem?

    init(
        _ bundle: ProofingBundle, ignoring: Set<String>, idleLimit: TimeInterval,
        open: @escaping (ProofingBundle) throws -> TextCheckStart
    ) {
        self.bundle = bundle
        self.open = open
        self.idleLimit = idleLimit
        ignored = ignoring
    }

    deinit { lettingGo?.cancel() }

    /// Whether the pipeline loads, which this does if nothing has yet.
    var isUsable: Bool { lock.withLock { load() != nil } }

    /// None, if the pipeline does not load, or fails on the text.
    func errors(in text: String) throws -> [TextError] {
        try lock.withLock {
            if text.isEmpty { return [] }
            if let known = last?.findings(in: text) { return known }
            guard let start = load() else { return [] }
            let check = try self.check ?? start(ignored)
            self.check = check
            let errors: [TextError]
            do {
                let length = (text as NSString).length
                errors = try check(text)
                    .filter { $0.range.length > 0 && NSMaxRange($0.range) <= length }
                    .sorted { $0.range.location < $1.range.location }
            } catch {
                log.error("\(self.bundle.tag, privacy: .public): the default pipeline failed on a text, so is loaded again for the next: \(error.localizedDescription, privacy: .private)")
                letGo()
                errors = []
            }
            last = Checked(text: text, findings: errors, range: \.range)
            return errors
        }
    }

    func ignore(_ errors: Set<String>) {
        lock.withLock {
            if errors == ignored { return }
            ignored = errors
            check = nil
            last = nil
        }
    }

    private func load() -> TextCheckStart? {
        if start == nil, !isUnusable {
            do {
                start = try open(bundle)
            } catch {
                isUnusable = true
                log.error("\(self.bundle.tag, privacy: .public): grammar checking is off, as the default pipeline of \(self.bundle.url.path, privacy: .public) does not load: \(error.localizedDescription, privacy: .public)")
            }
        }
        if start != nil { stayUntilIdle() }
        return start
    }

    /// Every pipeline started from a bundle has the same threads, and one that
    /// died with a text answers none after it. So the bundle goes too.
    private func letGo() {
        start = nil
        check = nil
    }

    private func stayUntilIdle() {
        lettingGo?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.lock.withLock { self.letGo() }
        }
        lettingGo = work
        DispatchQueue.global().asyncAfter(deadline: .now() + idleLimit, execute: work)
    }
}
