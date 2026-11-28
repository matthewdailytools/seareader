param(
    [Parameter(Mandatory)]
    [string]$Archive,
    [switch]$VerifyReaderTitlebar
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$zip = (Resolve-Path -LiteralPath $Archive).ProviderPath
$scratch = Join-Path $env:TEMP ('seareader-portable-test-' + [Guid]::NewGuid().ToString('N'))
$package = Join-Path $scratch 'package'
New-Item -ItemType Directory -Path $scratch | Out-Null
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
    @{ Name = 'pss-support.epub'; Uri = 'https://w3c.github.io/epub-tests/tests/pss-support.epub'; Sha = '604D179A61B86D2D08009AB2239001CFC6862A1702FED6A4576B5ADCF2BC19A3' },
    @{ Name = 'w3c-wai-dummy.pdf'; Uri = 'https://www.w3.org/WAI/ER/tests/xhtml/testfiles/resources/pdf/dummy.pdf'; Sha = '3DF79D34ABBCA99308E79CB94461C1893582604D68329A41FD4BEC1885E6ADB4' }
)
foreach ($sample in $samples) {
    $path = Join-Path $scratch $sample.Name
    Invoke-WebRequest -Uri $sample.Uri -OutFile $path -MaximumRetryCount 2 -RetryIntervalSec 2 -TimeoutSec 30
    if ((Get-FileHash -LiteralPath $path).Hash -ne $sample.Sha) { throw "Sample digest changed: $($sample.Name)" }
}

Add-Type -Path (Join-Path $PSScriptRoot 'PortableSmokeDesktop.cs')
[SeaReaderPackageSmoke]::Run($executable, (Join-Path $scratch 'library'),
    (Join-Path $scratch $samples[0].Name), (Join-Path $scratch $samples[1].Name))

if ($VerifyReaderTitlebar) {
    $probe = Join-Path $scratch 'reader-titlebar'
    $project = Join-Path $PSScriptRoot 'ReaderTitlebarSmoke.csproj'
    $dotnet = (Get-Command dotnet -CommandType Application | Select-Object -First 1).Source
    & $dotnet build $project -c Release -o $probe "-p:SeaReaderPackage=$package"
    $log = Join-Path $scratch 'reader-titlebar.log'
    try {
        $code = [SeaReaderPackageSmoke]::RunManagedProbe($dotnet, (Join-Path $probe 'ReaderTitlebarSmoke.dll'), $package, $scratch)
        if ($code -ne 0) { throw "Reader title bar smoke failed with code $code" }
    } catch {
        if ($env:GITHUB_ACTIONS -eq 'true' -and (Test-Path -LiteralPath $log)) {
            $errorLine = Get-Content -LiteralPath $log | Where-Object { $_ -match 'Exception:' } | Select-Object -First 1
            if ($errorLine) { Write-Output ('::error title=Reader title bar smoke::' + $errorLine.Replace('%', '%25')) }
        }
        throw
    } finally {
        if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log }
    }
}

$checksum = (Get-FileHash -LiteralPath $zip).Hash.ToLowerInvariant()
$size = (Get-Item -LiteralPath $zip).Length
Set-Content -LiteralPath "$zip.sha256" -Value "$checksum  $(Split-Path -Path $zip -Leaf)" -Encoding ascii
"Verified portable archive SHA-256 $checksum and $size bytes"
