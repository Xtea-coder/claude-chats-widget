import Foundation
import os
import WidgetKit

/// Polls the chats, writes the snapshot the widget reads and asks for a redraw when something changed.
final class Monitor: ObservableObject, @unchecked Sendable {
    @MainActor @Published private(set) var chats: [Chat] = []
    @MainActor @Published private(set) var failure: String?
    @MainActor @Published private(set) var cloud = Cloud.off

    enum Cloud: Equatable { case off, asking, shown(Int), failed(CloudChats.Failure) }

    private let queue = DispatchQueue(label: "claudechats.monitor", qos: .utility)
    private let collector = Collector()
    private let log = Logger(subsystem: "io.github.xtea-coder.claudechats", category: "monitor")
    private var timer: DispatchSourceTimer?
    private var activity: NSObjectProtocol?
    private var last: [Chat]?
    private var lastFailure: String?
    /// Not a wall clock: that one can be set back.
    private var writtenAt: ContinuousClock.Instant?

    private static let cloudKey = "cloudChats"
    private let defaults: UserDefaults
    private let cloudQueue = DispatchQueue(label: "claudechats.cloud", qos: .utility)
    private var cloudOn = false
    private var cloudChats: [Chat] = []
    private var cloudAsking = false
    private var cloudAskedAt: ContinuousClock.Instant?
    private var cloudAnsweredAt: ContinuousClock.Instant?

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    @MainActor func start() {
        // Without this macOS naps a windowless app and the statuses lag by minutes.
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                         reason: "Following Claude Code chats")
        if defaults.bool(forKey: Self.cloudKey) { setCloud(true) }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .seconds(3), leeway: .seconds(1))
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
        self.timer = timer
    }

    /// Off until the user turns it on: it is the only thing here that makes anything go to the network.
    @MainActor func setCloud(_ on: Bool) {
        defaults.set(on, forKey: Self.cloudKey)
        cloud = on ? .asking : .off
        queue.async { [self] in
            cloudOn = on
            cloudChats = []
            cloudAskedAt = nil
            tick()
        }
    }

    /// The panel is about to be looked at, so a list from almost a minute ago will not do.
    func refreshCloud() {
        queue.async { [self] in askCloud(ifOlderThan: .seconds(10)) }
    }

    private func askCloud(ifOlderThan age: Duration) {
        guard cloudOn, !cloudAsking, cloudAskedAt.map({ $0.duration(to: .now) >= age }) ?? true else { return }
        cloudAsking = true
        cloudAskedAt = .now
        cloudQueue.async { [self] in
            let answer = Result { try CloudChats.fetch() }
            queue.async { [self] in
                cloudAsking = false
                // Turned off, or off and on again, while Claude Code was busy with the answer.
                guard cloudOn, cloudAskedAt != nil else { return }
                take(answer)
                tick()
            }
        }
    }

    private func take(_ answer: Result<[Chat], Error>) {
        let news: Cloud
        switch answer {
        case .success(let chats):
            cloudChats = CloudChats.keepingStarts(chats, from: cloudChats)
            cloudAnsweredAt = .now
            news = .shown(chats.count)
        case .failure(let error):
            // One failed try is no reason for the chats to vanish, but old statuses would mislead.
            if cloudAnsweredAt.map({ $0.duration(to: .now) > .seconds(600) }) ?? true { cloudChats = [] }
            let failure = error as? CloudChats.Failure ?? .noAnswer
            log.error("cloud chats not read: \(String(describing: failure), privacy: .public)")
            news = .failed(failure)
        }
        DispatchQueue.main.async { if self.cloud != .off, self.cloud != news { self.cloud = news } }
    }

    private func tick() {
        askCloud(ifOlderThan: .seconds(60))
        let chats = (collector.collect() + cloudChats).sorted(by: Chat.comesFirst)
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
