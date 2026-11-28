param(
  [Parameter(Mandatory)][string]$BuildDirectory,
  [Parameter(Mandatory)][string]$ExpectedHostSha,
  [Parameter(Mandatory)][string]$ExpectedDllSha,
  [Parameter(Mandatory)][string]$SamplesDirectory
)
$ErrorActionPreference='Stop'
$build=(Resolve-Path -LiteralPath $BuildDirectory).Path
$executable=Join-Path $build 'SeaReader.exe'
$hostHash=(Get-FileHash -LiteralPath $executable -Algorithm SHA256).Hash
$dllHash=(Get-FileHash -LiteralPath (Join-Path $build 'SeaReader.dll') -Algorithm SHA256).Hash
if ($hostHash -ne $ExpectedHostSha -or $dllHash -ne $ExpectedDllSha) {
  throw "Unexpected installed binary SHA-256. Host $hostHash; DLL $dllHash"
}
$version=Split-Path -Path $build -Leaf
$profile=Join-Path $env:TEMP ('seareader-installed-apphost-'+$version+'-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $profile | Out-Null
$epub=Join-Path $profile 'W3C EPUB specimen.epub'
$pdf=Join-Path $profile 'w3c-wai-dummy.pdf'
Copy-Item -LiteralPath (Join-Path $SamplesDirectory 'w3c-pss-support.epub') -Destination $epub
Copy-Item -LiteralPath (Join-Path $SamplesDirectory 'w3c-wai-dummy.pdf') -Destination $pdf
$source=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'SmokeDesktop.cs.txt') -Raw
$source=$source.Replace('SeaReaderPrivateProcessProbe','SeaReaderInstalledFormatsProcessProbe')
$source=$source.Replace('string alpha=Path.GetFileNameWithoutExtension(firstFile);','string alpha="pss-support";')
$source=$source.Replace('new PDF/TXT replaced shell route opens in original process','forwarded PDF opens in original process')
$source=$source.Replace('First live process owns one canonical library and an independent startup reader.','First installed process owns a canonical library and an independent EPUB reader named from EPUB metadata.')
$source=$source.Replace('Second process forwards Beta and duplicate Alpha to the incumbent without a duplicate or replaced reader.','Second process forwards valid PDF and duplicate EPUB to the incumbent, preserving distinct EPUB and PDF reader HWNDs.')
$modules=@"
            using (var process = Process.GetProcessById(main.Id))
            {
                string expectedRoot = Path.Combine(Path.GetDirectoryName(executable), "runtime") + Path.DirectorySeparatorChar;
                foreach (string nameToFind in new [] {"coreclr.dll", "wpfgfx_cor3.dll"})
                {
                    string loadedPath = null;
                    foreach (ProcessModule module in process.Modules)
                        if (string.Equals(module.ModuleName, nameToFind, StringComparison.OrdinalIgnoreCase))
                            loadedPath = module.FileName;
                    Check(loadedPath != null && loadedPath.StartsWith(expectedRoot, StringComparison.OrdinalIgnoreCase),
                        nameToFind + " loaded from the installed bundled runtime: " + loadedPath);
                }
            }
"@
$anchor='            var secondary=Launch(firstFile,secondFile);'
$source=$source.Replace($anchor,$modules+[Environment]::NewLine+$anchor)
$after='            Close(library);'
$restoreCheck='            Check(!IsIconic(alphaWindow) && Find(main,alpha)==alphaWindow, "Opening the same EPUB restores the original minimized reader HWND.");'
$source=$source.Insert($source.IndexOf($after),$restoreCheck+[Environment]::NewLine)
Add-Type -TypeDefinition $source
$log=Join-Path $profile 'apphost-results.log'
@("Installed apphost $executable","EXE SHA256 $hostHash","DLL SHA256 $dllHash","Private test data $profile") |
  Tee-Object -FilePath $log
try {
  [SeaReaderInstalledFormatsProcessProbe]::Run($executable,(Join-Path $profile 'data'),$epub,$pdf) |
    Tee-Object -FilePath $log -Append
}
catch {
  $_ | Out-String | Tee-Object -FilePath $log -Append
  throw
}
