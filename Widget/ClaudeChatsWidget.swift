import os
import SwiftUI
import WidgetKit

private let log = Logger(subsystem: "io.github.xtea-coder.claudechats", category: "widget")

struct ChatsEntry: TimelineEntry {
    let date: Date
    let loadedAt: Date
    let snapshot: Snapshot?
}

struct ChatsProvider: TimelineProvider {
    func placeholder(in context: Context) -> ChatsEntry {
        ChatsEntry(date: .now, loadedAt: .now, snapshot: .sample())
    }

    func getSnapshot(in context: Context, completion: @escaping (ChatsEntry) -> Void) {
        completion(ChatsEntry(date: .now, loadedAt: .now, snapshot: context.isPreview ? .sample() : SnapshotFile.read()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ChatsEntry>) -> Void) {
        let now = Date.now
        let snapshot = SnapshotFile.read()
        if NSFont(name: Frames.spark.rawValue, size: 12) == nil { log.error("animation fonts are not registered") }
        log.notice("timeline: \(snapshot?.chats.count ?? -1) chats, data age \(snapshot.map { now.timeIntervalSince($0.generatedAt) } ?? -1, format: .fixed(precision: 1))s")
        // One entry a minute keeps the elapsed times moving without a reload.
        let entries = (0..<30).map { ChatsEntry(date: now.addingTimeInterval(Double($0) * 60), loadedAt: now, snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(15 * 60))))
    }
}

struct ChatsWidgetView: View {
    let entry: ChatsEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ChatsView(snapshot: entry.snapshot, now: entry.date, loadedAt: entry.loadedAt, size: family == .systemLarge ? .large : .medium)
            .containerBackground(for: .widget) { Palette.current(scheme).background }
    }
}

@main
struct ClaudeChatsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ClaudeChats", provider: ChatsProvider()) { ChatsWidgetView(entry: $0) }
            .configurationDisplayName("Claude Chats")
            .description("Statuses and steps of your open Claude Code chats.")
            .supportedFamilies([.systemLarge, .systemMedium])
            .contentMarginsDisabled()
    }
}
