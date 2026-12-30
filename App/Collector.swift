import Foundation

/// Reads the chats Claude Code has open on this Mac. Read-only, and nothing leaves the machine.
final class Collector {
    private let home: URL
    /// Sessions in this folder are the app's own.
    private let ignored: String
    private var known: [String: Session] = [:]
    private var transcripts: [String: Transcript] = [:]
    private var records: [String: (modified: Date, record: AppRecord)] = [:]
    private var recordPaths: [String: URL] = [:]

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser, ignoring folder: URL = SnapshotFile.cloudFolder) {
        self.home = home
        ignored = Self.path(folder)
    }

    private struct Session: Decodable {
        var pid: Int32
        var procStart: String?
        var sessionId: String
        var cwd: String?
        var name: String?
        var status: String?
        var waitingFor: String?
        var hostSessionId: String?
        var promptedAt: Double?
        var statusUpdatedAt: Double?
        var startedAt: Double?
    }

    private struct AppRecord: Decodable {
        var title: String?
        var isArchived: Bool?
        var lastTurnEdgeAt: Double?
        var lastFocusedAt: Double?
        var lastTurnStopped: Bool?
        var lastTurnCutShort: Bool?
    }

    func collect(now: Date = .now) -> [Chat] {
        let folder = home.appending(path: ".claude/sessions")
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        var read: [String: Session] = [:]
        for file in files where file.pathExtension == "json" {
            // A file caught half-written keeps what it said a moment ago.
            read[file.lastPathComponent] = (try? JSONDecoder().decode(Session.self, from: Data(contentsOf: file))) ?? known[file.lastPathComponent]
        }
        known = read
        // One chat can be open in two terminals; the one that changed last speaks for it.
        var live: [String: (session: Session, started: Date)] = [:]
        for session in read.values where Self.isFileName(session.sessionId) && session.cwd.map({ Self.path(URL(fileURLWithPath: $0)) }) != ignored {
            guard let started = Self.processStart(session) else { continue }
            if let other = live[session.sessionId]?.session, other.statusUpdatedAt ?? 0 >= session.statusUpdatedAt ?? 0 { continue }
            live[session.sessionId] = (session, started)
        }
        transcripts = transcripts.filter { live[$0.key] != nil }
        return live.values.compactMap { chat($0.session, started: $0.started, now: now) }.sorted(by: Chat.comesFirst)
    }

    /// When the chat's process started. Nil if it is gone, or if its number now belongs to another program.
    private static func processStart(_ session: Session) -> Date? {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride, query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, session.pid]
        guard session.pid > 0, sysctl(&query, 4, &info, &size, nil, 0) == 0, size > 0,
              info.kp_eproc.e_ucred.cr_uid == getuid() else { return nil }
        let start = Date(timeIntervalSince1970: Double(info.kp_proc.p_un.__p_starttime.tv_sec))
        if let text = session.procStart?.split(separator: " ").joined(separator: " "), let recorded = startFormat.date(from: text) {
            // Seen in UTC so far. In case some version writes local time, a difference of a whole time zone is no difference.
            let gap = abs(recorded.timeIntervalSince(start)), odd = gap.truncatingRemainder(dividingBy: 900)
            if gap > 14 * 3600 + 2 || min(odd, 900 - odd) > 2 { return nil }
        }
        return start
    }

    private static let startFormat: DateFormatter = {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = .gmt
        format.dateFormat = "EEE MMM d HH:mm:ss yyyy"
        return format
    }()

    private func chat(_ session: Session, started: Date, now: Date) -> Chat? {
        let appSession = session.hostSessionId.flatMap { Chat.isAppSession($0) ? $0 : nil }
        let record = appSession.flatMap(appRecord)
        if record?.isArchived == true { return nil }
        let transcript = transcript(session)
        transcript?.refresh()

        let title = Self.oneLine(session.name ?? record?.title)
            ?? session.cwd.map { URL(fileURLWithPath: $0).lastPathComponent } ?? ""
        let changed = Self.date(session.statusUpdatedAt) ?? Self.date(session.startedAt) ?? started
        let prompted = Self.date(session.promptedAt)
        let question = transcript?.openQuestion(after: prompted)
        var chat = Chat(id: session.sessionId, title: title, state: .free, since: changed,
                        appSession: appSession)

        if session.status == "waiting" || question != nil {
            chat.state = .waiting
            switch question {
            case .text(let question): chat.detail = Self.oneLine(question)
            case .planReview: chat.need = .planReview
            case .answer: chat.need = .answer
            case nil: chat.need = session.waitingFor?.localizedCaseInsensitiveContains("permission") == true ? .permission : .answer
            }
        } else if session.status == "busy" {
            chat.state = .working
            chat.since = prompted ?? changed
            // A plan finished before the last message belongs to the previous task.
            if let transcript, case let steps = transcript.steps, !steps.isEmpty,
               transcript.stepsAt >= prompted ?? .distantPast || steps.contains(where: { $0.status != "completed" }) {
                let current = steps.firstIndex { $0.status == "in_progress" }
                    ?? steps.firstIndex { $0.status != "completed" } ?? steps.count - 1
                chat.detail = Self.oneLine(steps[current].text)
                chat.step = min(steps.count(where: { $0.status == "completed" }) + 1, steps.count)
                chat.total = steps.count
            }
        } else if prompted != nil || record?.lastTurnEdgeAt != nil { // Otherwise nothing has been asked here yet.
            let outcome = transcript?.outcome.flatMap { $0.at >= prompted ?? .distantPast ? $0 : nil }
            let interrupted = record?.lastTurnStopped == true || record?.lastTurnCutShort == true
            let finished = Self.date(record?.lastTurnEdgeAt) ?? changed
            let unread = finished > (Self.date(record?.lastFocusedAt) ?? .distantFuture)
            if let outcome, outcome.blocked, let ask = Self.oneLine(outcome.ask) {
                chat.state = .waiting
                chat.detail = ask
            } else if !interrupted, unread || now.timeIntervalSince(finished) < 3600 {
                chat.state = .done
                chat.detail = Self.firstSentence(outcome?.recap)
            }
            chat.since = finished
        }
        return chat
    }

    private func transcript(_ session: Session) -> Transcript? {
        if let known = transcripts[session.sessionId] { return known }
        let projects = home.appending(path: ".claude/projects")
        let folders = (try? FileManager.default.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil)) ?? []
        guard let url = folders.lazy.map({ $0.appending(path: "\(session.sessionId).jsonl") })
            .first(where: { FileManager.default.fileExists(atPath: $0.path) }) else { return nil }
        let transcript = Transcript(url: url)
        transcripts[session.sessionId] = transcript
        return transcript
    }

    private func appRecord(_ id: String) -> AppRecord? {
        guard let url = recordPaths[id] ?? findRecord(id) else { return nil }
        recordPaths[id] = url
        let modified = (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate]) as? Date
        guard let modified else { recordPaths[id] = nil; return nil }
        if let known = records[id], known.modified == modified { return known.record }
        guard let record = try? JSONDecoder().decode(AppRecord.self, from: Data(contentsOf: url)) else { return records[id]?.record }
        records[id] = (modified, record)
        return record
    }

    private func findRecord(_ id: String) -> URL? {
        let files = FileManager.default
        let store = home.appending(path: "Library/Application Support/Claude/claude-code-sessions")
        for account in (try? files.contentsOfDirectory(at: store, includingPropertiesForKeys: nil)) ?? [] {
            for organization in (try? files.contentsOfDirectory(at: account, includingPropertiesForKeys: nil)) ?? [] {
                let url = organization.appending(path: "\(id).json")
                if files.fileExists(atPath: url.path) { return url }
            }
        }
        return nil
    }

    private static func path(_ folder: URL) -> String { folder.resolvingSymlinksInPath().path }

    /// Ids become parts of paths, so nothing like "../" may get through.
    private static func isFileName(_ id: String) -> Bool { id.wholeMatch(of: #/[A-Za-z0-9_-]{1,100}/#) != nil }

    /// Nil for anything outside 1970–2100: such a number is damage, not a date.
    private static func date(_ milliseconds: Double?) -> Date? {
        milliseconds.flatMap { (0...4_102_444_800_000).contains($0) ? Date(timeIntervalSince1970: $0 / 1000) : nil }
    }

    static func oneLine(_ text: String?) -> String? {
        guard let text else { return nil }
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.isEmpty ? nil : String(line.prefix(120))
    }

    private static func firstSentence(_ text: String?) -> String? {
        guard let line = oneLine(text) else { return nil }
        guard let end = line.range(of: #"[.!?](?=\s)"#, options: .regularExpression) else { return line }
        return String(line[..<end.lowerBound])
    }
}
