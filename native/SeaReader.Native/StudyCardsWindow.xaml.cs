using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;

namespace SeaReader.Native;

public partial class StudyCardsWindow : Window
{
    private const int HorizontalMouseWheel = 0x020E;
    private const int WheelStep = 120;
    private const int WheelQuietMilliseconds = 220;
    private static readonly string[] ReaderBrushes =
        ["WindowSurface", "PaperSurface", "ReaderPaper", "ReaderPaperBorder", "MainInk", "MutedInk", "BorderInk", "AccentInk", "HoverSurface"];

    private sealed record StudyCard(string Front, string Back, AnnotationEntry? Annotation, bool HasLocation = false);

    private readonly StudyCard[] cards;
    private int position;
    private bool showingBack;
    private HwndSource? windowSource;
    private long lastWheelTime;
    private int wheelDirection;
    private int wheelDelta;
    private bool wheelTurned;

    internal StudyCardsWindow(IReadOnlyList<(AnnotationEntry Entry, bool HasLocation)> annotations, IReadOnlyList<EpubGlossaryEntry> glossary,
        MainWindow owner, long? selectedId)
    {
        cards = annotations.Select(card => new StudyCard(card.Entry.Quotation, card.Entry.Note, card.Entry, card.HasLocation))
            .Concat(glossary.Select(term => new StudyCard(term.Term, term.Definition, null))).ToArray();
        if (selectedId.HasValue)
            position = Math.Max(0, Array.FindIndex(cards, card => card.Annotation?.Id == selectedId));
        InitializeComponent();
        Owner = owner;
        foreach (string key in ReaderBrushes)
            if (owner.TryFindResource(key) is { } brush) Resources[key] = brush;
        if (SystemParameters.HighContrast)
        {
            Resources["WindowSurface"] = Resources["PaperSurface"] = Resources["ReaderPaper"] = SystemColors.WindowBrush;
            Resources["MainInk"] = Resources["MutedInk"] = Resources["BorderInk"] =
                Resources["ReaderPaperBorder"] = Resources["AccentInk"] = SystemColors.WindowTextBrush;
            Resources["HoverSurface"] = SystemColors.ControlBrush;
        }

        var ownerArea = owner.ActualHeight > 0 ? owner.ActualHeight : SystemParameters.WorkArea.Height;
        Height = Math.Clamp(ownerArea, MinHeight, Height);
        ShowCard(announce: false);
    }

    internal AnnotationEntry? Destination { get; private set; }

    protected override void OnSourceInitialized(EventArgs e)
    {
        base.OnSourceInitialized(e);
        windowSource = HwndSource.FromHwnd(new WindowInteropHelper(this).Handle);
        windowSource?.AddHook(OnWindowMessage);
        InterfaceLanguage.Changed += RefreshCardLanguage;
    }

    protected override void OnClosed(EventArgs e)
    {
        if (windowSource is { IsDisposed: false }) windowSource.RemoveHook(OnWindowMessage);
        windowSource = null;
        InterfaceLanguage.Changed -= RefreshCardLanguage;
        base.OnClosed(e);
    }

    private void OnLoaded(object sender, RoutedEventArgs e)
    {
        var target = cards.Length == 0 ? CloseStudyCardsButton : FlipStudyCardButton;
        FocusManager.SetFocusedElement(this, target);
        target.Focus();
    }

    private void OnPreviousCard(object sender, RoutedEventArgs e) => MoveCard(-1);

    private void OnNextCard(object sender, RoutedEventArgs e) => MoveCard(1);

    private void MoveCard(int direction)
    {
        var next = position + direction;
        if (next < 0 || next >= cards.Length) return;
        position = next;
        showingBack = false;
        ShowCard(announce: true);
    }

    private void OnFlipCard(object sender, RoutedEventArgs e) => FlipCard();

    private void FlipCard()
    {
        if (cards.Length == 0) return;
        showingBack = !showingBack;
        ShowCard(announce: true);
    }

    private void OnLocateCard(object sender, RoutedEventArgs e)
    {
        if (cards.Length == 0 || cards[position] is not { HasLocation: true, Annotation: { } annotation }) return;
        Destination = annotation;
        DialogResult = true;
    }

    private void RefreshCardLanguage() => ShowCard(announce: false, resetScroll: false);

