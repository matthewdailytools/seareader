using Microsoft.Win32;
using System.Windows;

namespace SeaReader.Native;

public partial class MainWindow
{
    private ReaderShare? readerShare;
    private bool exportingAnnotations;

    private ReaderAnnotationExcerpt CreateSelectionExcerpt(ReaderSelection selection)
    {
        var location = selection.Note is { } anchor ? DescribeExcerptLocation(anchor.Position) :
            DescribeExcerptLocation(CaptureReaderLocation());
        return new ReaderAnnotationExcerpt(location, selection.Text, "");
    }

    private ReaderAnnotationExcerpt CreateSavedExcerpt(AnnotationEntry entry) =>
        new(ReadAnnotationDestination(entry) is { } target ? DescribeExcerptLocation(target.Location) : InterfaceLanguage.Text("未记录原文位置"),
            entry.Quotation, entry.Note);

    private string DescribeExcerptLocation(string position) => ReadStoredDestination(position) is { } destination
        ? DescribeExcerptLocation(destination.Location) : InterfaceLanguage.Text("未记录原文位置");

    private string DescribeExcerptLocation(ReaderLocation location)
    {
        if (pdf != null) return InterfaceLanguage.Format("第 {0} 页", location.Offset + 1);
        if (epub != null && location.Chapter is { } chapterIndex && chapterIndex >= 0 && chapterIndex < epub.Chapters.Count)
        {
            var label = InterfaceLanguage.Format("第 {0} 章", chapterIndex + 1);
            var title = epub.Chapters[chapterIndex].DisplayTitle;
            return string.IsNullOrWhiteSpace(title) || title == label || title == InterfaceLanguage.Format("第 {0} 章", chapterIndex + 1) ? label : $"{label} · {title}";
        }
        var offset = location.TextPosition is { SourceOffset: >= 0 } source ? source.SourceOffset : location.Offset;
        return InterfaceLanguage.Format("原文位置 {0}", (long)offset + 1);
    }

    private void CopyExcerpt(ReaderAnnotationExcerpt excerpt)
    {
        if (book is { } opened && !closing)
            CopyReaderText(ReaderAnnotationExport.CreatePlainText(opened.Display, excerpt));
    }

    private void ShareExcerpt(ReaderAnnotationExcerpt excerpt)
    {
        if (book is not { } opened || closing) return;
        try
        {
            readerShare ??= new ReaderShare(this);
            var title = InterfaceLanguage.Format(string.IsNullOrWhiteSpace(excerpt.Note) ? "《{0}》摘录" : "《{0}》笔记",
                opened.Display.Title);
            readerShare.Show(title, ReaderAnnotationExport.CreatePlainText(opened.Display, excerpt));
        }
        catch (InvalidOperationException error) { ShowStatusError(error, "无法共享所选标注。"); }
    }

    private void OnCopyAnnotation(object sender, RoutedEventArgs e)
    {
        if (NotesList.SelectedItem is AnnotationEntry entry) CopyExcerpt(CreateSavedExcerpt(entry));
    }

    private void OnShareAnnotation(object sender, RoutedEventArgs e)
    {
        if (NotesList.SelectedItem is AnnotationEntry entry) ShareExcerpt(CreateSavedExcerpt(entry));
    }

    private async Task<string?> BuildAnnotationExportAsync(BookEntry opened, CancellationTokenSource session)
    {
        await annotationWrite;
        if (!CanUseAnnotationPanel(opened, session)) return null;
        var saved = await store.ListAnnotationsAsync(opened.Id);
        if (!CanUseAnnotationPanel(opened, session) || saved.Count == 0) return null;
        var excerpts = saved.OrderBy(StudyCardOrder).ThenBy(entry => entry.Id).Select(CreateSavedExcerpt).ToArray();
        return ReaderAnnotationExport.CreateMarkdown(opened.Display, excerpts);
    }

    private async void OnExportAnnotations(object sender, RoutedEventArgs e)
    {
        if (exportingAnnotations || book is not { } opened || reading is not { } session ||
            !CanUseAnnotationPanel(opened, session)) return;
        exportingAnnotations = true;
        ExportAnnotationsButton.IsEnabled = false;
        try
        {
            var markdown = await BuildAnnotationExportAsync(opened, session);
            if (markdown == null || !CanUseAnnotationPanel(opened, session)) return;
            var picker = new SaveFileDialog
            {
                Title = InterfaceLanguage.Text("导出本书标注"),
                Filter = InterfaceLanguage.Text("Markdown 文档") + "|*.md",
                DefaultExt = ".md",
                FileName = ReaderAnnotationExport.DefaultFileName(opened.Display.Title),
                AddExtension = true,
                OverwritePrompt = true
            };
            if (picker.ShowDialog(this) != true || !CanUseAnnotationPanel(opened, session)) return;
            var token = session.Token;
            try { await ReaderAnnotationExport.WriteMarkdownAsync(picker.FileName, markdown, token); }
            catch (OperationCanceledException) when (token.IsCancellationRequested) { return; }
            if (CanUseAnnotationPanel(opened, session)) ShowStatus("已导出本书标注。");
        }
        catch (Exception error) { if (ReferenceEquals(book, opened) && !closing) ShowStatusError(error, "无法导出本书标注。"); }
        finally
        {
            exportingAnnotations = false;
            if (shownPanel == Panel.Notes && !closing) ShowNoteSelection();
        }
    }
}
