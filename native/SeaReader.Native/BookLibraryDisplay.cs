using System.ComponentModel;
using System.Windows.Media.Imaging;

namespace SeaReader.Native;

public sealed class BookLibraryDisplay : INotifyPropertyChanged
{
    private readonly bool retainTitle;

    internal BookLibraryDisplay(string fallbackTitle, bool retainTitle = false)
    {
        Title = fallbackTitle;
        this.retainTitle = retainTitle;
    }

    public string Title { get; private set; }
    public string Author { get; private set; } = "";
    public string ResumeLabel { get; private set; } = InterfaceLanguage.Text("在读");
    public BitmapSource? Cover { get; private set; }
    internal bool DetailsChecked { get; private set; }

    public event PropertyChangedEventHandler? PropertyChanged;

    internal bool Apply(LibraryBookMetadata metadata)
    {
        string title = retainTitle || metadata.Title.Length == 0 ? Title : metadata.Title;
        string author = metadata.Author.Length == 0 ? Author : metadata.Author;
        bool titleChanged = Title != title;
        bool authorChanged = Author != author;
        Title = title;
        Author = author;
        DetailsChecked |= metadata.DetailsChecked;
        if (titleChanged) PropertyChanged?.Invoke(this, new(nameof(Title)));
        if (authorChanged) PropertyChanged?.Invoke(this, new(nameof(Author)));
        return titleChanged || authorChanged;
    }

    internal void SetCover(BitmapSource? cover)
    {
        if (ReferenceEquals(Cover, cover)) return;
        Cover = cover;
        PropertyChanged?.Invoke(this, new(nameof(Cover)));
    }

    internal void SetResumeLabel(string value)
    {
        if (ResumeLabel == value) return;
        ResumeLabel = value;
        PropertyChanged?.Invoke(this, new(nameof(ResumeLabel)));
    }
}
