using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;

namespace SeaReader.Native;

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
