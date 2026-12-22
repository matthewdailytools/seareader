function Initialize-KindleFixtures([string]$Scratch) {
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
