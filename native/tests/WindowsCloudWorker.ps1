function Invoke-WindowsCloudWorkerProbe([string]$Scratch, [scriptblock]$Probe) {
    $fixture = Join-Path $Scratch 'windows-cloud-worker'
    $site = Join-Path $fixture 'website'
    $source = Join-Path $PSScriptRoot '../../website'
    New-Item -ItemType Directory -Path $site -Force | Out-Null
    foreach ($name in @('package.json', 'package-lock.json', 'wrangler.jsonc', 'migrations', 'worker')) {
        Copy-Item -LiteralPath (Join-Path $source $name) -Destination $site -Recurse
    }
    $npmLogs = Join-Path $fixture 'npm-logs'
    Push-Location -LiteralPath $site
    try {
        npm ci --include=dev --no-audit --no-fund --prefer-offline --fetch-timeout=60000 --fetch-retries=1 `
            --registry=https://registry.npmjs.org/ --replace-registry-host=always "--logs-dir=$npmLogs"
    } finally { Pop-Location }

    $certFile = Join-Path $fixture 'fixture-cert.pem'
    $keyFile = Join-Path $fixture 'fixture-key.pem'
    $key = [Security.Cryptography.RSA]::Create(2048)
    try {
        $request = [Security.Cryptography.X509Certificates.CertificateRequest]::new('CN=SeaReader Windows cloud fixture', $key,
            [Security.Cryptography.HashAlgorithmName]::SHA256, [Security.Cryptography.RSASignaturePadding]::Pkcs1)
        $names = [Security.Cryptography.X509Certificates.SubjectAlternativeNameBuilder]::new()
        $names.AddIpAddress([Net.IPAddress]::Loopback)
        $request.CertificateExtensions.Add($names.Build())
        $now = [DateTimeOffset]::UtcNow
        $certificate = $request.CreateSelfSigned($now.AddMinutes(-1), $now.AddHours(2))
        try {
            [IO.File]::WriteAllText($certFile, $certificate.ExportCertificatePem())
            [IO.File]::WriteAllText($keyFile, $key.ExportPkcs8PrivateKeyPem())
        } finally { $certificate.Dispose() }
    } finally { $key.Dispose() }

    $ready = Join-Path $fixture 'origin'
    $node = (Get-Command node -CommandType Application | Select-Object -First 1).Source
    $startup = [Diagnostics.ProcessStartInfo]::new($node)
    $startup.UseShellExecute = $false
    $startup.RedirectStandardInput = $true
    $startup.RedirectStandardError = $true
    $startup.WorkingDirectory = $fixture
    foreach ($argument in @((Join-Path $PSScriptRoot 'WindowsCloudWorker.mjs'), $site, $keyFile, $certFile, $ready)) {
        $startup.ArgumentList.Add($argument)
    }
    $worker = [Diagnostics.Process]::Start($startup)
    $errors = $worker.StandardError.ReadToEndAsync()
    try {
        $deadline = [Diagnostics.Stopwatch]::StartNew()
        while (!(Test-Path -LiteralPath $ready -PathType Leaf)) {
            if ($worker.HasExited) { throw "The disposable cloud Worker exited with code $($worker.ExitCode)." }
            if ($deadline.Elapsed.TotalSeconds -gt 45) { throw 'The disposable cloud Worker did not become ready.' }
            Start-Sleep -Milliseconds 150
        }
        & $Probe
    } finally {
        try {
            if (!$worker.HasExited) {
                $worker.StandardInput.Dispose()
                if (!$worker.WaitForExit(8000)) {
                    $worker.Kill($true)
                    $worker.WaitForExit()
                }
            }
            $diagnostics = $errors.GetAwaiter().GetResult()
            if ($diagnostics) { Write-Output $diagnostics }
        } finally { $worker.Dispose() }
    }
}
