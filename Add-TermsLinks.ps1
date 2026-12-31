[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$SiteRoot = '.\site',
    [string]$BaseUrl  = 'https://xpsmoker.com',
    [string]$TermsHref  = '/terms/',
    [string]$TermsLabel = 'Terms of Service',
    [string]$LastMod  = (Get-Date -Format 'yyyy-MM-dd')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $SiteRoot -PathType Container)) {
    throw "Site directory not found: '$SiteRoot'. Pass -SiteRoot with your site folder path."
}

$resolvedRoot = (Resolve-Path -LiteralPath $SiteRoot).ProviderPath
$utf8NoBom    = [System.Text.UTF8Encoding]::new($false)
$middot       = [char]0x00B7

$termsPathCheck = Join-Path $resolvedRoot 'terms\index.html'
if (-not (Test-Path -LiteralPath $termsPathCheck -PathType Leaf)) {
    Write-Warning "terms\index.html not found at '$termsPathCheck' yet. Remember to save it before deploying."
}

$hrefEscaped      = [regex]::Escape($TermsHref.TrimEnd('/'))
$termsLinkPattern = "(?i)<a\b[^>]*href=[""']$hrefEscaped/?[""']"
$footerPattern    = '(?is)<footer\b[^>]*>.*?</footer>'
$privacyPattern   = '(?i)(<a\b[^>]*href=[""'']/privacy/?[""''][^>]*>[^<]*</a>)'
$safeHref         = $TermsHref -replace '\$', '$$'
$safeLabel        = $TermsLabel -replace '\$', '$$'
$replacement      = '$1 ' + $middot + ' <a href="' + $safeHref + '">' + $safeLabel + '</a>'

# 1. Update footer links in all HTML pages
$updatedPages = 0
$skippedPages = 0
$warnPages    = 0

$htmlFiles = Get-ChildItem -LiteralPath $resolvedRoot -Filter '*.html' -Recurse -File
foreach ($file in $htmlFiles) {
    $relPath = $file.FullName.Substring($resolvedRoot.Length).TrimStart('\', '/')
    $content = [System.IO.File]::ReadAllText($file.FullName, $utf8NoBom)

    $footerMatch = [regex]::Match($content, $footerPattern)
    if (-not $footerMatch.Success) {
        Write-Warning "[$relPath] No <footer> block found — skipped."
        $warnPages++
        continue
    }

    $footerHtml = $footerMatch.Value
    if ($footerHtml -match $termsLinkPattern) {
        Write-Verbose "[$relPath] Footer already links to $TermsHref — skipped."
        $skippedPages++
        continue
    }

    if ($footerHtml -notmatch $privacyPattern) {
        Write-Warning "[$relPath] No /privacy/ link found inside <footer> — skipped."
        $warnPages++
        continue
    }

    $updatedFooter = [regex]::Replace($footerHtml, $privacyPattern, $replacement)
    $updatedHtml   = $content.Substring(0, $footerMatch.Index) +
                     $updatedFooter +
                     $content.Substring($footerMatch.Index + $footerMatch.Length)

    if ($PSCmdlet.ShouldProcess($relPath, "Add '$TermsLabel' link ($TermsHref) after Privacy Policy in <footer>")) {
        [System.IO.File]::WriteAllText($file.FullName, $updatedHtml, $utf8NoBom)
    }
    $updatedPages++
}

# 2. Update sitemap.xml
$sitemapPath   = Join-Path $resolvedRoot 'sitemap.xml'
$sitemapStatus = 'Missing'

if (Test-Path -LiteralPath $sitemapPath -PathType Leaf) {
    $sitemapText  = [System.IO.File]::ReadAllText($sitemapPath, $utf8NoBom)
    $termsFullUrl = $BaseUrl.TrimEnd('/') + '/' + $TermsHref.TrimStart('/')
    $urlEscaped   = [regex]::Escape($termsFullUrl.TrimEnd('/'))

    if ($sitemapText -match "(?i)<loc>\s*$urlEscaped/?\s*</loc>") {
        Write-Verbose "[sitemap.xml] Already contains $termsFullUrl — skipped."
        $sitemapStatus = 'Already present'
    }
    else {
        $closeIdx = $sitemapText.LastIndexOf('</urlset>', [System.StringComparison]::OrdinalIgnoreCase)
        if ($closeIdx -lt 0) {
            throw "sitemap.xml does not contain a closing </urlset> tag."
        }

        $nl     = if ($sitemapText -match "`r`n") { "`r`n" } else { "`n" }
        $indent = '  '
        if ($sitemapText -match '(?m)^([ \t]+)<url>') {
            $indent = $Matches[1]
        }
        $childIndent = $indent + '  '

        $lines = [System.Collections.Generic.List[string]]::new()
        $lines.Add("$indent<url>")
        $lines.Add("$childIndent<loc>$termsFullUrl</loc>")
        $lines.Add("$childIndent<lastmod>$LastMod</lastmod>")
        if ($sitemapText -match '<changefreq>') {
            $lines.Add("$childIndent<changefreq>yearly</changefreq>")
        }
        if ($sitemapText -match '<priority>') {
            $lines.Add("$childIndent<priority>0.3</priority>")
        }
        $lines.Add("$indent</url>")

        $before = $sitemapText.Substring(0, $closeIdx)
        if ($before.Length -gt 0 -and -not $before.EndsWith("`n")) {
            $before += $nl
        }
        $entry          = ($lines -join $nl) + $nl
        $updatedSitemap = $before + $entry + $sitemapText.Substring($closeIdx)

        # Validate XML before writing
        [void]([xml]$updatedSitemap)

        if ($PSCmdlet.ShouldProcess('sitemap.xml', "Add <url> entry for $termsFullUrl (lastmod $LastMod)")) {
            [System.IO.File]::WriteAllText($sitemapPath, $updatedSitemap, $utf8NoBom)
        }
        $sitemapStatus = 'Updated'
    }
}
else {
    Write-Warning "sitemap.xml not found at '$sitemapPath'."
}

Write-Host ""
Write-Host "HTML pages updated: $updatedPages | skipped (already linked): $skippedPages | warnings: $warnPages"
Write-Host "sitemap.xml: $sitemapStatus"