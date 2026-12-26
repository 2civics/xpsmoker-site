<#
.SYNOPSIS
    Updates only missing or homepage-mismatched head tags, JSON-LD, Archive nav links,
    and optional footer ownership notes on non-root HTML pages for xpsmoker.com.

.DESCRIPTION
    Compatible with Windows PowerShell 5.1 and PowerShell 7+.
    - Skips root index.html (homepage keeps its own 13-node JSON-LD @graph).
    - Skips HTML fragments without <head>...</head> (such as search-verification files).
    - Leaves existing custom titles, descriptions, canonicals, og:image tags, and
      non-homepage JSON-LD untouched.
    - Preserves each file's existing line endings (CRLF vs LF) and UTF-8 BOM state.
    - Supports -WhatIf for safe dry-run inspection before writing any file.

.EXAMPLE
    .\Update-SiteHtmlHeaders.ps1 -WhatIf
    Previews every change without modifying files.

.EXAMPLE
    .\Update-SiteHtmlHeaders.ps1 -SiteRoot .\site
    Applies changes to non-root HTML files under .\site.

.EXAMPLE
    .\Update-SiteHtmlHeaders.ps1 -SiteRoot .\site -SkipHeaderFooter
    Updates <head> tags and JSON-LD only, leaving <header> and <footer> untouched.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$SiteRoot = '',
    [string]$BaseUrl = 'https://xpsmoker.com',
    [string]$SiteName = 'XPsmoker.com',
    [string]$AuthorName = 'Danny Wareham',
    [string]$TwitterHandle = '@2civicswaresoft',
    [string]$DefaultOgImage = 'https://xpsmoker.com/og-image.png',
    [string]$DefaultOgImageType = 'image/png',
    [int]$DefaultOgImageWidth = 1200,
    [int]$DefaultOgImageHeight = 630,
    [switch]$ForceRootFavicons,
    [switch]$ReplaceHomepageGraph,
    [switch]$SkipHeaderFooter
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Normalize BaseUrl (no trailing slash) and resolve SiteRoot
$BaseUrl = $BaseUrl.Trim().TrimEnd('/')
if ([string]::IsNullOrWhiteSpace($SiteRoot)) {
    $candidateSite = Join-Path (Get-Location).Path 'site'
    if (Test-Path -LiteralPath $candidateSite -PathType Container) {
        $SiteRoot = $candidateSite
    } else {
        $SiteRoot = (Get-Location).Path
    }
}
$SiteRoot = (Resolve-Path -LiteralPath $SiteRoot).Path.TrimEnd('\', '/')

# Pure ASCII constants; HTML entities render identically in browsers
$ArchiveLinkHtml = '<a class="btn btn-sm" href="/#waresoft-archive">Archive</a>'
$FooterNoteText = 'Official home of Danny Wareham&rsquo;s WareSoft Software archive (2003&ndash;2015); the former <code>xp-smoker.com</code> domain is no longer affiliated.'
$FooterNoteSpan = "<span>$FooterNoteText</span>"

$ExcludedDirs = @(
    '.git',
    '.github',
    '.wrangler',
    'node_modules',
    'downloads'
)

$FaviconDefs = @(
    [ordered]@{ Name = 'favicon.ico';          Regex = '(?:^|/)favicon\.ico(?:\?|$)';          Tag = '<link rel="icon" href="/favicon.ico" sizes="32x32">' },
    [ordered]@{ Name = 'favicon-96x96.png';    Regex = '(?:^|/)favicon-96x96\.png(?:\?|$)';    Tag = '<link rel="icon" type="image/png" sizes="96x96" href="/favicon-96x96.png">' },
    [ordered]@{ Name = 'apple-touch-icon.png'; Regex = '(?:^|/)apple-touch-icon\.png(?:\?|$)'; Tag = '<link rel="apple-touch-icon" sizes="180x180" href="/apple-touch-icon.png">' },
    [ordered]@{ Name = 'favicon.svg';          Regex = '(?:^|/)favicon\.svg(?:\?|$)';          Tag = '<link rel="icon" type="image/svg+xml" href="/favicon.svg">' }
)

function Get-TagAttributeValue {
    param(
        [string]$Tag,
        [string]$AttrName
    )
    $pat = '(?is)(?:^|\s)' + [regex]::Escape($AttrName) + '\s*=\s*(?:"([^"]*)"|''([^'']*)''|([^\s"''=<>`]+))'
    $m = [regex]::Match($Tag, $pat)
    if (-not $m.Success) { return $null }
    if ($m.Groups[1].Success) { return $m.Groups[1].Value }
    if ($m.Groups[2].Success) { return $m.Groups[2].Value }
    if ($m.Groups[3].Success) { return $m.Groups[3].Value }
    return ''
}

function Set-TagAttributeValue {
    param(
        [string]$Tag,
        [string]$AttrName,
        [string]$NewValue
    )
    $encoded = [System.Net.WebUtility]::HtmlEncode($NewValue)
    $pat = '(?is)((?:^|\s)' + [regex]::Escape($AttrName) + '\s*=\s*)(?:"[^"]*"|''[^'']*''|[^\s"''=<>`]+)'
    $replaceEval = [System.Text.RegularExpressions.MatchEvaluator]{
        param($m)
        return ($m.Groups[1].Value + '"' + $encoded + '"')
    }
    if ([regex]::IsMatch($Tag, $pat)) {
        return [regex]::Replace($Tag, $pat, $replaceEval, 1)
    }
    $appendEval = [System.Text.RegularExpressions.MatchEvaluator]{
        param($m)
        return (' ' + $AttrName + '="' + $encoded + '"' + $m.Value)
    }
    return [regex]::Replace($Tag, '\s*/?>$', $appendEval, 1)
}

function Get-MaskedHtml {
    param(
        [string]$Html,
        [switch]$KeepJsonLd
    )
    $spaceEval = [System.Text.RegularExpressions.MatchEvaluator]{
        param($m)
        return (' ' * $m.Length)
    }
    # Mask HTML comments and <style> blocks with spaces of identical length
    $masked = [regex]::Replace($Html, '<!--[\s\S]*?-->', $spaceEval)
    $masked = [regex]::Replace($masked, '(?is)<style\b(?:[^>"'']|"[^"]*"|''[^'']*'')*>[\s\S]*?</style\s*>', $spaceEval)
    # Mask <script> blocks (optionally keep application/ld+json blocks visible)
    $scriptEval = [System.Text.RegularExpressions.MatchEvaluator]{
        param($m)
        if ($KeepJsonLd) {
            $openTagMatch = [regex]::Match($m.Value, '(?is)^<script\b(?:[^>"'']|"[^"]*"|''[^'']*'')*>')
            if ($openTagMatch.Success) {
                $typeVal = Get-TagAttributeValue -Tag $openTagMatch.Value -AttrName 'type'
                if ($null -ne $typeVal -and ($typeVal.Trim().ToLowerInvariant() -eq 'application/ld+json')) {
                    return $m.Value
                }
            }
        }
        return (' ' * $m.Length)
    }
    $masked = [regex]::Replace($masked, '(?is)<script\b(?:[^>"'']|"[^"]*"|''[^'']*'')*>[\s\S]*?</script\s*>', $scriptEval)
    return $masked
}

function Find-MetaTag {
    param(
        [string]$MaskedHead,
        [string]$RealHead,
        [string]$AttrName,
        [string]$AttrValue
    )
    $tagMatches = [regex]::Matches($MaskedHead, '(?is)<meta\b(?:[^>"'']|"[^"]*"|''[^'']*'')*>')
    foreach ($m in $tagMatches) {
        $realTag = $RealHead.Substring($m.Index, $m.Length)
        $val = Get-TagAttributeValue -Tag $realTag -AttrName $AttrName
        if ($null -ne $val -and ($val.Trim().ToLowerInvariant() -eq $AttrValue.ToLowerInvariant())) {
            return [pscustomobject]@{
                Index  = $m.Index
                Length = $m.Length
                Tag    = $realTag
            }
        }
    }
    return $null
}

function Find-ThemeColorMeta {
    param(
        [string]$MaskedHead,
        [string]$RealHead
    )
    $result = New-Object System.Collections.Generic.List[object]
    $tagMatches = [regex]::Matches($MaskedHead, '(?is)<meta\b(?:[^>"'']|"[^"]*"|''[^'']*'')*>')
    foreach ($m in $tagMatches) {
        $realTag = $RealHead.Substring($m.Index, $m.Length)
        $nameVal = Get-TagAttributeValue -Tag $realTag -AttrName 'name'
        if ($null -ne $nameVal -and ($nameVal.Trim().ToLowerInvariant() -eq 'theme-color')) {
            $mediaVal = Get-TagAttributeValue -Tag $realTag -AttrName 'media'
            $result.Add([pscustomobject]@{
                Tag   = $realTag
                Media = if ($null -ne $mediaVal) { $mediaVal.Trim().ToLowerInvariant() } else { '' }
            })
        }
    }
    return $result
}

function Find-CanonicalLink {
    param(
        [string]$MaskedHead,
        [string]$RealHead
    )
    $tagMatches = [regex]::Matches($MaskedHead, '(?is)<link\b(?:[^>"'']|"[^"]*"|''[^'']*'')*>')
    foreach ($m in $tagMatches) {
        $realTag = $RealHead.Substring($m.Index, $m.Length)
        $relVal = Get-TagAttributeValue -Tag $realTag -AttrName 'rel'
        if ($null -ne $relVal) {
            $tokens = ($relVal.ToLowerInvariant() -split '\s+')
            if ($tokens -contains 'canonical') {
                return [pscustomobject]@{
                    Index  = $m.Index
                    Length = $m.Length
                    Tag    = $realTag
                }
            }
        }
    }
    return $null
}

function Test-IsHomepageUrl {
    param([string]$Url)
    if ([string]::IsNullOrWhiteSpace($Url)) { return $false }
    $u = $Url.Trim().TrimEnd('/')
    $baseHttps = $BaseUrl.TrimEnd('/')
    $baseHttp = ($baseHttps -replace '^https://', 'http://')
    return (
        $u -eq '' -or
        $u -ieq '/index.html' -or
        $u -ieq $baseHttps -or
        $u -ieq $baseHttp -or
        $u -ieq ($baseHttps + '/index.html') -or
        $u -ieq ($baseHttp + '/index.html')
    )
}

function Get-PageCanonicalUrl {
    param([string]$RelPath)
    $posix = $RelPath.Replace('\', '/')
    if ($posix -match '(?i)^(.+/)index\.html$') {
        return ($BaseUrl + '/' + $Matches[1])
    }
    if ($posix -ieq 'index.html') {
        return ($BaseUrl + '/')
    }
    return ($BaseUrl + '/' + $posix)
}

function Get-PageType {
    param([string]$RelPath)
    $posix = $RelPath.Replace('\', '/')
    if ($posix -ieq 'index.html') { return 'homepage' }
    if ($posix -match '(?i)(?:^|/)404\.html$') { return 'error' }
    if ($posix -match '(?i)^articles/index\.html$') { return 'collection' }
    if ($posix -match '(?i)^articles/.+\.html$') { return 'article' }
    return 'page'
}

function Strip-SiteSuffix {
    param([string]$Title)
    if ([string]::IsNullOrWhiteSpace($Title)) { return '' }
    $dashEn = [char]0x2013
    $dashEm = [char]0x2014
    $escSite = [regex]::Escape($SiteName)
    $pat = '\s*(?:\||-|' + $dashEn + '|' + $dashEm + ')\s*' + $escSite + '\s*$'
    return ([regex]::Replace($Title.Trim(), $pat, '', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)).Trim()
}

function Format-TwoSpaceJson {
    param([string]$Json)
    # PowerShell 5.1 ConvertTo-Json uses 4-space indentation; PS 7 uses 2-space.
    if ($Json -notmatch '(?m)^    "@context"') {
        return $Json
    }
    $lines = $Json -split '\r?\n'
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($line in $lines) {
        $m = [regex]::Match($line, '^( +)(.*)$')
        if ($m.Success -and ($m.Groups[1].Value.Length % 4 -eq 0)) {
            $spaces = ' ' * [int]($m.Groups[1].Value.Length / 2)
            $out.Add($spaces + $m.Groups[2].Value)
        } else {
            $out.Add($line)
        }
    }
    return ($out -join "`n")
}

function Build-PageJsonLd {
    param(
        [string]$PageType,
        [string]$Headline,
        [string]$Description,
        [string]$PageUrl,
        [string]$ImageUrl,
        [string]$DatePublished,
        [string]$DateModified
    )
    $authorObj = [ordered]@{
        '@type' = 'Person'
        '@id'   = "$BaseUrl/#danny-wareham"
        'name'  = $AuthorName
        'url'   = "$BaseUrl/"
    }
    $siteObj = [ordered]@{
        '@type' = 'WebSite'
        '@id'   = "$BaseUrl/#website"
        'name'  = $SiteName
        'url'   = "$BaseUrl/"
    }

    $doc = [ordered]@{
        '@context' = 'https://schema.org'
    }

    if ($PageType -eq 'article') {
        $doc['@type'] = 'TechArticle'
        if ($Headline) { $doc['headline'] = $Headline }
        if ($Description) { $doc['description'] = $Description }
        $doc['url'] = $PageUrl
        if ($ImageUrl -match '^https?://') { $doc['image'] = $ImageUrl }
        if ($DatePublished) { $doc['datePublished'] = $DatePublished }
        if ($DateModified) {
            $doc['dateModified'] = $DateModified
        } elseif ($DatePublished) {
            $doc['dateModified'] = $DatePublished
        }
        $doc['author'] = $authorObj
        $doc['publisher'] = $authorObj
        $doc['isPartOf'] = $siteObj
    } elseif ($PageType -eq 'collection') {
        $doc['@type'] = 'CollectionPage'
        if ($Headline) { $doc['name'] = $Headline }
        if ($Description) { $doc['description'] = $Description }
        $doc['url'] = $PageUrl
        $doc['isPartOf'] = $siteObj
    } else {
        $doc['@type'] = 'WebPage'
        if ($Headline) { $doc['name'] = $Headline }
        if ($Description) { $doc['description'] = $Description }
        $doc['url'] = $PageUrl
        $doc['isPartOf'] = $siteObj
    }

    $json = ($doc | ConvertTo-Json -Depth 6).Replace('</', '<\/')
    $json = Format-TwoSpaceJson -Json $json
    return $json
}

function ConvertTo-IsoDate {
    param([string]$Raw)
    if ([string]::IsNullOrWhiteSpace($Raw)) { return '' }
    $m = [regex]::Match($Raw.Trim(), '^(\d{4}-\d{2}-\d{2})')
    if ($m.Success) { return $m.Groups[1].Value }
    return ''
}

function Get-HeadSpan {
    param([string]$Html)
    $masked = Get-MaskedHtml -Html $Html
    $openMatch = [regex]::Match($masked, '(?is)<head\b(?:[^>"'']|"[^"]*"|''[^'']*'')*>')
    $closeMatch = [regex]::Match($masked, '(?is)</head\s*>')
    if (-not $openMatch.Success -or -not $closeMatch.Success -or $closeMatch.Index -le $openMatch.Index) {
        return $null
    }
    $innerStart = $openMatch.Index + $openMatch.Length
    return [pscustomobject]@{
        OpenEnd     = $innerStart
        CloseStart  = $closeMatch.Index
        RealInner   = $Html.Substring($innerStart, $closeMatch.Index - $innerStart)
        MaskedInner = $masked.Substring($innerStart, $closeMatch.Index - $innerStart)
    }
}

function Get-FileEncodingInfo {
    param([string]$Path)
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
    $enc = New-Object System.Text.UTF8Encoding($false)
    $text = if ($hasBom) {
        $enc.GetString($bytes, 3, $bytes.Length - 3)
    } else {
        $enc.GetString($bytes)
    }
    return [pscustomobject]@{
        Text   = $text
        HasBom = $hasBom
    }
}

function Write-Utf8File {
    param(
        [string]$Path,
        [string]$Text,
        [bool]$HasBom
    )
    $enc = New-Object System.Text.UTF8Encoding($HasBom)
    [System.IO.File]::WriteAllText($Path, $Text, $enc)
}

function Test-InExcludedDir {
    param([string]$RelPath)
    $parts = $RelPath.Replace('\', '/') -split '/'
    if ($parts.Length -le 1) { return $false }
    for ($i = 0; $i -lt ($parts.Length - 1); $i++) {
        if ($ExcludedDirs -contains $parts[$i].ToLowerInvariant()) {
            return $true
        }
    }
    return $false
}

function Replace-Span {
    param(
        [string]$Source,
        [int]$Start,
        [int]$Length,
        [string]$Replacement
    )
    return ($Source.Substring(0, $Start) + $Replacement + $Source.Substring($Start + $Length))
}

# Enumerate HTML files safely under StrictMode
$allHtmlFiles = @(Get-ChildItem -LiteralPath $SiteRoot -Recurse -File -Filter '*.html' | Sort-Object FullName)
if ($allHtmlFiles.Count -eq 0) {
    Write-Host "No .html files found under: $SiteRoot"
    return
}

$updatedCount = 0
$plannedCount = 0
$unchangedCount = 0
$skippedCount = 0
$warningCount = 0

Write-Host "Scanning HTML files under: $SiteRoot"
Write-Host "Base URL: $BaseUrl"
Write-Host ""

foreach ($file in $allHtmlFiles) {
    $relPath = $file.FullName.Substring($SiteRoot.Length).TrimStart('\', '/')
    if (Test-InExcludedDir -RelPath $relPath) {
        continue
    }

    if (($SiteRoot -notmatch '(?i)(?:^|[\\/])site$') -and ($relPath -match '(?i)^site[\\/]')) {
        Write-Host "[WARN] $relPath - looks nested under a site\ folder; consider passing -SiteRoot .\site" -ForegroundColor Yellow
        $warningCount++
    }

    $pageType = Get-PageType -RelPath $relPath
    if ($pageType -eq 'homepage') {
        Write-Host "[SKIP] $relPath (root homepage - managed separately)"
        $skippedCount++
        continue
    }

    $encInfo = Get-FileEncodingInfo -Path $file.FullName
    $origHtml = $encInfo.Text
    $html = $origHtml
    $eol = if ($html.Contains("`r`n")) { "`r`n" } else { "`n" }

    $span = Get-HeadSpan -Html $html
    if ($null -eq $span) {
        Write-Host "[SKIP] $relPath (no <head>...</head> block)"
        $skippedCount++
        continue
    }

    $changes = New-Object System.Collections.Generic.List[string]
    $warnings = New-Object System.Collections.Generic.List[string]
    $toInsertHeadTop = New-Object System.Collections.Generic.List[string]
    $toInsertHeadEnd = New-Object System.Collections.Generic.List[string]

    # Detect indentation inside <head> (fallback 2 spaces)
    $headIndent = '  '
    $indentMatch = [regex]::Match($span.RealInner, '(?m)^([ \t]+)<(?:meta|link|title)\b')
    if ($indentMatch.Success) {
        $headIndent = $indentMatch.Groups[1].Value
    }

    # --- 1. Ensure charset is near top of <head> (within first 1024 bytes) ---
    $hasCharset = [regex]::IsMatch($span.MaskedInner, '(?is)<meta\b(?:[^>"'']|"[^"]*"|''[^'']*'')*\bcharset\s*=')
    if (-not $hasCharset) {
        $toInsertHeadTop.Add($headIndent + '<meta charset="utf-8">')
        $changes.Add('Added <meta charset="utf-8">')
    }

    # --- 2. Extract existing <title> and <meta name="description"> ---
    $pageTitle = ''
    $titleMatch = [regex]::Match($span.MaskedInner, '(?is)<title\b(?:[^>"'']|"[^"]*"|''[^'']*'')*>([\s\S]*?)</title\s*>')
    if ($titleMatch.Success) {
        $rawTitle = $span.RealInner.Substring($titleMatch.Groups[1].Index, $titleMatch.Groups[1].Length)
        $pageTitle = [System.Net.WebUtility]::HtmlDecode($rawTitle).Trim()
    } else {
        $warnings.Add('Missing <title>; skipped og:title/twitter:title/JSON-LD headline.')
    }

    $descMeta = Find-MetaTag -MaskedHead $span.MaskedInner -RealHead $span.RealInner -AttrName 'name' -AttrValue 'description'
    $pageDesc = ''
    if ($null -ne $descMeta) {
        $rawDesc = Get-TagAttributeValue -Tag $descMeta.Tag -AttrName 'content'
        if ($null -ne $rawDesc) {
            $pageDesc = [System.Net.WebUtility]::HtmlDecode($rawDesc).Trim()
        }
    } elseif ($pageType -ne 'error') {
        $warnings.Add('Missing <meta name="description">; skipped og:description/twitter:description.')
    }

    $pageUrl = Get-PageCanonicalUrl -RelPath $relPath
    $cleanHeadline = Strip-SiteSuffix -Title $pageTitle

    # --- 3. Core viewport, color-scheme, theme-color, robots ---
    if ($null -eq (Find-MetaTag -MaskedHead $span.MaskedInner -RealHead $span.RealInner -AttrName 'name' -AttrValue 'viewport')) {
        $toInsertHeadEnd.Add($headIndent + '<meta name="viewport" content="width=device-width, initial-scale=1">')
        $changes.Add('Added viewport meta')
    }
    if ($null -eq (Find-MetaTag -MaskedHead $span.MaskedInner -RealHead $span.RealInner -AttrName 'name' -AttrValue 'color-scheme')) {
        $toInsertHeadEnd.Add($headIndent + '<meta name="color-scheme" content="dark light">')
        $changes.Add('Added color-scheme meta')
    }
    $themeTags = @(Find-ThemeColorMeta -MaskedHead $span.MaskedInner -RealHead $span.RealInner)
    $hasPlainTheme = $false
    $hasDarkTheme = $false
    $hasLightTheme = $false
    foreach ($tt in $themeTags) {
        if ($tt.Media -eq '') { $hasPlainTheme = $true }
        if ($tt.Media -like '*prefers-color-scheme*dark*') { $hasDarkTheme = $true }
        if ($tt.Media -like '*prefers-color-scheme*light*') { $hasLightTheme = $true }
    }
    if (-not $hasPlainTheme) {
        if (-not $hasDarkTheme) {
            $toInsertHeadEnd.Add($headIndent + '<meta name="theme-color" media="(prefers-color-scheme: dark)" content="#080d17">')
            $changes.Add('Added dark theme-color meta')
        }
        if (-not $hasLightTheme) {
            $toInsertHeadEnd.Add($headIndent + '<meta name="theme-color" media="(prefers-color-scheme: light)" content="#f3f6fb">')
            $changes.Add('Added light theme-color meta')
        }
    }

    $robotsMeta = Find-MetaTag -MaskedHead $span.MaskedInner -RealHead $span.RealInner -AttrName 'name' -AttrValue 'robots'
    if ($pageType -eq 'error') {
        if ($null -eq $robotsMeta) {
            $toInsertHeadEnd.Add($headIndent + '<meta name="robots" content="noindex, nofollow">')
            $changes.Add('Added robots noindex, nofollow for 404 page')
        } else {
            $rVal = Get-TagAttributeValue -Tag $robotsMeta.Tag -AttrName 'content'
            if ($null -ne $rVal -and ($rVal -notmatch '(?i)\bnoindex\b')) {
                $newTag = Set-TagAttributeValue -Tag $robotsMeta.Tag -AttrName 'content' -NewValue 'noindex, nofollow'
                $html = Replace-Span -Source $html -Start ($span.OpenEnd + $robotsMeta.Index) -Length $robotsMeta.Length -Replacement $newTag
                $span = Get-HeadSpan -Html $html
                $changes.Add('Updated robots meta to noindex, nofollow for 404 page')
            }
        }
    } else {
        if ($null -eq $robotsMeta) {
            $toInsertHeadEnd.Add($headIndent + '<meta name="robots" content="index, follow, max-image-preview:large">')
            $changes.Add('Added robots meta')
        }
    }

    # --- 4. Canonical, Open Graph, Twitter (skip on 404.html) ---
    $effectiveOgImage = ''
    if ($pageType -ne 'error') {
        $canonLink = Find-CanonicalLink -MaskedHead $span.MaskedInner -RealHead $span.RealInner
        if ($null -eq $canonLink) {
            $toInsertHeadEnd.Add($headIndent + '<link rel="canonical" href="' + [System.Net.WebUtility]::HtmlEncode($pageUrl) + '">')
            $changes.Add("Added canonical -> $pageUrl")
        } else {
            $cHref = Get-TagAttributeValue -Tag $canonLink.Tag -AttrName 'href'
            if (Test-IsHomepageUrl -Url $cHref) {
                $newTag = Set-TagAttributeValue -Tag $canonLink.Tag -AttrName 'href' -NewValue $pageUrl
                $html = Replace-Span -Source $html -Start ($span.OpenEnd + $canonLink.Index) -Length $canonLink.Length -Replacement $newTag
                $span = Get-HeadSpan -Html $html
                $changes.Add("Fixed homepage canonical -> $pageUrl")
            } elseif ($cHref -and ($cHref.Trim().TrimEnd('/') -ine $pageUrl.TrimEnd('/'))) {
                $warnings.Add("Canonical kept as-is ($cHref), differs from computed URL ($pageUrl).")
            }
        }

        $desiredOgType = if ($pageType -eq 'article') { 'article' } else { 'website' }
        $ogTypeMeta = Find-MetaTag -MaskedHead $span.MaskedInner -RealHead $span.RealInner -AttrName 'property' -AttrValue 'og:type'
        if ($null -eq $ogTypeMeta) {
            $toInsertHeadEnd.Add($headIndent + '<meta property="og:type" content="' + $desiredOgType + '">')
            $changes.Add("Added og:type ($desiredOgType)")
        } elseif ($pageType -eq 'article') {
            $curOgType = Get-TagAttributeValue -Tag $ogTypeMeta.Tag -AttrName 'content'
            if ($curOgType -and ($curOgType.Trim().ToLowerInvariant() -eq 'website')) {
                $newTag = Set-TagAttributeValue -Tag $ogTypeMeta.Tag -AttrName 'content' -NewValue 'article'
                $html = Replace-Span -Source $html -Start ($span.OpenEnd + $ogTypeMeta.Index) -Length $ogTypeMeta.Length -Replacement $newTag
                $span = Get-HeadSpan -Html $html
                $changes.Add('Updated og:type from website to article')
            }
        }

        if ($null -eq (Find-MetaTag -MaskedHead $span.MaskedInner -RealHead $span.RealInner -AttrName 'property' -AttrValue 'og:locale')) {
            $toInsertHeadEnd.Add($headIndent + '<meta property="og:locale" content="en_US">')
            $changes.Add('Added og:locale')
        }
        if ($null -eq (Find-MetaTag -MaskedHead $span.MaskedInner -RealHead $span.RealInner -AttrName 'property' -AttrValue 'og:site_name')) {
            $toInsertHeadEnd.Add($headIndent + '<meta property="og:site_name" content="' + [System.Net.WebUtility]::HtmlEncode($SiteName) + '">')
            $changes.Add('Added og:site_name')
        }

        $ogTitleMeta = Find-MetaTag -MaskedHead $span.MaskedInner -RealHead $span.RealInner -AttrName 'property' -AttrValue 'og:title'
        $ogTitleVal = ''
        if ($null -ne $ogTitleMeta) {
            $raw = Get-TagAttributeValue -Tag $ogTitleMeta.Tag -AttrName 'content'
            if ($null -ne $raw) { $ogTitleVal = [System.Net.WebUtility]::HtmlDecode($raw).Trim() }
        } elseif ($pageTitle) {
            $toInsertHeadEnd.Add($headIndent + '<meta property="og:title" content="' + [System.Net.WebUtility]::HtmlEncode($pageTitle) + '">')
            $ogTitleVal = $pageTitle
            $changes.Add('Added og:title from <title>')
        }

        $ogDescMeta = Find-MetaTag -MaskedHead $span.MaskedInner -RealHead $span.RealInner -AttrName 'property' -AttrValue 'og:description'
        $ogDescVal = ''
        if ($null -ne $ogDescMeta) {
            $raw = Get-TagAttributeValue -Tag $ogDescMeta.Tag -AttrName 'content'
            if ($null -ne $raw) { $ogDescVal = [System.Net.WebUtility]::HtmlDecode($raw).Trim() }
        } elseif ($pageDesc) {
            $toInsertHeadEnd.Add($headIndent + '<meta property="og:description" content="' + [System.Net.WebUtility]::HtmlEncode($pageDesc) + '">')
            $ogDescVal = $pageDesc
            $changes.Add('Added og:description from meta description')
        }

        $ogUrlMeta = Find-MetaTag -MaskedHead $span.MaskedInner -RealHead $span.RealInner -AttrName 'property' -AttrValue 'og:url'
        if ($null -eq $ogUrlMeta) {
            $toInsertHeadEnd.Add($headIndent + '<meta property="og:url" content="' + [System.Net.WebUtility]::HtmlEncode($pageUrl) + '">')
            $changes.Add("Added og:url -> $pageUrl")
        } else {
            $curOgUrl = Get-TagAttributeValue -Tag $ogUrlMeta.Tag -AttrName 'content'
            if (Test-IsHomepageUrl -Url $curOgUrl) {
                $newTag = Set-TagAttributeValue -Tag $ogUrlMeta.Tag -AttrName 'content' -NewValue $pageUrl
                $html = Replace-Span -Source $html -Start ($span.OpenEnd + $ogUrlMeta.Index) -Length $ogUrlMeta.Length -Replacement $newTag
                $span = Get-HeadSpan -Html $html
                $changes.Add("Fixed homepage og:url -> $pageUrl")
            }
        }

        # og:image (do not inject default 1200x630 dimensions onto an existing custom image)
        $ogImgMeta = Find-MetaTag -MaskedHead $span.MaskedInner -RealHead $span.RealInner -AttrName 'property' -AttrValue 'og:image'
        $ogImgAltMeta = Find-MetaTag -MaskedHead $span.MaskedInner -RealHead $span.RealInner -AttrName 'property' -AttrValue 'og:image:alt'
        $ogImgAltVal = ''
        if ($null -ne $ogImgAltMeta) {
            $raw = Get-TagAttributeValue -Tag $ogImgAltMeta.Tag -AttrName 'content'
            if ($null -ne $raw) { $ogImgAltVal = [System.Net.WebUtility]::HtmlDecode($raw).Trim() }
        }
        if ($null -ne $ogImgMeta) {
            $raw = Get-TagAttributeValue -Tag $ogImgMeta.Tag -AttrName 'content'
            if ($null -ne $raw) { $effectiveOgImage = $raw.Trim() }
            if ($effectiveOgImage -and ($effectiveOgImage -notmatch '^https?://')) {
                $warnings.Add("og:image is relative ($effectiveOgImage); left untouched (use full https:// URL for social cards).")
            }
        } elseif ($DefaultOgImage) {
            $effectiveOgImage = $DefaultOgImage
            $toInsertHeadEnd.Add($headIndent + '<meta property="og:image" content="' + [System.Net.WebUtility]::HtmlEncode($DefaultOgImage) + '">')
            if ($DefaultOgImageType) {
                $toInsertHeadEnd.Add($headIndent + '<meta property="og:image:type" content="' + [System.Net.WebUtility]::HtmlEncode($DefaultOgImageType) + '">')
            }
            if ($DefaultOgImageWidth -gt 0) {
                $toInsertHeadEnd.Add($headIndent + '<meta property="og:image:width" content="' + $DefaultOgImageWidth + '">')
            }
            if ($DefaultOgImageHeight -gt 0) {
                $toInsertHeadEnd.Add($headIndent + '<meta property="og:image:height" content="' + $DefaultOgImageHeight + '">')
            }
            if (-not $ogImgAltVal) {
                $fallbackAlt = if ($cleanHeadline) { $cleanHeadline } else { $SiteName }
                $toInsertHeadEnd.Add($headIndent + '<meta property="og:image:alt" content="' + [System.Net.WebUtility]::HtmlEncode($fallbackAlt) + '">')
                $ogImgAltVal = $fallbackAlt
            }
            $changes.Add('Added default og:image tags')
        }

        if ($null -eq (Find-MetaTag -MaskedHead $span.MaskedInner -RealHead $span.RealInner -AttrName 'name' -AttrValue 'twitter:card')) {
            $toInsertHeadEnd.Add($headIndent + '<meta name="twitter:card" content="summary_large_image">')
            $changes.Add('Added twitter:card')
        }
        if ($TwitterHandle) {
            if ($null -eq (Find-MetaTag -MaskedHead $span.MaskedInner -RealHead $span.RealInner -AttrName 'name' -AttrValue 'twitter:site')) {
                $toInsertHeadEnd.Add($headIndent + '<meta name="twitter:site" content="' + [System.Net.WebUtility]::HtmlEncode($TwitterHandle) + '">')
                $changes.Add('Added twitter:site')
            }
            if ($null -eq (Find-MetaTag -MaskedHead $span.MaskedInner -RealHead $span.RealInner -AttrName 'name' -AttrValue 'twitter:creator')) {
                $toInsertHeadEnd.Add($headIndent + '<meta name="twitter:creator" content="' + [System.Net.WebUtility]::HtmlEncode($TwitterHandle) + '">')
                $changes.Add('Added twitter:creator')
            }
        }
        if ($null -eq (Find-MetaTag -MaskedHead $span.MaskedInner -RealHead $span.RealInner -AttrName 'name' -AttrValue 'twitter:title')) {
            $twTitle = if ($ogTitleVal) { $ogTitleVal } else { $pageTitle }
            if ($twTitle) {
                $toInsertHeadEnd.Add($headIndent + '<meta name="twitter:title" content="' + [System.Net.WebUtility]::HtmlEncode($twTitle) + '">')
                $changes.Add('Added twitter:title')
            }
        }
        if ($null -eq (Find-MetaTag -MaskedHead $span.MaskedInner -RealHead $span.RealInner -AttrName 'name' -AttrValue 'twitter:description')) {
            $twDesc = if ($ogDescVal) { $ogDescVal } else { $pageDesc }
            if ($twDesc) {
                $toInsertHeadEnd.Add($headIndent + '<meta name="twitter:description" content="' + [System.Net.WebUtility]::HtmlEncode($twDesc) + '">')
                $changes.Add('Added twitter:description')
            }
        }
        if ($null -eq (Find-MetaTag -MaskedHead $span.MaskedInner -RealHead $span.RealInner -AttrName 'name' -AttrValue 'twitter:image')) {
            if ($effectiveOgImage) {
                $toInsertHeadEnd.Add($headIndent + '<meta name="twitter:image" content="' + [System.Net.WebUtility]::HtmlEncode($effectiveOgImage) + '">')
                $changes.Add('Added twitter:image')
            }
        }
        if ($null -eq (Find-MetaTag -MaskedHead $span.MaskedInner -RealHead $span.RealInner -AttrName 'name' -AttrValue 'twitter:image:alt')) {
            $twAlt = if ($ogImgAltVal) { $ogImgAltVal } elseif ($cleanHeadline) { $cleanHeadline } else { '' }
            if ($twAlt -and $effectiveOgImage) {
                $toInsertHeadEnd.Add($headIndent + '<meta name="twitter:image:alt" content="' + [System.Net.WebUtility]::HtmlEncode($twAlt) + '">')
                $changes.Add('Added twitter:image:alt')
            }
        }
    }

    # --- 5. Favicons: fix bare relative hrefs and add missing standard links ---
    $linkMatches = [regex]::Matches($span.MaskedInner, '(?is)<link\b(?:[^>"'']|"[^"]*"|''[^'']*'')*>')
    $faviconPresent = @{}
    foreach ($fd in $FaviconDefs) { $faviconPresent[$fd.Name] = $false }

    for ($i = $linkMatches.Count - 1; $i -ge 0; $i--) {
        $lm = $linkMatches[$i]
        $realTag = $span.RealInner.Substring($lm.Index, $lm.Length)
        $hrefVal = Get-TagAttributeValue -Tag $realTag -AttrName 'href'
        if ($null -eq $hrefVal) { continue }
        $hTrim = $hrefVal.Trim()

        foreach ($fd in $FaviconDefs) {
            if ($hTrim -match ('(?i)' + $fd.Regex)) {
                $faviconPresent[$fd.Name] = $true
                $isBare = ($hTrim -match ('(?i)^' + [regex]::Escape($fd.Name) + '(\?.*)?$'))
                $isStepUp = ($hTrim -match ('(?i)^(?:\.\./)+' + [regex]::Escape($fd.Name) + '(\?.*)?$'))
                if ($isBare -or ($ForceRootFavicons -and $isStepUp)) {
                    $queryPart = ''
                    $qIdx = $hTrim.IndexOf('?')
                    if ($qIdx -ge 0) { $queryPart = $hTrim.Substring($qIdx) }
                    $newHref = '/' + $fd.Name + $queryPart
                    $newTag = Set-TagAttributeValue -Tag $realTag -AttrName 'href' -NewValue $newHref
                    $html = Replace-Span -Source $html -Start ($span.OpenEnd + $lm.Index) -Length $lm.Length -Replacement $newTag
                    $changes.Add("Updated favicon path $hTrim -> $newHref")
                }
                break
            }
        }
    }
    $span = Get-HeadSpan -Html $html
    foreach ($fd in $FaviconDefs) {
        if (-not $faviconPresent[$fd.Name]) {
            $toInsertHeadEnd.Add($headIndent + $fd.Tag)
            $changes.Add("Added missing favicon link: /$($fd.Name)")
        }
    }

    # --- 6. JSON-LD (skip on 404.html) ---
    if ($pageType -ne 'error') {
        $maskedKeepLd = Get-MaskedHtml -Html $html -KeepJsonLd
        $ldMatches = [regex]::Matches($maskedKeepLd, '(?is)<script\b(?:[^>"'']|"[^"]*"|''[^'']*'')*\btype\s*=\s*(?:"application/ld\+json"|''application/ld\+json''|application/ld\+json)(?:[^>"'']|"[^"]*"|''[^'']*'')*>([\s\S]*?)</script\s*>')

        $datePub = ''
        $dateMod = ''
        if ($pageType -eq 'article') {
            $pubCandidates = @(
                (Find-MetaTag -MaskedHead $span.MaskedInner -RealHead $span.RealInner -AttrName 'property' -AttrValue 'article:published_time'),
                (Find-MetaTag -MaskedHead $span.MaskedInner -RealHead $span.RealInner -AttrName 'name' -AttrValue 'article:published_time'),
                (Find-MetaTag -MaskedHead $span.MaskedInner -RealHead $span.RealInner -AttrName 'name' -AttrValue 'date'),
                (Find-MetaTag -MaskedHead $span.MaskedInner -RealHead $span.RealInner -AttrName 'name' -AttrValue 'publish-date')
            )
            foreach ($cand in $pubCandidates) {
                if ($null -ne $cand -and -not $datePub) {
                    $datePub = ConvertTo-IsoDate -Raw (Get-TagAttributeValue -Tag $cand.Tag -AttrName 'content')
                }
            }
            if (-not $datePub) {
                $bodyMasked = Get-MaskedHtml -Html $html
                $timeMatch = [regex]::Match($bodyMasked, '(?is)<time\b(?:[^>"'']|"[^"]*"|''[^'']*'')*>')
                if ($timeMatch.Success) {
                    $realTimeTag = $html.Substring($timeMatch.Index, $timeMatch.Length)
                    $dtAttr = Get-TagAttributeValue -Tag $realTimeTag -AttrName 'datetime'
                    $datePub = ConvertTo-IsoDate -Raw $dtAttr
                }
            }
            $modMeta = Find-MetaTag -MaskedHead $span.MaskedInner -RealHead $span.RealInner -AttrName 'property' -AttrValue 'article:modified_time'
            if ($null -eq $modMeta) {
                $modMeta = Find-MetaTag -MaskedHead $span.MaskedInner -RealHead $span.RealInner -AttrName 'name' -AttrValue 'last-modified'
            }
            if ($null -ne $modMeta) {
                $dateMod = ConvertTo-IsoDate -Raw (Get-TagAttributeValue -Tag $modMeta.Tag -AttrName 'content')
            }
            if (-not $datePub) {
                $warnings.Add('No publish date found for article; omitted datePublished from JSON-LD.')
            }
        }

        $ldHeadline = if ($cleanHeadline) { $cleanHeadline } elseif ($ogTitleVal) { Strip-SiteSuffix -Title $ogTitleVal } else { $SiteName }
        $ldDesc = if ($pageDesc) { $pageDesc } else { $ogDescVal }
        $newJson = Build-PageJsonLd `
            -PageType $pageType `
            -Headline $ldHeadline `
            -Description $ldDesc `
            -PageUrl $pageUrl `
            -ImageUrl $effectiveOgImage `
            -DatePublished $datePub `
            -DateModified $dateMod

        $jsonIndentLines = ($newJson -split '\r?\n' | ForEach-Object { $headIndent + $_ }) -join $eol
        $newLdBlock = $headIndent + '<script type="application/ld+json">' + $eol + $jsonIndentLines + $eol + $headIndent + '</script>'
        $ldType = if ($pageType -eq 'article') { 'TechArticle' } elseif ($pageType -eq 'collection') { 'CollectionPage' } else { 'WebPage' }

        if ($ldMatches.Count -eq 0) {
            $toInsertHeadEnd.Add($newLdBlock)
            $changes.Add("Added $ldType JSON-LD")
        } else {
            $shouldReplaceIdx = -1
            $foundCustom = $false
            for ($i = 0; $i -lt $ldMatches.Count; $i++) {
                $rawJson = $html.Substring($ldMatches[$i].Groups[1].Index, $ldMatches[$i].Groups[1].Length).Trim()
                try {
                    $parsed = $rawJson | ConvertFrom-Json
                } catch {
                    $warnings.Add('Existing JSON-LD could not be parsed; left untouched.')
                    $foundCustom = $true
                    continue
                }
                $propNames = @($parsed.PSObject.Properties.Name)
                $parsedUrl = if ($propNames -contains 'url') { [string]$parsed.url } else { '' }
                $isBareWebSite = (
                    ($propNames -notcontains '@graph') -and
                    ($propNames -contains '@type') -and
                    ($parsed.'@type' -eq 'WebSite') -and
                    (Test-IsHomepageUrl -Url $parsedUrl)
                )
                $isHomepageGraph = (
                    ($propNames -contains '@graph') -and
                    ($rawJson -match '(?i)#waresoft' -or $rawJson -match '(?i)XP Smoker Pro')
                )
                if ($isBareWebSite) {
                    $shouldReplaceIdx = $i
                } elseif ($isHomepageGraph) {
                    if ($ReplaceHomepageGraph) {
                        $shouldReplaceIdx = $i
                    } else {
                        $warnings.Add('Contains homepage 13-node JSON-LD @graph; re-run with -ReplaceHomepageGraph to replace it.')
                        $foundCustom = $true
                    }
                } else {
                    $foundCustom = $true
                }
            }

            if ($shouldReplaceIdx -ge 0 -and -not $foundCustom) {
                $m = $ldMatches[$shouldReplaceIdx]
                $html = Replace-Span -Source $html -Start $m.Index -Length $m.Length -Replacement $newLdBlock.TrimStart()
                $changes.Add("Replaced homepage JSON-LD with $ldType JSON-LD")
            }
        }
    }

    # --- Apply queued <head> insertions ---
    if ($toInsertHeadTop.Count -gt 0) {
        $span = Get-HeadSpan -Html $html
        $block = $eol + ($toInsertHeadTop -join $eol)
        $html = $html.Substring(0, $span.OpenEnd) + $block + $html.Substring($span.OpenEnd)
    }
    if ($toInsertHeadEnd.Count -gt 0) {
        $span = Get-HeadSpan -Html $html
        $block = ($toInsertHeadEnd -join $eol) + $eol
        $beforeClose = $html.Substring(0, $span.CloseStart)
        if ($beforeClose.Length -gt 0 -and -not $beforeClose.EndsWith("`n")) {
            $block = $eol + $block
        }
        $html = $beforeClose + $block + $html.Substring($span.CloseStart)
    }

    # --- 7. Header Archive link & Footer ownership note (optional; skip on 404.html) ---
    if (-not $SkipHeaderFooter -and $pageType -ne 'error') {
        $hasLocalArchiveId = [regex]::IsMatch((Get-MaskedHtml -Html $html), '(?is)\bid\s*=\s*(?:"waresoft-archive"|''waresoft-archive''|waresoft-archive(?:\s|>))')

        if (-not $hasLocalArchiveId) {
            $maskedBody = Get-MaskedHtml -Html $html
            $aMatches = [regex]::Matches($maskedBody, '(?is)<a\b(?:[^>"'']|"[^"]*"|''[^'']*'')*>')
            $rewroteCount = 0
            for ($i = $aMatches.Count - 1; $i -ge 0; $i--) {
                $am = $aMatches[$i]
                $realA = $html.Substring($am.Index, $am.Length)
                $hrefVal = Get-TagAttributeValue -Tag $realA -AttrName 'href'
                if ($null -ne $hrefVal -and ($hrefVal.Trim().ToLowerInvariant() -eq '#waresoft-archive')) {
                    $newA = Set-TagAttributeValue -Tag $realA -AttrName 'href' -NewValue '/#waresoft-archive'
                    $html = Replace-Span -Source $html -Start $am.Index -Length $am.Length -Replacement $newA
                    $rewroteCount++
                }
            }
            if ($rewroteCount -gt 0) {
                $changes.Add("Rewrote $rewroteCount bare #waresoft-archive link(s) to /#waresoft-archive")
            }
        }

        $maskedBody = Get-MaskedHtml -Html $html
        $hdrMatch = [regex]::Match($maskedBody, '(?is)<header\b(?:[^>"'']|"[^"]*"|''[^'']*'')*>[\s\S]*?</header\s*>')
        if ($hdrMatch.Success) {
            $hdrMasked = $maskedBody.Substring($hdrMatch.Index, $hdrMatch.Length)
            $hdrReal = $html.Substring($hdrMatch.Index, $hdrMatch.Length)
            if ($hdrMasked -notmatch '(?i)#waresoft-archive') {
                $haOpen = [regex]::Match($hdrMasked, '(?is)<div\b(?:[^>"'']|"[^"]*"|''[^'']*'')*\bclass\s*=\s*(?:"[^"]*\bheader-actions\b[^"]*"|''[^'']*\bheader-actions\b[^'']*'')(?:[^>"'']|"[^"]*"|''[^'']*'')*>')
                if ($haOpen.Success) {
                    $haStart = $haOpen.Index + $haOpen.Length
                    $haClose = [regex]::Match($hdrMasked.Substring($haStart), '(?is)</div\s*>')
                    if ($haClose.Success) {
                        $haInnerMasked = $hdrMasked.Substring($haStart, $haClose.Index)
                        $articlesLink = [regex]::Match($haInnerMasked, '(?is)<a\b(?:[^>"'']|"[^"]*"|''[^'']*'')*>\s*Articles\s*</a\s*>')
                        $insertAt = if ($articlesLink.Success) {
                            $hdrMatch.Index + $haStart + $articlesLink.Index + $articlesLink.Length
                        } else {
                            $hdrMatch.Index + $haStart
                        }
                        if ($haInnerMasked.Contains("`n")) {
                            $lineIndent = '          '
                            $liMatch = [regex]::Match($hdrReal.Substring($haStart, $haClose.Index), '(?m)^([ \t]+)<a\b')
                            if ($liMatch.Success) { $lineIndent = $liMatch.Groups[1].Value }
                            $html = $html.Substring(0, $insertAt) + $eol + $lineIndent + $ArchiveLinkHtml + $html.Substring($insertAt)
                        } else {
                            $sep = if ($articlesLink.Success) { ' ' } else { '' }
                            $html = $html.Substring(0, $insertAt) + $sep + $ArchiveLinkHtml + $html.Substring($insertAt)
                        }
                        $changes.Add('Added Archive link (/#waresoft-archive) in <header>')
                    }
                }
            }
        }

        $maskedBody = Get-MaskedHtml -Html $html
        $ftrMatch = [regex]::Match($maskedBody, '(?is)<footer\b(?:[^>"'']|"[^"]*"|''[^'']*'')*>[\s\S]*?</footer\s*>')
        if ($ftrMatch.Success) {
            $ftrMasked = $maskedBody.Substring($ftrMatch.Index, $ftrMatch.Length)
            $ftrReal = $html.Substring($ftrMatch.Index, $ftrMatch.Length)
            if ($ftrMasked -notmatch '(?i)xp-smoker\.com') {
                $verifyLine = [regex]::Match($ftrMasked, '(?im)^([ \t]*)<span>\s*Verify downloads locally with PowerShell <code>Get-FileHash</code>\.\s*</span>')
                if ($verifyLine.Success) {
                    $insertAt = $ftrMatch.Index + $verifyLine.Index + $verifyLine.Length
                    $html = $html.Substring(0, $insertAt) + $eol + $verifyLine.Groups[1].Value + $FooterNoteSpan + $html.Substring($insertAt)
                    $changes.Add('Added xp-smoker.com ownership note in <footer>')
                } else {
                    $colDivOpen = [regex]::Match($ftrMasked, '(?is)<div\b(?:[^>"'']|"[^"]*"|''[^'']*'')*flex-direction\s*:\s*column(?:[^>"'']|"[^"]*"|''[^'']*'')*>')
                    if ($colDivOpen.Success) {
                        $afterOpen = $colDivOpen.Index + $colDivOpen.Length
                        $colClose = [regex]::Match($ftrMasked.Substring($afterOpen), '(?is)</div\s*>')
                        if ($colClose.Success) {
                            $colInnerReal = $ftrReal.Substring($afterOpen, $colClose.Index)
                            $spanIndent = '        '
                            $siMatch = [regex]::Match($colInnerReal, '(?m)^([ \t]+)<(?:span|p|a)\b')
                            if ($siMatch.Success) { $spanIndent = $siMatch.Groups[1].Value }
                            $insertAt = $ftrMatch.Index + $afterOpen + $colClose.Index
                            $beforeColClose = $html.Substring(0, $insertAt)
                            $prefix = if ($beforeColClose.EndsWith("`n")) { '' } else { $eol }
                            $closeIndent = if ($spanIndent.Length -ge 2) { $spanIndent.Substring(0, $spanIndent.Length - 2) } else { '' }
                            $html = $beforeColClose + $prefix + $spanIndent + $FooterNoteSpan + $eol + $closeIndent + $html.Substring($insertAt)
                            $changes.Add('Added xp-smoker.com ownership note in <footer>')
                        }
                    } else {
                        $ftrClose = [regex]::Match($ftrMasked, '(?is)</footer\s*>')
                        if ($ftrClose.Success) {
                            $ftrIndent = '  '
                            $fiMatch = [regex]::Match($ftrReal, '(?m)^([ \t]+)<div\b')
                            if ($fiMatch.Success) { $ftrIndent = $fiMatch.Groups[1].Value }
                            $noteDiv = $ftrIndent + '<div class="wrap" style="margin-top:8px; font-size:0.79rem; color:var(--muted);">' + $FooterNoteText + '</div>' + $eol
                            $insertAt = $ftrMatch.Index + $ftrClose.Index
                            $beforeFtrClose = $html.Substring(0, $insertAt)
                            $prefix = if ($beforeFtrClose.EndsWith("`n")) { '' } else { $eol }
                            $html = $beforeFtrClose + $prefix + $noteDiv + $html.Substring($insertAt)
                            $changes.Add('Added xp-smoker.com ownership note in <footer>')
                        }
                    }
                }
            }
        }
    }

    foreach ($w in $warnings) {
        Write-Host "[WARN] $relPath - $w" -ForegroundColor Yellow
        $warningCount++
    }

    if ($html -ceq $origHtml -or $changes.Count -eq 0) {
        Write-Host "[OK]   $relPath (no changes needed)"
        $unchangedCount++
        continue
    }

    $plannedCount++
    Write-Host "[PLAN] $relPath ($pageType, $($changes.Count) change(s))" -ForegroundColor Cyan
    foreach ($c in $changes) {
        Write-Host "       + $c"
    }

    if ($PSCmdlet.ShouldProcess($file.FullName, "Update HTML headers ($($changes.Count) change(s))")) {
        Write-Utf8File -Path $file.FullName -Text $html -HasBom $encInfo.HasBom
        $updatedCount++
    }
}

Write-Host ""
if ($WhatIfPreference) {
    Write-Host ("Dry run complete (-WhatIf). Would update: {0} | Unchanged: {1} | Skipped: {2} | Warnings: {3}" -f $plannedCount, $unchangedCount, $skippedCount, $warningCount) -ForegroundColor Yellow
    Write-Host "Re-run without -WhatIf to write changes." -ForegroundColor Yellow
} else {
    Write-Host ("Done. Updated: {0} | Unchanged: {1} | Skipped: {2} | Warnings: {3}" -f $updatedCount, $unchangedCount, $skippedCount, $warningCount)
}
