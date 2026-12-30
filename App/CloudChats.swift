import Foundation

/// Asks Claude Code for the account's cloud chats. Claude Code signs in by itself, so this app never sees the login.
/// It is asked for the list only: no model runs and nothing is changed.
enum CloudChats {
    enum Failure: Error, Equatable {
        case noClaude, signedOut, unsupported, noAnswer
        /// With the sentence Claude Code gives for a person to read.
        case refused(String)
    }

    /// A chat with nothing new for this long is no longer "open". One that waits for the user stays, whatever its age.
    static let forgottenAfter: TimeInterval = 24 * 3600
    /// The machine of a new chat starts within this time, or something is wrong with it. The Claude app waits as long.
    static let startsWithin: TimeInterval = 600

    static func fetch(now: Date = .now) throws -> [Chat] {
        guard let claude = executable() else { throw Failure.noClaude }
        try FileManager.default.createDirectory(at: SnapshotFile.cloudFolder, withIntermediateDirectories: true)
        return chats(try ask(claude, in: SnapshotFile.cloudFolder), now: now)
    }

    // MARK: The list

    static func chats(_ rows: [[String: Any]], now: Date) -> [Chat] { rows.compactMap { chat($0, now: now) } }

    private static func chat(_ row: [String: Any], now: Date) -> Chat? {
        // "bridge" is Remote Control: such a chat runs on a computer, and if on this one, it is in the list already.
        guard let id = row["id"] as? String, Chat.isCloudSession(id), let place = row["environment_kind"] as? String, place != "bridge" else { return nil }
        let words = ["status", "lifecycle_status", "worker_status"].compactMap { row[$0] as? String }
        if words.contains("archived") { return nil }
        let starting = words.contains("pending")
        guard let changed = date(row["last_event_at"]) ?? date(row["updated_at"]) ?? date(row["created_at"]) else { return nil }

        var chat = Chat(id: id, title: Collector.oneLine(row["title"] as? String) ?? "", state: .free, since: changed, cloudSession: id)
        let summary = row["summary"] as? [String: Any] ?? [:], outcome = summary["status_category"] as? String
        if words.contains("requires_action") {
            chat.state = .waiting
            chat.need = .answer
        } else if words.contains("running") || starting && now.timeIntervalSince(changed) < startsWithin {
            chat.state = .working
        } else if date(row["completed_at"]) ?? .distantPast >= changed {
            // The user has marked it as completed.
        } else if outcome == "need_input" || outcome == "blocked" {
            chat.state = .waiting
            chat.detail = Collector.oneLine(summary["needs_action"] as? String)
            chat.need = .answer
        } else if outcome == "failed" || words.contains("failed") {
            chat.state = .waiting
            chat.detail = Collector.oneLine(summary["status_detail"] as? String)
            chat.need = .failure
        } else if !starting, row["unread"] as? Bool == true || now.timeIntervalSince(changed) < 3600 {
            chat.state = .done
            chat.detail = Collector.oneLine(summary["status_detail"] as? String)
        }
        if chat.state == .done || chat.state == .free || chat.need == .failure, now.timeIntervalSince(changed) > forgottenAfter { return nil }
        return chat
    }

    /// The service does not say when a turn began, only when something last happened in it. Keeping the first answer lets
    /// the time run on, and spares the widget a redraw every minute.
    static func keepingStarts(_ chats: [Chat], from previous: [Chat]) -> [Chat] {
        chats.map { chat in
            guard chat.state == .working, let before = previous.first(where: { $0.id == chat.id && $0.state == .working }) else { return chat }
            var chat = chat
            chat.since = min(chat.since, before.since)
            return chat
        }
    }

    private static func date(_ value: Any?) -> Date? {
        guard let text = value as? String else { return nil }
        let style = Date.ISO8601FormatStyle.iso8601.year().month().day()
        return (try? Date(text, strategy: style.time(includingFractionalSeconds: true))) ?? (try? Date(text, strategy: style.time(includingFractionalSeconds: false)))
    }

    // MARK: Claude Code

