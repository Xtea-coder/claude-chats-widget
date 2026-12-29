import Foundation

/// Follows one chat's transcript and keeps the few facts the widget shows.
/// Transcripts reach hundreds of megabytes, so only the tail is read, then only what was appended.
final class Transcript {
    struct Step { var text: String; var status: String }
    enum Question { case text(String), answer, planReview }
    struct Outcome { var recap: String?; var ask: String?; var blocked: Bool; var at: Date }

    private(set) var steps: [Step] = []
    /// When the plan last changed.
    private(set) var stepsAt = Date.distantPast
    private(set) var outcome: Outcome?
    private var questions: [(id: String, question: Question, at: Date)] = []
    private var sawOrphanUpdate = false

    private let url: URL
    private var offset: UInt64 = 0
    private var rest = Data()

    /// The unanswered question, unless the user has moved on with a new message since.
    func openQuestion(after prompt: Date?) -> Question? {
        questions.last.flatMap { $0.at >= prompt ?? .distantPast || $0.at == .distantPast ? $0.question : nil }
    }

    init(url: URL) { self.url = url }

    private static let markers = ["update_plan", "wrap_up", "AskUserQuestion", "ExitPlanMode", "TodoWrite"].map { Data($0.utf8) }
    private static let resultMarker = Data("tool_use_id".utf8)
    private static let newline = UInt8(ascii: "\n")

    func refresh() {
        guard let file = try? FileHandle(forReadingFrom: url), let size = try? file.seekToEnd() else { return }
        defer { try? file.close() }
        if offset == 0 || size < offset {
            for window: UInt64 in [2 << 20, 8 << 20, 32 << 20] {
                reset()
                let start = size > window ? size - window : 0
                read(file, from: start, skippingPartialLine: start > 0)
                if start == 0 || (!sawOrphanUpdate && (!steps.isEmpty || outcome != nil)) { break }
            }
        } else if size > offset {
            read(file, from: offset, skippingPartialLine: false)
        }
    }

    private func reset() {
        steps = []; outcome = nil; questions = []; rest = Data(); sawOrphanUpdate = false
    }

    private func read(_ file: FileHandle, from start: UInt64, skippingPartialLine: Bool) {
        guard (try? file.seek(toOffset: start)) != nil, let new = try? file.readToEnd() else { return }
        offset = start + UInt64(new.count)
        var data = rest + new
        if skippingPartialLine, let end = data.firstIndex(of: Self.newline) { data = Data(data[(end + 1)...]) }
        guard let last = data.lastIndex(of: Self.newline) else { rest = data; return }
        rest = Data(data[(last + 1)...])
        for line in data[..<last].split(separator: Self.newline) { consume(line) }
    }

    private func consume(_ line: Data) {
        let interesting = Self.markers.contains { line.range(of: $0) != nil }
            || (!questions.isEmpty && line.range(of: Self.resultMarker) != nil)
        guard interesting,
              let entry = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              entry["isSidechain"] as? Bool != true,
              let message = entry["message"] as? [String: Any],
              let content = message["content"] as? [[String: Any]] else { return }
        let at = (entry["timestamp"] as? String).flatMap(Self.date) ?? .distantPast
        for part in content {
            if part["type"] as? String == "tool_result", let id = part["tool_use_id"] as? String {
                questions.removeAll { $0.id == id }
            } else if part["type"] as? String == "tool_use", let name = part["name"] as? String {
                apply(name, part["input"] as? [String: Any] ?? [:], id: part["id"] as? String ?? "", at: at)
            }
        }
    }

    private func apply(_ name: String, _ input: [String: Any], id: String, at: Date) {
        if name.hasSuffix("__update_plan") {
            updatePlan(input)
            stepsAt = at
        } else if name.hasSuffix("__wrap_up") {
            outcome = Outcome(recap: input["recap"] as? String, ask: input["ask"] as? String,
                              blocked: input["blocked"] as? Bool ?? false, at: at)
            steps = []
            sawOrphanUpdate = false
        } else if name == "TodoWrite" {
            steps = Self.steps(input["todos"])
            stepsAt = at
        } else if name == "AskUserQuestion" {
            let first = (input["questions"] as? [[String: Any]])?.first?["question"] as? String
            questions.append((id, first.map(Question.text) ?? .answer, at))
        } else if name == "ExitPlanMode" {
            questions.append((id, .planReview, at))
        }
    }

    private func updatePlan(_ input: [String: Any]) {
        if input["items"] != nil {
            steps = Self.steps(input["items"])
            sawOrphanUpdate = false
            return
        }
        guard !steps.isEmpty else { sawOrphanUpdate = true; return }
        if input["advance"] as? Bool == true, let next = steps.firstIndex(where: { $0.status == "pending" }) {
            finishCurrent()
            steps[next].status = "in_progress"
        }
        // The numbers come from a model and can be anything, so they are checked before any arithmetic.
        let numbers = 1...steps.count
        for number in input["done"] as? [Int] ?? [] where numbers.contains(number) {
            steps[number - 1].status = "completed"
        }
        if let start = input["start"] as? Int, numbers.contains(start) {
            for i in steps.indices where steps[i].status == "in_progress" { steps[i].status = "pending" }
            steps[start - 1].status = "in_progress"
        }
    }

    private func finishCurrent() {
        for i in steps.indices where steps[i].status == "in_progress" { steps[i].status = "completed" }
    }

    private static func steps(_ value: Any?) -> [Step] {
        (value as? [[String: Any]] ?? []).compactMap { item in
            guard let text = (item["activeForm"] ?? item["content"]) as? String else { return nil }
            return Step(text: text, status: item["status"] as? String ?? "pending")
        }
    }

    private static func date(_ text: String) -> Date? {
        try? Date(text, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true))
    }
}
