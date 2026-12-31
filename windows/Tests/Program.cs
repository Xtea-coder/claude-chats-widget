using System.Diagnostics;
using System.Globalization;
using System.Runtime.CompilerServices;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using ClaudeChats;

// Checks the code that reads other programs' files, with made-up chats in a temporary folder.
// Started with Claude Code's arguments, this program plays Claude Code instead.
if (args is ["-p", ..]) return FakeClaude.Run();

int passed = 0, failed = 0;
void Check(string what, bool ok, [CallerLineNumber] int line = 0)
{
    if (ok) { passed++; return; }
    failed++;
    Console.WriteLine($"FAIL line {line}: {what}");
}

var root = Directory.CreateTempSubdirectory("claudechats-tests-").FullName;
Words.Russian = false;

static string Call(string tool, string input, string id = "t", string at = "2026-01-02T10:00:00.000Z", bool sidechain = false) =>
    $$$"""{"isSidechain":{{{(sidechain ? "true" : "false")}}},"timestamp":"{{{at}}}","message":{"content":[{"type":"tool_use","id":"{{{id}}}","name":"{{{tool}}}","input":{{{input}}}}]}}""" + "\n";
static string Result(string id) => $$$"""{"message":{"content":[{"type":"tool_result","tool_use_id":"{{{id}}}"}]}}""" + "\n";

const string updatePlan = "mcp__ccd_turn__update_plan", wrapUp = "mcp__ccd_turn__wrap_up";
const string plan = """{"items":[{"content":"one","status":"in_progress"},{"content":"two","status":"pending"},{"content":"three","status":"pending"}]}""";

Transcript Read(string text)
{
    var path = Path.Combine(root, Guid.NewGuid() + ".jsonl");
    File.WriteAllText(path, text);
    var transcript = new Transcript(path);
    transcript.Refresh();
    return transcript;
}
static string Statuses(Transcript transcript) => string.Concat(transcript.Steps.Select(step => step.Status[0]));

// Transcripts

Check("a plan is read", Statuses(Read(Call(updatePlan, plan))) == "ipp");
Check("advance", Statuses(Read(Call(updatePlan, plan) + Call(updatePlan, """{"advance":true}"""))) == "cip");
Check("done and start", Statuses(Read(Call(updatePlan, plan) + Call(updatePlan, """{"done":[1,2],"start":3}"""))) == "cci");
foreach (var number in new[] { "0", "-1", "4", $"{long.MinValue}", $"{long.MaxValue}", "1e300", "1.5", "\"2\"", "null" })
{
    Check($"a step number of {number} changes nothing",
          Statuses(Read(Call(updatePlan, plan) + Call(updatePlan, $$"""{"done":[{{number}}],"start":{{number}}}"""))) == "ipp");
}
Check("a subagent's plan is not the chat's", Read(Call(updatePlan, plan, sidechain: true)).Steps.Count == 0);
Check("TodoWrite", Statuses(Read(Call("TodoWrite", """{"todos":[{"activeForm":"doing","content":"do","status":"completed"}]}"""))) == "c");

var ended = Read(Call(updatePlan, plan) + Call(wrapUp, """{"recap":"All good.","ask":"Go on?","blocked":true}"""));
Check("wrap-up ends the plan", ended.Steps.Count == 0 && ended.Outcome is { Recap: "All good.", Blocked: true });

var question = Call("AskUserQuestion", """{"questions":[{"question":"Which one?"}]}""", id: "q");
Check("an open question", Read(question).OpenQuestion(null)?.Text == "Which one?");
Check("an answered question is closed", Read(question + Result("q")).OpenQuestion(null) is null);
Check("a plan to review", Read(Call("ExitPlanMode", "{}")).OpenQuestion(null)?.Need == ChatNeed.PlanReview);

