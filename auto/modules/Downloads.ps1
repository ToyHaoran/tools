function Get-Arch {
    $raw = $env:PROCESSOR_ARCHITECTURE
    if ($env:PROCESSOR_ARCHITEW6432) { $raw = $env:PROCESSOR_ARCHITEW6432 }
    switch -Regex ($raw) {
        '^(AMD64|X64)$' { return 'x64' }
        '^ARM64$'       { return 'arm64' }
        '^X86$'         { return 'x86' }
        default         { throw ('unsupported processor architecture: ' + $raw) }
    }
}

function Resolve-Proxy {
    param($Proxy, $NoProxy)
    if ($NoProxy) { return $null }
    if ($Proxy) {
        if ($Proxy -match '^[a-zA-Z][a-zA-Z0-9+.-]*://') { return $Proxy }
        return ('http://' + $Proxy)
    }
    try {
        $ie = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction Stop
    } catch {
        return $null
    }
    if (-not $ie.ProxyEnable -or -not $ie.ProxyServer) { return $null }
    $server = [string]$ie.ProxyServer
    if ($server -match '=') {
        # per-protocol form: "http=host:port;https=host:port;..."
        $map = @{}
        foreach ($kv in ($server -split ';')) {
            $p = $kv -split '=', 2
            if ($p.Count -eq 2) { $map[$p[0].Trim().ToLowerInvariant()] = $p[1].Trim() }
        }
        if ($map.ContainsKey('https')) { $server = $map['https'] }
        elseif ($map.ContainsKey('http')) { $server = $map['http'] }
        else { return $null }
    }
    if ($server -match '^[a-zA-Z][a-zA-Z0-9+.-]*://') { return $server }
    return ('http://' + $server)
}

function Save-Download {
    param($Url, $Dest, [long]$Size, $Hash, $ProxyUrl, [switch]$NoProxy)
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $Dest))
    $have = 0
    if (Test-Path -LiteralPath $Dest) {
        $have = (Get-Item -LiteralPath $Dest).Length
        if (($Size -or $Hash) -and (!$Size -or $have -eq $Size) -and
            (!$Hash -or (Get-FileHash -LiteralPath $Dest -Algorithm SHA256).Hash -eq $Hash)) {
            Write-Log "Using cached $Dest"
            return
        }
    }
    Write-Log "Downloading $(Split-Path -Leaf $Dest)"
    if (Get-Command curl.exe -ErrorAction SilentlyContinue) {
        $options = @('-fsSL','--retry','5','--retry-delay','3','--max-time','900')
        if ($ProxyUrl) { $options += @('--proxy', $ProxyUrl) }
        if ($NoProxy) { $options += @('--noproxy','*') }
        if ($have -gt 0 -and $have -lt $Size) { $options += @('-C','-') }
        $r = Invoke-Native curl.exe ($options + @('-o', $Dest, $Url))
        if ($r.Code) { throw "curl ($($r.Code)): $($r.Output)" }
    } else {
        $options = @{}
        if ($ProxyUrl) { $options.Proxy = $ProxyUrl }
        if ($NoProxy) { $options.NoProxy = $true }
        Invoke-WebRequest -Uri $Url -OutFile $Dest @options
    }
    $length = (Get-Item -LiteralPath $Dest).Length
    if (!$length -or ($Size -and $length -ne $Size)) { throw "Incomplete download: $Dest" }
    if ($Hash -and (Get-FileHash -LiteralPath $Dest -Algorithm SHA256).Hash -ne $Hash) {
        throw "SHA256 mismatch: $Dest"
    }
}

function Install-Release {
    param($Repo, $Version, $AssetTemplate, $KnownHashes, $Arch, $InstallDir, $DownloadDir,
          $Proxy, $NoProxy, $KeepZip, [string[]]$Executables, $VersionFlag)
    $name = $Executables[0] -replace '\.exe$', ''
    if ($Version -notmatch '^(latest|v?\d+(\.\d+)*[-+a-zA-Z0-9.]*)$') { throw "Invalid version: $Version" }
    if ($script:Preview) { Write-Log "[dry-run] $Repo $Version ($Arch) -> $InstallDir"; return }
    $target = $Version -replace '^v',''
    $proxyUrl = Resolve-Proxy $Proxy $NoProxy
    $options = @{ TimeoutSec = 60; ErrorAction = 'Stop' }
    if ($proxyUrl) { $options.Proxy = $proxyUrl }
    if ($NoProxy) { $options.NoProxy = $true }
    $endpoint = if ($target -eq 'latest') { 'latest' } else { "tags/v$target" }
    $release = $null
    try {
        $release = Invoke-RestMethod "https://api.github.com/repos/$Repo/releases/$endpoint" @options
    } catch {
        if ($target -eq 'latest') { throw }
        Write-Log "GitHub API unavailable, using direct URL for v$target"
    }
    if ($release) { $target = $release.tag_name -replace '^v','' }
    if ($target -notmatch '^\d[0-9a-z.+-]*$') { throw "Invalid GitHub release: $target" }
    $missing = $Executables | Where-Object { !(Test-Path -LiteralPath (Join-Path $InstallDir $_)) }
    if (!$missing) {
        $result = Invoke-Native (Join-Path $InstallDir $Executables[0]) @($VersionFlag)
        if (!$result.Code -and ($result.Output -match "^$name\s+v?$([regex]::Escape($target))(\s|$)")) {
            Write-Log "$name $target already installed"
            return
        }
    }
    if ($name -eq 'psmux') {
        $running = Get-Process psmux,pmux,tmux -ErrorAction SilentlyContinue |
            Where-Object { $_.Path -and (Split-Path $_.Path) -eq $InstallDir.TrimEnd('\') }
        if ($running) { throw "Close psmux processes in $InstallDir before updating." }
    }
    $file = $AssetTemplate -f $target
    $asset = $release.assets | Where-Object name -eq $file | Select-Object -First 1
    if ($release -and !$asset) { throw "Release v$target has no $file" }
    $url = "https://github.com/$Repo/releases/download/v$target/$file"
    if ($asset) { $url = $asset.browser_download_url }
    $hash = $KnownHashes["$target|$Arch"]
    if (!$hash -and $asset.digest -match '^sha256:([a-f0-9]{64})$') { $hash = $Matches[1] }
    $zip = Join-Path $DownloadDir $file
    Save-Download -Url $url -Dest $zip -Size $asset.size -Hash $hash -ProxyUrl $proxyUrl -NoProxy:$NoProxy
    $stage = Join-Path $DownloadDir ([guid]::NewGuid().ToString('N'))
    try {
        Expand-Archive -LiteralPath $zip -DestinationPath $stage
        foreach ($exe in $Executables) {
            if (!(Test-Path -LiteralPath (Join-Path $stage $exe) -PathType Leaf)) { throw "Missing $exe in $file" }
        }
        [void][IO.Directory]::CreateDirectory($InstallDir)
        foreach ($item in ($Executables + @('README.md','LICENSE','CHANGELOG.md'))) {
            $src = Join-Path $stage $item
            if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination $InstallDir -Force }
        }
    } finally {
        Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
    }
    if (!$KeepZip) { Remove-Item -LiteralPath $zip -Force }
    Write-Log "Installed $name $target -> $InstallDir"
}
