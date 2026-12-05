import Dispatch
import Foundation

public actor RemoteEditWatcher {
    private struct WatchSession {
        let url: URL
        var source: DispatchSourceFileSystemObject
        var fileDescriptor: Int32
        var debounceTask: Task<Void, Never>?
        let onSave: @Sendable (URL) async -> Void
    }

    private var sessions: [String: WatchSession] = [:]
    private let queue = DispatchQueue(label: "com.ftpbeam.remote-edit-watcher")

    public init() {}

    public func watch(
        localURL: URL,
        onSave: @escaping @Sendable (URL) async -> Void
    ) throws {
        let key = localURL.path
        stopWatching(localURL: localURL)

        let fd = open(key, O_EVTONLY)
        guard fd >= 0 else {
            throw FileSystemError.fileNotFound(key)
        }

        let source = makeSource(fd: fd, url: localURL, key: key)
        sessions[key] = WatchSession(
            url: localURL,
            source: source,
            fileDescriptor: fd,
            debounceTask: nil,
            onSave: onSave
        )
        source.resume()
    }

    public func stopWatching(localURL: URL) {
        let key = localURL.path
        guard let existing = sessions.removeValue(forKey: key) else { return }
        existing.debounceTask?.cancel()
        existing.source.cancel()
    }

    public func stopAll() {
        for (_, session) in sessions {
            session.debounceTask?.cancel()
            session.source.cancel()
        }
        sessions.removeAll()
    }

    private func makeSource(fd: Int32, url: URL, key: String) -> DispatchSourceFileSystemObject {
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .attrib, .extend],
            queue: queue
        )

        source.setEventHandler { [weak self] in
            let flags = source.data
            Task { await self?.handleEvent(forKey: key, flags: flags) }
        }

        source.setCancelHandler {
            close(fd)
        }

        return source
    }

    private func handleEvent(forKey key: String, flags: DispatchSource.FileSystemEvent) {
        guard var session = sessions[key] else { return }

        // Atomic saves (VS Code, TextEdit, etc.) replace the inode via rename/delete.
        // Re-attach the file descriptor to the path when available.
        if flags.contains(.rename) || flags.contains(.delete) {
            session.source.cancel()
            let url = session.url
            let newFD = open(key, O_EVTONLY)
            if newFD >= 0 {
                let newSource = makeSource(fd: newFD, url: url, key: key)
                session.fileDescriptor = newFD
                session.source = newSource
                sessions[key] = session
                newSource.resume()
            } else {
                sessions.removeValue(forKey: key)
                return
            }
        }

        session.debounceTask?.cancel()
        let url = session.url
        let onSave = session.onSave
        session.debounceTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await onSave(url)
        }
        sessions[key] = session
    }
}
