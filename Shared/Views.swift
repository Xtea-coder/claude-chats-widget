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

extension EnvironmentValues {
    /// Set only when drawing pictures: freezes the running timers at this second and leaves out links.
    @Entry var pictureSecond: Int?
}

private let mono = Font.system(size: 12, design: .monospaced)

// MARK: - Motion

/// Animation frames. Each is a font from Tools/make-fonts.py whose digits 0-9 are pictures.
enum Frames: String {
    case spark = "ClaudeChats Spark", pulse = "ClaudeChats Pulse", square = "ClaudeChats Square"

    var still: Int { self == .spark ? 4 : 0 }
}

/// Widgets get no continuous animation, but the system redraws a running timer every second. Showing only the timer's
/// last digit in a font of pictures plays them at one frame a second.
private struct Motion: View {
    let frames: Frames
    let size: CGFloat
    let color: Color
    /// Nil keeps the picture still.
    let since: Date?
    @Environment(\.pictureSecond) private var pictureSecond
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let since, !reduceMotion, pictureSecond == nil {
                Text(since, style: .timer)
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .multilineTextAlignment(.trailing)
                    .frame(width: size * 10, alignment: .trailing)
            } else {
                Text(verbatim: "\((since == nil || reduceMotion ? nil : pictureSecond.map { $0 % 10 }) ?? frames.still)")
            }
        }
        .font(.custom(frames.rawValue, fixedSize: size))
        .foregroundStyle(color)
        .lineLimit(1)
        .frame(width: size, height: size, alignment: .trailing)
        .clipped()
        .accessibilityHidden(true)
    }
}

/// Counts every second while the chat works; otherwise says how long ago it changed.
struct Elapsed: View {
    let chat: Chat
    let now: Date
    let palette: Palette
    @Environment(\.pictureSecond) private var pictureSecond

    var body: some View {
        Group {
            if chat.state != .working {
                Text(Format.elapsed(since: chat.since, now: now)).contentTransition(.numericText())
            } else if let pictureSecond {
                let seconds = Int(now.timeIntervalSince(chat.since)) + pictureSecond
                Text(verbatim: String(format: "%d:%02d", seconds / 60, seconds % 60))
            } else {
                Text(chat.since, style: .timer).multilineTextAlignment(.trailing).frame(width: width, alignment: .trailing)
            }
        }
        .foregroundStyle(palette.muted)
    }

    /// A timer takes all the width it is offered, so it gets just enough: 12:34, 1:02:34 or 10:02:34.
    private var width: CGFloat {
        let minutes = now.timeIntervalSince(chat.since) / 60
        return minutes < 58 ? 38 : minutes < 598 ? 52 : 68
    }
}

// MARK: - Parts

/// Stands in for the green dot when the system is asked not to rely on color.
struct Checkmark: View {
    let color: Color
    var body: some View {
        Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(color).frame(width: 7, height: 7)
    }
}

/// Marks a chat that runs in the cloud and not on this Mac.
struct CloudMark: View {
    let chat: Chat
    let palette: Palette
    var body: some View {
        if chat.cloudSession != nil {
            Image(systemName: "cloud").font(.system(size: 9)).foregroundStyle(palette.muted).accessibilityLabel(Text("in the cloud"))
        }
    }
}

private struct Dot: View {
    let chat: Chat
    let palette: Palette
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor
    var body: some View {
        Group {
            switch chat.state {
            case .waiting: Motion(frames: .pulse, size: 12, color: palette.waiting, since: chat.since)
            case .free: Circle().strokeBorder(palette.muted, lineWidth: 1)
            case .done where withoutColor: Checkmark(color: palette.color(.done))
            case .working, .done: Circle().fill(palette.color(chat.state))
            }
        }
        .frame(width: 7, height: 7)
    }
}

struct Elbow: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: rect.minX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        }
    }
}

/// One square per step, the current one blinking. Long plans are scaled down so the bar never pushes the text out.
private struct Squares: View {
    let step, total: Int
    let since: Date
    let palette: Palette
    private let limit = 8

