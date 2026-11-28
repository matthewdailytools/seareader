$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ((git rev-parse 'HEAD^') -ne $env:BUILD_COMMIT) { throw 'Release does not reference the verified source commit' }

$base = Join-Path $env:RUNNER_TEMP $env:BASE_NAME
$asset = Join-Path $env:RUNNER_TEMP $env:ASSET_NAME
$notesFile = Join-Path $env:RUNNER_TEMP 'seareader-release-notes.md'
gh release download $env:BASE_TAG --pattern $env:BASE_NAME --output $base
if ((Get-Item -LiteralPath $base).Length -ne [long]$env:BASE_SIZE -or
    (Get-FileHash -LiteralPath $base).Hash -ne $env:BASE_SHA) {
    throw 'The base ZIP differs from the verified public asset'
}
python (Join-Path $PSScriptRoot 'repackage.py') $base $asset
$checksum = (Get-FileHash -LiteralPath $asset).Hash.ToLowerInvariant()
$bytes = (Get-Item -LiteralPath $asset).Length
"Verified archive SHA-256 $checksum, $bytes bytes"

$package = Join-Path $env:RUNNER_TEMP 'seareader-portable-160'
[IO.Compression.ZipFile]::ExtractToDirectory($asset, $package)
$executable = Join-Path $package 'SeaReader.exe'
if ((Get-AuthenticodeSignature -LiteralPath $executable).Status -ne 'NotSigned') {
    throw 'The portable Windows apphost must be unsigned'
}
$samples = Join-Path $env:RUNNER_TEMP 'seareader-smoke-samples'
New-Item -ItemType Directory -Path $samples | Out-Null
$fixtures = @(
    @{ Name = 'w3c-pss-support.epub'; Url = 'https://w3c.github.io/epub-tests/tests/pss-support.epub'; Sha = '604D179A61B86D2D08009AB2239001CFC6862A1702FED6A4576B5ADCF2BC19A3' },
    @{ Name = 'w3c-wai-dummy.pdf'; Url = 'https://www.w3.org/WAI/ER/tests/xhtml/testfiles/resources/pdf/dummy.pdf'; Sha = '3DF79D34ABBCA99308E79CB94461C1893582604D68329A41FD4BEC1885E6ADB4' }
)
foreach ($item in $fixtures) {
    $path = Join-Path $samples $item.Name
    Invoke-WebRequest -Uri $item.Url -OutFile $path -MaximumRetryCount 2 -RetryIntervalSec 2 -TimeoutSec 30
    if ((Get-FileHash -LiteralPath $path).Hash -ne $item.Sha) { throw "Unexpected W3C fixture SHA: $($item.Name)" }
}
& (Join-Path $PSScriptRoot 'Test-Package.ps1') -BuildDirectory $package -ExpectedHostSha $env:HOST_SHA -ExpectedDllSha $env:DLL_SHA -SamplesDirectory $samples
if ((Get-FileHash -LiteralPath $asset).Hash -ne $checksum) { throw 'ZIP changed during startup verification' }

$notes = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'notes.md') -Raw
$notes += [Environment]::NewLine + "便携 ZIP SHA-256: $checksum" + [Environment]::NewLine
$notes += "文件清单 SHA-256: $env:CATALOG_SHA" + [Environment]::NewLine
[IO.File]::WriteAllText($notesFile, $notes)
gh release create $env:RELEASE_TAG "$asset#Windows 11 x64 未签名便携包" --target $env:BUILD_COMMIT --draft --prerelease --latest=false --title 'SeaReader Windows 11 x64 原生版 preview.160 内测版' --notes-file $notesFile
$releaseId = gh release view $env:RELEASE_TAG --json databaseId --jq .databaseId
$assets = @(gh api "repos/$env:GH_REPO/releases/$releaseId/assets" | ConvertFrom-Json)
if ($assets.Count -ne 1 -or $assets[0].name -ne $env:ASSET_NAME -or
    $assets[0].digest -ne "sha256:$checksum" -or $assets[0].size -ne $bytes -or
    $assets[0].state -ne 'uploaded') {
    throw 'The uploaded release asset differs from the verified portable ZIP'
}
gh release edit $env:RELEASE_TAG --draft=false --prerelease --latest=false
gh release view $env:RELEASE_TAG --json url,isDraft,isPrerelease
