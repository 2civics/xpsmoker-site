#Requires -Version 5.1
<#
.SYNOPSIS
    Refines the xpsmoker.com "Which tool should I use?" picker to reuse existing site.css
    classes, removing ~130 lines of redundant CSS and updating tool-picker.js selectors.
.PARAMETER RepoRoot
    Path to the local xpsmoker-site repository root. Defaults to the current directory.
.PARAMETER Backup
    Creates a .bak copy next to each file before modifying it.
.EXAMPLE
    .\Refine-XpSmokerToolPicker.ps1 -WhatIf
.EXAMPLE
    .\Refine-XpSmokerToolPicker.ps1 -RepoRoot "$HOME\Documents\GitHub\xpsmoker-site" -Backup
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
param(
    [string]$RepoRoot = '.',
    [switch]$Backup
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-Eol {
    param([string]$Content)
    if ($Content.Contains("`r`n")) { return "`r`n" }
    return "`n"
}

function Read-Utf8Text {
    param([string]$Path)
    return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
}

function Write-Utf8NoBom {
    param(
        [string]$Path,
        [string]$Content
    )
    $encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Content, $encoding)
}

function Set-TextIndent {
    param(
        [string]$Text,
        [string]$Indent,
        [string]$Eol
    )
    return (($Text -split '\r?\n') | ForEach-Object {
        if ($_.Length -gt 0) { $Indent + $_ } else { '' }
    }) -join $Eol
}

$rootPath = (Resolve-Path -LiteralPath $RepoRoot).ProviderPath

$files = [ordered]@{
    Css  = Join-Path $rootPath 'site\site.css'
    Html = Join-Path $rootPath 'site\index.html'
    Js   = Join-Path $rootPath 'site\tool-picker.js'
}

foreach ($entry in $files.GetEnumerator()) {
    if (-not (Test-Path -LiteralPath $entry.Value -PathType Leaf)) {
        throw "Required file not found ($($entry.Key)): $($entry.Value)"
    }
}

$refinedPickerHtml = @'
<!-- XPS_TOOL_PICKER_START -->
<details class="xps-picker" id="tool-picker" open>
  <summary>Which tool should I use? <span class="xps-picker-sub">&mdash; quick pick for the three Windows health &amp; repair tools</span></summary>
  <div class="archive-grid" role="group" aria-label="Windows health and repair tool selector">
    <a class="archive-item xps-picker-item" href="https://github.com/2civics/System-Health-Check" data-pick-repo="System-Health-Check" rel="noopener noreferrer">
      <div class="archive-item-head">
        <h3>System Health Check</h3>
        <span class="badge badge-ver">Scored checkup</span>
      </div>
      <p>Read-only 0&ndash;100 score, SMART wear &amp; temps, 12-control security matrix (TPM, VBS, HVCI, BitLocker), plus optional Clean &amp; Optimize.</p>
      <div class="archive-actions">Jump to card &#8595;</div>
    </a>
    <a class="archive-item xps-picker-item" href="https://github.com/2civics/Security-Audit-System-Repair-Studio" data-pick-repo="Security-Audit-System-Repair-Studio" rel="noopener noreferrer">
      <div class="archive-item-head">
        <h3>Security Audit &amp; System Repair Studio</h3>
        <span class="badge badge-ver">Logs + 12 fixes</span>
      </div>
      <p>Snapshots 24h Event Viewer errors before changing anything, then offers 12 targeted repairs (Windows Update reset, Windows.old, caches).</p>
      <div class="archive-actions">Jump to card &#8595;</div>
    </a>
    <a class="archive-item xps-picker-item" href="https://github.com/2civics/Windows-Fix-Studio" data-pick-repo="Windows-Fix-Studio" rel="noopener noreferrer">
      <div class="archive-item-head">
        <h3>Windows Fix Studio</h3>
        <span class="badge badge-ver">58 commands</span>
      </div>
      <p>One-click DISM &amp; SFC repair pipeline plus 58 searchable fix, network, Wi-Fi, disk, and recovery commands with guided dropdowns.</p>
      <div class="archive-actions">Jump to card &#8595;</div>
    </a>
  </div>
