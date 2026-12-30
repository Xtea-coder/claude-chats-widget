import SwiftUI

/// Claude Code's spark drawn as a shape, for places where it moves smoothly or becomes the menu bar icon.
struct SparkShape: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) / 2
        var arm = Path()
        arm.move(to: CGPoint(x: 0.14 * radius, y: -0.04 * radius))
        arm.addLine(to: CGPoint(x: 0.83 * radius, y: -0.17 * radius))
        arm.addArc(center: CGPoint(x: 0.83 * radius, y: 0), radius: 0.17 * radius, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
        arm.addLine(to: CGPoint(x: 0.14 * radius, y: 0.04 * radius))
        arm.closeSubpath()
        var spark = Path(ellipseIn: CGRect(x: -0.16 * radius, y: -0.16 * radius, width: 0.32 * radius, height: 0.32 * radius))
        for i in 0..<6 {
            spark.addPath(arm, transform: CGAffineTransform(rotationAngle: .pi / 2 + .pi / 3 * CGFloat(i)))
        }
        return spark.applying(CGAffineTransform(translationX: rect.midX, y: rect.midY))
    }
}

/// Runs only while the panel is on screen, so a hidden panel costs nothing.
private struct Smooth<Content: View>: View {
    let running: Bool
    @ViewBuilder let content: (_ seconds: Double) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if running && !reduceMotion {
            TimelineView(.animation(minimumInterval: 1 / 30)) { content($0.date.timeIntervalSinceReferenceDate) }
        } else {
            content(0)
        }
    }
}

struct PanelView: View {
    static let width: CGFloat = 344
    /// Room around the panel for its shadow; the window is this much larger on every side.
    static let margin: CGFloat = 16
    private static let headerHeight: CGFloat = 45, rowHeight: CGFloat = 50, noteHeight: CGFloat = 46, inset: CGFloat = 8

    static func height(chats: Int, failure: Bool = false) -> CGFloat {
        headerHeight + 1 + (failure ? noteHeight : 0) + rowHeight * CGFloat(max(chats, 1)) + inset * 2
    }

    let chats: [Chat]
    let failure: String?
    let shown: Bool
    @Binding var selected: Chat.ID?
    var scrollsToSelected = false
    let open: (Chat) -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor

    var body: some View {
        let palette = Palette.current(scheme)
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        VStack(spacing: 0) {
            header(palette)
            Rectangle().fill(palette.line).frame(height: 1).padding(.horizontal, 16)
            if let failure {
                note(Text("The widget did not get its data: \(failure)"), palette).frame(height: Self.noteHeight)
            }
            if chats.isEmpty {
                note(Text("No open chats"), palette)
            } else {
                TimelineView(.everyMinute) { minute in
                    ScrollViewReader { list in
                        ScrollView {
                            VStack(spacing: 0) {
                                ForEach(chats) { row($0, now: max(minute.date, .now), palette) }
                            }
                            .padding(Self.inset)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .onChange(of: selected) { if scrollsToSelected, let selected { list.scrollTo(selected) } }
                    }
                }
            }
        }
        .font(.system(size: 12, design: .monospaced))
        .lineLimit(1)
        .background(shape.fill(palette.background))
        .overlay(shape.strokeBorder(palette.line, lineWidth: 1))
        .clipShape(shape)
        .shadow(color: .black.opacity(0.28), radius: 9, y: 4)
        .padding(Self.margin)
        .offset(x: shown || reduceMotion ? 0 : Self.width + Self.margin * 2)
        .opacity(shown || !reduceMotion ? 1 : 0)
        .animation(.smooth(duration: 0.35), value: chats)
        // The mouse does not "leave" a row when the panel slides away from under it.
        .onChange(of: shown) { selected = nil }
    }

    private func header(_ palette: Palette) -> some View {
        HStack(spacing: 8) {
            Smooth(running: shown && chats.contains { $0.state == .working }) { seconds in
                SparkShape().fill(palette.clay)
                    .frame(width: 15, height: 15)
                    .scaleEffect(0.8 + 0.2 * cos(seconds * 2.6))
                    .rotationEffect(.degrees(seconds.truncatingRemainder(dividingBy: 6) * 60))
            }
            Text(verbatim: "Claude Code").fontWeight(.medium).foregroundStyle(palette.text)
            Spacer(minLength: 8)
            Text(Format.chats(chats.count)).foregroundStyle(palette.muted)
        }
        .padding(.horizontal, 16)
        .frame(height: Self.headerHeight)
    }

    private func note(_ text: Text, _ palette: Palette) -> some View {
        text.foregroundStyle(palette.secondary).lineLimit(2)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder private func row(_ chat: Chat, now: Date, _ palette: Palette) -> some View {
        if chat.link == nil {
            content(chat, now: now, lit: false, palette)
        } else {
            let lit = selected == chat.id
            Button { open(chat) } label: {
                content(chat, now: now, lit: lit, palette)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(lit ? palette.hover : .clear))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointerStyle(.link)
            .onHover { inside in
                withAnimation(.easeOut(duration: 0.12)) {
                    if inside { selected = chat.id } else if selected == chat.id { selected = nil }
                }
            }
        }
    }

    private func content(_ chat: Chat, now: Date, lit: Bool, _ palette: Palette) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                dot(chat, palette)
                Text(chat.name).fontWeight(.medium).foregroundStyle(palette.text)
                CloudMark(chat: chat, palette: palette)
                Spacer(minLength: 6)
                Elapsed(chat: chat, now: now, palette: palette)
                Text(verbatim: "›")
                    .foregroundStyle(chat.state == .waiting ? palette.waiting : palette.text)
                    .opacity(lit ? 1 : 0)
                    .offset(x: lit ? 2 : -3)
            }
            HStack(spacing: 8) {
                Elbow().stroke(palette.muted, lineWidth: 1).frame(width: 7, height: 8).padding(.leading, 3).offset(y: -3)
                if chat.state == .working, let step = chat.step, let total = chat.total { squares(step, total, palette) }
                Text(chat.line).foregroundStyle(chat.state == .working ? palette.secondary : palette.color(chat.state))
            }
        }
        .padding(.horizontal, 8)
        .frame(height: Self.rowHeight)
        .accessibilityElement(children: .combine)
        .accessibilityValue(chat.unspokenState)
    }

    @ViewBuilder private func dot(_ chat: Chat, _ palette: Palette) -> some View {
        switch chat.state {
        case .free: Circle().strokeBorder(palette.muted, lineWidth: 1).frame(width: 7, height: 7)
        case .done where withoutColor: Checkmark(color: palette.color(.done))
        case .working, .done: Circle().fill(palette.color(chat.state)).frame(width: 7, height: 7)
        case .waiting:
            Smooth(running: shown) { seconds in
                let wave = seconds.truncatingRemainder(dividingBy: 1.6) / 1.6
                Circle().fill(palette.waiting).frame(width: 7, height: 7)
                    .background(Circle().stroke(palette.waiting, lineWidth: 1).scaleEffect(1 + wave).opacity(seconds == 0 ? 0 : 1 - wave))
            }
        }
    }

    private func squares(_ step: Int, _ total: Int, _ palette: Palette) -> some View {
        let shown = min(total, 8)
        let current = total <= 8 ? step : max(1, step * 8 / total)
        return HStack(spacing: 3) {
            ForEach(1...max(shown, 1), id: \.self) { i in
                if i == current {
                    Smooth(running: self.shown) { seconds in
                        Rectangle().fill(palette.square).frame(width: 7, height: 7).opacity(0.65 + 0.35 * cos(seconds * 4))
                    }
                } else {
                    Rectangle().fill(i < current ? palette.square : palette.pending).frame(width: 7, height: 7)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Text("Step \(step) of \(total)"))
    }
}

extension Palette {
    var hover: Color { background == Palette.dark.background ? .hex(0x363532) : .hex(0xECE9DD) }
    /// Steps still to do, visible on the highlighted row too.
    var pending: Color { background == Palette.dark.background ? .hex(0x4C4A45) : .hex(0xD5D2C4) }
}
