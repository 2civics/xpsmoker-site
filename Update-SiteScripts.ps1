<#
.SYNOPSIS
    Updates HTML files in a static site folder to use external /theme.js and /app.js
    instead of inline <script> blocks so strict Content-Security-Policy (no 'unsafe-inline') works.

.DESCRIPTION
    Scans *.html files recursively under -SitePath (default: .\site), preserves UTF-8 (no BOM)
    and each file's existing LF/CRLF line endings, skips <script src="..."> and JSON-LD blocks,
    and performs safe replacements:
      - Catalog + theme inline script (index.html) -> <script src="/app.js"></script> + <script src="/theme.js"></script> in <head>
      - Theme-only inline scripts (article/subpages) -> removed + <script src="/theme.js"></script> in <head>
      - Any other inline executable <script> -> kept untouched and reported with line number + LF SHA-256 CSP hash

    Also scans post-edit HTML for inline on*= event handlers and javascript: URLs.

.EXAMPLE
    .\Update-SiteScripts.ps1 -WhatIf

.EXAMPLE
    .\Update-SiteScripts.ps1 -SitePath .\site
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$SitePath = '.\site',
    [string]$ThemeScriptSrc = '/theme.js',
    [string]$AppScriptSrc = '/app.js',
    [string]$BackupDir = '',
    [switch]$NoBackup
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $SitePath -PathType Container)) {
    throw "Site directory not found: $SitePath"
}

$resolvedSitePath = (Resolve-Path -LiteralPath $SitePath).Path
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$quoteTrimChars = [char[]]@([char]39, [char]34)

