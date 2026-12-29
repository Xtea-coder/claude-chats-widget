import AppKit
import SwiftUI
import UniformTypeIdentifiers

// Draws the widget with made-up chats; Tools/render.sh builds and runs it once per language: `render <folder> <suffix>`.
// `--live` draws the real chats instead, `--dump` prints their states without titles, `<folder> --window` records it running,
// `<folder> <suffix> --panel` records the slide-out panel.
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

for font in Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? [] {
    CTFontManagerRegisterFontsForURL(font as CFURL, .process, nil)
}

@MainActor func picture(_ view: some View, scale: CGFloat = 2) -> CGImage {
    let renderer = ImageRenderer(content: view)
    renderer.scale = scale
    return renderer.cgImage!
}

@MainActor func save(_ frames: [CGImage], _ name: String, _ type: UTType, to folder: String, delay: Double = 1) {
    let url = URL(fileURLWithPath: "\(folder)/\(name).\(type.preferredFilenameExtension!)")
    let file = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, frames.count, nil)!
    if frames.count > 1 {
        CGImageDestinationSetProperties(file, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
    }
    for frame in frames {
        CGImageDestinationAddImage(file, frame, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
    }
    precondition(CGImageDestinationFinalize(file))
}

@MainActor func sheet(_ snapshot: Snapshot, _ sizes: [ChatsView.Size], second: Int?, now: Date) -> some View {
    HStack(alignment: .top, spacing: 24) {
        ForEach([ColorScheme.dark, .light], id: \.self) { scheme in
            VStack(spacing: 24) {
                ForEach(sizes, id: \.self) { size in
                    ChatsView(snapshot: snapshot, now: now, loadedAt: now, size: size)
                        .frame(width: 344, height: size == .large ? 344 : 164)
                        .background(Palette.current(scheme).background)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .environment(\.colorScheme, scheme)
                }
            }
        }
    }
    .environment(\.pictureSecond, second)
    .padding(32)
    .background(Color.hex(0xCFC8B8))
}

/// The slide-out panel; `hovered` is the row under the mouse.
@MainActor func panelSheet(_ snapshot: Snapshot, hovered: Chat.ID?) -> some View {
    HStack(alignment: .top, spacing: 0) {
        ForEach([ColorScheme.dark, .light], id: \.self) { scheme in
            PanelView(chats: snapshot.chats, failure: nil, shown: true, open: { _ in }, hovered: hovered)
                .id(hovered)
                .frame(width: PanelView.width + PanelView.margin * 2, height: PanelView.height(chats: snapshot.chats.count) + PanelView.margin * 2)
                .environment(\.colorScheme, scheme)
        }
    }
    .padding(16)
    .background(Color.hex(0xCFC8B8))
}

@MainActor final class Recording { var frames: [CGImage] = [] }

struct AppIcon: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 70) {
            Text(verbatim: "4").font(.custom(Frames.spark.rawValue, fixedSize: 340)).foregroundStyle(Palette.dark.square).frame(height: 300)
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
    let now = Date()
    let live = CommandLine.arguments.contains("--live")
    let snapshot = live ? Snapshot(generatedAt: now, chats: Collector().collect()) : .sample(now: now)
    if CommandLine.arguments.contains("--window") {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let window = NSWindow(contentViewController: NSHostingController(rootView: sheet(snapshot, [.large, .medium], second: nil, now: now)))
        window.title = "Claude Chats preview"
        window.orderBack(nil)
        // `--window <folder>` also saves what the window shows, once a second, to check that the timers play.
        let view = window.contentView!
        for second in 1...6 {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(second)) {
                let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
                view.cacheDisplay(in: view.bounds, to: bitmap)
                save([bitmap.cgImage!], "window-\(second)", .png, to: CommandLine.arguments[1])
                if second == 6 { exit(0) }
            }
        }
        app.run()
    }
    let folder = CommandLine.arguments[1]; let suffix = CommandLine.arguments[2]
    if CommandLine.arguments.contains("--panel") {
        precondition(!live)
        // A scrolling list is drawn only in a window, so the panel is recorded from one: the mouse goes down the first rows.
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let host = NSHostingView(rootView: panelSheet(snapshot, hovered: nil))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: .titled, backing: .buffered, defer: false)
        window.contentView = host
        window.orderBack(nil)
        let recording = Recording(), count = 48, delay = 0.1
        for frame in 0..<count {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5 + Double(frame) * delay) {
                let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
                host.cacheDisplay(in: host.bounds, to: bitmap)
                recording.frames.append(bitmap.cgImage!)
                if frame % 12 == 11 { host.rootView = panelSheet(snapshot, hovered: snapshot.chats[frame / 12].id) }
                if frame == count - 1 {
                    save(recording.frames, "panel" + suffix, .gif, to: folder, delay: delay)
                    exit(0)
                }
            }
        }
        app.run()
    }
    // The real chats must never end up in the repository, so their picture has a name of its own.
    if live {
        save([picture(sheet(snapshot, [.large, .medium], second: 4, now: now))], "live" + suffix, .png, to: folder)
    } else {
        save((4..<14).map { picture(sheet(snapshot, [.large], second: $0, now: now)) }, "tree" + suffix, .gif, to: folder)
        save((4..<14).map { picture(sheet(snapshot, [.medium], second: $0, now: now)) }, "medium" + suffix, .gif, to: folder)
        save([picture(AppIcon(), scale: 1)], "icon", .png, to: folder)
    }
}
