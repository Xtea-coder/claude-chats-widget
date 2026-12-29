import Foundation

enum ChatState: String, Codable {
    case waiting, working, done, free

    var order: Int {
        switch self {
        case .waiting: 0
        case .working: 1
        case .done: 2
        case .free: 3
        }
    }
}

struct Chat: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var state: ChatState
    /// Current step, the question for the user, or the outcome of the last turn.
    var detail: String?
    /// 1-based number of the current step, and how many there are.
    var step: Int?
    var total: Int?
    var since: Date
    /// The desktop app's session id; nil for a chat that runs in a terminal.
    var appSession: String?

    var link: URL? {
        appSession.flatMap { URL(string: "claudechats://open/\($0)") }
    }
}

struct Snapshot: Codable {
    var generatedAt: Date
    var chats: [Chat]

    func count(_ state: ChatState) -> Int { chats.filter { $0.state == state }.count }
}

enum SnapshotFile {
    /// The widget is sandboxed, so `NSHomeDirectory()` there is its container. Both sides need the real home.
    static var directory: URL {
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home).appending(path: "Library/Application Support/ClaudeChats", directoryHint: .isDirectory)
    }

    static var url: URL { directory.appending(path: "snapshot.json") }

    static func read() -> Snapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    static func write(_ snapshot: Snapshot) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
    }
}

enum Format {
    static func elapsed(since: Date, now: Date) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(since) / 60))
        switch minutes {
        case 0: return "сейчас"
        case ..<60: return "\(minutes)м"
        case ..<1440: return "\(minutes / 60)ч"
        default: return "\(minutes / 1440)д"
        }
    }

    static func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        let tens = n % 100, units = n % 10
        if (11...14).contains(tens) { return many }
        if units == 1 { return one }
        return (2...4).contains(units) ? few : many
    }

    static func free(_ n: Int) -> String { "\(n) \(plural(n, "свободен", "свободны", "свободны"))" }
    static func done(_ n: Int) -> String { "\(n) \(plural(n, "готов", "готовы", "готовы"))" }
    static func waiting(_ n: Int) -> String { "\(n) \(plural(n, "ждёт", "ждут", "ждут"))" }
    static func chats(_ n: Int) -> String { "\(n) \(plural(n, "чат", "чата", "чатов"))" }
}
