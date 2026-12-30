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

/// What a waiting chat needs when there is no question text to show. The widget puts it into words in its own language.
enum ChatNeed: String, Codable {
    case answer, permission, planReview
    /// The last turn failed; the detail, if any, says how.
    case failure
}

struct Chat: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var state: ChatState
    /// Current step, the question for the user, or the outcome of the last turn.
    var detail: String?
    var need: ChatNeed?
    /// 1-based number of the current step, and how many there are.
    var step: Int?
    var total: Int?
    var since: Date
    /// The desktop app's session id; nil for a chat that runs in a terminal.
    var appSession: String?
    /// The session id of a chat that runs in the cloud.
    var cloudSession: String?

    var session: String? { appSession ?? cloudSession }

    var link: URL? {
        session.flatMap { URL(string: "claudechats://open/\($0)") }
    }

    /// The only forms of session id that are ever put into a link or taken from one.
    static func isAppSession(_ id: String) -> Bool { id.wholeMatch(of: #/local_[0-9a-f-]{36}/#) != nil }
    static func isCloudSession(_ id: String) -> Bool { id.wholeMatch(of: #/session_[0-9A-Za-z]{10,60}/#) != nil }

    /// Those that wait for the user come first, then the latest.
    static func comesFirst(_ a: Chat, _ b: Chat) -> Bool {
        (a.state.order, -a.since.timeIntervalSince1970, a.id) < (b.state.order, -b.since.timeIntervalSince1970, b.id)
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

    /// Where Claude Code is started to ask it for the cloud chats. Its own session there is not a chat of the user's.
    static var cloudFolder: URL { directory.appending(path: "cloud", directoryHint: .isDirectory) }

    static func read() -> Snapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    /// Titles and questions are private: like Claude Code's own files, the summary is for this user only.
    static func write(_ snapshot: Snapshot, to directory: URL = directory) throws {
        let files = FileManager.default, url = directory.appending(path: "snapshot.json")
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        try JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

enum Format {
    static func elapsed(since: Date, now: Date) -> String {
        // Clamped first: converting an absurd date to Int would crash.
        let minutes = Int(min(max(0, now.timeIntervalSince(since) / 60), 1e9))
        switch minutes {
        case 0: return String(localized: "now")
        case ..<60: return String(localized: "\(minutes)m")
        case ..<1440: return String(localized: "\(minutes / 60)h")
        default: return String(localized: "\(minutes / 1440)d")
        }
    }

    static func chats(_ n: Int) -> String { String(localized: "\(n) chats") }
    static func moreIdle(_ n: Int) -> String { String(localized: "\(n) more idle") }
    static func moreChats(_ n: Int) -> String { String(localized: "\(n) more chats") }

    static func count(_ n: Int, _ state: ChatState) -> String {
        switch state {
        case .waiting: String(localized: "\(n) waiting")
        case .working: String(localized: "\(n) working")
        case .done: String(localized: "\(n) done")
        case .free: String(localized: "\(n) idle")
        }
    }
}
