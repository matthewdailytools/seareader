param([string]$OutputPath = (Join-Path $PSScriptRoot 'SeaReader.Native/Assets/SeaReader.ico'))

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationCore, PresentationFramework, WindowsBase

$presentation = 'http://schemas.microsoft.com/winfx/2006/xaml/presentation'
$xaml = 'http://schemas.microsoft.com/winfx/2006/xaml'
$windowPath = Join-Path $PSScriptRoot 'SeaReader.Native/MainWindow.xaml'
$window = [Xml.XmlDocument]::new()
$window.Load($windowPath)
$names = [Xml.XmlNamespaceManager]::new($window.NameTable)
$names.AddNamespace('wpf', $presentation)
$names.AddNamespace('x', $xaml)
$glyph = $window.SelectSingleNode('/wpf:Window/wpf:Window.Resources/wpf:StreamGeometry[@x:Key="SeaReaderBookGlyph"]', $names)
$drawing = $window.SelectSingleNode('/wpf:Window/wpf:Window.Resources/wpf:DrawingImage[@x:Key="SeaReaderWindowIconDrawing"]', $names)
if (!$glyph -or !$drawing) { throw 'The SeaReader window drawing or its book glyph is missing.' }

$icon = [Xml.XmlDocument]::new()
$root = $icon.AppendChild($icon.ImportNode($drawing, $true))
$root.RemoveAttribute('Key', $xaml)
$root.SetAttribute('xmlns', $presentation)
$shape = $root.SelectSingleNode('.//wpf:GeometryDrawing[@Geometry="{StaticResource SeaReaderBookGlyph}"]', $names)
if (!$shape) { throw 'The icon drawing does not reference the shared book glyph.' }
$shape.SetAttribute('Geometry', $glyph.InnerText)
$image = [Windows.Markup.XamlReader]::Parse($icon.OuterXml)

$frames = foreach ($size in 16, 20, 24, 32, 40, 48, 64, 128, 256) {
    $visual = [Windows.Media.DrawingVisual]::new()
    $canvas = $visual.RenderOpen()
    try { $canvas.DrawImage($image, [Windows.Rect]::new(0, 0, $size, $size)) }
    finally { $canvas.Close() }
    $bitmap = [Windows.Media.Imaging.RenderTargetBitmap]::new($size, $size, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
    $bitmap.Render($visual)
    $png = [Windows.Media.Imaging.PngBitmapEncoder]::new()
    $png.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bitmap))
    $memory = [IO.MemoryStream]::new()
    try {
        $png.Save($memory)
        [pscustomobject]@{ Size = $size; Png = $memory.ToArray() }
    }
    finally { $memory.Dispose() }
}

$file = [IO.Path]::GetFullPath($OutputPath)
[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($file)) | Out-Null
$writer = [IO.BinaryWriter]::new([IO.File]::Create($file))
try {
    # An ICO directory stores zero in either dimension for a 256-pixel frame.
    $writer.Write([uint16]0)
    $writer.Write([uint16]1)
    $writer.Write([uint16]$frames.Count)
    $offset = 6 + 16 * $frames.Count
    foreach ($frame in $frames) {
        $dimension = [byte]($frame.Size % 256)
        $writer.Write($dimension)
        $writer.Write($dimension)
        $writer.Write([uint16]0)
        $writer.Write([uint16]1)
        $writer.Write([uint16]32)
        $writer.Write([uint32]$frame.Png.Length)
        $writer.Write([uint32]$offset)
        $offset += $frame.Png.Length
    }
    foreach ($frame in $frames) { $writer.Write([byte[]]$frame.Png) }
}
finally { $writer.Dispose() }
Get-Item -LiteralPath $file
