using System.ComponentModel;
using System.Diagnostics;
using System.Text;
using System.Text.Json;

namespace ClaudeChats;

public enum CloudProblem { NoClaude, SignedOut, Unsupported, NoAnswer, Refused }

/// <param name="Reason">For a refusal, the sentence Claude Code gives for a person to read.</param>
public sealed record CloudFailure(CloudProblem Problem, string? Reason = null);

internal sealed class CloudException(CloudFailure failure) : Exception(failure.ToString())
{
    public CloudException(CloudProblem problem) : this(new CloudFailure(problem)) { }
    public CloudFailure Failure => failure;
}

/// <summary>
/// Asks Claude Code for the account's cloud chats. Claude Code signs in by itself, so this app never sees the login.
/// It is asked for the list only: no model runs and nothing is changed.
/// </summary>
internal static class CloudChats
{
    /// <summary>A chat with nothing new for this long is no longer "open". One that waits for the user stays, whatever its age.</summary>
    private static readonly TimeSpan forgottenAfter = TimeSpan.FromDays(1);
    /// <summary>The machine of a new chat starts within this time, or something is wrong with it. The Claude app waits as long.</summary>
    private static readonly TimeSpan startsWithin = TimeSpan.FromMinutes(10);

    public static List<Chat> Fetch(ClaudeFolders folders, DateTimeOffset now)
    {
        var claude = Executable(folders) ?? throw new CloudException(CloudProblem.NoClaude);
        Directory.CreateDirectory(folders.Cloud);
        return Chats(Ask(claude, folders.Cloud, TimeSpan.FromSeconds(20)), now);
    }

    // The list

    public static List<Chat> Chats(IEnumerable<JsonElement> rows, DateTimeOffset now) => [.. rows.Select(row => ToChat(row, now)).OfType<Chat>()];

    private static Chat? ToChat(JsonElement row, DateTimeOffset now)
    {
        // "bridge" is Remote Control: such a chat runs on a computer, and if on this one, it is in the list already.
        if (row.Text("id") is not { } id || !Chat.IsCloudSession(id) || row.Text("environment_kind") is null or "bridge") return null;
        string?[] words = [row.Text("status"), row.Text("lifecycle_status"), row.Text("worker_status")];
        if (words.Contains("archived")) return null;
        var starting = words.Contains("pending");
        if ((Date(row, "last_event_at") ?? Date(row, "updated_at") ?? Date(row, "created_at")) is not { } changed) return null;

        var chat = new Chat { Id = id, Title = Collector.OneLine(row.Text("title")) ?? "", Since = changed, CloudSession = id };
        var summary = row.Object("summary") ?? default;
        var outcome = summary.Text("status_category");
        if (words.Contains("requires_action"))
        {
            chat.State = ChatState.Waiting;
            chat.Need = ChatNeed.Answer;
        }
        else if (words.Contains("running") || (starting && now - changed < startsWithin))
        {
            chat.State = ChatState.Working;
        }
        else if (Date(row, "completed_at") >= changed)
        {
            // The user has marked it as completed.
        }
        else if (outcome is "need_input" or "blocked")
        {
            chat.State = ChatState.Waiting;
            chat.Detail = Collector.OneLine(summary.Text("needs_action"));
            chat.Need = ChatNeed.Answer;
        }
        else if (outcome == "failed" || words.Contains("failed"))
        {
            chat.State = ChatState.Waiting;
            chat.Detail = Collector.OneLine(summary.Text("status_detail"));
            chat.Need = ChatNeed.Failure;
        }
        else if (!starting && (row.Flag("unread") || now - changed < TimeSpan.FromHours(1)))
        {
            chat.State = ChatState.Done;
            chat.Detail = Collector.OneLine(summary.Text("status_detail"));
        }
        var canBeForgotten = chat.State is ChatState.Done or ChatState.Free || chat.Need == ChatNeed.Failure;
        return canBeForgotten && now - changed > forgottenAfter ? null : chat;
    }

    /// <summary>
    /// The service does not say when a turn began, only when something last happened in it. Keeping the first answer lets the
    /// time run on.
    /// </summary>
    public static List<Chat> KeepingStarts(List<Chat> chats, List<Chat> previous)
    {
        foreach (var chat in chats.Where(chat => chat.State == ChatState.Working))
        {
            if (previous.Find(before => before.Id == chat.Id && before.State == ChatState.Working) is { } before && before.Since < chat.Since) chat.Since = before.Since;
        }
        return chats;
    }

    private static DateTimeOffset? Date(JsonElement row, string name) => Transcript.Date(row.Text(name));

    // Claude Code

    /// <summary>
    /// The user's own Claude Code if there is one, otherwise the copy that the Claude app keeps for itself. PATH is not
    /// searched: a "claude" found there can be the Claude app, whose window would then open once a minute.
    /// </summary>
    public static string? Executable(ClaudeFolders folders)
    {
        const string name = "claude.exe";
        string[] own = [Path.Combine(folders.Home, ".local", "bin", name), Path.Combine(folders.Local, "Microsoft", "WinGet", "Links", name)];
        return own.FirstOrDefault(File.Exists)
            ?? (from data in folders.AppData
                from store in new[] { "claude-code", "claude-code-fixed" }
                from version in Files.FoldersIn(Path.Combine(data, store))
                from folder in Files.FoldersIn(version).Prepend(version)
                select Path.Combine(folder, name)).Where(File.Exists).MaxBy(File.GetLastWriteTimeUtc);
    }

