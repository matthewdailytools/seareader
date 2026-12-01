using System.IO;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Documents;
using System.Windows.Threading;

namespace SeaReader.Native;

public partial class MainWindow
{
    private sealed record FootnoteAnchor(RichTextBox Body, Hyperlink Link, TextPointer Position);
    private FootnoteAnchor? footnoteAnchor;
    private CancellationTokenSource? footnoteRequest;
    private bool footnotePlacementQueued;

    private async void OnReaderReference(object sender, RoutedEventArgs e)
    {
        if (sender is not RichTextBox body || (e.OriginalSource as Hyperlink ?? e.Source as Hyperlink) is not
            { Tag: EpubReference reference } link) return;
        e.Handled = true;
        if (epub is not EpubDocument document || reading is not { IsCancellationRequested: false } session ||
            closing || moving || turningPage || seekingPosition || !body.IsVisible) return;

        // A mouse or keyboard link event can be raised while WPF is editing its text container.
        await Dispatcher.Yield(DispatcherPriority.Background);
        if (!ReferenceEquals(epub, document) || !ReferenceEquals(reading, session) || session.IsCancellationRequested ||
            closing || moving || turningPage || seekingPosition || !body.IsVisible) return;

        if (reference.Kind == EpubReferenceKind.InternalLink)
        {
            await FollowEpubLinkAsync(document, session, body, link, reference);
            return;
        }

        if (ReadVisibleReferencePosition(body, link) is not { } position) return;
        if (HasContinuousReflow && ReferenceEquals(body, TextList) && ReflowBandFor(position) == null) return;
        await OpenEpubReferencePanelAsync(document, session, reference,
            () => footnoteAnchor = new FootnoteAnchor(body, link, position));
    }

