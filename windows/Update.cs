namespace SpacePro;

/// Looks for a newer release when the panel opens, at most once a day.
static class Update
{
    /// GitHub forwards this to the newest release, such as …/releases/tag/v1.3.
    public static readonly Uri Page = new("https://github.com/ouhoy/space-pro-menubar/releases/latest");
    static DateTime lastCheck;

    /// The version a release page is for, if it's newer than the current one.
    public static Version? Newer(Uri? page, Version current) =>
        Version.TryParse(page?.Segments[^1].TrimStart('v'), out var version) && version > current ? version : null;

    /// Null when there is nothing newer, or nothing new to say since the last check.
    public static async Task<Version?> Check()
    {
        if (DateTime.UtcNow - lastCheck < TimeSpan.FromDays(1)) return null;
        try
        {
            using var client = new HttpClient();
            using var response = await client.SendAsync(new(HttpMethod.Head, Page));
            lastCheck = DateTime.UtcNow;
            return Newer(response.RequestMessage?.RequestUri, typeof(Update).Assembly.GetName().Version!);
        }
        catch (Exception e) when (e is HttpRequestException or TaskCanceledException) { return null; } // offline: try again next time
    }
}