# Check whether target external JS files exist yet (warn only; allow running -WhatIf first)
$themeRel = $ThemeScriptSrc.TrimStart('/', '\').Replace('/', [System.IO.Path]::DirectorySeparatorChar)
$appRel   = $AppScriptSrc.TrimStart('/', '\').Replace('/', [System.IO.Path]::DirectorySeparatorChar)
$themeDiskPath = Join-Path -Path $resolvedSitePath -ChildPath $themeRel
$appDiskPath   = Join-Path -Path $resolvedSitePath -ChildPath $appRel

if (-not (Test-Path -LiteralPath $themeDiskPath -PathType Leaf)) {
    Write-Warning "External script not found yet: $themeDiskPath (copy theme.js there before deploying)."
}
if (-not (Test-Path -LiteralPath $appDiskPath -PathType Leaf)) {
    Write-Warning "External script not found yet: $appDiskPath (copy app.js there before deploying)."
}

# Precompile reusable patterns
$tokenRegex = [regex]::new(
    '<!--[\s\S]*?-->|<script\b(?<attrs>(?:[^>"'']|"[^"]*"|''[^'']*'')*)>(?<body>[\s\S]*?)</script>',
    [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
)
$srcAttrRegex  = [regex]::new('(?:^|\s)src\s*=', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
$typeAttrRegex = [regex]::new('(?:^|\s)type\s*=\s*(?:"([^"]*)"|''([^'']*)''|([^\s>]+))', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)

$escapedTheme = [regex]::Escape($ThemeScriptSrc)
$escapedApp   = [regex]::Escape($AppScriptSrc)
$hasThemeTagRegex = [regex]::new(
    "<script\b[^>]*\bsrc\s*=\s*(?:""$escapedTheme(?:\?[^""]*)?""|'$escapedTheme(?:\?[^']*)?'|$escapedTheme(?:\?[^\s>]*)?)",
    [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
)
$hasAppTagRegex = [regex]::new(
    "<script\b[^>]*\bsrc\s*=\s*(?:""$escapedApp(?:\?[^""]*)?""|'$escapedApp(?:\?[^']*)?'|$escapedApp(?:\?[^\s>]*)?)",
    [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
)
$headCloseRegex = [regex]::new('(?<indent>[ \t]*)</head>', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
$themeToggleIdRegex = [regex]::new('\bid\s*=\s*(?:"theme-toggle"|''theme-toggle''|theme-toggle\b)', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)

$catalogMarkers = @('hydrateSsr', 'loadApps', 'renderCard', 'lbState', 'archive-grid', 'revealArchiveHashTarget')
$nonThemeRegex = [regex]::new(
    '\b(fetch|XMLHttpRequest|lightbox|lbState|lb-img|search-input|searchInput|sort-select|sortSelect|archive-grid|archiveFilter|hydrateSsr|loadApps|renderCard|clipboard|copyText|execCommand|createElement|querySelectorAll|modal|dialog|scrollIntoView|replaceState|beacon|IntersectionObserver|MutationObserver|FormData|URLSearchParams)\b',
    [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
)
$domLookupRegex = [regex]::new('\b(?:getElementById|querySelector)\s*\(\s*([^)]*?)\s*\)', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
$listenerRegex  = [regex]::new('\baddEventListener\s*\(\s*[''"]([^''"]+)[''"]', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)

# Strip comments, scripts, and styles before scanning for inline event handlers / javascript: URLs
$stripNonMarkupRegex = [regex]::new('<!--[\s\S]*?-->|<script\b[\s\S]*?</script>|<style\b[\s\S]*?</style>', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
$inlineHandlerRegex  = [regex]::new('<[a-z][a-z0-9-]*\b(?:[^>"'']|"[^"]*"|''[^'']*'')*?\s(?<attr>on[a-z]+)\s*=', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
$jsUrlRegex          = [regex]::new('<[a-z][a-z0-9-]*\b(?:[^>"'']|"[^"]*"|''[^'']*'')*?\s(?<attr>href|src|action)\s*=\s*(?:"\s*javascript:|''\s*javascript:|\s*javascript:)', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)

function Get-LineNumber {
    param([string]$Text, [int]$Index)
    if ($Index -le 0) { return 1 }
    $count = 1
    for ($i = 0; $i -lt $Index -and $i -lt $Text.Length; $i++) {
        if ($Text[$i] -eq [char]10) { $count++ }
    }
    return $count
}

function Get-CspSha256Hash {
    param([string]$ScriptBody)
    # Browsers normalize CRLF/CR to LF before hashing inline scripts
    $normalized = $ScriptBody.Replace("`r`n", "`n").Replace("`r", "`n")
    $bytes = $utf8NoBom.GetBytes($normalized)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $digest = $sha.ComputeHash($bytes)
        return "'sha256-" + [Convert]::ToBase64String($digest) + "'"
    } finally {
        $sha.Dispose()
    }
}

function Get-InlineScriptKind {
    param([string]$Body)

    $hasThemeSignal = ($Body -match '(?i)xpsmoker-theme|theme-toggle|data-theme')

    if ($Body -match '(?i)xpsmoker-theme') {
        $hits = 0
        foreach ($marker in $catalogMarkers) {
            if ($Body.IndexOf($marker, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                $hits++
            }
        }
        if ($hits -ge 2) {
            return 'CatalogAndTheme'
        }
    }

    if ($hasThemeSignal -and -not $nonThemeRegex.IsMatch($Body)) {
        $safeLookups = $true
        foreach ($lm in $domLookupRegex.Matches($Body)) {
            $arg = $lm.Groups[1].Value.Trim().Trim($quoteTrimChars)
            if ($arg -ne 'theme-toggle' -and $arg -ne '#theme-toggle') {
                $safeLookups = $false
                break
            }
        }

        $safeEvents = $true
        foreach ($em in $listenerRegex.Matches($Body)) {
            $evt = $em.Groups[1].Value.ToLowerInvariant()
            if ($evt -notin @('click', 'change', 'domcontentloaded')) {
                $safeEvents = $false
                break
            }
        }

        if ($safeLookups -and $safeEvents) {
            return 'ThemeOnly'
        }
    }

    return 'Manual'
}

function Get-RelativeSitePath {
    param([string]$FullPath)
    return $FullPath.Substring($resolvedSitePath.Length).TrimStart('\', '/')
}

$htmlFiles = @(Get-ChildItem -LiteralPath $resolvedSitePath -Filter '*.html' -Recurse -File | Sort-Object -Property FullName)
if ($htmlFiles.Count -eq 0) {
    Write-Host "No .html files found under $resolvedSitePath"
    return
}

$updatedFiles    = New-Object System.Collections.Generic.List[string]
$unchangedFiles  = New-Object System.Collections.Generic.List[string]
$manualScripts   = New-Object System.Collections.Generic.List[psobject]
$inlineHandlers  = New-Object System.Collections.Generic.List[psobject]
$javascriptUrls  = New-Object System.Collections.Generic.List[psobject]

$backupCreated = $false
$effectiveBackupDir = if ($BackupDir) {
    $BackupDir
} else {
    $parent = Split-Path -Parent $resolvedSitePath
    if (-not $parent) { $parent = '.' }
    Join-Path -Path $parent -ChildPath ("site-backup-csp-{0}" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
}

foreach ($file in $htmlFiles) {
    $relPath = Get-RelativeSitePath -FullPath $file.FullName
    $original = [System.IO.File]::ReadAllText($file.FullName, [System.Text.Encoding]::UTF8)
    $eol = if ($original.Contains("`r`n")) { "`r`n" } else { "`n" }

    $alreadyHasAppTag = $hasAppTagRegex.IsMatch($original)
    $insertedAppTag = $false
    $needsThemeTag = $false
    $hasManualThemeScript = $false
    $actions = New-Object System.Collections.Generic.List[string]

    $sb = New-Object System.Text.StringBuilder ($original.Length + 256)
    $cursor = 0

    foreach ($m in $tokenRegex.Matches($original)) {
        if ($m.Value.StartsWith('<!--')) {
            continue
        }

        $attrs = $m.Groups['attrs'].Value
        if ($srcAttrRegex.IsMatch($attrs)) {
            continue
        }

        $typeMatch = $typeAttrRegex.Match($attrs)
        if ($typeMatch.Success) {
            $scriptType = ($typeMatch.Groups[1].Value + $typeMatch.Groups[2].Value + $typeMatch.Groups[3].Value).Trim().ToLowerInvariant()
            if ($scriptType -in @('application/ld+json', 'application/json', 'importmap', 'speculationrules')) {
                continue
            }
        }

        $body = $m.Groups['body'].Value
        $kind = Get-InlineScriptKind -Body $body
        $startIdx = $m.Index
        $endIdx = $m.Index + $m.Length

        if ($kind -eq 'CatalogAndTheme') {
            [void]$sb.Append($original, $cursor, $startIdx - $cursor)
            if (-not $alreadyHasAppTag -and -not $insertedAppTag) {
                [void]$sb.Append("<script src=""$AppScriptSrc""></script>")
                $insertedAppTag = $true
                $actions.Add("replaced catalog script with $AppScriptSrc")
            } else {
                $actions.Add("removed duplicate inline catalog script")
            }
            $needsThemeTag = $true
            $cursor = $endIdx
        } elseif ($kind -eq 'ThemeOnly') {
            # Consume leading spaces/tabs on the same line and one trailing newline so no stray blank line remains
            $trimStart = $startIdx
            while ($trimStart -gt $cursor -and ($original[$trimStart - 1] -eq [char]32 -or $original[$trimStart - 1] -eq [char]9)) {
                $trimStart--
            }
            $onlyLeadingBeforeScript = ($trimStart -eq 0 -or $original[$trimStart - 1] -eq [char]10 -or $original[$trimStart - 1] -eq [char]13)

            $trimEnd = $endIdx
            if ($onlyLeadingBeforeScript) {
                if ($trimEnd -lt $original.Length -and $original[$trimEnd] -eq [char]13 -and ($trimEnd + 1) -lt $original.Length -and $original[$trimEnd + 1] -eq [char]10) {
                    $trimEnd += 2
                } elseif ($trimEnd -lt $original.Length -and $original[$trimEnd] -eq [char]10) {
                    $trimEnd += 1
                }
                [void]$sb.Append($original, $cursor, $trimStart - $cursor)
            } else {
                [void]$sb.Append($original, $cursor, $startIdx - $cursor)
            }
            $needsThemeTag = $true
            $actions.Add("removed inline theme script")
            $cursor = $trimEnd
        } else {
            if ($body -match '(?i)theme-toggle') {
                $hasManualThemeScript = $true
            }
        }
    }

    [void]$sb.Append($original, $cursor, $original.Length - $cursor)
    $updated = $sb.ToString()

    # Insert <script src="/theme.js"></script> right before </head> when needed
    $shouldEnsureTheme = ($needsThemeTag -or $themeToggleIdRegex.IsMatch($updated))
    if ($shouldEnsureTheme -and -not $hasManualThemeScript -and -not $hasThemeTagRegex.IsMatch($updated)) {
        $headMatch = $headCloseRegex.Match($updated)
        if ($headMatch.Success) {
            $closeIndent = $headMatch.Groups['indent'].Value
            $themeTag = "$closeIndent  <script src=""$ThemeScriptSrc""></script>$eol"
            $updated = $updated.Substring(0, $headMatch.Index) + $themeTag + $updated.Substring($headMatch.Index)
            $actions.Add("added $ThemeScriptSrc to <head>")
        } else {
            Write-Warning "$relPath needs $ThemeScriptSrc but has no </head> tag."
        }
    }

    # Save modified file (with backup outside site/)
    if ($updated -cne $original) {
        $actionSummary = $actions -join '; '
        if ($PSCmdlet.ShouldProcess($file.FullName, $actionSummary)) {
            if (-not $NoBackup) {
                if (-not $backupCreated) {
                    New-Item -ItemType Directory -Path $effectiveBackupDir -Force | Out-Null
                    $backupCreated = $true
                }
                $backupPath = Join-Path -Path $effectiveBackupDir -ChildPath $relPath
                $backupParent = Split-Path -Parent $backupPath
                if (-not (Test-Path -LiteralPath $backupParent)) {
                    New-Item -ItemType Directory -Path $backupParent -Force | Out-Null
                }
                Copy-Item -LiteralPath $file.FullName -Destination $backupPath -Force
            }
            [System.IO.File]::WriteAllText($file.FullName, $updated, $utf8NoBom)
            Write-Host "[UPDATED] $relPath -> $actionSummary" -ForegroundColor Green
        } else {
            Write-Host "[WHATIF]  $relPath -> $actionSummary" -ForegroundColor Cyan
        }
        $updatedFiles.Add($relPath)
    } else {
        $unchangedFiles.Add($relPath)
    }

    # Audit the resulting HTML for any remaining CSP blockers
    foreach ($m in $tokenRegex.Matches($updated)) {
        if ($m.Value.StartsWith('<!--')) { continue }
        $attrs = $m.Groups['attrs'].Value
        if ($srcAttrRegex.IsMatch($attrs)) { continue }
        $typeMatch = $typeAttrRegex.Match($attrs)
        if ($typeMatch.Success) {
            $scriptType = ($typeMatch.Groups[1].Value + $typeMatch.Groups[2].Value + $typeMatch.Groups[3].Value).Trim().ToLowerInvariant()
            if ($scriptType -in @('application/ld+json', 'application/json', 'importmap', 'speculationrules')) {
                continue
            }
        }
        $body = $m.Groups['body'].Value
        $firstLine = ($body -split "\r?\n" | Where-Object { $_.Trim() -ne '' } | Select-Object -First 1)
        if (-not $firstLine) { $firstLine = '(empty)' }
        $firstLine = $firstLine.Trim()
        if ($firstLine.Length -gt 80) { $firstLine = $firstLine.Substring(0, 77) + '...' }

        $manualScripts.Add([pscustomobject]@{
            File      = $relPath
            Line      = (Get-LineNumber -Text $updated -Index $m.Index)
            Chars     = $body.Length
            HasTheme  = ($body -match '(?i)xpsmoker-theme|theme-toggle|data-theme')
            Sha256    = (Get-CspSha256Hash -ScriptBody $body)
            Preview   = $firstLine
        })
    }

    $markupOnly = $stripNonMarkupRegex.Replace($updated, '')
    foreach ($hm in $inlineHandlerRegex.Matches($markupOnly)) {
        $inlineHandlers.Add([pscustomobject]@{
            File = $relPath
            Attr = $hm.Groups['attr'].Value
        })
    }
    foreach ($jm in $jsUrlRegex.Matches($markupOnly)) {
        $javascriptUrls.Add([pscustomobject]@{
            File = $relPath
            Attr = $jm.Groups['attr'].Value
        })
    }
}

Write-Host ""
Write-Host "=== Summary ===" -ForegroundColor Cyan
Write-Host ("HTML files scanned : {0}" -f $htmlFiles.Count)
Write-Host ("Updated            : {0}" -f $updatedFiles.Count)
Write-Host ("Unchanged          : {0}" -f $unchangedFiles.Count)
if ($backupCreated) {
    Write-Host ("Backups saved to   : {0}" -f $effectiveBackupDir)
}

if ($manualScripts.Count -gt 0) {
    Write-Host ""
    Write-Warning ("{0} inline <script> block(s) were left untouched for manual review:" -f $manualScripts.Count)
    $manualScripts | Format-Table -AutoSize File, Line, Chars, HasTheme, Sha256, Preview | Out-String | Write-Host
} else {
    Write-Host "Remaining inline scripts : 0" -ForegroundColor Green
}

if ($inlineHandlers.Count -gt 0) {
    Write-Host ""
    Write-Warning ("Inline event handler attribute(s) found ({0}):" -f $inlineHandlers.Count)
    $inlineHandlers | Format-Table -AutoSize | Out-String | Write-Host
} else {
    Write-Host "Inline event handlers    : 0" -ForegroundColor Green
}

if ($javascriptUrls.Count -gt 0) {
    Write-Host ""
    Write-Warning ("javascript: URL(s) found ({0}):" -f $javascriptUrls.Count)
    $javascriptUrls | Format-Table -AutoSize | Out-String | Write-Host
}

$headersPath = Join-Path -Path $resolvedSitePath -ChildPath '_headers'
if (Test-Path -LiteralPath $headersPath -PathType Leaf) {
    $headersText = [System.IO.File]::ReadAllText($headersPath, [System.Text.Encoding]::UTF8)
    if ($headersText -match "'sha256-") {
        Write-Host ""
        if ($manualScripts.Count -eq 0 -and $inlineHandlers.Count -eq 0) {
            Write-Host "[NOTE] $headersPath still contains a 'sha256-...' hash. Once deployed, you can remove it from script-src (keep https://static.cloudflareinsights.com and connect-src https://cloudflareinsights.com)." -ForegroundColor Yellow
        } else {
            Write-Host "[NOTE] $headersPath contains a 'sha256-...' hash. Keep or update hashes for the remaining inline script(s) listed above before removing it." -ForegroundColor Yellow
        }
    }
}
