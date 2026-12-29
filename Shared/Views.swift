import SwiftUI

struct Palette {
    let background, text, secondary, muted, line, clay, square, waiting, done: Color

    static let dark = Palette(background: .hex(0x262624), text: .hex(0xF5F4EE), secondary: .hex(0xB8B5A9),
                              muted: .hex(0x96938A), line: .hex(0x3B3A36), clay: .hex(0xE08A6B),
                              square: .hex(0xD97757), waiting: .hex(0xB1B9F9), done: .hex(0x8CC58F))
    static let light = Palette(background: .hex(0xFAF9F5), text: .hex(0x1F1E1D), secondary: .hex(0x5E5D59),
                               muted: .hex(0x73716A), line: .hex(0xE3E1D7), clay: .hex(0xAD4F2D),
                               square: .hex(0xD97757), waiting: .hex(0x4A55C9), done: .hex(0x2C7A39))

    static func current(_ scheme: ColorScheme) -> Palette { scheme == .dark ? dark : light }

    func color(_ state: ChatState) -> Color {
        switch state {
        case .waiting: waiting
        case .working: clay
        case .done: done
        case .free: muted
        }
    }
}

extension Color {
    static func hex(_ value: UInt32) -> Color {
        Color(.sRGB, red: Double(value >> 16 & 0xFF) / 255, green: Double(value >> 8 & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}

private let mono = Font.system(size: 12, design: .monospaced)

private struct Spark: View {
    let color: Color
    var body: some View {
        Text("\u{273B}\u{FE0E}").font(.system(size: 15)).foregroundStyle(color).accessibilityHidden(true)
    }
}

private struct Dot: View {
    let state: ChatState
    let palette: Palette
    var body: some View {
        Group {
            if state == .free { Circle().strokeBorder(palette.muted, lineWidth: 1) } else { Circle().fill(palette.color(state)) }
        }
        .frame(width: 7, height: 7)
    }
}

private struct Elbow: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: rect.minX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        }
    }
}

/// One square per step; long plans are scaled down so the bar never pushes the text out.
private struct Squares: View {
    let step, total: Int
    let palette: Palette
    private let limit = 8

    var body: some View {
        let shown = min(total, limit)
        let filled = total <= limit ? step : max(1, Int((Double(step) / Double(total) * Double(limit)).rounded(.down)))
        HStack(spacing: 3) {
            ForEach(0..<shown, id: \.self) { i in
                Rectangle().fill(i < filled ? palette.square : palette.line).frame(width: 7, height: 7)
            }
        }
        .accessibilityLabel("Шаг \(step) из \(total)")
    }
}

private struct MaybeLink<Content: View>: View {
    let url: URL?
    @ViewBuilder let content: Content
    var body: some View {
        if let url { Link(destination: url) { content.lineLimit(1) } } else { content.lineLimit(1) }
    }
}

