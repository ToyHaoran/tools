<#
.SYNOPSIS
    Generate the cached "conda fast-start" files so opening pwsh 7 no longer spawns conda.exe.

.DESCRIPTION
    With a plain `conda init pwsh` setup every pwsh start launches conda.exe (a Python
    process) twice: once for "shell.powershell hook" (profile.ps1) and once for
    "conda activate <Env>" (Microsoft.PowerShell_profile.ps1). On Windows that is ~0.8 s
    each, i.e. ~2 s before the prompt appears.

    This script runs those two slow commands ONCE (in a throw-away child pwsh) and writes
    the result to  <CacheDir>\conda-activate-<Env>.ps1  (default:
    Documents\PowerShell\conda-fast-start\):
      - the static hook  : plain `& <base>\shell\condabin\conda-hook.ps1` (no process spawn)
      - the activation   : the PATH entries + CONDA_* variables `conda activate <Env>` yields
    Loading that cache costs ~0.25 s (mostly Import-Module Conda.psm1) instead of ~1.7 s.

    It also patches the PowerShell 7 profiles so they load the cache (idempotent):
      - Documents\PowerShell\profile.ps1
            "#region conda initialize ... #endregion"  ->  "# >>> conda fast-start >>>" block
      - Documents\PowerShell\Microsoft.PowerShell_profile.ps1
            "# >>> default conda env: <Env> >>> ... <<<"  ->  comment-only block
            (the env is already activated by the cache)

    Interactive `conda activate/install/...` keeps working: the real conda function/alias is
    still imported, only the startup path is cached.

    Re-run this script (or `install_auto.cmd conda-fast`) after: upgrading conda, creating /
    removing envs, moving -BaseDir, or after re-running install_miniconda.ps1 / `conda init
    pwsh` - those write the slow blocks back.

    The script lives in the repo (D:\home\tools\auto) so it is under git; the generated cache
    is a build artifact and stays in Documents\PowerShell\conda-fast-start\.

.PARAMETER BaseDir
    Miniconda install root (default: D:\home\miniconda3).

.PARAMETER EnvName
    The conda env to auto-activate and cache (default: tools).

.PARAMETER ProfileDir
    pwsh 7 profile folder to patch (default: <MyDocuments>\PowerShell).

.PARAMETER CacheDir
    Where conda-activate-<Env>.ps1 is written (default: <ProfileDir>\conda-fast-start -
    profile.ps1 looks for the cache next to itself, so keep the default unless you know why).

.PARAMETER DryRun
    Print what would be done, write nothing.

.EXAMPLE
    install_auto.cmd conda-fast

.EXAMPLE
    pwsh -ExecutionPolicy Bypass -File D:\home\tools\auto\install_conda_fast.ps1 -DryRun
#>

#Requires -Version 7.0

