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

// MARK: Cloud chats

let cloudID = "session_01AbCdEfGhIjKlMnOpQrStUv"
func cloudTime(_ ago: TimeInterval) -> String { (now - ago).formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true)) }
func cloud(_ fields: [String: Any], ago: TimeInterval = 60) -> Chat? {
    var row: [String: Any] = ["id": cloudID, "title": "Cloud", "status": "idle", "lifecycle_status": "active", "worker_status": "idle",
                              "environment_kind": "anthropic_cloud", "last_event_at": cloudTime(ago), "unread": false]
    row.merge(fields) { $1 }
    return CloudChats.chats([row], now: now).first
}
let asks: [String: Any] = ["status_category": "need_input", "needs_action": "Merge it?", "status_detail": "PR is open"]

check("a cloud chat at work", cloud(["status": "running", "worker_status": "running"])?.state == .working)
check("one that needs a permission", cloud(["worker_status": "requires_action"]).map { $0.state == .waiting && $0.need == .answer } == true)
check("one that asked something", cloud(["summary": asks]).map { $0.state == .waiting && $0.detail == "Merge it?" } == true)
check("a question from before the present work is not shown", cloud(["status": "running", "summary": asks]).map { $0.state == .working && $0.detail == nil } == true)
check("one marked as completed waits no more", cloud(["summary": asks, "completed_at": cloudTime(0)])?.state == .free)
check("one that has just finished", cloud(["summary": ["status_category": "completed", "status_detail": "Fixed"]]).map { $0.state == .done && $0.detail == "Fixed" } == true)
check("finished hours ago and read", cloud([:], ago: 7200)?.state == .free)
check("finished hours ago and unread", cloud(["unread": true], ago: 7200)?.state == .done)
let failure: [String: Any] = ["status_category": "failed", "status_detail": "The build broke"]
check("one whose last turn failed", cloud(["summary": failure]).map { $0.state == .waiting && $0.need == .failure && $0.detail == "The build broke" } == true)
for word in ["status", "lifecycle_status"] { check("one that failed as a whole, by \(word)", cloud([word: "failed"]).map { $0.state == .waiting && $0.need == .failure } == true) }
check("a failure from before the present work is not shown", cloud(["status": "running", "summary": failure])?.state == .working)
check("a failure marked as completed", cloud(["summary": failure, "completed_at": cloudTime(0)])?.state == .free)
check("a failure is forgotten in a day", cloud(["summary": failure], ago: 2 * 86_400) == nil)
check("one that is starting", cloud(["status": "pending", "worker_status": NSNull()])?.state == .working)
check("one that has been starting for too long", cloud(["status": "pending", "worker_status": NSNull(), "unread": true], ago: 1200)?.state == .free)
check("one from last week is not open", cloud(["unread": true], ago: 7 * 86_400) == nil)
check("unless it waits for an answer", cloud(["summary": asks], ago: 7 * 86_400)?.state == .waiting)
for word in ["status", "lifecycle_status"] { check("an archived cloud chat is hidden, by \(word)", cloud([word: "archived", "worker_status": "running"]) == nil) }
check("Remote Control chats are not cloud chats", cloud(["environment_kind": "bridge"]) == nil)
check("a cloud chat has a link", cloud([:])?.link?.absoluteString == "claudechats://open/\(cloudID)")
for id in ["session_../../../x", "session_", "x", "local_\(cloudID)"] { check("no cloud chat with the id \(id)", cloud(["id": id]) == nil) }
check("six digits of a second", cloud(["last_event_at": "2026-01-02T09:59:00.623451Z"]).map { abs($0.since.timeIntervalSince(now) + 59.4) < 1 } == true)
check("no fraction of a second", cloud(["last_event_at": "2026-01-02T09:59:00Z"]).map { abs($0.since.timeIntervalSince(now) + 60) < 1 } == true)
check("other types and words are harmless", cloud(["title": 5, "status": NSNull(), "worker_status": ["x"], "summary": "s", "unread": "yes", "completed_at": 1])?.title == "")
check("a row without a time is left out", cloud(["last_event_at": NSNull()]) == nil)

