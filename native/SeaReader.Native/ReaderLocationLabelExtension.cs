using System.Globalization;
using System.Windows.Data;
using System.Windows.Markup;

namespace SeaReader.Native;

public sealed class ReaderLocationLabelExtension : MarkupExtension
{
    public override object ProvideValue(IServiceProvider serviceProvider)
    {
        var binding = new MultiBinding { Converter = new LocationConverter(), Mode = BindingMode.OneWay };
        binding.Bindings.Add(InterfaceLanguage.LanguageBinding());
        binding.Bindings.Add(new Binding());
        return binding.ProvideValue(serviceProvider);
    }

    private sealed class LocationConverter : IMultiValueConverter
    {
        public object Convert(object[] values, Type targetType, object parameter, CultureInfo culture) =>
            values[1] switch
            {
                AnnotationEntry entry => entry.LocationLabel,
                MainWindow.PrintedPageChoice choice => choice.Display,
                _ => ""
            };

        public object[] ConvertBack(object value, Type[] targetTypes, object parameter, CultureInfo culture) =>
            [Binding.DoNothing, Binding.DoNothing];
    }
}
