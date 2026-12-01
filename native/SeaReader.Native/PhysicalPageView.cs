using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Effects;

namespace SeaReader.Native;

internal sealed class PhysicalPageView : Grid
{
    internal PhysicalPageView(int page, bool authored)
    {
        Page = page;
        HorizontalAlignment = HorizontalAlignment.Center;
        VerticalAlignment = VerticalAlignment.Top;
        if (!authored)
        {
            var sheet = new Border
            {
                IsHitTestVisible = false,
                Margin = new Thickness(-1),
                Background = Brushes.White,
                BorderThickness = new Thickness(1),
                Effect = new DropShadowEffect
                {
                    BlurRadius = 9,
                    ShadowDepth = 2,
                    Opacity = .15,
                    Color = Color.FromRgb(0x30, 0x27, 0x1F),
                    RenderingBias = RenderingBias.Performance
                }
            };
            sheet.SetResourceReference(Border.BorderBrushProperty, "ReaderPaperBorder");
            Children.Add(sheet);
        }

        Image = new Image { Stretch = Stretch.Fill };
        InterfaceLanguage.BindText(Image, AutomationProperties.NameProperty, "第 {0} 页", page + 1);
        Children.Add(Image);

        Selection = new PdfSelectionLayer();
        InputMethod.SetIsInputMethodEnabled(Selection, false);
        InterfaceLanguage.BindText(Selection, AutomationProperties.NameProperty,
            "{0} 第 {1} 页正文", authored ? "EPUB" : "PDF", page + 1);
        Children.Add(Selection);

        Links = new FixedEpubLinkLayer { IsHitTestVisible = false };
        Children.Add(Links);

        var brightness = new Border { IsHitTestVisible = false };
        brightness.SetResourceReference(Border.BackgroundProperty, "ReaderBrightnessVeil");
        Children.Add(brightness);
    }

    internal int Page { get; }
    internal Image Image { get; }
    internal PdfSelectionLayer Selection { get; }
    internal FixedEpubLinkLayer Links { get; }
    internal Task? TextLoad { get; set; }
    internal int RenderedWidth { get; set; }
}
