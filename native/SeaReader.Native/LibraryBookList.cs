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

internal sealed class LibraryCloudShelfCard(CloudBook book, CloudProgress? progress, int bookmarkCount,
    bool attention, bool foreign, bool duplicateTitle, bool grid, bool enabled, Func<FrameworkElement> content)
{
    private FrameworkElement? rendered;
    internal CloudBook Book { get; } = book;
    internal CloudProgress? Progress { get; } = progress;
    internal int BookmarkCount { get; } = bookmarkCount;
    internal bool Attention { get; } = attention;
    internal bool Foreign { get; } = foreign;
    internal bool DuplicateTitle { get; } = duplicateTitle;
    internal bool Grid { get; } = grid;
    internal bool Enabled { get; private set; } = enabled;
    public string Id => "cloud:" + Book.Id;
    public string Title => Book.Title;
    public FrameworkElement Content => rendered ??= CreateContent();

    private FrameworkElement CreateContent()
    {
        var element = content();
        element.IsEnabled = Enabled;
        return element;
    }

    internal void SetEnabled(bool value)
    {
        Enabled = value;
        if (rendered != null) rendered.IsEnabled = value;
    }

    internal bool SamePresentation(LibraryCloudShelfCard other) => Book == other.Book && Progress == other.Progress &&
        BookmarkCount == other.BookmarkCount && Attention == other.Attention && Foreign == other.Foreign &&
        DuplicateTitle == other.DuplicateTitle && Grid == other.Grid && Enabled == other.Enabled;
}

public sealed class LibraryShelfTemplateSelector : DataTemplateSelector
{
    public DataTemplate? LocalTemplate { get; set; }
    public DataTemplate? RemoteTemplate { get; set; }
    public override DataTemplate? SelectTemplate(object item, DependencyObject container) =>
        item is LibraryCloudShelfCard ? RemoteTemplate : LocalTemplate;
}

public sealed class LibraryBookList : ListBox
{
    public static readonly DependencyProperty ShowFinishedDatesProperty = DependencyProperty.Register(
        nameof(ShowFinishedDates), typeof(bool), typeof(LibraryBookList));
    public static readonly DependencyProperty ShowResumeProgressProperty = DependencyProperty.Register(
        nameof(ShowResumeProgress), typeof(bool), typeof(LibraryBookList));
    public static readonly DependencyProperty HasRemoteEntriesProperty = DependencyProperty.Register(
        nameof(HasRemoteEntries), typeof(bool), typeof(LibraryBookList));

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

    public bool HasRemoteEntries
    {
        get => (bool)GetValue(HasRemoteEntriesProperty);
        set => SetValue(HasRemoteEntriesProperty, value);
    }

    internal BookEntry? SelectionAnchor => AnchorItem as BookEntry;

    protected override DependencyObject GetContainerForItemOverride() => new BookItem();

    protected override void PrepareContainerForItemOverride(DependencyObject element, object item)
    {
        base.PrepareContainerForItemOverride(element, item);
        if (element is ListBoxItem container && item is LibraryCloudShelfCard card)
        {
            container.Focusable = false;
            System.Windows.Automation.AutomationProperties.SetName(container, card.Title);
        }
    }

    protected override void ClearContainerForItemOverride(DependencyObject element, object item)
    {
        if (element is ListBoxItem container && item is LibraryCloudShelfCard)
        {
            container.ClearValue(FocusableProperty);
            container.ClearValue(System.Windows.Automation.AutomationProperties.NameProperty);
        }
        base.ClearContainerForItemOverride(element, item);
    }

    protected override void OnSelectionChanged(SelectionChangedEventArgs e)
    {
        if (e.AddedItems.OfType<LibraryCloudShelfCard>().Any())
            SelectBooks(SelectedItems.OfType<BookEntry>().ToArray(), SelectionAnchor);
        base.OnSelectionChanged(e);
    }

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
        protected override void OnMouseLeftButtonDown(MouseButtonEventArgs e)
        {
            if (DataContext is LibraryCloudShelfCard) return;
            base.OnMouseLeftButtonDown(e);
        }
    }
}
