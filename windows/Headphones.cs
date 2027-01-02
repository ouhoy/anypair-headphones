namespace SpacePro;

enum Link { Connecting, Ready, Silent, Disconnected }

record Pair(string Id, string Name)
{
    /// A new one each time: it remembers what the headphones said.
    public ILanguage Language => Brand.LanguageOf(Name) ?? new Soundpeats();
    /// oraimo with a JieLi chip. The others use a serial port service.
    public bool UsesLowEnergy => Language is JieLi;
}

/// Holds the control channel only while the panel is open: the headphones answer one client at a
/// time, so keeping it would lock out the phone app. Everything here runs on the UI thread.
sealed class Headphones
{
    public Link Link { get; private set; } = Link.Connecting;
    /// The pairs that are connected and can be controlled, and the one being shown.
    public List<Pair> Pairs { get; private set; } = [];
    public Pair? Shown { get; private set; }
    /// Headphones that are connected but can't be controlled. Only looked for when there are none that can.
    public string? Unsupported { get; private set; }
    /// Only the settings the headphones have answered, so a model without one of them just doesn't show it.
    public Dictionary<Setting, byte> Values { get; private set; } = [];
    public event Action? Changed;

    /// The pair picked in the panel. Without one, it's the pair the sound plays through.
    string? chosen;
    /// The last settings of the pairs that aren't shown, so that switching back shows them right away.
    readonly Dictionary<string, Dictionary<Setting, byte>> remembered = [];
    Connection? connection;
    ILanguage language = new Soundpeats();
    /// Clicks from before the headphones had answered the first questions. They're sent as soon as they have: some refuse
    /// changes until they've been asked something, or want the noise mode together with the strength they answered.
    readonly Dictionary<Setting, byte> early = [];
    bool hasAnswered;
    /// The noise mode the headphones still have to accept.
    byte? wantedNoise;
    int replyCount;
    TaskCompletionSource reply = new();
    CancellationTokenSource? cancel;
    CancellationTokenSource closing = new();
    Task loop = Task.CompletedTask;
    Task lastRequest = Task.CompletedTask;
    /// No opening a pair before this.
    readonly Dictionary<string, DateTime> holds = [];

    bool IsOpen => connection?.IsOpen == true;

    public void Start()
    {
        closing.Cancel();
        if (cancel != null) return;
        chosen = null;
        Begin();
    }

    void Begin()
    {
        cancel = new();
        loop = Run(loop, cancel.Token);
    }

    public void Show(Pair pair)
    {
        if (pair.Id == Shown?.Id) return;
        chosen = pair.Id;
        cancel?.Cancel();
        HangUp();
        Begin();
    }

    public async void Stop()
    {
        closing.Cancel();
        var stay = (closing = new()).Token;
        // The panel can close before the last click has arrived.
        for (int i = 0; i < 100 && !stay.IsCancellationRequested && (early.Count > 0 || wantedNoise != null); i++) await Sleep(100, stay);
        if (stay.IsCancellationRequested) return;
        cancel?.Cancel();
        cancel = null;
        early.Clear();
        HangUp();
    }

    /// Sent once, never retried: a repeated set replays its voice prompt. Polling shows what really happened.
    public void Set(Setting setting, byte value)
    {
        chosen = Shown?.Id; // stay with this pair, even if the change makes it reconnect
        Values[setting] = value;
        Changed?.Invoke();
        if (IsOpen && hasAnswered) _ = Send(setting, value);
        else early[setting] = value;
    }

    async Task Send(Setting setting, byte value)
    {
        if (Shown is not { } pair) return;
        if (setting == Setting.Noise && pair.UsesLowEnergy)
        {
            _ = Insist(value);
            return;
        }
        await Request(language.Set(setting, value));
        // SOUNDPEATS drop and remake the whole Bluetooth link about 5 s after this one. Those on Bluetooth LE carry on.
        if (setting == Setting.DualDevice && !pair.UsesLowEnergy) Hold(10, pair.Id);
    }

    /// The ones on Bluetooth LE refuse a new noise mode, without a sound, until they've finished announcing the last one.
    async Task Insist(byte mode)
    {
        wantedNoise = mode;
        for (int i = 0; i < 20 && wantedNoise == mode && IsOpen; i++)
        {
            await Request(language.Set(Setting.Noise, mode));
            if (wantedNoise == mode) await Task.Delay(400);
        }
        if (wantedNoise == mode) wantedNoise = null; // polling shows what it really is
    }

    void Hold(double seconds, string pair)
    {
        var until = DateTime.UtcNow.AddSeconds(seconds);
        if (until > holds.GetValueOrDefault(pair)) holds[pair] = until;
    }

    bool IsHeld(string? pair) => pair != null && DateTime.UtcNow < holds.GetValueOrDefault(pair);

    void SetLink(Link link)
    {
        if (Link == link) return;
        Link = link;
        Changed?.Invoke();
    }