    var body: some View {
        let shown = min(total, limit)
        let current = total <= limit ? step : max(1, Int((Double(step) / Double(total) * Double(limit)).rounded(.down)))
        HStack(spacing: 3) {
            ForEach(1...max(shown, 1), id: \.self) { i in
                if i == current {
                    Motion(frames: .square, size: 12, color: palette.square, since: since)
                        .frame(width: 7, height: 7).offset(y: -0.25)
                } else {
                    Rectangle().fill(i < current ? palette.square : palette.line).frame(width: 7, height: 7)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Text("Step \(step) of \(total)"))
    }
}

/// Opens the chat. A widget cannot react to the mouse, so the arrow inside is what says "click me".
private struct ChatLink<Content: View>: View {
    let chat: Chat
    @ViewBuilder let content: Content
    @Environment(\.pictureSecond) private var pictureSecond

    var body: some View {
        let area = content.lineLimit(1).contentShape(Rectangle())
        if let link = chat.link, pictureSecond == nil {
            // The hand cursor is a request: whether the system honors it in a widget is not documented.
            Link(destination: link) { area }.pointerStyle(.link)
        } else {
            area
        }
    }
}

/// Keeps its place when the chat runs in a terminal and has nothing to open, so the times stay in one column.
private struct Arrow: View {
    let chat: Chat
    let palette: Palette
    var body: some View {
        Text(verbatim: "›")
            .foregroundStyle(chat.state == .waiting ? palette.waiting : palette.muted)
            .opacity(chat.link == nil ? 0 : 1)
            .accessibilityHidden(true)
    }
}

private struct Message: View {
    let text: LocalizedStringKey
    let palette: Palette
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Motion(frames: .spark, size: 16, color: palette.clay, since: nil)
                Text(verbatim: "Claude Code").fontWeight(.medium).foregroundStyle(palette.text)
            }
            Text(text).foregroundStyle(palette.secondary)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct StaleNote: View {
    let date: Date
    let palette: Palette
    var body: some View {
        Text("data from \(date.formatted(.dateTime.hour().minute()))").foregroundStyle(palette.muted)
    }
}

// MARK: - Widget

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
                    Message(text: "No open chats", palette: palette)
                } else if size == .large {
                    ViewThatFits(in: .vertical) {
                        TreeView(snapshot: snapshot, now: now, stale: stale, palette: palette, limit: 5)
                        TreeView(snapshot: snapshot, now: now, stale: stale, palette: palette, limit: 4)
                    }
                } else {
                    MediumView(snapshot: snapshot, now: now, stale: stale, palette: palette)
                }
            } else {
                Message(text: "Open the Claude Chats app so the widget gets its data", palette: palette)
            }
        }
        .font(mono)
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(.smooth(duration: 0.6), value: snapshot?.chats)
    }
}

private struct TreeView: View {
    let snapshot: Snapshot
    let now: Date
    let stale: Date?
    let palette: Palette
    let limit: Int

    var body: some View {
        let hidden = snapshot.chats.dropFirst(limit)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Motion(frames: .spark, size: 16, color: palette.clay, since: snapshot.workingSince).padding(.leading, -2)
                Text(verbatim: "Claude Code").fontWeight(.medium).foregroundStyle(palette.text)
                Spacer(minLength: 8)
                Text(Format.chats(snapshot.chats.count)).foregroundStyle(palette.muted).contentTransition(.numericText())
            }
            Rectangle().fill(palette.line).frame(height: 1).padding(.vertical, 10)
            VStack(alignment: .leading, spacing: 15) {
                ForEach(snapshot.chats.prefix(limit)) { chat in
                    ChatLink(chat: chat) { row(chat) }
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            Spacer(minLength: stale != nil || !hidden.isEmpty ? 8 : 0)
            footer(hidden)
        }
        .lineLimit(1)
    }

    private func row(_ chat: Chat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Dot(chat: chat, palette: palette)
                Text(chat.name).fontWeight(.medium).foregroundStyle(palette.text)
                CloudMark(chat: chat, palette: palette)
                Spacer(minLength: 6)
                Elapsed(chat: chat, now: now, palette: palette)
                Arrow(chat: chat, palette: palette)
            }
            HStack(spacing: 8) {
                Elbow().stroke(palette.muted, lineWidth: 1).frame(width: 7, height: 8).padding(.leading, 3).offset(y: -3)
                if chat.state == .working, let step = chat.step, let total = chat.total {
                    Squares(step: step, total: total, since: chat.since, palette: palette)
                }
                Text(chat.line)
                    .foregroundStyle(chat.state == .working ? palette.secondary : palette.color(chat.state))
                    .id(chat.line)
                    .transition(.push(from: .bottom))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(chat.unspokenState)
    }

