namespace SeaReader.Native;

public partial class MainWindow
{
    private string readerFlowPreference = "auto";
    private CancellationTokenSource? readerFlowSwitch;
    private Task readerFlowWrite = Task.CompletedTask;

    private bool PreparingTextReaderFlow => readerFlowSwitch != null && text != null && pdf == null;

    private void ResetReaderFlowSwitch()
    {
        if (readerFlowSwitch == null) return;
        if (PreparingTextReaderFlow) ReleaseReaderPaper();
        readerFlowSwitch = null;
        seekingPosition = false;
        FlowButton.IsEnabled = true;
    }

    private async Task SaveReaderFlowAfterAsync(Task previous, string bookId, string preference)
    {
        await previous;
        try { await store.SaveBookReaderPreferenceAsync(bookId, LibraryStore.BookReadingModePreference, preference); }
        catch (Exception error) { if (!closing) ShowStatusError(error, "无法保存阅读方式。"); }
    }

    private bool HasAuthoredReaderFlow => pdf == null && epub is EpubDocument { HasAuthoredReadingFlow: true };
    private bool FollowsAuthoredReaderFlow => readerFlowPreference == "auto" && HasAuthoredReaderFlow;

    private EpubReadingFlow EffectiveReadingFlow(int index) => readerFlowPreference switch
    {
        "page" => EpubReadingFlow.Paginated,
        "scroll" => EpubReadingFlow.ScrolledContinuous,
        _ when FollowsAuthoredReaderFlow && epub is EpubDocument document && index >= 0 &&
            index < document.Chapters.Count && document.Chapters[index].ReadingFlow is { } flow &&
            flow != EpubReadingFlow.Auto => flow,
        _ => EpubReadingFlow.Paginated
    };

    private static bool IsScrollingFlow(EpubReadingFlow flow) =>
        flow is EpubReadingFlow.ScrolledContinuous or EpubReadingFlow.ScrolledDocument;

    private bool ChangesAuthoredFlow(int destination) =>
        FollowsAuthoredReaderFlow && EffectiveReadingFlow(chapter) != EffectiveReadingFlow(destination);

    private bool JoinsReflowChapters(int first, int second) => epub != null &&
        first >= 0 && first < epub.Chapters.Count && second >= 0 && second < epub.Chapters.Count &&
        EffectiveReadingFlow(first) == EpubReadingFlow.ScrolledContinuous &&
        EffectiveReadingFlow(second) == EpubReadingFlow.ScrolledContinuous;

    private void ApplyChapterReadingFlow()
    {
        continuous = IsScrollingFlow(EffectiveReadingFlow(chapter));
        ResetReaderGestures();
        ResetPageTransition();
        ForgetLayoutLocation();
        ResetContinuousReflow();
        DiscardSpread();
        ConfigureSpreadLayout(WantsSpread);
        ResetTextPageNumbers();
        UpdateFlowButton();
        UpdatePaperGeometry();
        PaperFrame.UpdateLayout();
    }
}
