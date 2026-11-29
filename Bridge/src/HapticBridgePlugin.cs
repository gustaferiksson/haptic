namespace Loupedeck.HapticBridgePlugin;

using System.Net.Sockets;
using System.Text;

public class HapticBridgePlugin : Plugin
{
    private const String Version = "0.1.0";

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
        Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Library/Application Support/Haptic");

    private static readonly String SocketPath = Path.Combine(SocketDir, "bridge.sock");

    private readonly CancellationTokenSource _unloading = new();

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
        this._unloading.Cancel();
        this._listener?.Dispose();
        File.Delete(SocketPath);
    }

    private async Task AcceptLoop(Socket listener)
    {
        while (true)
        {
            try
            {
                _ = this.Serve(await listener.AcceptAsync());
            }
            catch (Exception ex) when (ex is ObjectDisposedException or SocketException)
            {
                return;
            }
        }
    }

    private async Task Serve(Socket client)
    {
        try
        {
            using var stream = new NetworkStream(client, ownsSocket: true);
            using var reader = new StreamReader(stream);
            while (await reader.ReadLineAsync(this._unloading.Token) is { } line)
            {
                await stream.WriteAsync(Encoding.UTF8.GetBytes(this.Reply(line.Trim())));
            }
        }
        catch (Exception ex) when (ex is not OperationCanceledException)
        {
            this.Log.Warning(ex, "client failed");
        }
    }

    private String Reply(String line)
    {
        if (line == "hello")
        {
            return $"ok HapticBridge {Version}\n";
        }

        if (!Waveforms.Contains(line))
        {
            return $"error: unknown waveform '{line}'\n";
        }

        try
        {
            this.PluginEvents.RaiseEvent(line);
            return "ok\n";
        }
        catch (Exception ex)
        {
            return $"error: {ex.Message}\n";
        }
    }
}
