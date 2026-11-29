namespace Loupedeck.HapticSpikePlugin;

using System.Net.Sockets;
using System.Text;

public class HapticSpikePlugin : Plugin
{
    private static readonly String[] Waveforms =
    [
        "sharp_state_change",
        "damp_state_change",
        "sharp_collision",
        "damp_collision",
        "subtle_collision",
        "happy_alert",
        "angry_alert",
        "completed",
        "square",
        "wave",
        "firework",
        "mad",
        "knock",
        "jingle",
        "ringing",
    ];

    private static readonly String SocketDir = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Library/Application Support/HapticSpike");

    private static readonly String SocketPath = Path.Combine(SocketDir, "haptics.sock");

    private Socket _listener;

    public override Boolean UsesApplicationApiOnly => true;

    public override Boolean HasNoApplication => true;

    public override void Load()
    {
        foreach (var waveform in Waveforms)
        {
            this.PluginEvents.AddEvent(waveform, waveform, null);
        }

        try
        {
            Directory.CreateDirectory(SocketDir);
            File.SetUnixFileMode(SocketDir, UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute);
            File.Delete(SocketPath);

            this._listener = new Socket(AddressFamily.Unix, SocketType.Stream, ProtocolType.Unspecified);
            this._listener.Bind(new UnixDomainSocketEndPoint(SocketPath));
            File.SetUnixFileMode(SocketPath, UnixFileMode.UserRead | UnixFileMode.UserWrite);
            this._listener.Listen();

            this.Log.Info($"listening on {SocketPath}");
            _ = this.AcceptLoop(this._listener);
        }
        catch (Exception ex)
        {
            this.Log.Error(ex, $"socket setup failed at {SocketPath}");
            this.OnPluginStatusChanged(Loupedeck.PluginStatus.Error, $"socket setup failed: {ex.Message}");
        }
    }

    public override void Unload()
    {
        this._listener?.Dispose();
        File.Delete(SocketPath);
    }

    private async Task AcceptLoop(Socket listener)
    {
        while (true)
        {
            try
            {
                _ = this.Handle(await listener.AcceptAsync());
            }
            catch (Exception ex) when (ex is ObjectDisposedException or SocketException)
            {
                return;
            }
        }
    }

    private async Task Handle(Socket client)
    {
        try
        {
            using var stream = new NetworkStream(client, ownsSocket: true);
            using var reader = new StreamReader(stream);
            var name = (await reader.ReadLineAsync())?.Trim();
            await stream.WriteAsync(Encoding.UTF8.GetBytes(this.Raise(name)));
        }
        catch (Exception ex)
        {
            this.Log.Warning(ex, "client failed");
        }
    }

    private String Raise(String name)
    {
        if (!Waveforms.Contains(name))
        {
            return $"error: unknown waveform '{name}'\n";
        }

        try
        {
            this.PluginEvents.RaiseEvent(name);
            return "ok\n";
        }
        catch (Exception ex)
        {
            return $"error: {ex.Message}\n";
        }
    }
}
