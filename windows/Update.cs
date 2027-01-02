using System.Diagnostics;
using System.Security.Cryptography;
using System.Text.Json;

namespace SpacePro;

/// Finds newer releases on GitHub, and puts them in this app's place.
static class Update
{
    public const string Page = "https://github.com/ouhoy/anypair-headphones/releases/latest";
    const string Data = "https://api.github.com/repos/ouhoy/anypair-headphones/releases/latest", Argument = "--updated";
    static readonly Version current = typeof(Update).Assembly.GetName().Version!;
    public static readonly string Current = current.ToString(current.Build > 0 ? 3 : 2);
    /// The form for new issues, with the version filled in.
    public static readonly Uri Feedback = new($"https://github.com/ouhoy/anypair-headphones/issues/new?template=headphones.yml&version={Current}%20on%20Windows");
    static readonly HttpClient client = new() { Timeout = TimeSpan.FromMinutes(10), DefaultRequestHeaders = { { "User-Agent", "Anypair-Headphones" } } };
    static readonly string exe = Environment.ProcessPath!, old = exe + ".old", fresh = exe + ".new";
    static JsonElement release;
    static DateTime lastCheck;

    /// The version in a release's tag, such as v1.3, if it's newer than the current one.
    public static Version? Newer(string? tag, Version current) =>
        Version.TryParse(tag?.TrimStart('v'), out var version) && version > current ? version : null;

    /// Asks GitHub for the newest release, at most once a day. Null when there is nothing newer, or it was asked already.
    public static async Task<Version?> Check()
    {
        if (DateTime.UtcNow - lastCheck < TimeSpan.FromDays(1)) return null;
        try
        {
            using var latest = JsonDocument.Parse(await client.GetStringAsync(Data));
            release = latest.RootElement.Clone();
            lastCheck = DateTime.UtcNow;
            return Newer(release.GetProperty("tag_name").GetString(), current);
        }
        catch { return null; } // offline: try again next time
    }

    /// Puts the new version in this app's place and starts it. The new one waits for this one to close.
    public static async Task Install()
    {
        var file = release.GetProperty("assets").EnumerateArray().First(asset => asset.GetProperty("name").GetString() == "Anypair-Headphones.exe");
        var bytes = await client.GetByteArrayAsync(file.GetProperty("browser_download_url").GetString());
        if ("sha256:" + Convert.ToHexStringLower(SHA256.HashData(bytes)) != file.GetProperty("digest").GetString())
            throw new InvalidDataException("the download is damaged");
        await File.WriteAllBytesAsync(fresh, bytes);
        File.Move(exe, old, true); // Windows lets a running app be renamed, but not replaced
        try
        {
            File.Move(fresh, exe);
            Process.Start(exe, [Argument, Environment.ProcessId.ToString()]).Dispose();
        }
        catch
        {
            File.Move(old, exe, true);
            throw;
        }
    }

    /// Called at every start: after an update, waits for the old version to close, then deletes it.
    public static void Finish()
    {
        var arguments = Environment.GetCommandLineArgs();
        try
        {
            if (arguments.Length == 3 && arguments[1] == Argument)
                using (var previous = Process.GetProcessById(int.Parse(arguments[2]))) previous.WaitForExit(10000);
        }
        catch (ArgumentException) { } // it has closed already
        try { File.Delete(old); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }
}
