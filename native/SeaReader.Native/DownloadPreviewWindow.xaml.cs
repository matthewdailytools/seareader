using System.Diagnostics;
using System.IO;
using System.Windows;
using System.Windows.Controls;

namespace SeaReader.Native;

public partial class DownloadPreviewPage : UserControl, IDisposable
{
    private const int RowsPerScreen = 36;
    private readonly string path;
    private readonly Func<CancellationToken, Task<BookEntry>> import;
    private readonly CancellationTokenSource lifetime = new();
    private TextDocument? text;
    private IChapterBook? chapterBook;
    private IPageBook? pdf;
    private int chapter;
    private int page;
    private bool reading;
    private bool importing;
    private bool imported;
    private bool closed;

    internal event Action? BackRequested;

    internal DownloadPreviewPage(string path, string title, Func<CancellationToken, Task<BookEntry>> import)
    {
        this.path = path;
        this.import = import;
        InitializeComponent();
        Caption.Text = string.IsNullOrWhiteSpace(title) ? Path.GetFileName(path) : title;
        UpdateControls();
        Loaded += OnLoaded;
    }

    internal void FocusBack() => BackButton.Focus();

    private void OnBack(object sender, RoutedEventArgs e) => BackRequested?.Invoke();

    private async void OnLoaded(object sender, RoutedEventArgs e)
    {
        Loaded -= OnLoaded;
        await ReadAsync(async token =>
        {
            var format = await BookFormats.DetectFileAsync(path, token);
            if (BookFormats.IsChapterBook(format))
            {
                chapterBook = BookFormats.IsKindleBook(format)
                    ? await KindleDocument.LoadPreviewAsync(path, token)
                    : await BookFormats.ReadChaptersAsync(path, format, token);
                await ReadChapterAsync(0, token);
            }
            else if (BookFormats.IsPageBook(format))
            {
                pdf = format == "azw4" ? await KindleDocument.LoadPrintReplicaPreviewAsync(path, token) :
                    await BookFormats.OpenPageBookAsync(path, format, token);
                token.ThrowIfCancellationRequested();
                InterfaceLanguage.BindText(PreviousButton, ContentControl.ContentProperty, "上一页");
                InterfaceLanguage.BindText(NextButton, ContentControl.ContentProperty, "下一页");
            }
            else text = await TextDocument.LoadAsync(path, cancellationToken: token);
            await RenderAsync(token);
        });
    }

    public void Dispose()
    {
        if (closed) return;
        closed = true;
        Loaded -= OnLoaded;
        lifetime.Cancel();
        lifetime.Dispose();
        if (!reading) DisposePreviewBooks();
    }

    private void DisposePreviewBooks()
    {
        (chapterBook as IDisposable)?.Dispose();
        (pdf as IDisposable)?.Dispose();
    }

    private async void OnPrevious(object sender, RoutedEventArgs e) => await MoveAsync(-1);

    private async void OnNext(object sender, RoutedEventArgs e) => await MoveAsync(1);

    private Task MoveAsync(int direction) => ReadAsync(async token =>
    {
        if (pdf is not null) page = Math.Clamp(page + direction, 0, pdf.PageCount - 1);
        else if (text is not null)
        {
            int next = page + direction;
            if (next >= 0 && next < TextPageCount) page = next;
            else if (chapterBook is not null)
            {
                await ReadChapterAsync(chapter + direction, token);
                page = direction < 0 ? TextPageCount - 1 : 0;
            }
        }
        await RenderAsync(token);
    });

    private async Task ReadChapterAsync(int index, CancellationToken token)
    {
        if (chapterBook is null) return;
        string content = await chapterBook.ReadChapterAsync(index, token);
        var document = await Task.Run(() => TextDocument.FromText(content), token);
        token.ThrowIfCancellationRequested();
        text = document;
        chapter = index;
    }

    private int TextPageCount => text is null ? 0 : (text.Lines.Count + RowsPerScreen - 1) / RowsPerScreen;

    private async Task RenderAsync(CancellationToken token)
    {
        token.ThrowIfCancellationRequested();
        if (pdf is not null)
        {
            var bitmap = await pdf.RenderPageAsync(page, 1400, token);
            token.ThrowIfCancellationRequested();
            PdfImage.Source = bitmap;
            PdfView.Visibility = Visibility.Visible;
            PdfView.ScrollToTop();
            InterfaceLanguage.SetText(Position, "第 {0} / {1} 页", page + 1, pdf.PageCount);
        }
        else if (text is not null)
        {
            int first = page * RowsPerScreen;
            int end = Math.Min(text.Lines.Count, first + RowsPerScreen);
            int startOffset = text.Lines[first].Offset;
            int endOffset = end == text.Lines.Count ? text.Text.Length : text.Lines[end].Offset;
            PreviewText.FlowDirection = text.IsParagraphRightToLeft(startOffset)
                ? FlowDirection.RightToLeft : FlowDirection.LeftToRight;
            PreviewText.Text = text.Text[startOffset..endOffset];
            PreviewText.Visibility = Visibility.Visible;
            PreviewText.ScrollToHome();
            if (chapterBook is null)
                InterfaceLanguage.SetText(Position, "第 {0} / {1} 屏", page + 1, TextPageCount);
            else
            {
                var chapterInfo = chapterBook.Chapters[chapter];
                InterfaceLanguage.SetText(Position, "{0} · 第 {1} / {2} 屏",
                    (Func<string>)(() => chapterInfo.DisplayTitle), page + 1, TextPageCount);
            }
        }
    }

    private async Task ReadAsync(Func<CancellationToken, Task> read)
    {
        if (closed || reading || importing) return;
        var previous = (page, chapter, text);
        reading = true;
        UpdateControls();
        InterfaceLanguage.SetText(Status, "正在加载…");
        try
        {
            await read(lifetime.Token);
            if (!closed) Status.Text = "";
        }
        catch (OperationCanceledException) when (closed) { }
        catch (Exception ex)
        {
            (page, chapter, text) = previous;
            Trace.TraceWarning($"Could not load the download preview: {ex}");
            if (!closed) InterfaceLanguage.SetText(Status, "无法读取预览。");
        }
        finally
        {
            reading = false;
            if (!closed) UpdateControls();
            else DisposePreviewBooks();
        }
    }

    private async void OnImport(object sender, RoutedEventArgs e)
    {
        if (closed || reading || importing || imported) return;
        importing = true;
        UpdateControls();
        try
        {
            var book = await import(lifetime.Token);
            imported = true;
            if (!closed) InterfaceLanguage.SetText(Status, "已将《{0}》加入书库。", book.Title);
        }
        catch (OperationCanceledException) when (closed) { }
        catch (Exception ex)
        {
            Trace.TraceWarning($"Could not import the download preview: {ex}");
            if (!closed) InterfaceLanguage.SetText(Status, "无法将这本书加入书库。");
        }
        finally
        {
            importing = false;
            if (!closed) UpdateControls();
        }
    }

    private void UpdateControls()
    {
        int count = pdf?.PageCount ?? TextPageCount;
        PreviousButton.IsEnabled = !reading && !importing && (page > 0 || chapter > 0);
        NextButton.IsEnabled = !reading && !importing && (page + 1 < count || (chapterBook is not null && chapter + 1 < chapterBook.Chapters.Count));
        ImportButton.IsEnabled = !reading && !importing && !imported && count > 0;
    }
}
