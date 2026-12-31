using System.Globalization;
using System.Text.Json;

namespace ClaudeChats;

/// <summary>
/// Follows one chat's transcript and keeps the few facts the panel shows.
/// Transcripts reach hundreds of megabytes, so only the tail is read, then only what was appended.
/// </summary>
internal sealed class Transcript(string path)
{
    public sealed class Step(string text, string status)
    {
        public string Text => text;
        public string Status { get; set; } = status;
    }

    /// <summary>The text is null for a plan to review and for a question that cannot be read.</summary>
    public sealed record Question(ChatNeed Need, string? Text = null);
    public sealed record Ending(string? Recap, string? Ask, bool Blocked, DateTimeOffset At);

    public List<Step> Steps { get; private set; } = [];
    /// <summary>When the plan last changed.</summary>
    public DateTimeOffset StepsAt { get; private set; } = DateTimeOffset.MinValue;
    public Ending? Outcome { get; private set; }

    private readonly List<(string Id, Question Question, DateTimeOffset At)> questions = [];
    private bool sawOrphanUpdate;
    private long offset;
    private byte[] rest = [];

    /// <summary>The unanswered question, unless the user has moved on with a new message since.</summary>
    public Question? OpenQuestion(DateTimeOffset? prompt)
    {
        if (questions.Count == 0) return null;
        var (_, question, at) = questions[^1];
        return at >= (prompt ?? DateTimeOffset.MinValue) || at == DateTimeOffset.MinValue ? question : null;
    }

    public void Refresh()
    {
        try
        {
            if (offset > 0 && new FileInfo(path).Length == offset) return;
            using var file = Files.Open(path);
            var size = file.Length;
            if (offset == 0 || size < offset)
            {
                foreach (var window in new long[] { 2 << 20, 8 << 20, 32 << 20 })
                {
                    Reset();
                    var start = Math.Max(0, size - window);
                    Read(file, start, skippingPartialLine: start > 0);
                    if (start == 0 || (!sawOrphanUpdate && (Steps.Count > 0 || Outcome != null))) break;
                }
            }
            else if (size > offset)
            {
                Read(file, offset, skippingPartialLine: false);
            }
        }
        catch (Exception error) when (Files.IsExpected(error)) { } // The next pass tries again.
    }

    private void Reset()
    {
        Steps = [];
        Outcome = null;
        questions.Clear();
        rest = [];
        sawOrphanUpdate = false;
    }

    private void Read(FileStream file, long start, bool skippingPartialLine)
    {
        file.Position = start;
        var added = Files.ReadToEnd(file);
        offset = start + added.Length;
        ReadOnlyMemory<byte> data = rest.Length == 0 ? added : (byte[])[.. rest, .. added];
        if (skippingPartialLine && data.Span.IndexOf((byte)'\n') is >= 0 and var partial) data = data[(partial + 1)..];
        int end;
        while ((end = data.Span.IndexOf((byte)'\n')) >= 0)
        {
            Consume(data[..end]);
            data = data[(end + 1)..];
        }
        rest = data.ToArray();
    }

    private void Consume(ReadOnlyMemory<byte> line)
    {
        var text = line.Span;
        var interesting = text.IndexOf("update_plan"u8) >= 0 || text.IndexOf("wrap_up"u8) >= 0 || text.IndexOf("AskUserQuestion"u8) >= 0
            || text.IndexOf("ExitPlanMode"u8) >= 0 || text.IndexOf("TodoWrite"u8) >= 0
            || (questions.Count > 0 && text.IndexOf("tool_use_id"u8) >= 0);
        if (interesting) Json.Read(line, Take);
    }

    private object? Take(JsonElement entry)
    {
        if (entry.Flag("isSidechain") || entry.Object("message") is not { } message) return null;
        var at = Date(entry.Text("timestamp")) ?? DateTimeOffset.MinValue;
        foreach (var part in message.Items("content"))
        {
            switch (part.Text("type"))
            {
                case "tool_result" when part.Text("tool_use_id") is { } id:
                    questions.RemoveAll(question => question.Id == id);
                    break;
                case "tool_use" when part.Text("name") is { } name:
                    Apply(name, part.Object("input") ?? default, part.Text("id") ?? "", at);
                    break;
            }
        }
        return null;
    }

    private void Apply(string name, JsonElement input, string id, DateTimeOffset at)
    {
        if (name.EndsWith("__update_plan", StringComparison.Ordinal))
        {
            UpdatePlan(input);
            StepsAt = at;
        }
        else if (name.EndsWith("__wrap_up", StringComparison.Ordinal))
        {
            Outcome = new Ending(input.Text("recap"), input.Text("ask"), input.Flag("blocked"), at);
            Steps = [];
            sawOrphanUpdate = false;
        }
        else if (name == "TodoWrite")
        {
            Steps = ReadSteps(input, "todos");
            StepsAt = at;
        }
        else if (name == "AskUserQuestion")
        {
            var first = input.Items("questions").Select(question => question.Text("question")).FirstOrDefault();
            questions.Add((id, new Question(ChatNeed.Answer, first), at));
        }
        else if (name == "ExitPlanMode")
        {
            questions.Add((id, new Question(ChatNeed.PlanReview), at));
        }
    }

    private void UpdatePlan(JsonElement input)
    {
        if (input.Get("items") != null)
        {
            Steps = ReadSteps(input, "items");
            sawOrphanUpdate = false;
            return;
        }
        if (Steps.Count == 0)
        {
            sawOrphanUpdate = true;
            return;
        }
        if (input.Flag("advance") && Steps.Find(step => step.Status == "pending") is { } next)
        {
            Replace("in_progress", "completed");
            next.Status = "in_progress";
        }
        // The numbers come from a model and can be anything.
        foreach (var number in input.Items("done"))
        {
            if (StepAt(number) is { } done) done.Status = "completed";
        }
        if (input.Get("start") is { } start && StepAt(start) is { } current)
        {
            Replace("in_progress", "pending");
            current.Status = "in_progress";
        }
    }

    private Step? StepAt(JsonElement number) => number.Int() is { } n && n >= 1 && n <= Steps.Count ? Steps[n - 1] : null;

    private void Replace(string status, string with)
    {
        foreach (var step in Steps.Where(step => step.Status == status)) step.Status = with;
    }

    private static List<Step> ReadSteps(JsonElement input, string name) =>
        [.. from item in input.Items(name)
            let text = item.Text("activeForm") ?? item.Text("content")
            where text != null
            select new Step(text, item.Text("status") ?? "pending")];

    internal static DateTimeOffset? Date(string? text) =>
        DateTimeOffset.TryParse(text, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal, out var date) ? date : null;
}
