using System.ComponentModel;
using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private const int PdfThumbnailCacheSize = 48;
    private const int PdfThumbnailPreload = 2;

    private IPageBook? pdfThumbnailBook;
    private PdfPageThumbnail[] pdfThumbnailItems = [];
    private PdfPageThumbnail[] pdfThumbnailTargets = [];
    private readonly LinkedList<PdfPageThumbnail> pdfThumbnailCache = new();
    private CancellationTokenSource? pdfThumbnailWork;
    private PdfPageThumbnail? pdfThumbnailLoading;
    private int pdfThumbnailCurrent = -1;
    private bool pdfThumbnailsEnabled;
    private bool pdfThumbnailRefreshQueued;

    private bool CanLoadPdfThumbnails => !closing && pdfThumbnailsEnabled && IsPageNavigatorOpen &&
        PdfThumbnailList is { IsVisible: true } && reading is { IsCancellationRequested: false } &&
        (pdfThumbnailBook != null && ReferenceEquals(pdfThumbnailBook, pdf) ||
            HasCurrentReflowThumbnails && (!verticalThumbnailIndex.HasValue || ReadVerticalThumbnailSource().HasValue));

    private int ThumbnailCount => reflowThumbnailItems?.Count ?? pdfThumbnailItems.Length;

    private PdfPageThumbnail ThumbnailAt(int index) => reflowThumbnailItems?.Get(index) ?? pdfThumbnailItems[index];

    private void DisplayPdfThumbnails()
    {
        if (pdf is not { } source || !IsPageNavigatorOpen) return;
        if (!ReferenceEquals(pdfThumbnailBook, source))
        {
            ResetPdfThumbnails();
            pdfThumbnailBook = source;
            pdfThumbnailItems = Enumerable.Range(0, source.PageCount).Select(index => new PdfPageThumbnail(index)).ToArray();
            PdfThumbnailList.ItemsSource = pdfThumbnailItems;
        }

        SetPageNavigatorScope(chapterLocal: false);
        JumpInput.IsEnabled = PdfThumbnailList.IsEnabled = true;
        pdfThumbnailsEnabled = true;
        SetCurrentPdfThumbnail(scroll: true);
        QueuePdfThumbnailRefresh();
    }

    private void SuspendPdfThumbnails()
    {
        pdfThumbnailsEnabled = false;
        pdfThumbnailTargets = [];
        pdfThumbnailWork?.Cancel();
    }

    private void ResetPdfThumbnails()
    {
        SuspendPdfThumbnails();
        ClearThumbnailImages();
        reflowThumbnailItems = null;
        reflowThumbnailIndex = null;
        reflowThumbnailChapter = null;
        mixedHorizontalThumbnailPages = null;
        verticalThumbnailIndex = null;
        pdfThumbnailBook = null;
        pdfThumbnailItems = [];
        pdfThumbnailCurrent = -1;
        if (PdfThumbnailList != null) PdfThumbnailList.ItemsSource = null;
    }

    private void ClearThumbnailImages()
    {
        foreach (var item in pdfThumbnailCache) item.SetImage(null);
        pdfThumbnailCache.Clear();
    }

    private void UpdatePdfThumbnailSelection()
    {
        if (!IsPageNavigatorOpen || pdf == null || !ReferenceEquals(pdfThumbnailBook, pdf)) return;
        pdfThumbnailsEnabled = true;
        SetCurrentPdfThumbnail(scroll: pdfThumbnailCurrent != pdfPage);
        QueuePdfThumbnailRefresh();
    }

    private void SetCurrentPdfThumbnail(bool scroll)
    {
        SetCurrentThumbnail(pdfPage, scroll);
    }

    private void SetCurrentThumbnail(int page, bool scroll)
    {
        if (pdfThumbnailCurrent != page)
        {
            if (pdfThumbnailCurrent >= 0 && pdfThumbnailCurrent < ThumbnailCount)
                ThumbnailAt(pdfThumbnailCurrent).SetCurrent(false);
            pdfThumbnailCurrent = page;
            if (reflowThumbnailItems is { } items) items.CurrentIndex = page;
            if (page >= 0) ThumbnailAt(page).SetCurrent(true);
        }
        if (!scroll) return;
        PdfThumbnailList.SelectedIndex = page;
        if (page >= 0) PdfThumbnailList.ScrollIntoView(ThumbnailAt(page));
    }

    private void OnPdfThumbnailViewportChanged(object sender, ScrollChangedEventArgs e)
    {
        if (e.VerticalChange != 0 && CanLoadPdfThumbnails) RefreshPdfThumbnailTargets();
        else if (e.ViewportHeightChange != 0 || e.ViewportWidthChange != 0 || e.ExtentHeightChange != 0)
            QueuePdfThumbnailRefresh();
    }

    private void OnPdfThumbnailSizeChanged(object sender, SizeChangedEventArgs e) => QueuePdfThumbnailRefresh();

    private void QueuePdfThumbnailRefresh()
    {
        if (!CanLoadPdfThumbnails || pdfThumbnailRefreshQueued) return;
        pdfThumbnailRefreshQueued = true;
        Dispatcher.InvokeAsync(() =>
        {
            pdfThumbnailRefreshQueued = false;
            if (CanLoadPdfThumbnails) RefreshPdfThumbnailTargets();
        }, DispatcherPriority.Background);
    }

    private void RefreshPdfThumbnailTargets()
    {
        pdfThumbnailTargets = ReadPdfThumbnailTargets();
        if (pdfThumbnailLoading is { } current && !pdfThumbnailTargets.Contains(current) &&
            pdfThumbnailWork is { IsCancellationRequested: false } work) work.Cancel();

        // Touch visible items before more work can evict one of them.
        for (int index = pdfThumbnailTargets.Length - 1; index >= 0; index--)
            if (pdfThumbnailTargets[index] is { Image: not null } item) TouchPdfThumbnail(item);
        EnsurePdfThumbnailWork();
    }

    private PdfPageThumbnail[] ReadPdfThumbnailTargets()
    {
        if (Descendant<VirtualizingStackPanel>(PdfThumbnailList) is not { } host ||
            Descendant<ScrollContentPresenter>(PdfThumbnailList) is not { ActualWidth: > 0, ActualHeight: > 0 } viewport ||
            !viewport.IsAncestorOf(host))
            return [];

        var visible = new List<PdfPageThumbnail>();
        var bounds = new Rect(viewport.RenderSize);
        for (int index = 0; index < VisualTreeHelper.GetChildrenCount(host); index++)
        {
            if (VisualTreeHelper.GetChild(host, index) is not ListBoxItem { DataContext: PdfPageThumbnail item } container)
                continue;
            if (item.Index >= ThumbnailCount || !ReferenceEquals(item, ThumbnailAt(item.Index))) continue;
            var card = container.TransformToAncestor(viewport).TransformBounds(new Rect(container.RenderSize));
            var intersect = Rect.Intersect(card, bounds);
            if (intersect.Width > 0 && intersect.Height > 0) visible.Add(item);
        }
        if (visible.Count == 0) return [];

        var ordered = visible.OrderBy(item => item.Index == pdfThumbnailCurrent ? 0 : 1).ThenBy(item => item.Index)
            .Take(PdfThumbnailCacheSize).ToList();
        int first = visible.Min(item => item.Index);
        int last = visible.Max(item => item.Index);
        for (int distance = 1; distance <= PdfThumbnailPreload && ordered.Count < PdfThumbnailCacheSize; distance++)
        {
            if (first - distance >= 0) ordered.Add(ThumbnailAt(first - distance));
            if (last + distance < ThumbnailCount && ordered.Count < PdfThumbnailCacheSize)
                ordered.Add(ThumbnailAt(last + distance));
        }
        return ordered.ToArray();
    }

    private PdfPageThumbnail? NextPdfThumbnail() =>
        pdfThumbnailTargets.FirstOrDefault(item => item.Image == null && !item.Failed);

    private void EnsurePdfThumbnailWork()
    {
        if (!CanLoadPdfThumbnails || pdfThumbnailWork != null || NextPdfThumbnail() == null) return;
        var work = CancellationTokenSource.CreateLinkedTokenSource(reading?.Token ?? CancellationToken.None);
        pdfThumbnailWork = work;
        _ = RunPdfThumbnailWorkAsync(work);
    }

    private async Task RunPdfThumbnailWorkAsync(CancellationTokenSource work)
    {
        var ct = work.Token;
        try
        {
            while (true)
            {
                await Dispatcher.Yield(DispatcherPriority.Background);
                ct.ThrowIfCancellationRequested();
                if (!CanLoadPdfThumbnails || NextPdfThumbnail() is not { } item)
                    break;

                pdfThumbnailLoading = item;
                try
                {
                    BitmapSource? image;
                    if (pdfThumbnailBook is { } source)
                        image = await source.RenderThumbnailAsync(item.Index, ct);
                    else if (!verticalThumbnailIndex.HasValue)
                        image = await RenderReflowThumbnailAsync(item.Index, ct);
                    else if (ReadVerticalThumbnailSource() is { } vertical)
                        image = await RenderVerticalThumbnailAsync(vertical, item.Index, ct);
                    else break;

                    ct.ThrowIfCancellationRequested();
                    if (CanLoadPdfThumbnails && pdfThumbnailTargets.Contains(item))
                    {
                        if (image != null) CachePdfThumbnail(item, image);
                        else item.Failed = true;
                    }
                }
                catch (Exception error)
                {
                    ct.ThrowIfCancellationRequested();
                    item.Failed = true;
                    Trace.TraceWarning("SeaReader page {0} thumbnail: {1}", item.Index + 1, error.Message);
                }
                finally { pdfThumbnailLoading = null; }
            }
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested) { }
        finally
        {
            work.Dispose();
            pdfThumbnailWork = null;
            EnsurePdfThumbnailWork();
        }
    }

    private void CachePdfThumbnail(PdfPageThumbnail item, BitmapSource image)
    {
        item.SetImage(image);
        TouchPdfThumbnail(item);
        if (pdfThumbnailCache.Count <= PdfThumbnailCacheSize) return;
        var oldest = pdfThumbnailCache.Last!.Value;
        pdfThumbnailCache.RemoveLast();
        oldest.SetImage(null);
    }

    private void TouchPdfThumbnail(PdfPageThumbnail item)
    {
        pdfThumbnailCache.Remove(item);
        pdfThumbnailCache.AddFirst(item);
    }

    private sealed class PdfPageThumbnail(int index) : INotifyPropertyChanged
    {
        public int Index { get; } = index;
        public string Label => $"第 {Index + 1} 页";
        public BitmapSource? Image { get; private set; }
        public bool IsCurrent { get; private set; }
        internal bool Failed { get; set; }

        public event PropertyChangedEventHandler? PropertyChanged;

        internal void SetImage(BitmapSource? image)
        {
            if (ReferenceEquals(Image, image)) return;
            Image = image;
            PropertyChanged?.Invoke(this, new(nameof(Image)));
        }

        internal void SetCurrent(bool value)
        {
            if (IsCurrent == value) return;
            IsCurrent = value;
            PropertyChanged?.Invoke(this, new(nameof(IsCurrent)));
        }
    }
}
