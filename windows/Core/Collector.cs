using System.ComponentModel;
using System.Diagnostics;
using System.Globalization;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace ClaudeChats;

/// <summary>Reads the chats Claude Code has open on this computer. Read-only, and nothing leaves the machine.</summary>
internal sealed partial class Collector(ClaudeFolders folders, Func<int, DateTimeOffset?>? processStart = null)
{
    private sealed record Session(int Pid, string Id)
    {
        public string? ProcStart, Cwd, Name, Status, WaitingFor, HostSession;
        public DateTimeOffset? PromptedAt, StatusUpdatedAt, StartedAt;
    }

    private sealed record AppRecord(string? Title, bool IsArchived, bool Interrupted, DateTimeOffset? LastTurnEdgeAt, DateTimeOffset? LastFocusedAt);

    private readonly Func<int, DateTimeOffset?> processStart = processStart ?? StartOf;
    private readonly JsonFiles<Session> sessions = new(ReadSession);
    private readonly JsonFiles<AppRecord> records = new(ReadRecord);
    private Dictionary<string, Transcript> transcripts = [];

    public List<Chat> Collect(DateTimeOffset now)
    {
        var files = Files.In(folders.Sessions, "*.json");
        sessions.ForgetAllBut(files);
        // One chat can be open in two terminals; the one that changed last speaks for it.
        Dictionary<string, (Session Session, DateTimeOffset Started)> live = [];
        foreach (var file in files)
        {
            if (sessions.Get(file) is not var (session, written) || IsOwn(session.Cwd)) continue;
            if (Started(session, written) is not { } started) continue;
            if (live.TryGetValue(session.Id, out var other) && Nullable.Compare(other.Session.StatusUpdatedAt, session.StatusUpdatedAt) >= 0) continue;
            live[session.Id] = (session, started);
        }
        transcripts = transcripts.Where(known => live.ContainsKey(known.Key)).ToDictionary();
        return Chat.Sorted(live.Values.Select(item => ToChat(item.Session, item.Started, now)).OfType<Chat>());
    }

    private static Session? ReadSession(JsonElement file)
    {
        // Ids become parts of paths, so nothing like "../" may get through.
        if (file.Get("pid")?.Int() is not { } pid || file.Text("sessionId") is not { } id || !FileName().IsMatch(id)) return null;
        return new Session(pid, id)
        {
            ProcStart = file.Text("procStart"), Cwd = file.Text("cwd"), Name = file.Text("name"), Status = file.Text("status"),
            WaitingFor = file.Text("waitingFor"), HostSession = file.Text("hostSessionId"),
            PromptedAt = file.Milliseconds("promptedAt"), StatusUpdatedAt = file.Milliseconds("statusUpdatedAt"), StartedAt = file.Milliseconds("startedAt"),
        };
    }

    private static AppRecord ReadRecord(JsonElement file) => new(
        file.Text("title"), file.Flag("isArchived"), file.Flag("lastTurnStopped") || file.Flag("lastTurnCutShort"),
        file.Milliseconds("lastTurnEdgeAt"), file.Milliseconds("lastFocusedAt"));

