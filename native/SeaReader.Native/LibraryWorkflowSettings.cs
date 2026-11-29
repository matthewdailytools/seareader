namespace SeaReader.Native;

internal static class LibraryWorkflowSettings
{
    internal const string StartupPreference = "library-startup-mode";
    internal const string ImportPreference = "library-after-single-import";
    internal const string Library = "library";
    internal const string LastRead = "last-read";
    internal const string Open = "open";

    internal static bool CanContinue(BookEntry book, LibraryReadingState state) =>
        book.OpenedAt.HasValue && !book.ContinueHidden && (state != LibraryReadingState.Finished || book.IsRereading);
}