</details>
<!-- XPS_TOOL_PICKER_END -->
'@

$refinedPickerCss = @'
/* xps-tool-picker:start */
/* ===== 12. Compact Tool Picker (reuses details/summary, .archive-grid, .archive-item) ===== */
:where(body.page-home) .xps-picker {
  margin-bottom: 18px;
}

:where(body.page-home) .xps-picker > summary:focus-visible {
  outline-offset: -2px;
}

:where(body.page-home) .xps-picker-sub {
  font-weight: 400;
  color: var(--muted);
}

:where(body.page-home) .xps-picker .archive-grid {
  padding: 12px;
  border-top: 1px solid var(--border);
}

:where(body.page-home) .xps-picker-item:hover {
  text-decoration: none;
}

:where(body.page-home) .xps-picker-item.is-active {
  border-color: var(--accent);
}

:where(body.page-home) .xps-picker-item .archive-actions {
  font-size: 0.78rem;
  font-weight: 600;
}
/* xps-tool-picker:end */
'@

$plans = New-Object System.Collections.Generic.List[object]

# --- 1. site/site.css (replace bloated picker block with minimal override rules) ---
$cssPath    = $files.Css
$cssText    = Read-Utf8Text -Path $cssPath
$cssEol     = Get-Eol -Content $cssText
$cssBlock   = ($refinedPickerCss -replace '\r?\n', $cssEol).TrimEnd()
$cssChanged = $false

$rxCssBlock = [regex]::new('(?s)/\* xps-tool-picker:start \*/.*?/\* xps-tool-picker:end \*/')
if (-not $rxCssBlock.IsMatch($cssText)) {
    throw "Could not find /* xps-tool-picker:start */ ... /* xps-tool-picker:end */ block in $cssPath"
}

$existingCssBlock = $rxCssBlock.Match($cssText).Value
if ($existingCssBlock.Trim() -ne $cssBlock.Trim()) {
    $oldLineCount = ($existingCssBlock -split '\r?\n').Count
    $newLineCount = ($cssBlock -split '\r?\n').Count
    $cssNew = $rxCssBlock.Replace($cssText, { param($m) $cssBlock }, 1)
    $cssChanged = $true
    $plans.Add([pscustomobject]@{
        Path    = $cssPath
        Action  = "Trim xps-tool-picker CSS ($oldLineCount lines -> $newLineCount lines)"
        Content = $cssNew
    })
} else {
    Write-Host "[skip] $cssPath (picker CSS already refined)" -ForegroundColor DarkGray
}

# --- 2. site/tool-picker.js (decouple selectors from removed .xps-picker-option class) ---
$jsPath = $files.Js
$jsText = Read-Utf8Text -Path $jsPath
$jsNew  = $jsText
$jsOps  = New-Object System.Collections.Generic.List[string]

if ($jsNew.Contains('.xps-picker-option.is-active')) {
    $jsNew = $jsNew.Replace('.xps-picker-option.is-active', '[data-pick-repo].is-active')
    $jsOps.Add('active selector -> [data-pick-repo].is-active')
}
if ($jsNew.Contains('.xps-picker-option[data-pick-repo]')) {
    $jsNew = $jsNew.Replace('.xps-picker-option[data-pick-repo]', '[data-pick-repo]')
    $jsOps.Add('click selector -> [data-pick-repo]')
}
if ($jsNew.Contains('xps-picker-option')) {
    throw "Unexpected remaining reference to 'xps-picker-option' in $jsPath; inspect manually before patching."
}

