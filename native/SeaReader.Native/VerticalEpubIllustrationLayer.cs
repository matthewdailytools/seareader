using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;

namespace SeaReader.Native;

internal sealed class VerticalEpubIllustrationButton(VerticalEpubImage image) : Button
{
    internal VerticalEpubImage Image { get; } = image;
}

internal sealed class VerticalEpubIllustrationLayer(RoutedEventHandler open) : Panel
{
    private IReadOnlyList<VerticalEpubImage> images = [];

    internal void SetImages(IReadOnlyList<VerticalEpubImage> next)
    {
        if (images.SequenceEqual(next)) return;
        images = next;
        Children.Clear();
        foreach (var image in images)
        {
            var button = new VerticalEpubIllustrationButton(image)
            {
                HorizontalAlignment = HorizontalAlignment.Stretch,
                VerticalAlignment = VerticalAlignment.Stretch,
                ToolTip = "放大插图"
            };
            button.SetResourceReference(StyleProperty, "ReaderIllustrationButton");
            AutomationProperties.SetName(button, image.AlternativeText.Length == 0 ? "放大插图" : $"放大插图 · {image.AlternativeText}");
            KeyboardNavigation.SetAcceptsReturn(button, true);
            button.Click += open;
            Children.Add(button);
        }
    }

    protected override Size MeasureOverride(Size availableSize)
    {
        foreach (VerticalEpubIllustrationButton button in Children)
            button.Measure(Scale(button.Image.Bounds, availableSize).Size);
        // The paper and original WebView determine the reading area.
        return default;
    }

    protected override Size ArrangeOverride(Size finalSize)
    {
        foreach (VerticalEpubIllustrationButton button in Children)
            button.Arrange(Scale(button.Image.Bounds, finalSize));
        return finalSize;
    }

    private static Rect Scale(Rect rect, Size viewport)
    {
        var width = double.IsFinite(viewport.Width) ? viewport.Width : 0;
        var height = double.IsFinite(viewport.Height) ? viewport.Height : 0;
        return new Rect(rect.X * width, rect.Y * height, rect.Width * width, rect.Height * height);
    }
}