    /// <summary>Without the user's settings, so none of their hooks and MCP servers start once a minute.</summary>
    private static readonly string[] arguments =
    [
        "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
        "--no-session-persistence", "--strict-mcp-config", "--setting-sources", "",
    ];

    /// <summary>What a program needs to run on Windows at all, and what Claude Code needs to reach the network.</summary>
    private static readonly string[] passed =
    [
        "ALLUSERSPROFILE", "APPDATA", "COMPUTERNAME", "ComSpec", "HOMEDRIVE", "HOMEPATH", "LOCALAPPDATA", "NUMBER_OF_PROCESSORS", "OS", "PATH",
        "PATHEXT", "PROCESSOR_ARCHITECTURE", "ProgramData", "ProgramFiles", "ProgramFiles(x86)", "ProgramW6432", "SystemDrive", "SystemRoot",
        "TEMP", "TMP", "USERDOMAIN", "USERNAME", "USERPROFILE", "windir",
        "CLAUDE_CODE_GIT_BASH_PATH", "HTTPS_PROXY", "HTTP_PROXY", "NO_PROXY", "NODE_EXTRA_CA_CERTS",
    ];

    /// <summary>Starts Claude Code, asks for the list and lets it go. Blocks for a second or so, <paramref name="timeout"/> at most.</summary>
    /// <param name="extra">More environment variables; the tests need them.</param>
    public static List<JsonElement> Ask(string claude, string folder, TimeSpan timeout, params string[] extra)
    {
        var start = new ProcessStartInfo(claude, arguments)
        {
            WorkingDirectory = folder, UseShellExecute = false, CreateNoWindow = true,
            RedirectStandardInput = true, RedirectStandardOutput = true, RedirectStandardError = true,
        };
        var allowed = passed.Concat(extra).ToHashSet(StringComparer.OrdinalIgnoreCase);
        foreach (var name in start.Environment.Keys.Where(name => !allowed.Contains(name)).ToList()) start.Environment.Remove(name);
        start.Environment["DISABLE_AUTOUPDATER"] = "1"; // It would be cut off halfway.

        Process process;
        try { process = Process.Start(start)!; }
        catch (Exception error) when (error is Win32Exception or IOException) { throw new CloudException(CloudProblem.NoClaude); }
        using (process)
        {
            try
            {
                process.ErrorDataReceived += delegate { }; // Read only so that the program never waits for somebody to read it.
                process.BeginErrorReadLine();
                try
                {
                    process.StandardInput.BaseStream.Write("{\"type\":\"control_request\",\"request_id\":\"list\",\"request\":{\"subtype\":\"list_cloud_sessions\"}}\n"u8);
                    process.StandardInput.BaseStream.Flush();
                }
                catch (IOException) { } // It has already quit; perhaps not without an answer.

                var output = process.StandardOutput.BaseStream;
                var reading = Task.Run(() => FindAnswer(output));
                if (!Task.WhenAny(reading).Wait(timeout)) throw new CloudException(CloudProblem.NoAnswer);
                return reading.GetAwaiter().GetResult();
            }
            finally { LetGo(process); }
        }
    }

    private static void LetGo(Process process)
    {
        try { process.StandardInput.Close(); } // The sign for it to quit.
        catch (IOException) { }
        try
        {
            if (!process.WaitForExit(2000)) process.Kill(entireProcessTree: true);
        }
        catch (Exception error) when (error is InvalidOperationException or Win32Exception or AggregateException) { } // It has just quit.
    }

    private static List<JsonElement> FindAnswer(Stream output)
    {
        using var reader = new StreamReader(output, new UTF8Encoding(false));
        try
        {
            while (reader.ReadLine() is { } line)
            {
                CloudFailure? failure = null;
                var rows = Json.Read(Encoding.UTF8.GetBytes(line), message => Answer(message, out failure));
                if (failure != null) throw new CloudException(failure);
                if (rows != null) return rows;
            }
        }
        catch (Exception error) when (error is IOException or ObjectDisposedException) { }
        throw new CloudException(CloudProblem.NoAnswer);
    }

    /// <summary>Null, and no failure, for a line about something else.</summary>
    private static List<JsonElement>? Answer(JsonElement message, out CloudFailure? failure)
    {
        failure = null;
        if (message.Text("type") != "control_response" || message.Object("response") is not { } response || response.Text("request_id") != "list") return null;
        if (response.Text("subtype") != "success" || response.Object("response") is not { } answer)
        {
            failure = new CloudFailure(CloudProblem.Unsupported);
            return null;
        }
        if (answer.Get("sessions")?.ValueKind == JsonValueKind.Array) return [.. answer.Items("sessions").Select(row => row.Clone())];
        failure = answer.Text("reason") switch
        {
            "not_signed_in" => new CloudFailure(CloudProblem.SignedOut),
            "temporarily_unavailable" => new CloudFailure(CloudProblem.NoAnswer),
            _ => answer.Text("message") is { Length: > 0 } why ? new CloudFailure(CloudProblem.Refused, why) : new CloudFailure(CloudProblem.NoAnswer),
        };
        return null;
    }
}
