using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Data;
using System.Globalization;

namespace SeaReader.Native;

public sealed class ShelfDimensions : IMultiValueConverter
{
    public object Convert(object[] values, Type targetType, object parameter, CultureInfo culture)
    {
        double width = values[0] is double w && w > 0 ? w : 144;
        double preferred = values[1] is "cool" && width >= 540 ? 196 : 162;
        var columns = Math.Max(1, Math.Round(width / preferred));
        // Reserve the tile margin and border before sizing the portrait artwork.
        double card = Math.Max(1, Math.Floor(width / columns) - 12);
        return parameter is "height" ? Math.Max(1, Math.Round((card - 16) * 1.32)) : card;
    }

    public object[] ConvertBack(object value, Type[] targetTypes, object parameter, CultureInfo culture) =>
        throw new NotSupportedException();
}

public sealed class LibraryBookList : ListBox
{
    public static readonly DependencyProperty ShowFinishedDatesProperty = DependencyProperty.Register(
        nameof(ShowFinishedDates), typeof(bool), typeof(LibraryBookList));
    public static readonly DependencyProperty ShowResumeProgressProperty = DependencyProperty.Register(
        nameof(ShowResumeProgress), typeof(bool), typeof(LibraryBookList));

    public bool ShowFinishedDates
    {
        get => (bool)GetValue(ShowFinishedDatesProperty);
        set => SetValue(ShowFinishedDatesProperty, value);
    }

    public bool ShowResumeProgress
    {
        get => (bool)GetValue(ShowResumeProgressProperty);
        set => SetValue(ShowResumeProgressProperty, value);
    }

    internal BookEntry? SelectionAnchor => AnchorItem as BookEntry;

    protected override DependencyObject GetContainerForItemOverride() => new BookItem();

    internal void SelectBooks(IEnumerable<BookEntry> books, BookEntry? anchor = null)
    {
        SetSelectedItems(books);
        AnchorItem = anchor != null && ItemContainerGenerator.ContainerFromItem(anchor) != null ? anchor : null!;
    }

    internal void FocusBook(ListBoxItem item)
    {
        var selected = SelectedItems.OfType<BookEntry>().ToArray();
        var anchor = SelectionAnchor;
        item.Focus();
        SelectBooks(selected, anchor);
    }

    internal void SelectFromBookCard(ListBoxItem item, MouseButtonEventArgs e)
    {
        // Route modified clicks through WPF's extended selection before the nested Open button sees them.
        if (item is BookItem book) book.SelectFromCard(e);
    }

    private sealed class BookItem : ListBoxItem
    {
        internal void SelectFromCard(MouseButtonEventArgs e) => base.OnMouseLeftButtonDown(e);
    }
}