foreach (var (name, text) in new[]
{
    ("empty", ""), ("no newline", "update_plan"), ("broken JSON", "{\"update_plan\n{}\n[]\n"), ("half an emoji", Call(updatePlan, """{"items":[{"content":"\ud83d"}]}""")),
    ("wrong types", Call(updatePlan, """{"items":"x"}""") + Call(updatePlan, "[]") + "{\"message\":7,\"a\":\"update_plan\"}\n"),
})
{
    Check($"{name} is harmless", Read(text).Steps.Count == 0);
}

{
    var path = Path.Combine(root, "growing.jsonl");
    var whole = Encoding.UTF8.GetBytes(Call(updatePlan, plan) + Call(updatePlan, """{"advance":true,"note":"готово ✓"}"""));
    File.WriteAllBytes(path, whole[..^40]);
    var transcript = new Transcript(path);
    transcript.Refresh();
    Check("a half-written line waits", Statuses(transcript) == "ipp");
    using (var file = new FileStream(path, FileMode.Append)) file.Write(whole.AsSpan(^40..));
    transcript.Refresh();
    Check("and is read once complete", Statuses(transcript) == "cip");
    File.WriteAllText(path, Call("TodoWrite", """{"todos":[]}"""));
    transcript.Refresh();
    Check("a replaced, shorter file is read anew", transcript.Steps.Count == 0);
    using (new FileStream(path, FileMode.Append, FileAccess.Write, FileShare.Read)) Check("a file Claude is writing can be read", Files.Read(path)?.Length > 0);
    using (Files.Open(path))
    {
        File.AppendAllText(path, "\n");
        File.WriteAllText(path + ".new", "{}");
        File.Delete(path);
        Check("and reading stops Claude neither from writing nor from deleting", true);
    }
}
{
    var filler = Call("Bash", $$"""{"command":"{{new string('x', 1000)}}"}""");
    var text = new StringBuilder(Call(updatePlan, plan));
    while (text.Length < 3 << 20) text.Append(filler);
    Check("a plan from three megabytes ago is found", Statuses(Read(text + Call(updatePlan, """{"advance":true}"""))) == "cip");
}

// Chats

var folders = new ClaudeFolders(Path.Combine(root, "home"), Path.Combine(root, "local"), Path.Combine(root, "roaming"));
string sessions = folders.Sessions, project = Path.Combine(folders.Projects, "p"), store = Store(Path.Combine(folders.Roaming, "Claude"));
static string Store(string data) => Path.Combine(data, "claude-code-sessions", "a", "b");
foreach (var folder in new[] { sessions, project, store }) Directory.CreateDirectory(folder);
var now = DateTimeOffset.FromUnixTimeSeconds(1_767_348_000);
double ms = now.ToUnixTimeMilliseconds();
const string appID = "local_00000000-0000-4000-8000-000000000001";

List<Chat> Chats(JsonObject session, JsonObject? record = null, string? log = null, Func<int, DateTimeOffset?>? started = null, ClaudeFolders? inFolders = null)
{
    foreach (var file in new[] { sessions, project, store }.SelectMany(Directory.GetFiles)) File.Delete(file);
    var all = new JsonObject
    {
        ["pid"] = Environment.ProcessId, ["sessionId"] = "s1", ["name"] = "Chat", ["status"] = "idle", ["statusUpdatedAt"] = ms, ["promptedAt"] = ms - 120_000,
    };
    foreach (var (name, value) in session) all[name] = value?.DeepClone();
    File.WriteAllText(Path.Combine(sessions, "1.json"), all.ToJsonString());
    if (record != null) File.WriteAllText(Path.Combine(store, appID + ".json"), record.ToJsonString());
    if (log != null) File.WriteAllText(Path.Combine(project, "s1.jsonl"), log);
    return new Collector(inFolders ?? folders, started).Collect(now);
}
Chat? First(JsonObject session, JsonObject? record = null, string? log = null) => Chats(session, record, log).FirstOrDefault();

