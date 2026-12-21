import CoreServices
import Foundation

/// Watches folders, and all that is in them, for changes. Calls back once a
/// change has settled: an installer writes a bundle file by file.
final class BundlesWatcher {
    private let folders: [URL]
    private let settling: TimeInterval
    private let onChange: () -> Void
    private var stream: FSEventStreamRef?
    private var pending: DispatchWorkItem?

    init(folders: [URL], settling: TimeInterval = 2, onChange: @escaping () -> Void) {
        self.folders = folders
        self.settling = settling
        self.onChange = onChange
    }

    deinit { stop() }

    func start() {
        guard stream == nil else { return }

        // The stream does not keep the watcher alive: `deinit` stops it.
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            Unmanaged<BundlesWatcher>.fromOpaque(info!).takeUnretainedValue().changed()
        }
        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            folders.map(Self.realPath) as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.5,
            UInt32(kFSEventStreamCreateFlagFileEvents)
        ) else {
            log.error("Cannot watch the Services folders; changes need a restart")
            return
        }
        FSEventStreamSetDispatchQueue(stream, DispatchQueue.main)
        FSEventStreamStart(stream)
        self.stream = stream
    }

    func stop() {
        pending?.cancel()
        guard let stream = stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    /// `folder` with the symlinks on the way to it resolved, though it may not be
    /// there itself yet. Through a symlink, FSEvents would not see it be made.
    private static func realPath(of folder: URL) -> String {
        if let path = realpath(folder.path, nil) {
            defer { free(path) }
            return String(cString: path)
        }
        let parent = folder.deletingLastPathComponent()
        return parent.path == folder.path ? folder.path : "\(realPath(of: parent))/\(folder.lastPathComponent)"
    }

    private func changed() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.onChange() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + settling, execute: work)
    }
}
