namespace ClaudeChats;

public enum CloudPhase { Off, Asking, Shown, Failed }

public sealed record CloudStatus(CloudPhase Phase, int Count = 0, CloudFailure? Failure = null);

/// <summary>Polls the chats and tells when something changed.</summary>
public sealed class ChatMonitor(ClaudeFolders folders)
{
    /// <summary>Raised on a background thread.</summary>
    public event Action? Changed;
    public IReadOnlyList<Chat> Chats { get; private set; } = [];
    public CloudStatus Cloud { get; private set; } = new(CloudPhase.Off);

    private readonly Collector collector = new(folders);
    private readonly Lock gate = new();
    private Timer? timer;

    private List<Chat> cloudChats = [];
    private bool cloudAsking;
    /// <summary>Grows each time the cloud chats are switched, so that an answer to an earlier question is not taken.</summary>
    private int cloudTurn;
    /// <summary>In milliseconds since the computer started: a wall clock can be set back.</summary>
    private long? cloudAskedAt, cloudAnsweredAt;

    public void Start() => timer ??= new Timer(_ =>
    {
        // A slow pass is not joined by a second one.
        if (!gate.TryEnter()) return;
        try { Tick(); }
        finally { gate.Exit(); }
    }, null, TimeSpan.Zero, TimeSpan.FromSeconds(3));

    /// <summary>Off until the user turns it on: it is the only thing here that makes anything go to the network.</summary>
    public void SetCloud(bool on)
    {
        var turn = Interlocked.Increment(ref cloudTurn);
        Show(new CloudStatus(on ? CloudPhase.Asking : CloudPhase.Off));
        InBackground(() =>
        {
            if (turn != cloudTurn) return;
            cloudChats = [];
            cloudAskedAt = null;
            Tick();
        });
    }

    /// <summary>The panel is about to be looked at, so a list from almost a minute ago will not do.</summary>
    public void RefreshCloud() => InBackground(() => AskCloud(ifOlderThan: 10_000));

    private void InBackground(Action action) => Task.Run(() => { lock (gate) action(); });

    private void AskCloud(long ifOlderThan)
    {
        if (Cloud.Phase == CloudPhase.Off || cloudAsking || Environment.TickCount64 - cloudAskedAt < ifOlderThan) return;
        cloudAsking = true;
        cloudAskedAt = Environment.TickCount64;
        var turn = cloudTurn;
        Task.Run(() =>
        {
            List<Chat>? chats = null;
            var failure = new CloudFailure(CloudProblem.NoAnswer);
            try { chats = CloudChats.Fetch(folders, DateTimeOffset.UtcNow); }
            catch (CloudException error) { failure = error.Failure; }
            catch (Exception error) when (Files.IsExpected(error)) { }
            lock (gate)
            {
                cloudAsking = false;
                // Turned off, or off and on again, while Claude Code was busy with the answer.
                if (turn != cloudTurn) return;
                Take(chats, failure);
                Tick();
            }
        });
    }

    private void Take(List<Chat>? chats, CloudFailure failure)
    {
        if (chats != null)
        {
            cloudChats = CloudChats.KeepingStarts(chats, cloudChats);
            cloudAnsweredAt = Environment.TickCount64;
            Show(new CloudStatus(CloudPhase.Shown, chats.Count));
            return;
        }
        // One failed try is no reason for the chats to vanish, but old statuses would mislead.
        if (cloudAnsweredAt is not { } answered || Environment.TickCount64 - answered > 600_000) cloudChats = [];
        Show(new CloudStatus(CloudPhase.Failed, Failure: failure));
    }

    private void Show(CloudStatus status)
    {
        if (Cloud == status) return;
        Cloud = status;
        Changed?.Invoke();
    }

    private void Tick()
    {
        AskCloud(ifOlderThan: 60_000);
        var chats = Chat.Sorted(collector.Collect(DateTimeOffset.UtcNow).Concat(cloudChats));
        if (chats.SequenceEqual(Chats)) return;
        Chats = chats;
        Changed?.Invoke();
    }
}
