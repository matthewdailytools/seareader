using System.Windows.Controls;

namespace SeaReader.Native;

public partial class BookInfoDetails : UserControl
{
    public BookInfoDetails() => InitializeComponent();

    internal void FocusTitle()
    {
        BookInfoTitle.Select(0, 0);
        BookInfoTitle.Focus();
    }
}
