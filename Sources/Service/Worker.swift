import Foundation

/// Does work away from the main thread, which macOS asks its questions on.
///
/// An app waits about half a second for an answer. Without one it takes the
/// whole service for gone, and every language with it. So the main thread waits
/// for less than that, and not at all while earlier work is still going on. The
/// work is finished all the same, and whoever does it keeps what it finds for
/// the next time macOS asks.
final class Worker {
    static let patience: TimeInterval = 0.35

    private let queue: DispatchQueue
    private let patience: TimeInterval
    private let lock = NSLock()
    private var isBehind = false
    private var next: DispatchWorkItem?

    init(_ name: String, patience: TimeInterval) {
        queue = DispatchQueue(label: "no.divvun.MacDivvun.\(name)", qos: .userInitiated)
        self.patience = patience
    }

    /// What `work` gives, or nil if that takes too long. Work that has not begun
    /// when more is asked for never does: only the newest question matters.
    func answer<T>(_ work: @escaping () throws -> T) throws -> T? {
        let answer = Answer<T>()
        let item = DispatchWorkItem { [self] in
            let result = Result(catching: work)
            lock.withLock {
                answer.result = result
                isBehind = false
            }
            answer.isReady.signal()
        }
        next?.cancel()
        next = item
        let isBehind = lock.withLock { self.isBehind }
        queue.async(execute: item)
        if isBehind || answer.isReady.wait(timeout: .now() + patience) == .timedOut {
            lock.withLock { self.isBehind = answer.result == nil }
        }
        return try lock.withLock { answer.result }?.get()
    }

    func later(_ work: @escaping () -> Void) {
        queue.async(execute: work)
    }

    private final class Answer<T> {
        let isReady = DispatchSemaphore(value: 0)
        var result: Result<T, Error>?
    }
}
