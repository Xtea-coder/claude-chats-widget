using System.Text.RegularExpressions;

namespace ClaudeChats;

/// <summary>In the order the chats are listed.</summary>
public enum ChatState { Waiting, Working, Done, Free }

/// <summary>What a waiting chat needs when there is no question text to show.</summary>
public enum ChatNeed
{
    Answer, Permission, PlanReview,
    /// <summary>The last turn failed; the detail, if any, says how.</summary>
    Failure,
}

public sealed partial record Chat
{
    public required string Id { get; init; }
    public required string Title { get; init; }
    public ChatState State { get; set; } = ChatState.Free;
    /// <summary>Current step, the question for the user, or the outcome of the last turn.</summary>
    public string? Detail { get; set; }
    public ChatNeed? Need { get; set; }
    /// <summary>1-based number of the current step, and how many there are.</summary>
    public int? Step { get; set; }
    public int? Total { get; set; }
    public required DateTimeOffset Since { get; set; }
    /// <summary>The desktop app's session id; null for a chat that runs in a terminal.</summary>
    public string? AppSession { get; init; }
    /// <summary>The session id of a chat that runs in the cloud.</summary>
    public string? CloudSession { get; init; }

    public string? Session => AppSession ?? CloudSession;

    /// <summary>Opens the chat in the Claude app; null when there is nothing to open.</summary>
    public string? Link => Session is { } id ? $"claude://claude.ai/epitaxy/{id}" : null;

    /// <summary>The only forms of session id that are ever put into a link.</summary>
    public static bool IsAppSession(string id) => AppId().IsMatch(id);
    public static bool IsCloudSession(string id) => CloudId().IsMatch(id);

    [GeneratedRegex(@"\Alocal_[0-9a-f-]{36}\z")] private static partial Regex AppId();
    [GeneratedRegex(@"\Asession_[0-9A-Za-z]{10,60}\z")] private static partial Regex CloudId();

    /// <summary>Those that wait for the user come first, then the latest.</summary>
    public static List<Chat> Sorted(IEnumerable<Chat> chats) =>
        [.. chats.OrderBy(chat => chat.State).ThenByDescending(chat => chat.Since).ThenBy(chat => chat.Id, StringComparer.Ordinal)];
}
