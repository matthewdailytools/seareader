namespace SeaReader.Native;

public partial class MainWindow
{
    private void AttachContinuousPdfPage(PhysicalPageView view)
    {
        var layer = view.Selection;
        AttachPdfSelectionTools(layer);
        AttachInlineSelectionTools(layer);
        AttachFixedEpubLinks(layer, view.Links);
        layer.SelectionChanged += OnPdfSelectionChanged;
        layer.GotKeyboardFocus += OnPdfLeafFocused;
        layer.PreviewMouseLeftButtonDown += OnPdfLeafPressed;
        layer.PreviewMouseRightButtonDown += OnPdfLeafPressed;
    }
}
