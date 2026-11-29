namespace Loupedeck.HapticSpikePlugin;

public class HapticSpikeApplication : ClientApplication
{
    protected override String GetProcessName() => "";

    protected override String GetBundleName() => "";

    public override ClientApplicationStatus GetApplicationStatus() => ClientApplicationStatus.Unknown;
}