[CmdletBinding()]
param(
    [string]$BaseDir = 'D:\home\miniconda3',
    [string]$EnvName = 'tools',
    [string]$ProfileDir = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'PowerShell'),
    [string]$CacheDir = '',
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------- logging ---
$logDir = Join-Path $PSScriptRoot 'logs'
if (-not (Test-Path -LiteralPath $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
if ($DryRun) {
    $script:LogFile = Join-Path $logDir 'dryrun.log'
} else {
    $script:LogFile = Join-Path $logDir ('conda_fast_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.log')
}

function Write-Log {
    param([string]$Message)
    $line = ('[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss'), $Message)
    if (-not $DryRun) { Add-Content -LiteralPath $script:LogFile -Value $line -Encoding UTF8 }
    Write-Host $Message
}

function Write-LogDetail {
    param([string[]]$Lines)
    foreach ($l in $Lines) {
        $t = [string]$l
        if ($t.Trim() -ne '') {
            if (-not $DryRun) { Add-Content -LiteralPath $script:LogFile -Value ('    ' + $t) -Encoding UTF8 }
            Write-Host ('    ' + $t)
        }
    }
}

# Native commands (conda) write progress to stderr - never let that abort the script.
function Invoke-Native {
    param([string]$FilePath, [string[]]$Arguments)
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $out = & $FilePath @Arguments 2>&1
    $code = $LASTEXITCODE
    $ErrorActionPreference = $old
    return [pscustomobject]@{ Code = $code; Output = @($out | ForEach-Object { [string]$_ }) }
}

# Write lines as UTF-8 without BOM (pwsh 7 reads both, but the profiles stay BOM-less like
# `conda init` writes them).
function Save-Utf8Lines {
    param([string]$Path, [string[]]$Lines)
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllLines($Path, [string[]]$Lines, $utf8) | Out-Null
}

# ------------------------------------------------------------ preconditions ---
if (-not $CacheDir) { $CacheDir = Join-Path $ProfileDir 'conda-fast-start' }
$fastTag    = '# >>> conda fast-start >>>'
$fastEndTag = '# <<< conda fast-start <<<'
$hookFile   = Join-Path $BaseDir 'shell\condabin\conda-hook.ps1'
$envDir     = Join-Path $BaseDir ('envs\' + $EnvName)
$cacheFile  = Join-Path $CacheDir ('conda-activate-' + $EnvName + '.ps1')

if (-not (Test-Path -LiteralPath $hookFile)) { throw "conda hook not found: $hookFile (wrong -BaseDir?)" }
if (-not (Test-Path -LiteralPath $envDir))   { throw "conda env not found: $envDir (wrong -EnvName / -BaseDir?)" }
if (-not (Test-Path -LiteralPath $ProfileDir)) {
    throw "pwsh 7 profile folder not found: $ProfileDir (run install_miniconda.ps1 / `conda init pwsh` first)"
}
$pwshExe = (Get-Process -Id $PID).Path
Write-Log ("base    : " + $BaseDir)
Write-Log ("env     : " + $EnvName)
Write-Log ("profiles: " + $ProfileDir)
Write-Log ("cache   : " + $cacheFile)

# ------------------------------------------- 1) run the slow path once -------
# Done in a child pwsh so the caller's session PATH / CONDA_* are never touched.
$deltaFile = Join-Path $env:TEMP ('conda-fast-start-' + [guid]::NewGuid().ToString('N') + '.json')
$childScript = @"
`$ErrorActionPreference = 'Stop'
`$base = '$($BaseDir -replace "'", "''")'
`$envName = '$($EnvName -replace "'", "''")'
`$outFile = '$($deltaFile -replace "'", "''")'
`$clean = [Environment]::ExpandEnvironmentVariables(
    [Environment]::GetEnvironmentVariable('Path', 'Machine').TrimEnd(';') + ';' +
    [Environment]::GetEnvironmentVariable('Path', 'User').TrimEnd(';'))
`$env:Path = `$clean
foreach (`$n in 'CONDA_DEFAULT_ENV','CONDA_PREFIX','CONDA_PROMPT_MODIFIER','CONDA_SHLVL','CONDA_EXE','_CONDA_EXE','CONDA_PYTHON_EXE','_CONDA_ROOT') {
    Remove-Item -LiteralPath "env:`$n" -ErrorAction SilentlyContinue
}
& (Join-Path `$base 'shell\condabin\conda-hook.ps1')
conda activate `$envName | Out-Null
`$prefix = @()
`$baseNorm = `$base.TrimEnd('\').ToLowerInvariant()
foreach (`$p in (`$env:Path -split ';')) {
    if ([string]::IsNullOrWhiteSpace(`$p)) { continue }
    # conda activate prepends its env dirs; everything under the conda root that now sits at
    # the front of PATH is what the cache has to prepend too (order preserved)
    if (`$p.TrimEnd('\').ToLowerInvariant().StartsWith(`$baseNorm)) { `$prefix += `$p } else { break }
}
[pscustomobject]@{
    Prefix         = `$prefix
    DefaultEnv     = `$env:CONDA_DEFAULT_ENV
    CondaPrefix    = `$env:CONDA_PREFIX
    PromptModifier = `$env:CONDA_PROMPT_MODIFIER
    Shlvl          = `$env:CONDA_SHLVL
} | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath `$outFile -Encoding utf8
"@

Write-Log 'running conda hook + conda activate once (the only slow step) ...'
$r = Invoke-Native $pwshExe @('-NoLogo', '-NoProfile', '-NonInteractive', '-Command', $childScript)
if ($r.Code -ne 0 -or -not (Test-Path -LiteralPath $deltaFile)) {
    Write-LogDetail $r.Output
    throw ("failed to capture the conda activation state (exit $($r.Code))")
}
$delta = Get-Content -LiteralPath $deltaFile -Raw | ConvertFrom-Json
Remove-Item -LiteralPath $deltaFile -ErrorAction SilentlyContinue

$prefix = @($delta.Prefix | Where-Object { $_ })
Write-Log ("conda activate prepends {0} PATH entry/entries (cached in this order):" -f $prefix.Count)
Write-LogDetail $prefix
if ($delta.DefaultEnv -ne $EnvName) {
    throw ("unexpected activation state: CONDA_DEFAULT_ENV = '$($delta.DefaultEnv)' (expected '$EnvName')")
}

# ------------------------------------------------------- 2) write the cache ---
$cache = @(
    '# >>> conda fast-start cache >>>'
    ('# Auto-generated by install_conda_fast.ps1 on ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' - do not edit')
    '# Regenerate: install_auto.cmd conda-fast   (or: pwsh -File "' + $PSCommandPath + '")'
    '#'
    ('# Replaces 2x conda.exe spawn (~0.8 s each) at pwsh start: static hook + cached "conda activate ' + $EnvName + '".')
    ('& "' + $hookFile + '"')
    ('$Env:CONDA_DEFAULT_ENV     = "' + $delta.DefaultEnv + '"')
    ('$Env:CONDA_PREFIX          = "' + $delta.CondaPrefix + '"')
    ('$Env:CONDA_PROMPT_MODIFIER = "' + $delta.PromptModifier + '"')
    ('$Env:CONDA_SHLVL           = "' + $delta.Shlvl + '"')
    '$__condaPrefix = @('
)
$cache += @($prefix | ForEach-Object { '    "' + $_ + '"' })
$cache += @(
    ')'
    '# conda entries first, the rest of the current session PATH after them, de-duplicated'
    '$__seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)'
    '$__path = [System.Collections.Generic.List[string]]::new()'
    'foreach ($__p in @($__condaPrefix) + ($Env:Path -split ";")) {'
    '    if ([string]::IsNullOrWhiteSpace($__p)) { continue }'
    '    if ($__seen.Add($__p.TrimEnd("\"))) { $__path.Add($__p) }'
    '}'
    '$Env:Path = $__path -join ";"'
    'Remove-Variable __condaPrefix, __seen, __path'
    '# <<< conda fast-start cache <<<'
)

if ($DryRun) {
    Write-Log ('[dry-run] would write ' + $cacheFile)
} else {
    if (-not (Test-Path -LiteralPath $CacheDir)) { New-Item -ItemType Directory -Path $CacheDir -Force | Out-Null }
    Save-Utf8Lines -Path $cacheFile -Lines $cache
    Write-Log ('cache written: ' + $cacheFile)
}

# ------------------------------------------- 3) patch profile.ps1 (hook) -----
# Conda owns "#region conda initialize ... #endregion"; our block replaces it. Both are
# stripped first so re-running never stacks copies.
$hookProfile = Join-Path $ProfileDir 'profile.ps1'
$cacheLeaf = Split-Path -Leaf $cacheFile
$cacheSubDir = Split-Path -Leaf $CacheDir
$fastBlock = @(
    $fastTag
    ('# Auto-generated by install_conda_fast.ps1 on ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' - do not edit here')
    '# Re-run after conda upgrade / new env / install_miniconda.ps1 / conda init:'
    '#   install_auto.cmd conda-fast      (D:\home\tools\auto\install_conda_fast.ps1)'
    '# Replaces conda''s "#region conda initialize" block: that one spawns conda.exe (a Python'
    '# process) at every start (~0.8 s). The cache only imports Conda.psm1 + sets variables (~0.25 s).'
    ('$__condaCache = Join-Path $PSScriptRoot ''' + $cacheSubDir + '\' + $cacheLeaf + '''')
    'if (Test-Path -LiteralPath $__condaCache) {'
    '    . $__condaCache'
    ('} elseif (Test-Path -LiteralPath ''' + $hookFile + ''') {')
    '    # fallback (cache missing): conda''s own static hook, then the normal slow activation'
    ('    & ''' + $hookFile + '''')
    ('    try { conda activate ' + $EnvName + ' } catch { }')
    '}'
    'Remove-Variable __condaCache -ErrorAction SilentlyContinue'
    $fastEndTag
)

$lines = @()
if (Test-Path -LiteralPath $hookProfile) { $lines = @(Get-Content -LiteralPath $hookProfile -Encoding utf8) }
$kept = New-Object System.Collections.Generic.List[string]
$skipRegion = $false
$skipBlock = $false
foreach ($l in $lines) {
    $t = [string]$l
    if ($t -match '^\s*#region\s+conda\s+initialize') { $skipRegion = $true; continue }
    if ($t -match '^\s*#endregion\s*$' -and $skipRegion) { $skipRegion = $false; continue }
    if ($t -like ($fastTag + '*')) { $skipBlock = $true; continue }
    if ($t -like ($fastEndTag + '*')) { $skipBlock = $false; continue }
    if ($skipRegion -or $skipBlock) { continue }
    $kept.Add($t)
}
while ($kept.Count -gt 0 -and $kept[$kept.Count - 1].Trim() -eq '') { $kept.RemoveAt($kept.Count - 1) }
if ($kept.Count -gt 0) { $kept.Add('') }
foreach ($b in $fastBlock) { $kept.Add($b) }

if ($DryRun) {
    Write-Log ('[dry-run] would patch ' + $hookProfile)
} else {
    Save-Utf8Lines -Path $hookProfile -Lines $kept
    Write-Log ('profile patched: ' + $hookProfile)
}

# ------------------------------- 4) patch Microsoft.PowerShell_profile.ps1 ----
# install_miniconda.ps1 wrote  "try { conda activate <Env> } catch { }"  inside the
# "# >>> default conda env: <Env> >>>" markers. The cache already activates the env, so the
# block becomes a comment - otherwise that single line costs another ~0.8 s per start.
$hostProfile = Join-Path $ProfileDir 'Microsoft.PowerShell_profile.ps1'
if (Test-Path -LiteralPath $hostProfile) {
    $lines = @(Get-Content -LiteralPath $hostProfile -Encoding utf8)
    $out = New-Object System.Collections.Generic.List[string]
    $inBlock = $false
    $blockEnv = ''
    $touched = $false
    foreach ($l in $lines) {
        $t = [string]$l
        if ($t -like '# >>> default conda env:*') {
            $inBlock = $true
            $touched = $true
            $blockEnv = ($t -replace '^#\s*>>>\s*default conda env:\s*', '' -replace '\s*>>>\s*$', '')
            $out.Add($t)
            $out.Add(('# Auto-activate conda env "' + $blockEnv + '" - done by ..\' + $cacheSubDir + '\conda-activate-' + $blockEnv + '.ps1'))
            $out.Add('# (dot-sourced from profile.ps1; re-run "install_auto.cmd conda-fast" after install_miniconda.ps1 / conda init)')
            continue
        }
        if ($inBlock -and $t -like '# <<< default conda env:*') {
            $inBlock = $false
            $out.Add($t)
            continue
        }
        if (-not $inBlock) { $out.Add($t) }
    }
    if ($touched) {
        if ($DryRun) {
            Write-Log ('[dry-run] would neutralize the auto-activate block in ' + $hostProfile)
        } else {
            Save-Utf8Lines -Path $hostProfile -Lines $out
            Write-Log ('host profile patched: ' + $hostProfile)
        }
    } else {
        Write-Log ('no "# >>> default conda env:" block in ' + $hostProfile + ' - nothing to do')
    }
}

# ---------------------------------------------------------- 5) verification ---
if (-not $DryRun) {
    $check = @"
`$ErrorActionPreference = 'Stop'
. '$($cacheFile -replace "'", "''")'
'CONDA_PREFIX          = ' + `$env:CONDA_PREFIX
'CONDA_DEFAULT_ENV     = ' + `$env:CONDA_DEFAULT_ENV
'CONDA_SHLVL           = ' + `$env:CONDA_SHLVL
'CONDA_PROMPT_MODIFIER = ' + `$env:CONDA_PROMPT_MODIFIER
'python                = ' + (Get-Command python -ErrorAction SilentlyContinue).Source
'conda                 = ' + (Get-Command conda -ErrorAction SilentlyContinue).CommandType + ' -> ' + (Get-Command conda -ErrorAction SilentlyContinue).Definition
'prompt shows env      = ' + [bool](((& { prompt } 6>&1) | Out-String) -match [regex]::Escape(`$env:CONDA_PROMPT_MODIFIER.Trim()))
"@
    $v = Invoke-Native $pwshExe @('-NoLogo', '-NoProfile', '-NonInteractive', '-Command', $check)
    Write-Log 'verification (fresh pwsh, cache dot-sourced):'
    Write-LogDetail $v.Output
    $joined = $v.Output -join "`n"
    if ($joined -notmatch ('CONDA_PREFIX\s*=\s*' + [regex]::Escape($envDir))) {
        throw 'verification failed: CONDA_PREFIX does not point at the env'
    }
    if ($joined -notmatch 'prompt shows env\s*=\s*True') {
        throw 'verification failed: the prompt does not show the conda env'
    }
}

Write-Log 'done.'


