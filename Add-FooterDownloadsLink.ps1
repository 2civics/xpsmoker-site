#Requires -Version 5.1
<#
.SYNOPSIS
    Adds the missing "Downloads" link (href="/") to page footers (and checks headers)
    across xpsmoker.com to match site/scripts/index.html.

.DESCRIPTION
    Updates only HTML files under site/ that contain a <footer> element.
    Leaves site.css, JavaScript, sync-and-deploy.yml, and verification HTML files untouched.
    Supports -WhatIf / -Confirm and backs up modified files to %TEMP%.

.PARAMETER RepoRoot
    Path to the xpsmoker-site repository root.
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
param(
    [Parameter()]
    [string]$RepoRoot = 'C:\Users\danny\Documents\GitHub\xpsmoker-site'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$BackupRoot = Join-Path $env:TEMP ('xpsmoker-footer-dl-backup-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
$BackupCreated = $false

function Read-Utf8([string]$Path) {
    return [System.IO.File]::ReadAllText($Path, $Utf8NoBom)
}

function Backup-Once([string]$FullPath, [string]$RootPath) {
    if (-not (Test-Path -LiteralPath $FullPath)) { return }
    if (-not $script:BackupCreated) {
        New-Item -ItemType Directory -Path $BackupRoot -Force | Out-Null
        $script:BackupCreated = $true
    }
    $rootLen = $RootPath.TrimEnd('\', '/').Length
    $rel = $FullPath.Substring($rootLen).TrimStart('\', '/')
    $dest = Join-Path $BackupRoot $rel
    $destDir = Split-Path -Parent $dest
    if ($destDir -and -not (Test-Path -LiteralPath $destDir)) {
        New-Item -ItemType Directory -Path $destDir -Force | Out-Null
    }
    Copy-Item -LiteralPath $FullPath -Destination $dest -Force
}

function Detect-Newline([string]$Text) {
    if ($Text.Contains("`r`n")) { return "`r`n" }
    return "`n"
}

$RepoRoot = (Resolve-Path -LiteralPath $RepoRoot).Path
$SiteDir = Join-Path $RepoRoot 'site'
if (-not (Test-Path -LiteralPath $SiteDir)) {
    throw "Missing 'site' folder under '$RepoRoot'."
}

$HomePageFull = Join-Path $SiteDir 'index.html'
$HtmlFiles = Get-ChildItem -Path $SiteDir -Filter '*.html' -Recurse -File | Sort-Object FullName

$UpdatedCount = 0
$SkippedCount = 0
$Unmatched = New-Object System.Collections.Generic.List[string]

foreach ($file in $HtmlFiles) {
    $orig = Read-Utf8 $file.FullName
    if ($orig -notmatch '<footer\b') { continue }

    $rel = $file.FullName.Substring($RepoRoot.TrimEnd('\', '/').Length).TrimStart('\', '/') -replace '\\', '/'
    $isHome = ($file.FullName -ieq $HomePageFull)
    $fnl = Detect-Newline $orig
    $mod = $orig

    # 1. Footer: insert Downloads link right before Scripts (matching site/scripts/index.html)
    $dlFooterLink = if ($isHome) {
        '<a href="/" aria-current="page">Downloads</a>'
    } else {
        '<a href="/">Downloads</a>'
    }

    $mod = [regex]::Replace(
        $mod,
        '(?s)(<footer\b.*?)(</footer>)',
        [System.Text.RegularExpressions.MatchEvaluator]{
            param($m)
            $foot = $m.Groups[1].Value
            if ($foot -match '<a[^>]+href="/"[^>]*>\s*Downloads\s*</a>') {
                return $m.Value
            }
            $rxTarget = [regex]::new('(?<sep>&middot;|\u00b7)[ \t]*(?<lnk><a href="/scripts/"[^>]*>Scripts</a>)')
            if ($rxTarget.IsMatch($foot)) {
                $foot = $rxTarget.Replace(
                    $foot,
                    [System.Text.RegularExpressions.MatchEvaluator]{
                        param($t)
                        $sep = $t.Groups['sep'].Value
                        $lnk = $t.Groups['lnk'].Value
                        return "${sep} ${dlFooterLink} ${sep} ${lnk}"
                    },
                    1
                )
            } else {
                $rxArt = [regex]::new('(?<sep>&middot;|\u00b7)[ \t]*(?<lnk><a href="/articles/"[^>]*>Articles</a>)')
                if ($rxArt.IsMatch($foot)) {
                    $foot = $rxArt.Replace(
                        $foot,
                        [System.Text.RegularExpressions.MatchEvaluator]{
                            param($t)
                            $sep = $t.Groups['sep'].Value
                            $lnk = $t.Groups['lnk'].Value
                            return "${sep} ${dlFooterLink} ${sep} ${lnk}"
                        },
                        1
                    )
                } else {
                    $Unmatched.Add($rel)
                }
            }
            return $foot + $m.Groups[2].Value
        },
        [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
    )

    # 2. Header safety check: ensure non-home pages have the Downloads button before Scripts
    if (-not $isHome -and $mod -match 'class="header-actions"' -and $mod -notmatch '<a[^>]+href="/"[^>]*>\s*Downloads\s*</a>') {
        $mod = [regex]::Replace(
            $mod,
            '^(?<ind>[ \t]*)(?<scr><a class="btn btn-sm(?: btn-active)?" href="/scripts/"(?: aria-current="page")?>Scripts</a>)',
            [System.Text.RegularExpressions.MatchEvaluator]{
                param($m)
                $ind = $m.Groups['ind'].Value
                $scr = $m.Groups['scr'].Value
                return $ind + '<a class="btn btn-sm" href="/">Downloads</a>' + $fnl + $ind + $scr
            },
            [System.Text.RegularExpressions.RegexOptions]::Multiline
        )
    }

    if ($mod -cne $orig) {
        if ($PSCmdlet.ShouldProcess($rel, 'Add Downloads link to footer (and header if missing)')) {
            Backup-Once $file.FullName $RepoRoot
            [System.IO.File]::WriteAllText($file.FullName, $mod, $Utf8NoBom)
            Write-Host "[done] $rel" -ForegroundColor Green
            $UpdatedCount++
        }
    } else {
        Write-Host "[skip] $rel (already has Downloads link)" -ForegroundColor DarkGray
        $SkippedCount++
    }
}

Write-Host ''
Write-Host "Updated: $UpdatedCount | Skipped: $SkippedCount" -ForegroundColor Cyan
if ($Unmatched.Count -gt 0) {
    Write-Warning ("Could not find Scripts/Articles anchor in footer of: " + ($Unmatched -join ', '))
}
if ($BackupCreated) {
    Write-Host "Backups saved to: $BackupRoot" -ForegroundColor Cyan
}
Write-Host 'Done. Review with git diff, remove this .ps1 from the repo if inside it, then commit & push to main.' -ForegroundColor Cyan
