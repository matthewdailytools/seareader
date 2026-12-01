using System.Collections;
using System.Collections.Specialized;
using System.Globalization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private ReflowThumbnailItems? reflowThumbnailItems;
    private CancellationToken? reflowThumbnailIndex;
    private int? reflowThumbnailChapter;
    private TextPagination? mixedHorizontalThumbnailPages;
    private VerticalThumbnailIndex? verticalThumbnailIndex;

    private readonly record struct VerticalThumbnailIndex(EpubDocument Source, int Chapter, string LayoutKey);

    private VerticalThumbnailIndex? ReadVerticalThumbnailIndex() =>
        !continuous && epub is EpubDocument source && verticalPrimaryState is
            { IsContinuous: false, HasMeasuredPages: true, PageCount: > 0, LayoutKey.Length: > 0 } state
            ? new(source, chapter, state.LayoutKey) : null;

    private bool CanShowPageNavigator => pdf != null || text != null && !continuous &&
        (!HasVerticalEpub || ReadVerticalThumbnailIndex().HasValue);

    private int? PageNavigatorChapter => UsesChapterPageNumbers ? ActiveMixedChapter : null;

    private bool HasCurrentReflowThumbnails => pdf == null && CanShowPageNavigator &&
        reflowThumbnailItems is { Count: > 0 } && reflowThumbnailChapter == PageNavigatorChapter && (HasVerticalEpub
            ? verticalThumbnailIndex.HasValue && verticalThumbnailIndex == ReadVerticalThumbnailIndex()
            : !verticalThumbnailIndex.HasValue && (HasMixedEpubPagination
                ? mixedHorizontalThumbnailPages != null && ReferenceEquals(mixedHorizontalThumbnailPages, ReadMixedHorizontalPagination())
                : IsCurrentPageIndex(reflowThumbnailIndex)));

    private int? CurrentNavigatorPage => verticalState?.Page ?? (pdf != null ? pdfPage :
        HasMixedEpubPagination ? CurrentMixedHorizontalPage :
        NavigationTextPages is { } pages ? CurrentConfirmedTextPage(pages) : null);

    private void RefreshReflowThumbnailPanel()
    {
        if (pdf == null) UpdateReaderNavigatorSwitchActions();
        if (!IsPageNavigatorOpen || pdf != null) return;
        if (!CanShowPageNavigator)
        {
            if (!IsPersistentNavigator(Panel.PdfPages)) ClosePanel();
            else
            {
                SuspendPdfThumbnails();
                JumpInput.IsEnabled = PdfThumbnailList.IsEnabled = false;
                InterfaceLanguage.SetFormattedText(PageThumbnailStatus, () => continuous
                    ? InterfaceLanguage.Text("切换到分页阅读后可浏览页面。") : InterfaceLanguage.Text(PageNavigationWaitingMessage()));
                PageThumbnailStatus.Visibility = Visibility.Visible;
            }
            return;
        }

        var vertical = ReadVerticalThumbnailIndex();
        var count = NavigationPageCount;
        var mixedHorizontal = !HasVerticalEpub && HasMixedEpubPagination ? ReadMixedHorizontalPagination() : null;
        var index = !vertical.HasValue && !HasMixedEpubPagination && count > 0 ? paginating?.Token : null;
        var activeChapter = PageNavigatorChapter;
        var scopeChanged = activeChapter != reflowThumbnailChapter;
        var newIndex = index != reflowThumbnailIndex || vertical != verticalThumbnailIndex || scopeChanged ||
            !ReferenceEquals(mixedHorizontal, mixedHorizontalThumbnailPages);
        var countChanged = count != ThumbnailCount;
        var keepFocus = PdfThumbnailList.IsKeyboardFocusWithin;
        var selection = PdfThumbnailList.SelectedIndex;
        var viewport = !newIndex && countChanged ? Descendant<ScrollViewer>(PdfThumbnailList) : null;
        var offset = viewport?.VerticalOffset ?? 0;
        var focusedRowInView = keepFocus && viewport != null && ThumbnailRankInView(viewport, selection);
        if (newIndex || countChanged)
        {
            // Keep the keyboard in the navigator while its realized items are recycled.
            if (keepFocus) PdfThumbnailList.Focus();
            if (newIndex)
            {
                ResetPdfThumbnails();
                reflowThumbnailIndex = index;
                reflowThumbnailChapter = activeChapter;
                mixedHorizontalThumbnailPages = mixedHorizontal;
                verticalThumbnailIndex = vertical;
                if (count > 0)
                    PdfThumbnailList.ItemsSource = reflowThumbnailItems = new ReflowThumbnailItems(count);
            }
            else reflowThumbnailItems?.SetCount(count);
        }

        var current = CurrentNavigatorPage is int page && page < count ? page : -1;
        SetPageNavigatorScope(activeChapter.HasValue);
        if (scopeChanged || IsPersistentNavigator(Panel.PdfPages) && !HasPageNavigatorDraft)
            SetPageNavigatorInput(current);
        SetCurrentThumbnail(current, scroll: newIndex || current != pdfThumbnailCurrent);
        if (!newIndex && countChanged)
        {
            if (selection >= 0 && selection < count) PdfThumbnailList.SelectedIndex = selection;
            viewport?.ScrollToVerticalOffset(offset);
        }
        if (keepFocus && count > 0 && (newIndex || focusedRowInView))
            QueueReflowThumbnailFocus(keepScroll: !newIndex);

        var countTemplate = HasFinalNavigationPageCount ? "共 {0} 页" : "已排版第 1–{0} 页";
        InterfaceLanguage.SetFormattedText(PageThumbnailStatus, () =>
        {
            var status = count == 0 ? InterfaceLanguage.Text(PageNavigationWaitingMessage()) : InterfaceLanguage.Format(countTemplate, count);
            return activeChapter is int indexInBook
                ? InterfaceLanguage.Format("第 {0} 章 · {1}", indexInBook + 1, status) : status;
        });
        PageThumbnailStatus.Visibility = Visibility.Visible;
        pdfThumbnailsEnabled = count > 0;
        JumpInput.IsEnabled = PdfThumbnailList.IsEnabled = !IsPersistentNavigator(Panel.PdfPages) || count > 0;
        if (newIndex || countChanged)
        {
            SetPdfJumpError("");
            PlacePdfNavigationPanel();
        }
        QueuePdfThumbnailRefresh();
    }

    private static bool ThumbnailRankInView(ScrollViewer viewport, int index) =>
        index >= viewport.VerticalOffset && index < viewport.VerticalOffset + viewport.ViewportHeight;

    private void QueueReflowThumbnailFocus(bool keepScroll)
    {
        var items = reflowThumbnailItems;
        var selected = PdfThumbnailList.SelectedIndex;
        Dispatcher.InvokeAsync(() =>
        {
            if (!ReferenceEquals(items, reflowThumbnailItems) || !HasCurrentReflowThumbnails ||
                !PdfThumbnailList.IsVisible || !PdfThumbnailList.IsKeyboardFocusWithin || selected != PdfThumbnailList.SelectedIndex)
                return;
            if (!keepScroll) FocusSelectedPdfThumbnail();
            else if (Descendant<ScrollViewer>(PdfThumbnailList) is { } viewport && ThumbnailRankInView(viewport, selected) &&
                     PdfThumbnailList.ItemContainerGenerator.ContainerFromIndex(selected) is ListBoxItem item) item.Focus();
        }, DispatcherPriority.Loaded);
    }

    private void InvalidateReflowThumbnailColors()
    {
        if (reflowThumbnailItems == null) return;
        pdfThumbnailWork?.Cancel();
        ClearThumbnailImages();
        reflowThumbnailItems.RetryFailedImages();
        QueuePdfThumbnailRefresh();
    }

    private Task<BitmapSource?> RenderReflowThumbnailAsync(int index, CancellationToken token)
    {
        var number = HasMixedEpubPagination ? MixedHorizontalWpfPage(index) : index;
        var pages = HasMixedEpubPagination ? mixedHorizontalThumbnailPages : NavigationTextPages;
        return number is int page && pages != null && page < pages.ConfirmedCount
            ? RenderReflowThumbnailAsync(pages, page, token) : Task.FromResult<BitmapSource?>(null);
    }

    private Task<BitmapSource?> RenderReflowThumbnailAsync(TextPagination pages, int index, CancellationToken token,
        VerticalBookPagination? bookPages = null)
    {
        var bookLayout = bookPages == null ? null : verticalBookLayout;
        var thumbnailLayout = bookPages == null ? paginationLayout : bookLayout?.Horizontal;
        if (thumbnailLayout is not { } layout || text is not { } document)
            return Task.FromResult<BitmapSource?>(null);

        var border = Paper.BorderThickness;
        var spreadLayout = bookLayout?.HorizontalSpread ?? doublePage;
        var geometry = ReaderPageGeometry.Measure(ReadingLane.ActualWidth, ReadingLaneHeight(), spreadLayout);
        var (left, right) = geometry.TextInsets(border, appearance.Margin, layout.LineHeight);
        var insets = left;
        if (spreadLayout)
        {
            var spread = DisplaySpreadFor(pages, index);
            if (!spread.HasTwoSlots)
            {
                var side = (left.Left + left.Right) / 2;
                insets = new Thickness(side, left.Top, side, left.Bottom);
            }
            else insets = (index == spread.First ? spread.FirstOnRight : !spread.FirstOnRight) ? right : left;
        }
        var physicalInsets = new Thickness(insets.Left + border.Left, insets.Top + border.Top,
            insets.Right + border.Right, insets.Bottom + border.Bottom);
        var style = new ReflowPageThumbnailStyle(layout, physicalInsets, ThumbnailColor("ReaderPaper"),
            ThumbnailColor("MainInk"), ThumbnailColor("ReaderLinkInk"));
        var pageChapter = chapter;
        pages.GetPage(index, out var targetChapter);
        if (facingPage is { Document: { } facing } && facingPage.Chapter == targetChapter)
        {
            document = facing;
            pageChapter = targetChapter;
        }
        return ReflowPageThumbnail.RenderAsync(pages, index, document, pageChapter, epub, style, 156, token);
    }

    private Color ThumbnailColor(string resource) => ((SolidColorBrush)Resources[resource]).Color;

    // WPF virtualizes the rows. Create their data only when it asks for an index.
    private sealed class ReflowThumbnailItems(int count) : IList, INotifyCollectionChanged
    {
        private readonly Dictionary<int, WeakReference<PdfPageThumbnail>> items = [];
        private int createdSinceSweep;
        public int Count { get; private set; } = count;
        public int CurrentIndex { get; set; } = -1;
        public event NotifyCollectionChangedEventHandler? CollectionChanged;

        internal void SetCount(int value)
        {
            Count = value;
            CollectionChanged?.Invoke(this, new(NotifyCollectionChangedAction.Reset));
        }

        internal void RetryFailedImages()
        {
            foreach (var reference in items.Values)
                if (reference.TryGetTarget(out var item)) item.Failed = false;
        }

        internal PdfPageThumbnail Get(int index)
        {
            ArgumentOutOfRangeException.ThrowIfNegative(index);
            ArgumentOutOfRangeException.ThrowIfGreaterThanOrEqual(index, Count);
            if (items.TryGetValue(index, out var prior) && prior.TryGetTarget(out var item)) return item;
            if (++createdSinceSweep == 128)
            {
                createdSinceSweep = 0;
                foreach (var key in items.Where(pair => !pair.Value.TryGetTarget(out _)).Select(pair => pair.Key).ToArray())
                    items.Remove(key);
            }
            item = new PdfPageThumbnail(index);
            item.SetCurrent(index == CurrentIndex);
            items[index] = new WeakReference<PdfPageThumbnail>(item);
            return item;
        }

        int IList.IndexOf(object? value) => value is PdfPageThumbnail item && item.Index < Count &&
            items.TryGetValue(item.Index, out var reference) && reference.TryGetTarget(out var existing) &&
            ReferenceEquals(item, existing) ? item.Index : -1;

        bool IList.Contains(object? value) => ((IList)this).IndexOf(value) >= 0;
        object? IList.this[int index] { get => Get(index); set => throw new NotSupportedException(); }
        bool IList.IsReadOnly => true;
        bool IList.IsFixedSize => true;
        bool ICollection.IsSynchronized => false;
        object ICollection.SyncRoot => this;
        int IList.Add(object? value) => throw new NotSupportedException();
        void IList.Clear() => throw new NotSupportedException();
        void IList.Insert(int index, object? value) => throw new NotSupportedException();
        void IList.Remove(object? value) => throw new NotSupportedException();
        void IList.RemoveAt(int index) => throw new NotSupportedException();

        void ICollection.CopyTo(Array array, int index)
        {
            foreach (var item in this) array.SetValue(item, index++);
        }

        public IEnumerator GetEnumerator()
        {
            for (var index = 0; index < Count; index++) yield return Get(index);
        }
    }
}