private struct Message: View {
    let text: String
    let palette: Palette
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Spark(color: palette.clay)
                Text("Claude Code").fontWeight(.medium).foregroundStyle(palette.text)
            }
            Text(text).foregroundStyle(palette.secondary)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ChatsView: View {
    enum Size { case medium, large }

    let snapshot: Snapshot?
    let now: Date
    /// When the snapshot was read. Later entries of one timeline reuse it, so its age is judged at this moment.
    let loadedAt: Date
    let size: Size
    @Environment(\.colorScheme) private var scheme

    /// The collector stamps the file every minute, so an old stamp means it is not running.
    static let staleAfter: TimeInterval = 5 * 60

    var body: some View {
        let palette = Palette.current(scheme)
        Group {
            if let snapshot {
                let stale = loadedAt.timeIntervalSince(snapshot.generatedAt) > Self.staleAfter ? snapshot.generatedAt : nil
                if snapshot.chats.isEmpty {
                    Message(text: "Нет открытых чатов", palette: palette)
                } else if size == .large {
                    TreeView(snapshot: snapshot, now: now, stale: stale, palette: palette)
                } else {
                    MediumView(snapshot: snapshot, now: now, stale: stale, palette: palette)
                }
            } else {
                Message(text: "Откройте приложение «Чаты Claude», чтобы виджет получил данные", palette: palette)
            }
        }
        .font(mono)
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private func staleText(_ date: Date) -> String {
    "данные от \(date.formatted(.dateTime.hour().minute()))"
}

private struct TreeView: View {
    let snapshot: Snapshot
    let now: Date
    let stale: Date?
    let palette: Palette
    private let limit = 4

    var body: some View {
        let shown = snapshot.chats.prefix(limit)
        let hidden = snapshot.chats.dropFirst(limit)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Spark(color: palette.clay)
                Text("Claude Code").fontWeight(.medium).foregroundStyle(palette.text)
                Spacer(minLength: 8)
                Text(Format.chats(snapshot.chats.count)).foregroundStyle(palette.muted)
            }
            Rectangle().fill(palette.line).frame(height: 1).padding(.vertical, 11)
            VStack(alignment: .leading, spacing: 17) {
                ForEach(shown) { chat in MaybeLink(url: chat.link) { row(chat) } }
            }
            Spacer(minLength: 0)
            footer(hidden)
        }
        .lineLimit(1)
    }

    private func row(_ chat: Chat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Dot(state: chat.state, palette: palette)
                Text(chat.title).fontWeight(.medium).foregroundStyle(palette.text)
                Spacer(minLength: 8)
                Text(Format.elapsed(since: chat.since, now: now)).foregroundStyle(palette.muted)
            }
            HStack(spacing: 8) {
                Elbow().stroke(palette.muted, lineWidth: 1).frame(width: 7, height: 8).padding(.leading, 3).offset(y: -3)
                if chat.state == .working, let step = chat.step, let total = chat.total {
                    Squares(step: step, total: total, palette: palette)
                }
                Text(chat.line).foregroundStyle(chat.state == .working ? palette.secondary : palette.color(chat.state))
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func footer(_ hidden: ArraySlice<Chat>) -> some View {
        if let stale {
            Text(staleText(stale)).foregroundStyle(palette.muted)
        } else if !hidden.isEmpty {
            let allFree = hidden.allSatisfy { $0.state == .free }
            HStack(spacing: 8) {
                Dot(state: .free, palette: palette)
                Text("ещё " + (allFree ? Format.free(hidden.count) : Format.chats(hidden.count))).foregroundStyle(palette.muted)
            }
        }
    }
}

private struct MediumView: View {
    let snapshot: Snapshot
    let now: Date
    let stale: Date?
    let palette: Palette

    var body: some View {
        let focus = snapshot.chats.first { $0.state == .working } ?? snapshot.chats[0]
        let other = snapshot.chats.first { $0.id != focus.id && $0.state != .free }
        VStack(alignment: .leading, spacing: 0) {
            MaybeLink(url: focus.link) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Spark(color: palette.color(focus.state))
                        Text(focus.line).foregroundStyle(palette.color(focus.state))
                        Spacer(minLength: 8)
                        Text(Format.elapsed(since: focus.since, now: now)).foregroundStyle(palette.muted)
                    }
                    HStack(spacing: 8) {
                        Text(focus.title).fontWeight(.medium).foregroundStyle(palette.text)
                        Spacer(minLength: 8)
                        if focus.state == .working, let step = focus.step, let total = focus.total {
                            Squares(step: step, total: total, palette: palette)
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            Spacer(minLength: 0)
            if let other {
                MaybeLink(url: other.link) { box(other) }
                Spacer(minLength: 0).frame(maxHeight: 9)
            }
            counters
        }
        .lineLimit(1)
    }

    private func box(_ chat: Chat) -> some View {
        HStack(spacing: 8) {
            Text(">").foregroundStyle(palette.color(chat.state))
            Text(chat.title).foregroundStyle(palette.text)
            Spacer(minLength: 8)
            Text(chat.state.short).foregroundStyle(palette.color(chat.state)).fixedSize()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(chat.state == .waiting ? palette.waiting : palette.line, lineWidth: 1))
        .contentShape(Rectangle())
    }

    @ViewBuilder private var counters: some View {
        if let stale {
            Text(staleText(stale)).foregroundStyle(palette.muted)
        } else {
            let waiting = snapshot.count(.waiting), working = snapshot.count(.working)
            let done = snapshot.count(.done), free = snapshot.count(.free)
            HStack(spacing: 14) {
                if waiting > 1 { Text(Format.waiting(waiting)).foregroundStyle(palette.waiting) }
                if working > 0 { Text("\(working) в работе").foregroundStyle(palette.clay) }
                if done > 0 { Text(Format.done(done)).foregroundStyle(palette.done) }
                if free > 0 { Text(Format.free(free)).foregroundStyle(palette.muted) }
            }
        }
    }
}

extension ChatState {
    var short: String {
        switch self {
        case .waiting: "ждёт вас"
        case .working: "в работе"
        case .done: "готово"
        case .free: "свободен"
        }
    }
}

extension Chat {
    var line: String {
        switch state {
        case .waiting: "Ждёт вас: " + (detail ?? "нужен ответ")
        case .working: (detail ?? "Работает") + "…"
        case .done: detail ?? "Ответ готов"
        case .free: "Свободен"
        }
    }
}

extension Snapshot {
    static func sample(now: Date = .now) -> Snapshot {
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60 - 5) }
        return Snapshot(generatedAt: now, chats: [
            Chat(id: "1", title: "Экспорт отчёта в Excel", state: .waiting, detail: "формат дат?", since: ago(2)),
            Chat(id: "2", title: "Вход по коду из SMS", state: .working, detail: "Запускаю тесты", step: 3, total: 5, since: ago(12)),
            Chat(id: "3", title: "Ускорить поиск клиентов", state: .working, detail: "Читаю логи", step: 1, total: 4, since: ago(1)),
            Chat(id: "4", title: "Ошибка в календаре", state: .done, detail: "Готово, PR открыт", since: ago(8)),
            Chat(id: "5", title: "Тексты для лендинга", state: .free, since: ago(180)),
            Chat(id: "6", title: "Обновить зависимости", state: .free, since: ago(300)),
        ])
    }
}
