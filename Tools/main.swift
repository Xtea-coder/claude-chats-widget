import AppKit
import SwiftUI

// Renders the widget views to PNG with made-up chats: `render <folder>`. `--live` draws the real ones instead,
// `--dump` prints their states without titles.
if CommandLine.arguments.contains("--dump") {
    let started = Date()
    let collector = Collector()
    let chats = collector.collect()
    let first = Date().timeIntervalSince(started)
    let again = Date()
    _ = collector.collect()
    for c in chats {
        print(c.state.rawValue, "step", c.step ?? 0, "/", c.total ?? 0, "detail", c.detail?.count ?? 0, "chars, since",
              Format.elapsed(since: c.since, now: .now), "link", c.link != nil)
    }
    print(String(format: "first pass %.2fs, next pass %.3fs", first, Date().timeIntervalSince(again)))
    exit(0)
}

@MainActor func save(_ view: some View, _ name: String, to folder: String, scale: CGFloat = 2) {
    let renderer = ImageRenderer(content: view)
    renderer.scale = scale
    let image = NSBitmapImageRep(cgImage: renderer.cgImage!)
    try! image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: folder + "/" + name + ".png"))
}

@MainActor func sheet(_ snapshot: Snapshot, _ sizes: [ChatsView.Size]) -> some View {
    let now = Date()
    return HStack(alignment: .top, spacing: 24) {
        ForEach([ColorScheme.dark, .light], id: \.self) { scheme in
            VStack(spacing: 24) {
                ForEach(sizes, id: \.self) { size in
                    ChatsView(snapshot: snapshot, now: now, loadedAt: now, size: size)
                        .frame(width: 344, height: size == .large ? 360 : 164)
                        .background(Palette.current(scheme).background)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .environment(\.colorScheme, scheme)
                }
            }
        }
    }
    .padding(32)
    .background(Color.hex(0xCFC8B8))
}

struct AppIcon: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 70) {
            Text("\u{273B}\u{FE0E}").font(.system(size: 400)).foregroundStyle(Palette.dark.square).frame(height: 300)
            HStack(spacing: 40) {
                ForEach(0..<5, id: \.self) { i in
                    Rectangle().fill(i < 3 ? Palette.dark.square : Color.hex(0x4A4843)).frame(width: 84, height: 84)
                }
            }
        }
        .frame(width: 824, height: 824)
        .background(Palette.dark.background)
        .clipShape(RoundedRectangle(cornerRadius: 185, style: .continuous))
        .frame(width: 1024, height: 1024)
    }
}

MainActor.assumeIsolated {
    let folder = CommandLine.arguments[1]
    if CommandLine.arguments.contains("--live") {
        // ImageRenderer cannot draw links, so they are dropped here. Never publish this picture: it shows real chats.
        let chats = Collector().collect().map { chat in var chat = chat; chat.appSession = nil; return chat }
        save(sheet(Snapshot(generatedAt: .now, chats: chats), [.large, .medium]), "live", to: folder)
    } else {
        save(sheet(.sample(), [.large]), "tree", to: folder)
        save(sheet(.sample(), [.medium]), "medium", to: folder)
        save(AppIcon(), "icon", to: folder, scale: 1)
    }
}