let earlier = cloud(["status": "running"], ago: 600)!, later = cloud(["status": "running"], ago: 5)!, finished = cloud([:], ago: 5)!
check("the time of one turn runs on", CloudChats.keepingStarts([later], from: [earlier]).first?.since == earlier.since)
check("a new turn starts it anew", CloudChats.keepingStarts([later], from: [finished]).first?.since == later.since)

let own = home.appending(path: "own folder", directoryHint: .isDirectory)
try files.createDirectory(at: own, withIntermediateDirectories: true)
_ = chats(["cwd": own.path])
check("the session that reads the cloud list is not a chat", Collector(home: home, ignoring: own).collect(now: now).isEmpty)
check("a session elsewhere is", Collector(home: home, ignoring: root).collect(now: now).count == 1)

/// A stand-in for Claude Code. `$request` is what it was asked.
func ask(_ script: String, timeout: TimeInterval = 5) -> Result<Int, CloudChats.Failure> {
    let program = root.appending(path: "claude-\(UUID().uuidString)")
    try! Data("#!/bin/sh\n\(script)\n".utf8).write(to: program)
    try! files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
    do { return .success(try CloudChats.ask(program, in: root, timeout: timeout).count) } catch { return .failure(error as! CloudChats.Failure) }
}
func reply(_ response: String, id: String = "list", subtype: String = "success") -> String {
    "echo '" + #"{"type":"control_response","response":{"subtype":"\#(subtype)","request_id":"\#(id)","response":\#(response)}}"# + "'"
}
let list = reply(#"{"status":"ok","sessions":[{},{}]}"#)
check("the list is read", ask("read request\ncase $request in *list_cloud_sessions*) \(list);; esac\ncat > /dev/null") == .success(2))
check("other lines are passed over", ask("echo hello\necho '{}'\n\(reply("{}", id: "other"))\n\(list)") == .success(2))
check("a list of a megabyte", ask("printf '%s' '{\"type\":\"control_response\",\"response\":{\"subtype\":\"success\",\"request_id\":\"list\",\"response\":{\"sessions\":[{\"title\":\"'\nhead -c 1000000 /dev/zero | tr '\\0' x\necho '\"}]}}}'") == .success(1))
check("not signed in", ask(reply(#"{"status":"unavailable","reason":"not_signed_in"}"#)) == .failure(.signedOut))
check("no network", ask(reply(#"{"status":"unavailable","reason":"temporarily_unavailable"}"#)) == .failure(.noAnswer))
check("a refusal comes with its reason", ask(reply(#"{"status":"unavailable","reason":"not_allowed","message":"Not from this computer."}"#)) == .failure(.refused("Not from this computer.")))
check("a refusal without a reason", ask(reply(#"{"status":"unavailable","reason":"not_allowed","message":""}"#)) == .failure(.noAnswer))
check("an old Claude Code", ask(reply("null", subtype: "error")) == .failure(.unsupported))
check("one that quits at once", ask("exit 1") == .failure(.noAnswer))
check("no Claude Code", Result { try CloudChats.ask(root.appending(path: "nothing"), in: root) }.map(\.count).mapError { $0 as! CloudChats.Failure } == .failure(.noClaude))
do {
    let started = Date()
    check("one that hangs", ask("trap '' TERM\nwhile :; do sleep 0.2; done", timeout: 0.5) == .failure(.noAnswer))
    check("does not hang the app", Date().timeIntervalSince(started) < 6)
}

do {
    let bundled = home.appending(path: "Library/Application Support/Claude/claude-code/2.1/abc/claude.app/Contents/MacOS/claude")
    let own = home.appending(path: ".local/bin/claude")
    check("no Claude Code anywhere", CloudChats.executable(home: home, shared: []) == nil)
    for (name, program) in [("the app's copy", bundled), ("the user's own copy comes first", own)] {
        try files.createDirectory(at: program.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\n".utf8).write(to: program)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        check(name, CloudChats.executable(home: home, shared: [])?.resolvingSymlinksInPath().path == program.resolvingSymlinksInPath().path)
    }
}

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