if ($jsOps.Count -gt 0) {
    $plans.Add([pscustomobject]@{
        Path    = $jsPath
        Action  = "Update tool-picker.js ($($jsOps -join '; '))"
        Content = $jsNew
    })
} else {
    Write-Host "[skip] $jsPath (selectors already decoupled)" -ForegroundColor DarkGray
}

# --- 3. site/index.html (swap picker markup to reuse .archive-grid/.archive-item + bump site.css?v=N if CSS changed) ---
$htmlPath = $files.Html
$htmlText = Read-Utf8Text -Path $htmlPath
$htmlEol  = Get-Eol -Content $htmlText
$htmlNew  = $htmlText
$htmlOps  = New-Object System.Collections.Generic.List[string]

$rxPickerBlock = [regex]::new('(?s)([ \t]*)<!-- XPS_TOOL_PICKER_START -->.*?<!-- XPS_TOOL_PICKER_END -->')
if (-not $rxPickerBlock.IsMatch($htmlNew)) {
    throw "Could not find <!-- XPS_TOOL_PICKER_START --> ... <!-- XPS_TOOL_PICKER_END --> block in $htmlPath"
}

$mPicker        = $rxPickerBlock.Match($htmlNew)
$indentedPicker = Set-TextIndent -Text $refinedPickerHtml.TrimEnd() -Indent $mPicker.Groups[1].Value -Eol $htmlEol
if ($mPicker.Value.Trim() -ne $indentedPicker.Trim()) {
    $htmlNew = $rxPickerBlock.Replace($htmlNew, { param($m) $indentedPicker }, 1)
    $htmlOps.Add('switch picker markup to existing archive/badge classes')
}

if ($cssChanged) {
    $rxCssVer = [regex]::new('(<link\s+rel="stylesheet"\s+href="/site\.css\?v=)(\d+)(")')
    $matchVer = $rxCssVer.Match($htmlNew)
    if (-not $matchVer.Success) {
        throw "Could not find '/site.css?v=N' stylesheet link in $htmlPath"
    }
    $oldVer = [int]$matchVer.Groups[2].Value
    $newVer = $oldVer + 1
    $htmlNew = $rxCssVer.Replace($htmlNew, {
        param($m)
        $m.Groups[1].Value + $newVer + $m.Groups[3].Value
    }, 1)
    $htmlOps.Add("bump site.css?v=$oldVer -> ?v=$newVer")
}

if ($htmlOps.Count -gt 0) {
    $plans.Add([pscustomobject]@{
        Path    = $htmlPath
        Action  = "Update index.html ($($htmlOps -join '; '))"
        Content = $htmlNew
    })
} else {
    Write-Host "[skip] $htmlPath (already up to date)" -ForegroundColor DarkGray
}

if ($plans.Count -eq 0) {
    Write-Host 'Tool picker is already refined. No changes made.' -ForegroundColor Green
    return
}

# --- Apply (or preview with -WhatIf) ---
$applied = 0
foreach ($plan in $plans) {
    if ($PSCmdlet.ShouldProcess($plan.Path, $plan.Action)) {
        if ($Backup) {
            Copy-Item -LiteralPath $plan.Path -Destination ($plan.Path + '.bak') -Force
        }
        Write-Utf8NoBom -Path $plan.Path -Content $plan.Content
        Write-Host "[ok] $($plan.Path) -- $($plan.Action)" -ForegroundColor Green
        $applied++
    }
}

if ($applied -gt 0) {
    Write-Host ''
    Write-Host "Updated $applied file(s). Next steps:" -ForegroundColor Cyan
    Write-Host '  1. Run: git diff --stat && git diff'
    Write-Host '  2. Commit and push to main (site/** triggers sync-and-deploy.yml)'
    Write-Host '  3. Check https://xpsmoker.com/ in Dark & Light mode (open/close picker, click all 3 cards, test keyboard Tab focus ring)'
    Write-Host '  4. Confirm clicking a card while a search filter is active clears the filter, scrolls, pulses, and focuses Download'
}