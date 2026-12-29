[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$SiteRoot = ".\site",
    [string]$PrivacyHref = "/privacy/",
    [string]$PrivacyText = "Privacy Policy",
    [switch]$IncludeContact,
    [string]$ContactHref = "https://github.com/2civics/xpsmoker-site/discussions",
    [string]$ContactText = "Contact"
)

$resolvedRoot = (Resolve-Path -Path $SiteRoot -ErrorAction Stop).Path
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$dot = [char]0x00B7

$htmlFiles = Get-ChildItem -Path $resolvedRoot -Filter "*.html" -File -Recurse |
    Where-Object { $_.FullName -notmatch '[\\/](dist|\.git|node_modules)[\\/]' }

$footerBlockRegex = New-Object System.Text.RegularExpressions.Regex(
    '(?is)<footer\b[^>]*>.*?</footer>'
)
$hashSpanRegex = New-Object System.Text.RegularExpressions.Regex(
    '(?is)(<span>(?:(?!</span>).)*?Get-FileHash(?:(?!</span>).)*?)(</span>)'
)

$escapedHref = [regex]::Escape($PrivacyHref.TrimEnd('/'))
$existingLinkPattern = "href\s*=\s*[`"']$escapedHref/?[`"']"

$links = @("<a href=`"$PrivacyHref`">$PrivacyText</a>")
if ($IncludeContact) {
    $links += "<a href=`"$ContactHref`" target=`"_blank`" rel=`"noopener noreferrer`">$ContactText</a>"
}
$injection = " $dot " + ($links -join " $dot ")

$updated = [System.Collections.Generic.List[string]]::new()
$wouldUpdate = [System.Collections.Generic.List[string]]::new()
$skipped = [System.Collections.Generic.List[string]]::new()
$manualReview = [System.Collections.Generic.List[string]]::new()

foreach ($file in $htmlFiles) {
    $relPath = $file.FullName.Substring($resolvedRoot.Length).TrimStart('\', '/')

    if ($relPath -match '^(privacy[\\/]index\.html|privacy\.html)$') {
        $skipped.Add("$relPath (privacy page)")
        continue
    }

    $content = [System.IO.File]::ReadAllText($file.FullName, $utf8NoBom)
    $footerMatch = $footerBlockRegex.Match($content)

    if (-not $footerMatch.Success) {
        $manualReview.Add("$relPath (no <footer> found)")
        continue
    }

    if ($footerMatch.Value -match $existingLinkPattern) {
        $skipped.Add("$relPath (already linked)")
        continue
    }

    $spanMatch = $hashSpanRegex.Match($footerMatch.Value)
    if (-not $spanMatch.Success) {
        $manualReview.Add("$relPath (no Get-FileHash <span> inside <footer>)")
        continue
    }

    $insertIndex = $footerMatch.Index + $spanMatch.Groups[2].Index
    $newContent = $content.Insert($insertIndex, $injection)

    if ($PSCmdlet.ShouldProcess($relPath, "Append inline footer link(s)")) {
        [System.IO.File]::WriteAllText($file.FullName, $newContent, $utf8NoBom)
        $updated.Add($relPath)
    }
    else {
        $wouldUpdate.Add($relPath)
    }
}

Write-Host ""
Write-Host "Summary:" -ForegroundColor Cyan
if ($WhatIfPreference) {
    Write-Host "  Would update : $($wouldUpdate.Count)"
}
else {
    Write-Host "  Updated      : $($updated.Count)"
}
Write-Host "  Skipped      : $($skipped.Count)"
Write-Host "  Manual review: $($manualReview.Count)"

if ($manualReview.Count -gt 0) {
    Write-Host ""
    Write-Host "Needs manual review:" -ForegroundColor Yellow
    $manualReview | ForEach-Object { Write-Host "  - $_" }
}