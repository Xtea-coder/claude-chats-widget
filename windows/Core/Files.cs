using System.Text.Json;

namespace ClaudeChats;

/// <summary>
/// Reads files that Claude is writing at the same moment. On Windows an ordinary read forbids others to write or replace
/// the file while it is open, so every file of Claude's is opened through here, with everything allowed to others.
/// </summary>
internal static class Files
{
    public static FileStream Open(string path) =>
        new(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete, bufferSize: 0);

    public static byte[]? Read(string path)
    {
        try
        {
            using var file = Open(path);
            return ReadToEnd(file);
        }
        catch (Exception error) when (IsExpected(error)) { return null; }
    }

    /// <summary>The file can grow meanwhile, so its length is only a hint.</summary>
    public static byte[] ReadToEnd(FileStream file)
    {
        var data = new MemoryStream((int)Math.Clamp(file.Length - file.Position, 0, 64 << 20));
        file.CopyTo(data);
        return data.ToArray();
    }

    public static string[] In(string folder, string pattern)
    {
        try { return Directory.GetFiles(folder, pattern); }
        catch (Exception error) when (IsExpected(error)) { return []; }
    }

    public static string[] FoldersIn(string folder)
    {
        try { return Directory.GetDirectories(folder); }
        catch (Exception error) when (IsExpected(error)) { return []; }
    }

    public static bool IsExpected(Exception error) => error is IOException or UnauthorizedAccessException;
}

/// <summary>Other programs' JSON: any field can be missing or of another type, and then it is null.</summary>
internal static class Json
{
    private static readonly JsonDocumentOptions options = new() { MaxDepth = 512 };

    /// <summary>Null unless the data is a whole JSON object that <paramref name="take"/> makes sense of.</summary>
    public static T? Read<T>(ReadOnlyMemory<byte> data, Func<JsonElement, T?> take) where T : class
    {
        try
        {
            using var document = JsonDocument.Parse(data, options);
            return document.RootElement.ValueKind == JsonValueKind.Object ? take(document.RootElement) : null;
        }
        // The second is what half of an emoji in a name causes.
        catch (Exception error) when (error is JsonException or InvalidOperationException) { return null; }
    }

    public static JsonElement? Get(this JsonElement element, string name) =>
        element.ValueKind == JsonValueKind.Object && element.TryGetProperty(name, out var value) ? value : null;

    public static JsonElement? Object(this JsonElement element, string name) =>
        element.Get(name) is { ValueKind: JsonValueKind.Object } value ? value : null;

    public static IEnumerable<JsonElement> Items(this JsonElement element, string name) =>
        element.Get(name) is { ValueKind: JsonValueKind.Array } value ? value.EnumerateArray() : [];

    public static string? Text(this JsonElement element, string name)
    {
        if (element.Get(name) is not { ValueKind: JsonValueKind.String } value) return null;
        try { return value.GetString(); }
        catch (InvalidOperationException) { return null; }
    }

    public static bool Flag(this JsonElement element, string name) => element.Get(name)?.ValueKind == JsonValueKind.True;

    public static int? Int(this JsonElement element) =>
        element.ValueKind == JsonValueKind.Number && element.TryGetInt32(out var value) ? value : null;

    /// <summary>Null for anything outside 1970–2100: such a number is damage, not a date.</summary>
    public static DateTimeOffset? Milliseconds(this JsonElement element, string name) =>
        element.Get(name) is { ValueKind: JsonValueKind.Number } value && value.TryGetDouble(out var number) && number is >= 0 and <= 4_102_444_800_000
            ? DateTimeOffset.UnixEpoch.AddMilliseconds(number) : null;
}

/// <summary>JSON files that are read again only when they have changed.</summary>
internal sealed class JsonFiles<T>(Func<JsonElement, T?> take) where T : class
{
    private readonly Dictionary<string, (DateTime Modified, long Length, T Value)> known = [];

    public (T Value, DateTimeOffset Modified)? Get(string path)
    {
        var file = new FileInfo(path);
        if (!file.Exists)
        {
            known.Remove(path);
            return null;
        }
        // Taken before the reading: if the file changes in between, the next pass sees a new stamp and reads it again.
        var (modified, length) = (file.LastWriteTimeUtc, file.Length);
        if (!known.TryGetValue(path, out var last) || last.Modified != modified || last.Length != length)
        {
            if (Files.Read(path) is { } data && Json.Read(data, take) is { } value) known[path] = last = (modified, length, value);
            // A file caught half-written keeps what it said a moment ago.
            else if (last.Value is null) return null;
        }
        return (last.Value, new DateTimeOffset(last.Modified));
    }

    public void ForgetAllBut(ICollection<string> paths)
    {
        foreach (var path in known.Keys.Except(paths).ToList()) known.Remove(path);
    }
}