    @ViewBuilder private func footer(_ hidden: ArraySlice<Chat>) -> some View {
        if let stale {
            StaleNote(date: stale, palette: palette)
        } else if !hidden.isEmpty {
            HStack(spacing: 8) {
                Circle().strokeBorder(palette.muted, lineWidth: 1).frame(width: 7, height: 7)
                Text(hidden.allSatisfy { $0.state == .free } ? Format.moreIdle(hidden.count) : Format.moreChats(hidden.count))
                    .foregroundStyle(palette.muted)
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
            ChatLink(chat: focus) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) {
                        Motion(frames: .spark, size: 16, color: palette.color(focus.state), since: focus.state == .working ? focus.since : nil)
                            .padding(.leading, -2)
                        Text(focus.line).foregroundStyle(palette.color(focus.state)).id(focus.line).transition(.push(from: .bottom))
                        Spacer(minLength: 6)
                        Elapsed(chat: focus, now: now, palette: palette)
                        Arrow(chat: focus, palette: palette)
                    }
                    HStack(spacing: 8) {
                        Text(focus.name).fontWeight(.medium).foregroundStyle(palette.text)
                        CloudMark(chat: focus, palette: palette)
                        Spacer(minLength: 6)
                        if focus.state == .working, let step = focus.step, let total = focus.total {
                            Squares(step: step, total: total, since: focus.since, palette: palette)
                        }
                    }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityValue(focus.unspokenState)
            .id(focus.id)
            .transition(.opacity)
            Spacer(minLength: 0)
            if let other {
                ChatLink(chat: other) { box(other) }
                    .id(other.id)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                Spacer(minLength: 0).frame(maxHeight: 9)
            }
            counters
        }
        .lineLimit(1)
    }

    private func box(_ chat: Chat) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: ">").foregroundStyle(palette.color(chat.state))
            Text(chat.name).foregroundStyle(palette.text)
            CloudMark(chat: chat, palette: palette)
            Spacer(minLength: 8)
            Text(chat.state.short).foregroundStyle(palette.color(chat.state)).fixedSize()
            Arrow(chat: chat, palette: palette)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(chat.state == .waiting ? palette.waiting : palette.line, lineWidth: 1))
    }

    @ViewBuilder private var counters: some View {
        if let stale {
            StaleNote(date: stale, palette: palette)
        } else {
            HStack(spacing: 14) {
                ForEach([ChatState.waiting, .working, .done, .free], id: \.self) { state in
                    let count = snapshot.count(state)
                    if count > (state == .waiting ? 1 : 0) {
                        Text(Format.count(count, state)).foregroundStyle(palette.color(state)).contentTransition(.numericText())
                    }
                }
            }
        }
    }
}

// MARK: - Words

extension ChatState {
    var short: LocalizedStringKey {
        switch self {
        case .waiting: "waiting"
        case .working: "working"
        case .done: "done"
        case .free: "idle"
        }
    }
}

extension Chat {
    var name: String { title.isEmpty ? String(localized: "Untitled") : title }

    var line: String {
        switch state {
        case .waiting where need == .failure: detail.map { String(localized: "Error: \($0)") } ?? String(localized: "Stopped with an error")
        case .waiting: String(localized: "Waiting: \(detail ?? needText)")
        case .working: (detail ?? String(localized: "Working")) + "…"
        case .done: detail ?? String(localized: "Reply is ready")
        case .free: String(localized: "Idle")
        }
    }

    /// For VoiceOver: the state, where only the color of the line tells it.
    var unspokenState: Text {
        detail != nil && (state == .working || state == .done) ? Text(state.short) : Text(verbatim: "")
    }

    private var needText: String {
        switch need {
        case .permission: String(localized: "needs permission")
        case .planReview: String(localized: "review the plan")
        case .answer, .failure, nil: String(localized: "needs your answer")
        }
    }
}

extension Snapshot {
    /// Runs the header's spark while any chat works.
    var workingSince: Date? { chats.first { $0.state == .working }?.since }

    static func sample(now: Date = .now) -> Snapshot {
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60 - 10) }
        let session = "local_00000000-0000-0000-0000-000000000000"
        return Snapshot(generatedAt: now, chats: [
            Chat(id: "1", title: String(localized: "Export the report to Excel"), state: .waiting,
                 detail: String(localized: "which date format?"), since: ago(2), appSession: session),
            Chat(id: "2", title: String(localized: "Sign in with an SMS code"), state: .working,
                 detail: String(localized: "Running the tests"), step: 3, total: 5, since: ago(12), appSession: session),
            Chat(id: "3", title: String(localized: "Speed up client search"), state: .working,
                 detail: String(localized: "Reading the logs"), step: 1, total: 4, since: ago(1), appSession: session),
            Chat(id: "4", title: String(localized: "Calendar bug"), state: .done,
                 detail: String(localized: "Done, PR is open"), since: ago(8), appSession: session),
            Chat(id: "5", title: String(localized: "Landing page copy"), state: .free, since: ago(180), appSession: session),
            Chat(id: "6", title: String(localized: "Update dependencies"), state: .free, since: ago(300), appSession: session),
        ])
    }
}