Check("working, step 1 of 3", First(new() { ["status"] = "busy", ["promptedAt"] = ms - 60_000 }, log: Call(updatePlan, plan)) is { State: ChatState.Working, Step: 1, Total: 3, Detail: "one" });
Check("an open question means waiting", First(new() { ["status"] = "busy" }, log: question)?.Detail == "Which one?");
Check("waiting for permission", First(new() { ["status"] = "waiting", ["waitingFor"] = "permission prompt" })?.Need == ChatNeed.Permission);
Check("just finished", First([])?.State == ChatState.Done);
Check("never asked anything", First(new() { ["promptedAt"] = null })?.State == ChatState.Free);
foreach (var flag in new[] { "lastTurnStopped", "lastTurnCutShort" })
{
    Check($"no reply after {flag}", First(new() { ["hostSessionId"] = appID }, new() { ["lastTurnEdgeAt"] = ms, [flag] = true })?.State == ChatState.Free);
}
var finishedPlan = Call("TodoWrite", """{"todos":[{"activeForm":"old","status":"completed"}]}""", at: "2026-01-02T09:50:00.000Z");
Check("a finished plan is not shown for the next task", First(new() { ["status"] = "busy" }, log: finishedPlan) is { Step: null, Detail: null });
Check("but is shown until then", First(new() { ["status"] = "busy", ["promptedAt"] = ms - 900_000 }, log: finishedPlan)?.Total == 1);
Check("an unfinished plan goes on after a new message", First(new() { ["status"] = "busy" }, log: Call(updatePlan, plan, at: "2026-01-02T09:50:00.000Z"))?.Total == 3);
var oldQuestion = Call("AskUserQuestion", """{"questions":[{"question":"Which one?"}]}""", id: "q", at: "2026-01-02T09:50:00.000Z");
Check("a question from before the last message is not open", First(new() { ["status"] = "busy" }, log: oldQuestion)?.State == ChatState.Working);
Check("a wrap-up that waits for an answer", First([], log: Call(wrapUp, """{"recap":"R.","ask":"Go on?","blocked":true}""")) is { State: ChatState.Waiting, Detail: "Go on?" });
Check("the first sentence of the recap", First([], log: Call(wrapUp, """{"recap":"Fixed v1.2 today. Tests pass."}""")) is { State: ChatState.Done, Detail: "Fixed v1.2 today" });
Check("idle for hours", First(new() { ["statusUpdatedAt"] = ms - 5 * 3_600_000 })?.State == ChatState.Free);
Check("an archived chat is hidden", Chats(new() { ["hostSessionId"] = appID }, new() { ["isArchived"] = true }).Count == 0);
Check("a chat of the app has a link", First(new() { ["hostSessionId"] = appID })?.Link == $"claude://claude.ai/epitaxy/{appID}");
Check("a terminal chat has none", First([]) is { Link: null });
foreach (var id in new[] { "local_../../../x", "local_", "../x", "local_" + new string('A', 36), appID + "\n" })
{
    Check($"no link for the id {id}", First(new() { ["hostSessionId"] = id }) is { AppSession: null, Link: null });
}
foreach (var id in new[] { "../../secret", @"..\..\secret", "s1\n", "C:x" }) Check($"a session id {id} cannot leave the folder", Chats(new() { ["sessionId"] = id }).Count == 0);
foreach (var pid in new[] { 0, -1, 99_999_999 }) Check($"no chat for process {pid}", Chats(new() { ["pid"] = pid }).Count == 0);
foreach (var time in new[] { 1e300, -1e300, -1, 9e18 })
{
    Check($"a time of {time} is ignored",
          First(new() { ["status"] = "busy", ["statusUpdatedAt"] = time, ["promptedAt"] = time }) is { } chat && (chat.Since - DateTimeOffset.UtcNow).Duration() < TimeSpan.FromMinutes(10));
}
Check("a title is one short line", First(new() { ["name"] = "a\n\n b\t" + new string('x', 500) })?.Title is { Length: 120 } title && title.StartsWith("a b x"));
Check("no emoji of a title is cut in half", First(new() { ["name"] = "a" + string.Concat(Enumerable.Repeat("😀", 200)) })?.Title.EndsWith("😀") == true);
Check("without a name, the title of the app", First(new() { ["name"] = null, ["hostSessionId"] = appID }, new() { ["title"] = "From the app" })?.Title == "From the app");
Check("without a title, the folder", First(new() { ["name"] = null, ["cwd"] = @"C:\Users\me\my project\" })?.Title == "my project");

File.WriteAllText(Path.Combine(sessions, "2.json"), "{");
Check("a broken file does not hide the others", new Collector(folders).Collect(now).Count == 1);

{
    var first = Path.Combine(sessions, "1.json");
    var whole = File.ReadAllBytes(first);
    var collector = new Collector(folders);
    Check("a chat is there", collector.Collect(now).Count == 1);
    File.WriteAllBytes(first, whole[..20]);
    Check("a half-written file keeps its chat", collector.Collect(now).Count == 1);
    File.Delete(first);
    Check("a removed one does not", collector.Collect(now).Count == 0);
    foreach (var (name, state, at) in new[] { ("1", "idle", ms - 9000), ("2", "busy", ms) })
    {
        File.WriteAllText(Path.Combine(sessions, name + ".json"),
            new JsonObject { ["pid"] = Environment.ProcessId, ["sessionId"] = "s1", ["status"] = state, ["statusUpdatedAt"] = at, ["promptedAt"] = ms - 10_000 }.ToJsonString());
    }
    Check("one chat open twice is listed once, by its latest state", collector.Collect(now) is [{ State: ChatState.Working }]);
    File.Delete(Path.Combine(sessions, "2.json"));
}

DateTimeOffset started = new(Process.GetCurrentProcess().StartTime);
Check("without any times, the start of the process", (First(new() { ["statusUpdatedAt"] = null, ["promptedAt"] = null })!.Since - started).Duration() < TimeSpan.FromSeconds(1));
foreach (var (name, shift, listed) in new[] { ("this process", 0.0, true), ("a process of another day", -86_400, false), ("one a minute older", -60, false), ("a local time", 10_800, true) })
{
    var text = started.UtcDateTime.AddSeconds(shift).ToString("ddd MMM d HH:mm:ss yyyy", CultureInfo.InvariantCulture);
    Check($"start time of {name}", Chats(new() { ["procStart"] = text }).Count == (listed ? 1 : 0));
}
foreach (var text in new[] { "?", "", "133801234567890000", "2026-12-31T10:22:12Z" }) Check($"an unreadable start time {text} is no reason to hide", Chats(new() { ["procStart"] = text }).Count == 1);
Check("a process that started after the file was written is another program", Chats([], started: _ => DateTimeOffset.UtcNow.AddMinutes(5)).Count == 0);
Check("one that started before is the chat, however old", Chats([], started: _ => DateTimeOffset.UtcNow.AddDays(-30)).Count == 1);

// The Claude app's own data

{
    void Write(string data, string name, DateTime written)
    {
        Directory.CreateDirectory(Store(data));
        var path = Path.Combine(Store(data), appID + ".json");
        File.WriteAllText(path, new JsonObject { ["title"] = name }.ToJsonString());
        File.SetLastWriteTimeUtc(path, written);
    }
    var places = folders.AppData.ToList();
    Check("no place is named twice", places.Distinct().Count() == places.Count);
    var i = 0;
    foreach (var place in places.Skip(1))
    {
        var others = folders with { Roaming = Path.Combine(root, $"roaming{++i}"), Local = Path.Combine(root, $"local{i}") };
        var there = place.Replace(folders.Local, others.Local);
        Write(there, "Elsewhere", DateTime.UtcNow);
        Check($"titles are found in {Path.GetRelativePath(folders.Local, place)}", Chats(new() { ["name"] = null, ["hostSessionId"] = appID }, inFolders: others) is [{ Title: "Elsewhere" }]);
    }
    var moved = folders with { Roaming = Path.Combine(root, "roaming-old"), Local = Path.Combine(root, "local-new") };
    Write(Path.Combine(moved.Roaming, "Claude"), "Old", DateTime.UtcNow.AddDays(-1));
    Write(Path.Combine(moved.Local, "Claude-Data"), "New", DateTime.UtcNow);
    Check("after a move the newer copy counts", Chats(new() { ["name"] = null, ["hostSessionId"] = appID }, inFolders: moved) is [{ Title: "New" }]);
}

// Cloud chats

const string cloudID = "session_01AbCdEfGhIjKlMnOpQrStUv";
string CloudTime(double ago) => now.AddSeconds(-ago).ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", CultureInfo.InvariantCulture);
Chat? Cloud(JsonObject fields, double ago = 60)
{
    var row = new JsonObject
    {
        ["id"] = cloudID, ["title"] = "Cloud", ["status"] = "idle", ["lifecycle_status"] = "active", ["worker_status"] = "idle",
        ["environment_kind"] = "anthropic_cloud", ["last_event_at"] = CloudTime(ago), ["unread"] = false,
    };
    foreach (var (name, value) in fields) row[name] = value?.DeepClone();
    return CloudChats.Chats([JsonDocument.Parse(row.ToJsonString()).RootElement], now).FirstOrDefault();
}
var asks = new JsonObject { ["status_category"] = "need_input", ["needs_action"] = "Merge it?", ["status_detail"] = "PR is open" };
var failure = new JsonObject { ["status_category"] = "failed", ["status_detail"] = "The build broke" };
// A node of JSON can have one parent only.
JsonObject With(JsonObject summary, params (string Name, JsonNode? Value)[] more)
{
    var fields = new JsonObject { ["summary"] = summary.DeepClone() };
    foreach (var (name, value) in more) fields[name] = value;
    return fields;
}

Check("a cloud chat at work", Cloud(new() { ["status"] = "running", ["worker_status"] = "running" })?.State == ChatState.Working);
Check("one that needs a permission", Cloud(new() { ["worker_status"] = "requires_action" }) is { State: ChatState.Waiting, Need: ChatNeed.Answer });
Check("one that asked something", Cloud(With(asks)) is { State: ChatState.Waiting, Detail: "Merge it?" });
Check("a question from before the present work is not shown", Cloud(With(asks, ("status", "running"))) is { State: ChatState.Working, Detail: null });
Check("one marked as completed waits no more", Cloud(With(asks, ("completed_at", CloudTime(0))))?.State == ChatState.Free);
Check("one that has just finished", Cloud(With(new() { ["status_category"] = "completed", ["status_detail"] = "Fixed" })) is { State: ChatState.Done, Detail: "Fixed" });
Check("finished hours ago and read", Cloud([], ago: 7200)?.State == ChatState.Free);
Check("finished hours ago and unread", Cloud(new() { ["unread"] = true }, ago: 7200)?.State == ChatState.Done);
Check("one whose last turn failed", Cloud(With(failure)) is { State: ChatState.Waiting, Need: ChatNeed.Failure, Detail: "The build broke" });
foreach (var word in new[] { "status", "lifecycle_status" }) Check($"one that failed as a whole, by {word}", Cloud(new() { [word] = "failed" }) is { State: ChatState.Waiting, Need: ChatNeed.Failure });
Check("a failure from before the present work is not shown", Cloud(With(failure, ("status", "running")))?.State == ChatState.Working);
Check("a failure marked as completed", Cloud(With(failure, ("completed_at", CloudTime(0))))?.State == ChatState.Free);
Check("a failure is forgotten in a day", Cloud(With(failure), ago: 2 * 86_400) is null);
Check("one that is starting", Cloud(new() { ["status"] = "pending", ["worker_status"] = null })?.State == ChatState.Working);
Check("one that has been starting for too long", Cloud(new() { ["status"] = "pending", ["worker_status"] = null, ["unread"] = true }, ago: 1200)?.State == ChatState.Free);
Check("one from last week is not open", Cloud(new() { ["unread"] = true }, ago: 7 * 86_400) is null);
Check("unless it waits for an answer", Cloud(With(asks), ago: 7 * 86_400)?.State == ChatState.Waiting);
foreach (var word in new[] { "status", "lifecycle_status" }) Check($"an archived cloud chat is hidden, by {word}", Cloud(new() { ["worker_status"] = "running", [word] = "archived" }) is null);
Check("Remote Control chats are not cloud chats", Cloud(new() { ["environment_kind"] = "bridge" }) is null);
Check("a cloud chat has a link", Cloud([])?.Link == $"claude://claude.ai/epitaxy/{cloudID}");
foreach (var id in new[] { "session_../../../x", "session_", "x", "local_" + cloudID }) Check($"no cloud chat with the id {id}", Cloud(new() { ["id"] = id }) is null);
Check("six digits of a second", (Cloud(new() { ["last_event_at"] = "2026-01-02T09:59:00.623451Z" })!.Since - now.AddSeconds(-59.4)).Duration() < TimeSpan.FromSeconds(1));
Check("no fraction of a second", (Cloud(new() { ["last_event_at"] = "2026-01-02T09:59:00Z" })!.Since - now.AddSeconds(-60)).Duration() < TimeSpan.FromSeconds(1));
Check("other types and words are harmless",
      Cloud(new() { ["title"] = 5, ["status"] = null, ["worker_status"] = new JsonArray("x"), ["summary"] = "s", ["unread"] = "yes", ["completed_at"] = 1 })?.Title == "");
Check("a row without a time is left out", Cloud(new() { ["last_event_at"] = null }) is null);

Chat earlier = Cloud(new() { ["status"] = "running" }, ago: 600)!, finished = Cloud([], ago: 5)!;
Chat Later() => Cloud(new() { ["status"] = "running" }, ago: 5)!;
Check("the time of one turn runs on", CloudChats.KeepingStarts([Later()], [earlier])[0].Since == earlier.Since);
Check("a new turn starts it anew", CloudChats.KeepingStarts([Later()], [finished])[0].Since == Later().Since);

Check("the session that reads the cloud list is not a chat", Chats(new() { ["cwd"] = folders.Cloud }).Count == 0);
Check("in whatever case Windows writes the path", Chats(new() { ["cwd"] = folders.Cloud.ToUpperInvariant() + Path.DirectorySeparatorChar }).Count == 0);
Check("a session elsewhere is", Chats(new() { ["cwd"] = root }).Count == 1);

// Claude Code, played by this very program

string Ask(string play, double timeout = 10)
{
    var folder = Directory.CreateDirectory(Path.Combine(root, Guid.NewGuid().ToString())).FullName;
    File.WriteAllText(Path.Combine(folder, "play.txt"), play);
    try { return CloudChats.Ask(Environment.ProcessPath!, folder, TimeSpan.FromSeconds(timeout), "DOTNET_ROOT").Count.ToString(); }
    catch (CloudException error) { return error.Failure.Reason ?? error.Failure.Problem.ToString(); }
}
static string Reply(string response, string id = "list", string subtype = "success") =>
    $$$"""{"type":"control_response","response":{"subtype":"{{{subtype}}}","request_id":"{{{id}}}","response":{{{response}}}}}""";
var list = Reply("""{"status":"ok","sessions":[{},{}]}""");
Check("the list is read", Ask($"expect list_cloud_sessions\n{list}\nwait") == "2");
Check("other lines are passed over", Ask($"hello\n{{}}\n{Reply("{}", id: "other")}\n{list}") == "2");
Check("a list of a megabyte", Ask("megabyte") == "1");
Check("much said to the side does not block it", Ask($"noise\n{list}") == "2");
Check("not signed in", Ask(Reply("""{"status":"unavailable","reason":"not_signed_in"}""")) == "SignedOut");
Check("no network", Ask(Reply("""{"status":"unavailable","reason":"temporarily_unavailable"}""")) == "NoAnswer");
Check("a refusal comes with its reason", Ask(Reply("""{"status":"unavailable","reason":"not_allowed","message":"Not from this computer."}""")) == "Not from this computer.");
Check("a refusal without a reason", Ask(Reply("""{"status":"unavailable","reason":"not_allowed","message":""}""")) == "NoAnswer");
Check("an old Claude Code", Ask(Reply("null", subtype: "error")) == "Unsupported");
Check("one that quits at once", Ask("") == "NoAnswer");
Environment.SetEnvironmentVariable("ANTHROPIC_API_KEY", "secret");
Check("the arguments and variables it gets", Ask($"check\n{list}") == "2");
try
{
    CloudChats.Ask(Path.Combine(root, "nothing.exe"), root, TimeSpan.FromSeconds(1));
    Check("no Claude Code", false);
}
catch (CloudException error) { Check("no Claude Code", error.Failure.Problem == CloudProblem.NoClaude); }
{
    var clock = Stopwatch.StartNew();
    Check("one that hangs", Ask("hang", timeout: 2) == "NoAnswer");
    Check("does not hang the app", clock.Elapsed < TimeSpan.FromSeconds(8));
}

{
    Check("no Claude Code anywhere", CloudChats.Executable(folders) is null);
    foreach (var (name, program) in new[]
    {
        ("the app's copy", Path.Combine(folders.Roaming, "Claude", "claude-code", "2.1", "claude.exe")),
        ("a newer copy, one folder deeper, in the new place", Path.Combine(folders.Local, "Claude-Data", "claude_pzs8sxrjxfjjc", "claude-code", "2.2", "abc", "claude.exe")),
        ("the user's own copy comes first", Path.Combine(folders.Home, ".local", "bin", "claude.exe")),
    })
    {
        Directory.CreateDirectory(Path.GetDirectoryName(program)!);
        File.WriteAllText(program, "");
        if (name == "the app's copy") File.SetLastWriteTimeUtc(program, DateTime.UtcNow.AddDays(-1));
        Check(name, CloudChats.Executable(folders) == program);
    }
}

// Words

Chat Since(DateTimeOffset since, ChatState state = ChatState.Free) => new() { Id = "1", Title = "", State = state, Since = since };
foreach (var since in new[] { DateTimeOffset.MinValue, DateTimeOffset.MaxValue })
{
    foreach (var state in new[] { ChatState.Free, ChatState.Working }) Check($"a date of {since} does not crash", Words.TimeOf(Since(since, state), now).Length > 0);
}
foreach (var (seconds, idle, busy) in new[] { (5, "now", "0:05"), (754, "12m", "12:34"), (3754, "1h", "1:02:34"), (90_000, "1d", "25:00:00") })
{
    Check($"{seconds} seconds", Words.TimeOf(Since(now.AddSeconds(-seconds)), now) == idle && Words.TimeOf(Since(now.AddSeconds(-seconds), ChatState.Working), now) == busy);
}
Words.Russian = true;
Check("Russian plurals", string.Join(", ", new[] { 0, 1, 2, 5, 11, 12, 21, 24, 111 }.Select(Words.Chats))
    == "0 чатов, 1 чат, 2 чата, 5 чатов, 11 чатов, 12 чатов, 21 чат, 24 чата, 111 чатов");
Words.Russian = false;

// Shortcuts and settings

var ctrlShift = KeyModifiers.Ctrl | KeyModifiers.Shift;
Check("Ctrl+Alt+C is allowed", Shortcut.Standard is { IsSafe: true, Name: "Ctrl+Alt+C" });
Check("Ctrl+C and a bare letter are not", !new Shortcut('C', KeyModifiers.Ctrl).IsSafe && !new Shortcut('C', KeyModifiers.None).IsSafe);
Check("F5 alone is allowed", new Shortcut(0x74, KeyModifiers.None) is { IsSafe: true, Name: "F5" });
Check("a saved shortcut is restored", Shortcut.FromSaved(['K', (int)ctrlShift]) == new Shortcut('K', ctrlShift));
foreach (var saved in new int[]?[] { null, [67, 0], [-1, 3], [0, 3], [70_000, 3], [67, 16], [67, int.MaxValue], [67], [1, 2, 3] })
{
    Check($"damaged settings {JsonSerializer.Serialize(saved)}", Shortcut.FromSaved(saved) is null);
}
{
    var folder = Path.Combine(root, "settings");
    Check("the first start", new Settings(folder) is { CloudChats: false } fresh && fresh.PanelShortcut == Shortcut.Standard);
    var settings = new Settings(folder);
    settings.SetCloudChats(true);
    settings.Set(new Shortcut('K', ctrlShift));
    Check("choices are kept", new Settings(folder) is { CloudChats: true } kept && kept.PanelShortcut == new Shortcut('K', ctrlShift));
    settings.Set(null);
    Check("a removed shortcut stays removed", new Settings(folder).PanelShortcut is null);
    settings.Set(Shortcut.Standard);
    Check("and can be brought back", new Settings(folder).PanelShortcut == Shortcut.Standard);
    foreach (var text in new[] { "", "{", "[]", "null", """{"PanelShortcut":"x"}""" })
    {
        File.WriteAllText(Path.Combine(folder, "settings.json"), text);
        Check($"damaged settings {text}", new Settings(folder).PanelShortcut == Shortcut.Standard);
    }
}

// The monitor

{
    Chats(new() { ["status"] = "busy" });
    var monitor = new ChatMonitor(folders);
    using var changed = new AutoResetEvent(false);
    monitor.Changed += () => changed.Set();
    monitor.Start();
    Check("the monitor finds a chat", changed.WaitOne(5000) && monitor.Chats is [{ State: ChatState.Working }]);
    File.Delete(Path.Combine(sessions, "1.json"));
    Check("and sees it go", changed.WaitOne(8000) && monitor.Chats.Count == 0);
}

Directory.Delete(root, recursive: true);
Console.WriteLine($"passed {passed}, failed {failed}");
return failed == 0 ? 0 : 1;

/// <summary>Does what play.txt in the current folder says, line by line; a line that is not a command is printed.</summary>
internal static class FakeClaude
{
    public static int Run()
    {
        foreach (var line in File.ReadAllLines("play.txt"))
        {
            switch (line)
            {
                case "wait": Console.In.ReadToEnd(); break;
                case "hang": Thread.Sleep(60_000); break;
                case "noise": Console.Error.WriteLine(new string('x', 1_000_000)); break;
                case "megabyte":
                    Console.WriteLine($$$"""{"type":"control_response","response":{"subtype":"success","request_id":"list","response":{"sessions":[{"title":"{{{new string('x', 1_000_000)}}}"}]} } }""");
                    break;
                case "check":
                    var arguments = Environment.GetCommandLineArgs();
                    if (arguments[^1] != "" || arguments[^2] != "--setting-sources") return 1;
                    if (Environment.GetEnvironmentVariable("ANTHROPIC_API_KEY") != null || Environment.GetEnvironmentVariable("DISABLE_AUTOUPDATER") != "1") return 1;
                    break;
                case var text when text.StartsWith("expect "):
                    if (Console.In.ReadLine()?.Contains(text[7..]) != true) return 1;
                    break;
                default: Console.WriteLine(line); break;
            }
        }
        return 0;
    }
}