    private async Task OpenEpubReferencePanelAsync(EpubDocument document, CancellationTokenSource session,
        EpubReference reference, Action setAnchor)
    {
        epubLinkRequest?.Cancel();
        var glossary = reference.Kind == EpubReferenceKind.Glossary;
        var pending = BeginReferencePanel(session.Token, glossary ? "术语释义" : "脚注",
            glossary ? "正在读取术语释义…" : "正在读取脚注…");
        setAnchor();
        var token = pending.Token;
        OpenPanel(Panel.Footnote);
        try
        {
            if (glossary)
            {
                var entry = await document.ReadGlossaryDefinitionAsync(reference, token);
                if (IsCurrentReference())
                    DisplayGlossaryDefinition(entry, "找不到这条术语的释义。");
            }
            else
            {
                var note = await document.ReadFootnoteDocumentAsync(reference, token);
                if (IsCurrentReference())
                    DisplayFootnoteDocument(note);
            }
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
        catch (Exception error) when (error is IOException or InvalidDataException or UnauthorizedAccessException)
        {
            if (IsCurrentReference())
                DisplayReferenceMessage(glossary ? "暂时无法读取这条术语的释义。" : "暂时无法读取这条脚注。");
        }

        bool IsCurrentReference() => !token.IsCancellationRequested && ReferenceEquals(footnoteRequest, pending) &&
            ReferenceEquals(reading, session) && ReferenceEquals(epub, document);
    }

    private CancellationTokenSource BeginReferencePanel(CancellationToken session, string title, string loading)
    {
        StopReaderTap();
        ClosePageJump();
        if (shownPanel == Panel.Footnote) ClosePanel(false);
        InterfaceLanguage.SetText(FootnotePanelTitle, title);
        InterfaceLanguage.BindText(FootnotePanel, AutomationProperties.NameProperty, title);
        var isFootnote = title == "脚注";
        var (close, closeShortcut) = title switch
        {
            "脚注" => ("关闭脚注", "关闭脚注（Esc）"),
            "本书术语表" => ("关闭本书术语表", "关闭本书术语表（Esc）"),
            _ => ("关闭术语释义", "关闭术语释义（Esc）")
        };
        InterfaceLanguage.BindText(FootnotePanelCloseButton, AutomationProperties.NameProperty, close);
        var bodyLabel = isFootnote ? "脚注正文" : "术语释义正文";
        InterfaceLanguage.BindText(FootnoteBody, AutomationProperties.NameProperty, bodyLabel);
        InterfaceLanguage.BindText(RichFootnoteBody, AutomationProperties.NameProperty, bodyLabel);
        InterfaceLanguage.BindText(FootnotePanelCloseButton, ToolTipProperty, closeShortcut);
        InterfaceLanguage.BindText(FootnoteBody, TextBox.TextProperty, loading);
        return footnoteRequest = CancellationTokenSource.CreateLinkedTokenSource(session);
    }

    private void DisplayReferenceMessage(string message)
    {
        InterfaceLanguage.BindText(FootnoteBody, TextBox.TextProperty, message);
        PresentFootnoteBody(FootnoteBody);
    }

    private void DisplayFootnoteText(string note)
    {
        FootnoteBody.Text = note;
        PresentFootnoteBody(FootnoteBody);
    }

    private void DisplayFootnoteDocument(TextDocument? note)
    {
        if (note == null || string.IsNullOrWhiteSpace(note.Text))
        {
            DisplayReferenceMessage("找不到这条脚注的正文。");
            return;
        }
        if (!note.HasTextFormatting)
        {
            DisplayFootnoteText(note.Text);
            return;
        }

        // Keep the text container used by the native automation peer when opening another note.
        var flow = RichFootnoteBody.Document;
        flow.PagePadding = new Thickness(0);
        flow.ColumnWidth = double.PositiveInfinity;
        var size = RichFootnoteBody.FontSize;
        using (RichFootnoteBody.DeclareChangeBlock())
        {
            flow.Blocks.Clear();
            foreach (var line in note.Lines)
                flow.Blocks.Add(line.Length == 0 ? new Paragraph { Margin = new Thickness(0) } :
                    TextPagination.CreateBodyParagraph(note, line, size, size * 1.4));
        }
        PresentFootnoteBody(RichFootnoteBody);
    }

    private void PresentFootnoteBody(TextBoxBase body)
    {
        var rich = ReferenceEquals(body, RichFootnoteBody);
        var other = rich ? (TextBoxBase)FootnoteBody : RichFootnoteBody;
        var transferFocus = other.IsKeyboardFocusWithin;
        other.Visibility = Visibility.Collapsed;
        body.Visibility = Visibility.Visible;
        body.ScrollToHome();
        if (transferFocus) body.Focus();
        if (body.IsVisible && AutomationPeer.ListenerExists(AutomationEvents.LiveRegionChanged))
            UIElementAutomationPeer.CreatePeerForElement(body)?.RaiseAutomationEvent(AutomationEvents.LiveRegionChanged);
    }

    private void EndFootnoteSession()
    {
        footnoteAnchor = null;
        fixedFootnoteAnchor = null;
        verticalFootnoteAnchor = null;
        if (footnoteRequest is { } pending)
        {
            pending.Cancel();
            pending.Dispose();
        }
        footnoteRequest = null;
        EndGlossaryView();
        FootnoteBody.Clear();
        RichFootnoteBody.Visibility = Visibility.Collapsed;
        RichFootnoteBody.Document.Blocks.Clear();
        FootnoteBody.Visibility = Visibility.Visible;
    }

    private void QueueReflowFootnotePlacement()
    {
        if (closing || footnotePlacementQueued || shownPanel != Panel.Footnote || footnoteAnchor == null) return;
        footnotePlacementQueued = true;
        _ = Dispatcher.InvokeAsync(() =>
        {
            footnotePlacementQueued = false;
            if (closing || shownPanel != Panel.Footnote || footnoteAnchor is not { } source) return;
            if (HasContinuousReflow && ReadFootnoteAnchor(source) == null) ClosePanel(false);
            else PlaceFootnotePanel();
        }, DispatcherPriority.Render);
    }

    private void PlaceFootnotePanel()
    {
        const double inset = 12;
        const double gap = 7;
        var browse = GlossaryBrowsePanel.Visibility == Visibility.Visible;
        var width = Math.Clamp(ReaderSurface.ActualWidth - inset * 2, 0, browse ? 404 : 360);
        var topEdge = HasIntegratedReaderCaption ? ReaderHeaderBottom() + gap : ReaderHeader.IsVisible ? 56 : inset;
        var bottomLimit = ReaderToolbar.IsVisible && ReaderToolbar.ActualHeight > 0
            ? ReaderToolbar.TranslatePoint(new Point(), ReaderSurface).Y - gap
            : ReaderSurface.ActualHeight - (ReaderToolbar.IsVisible ? 56 : 30);
        var bottomEdge = Math.Max(topEdge, bottomLimit);
        var anchor = (footnoteAnchor is { } source ? ReadFootnoteAnchor(source) : null) ??
            (fixedFootnoteAnchor is { } fixedSource ? ReadFixedFootnoteAnchor(fixedSource) : null) ??
            (verticalFootnoteAnchor is { } verticalSource ? ReadVerticalFootnoteAnchor(verticalSource) : null) ??
            ReadGlossarySelectionAnchor() ?? new Rect(ReaderSurface.ActualWidth / 2, ReaderSurface.ActualHeight / 3, 0, 0);
        var left = Math.Clamp(anchor.X + anchor.Width / 2 - width / 2, inset,
            Math.Max(inset, ReaderSurface.ActualWidth - width - inset));
        FootnotePanel.Width = width;
        if (browse)
        {
            FootnotePanel.VerticalAlignment = VerticalAlignment.Top;
            FootnotePanel.MaxHeight = Math.Min(340, bottomEdge - topEdge);
            FootnotePanel.Margin = new Thickness(left, topEdge, 0, 0);
            return;
        }
        var below = Math.Clamp(anchor.Bottom + gap, topEdge, bottomEdge);
        var above = Math.Clamp(anchor.Top - gap, topEdge, bottomEdge);
        var placeBelow = bottomEdge - below >= Math.Min(170, above - topEdge);
        FootnotePanel.MaxHeight = Math.Min(280, placeBelow ? bottomEdge - below : above - topEdge);
        FootnotePanel.VerticalAlignment = placeBelow ? VerticalAlignment.Top : VerticalAlignment.Bottom;
        FootnotePanel.Margin = placeBelow ? new Thickness(left, below, 0, 0) :
            new Thickness(left, 0, 0, ReaderSurface.ActualHeight - above);
    }

    private Rect? ReadFootnoteAnchor(FootnoteAnchor anchor)
    {
        var (body, link, position) = anchor;
        if (!ReferenceEquals(link.ContentStart.Paragraph?.Parent, body.Document) || ReadReferenceViewport(body) is not { } viewport)
            return null;
        var bounds = position.HasValidLayout ? position.GetCharacterRect(LogicalDirection.Forward) : Rect.Empty;
        if (bounds.IsEmpty || bounds.Bottom <= viewport.Top || bounds.Top >= viewport.Bottom)
            bounds = ReadVisibleReferencePosition(body, link)?.GetCharacterRect(LogicalDirection.Forward) ?? Rect.Empty;
        if (bounds.IsEmpty || bounds.Bottom <= viewport.Top || bounds.Top >= viewport.Bottom) return null;
        return new Rect(body.TranslatePoint(bounds.TopLeft, ReaderSurface), bounds.Size);
    }
}
