param(
    [Parameter(Mandatory)]
    [string]$Archive,
    [switch]$VerifyReaderTitlebar,
    [switch]$VerifyStartupSpread,
    [switch]$VerifyMultilingual,
    [switch]$VerifyReadingData,
    [switch]$VerifyCloudAccount,
    [switch]$VerifyCloudWorker,
    [switch]$VerifyCloudHostedStart,
    [switch]$VerifyCloudHostedSync
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ($VerifyCloudHostedStart -and $VerifyCloudHostedSync) {
    throw 'Choose one hosted WorkOS verification mode.'
}
$zip = (Resolve-Path -LiteralPath $Archive).ProviderPath
$scratchRoot = if ($env:SEAREADER_SCRATCH) { $env:SEAREADER_SCRATCH } else { [IO.Path]::GetTempPath() }
$scratch = Join-Path $scratchRoot ('seareader-portable-test-' + [Guid]::NewGuid().ToString('N'))
$package = Join-Path $scratch 'package'
$temporaryVariables = @('TEMP', 'TMP', 'TMPDIR')
$previousTemporaryPaths = @{}
foreach ($name in $temporaryVariables) {
    $previousTemporaryPaths[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
}
$verified = $false
New-Item -ItemType Directory -Path $scratch | Out-Null
try {
    foreach ($name in $temporaryVariables) {
        [Environment]::SetEnvironmentVariable($name, $scratch, 'Process')
    }
    [IO.Compression.ZipFile]::ExtractToDirectory($zip, $package)

    function Assert-X64Executable([string]$RelativePath) {
        $reader = [IO.BinaryReader]::new([IO.File]::OpenRead((Join-Path $package $RelativePath)))
        try {
            if ($reader.ReadUInt16() -ne 0x5A4D) { throw "$RelativePath does not have a PE header" }
            $reader.BaseStream.Position = 0x3c
            $reader.BaseStream.Position = $reader.ReadUInt32()
            if ($reader.ReadUInt32() -ne 0x4550 -or $reader.ReadUInt16() -ne 0x8664) {
                throw "$RelativePath is not a Windows x64 executable"
            }
        } finally {
            $reader.Dispose()
        }
    }

    foreach ($name in @('SeaReader.exe', 'leptonica-1.87.0.dll', 'tesseract55.dll', 'local-worker/node.exe')) {
        Assert-X64Executable $name
    }
    $executable = Join-Path $package 'SeaReader.exe'
    if ((Get-AuthenticodeSignature -LiteralPath $executable).Status -ne 'NotSigned') {
        throw 'Expected an unsigned internal build'
    }
    foreach ($language in @('chi_sim', 'eng', 'jpn')) {
        $reader = [IO.BinaryReader]::new([IO.File]::OpenRead((Join-Path $package "ocr-models/$language.traineddata.gz")))
        try {
            if ($reader.ReadUInt16() -ne 0x8B1F) { throw "OCR model $language does not contain gzip data" }
        } finally {
            $reader.Dispose()
        }
    }
    Write-Output 'PASS Package contains Windows x64 binaries and all three compressed OCR models.'

    $worker = Join-Path $package 'local-worker'
    Push-Location -LiteralPath $worker
    try {
        $import = @'
const onnx = await import("onnxruntime-node");
const transformers = await import("@huggingface/transformers");
if (typeof (onnx.default ?? onnx).InferenceSession !== "function" || typeof transformers.pipeline !== "function")
    throw new Error("Missing packaged translation runtime exports");
console.log("PASS Bundled Node loaded Transformers and the native ONNX runtime.");
'@
        & (Join-Path $worker 'node.exe') --input-type=module --eval $import
    } finally {
        Pop-Location
    }

    $samples = @(
        @{ Name = 'pss-support.epub'; ApiUri = 'https://api.github.com/repos/w3c/epub-tests/contents/tests/pss-support.epub?ref=d22a6b70b1e221cef718ebf982d53c69d0f8442d'; Sha = 'F1BD40293B693A97F36AED36A1074F14D6C600199ABFFE14BDB5E98364F1B6F9' },
        @{ Name = 'w3c-wai-dummy.pdf'; Uri = 'https://www.w3.org/WAI/ER/tests/xhtml/testfiles/resources/pdf/dummy.pdf'; Sha = '3DF79D34ABBCA99308E79CB94461C1893582604D68329A41FD4BEC1885E6ADB4' }
    )
    if ($VerifyStartupSpread) {
        $libmobiRevision = '85dcfe803fc2a21020ddcf15c3eb66b93d388add'
        $kindleFixtures = @(
            @{ Name = 'kindle-cp1252.mobi'; Asset = 'sample-cp1252.mobi'; Sha = 'E77AA8F99D65F12BC7B5D71F272A2A4A8F36FE6D5C00E9B95C8A926B145AD088' },
            @{ Name = 'kindle-ncx.azw'; Asset = 'sample-ncx.mobi'; Sha = 'BB33217F3369D8CA6C5A373CA8E21A151BE5494F5DE6623AA9E7F42FB5FED743' },
            @{ Name = 'kindle-kf8.azw3'; Asset = 'sample-obfuscated-fonts.mobi'; Sha = '34FC67043EEEAA6563481D6EA2FEA1B5349CB73E459A1F10E3AA09186F56302E' }
        )
        foreach ($sample in $kindleFixtures) {
            $asset = $sample.Asset
            $path = Join-Path $scratch $sample.Name
            try {
                $raw = "https://raw.githubusercontent.com/bfabiszewski/libmobi/$libmobiRevision/tests/samples/$asset"
                Invoke-WebRequest -Uri $raw -OutFile $path -MaximumRetryCount 2 -RetryIntervalSec 2 -TimeoutSec 30
            } catch {
                $api = "https://api.github.com/repos/bfabiszewski/libmobi/contents/tests/samples/${asset}?ref=$libmobiRevision"
                $response = Invoke-RestMethod -Uri $api -TimeoutSec 30
                [IO.File]::WriteAllBytes($path, [Convert]::FromBase64String($response.content))
            }
            if ((Get-FileHash -LiteralPath $path).Hash -ne $sample.Sha) { throw "Sample digest changed: $($sample.Name)" }
        }
    }
    foreach ($sample in $samples) {
        $path = Join-Path $scratch $sample.Name
        if ($sample.ApiUri) {
            $response = Invoke-RestMethod -Uri $sample.ApiUri -TimeoutSec 30 -MaximumRetryCount 2 -RetryIntervalSec 2
            [IO.File]::WriteAllBytes($path, [Convert]::FromBase64String($response.content))
        } else {
            Invoke-WebRequest -Uri $sample.Uri -OutFile $path -MaximumRetryCount 2 -RetryIntervalSec 2 -TimeoutSec 30
        }
        if ((Get-FileHash -LiteralPath $path).Hash -ne $sample.Sha) { throw "Sample digest changed: $($sample.Name)" }
    }

    Add-Type -Path (Join-Path $PSScriptRoot 'PortableSmokeDesktop.cs')
    [SeaReaderPackageSmoke]::Run($executable, (Join-Path $scratch 'library'),
        (Join-Path $scratch $samples[0].Name), (Join-Path $scratch $samples[1].Name))

    function Assert-ReaderProbe([string]$Name, [string]$LogName, [string]$Title, [string]$Mode) {
        $probe = Join-Path $scratch $Name
        $project = Join-Path $PSScriptRoot "$Name.csproj"
        $dotnet = (Get-Command dotnet -CommandType Application | Select-Object -First 1).Source
        $buildIsolation = @()
        if ($VerifyCloudWorker -or $VerifyCloudHostedStart -or $VerifyCloudHostedSync) {
            $buildIsolation = @('--disable-build-servers', '-p:UseSharedCompilation=false')
        }
        & $dotnet build $project -c Release -o $probe "-p:BaseIntermediateOutputPath=$probe/obj/" "-p:SeaReaderPackage=$package" @buildIsolation
        $log = Join-Path $scratch $LogName
        try {
            $probeArguments = @($package, $scratch)
            if ($Mode) { $probeArguments += $Mode }
            $code = [SeaReaderPackageSmoke]::RunManagedProbe($dotnet, (Join-Path $probe "$Name.dll"), [string[]]$probeArguments)
            if ($code -ne 0) { throw "$Title failed with code $code" }
        } catch {
            if ($env:GITHUB_ACTIONS -eq 'true' -and (Test-Path -LiteralPath $log)) {
                $errorLines = Get-Content -LiteralPath $log | Where-Object { $_ -match 'Exception:' }
                foreach ($errorLine in @($errorLines) | Select-Object -First 2) {
                    if ($errorLine) { Write-Output ("::error title=${Title}::" + $errorLine.Replace('%', '%25')) }
                }
            }
            throw
        } finally {
            if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log }
        }
    }

    if ($VerifyReaderTitlebar) { Assert-ReaderProbe 'ReaderTitlebarSmoke' 'reader-titlebar.log' 'Reader title bar smoke' }
    if ($VerifyMultilingual) { Assert-ReaderProbe 'ReaderStartupSpreadSmoke' 'reader-multilingual.log' 'Multilingual native reader smoke' 'multilingual-reader' }
    if ($VerifyCloudAccount) { Assert-ReaderProbe 'ReaderStartupSpreadSmoke' 'library-cloud-account.log' 'Native account and DPAPI smoke' 'library-cloud-account' }
    if ($VerifyCloudWorker) {
        . (Join-Path $PSScriptRoot 'WindowsCloudWorker.ps1')
        Invoke-WindowsCloudWorkerProbe $scratch {
            Assert-ReaderProbe 'ReaderStartupSpreadSmoke' 'windows-cloud-worker.log' 'Native account and local Worker sync' 'windows-cloud-worker'
        }
    }
    if ($VerifyCloudHostedStart -or $VerifyCloudHostedSync) {
        $mode = if ($VerifyCloudHostedSync) { 'windows-cloud-hosted-sync' } else { 'windows-cloud-hosted-start' }
        . (Join-Path $PSScriptRoot 'WindowsCloudHostedStart.ps1')
        Invoke-WindowsCloudHostedStartProbe $scratch {
            Assert-ReaderProbe 'ReaderStartupSpreadSmoke' "$mode.log" 'Native account and hosted WorkOS' $mode
        }
    }
    if ($VerifyReadingData) {
        $previousExchangeFixtures = $env:SEAREADER_MOBILE_EXCHANGE_FIXTURES
        $env:SEAREADER_MOBILE_EXCHANGE_FIXTURES = Join-Path $PSScriptRoot 'FormatFeed/epub-exchange'
        try { Assert-ReaderProbe 'ReaderStartupSpreadSmoke' 'library-reading-data.log' 'Library reading data dialogs smoke' 'library-reading-data' }
        finally { $env:SEAREADER_MOBILE_EXCHANGE_FIXTURES = $previousExchangeFixtures }
    }
    if ($VerifyStartupSpread) {
        Assert-ReaderProbe 'ReaderStartupSpreadSmoke' 'reader-library-recent-focus.log' 'Library recent-order focus smoke' 'library-recent-focus'
        Assert-ReaderProbe 'ReaderStartupSpreadSmoke' 'library-transfer.log' 'Library subscriptions and downloads smoke' 'library-transfer'
        Assert-ReaderProbe 'ReaderStartupSpreadSmoke' 'reader-home-reading-goals.log' 'Home modules and themes smoke' 'home-reading-goals'
        Assert-ReaderProbe 'ReaderStartupSpreadSmoke' 'reader-mixed-flow.log' 'Reader mixed and per-book flow smoke' 'mixed-flow'
        Assert-ReaderProbe 'ReaderStartupSpreadSmoke' 'reader-novel-contents.log' 'Reader TXT chapter navigation smoke' 'novel-contents'
        Assert-ReaderProbe 'ReaderStartupSpreadSmoke' 'reader-navigator-dock.log' 'Reader remembered navigator dock smoke' 'reader-navigator-dock'
        Assert-ReaderProbe 'ReaderStartupSpreadSmoke' 'reader-fullscreen-navigation.log' 'Reader fullscreen navigation smoke' 'fullscreen-navigation'
        Assert-ReaderProbe 'ReaderStartupSpreadSmoke' 'reader-display-awake.log' 'Reader display awake smoke' 'display-awake'
        Assert-ReaderProbe 'ReaderStartupSpreadSmoke' 'reader-epub-series.log' 'Reader EPUB series smoke' 'epub-series'
        Assert-ReaderProbe 'ReaderStartupSpreadSmoke' 'library-series.log' 'Library series browse smoke' 'library-series'
        Assert-ReaderProbe 'ReaderStartupSpreadSmoke' 'reader-extra-formats.log' 'Reader ODT and comic smoke' 'extra-formats'
        Assert-ReaderProbe 'ReaderStartupSpreadSmoke' 'reader-kindle-formats.log' 'Reader Kindle formats smoke' 'kindle-formats'
        Assert-ReaderProbe 'ReaderStartupSpreadSmoke' 'reader-print-replica.log' 'Reader Print Replica smoke' 'print-replica'
        Assert-ReaderProbe 'ReaderStartupSpreadSmoke' 'reader-startup-spread.log' 'Reader startup spread smoke'
        Assert-ReaderProbe 'ReaderStartupSpreadSmoke' 'reader-pdf-search-history.log' 'Reader PDF search history smoke' 'pdf-search'
        Assert-ReaderProbe 'ReaderStartupSpreadSmoke' 'reader-search-continuation.log' 'Reader book-wide search continuation smoke' 'search-continuation'
        Assert-ReaderProbe 'ReaderStartupSpreadSmoke' 'reader-vertical-search.log' 'Reader authored vertical EPUB search smoke' 'vertical-search'
        Assert-ReaderProbe 'ReaderStartupSpreadSmoke' 'reader-vertical-printed-search.log' 'Reader authored vertical EPUB printed page smoke' 'vertical-printed-search'
        Assert-ReaderProbe 'ReaderStartupSpreadSmoke' 'reader-vertical-reflow.log' 'Reader authored vertical EPUB reflow smoke' 'vertical-reflow'
        Assert-ReaderProbe 'ReaderStartupSpreadSmoke' 'reader-vertical-blank-page.log' 'Reader authored vertical EPUB blank-page smoke' 'vertical-blank-page'
    }

    $checksum = (Get-FileHash -LiteralPath $zip).Hash.ToLowerInvariant()
    $size = (Get-Item -LiteralPath $zip).Length
    Set-Content -LiteralPath "$zip.sha256" -Value "$checksum  $(Split-Path -Path $zip -Leaf)" -Encoding ascii
    "Verified portable archive SHA-256 $checksum and $size bytes"
    $verified = $true
} finally {
    foreach ($name in $temporaryVariables) {
        [Environment]::SetEnvironmentVariable($name, $previousTemporaryPaths[$name], 'Process')
    }
    # On Windows, just-closed probes or antivirus may briefly hold an extracted file.
    for ($attempt = 1; $attempt -le 5; $attempt++) {
        try {
            if (Test-Path -LiteralPath $scratch) {
                Remove-Item -LiteralPath $scratch -Recurse -Force
            }
            break
        } catch {
            if ($attempt -eq 5) {
                if ($verified) { throw }
                Write-Warning "Could not remove portable test data at '$scratch': $($_.Exception.Message)" -WarningAction Continue
            } else {
                Start-Sleep -Milliseconds 250
            }
        }
    }
}