    /// The user's own Claude Code if there is one, otherwise the copy that the Claude app keeps for itself.
    static func executable(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                           shared: [String] = ["/opt/homebrew/bin/claude", "/usr/local/bin/claude"]) -> URL? {
        let files = FileManager.default
        func inside(_ folder: URL) -> [URL] { (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] }
        func changed(_ url: URL) -> Date { (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
        let own = [home.appending(path: ".local/bin/claude")] + shared.map { URL(fileURLWithPath: $0) }
        if let found = own.first(where: { files.isExecutableFile(atPath: $0.path) }) { return found }
        return ["claude-code", "claude-code-fixed"]
            .flatMap { inside(home.appending(path: "Library/Application Support/Claude/\($0)")) }
            .flatMap { [$0] + inside($0) }
            .map { $0.appending(path: "claude.app/Contents/MacOS/claude") }
            .filter { files.isExecutableFile(atPath: $0.path) }
            .max { changed($0) < changed($1) }
    }

    /// Without the user's settings, so none of their hooks and MCP servers start once a minute.
    private static let arguments = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                                    "--no-session-persistence", "--strict-mcp-config", "--setting-sources", ""]

    private static var environment: [String: String] {
        let passed = ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "HTTPS_PROXY", "HTTP_PROXY", "NO_PROXY", "NODE_EXTRA_CA_CERTS"]
        var result = ProcessInfo.processInfo.environment.filter { passed.contains($0.key) }
        result["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        result["DISABLE_AUTOUPDATER"] = "1" // It would be cut off halfway.
        return result
    }

    /// Starts Claude Code, asks for the list and lets it go. Blocks for a second or so, `timeout` at most.
    static func ask(_ claude: URL, in folder: URL, timeout: TimeInterval = 20) throws -> [[String: Any]] {
        let process = Process(), input = Pipe(), output = Pipe(), ended = DispatchSemaphore(value: 0)
        process.executableURL = claude
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = folder
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { _ in ended.signal() }
        let writing = input.fileHandleForWriting, reading = output.fileHandleForReading
        // Otherwise writing to a program that has already quit would end this one.
        _ = fcntl(writing.fileDescriptor, F_SETNOSIGPIPE, 1)
        guard (try? process.run()) != nil else { throw Failure.noClaude }
        defer {
            try? writing.close() // The sign for it to quit.
            if ended.wait(timeout: .now() + 2) == .timedOut {
                process.terminate()
                if ended.wait(timeout: .now() + 2) == .timedOut { kill(process.processIdentifier, SIGKILL) }
            }
        }
        try? writing.write(contentsOf: Data((#"{"type":"control_request","request_id":"list","request":{"subtype":"list_cloud_sessions"}}"# + "\n").utf8))

        let deadline = ContinuousClock.now + .seconds(timeout)
        var rest = Data(), chunk = [UInt8](repeating: 0, count: 1 << 16)
        while true {
            let left = ContinuousClock.now.duration(to: deadline) / .milliseconds(1)
            var waiting = pollfd(fd: reading.fileDescriptor, events: Int16(POLLIN), revents: 0)
            guard left > 0, poll(&waiting, 1, Int32(min(left.rounded(.up), 60_000))) > 0 else { throw Failure.noAnswer }
            let count = read(reading.fileDescriptor, &chunk, chunk.count)
            guard count > 0 else { throw Failure.noAnswer }
            rest.append(contentsOf: chunk[..<count])
            while let end = rest.firstIndex(of: UInt8(ascii: "\n")) {
                let line = rest[..<end]
                rest = Data(rest[(end + 1)...])
                if let rows = try answer(line) { return rows }
            }
        }
    }

    /// Nil for a line about something else.
    private static func answer(_ line: Data) throws -> [[String: Any]]? {
        guard let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any], message["type"] as? String == "control_response",
              let response = message["response"] as? [String: Any], response["request_id"] as? String == "list" else { return nil }
        guard response["subtype"] as? String == "success", let answer = response["response"] as? [String: Any] else { throw Failure.unsupported }
        if let rows = answer["sessions"] as? [[String: Any]] { return rows }
        switch answer["reason"] as? String {
        case "not_signed_in": throw Failure.signedOut
        case "temporarily_unavailable": throw Failure.noAnswer
        default: throw (answer["message"] as? String).flatMap { $0.isEmpty ? nil : Failure.refused($0) } ?? .noAnswer
        }
    }
}