    async Task Run(Task previous, CancellationToken stop)
    {
        await previous; // a loop that was just stopped finishes before the next one touches the channel
        int failures = 0;
        while (!stop.IsCancellationRequested)
        {
            var pairs = await Nearby.Find();
            var pair = pairs.Find(p => p.Id == chosen);
            if (pair == null && !IsHeld(chosen)) pair = await Nearby.Playing(pairs) ?? pairs.Find(p => p.Id == Shown?.Id) ?? pairs.FirstOrDefault();
            if (stop.IsCancellationRequested) return;
            if (!pairs.SequenceEqual(Pairs))
            {
                Pairs = pairs;
                Changed?.Invoke();
            }
            if (pair == null)
            {
                HangUp();
                if (IsHeld(chosen)) SetLink(Link.Connecting);
                else
                {
                    Values.Clear();
                    early.Clear();
                    failures = 0;
                    SetLink(Link.Disconnected);
                }
                var other = await Nearby.Unsupported();
                if (stop.IsCancellationRequested) return;
                if (other != Unsupported)
                {
                    Unsupported = other;
                    Changed?.Invoke();
                }
                await Sleep(1000, stop);
                continue;
            }
            if (pair.Id != Shown?.Id)
            {
                HangUp();
                if (Shown != null) remembered[Shown.Id] = Values;
                Shown = pair;
                Values = remembered.GetValueOrDefault(pair.Id) ?? [];
                early.Clear();
                wantedNoise = null;
                Link = Values.Count == 0 ? Link.Connecting : Link.Ready;
                Changed?.Invoke();
            }
            if (IsHeld(pair.Id))
            {
                HangUp();
                if (Link != Link.Silent) SetLink(Link.Connecting);
                await Sleep(250, stop);
                continue;
            }
            if (Link == Link.Disconnected) SetLink(Link.Connecting);
            if (!IsOpen) await Open(pair, stop);
            if (stop.IsCancellationRequested) return;
            bool opened = IsOpen;
            int before = replyCount;
            if (opened)
            {
                foreach (var setting in Enum.GetValues<Setting>()) await Request(language.Ask(setting));
                if (stop.IsCancellationRequested) return; // the panel may be open again already, with clicks for the next round
                hasAnswered = replyCount > before;
                while (early.Count > 0 && hasAnswered)
                {
                    var (setting, value) = early.First();
                    await Send(setting, value);
                    early.Remove(setting);
                }
                if (stop.IsCancellationRequested) return;
            }
            if (replyCount > before)
            {
                failures = 0;
                SetLink(Link.Ready);
                await Sleep(1000, stop);
            }
            else if (!IsHeld(pair.Id))
            {
                HangUp();
                Hold(opened ? 6 : 0.5, pair.Id); // gone quiet: the link may be about to drop
                failures += opened || pair.UsesLowEnergy ? 2 : 1;
                SetLink(failures < 2 ? Link.Connecting : Link.Silent);
                if (Link == Link.Silent) early.Clear();
            }
        }
    }

    static async Task Sleep(int milliseconds, CancellationToken stop)
    {
        try { await Task.Delay(milliseconds, stop); } catch (OperationCanceledException) { }
    }

    async Task Open(Pair pair, CancellationToken stop)
    {
        HangUp();
        language = pair.Language;
        hasAnswered = false;
        var opening = connection = Nearby.ConnectionTo(pair);
        opening.Received = Receive;
        var open = opening.Open(stop);
        // Those on Bluetooth LE usually take 2 or 3 seconds, but never answer while their phone app has them.
        if (await Task.WhenAny(open, Sleep(5000, stop)) != open && !stop.IsCancellationRequested) SetLink(pair.UsesLowEnergy ? Link.Silent : Link.Connecting);
        await open;
        await Request(language.Hello());
    }

    void Receive(byte[] bytes)
    {
        var replies = language.Feed(bytes);
        if (replies.Count == 0) return;
        replyCount += replies.Count;
        bool changed = false;
        foreach (var (setting, value) in replies)
        {
            if (early.ContainsKey(setting)) continue; // a click that's still waiting says what it should be
            if (setting == Setting.Noise && wantedNoise != null)
            {
                if (value != wantedNoise) continue; // not yet
                wantedNoise = null;
            }
            if (Values.TryGetValue(setting, out byte old) && old == value) continue;
            Values[setting] = value;
            changed = true;
        }
        var answered = reply;
        reply = new();
        answered.TrySetResult();
        if (changed) Changed?.Invoke();
    }

    /// One request at a time, each waiting for its reply: the headphones drop requests that arrive in a burst.
    Task Request(byte[]? bytes)
    {
        if (bytes == null) return Task.CompletedTask; // this brand doesn't have that setting
        var previous = lastRequest;
        return lastRequest = Send();

        async Task Send()
        {
            await previous;
            if (connection is not { IsOpen: true } to) return;
            var answered = reply.Task;
            try { await to.Send(bytes); }
            catch
            {
                to.Close();
                return;
            }
            await Task.WhenAny(answered, Task.Delay(400));
        }
    }

    void HangUp()
    {
        connection?.Close();
        connection = null;
    }
}
