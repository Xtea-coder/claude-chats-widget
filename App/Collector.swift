import Foundation

/// Reads the chats Claude Code has open on this Mac. Read-only, and nothing leaves the machine.
final class Collector {
    private let home = FileManager.default.homeDirectoryForCurrentUser
    private var transcripts: [String: Transcript] = [:]
    private var records: [String: (modified: Date, record: AppRecord)] = [:]
    private var recordPaths: [String: URL] = [:]

    private struct Session: Decodable {
        var pid: Int32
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
    }

    func collect(now: Date = .now) -> [Chat] {
        let folder = home.appending(path: ".claude/sessions")
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let sessions = files.filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(Session.self, from: Data(contentsOf: $0)) }
            .filter { kill($0.pid, 0) == 0 || errno == EPERM }
        let live = Set(sessions.map(\.sessionId))
        transcripts = transcripts.filter { live.contains($0.key) }
        return sessions.compactMap { chat($0, now: now) }.sorted {
            ($0.state.order, -$0.since.timeIntervalSince1970, $0.id) < ($1.state.order, -$1.since.timeIntervalSince1970, $1.id)
        }
    }

    private func chat(_ session: Session, now: Date) -> Chat? {
        let record = session.hostSessionId.flatMap(appRecord)
        if record?.isArchived == true { return nil }
        let transcript = transcript(session)
        transcript?.refresh()

        let title = Self.oneLine(session.name ?? record?.title)
            ?? session.cwd.map { URL(fileURLWithPath: $0).lastPathComponent } ?? ""
        let changed = Self.date(session.statusUpdatedAt ?? session.startedAt) ?? now
        var chat = Chat(id: session.sessionId, title: title, state: .free, since: changed,
                        appSession: session.hostSessionId.flatMap { $0.hasPrefix("local_") ? $0 : nil })

        if session.status == "waiting" || transcript?.openQuestion != nil {
            chat.state = .waiting
            switch transcript?.openQuestion {
            case .text(let question): chat.detail = Self.oneLine(question)
            case .planReview: chat.need = .planReview
            case .answer: chat.need = .answer
            case nil: chat.need = session.waitingFor?.localizedCaseInsensitiveContains("permission") == true ? .permission : .answer
            }
        } else if session.status == "busy" {
            chat.state = .working
            chat.since = Self.date(session.promptedAt) ?? changed
            if let steps = transcript?.steps, !steps.isEmpty {
                let current = steps.firstIndex { $0.status == "in_progress" }
                    ?? steps.firstIndex { $0.status != "completed" } ?? steps.count - 1
                chat.detail = Self.oneLine(steps[current].text)
                chat.step = min(steps.count(where: { $0.status == "completed" }) + 1, steps.count)
                chat.total = steps.count
            }
        } else {
            let prompted = Self.date(session.promptedAt) ?? .distantPast
            let outcome = transcript?.outcome.flatMap { $0.at >= prompted ? $0 : nil }
            let finished = Self.date(record?.lastTurnEdgeAt) ?? changed
            let unread = finished > (Self.date(record?.lastFocusedAt) ?? .distantFuture)
            if let outcome, outcome.blocked, let ask = Self.oneLine(outcome.ask) {
                chat.state = .waiting
                chat.detail = ask
            } else if unread || now.timeIntervalSince(finished) < 3600 {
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

    private static func date(_ milliseconds: Double?) -> Date? {
        milliseconds.map { Date(timeIntervalSince1970: $0 / 1000) }
    }

    private static func oneLine(_ text: String?) -> String? {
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
