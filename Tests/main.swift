import Carbon.HIToolbox
import Foundation

// Checks the code that reads other programs' files, with made-up chats in a temporary folder. Run by Tools/test.sh.

var passed = 0, failed = 0
func check(_ what: String, _ ok: Bool, line: Int = #line) {
    if ok { passed += 1 } else { failed += 1; print("FAIL line \(line): \(what)") }
}

let files = FileManager.default
let root = files.temporaryDirectory.appending(path: "claudechats-tests-\(UUID().uuidString)")
try files.createDirectory(at: root, withIntermediateDirectories: true)

func json(_ value: Any) -> String { String(data: try! JSONSerialization.data(withJSONObject: value, options: .sortedKeys), encoding: .utf8)! }

func call(_ tool: String, _ input: String, id: String = "t", at: String = "2026-01-02T10:00:00.000Z", sidechain: Bool = false) -> String {
    #"{"isSidechain":\#(sidechain),"timestamp":"\#(at)","message":{"content":[{"type":"tool_use","id":"\#(id)","name":"\#(tool)","input":\#(input)}]}}"# + "\n"
}
func result(_ id: String) -> String { #"{"message":{"content":[{"type":"tool_result","tool_use_id":"\#(id)"}]}}"# + "\n" }

let updatePlan = "mcp__ccd_turn__update_plan", wrapUp = "mcp__ccd_turn__wrap_up"
let plan = #"{"items":[{"content":"one","status":"in_progress"},{"content":"two","status":"pending"},{"content":"three","status":"pending"}]}"#

func transcript(_ text: String) -> Transcript {
    let url = root.appending(path: "\(UUID().uuidString).jsonl")
    try! Data(text.utf8).write(to: url)
    let t = Transcript(url: url)
    t.refresh()
    return t
}
func statuses(_ t: Transcript) -> String { t.steps.map { String($0.status.prefix(1)) }.joined() }

// MARK: Transcripts

check("a plan is read", statuses(transcript(call(updatePlan, plan))) == "ipp")
check("advance", statuses(transcript(call(updatePlan, plan) + call(updatePlan, #"{"advance":true}"#))) == "cip")
check("done and start", statuses(transcript(call(updatePlan, plan) + call(updatePlan, #"{"done":[1,2],"start":3}"#))) == "cci")
for number in ["0", "-1", "4", "\(Int.min)", "\(Int.max)", "1e300", "1.5", "\"2\"", "null"] {
    check("a step number of \(number) changes nothing",
          statuses(transcript(call(updatePlan, plan) + call(updatePlan, #"{"done":[\#(number)],"start":\#(number)}"#))) == "ipp")
}
check("a subagent's plan is not the chat's", transcript(call(updatePlan, plan, sidechain: true)).steps.isEmpty)
check("TodoWrite", statuses(transcript(call("TodoWrite", #"{"todos":[{"activeForm":"doing","content":"do","status":"completed"}]}"#))) == "c")

let ended = transcript(call(updatePlan, plan) + call(wrapUp, #"{"recap":"All good.","ask":"Go on?","blocked":true}"#))
check("wrap-up ends the plan", ended.steps.isEmpty && ended.outcome?.recap == "All good." && ended.outcome?.blocked == true)

let question = call("AskUserQuestion", #"{"questions":[{"question":"Which one?"}]}"#, id: "q")
if case .text("Which one?")? = transcript(question).openQuestion(after: nil) { check("an open question", true) } else { check("an open question", false) }
check("an answered question is closed", transcript(question + result("q")).openQuestion(after: nil) == nil)
if case .planReview? = transcript(call("ExitPlanMode", "{}")).openQuestion(after: nil) { check("a plan to review", true) } else { check("a plan to review", false) }

for (name, text) in ["empty": "", "no newline": "update_plan", "broken JSON": "{\"update_plan\n{}\n[]\n", "wrong types": call(updatePlan, #"{"items":"x"}"#) + call(updatePlan, "[]") + "{\"message\":7,\"a\":\"update_plan\"}\n"] {
    check("\(name) is harmless", transcript(text).steps.isEmpty)
}

do {
    let url = root.appending(path: "growing.jsonl"), whole = Data((call(updatePlan, plan) + call(updatePlan, #"{"advance":true,"note":"готово ✓"}"#)).utf8)
    try whole.prefix(whole.count - 40).write(to: url)
    let t = Transcript(url: url)
    t.refresh()
    check("a half-written line waits", statuses(t) == "ipp")
    let file = try FileHandle(forWritingTo: url)
    try file.seekToEnd()
    try file.write(contentsOf: whole.suffix(40))
    t.refresh()
    check("and is read once complete", statuses(t) == "cip")
    try Data(call("TodoWrite", #"{"todos":[]}"#).utf8).write(to: url)
    t.refresh()
    check("a replaced, shorter file is read anew", t.steps.isEmpty)
}

// MARK: Chats

let home = root.appending(path: "home"), store = "Library/Application Support/Claude/claude-code-sessions/a/b"
for folder in [".claude/sessions", ".claude/projects/p", store] { try files.createDirectory(at: home.appending(path: folder), withIntermediateDirectories: true) }
let now = Date(timeIntervalSince1970: 1_767_348_000), ms = now.timeIntervalSince1970 * 1000
let appID = "local_00000000-0000-4000-8000-000000000001"

func chats(_ session: [String: Any], record: [String: Any]? = nil, log: String? = nil) -> [Chat] {
    for folder in [".claude/sessions", ".claude/projects/p", store] {
        for file in try! files.contentsOfDirectory(at: home.appending(path: folder), includingPropertiesForKeys: nil) { try! files.removeItem(at: file) }
    }
    var all: [String: Any] = ["pid": Int(getpid()), "sessionId": "s1", "name": "Chat", "status": "idle", "statusUpdatedAt": ms, "promptedAt": ms - 120_000]
    all.merge(session) { $1 }
    try! Data(json(all).utf8).write(to: home.appending(path: ".claude/sessions/1.json"))
    if let record { try! Data(json(record).utf8).write(to: home.appending(path: "\(store)/\(appID).json")) }
    if let log { try! Data(log.utf8).write(to: home.appending(path: ".claude/projects/p/s1.jsonl")) }
    return Collector(home: home).collect(now: now)
}

let working = chats(["status": "busy", "promptedAt": ms - 60_000], log: call(updatePlan, plan)).first
check("working, step 1 of 3", working?.state == .working && working?.step == 1 && working?.total == 3 && working?.detail == "one")
check("an open question means waiting", chats(["status": "busy"], log: question).first?.detail == "Which one?")
check("waiting for permission", chats(["status": "waiting", "waitingFor": "permission prompt"]).first?.need == .permission)
check("just finished", chats([:]).first?.state == .done)
check("never asked anything", chats(["promptedAt": NSNull()]).first?.state == .free)
for flag in ["lastTurnStopped", "lastTurnCutShort"] {
    check("no reply after \(flag)", chats(["hostSessionId": appID], record: ["lastTurnEdgeAt": ms, flag: true]).first?.state == .free)
}
let finishedPlan = call("TodoWrite", #"{"todos":[{"activeForm":"old","status":"completed"}]}"#, at: "2026-01-02T09:50:00.000Z")
check("a finished plan is not shown for the next task", chats(["status": "busy"], log: finishedPlan).first.map { $0.step == nil && $0.detail == nil } == true)
check("but is shown until then", chats(["status": "busy", "promptedAt": ms - 900_000], log: finishedPlan).first?.total == 1)
let unfinished = call(updatePlan, plan, at: "2026-01-02T09:50:00.000Z")
check("an unfinished plan goes on after a new message", chats(["status": "busy"], log: unfinished).first?.total == 3)
let oldQuestion = call("AskUserQuestion", #"{"questions":[{"question":"Which one?"}]}"#, id: "q", at: "2026-01-02T09:50:00.000Z")
check("a question from before the last message is not open", chats(["status": "busy"], log: oldQuestion).first?.state == .working)
check("idle for hours", chats(["statusUpdatedAt": ms - 5 * 3_600_000]).first?.state == .free)
check("an archived chat is hidden", chats(["hostSessionId": appID], record: ["isArchived": true]).isEmpty)
check("a chat of the app has a link", chats(["hostSessionId": appID]).first?.link?.absoluteString == "claudechats://open/\(appID)")
check("a terminal chat has none", chats([:]).first.map { $0.link == nil } == true)
for id in ["local_../../../x", "local_", "../x", "local_\(String(repeating: "A", count: 36))"] {
    check("no link for the id \(id)", chats(["hostSessionId": id]).first.map { $0.appSession == nil && $0.link == nil } == true)
}
check("a session id cannot leave the folder", chats(["sessionId": "../../secret"]).isEmpty)
for pid in [0, -1, 1, 99_999_999] { check("no chat for process \(pid)", chats(["pid": pid]).isEmpty) }
for time in [1e300, -1e300, -1, 9e18] as [Double] {
    let chat = chats(["status": "busy", "statusUpdatedAt": time, "promptedAt": time]).first
    check("a time of \(time) is ignored", chat.map { abs($0.since.timeIntervalSinceNow) < 600 } == true)
}
check("a title is one short line", chats(["name": "a\n\n b\t" + String(repeating: "x", count: 500)]).first.map { $0.title.hasPrefix("a b x") && $0.title.count == 120 } == true)
try Data("{".utf8).write(to: home.appending(path: ".claude/sessions/2.json"))
check("a broken file does not hide the others", Collector(home: home).collect(now: now).count == 1)

do {
    let first = home.appending(path: ".claude/sessions/1.json"), whole = try Data(contentsOf: first), collector = Collector(home: home)
    check("a chat is there", collector.collect(now: now).count == 1)
    try whole.prefix(20).write(to: first)
    check("a half-written file keeps its chat", collector.collect(now: now).count == 1)
    try files.removeItem(at: first)
    check("a removed one does not", collector.collect(now: now).isEmpty)
    for (name, state, at) in [("1", "idle", ms - 9000), ("2", "busy", ms)] {
        try Data(json(["pid": Int(getpid()), "sessionId": "s1", "status": state, "statusUpdatedAt": at, "promptedAt": ms - 10_000]).utf8)
            .write(to: home.appending(path: ".claude/sessions/\(name).json"))
    }
    check("one chat open twice is listed once, by its latest state", collector.collect(now: now).map(\.state) == [.working])
    try files.removeItem(at: home.appending(path: ".claude/sessions/2.json"))
}

let startFormat = DateFormatter()
startFormat.locale = Locale(identifier: "en_US_POSIX"); startFormat.timeZone = .gmt; startFormat.dateFormat = "EEE MMM d HH:mm:ss yyyy"
let started = chats(["statusUpdatedAt": NSNull(), "promptedAt": NSNull()]).first?.since ?? .distantPast
for (name, shift, listed) in [("this process", 0.0, true), ("a process of another day", -86_400, false), ("one a minute older", -60, false), ("a local time", 10_800, true)] {
    check("start time of \(name)", chats(["procStart": startFormat.string(from: started + shift)]).count == (listed ? 1 : 0))
}
check("an unreadable start time is no reason to hide", chats(["procStart": "?"]).count == 1)

// MARK: Times and the summary file

for seconds in [1e300, -1e300, Double.infinity, -Double.infinity, Double.nan] {
    check("a date \(seconds) s away does not crash", !Format.elapsed(since: Date(timeIntervalSince1970: seconds), now: now).isEmpty)
}

func permissions(_ url: URL) -> Int? { (try? files.attributesOfItem(atPath: url.path))?[.posixPermissions] as? Int }
let summary = root.appending(path: "summary")
try files.createDirectory(at: summary, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
for _ in 1...2 { try SnapshotFile.write(Snapshot(generatedAt: now, chats: []), to: summary) }
check("the summary is private", permissions(summary) == 0o700 && permissions(summary.appending(path: "snapshot.json")) == 0o600)

// MARK: Shortcuts

check("⌃⌥C is allowed", Shortcut.standard.isSafe)
check("⌘C and a bare letter are not", !Shortcut(key: kVK_ANSI_C, modifiers: cmdKey).isSafe && !Shortcut(key: kVK_ANSI_C, modifiers: 0).isSafe)
check("F5 alone is allowed", Shortcut(key: kVK_F5, modifiers: 0).isSafe)

check("a saved shortcut is restored", Shortcut(saved: [kVK_ANSI_K, controlKey | shiftKey]) == Shortcut(key: kVK_ANSI_K, modifiers: controlKey | shiftKey))
for saved in [[8, 0], [-1, 6144], [70_000, 6144], [8, 1 << 20], [8, Int.max], [8], [1, 2, 3]] { check("damaged settings \(saved)", Shortcut(saved: saved) == nil) }

try files.removeItem(at: root)
print("passed \(passed), failed \(failed)")
exit(failed == 0 ? 0 : 1)
