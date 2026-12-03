using System.Globalization;
using System.Windows;
using System.Windows.Data;
using System.Windows.Media.Imaging;

namespace SeaReader.Native;

public sealed class LibraryCoverArt : IValueConverter
{
    private static readonly Lazy<BitmapSource[]> Covers = new(LoadCovers);

    public object Convert(object value, Type targetType, object parameter, CultureInfo culture)
    {
        if (value is not string id) return DependencyProperty.UnsetValue;
        // Keep the illustration stable across sessions, including imported non-hex IDs.
        uint index = 2166136261;
        foreach (char c in id) index = unchecked((index ^ c) * 16777619);
        var covers = Covers.Value;
        return covers[index % covers.Length];
    }

    public object ConvertBack(object value, Type targetType, object parameter, CultureInfo culture) =>
        throw new NotSupportedException();

    private static BitmapSource[] LoadCovers()
    {
        var atlas = new BitmapImage(new Uri("pack://application:,,,/SeaReader;component/Assets/LibraryCovers.png"));
        int width = atlas.PixelWidth / 3, height = atlas.PixelHeight / 2;
        var covers = new BitmapSource[6];
        for (int i = 0; i < covers.Length; i++)
        {
            var bounds = new Int32Rect(i % 3 * width + 4, i / 3 * height + 4, width - 8, height - 8);
            var cover = new CroppedBitmap(atlas, bounds);
            cover.Freeze();
            covers[i] = cover;
        }
        return covers;
    }
}