    private void ShowCard(bool announce, bool resetScroll = true)
    {
        var current = cards.Length == 0 ? null : cards[position];
        StudyCardPosition.Text = current == null ? "0 / 0" : $"{position + 1} / {cards.Length}";
        var positionLabel = current == null ? InterfaceLanguage.Text("暂无卡片") :
            InterfaceLanguage.Format("第 {0} 张，共 {1} 张", position + 1, cards.Length);
        AutomationProperties.SetName(StudyCardPosition, positionLabel);
        var isTerm = current is { Annotation: null };
        var front = InterfaceLanguage.Text(isTerm ? "术语" : "摘录");
        var back = InterfaceLanguage.Text(isTerm ? "释义" : "笔记");
        StudyCardSide.Text = showingBack ? back : front;
        StudyCardFlipLabel.Text = current == null ? "" : InterfaceLanguage.Format("翻到{0}", showingBack ? front : back);
        AutomationProperties.SetName(FlipStudyCardButton, StudyCardFlipLabel.Text);
        AutomationProperties.SetHelpText(FlipStudyCardButton, InterfaceLanguage.Text("按 Enter 翻面，按空格前往下一张。"));
        StudyCardText.Text = CardText(current);
        AutomationProperties.SetName(StudyCardText, current == null ? StudyCardText.Text :
            InterfaceLanguage.Format("{0}。{1}。{2}", positionLabel, StudyCardSide.Text, StudyCardText.Text));
        if (resetScroll) StudyCardScroll.ScrollToTop();
        PreviousStudyCardButton.IsEnabled = position > 0;
        NextStudyCardButton.IsEnabled = position + 1 < cards.Length;
        FlipStudyCardButton.IsEnabled = current != null;
        LocateStudyCardButton.IsEnabled = current?.HasLocation == true;
        if (announce && AutomationPeer.ListenerExists(AutomationEvents.LiveRegionChanged))
            UIElementAutomationPeer.CreatePeerForElement(StudyCardText)?.RaiseAutomationEvent(AutomationEvents.LiveRegionChanged);
    }

    private string CardText(StudyCard? current)
    {
        if (current == null) return InterfaceLanguage.Text("保存高亮或笔记后，可以在这里复习。");
        if (showingBack) return string.IsNullOrWhiteSpace(current.Back)
            ? InterfaceLanguage.Text("定位原文后，可在笔记面板添加笔记。") : current.Back;
        return string.IsNullOrWhiteSpace(current.Front)
            ? InterfaceLanguage.Text("可定位原文查看这条笔记对应的内容。") : current.Front;
    }

    private void OnStudyCardKeyDown(object sender, KeyEventArgs e)
    {
        if (Keyboard.Modifiers != ModifierKeys.None) return;
        switch (e.Key)
        {
            case Key.Left:
                MoveCard(-1);
                break;
            case Key.Right:
                MoveCard(1);
                break;
            case Key.Space when Keyboard.FocusedElement == FlipStudyCardButton || Keyboard.FocusedElement == null:
                MoveCard(1);
                break;
            case Key.Enter when Keyboard.FocusedElement == FlipStudyCardButton || Keyboard.FocusedElement is not Button:
                if (!e.IsRepeat) FlipCard();
                break;
            case Key.Escape:
                Close();
                break;
            default:
                return;
        }
        e.Handled = true;
    }

    private IntPtr OnWindowMessage(IntPtr hwnd, int message, IntPtr wParam, IntPtr lParam, ref bool handled)
    {
        if (message != HorizontalMouseWheel || Keyboard.Modifiers != ModifierKeys.None) return IntPtr.Zero;
        var delta = unchecked((short)(wParam.ToInt64() >> 16));
        var direction = Math.Sign(delta);
        if (direction == 0) return IntPtr.Zero;
        var now = Environment.TickCount64;
        if (now - lastWheelTime > WheelQuietMilliseconds || direction != wheelDirection)
        {
            wheelDirection = direction;
            wheelDelta = 0;
            wheelTurned = false;
        }
        lastWheelTime = now;
        if (!wheelTurned)
        {
            wheelDelta += delta;
            if (Math.Abs(wheelDelta) >= WheelStep)
            {
                wheelTurned = true;
                MoveCard(direction);
            }
        }
        handled = true;
        return IntPtr.Zero;
    }
}
