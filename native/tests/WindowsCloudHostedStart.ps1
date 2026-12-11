function Invoke-WindowsCloudHostedStartProbe([string]$Scratch, [scriptblock]$Verify) {
    if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted') {
        throw 'Hosted WorkOS start requires a disposable GitHub-hosted Windows runner.'
    }
    if (Get-Process -Name msedge -ErrorAction SilentlyContinue) {
        throw 'A browser is already running on the disposable Windows runner.'
    }

    # ShellExecute uses the actual HTTPS default handler. Scope its Edge profile to this run.
    $path = 'Software\Policies\Microsoft\Edge'
    $settings = [ordered]@{
        UserDataDir = Join-Path $Scratch 'hosted-workos-edge'
        HideFirstRunExperience = 1
        StartupBoostEnabled = 0
        BackgroundModeEnabled = 0
        BrowserSignin = 0
        SyncDisabled = 1
    }
    $user = [Microsoft.Win32.Registry]::CurrentUser
    foreach ($base in @($user, [Microsoft.Win32.Registry]::LocalMachine)) {
        $existing = $base.OpenSubKey($path)
        if ($existing) {
            try {
                foreach ($name in $settings.Keys) {
                    if ($existing.GetValueNames() -contains $name) {
                        throw 'An existing Edge policy would overlap the isolated browser profile.'
                    }
                }
            } finally { $existing.Dispose() }
        }
    }
    $existing = $user.OpenSubKey($path)
    $createdKey = !$existing
    if ($existing) { $existing.Dispose() }
    $policy = $user.CreateSubKey($path)
    $installed = @()
    try {
        foreach ($name in $settings.Keys) {
            $kind = if ($name -eq 'UserDataDir') { 'String' } else { 'DWord' }
            $policy.SetValue($name, $settings[$name], [Microsoft.Win32.RegistryValueKind]$kind)
            $installed += $name
        }
        & $Verify
    } finally {
        try {
            foreach ($name in $installed) { $policy.DeleteValue($name, $false) }
            if ($createdKey -and $policy.ValueCount -eq 0 -and $policy.SubKeyCount -eq 0) {
                $policy.Dispose()
                $user.DeleteSubKey($path, $false)
            }
        } finally { $policy.Dispose() }
    }
}
