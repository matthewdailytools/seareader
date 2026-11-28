using System.Windows.Automation.Peers;
using System.Windows.Controls;

namespace SeaReader.Native;

public sealed class ReaderRegionBorder : Border
{
    protected override AutomationPeer OnCreateAutomationPeer() => new ReaderRegionAutomationPeer(this);

    private sealed class ReaderRegionAutomationPeer(ReaderRegionBorder owner) : FrameworkElementAutomationPeer(owner)
    {
        protected override string GetClassNameCore() => nameof(ReaderRegionBorder);

        protected override AutomationControlType GetAutomationControlTypeCore() => AutomationControlType.Group;
    }
}
