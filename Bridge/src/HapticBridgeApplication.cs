namespace Loupedeck.HapticBridgePlugin;

public class HapticBridgeApplication : ClientApplication
{
    protected override String GetProcessName() => "";

    protected override String GetBundleName() => "";

    public override ClientApplicationStatus GetApplicationStatus() => ClientApplicationStatus.Unknown;
}