    /// <summary>When the chat's process started. Null if it is gone, or if its number now belongs to another program.</summary>
    private DateTimeOffset? Started(Session session, DateTimeOffset written)
    {
        if (session.Pid <= 0 || processStart(session.Pid) is not { } start) return null;
        // The chat writes this file itself, so a process younger than the file has only inherited the number.
        if (start > written.AddSeconds(2)) return null;
        // Claude Code also records the start, but in what form it does so on Windows is not known. The form it has on a Mac
        // is checked, in UTC or, to a whole time zone, in local time; any other is passed over.
        var text = string.Join(' ', (session.ProcStart ?? "").Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries));
        if (DateTimeOffset.TryParseExact(text, "ddd MMM d HH:mm:ss yyyy", CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var recorded))
        {
            var gap = Math.Abs((recorded - start).TotalSeconds);
            var odd = gap % 900;
            if (gap > 14 * 3600 + 2 || Math.Min(odd, 900 - odd) > 2) return null;
        }
        return start;
    }

    private static DateTimeOffset? StartOf(int pid)
    {
        try
        {
            using var process = Process.GetProcessById(pid);
            return new DateTimeOffset(process.StartTime);
        }
        // Gone, gone just now, or another user's.
        catch (Exception error) when (error is ArgumentException or InvalidOperationException or Win32Exception or NotSupportedException) { return null; }
    }

    private Chat? ToChat(Session session, DateTimeOffset started, DateTimeOffset now)
    {
        var appSession = session.HostSession is { } host && Chat.IsAppSession(host) ? host : null;
        var record = appSession is null ? null : Record(appSession);
        if (record?.IsArchived == true) return null;
        var transcript = TranscriptOf(session.Id);
        transcript?.Refresh();

        var changed = session.StatusUpdatedAt ?? session.StartedAt ?? started;
        var prompted = session.PromptedAt;
        var question = transcript?.OpenQuestion(prompted);
        var chat = new Chat
        {
            Id = session.Id, Title = OneLine(session.Name ?? record?.Title) ?? LastFolder(session.Cwd), Since = changed, AppSession = appSession,
        };

        if (session.Status == "waiting" || question != null)
        {
            chat.State = ChatState.Waiting;
            chat.Detail = OneLine(question?.Text);
            if (chat.Detail is null)
            {
                chat.Need = question?.Need
                    ?? (session.WaitingFor?.Contains("permission", StringComparison.OrdinalIgnoreCase) == true ? ChatNeed.Permission : ChatNeed.Answer);
            }
        }
        else if (session.Status == "busy")
        {
            chat.State = ChatState.Working;
            chat.Since = prompted ?? changed;
            // A plan finished before the last message belongs to the previous task.
            if (transcript?.Steps is { Count: > 0 } steps
                && (transcript.StepsAt >= (prompted ?? DateTimeOffset.MinValue) || steps.Exists(step => step.Status != "completed")))
            {
                var current = steps.Find(step => step.Status == "in_progress") ?? steps.Find(step => step.Status != "completed") ?? steps[^1];
                chat.Detail = OneLine(current.Text);
                chat.Step = Math.Min(steps.Count(step => step.Status == "completed") + 1, steps.Count);
                chat.Total = steps.Count;
            }
        }
        else if (prompted != null || record?.LastTurnEdgeAt != null) // Otherwise nothing has been asked here yet.
        {
            var outcome = transcript?.Outcome is { } ending && ending.At >= (prompted ?? DateTimeOffset.MinValue) ? ending : null;
            var finished = record?.LastTurnEdgeAt ?? changed;
            var unread = finished > (record?.LastFocusedAt ?? DateTimeOffset.MaxValue);
            if (outcome is { Blocked: true } && OneLine(outcome.Ask) is { } ask)
            {
                chat.State = ChatState.Waiting;
                chat.Detail = ask;
            }
            else if (record?.Interrupted != true && (unread || now - finished < TimeSpan.FromHours(1)))
            {
                chat.State = ChatState.Done;
                chat.Detail = FirstSentence(outcome?.Recap);
            }
            chat.Since = finished;
        }
        return chat;
    }

    private Transcript? TranscriptOf(string id)
    {
        if (transcripts.TryGetValue(id, out var known)) return known;
        var path = Files.FoldersIn(folders.Projects).Select(folder => Path.Combine(folder, id + ".jsonl")).FirstOrDefault(File.Exists);
        return path is null ? null : transcripts[id] = new Transcript(path);
    }

    /// <summary>After the Claude app has moved its data, an old copy can remain; the one changed last is the true one.</summary>
    private AppRecord? Record(string id) =>
        folders.AppData.Select(data => Path.Combine(data, "claude-code-sessions"))
            .SelectMany(Files.FoldersIn).SelectMany(Files.FoldersIn) // An account, then an organization.
            .Select(organization => records.Get(Path.Combine(organization, id + ".json")))
            .OfType<(AppRecord Value, DateTimeOffset Modified)>()
            .OrderByDescending(record => record.Modified).Select(record => record.Value).FirstOrDefault();

    /// <summary>Sessions in this folder are the app's own.</summary>
    private bool IsOwn(string? cwd)
    {
        if (string.IsNullOrEmpty(cwd)) return false;
        try { return string.Equals(Plain(cwd), Plain(folders.Cloud), StringComparison.OrdinalIgnoreCase); }
        catch (Exception error) when (error is ArgumentException or NotSupportedException or IOException) { return false; }

        static string Plain(string path) => Path.TrimEndingDirectorySeparator(Path.GetFullPath(path));
    }

    private static string LastFolder(string? path) => path?.TrimEnd('/', '\\').Split('/', '\\')[^1] ?? "";

    internal static string? OneLine(string? text)
    {
        if (text is null) return null;
        var line = string.Join(' ', text.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries));
        if (line.Length <= 120) return line.Length == 0 ? null : line;
        // By whole characters, so that no emoji is cut in half.
        var characters = new StringInfo(line);
        return characters.LengthInTextElements <= 120 ? line : characters.SubstringByTextElements(0, 120);
    }

    private static string? FirstSentence(string? text) => OneLine(text) is { } line ? SentenceEnd().Split(line, 2)[0] : null;

    [GeneratedRegex(@"\A[A-Za-z0-9_-]{1,100}\z")] private static partial Regex FileName();
    [GeneratedRegex(@"[.!?](?=\s)")] private static partial Regex SentenceEnd();
}
