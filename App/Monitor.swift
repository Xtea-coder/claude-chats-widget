import Foundation
import os
import WidgetKit

/// Polls the chats, writes the snapshot the widget reads and asks for a redraw when something changed.
final class Monitor: ObservableObject, @unchecked Sendable {
    @MainActor @Published private(set) var chats: [Chat] = []
    @MainActor @Published private(set) var failure: String?

    private let queue = DispatchQueue(label: "claudechats.monitor", qos: .utility)
    private let collector = Collector()
    private let log = Logger(subsystem: "io.github.xtea-coder.claudechats", category: "monitor")
    private var timer: DispatchSourceTimer?
    private var activity: NSObjectProtocol?
    private var last: [Chat]?
    private var lastFailure: String?
    /// Not a wall clock: that one can be set back.
    private var writtenAt: ContinuousClock.Instant?

    func start() {
        // Without this macOS naps a windowless app and the statuses lag by minutes.
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                         reason: "Following Claude Code chats")
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .seconds(3), leeway: .seconds(1))
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
        self.timer = timer
    }

    private func tick() {
        let chats = collector.collect()
        let changed = chats != last
        guard changed || writtenAt.map({ $0.duration(to: .now) >= .seconds(60) }) ?? true else { return }
        last = chats
        var failure: String?
        do {
            try SnapshotFile.write(Snapshot(generatedAt: .now, chats: chats))
            writtenAt = .now
        } catch {
            writtenAt = nil // Tries again on the next pass.
            failure = error.localizedDescription
            if failure != lastFailure { log.error("snapshot not written: \(error.localizedDescription, privacy: .public)") }
        }
        let news = changed || failure != lastFailure
        lastFailure = failure
        guard news else { return }
        if failure == nil {
            WidgetCenter.shared.reloadTimelines(ofKind: "ClaudeChats")
            log.notice("reload requested")
        }
        DispatchQueue.main.async { [failure] in
            self.chats = chats
            self.failure = failure
        }
    }
}
