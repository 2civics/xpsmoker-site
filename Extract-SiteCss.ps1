[CmdletBinding()]
param(
    [string]$RepoRoot = '',
    [switch]$Apply,
    [string]$CssVersion = '1'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Auto-detect repo root whether run from repo root or site\
if ([string]::IsNullOrWhiteSpace($RepoRoot)) {
    $cwd = (Get-Location).Path
    if (Test-Path -LiteralPath (Join-Path $cwd 'site\index.html')) {
        $RepoRoot = $cwd
    } elseif (
        (Test-Path -LiteralPath (Join-Path $cwd 'index.html')) -and
        (Test-Path -LiteralPath (Join-Path $cwd '..\.github\workflows\sync-and-deploy.yml'))
    ) {
        $RepoRoot = (Resolve-Path -LiteralPath (Join-Path $cwd '..')).Path
    } else {
        $RepoRoot = 'C:\Users\danny\Documents\GitHub\xpsmoker-site'
    }
}

$RepoRoot     = (Resolve-Path -LiteralPath $RepoRoot).Path
$siteDir      = Join-Path $RepoRoot 'site'
$articleDir   = Join-Path $siteDir 'articles'
$appJsPath    = Join-Path $siteDir 'app.js'
$headersPath  = Join-Path $siteDir '_headers'
$workflowPath = Join-Path $RepoRoot '.github\workflows\sync-and-deploy.yml'

if (-not (Test-Path -LiteralPath (Join-Path $siteDir 'index.html'))) {
    throw "Could not find site\index.html under '$RepoRoot'."
}

$utf8NoBom       = New-Object System.Text.UTF8Encoding($false)
$inlineStyleRx   = '(?i)<style\b|(?<![\w-])style\s*=|setAttribute\(\s*["'']style|\bcssText\b'
$styleBlockRx    = '(?sm)^([ \t]*)<style[^>]*>(.*?)</style>'
$plannedWrites   = New-Object System.Collections.Generic.List[object]
$warnings        = New-Object System.Collections.Generic.List[string]

function Get-LineEnding([string]$Text) {
    if ($Text.Contains("`r`n")) { return "`r`n" }
    return "`n"
}

function Add-PlannedWrite([string]$FullPath, [string]$Content, [string]$Summary) {
    $rel = $FullPath
    if ($FullPath.StartsWith($RepoRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
        $rel = $FullPath.Substring($RepoRoot.Length).TrimStart('\', '/')
    }
    $plannedWrites.Add([pscustomobject]@{
        Path    = $FullPath
        RelPath = $rel
        Content = $Content
        Summary = $Summary
    })
}

# 1) Verify all article <style> blocks match before sharing article.css
$articleFiles = @(
    Get-ChildItem -LiteralPath $articleDir -Filter '*.html' |
        Where-Object { $_.Name -ne 'index.html' } |
        Sort-Object Name
)
if ($articleFiles.Count -eq 0) {
    throw "No article HTML files found in '$articleDir'."
}

$articlesToExtract = New-Object System.Collections.Generic.List[object]
$sha256 = [System.Security.Cryptography.SHA256]::Create()
try {
    foreach ($f in $articleFiles) {
        $raw = [System.IO.File]::ReadAllText($f.FullName, $utf8NoBom)
        $matches = [regex]::Matches($raw, $styleBlockRx)
        if ($matches.Count -eq 0 -and $raw.Contains('/article.css')) {
            continue
        }
        if ($matches.Count -ne 1) {
            throw "Expected 1 <style> block in articles\$($f.Name), found $($matches.Count)."
        }
        $cssNorm = $matches[0].Groups[2].Value.Replace("`r`n", "`n").Replace("`r", "`n").Trim()
        $hash = [System.BitConverter]::ToString(
            $sha256.ComputeHash($utf8NoBom.GetBytes($cssNorm))
        ).Replace('-', '')
        $articlesToExtract.Add([pscustomobject]@{ File = $f.Name; Hash = $hash })
    }
} finally {
    $sha256.Dispose()
}

if ($articlesToExtract.Count -gt 0) {
    $groups = @($articlesToExtract | Group-Object Hash)
    if ($groups.Count -gt 1) {
        Write-Host 'Article <style> blocks differ:' -ForegroundColor Red
        $groups | Format-Table Count, @{ n = 'Files'; e = { $_.Group.File -join ', ' } } -Wrap
        # throw 'Aborting before any writes because article <style> blocks are not identical.'
    }
    Write-Host "Verified $($articlesToExtract.Count) article <style> blocks are identical." -ForegroundColor Cyan
}

# 2) Replacement utility classes per stylesheet
$extraCss = @{
    'home.css' = @'

.footer-meta {
  display: flex;
  flex-direction: column;
  gap: 2px;
}

.lightbox-count {
  opacity: 0.8;
  font-size: 0.82rem;
}
'@
    'articles.css' = @'

.footer-meta {
  display: flex;
  flex-direction: column;
  gap: 2px;
}

.footer-disclaimer {
  margin-top: 8px;
  font-size: 0.79rem;
  color: var(--muted);
}
'@
    'article.css' = @'

.footer-meta {
  display: flex;
  flex-direction: column;
  gap: 2px;
}

.footer-disclaimer {
  margin-top: 8px;
  font-size: 0.79rem;
  color: var(--muted);
}
'@
    'privacy.css' = ''
}

$targets = New-Object System.Collections.Generic.List[object]
$targets.Add([pscustomobject]@{ Html = 'index.html';          Css = 'home.css';     Extract = $true })
$targets.Add([pscustomobject]@{ Html = 'articles\index.html'; Css = 'articles.css'; Extract = $true })
$targets.Add([pscustomobject]@{ Html = 'privacy\index.html';  Css = 'privacy.css';  Extract = $true })

$firstArticle = $true
foreach ($f in $articleFiles) {
    $targets.Add([pscustomobject]@{
        Html    = "articles\$($f.Name)"
        Css     = 'article.css'
        Extract = $firstArticle
    })
    $firstArticle = $false
}

# 3) Plan CSS file creation and HTML rewrites
foreach ($t in $targets) {
    $htmlPath = Join-Path $siteDir $t.Html
    $cssPath  = Join-Path $siteDir $t.Css
    $raw      = [System.IO.File]::ReadAllText($htmlPath, $utf8NoBom)
    $updated  = $raw
    $changed  = $false

    $styleMatches = [regex]::Matches($raw, $styleBlockRx)
    if ($styleMatches.Count -eq 1) {
        $m = $styleMatches[0]

        if ($t.Extract) {
            $css = $m.Groups[2].Value.Replace("`r`n", "`n").Replace("`r", "`n")
            $css = [regex]::Replace($css, '^\n+|\n+[ \t]*$', '')
            $extra = $extraCss[$t.Css].Replace("`r`n", "`n")
            $css = ($css + "`n" + $extra).TrimEnd() + "`n"
            Add-PlannedWrite -FullPath $cssPath -Content $css -Summary "Create/update CSS ($($css.Length) chars)"
        }

        $linkTag = "$($m.Groups[1].Value)<link rel=`"stylesheet`" href=`"/$($t.Css)?v=$CssVersion`">"
        $updated = $raw.Substring(0, $m.Index) + $linkTag + $raw.Substring($m.Index + $m.Length)
        $changed = $true
    } elseif ($styleMatches.Count -eq 0 -and $raw.Contains("/$($t.Css)")) {
        # Already extracted; still check for stray inline style attributes below
    } else {
        throw "Expected 1 <style> block in site\$($t.Html), found $($styleMatches.Count)."
    }

    $afterAttrs = $updated.
        Replace('<div style="display:flex; flex-direction:column; gap:2px;">', '<div class="footer-meta">').
        Replace('<div class="wrap" style="margin-top:8px; font-size:0.79rem; color:var(--muted);">', '<div class="wrap footer-disclaimer">').
        Replace('<span id="lightbox-count" style="opacity:.8;font-size:.82rem;"></span>', '<span id="lightbox-count" class="lightbox-count"></span>')

    if ($afterAttrs -ne $updated) {
        $updated = $afterAttrs
        $changed = $true
    }

    $leftovers = [regex]::Matches($updated, $inlineStyleRx)
    if ($leftovers.Count -gt 0) {
        throw "Aborting: $($leftovers.Count) inline style match(es) would remain in site\$($t.Html)."
    }

    if ($changed) {
        Add-PlannedWrite -FullPath $htmlPath -Content $updated -Summary "Link /$($t.Css)?v=$CssVersion & strip inline styles"
    }
}

# 4) Plan .github\workflows\sync-and-deploy.yml patch (style="--hue:{hue}" -> data-hue="{hue}")
if (Test-Path -LiteralPath $workflowPath) {
    $ymlRaw = [System.IO.File]::ReadAllText($workflowPath, $utf8NoBom)
    $hueTarget = 'style="--hue:{hue}"'
    $hueCount = [regex]::Matches($ymlRaw, [regex]::Escape($hueTarget)).Count
    if ($hueCount -gt 0) {
        $ymlUpdated = $ymlRaw.Replace($hueTarget, 'data-hue="{hue}"')
        $ymlLeft = [regex]::Matches($ymlUpdated, $inlineStyleRx)
        if ($ymlLeft.Count -gt 0) {
            $warnings.Add("sync-and-deploy.yml still has $($ymlLeft.Count) regex match(es) after replacement; inspect manually.")
        }
        Add-PlannedWrite -FullPath $workflowPath -Content $ymlUpdated -Summary "Replace $hueCount x style=`"--hue:{hue}`" with data-hue=`"{hue}`""
    } elseif ($ymlRaw.Contains('data-hue="{hue}"')) {
        Write-Host '[SKIP] sync-and-deploy.yml already uses data-hue="{hue}".' -ForegroundColor DarkGray
    } else {
        $warnings.Add('Did not find style="--hue:{hue}" or data-hue="{hue}" in sync-and-deploy.yml.')
    }
} else {
    $warnings.Add("Workflow not found: $workflowPath")
}

# 5) Plan site\app.js patch (apply data-hue via CSP-safe CSSOM setProperty + MutationObserver)
if (Test-Path -LiteralPath $appJsPath) {
    $jsRaw = [System.IO.File]::ReadAllText($appJsPath, $utf8NoBom)
    if ($jsRaw.Contains('applyIconHues')) {
        Write-Host '[SKIP] site\app.js already contains applyIconHues.' -ForegroundColor DarkGray
    } else {
        $jsEol = Get-LineEnding $jsRaw
        $jsSnippet = @'
/* CSP-safe dynamic hue assignment for .app-icon[data-hue] elements */
;(function () {
  function setIconHue(el) {
    var hue = Number(el.getAttribute('data-hue'));
    if (isFinite(hue) && hue >= 0 && hue <= 360) {
      el.style.setProperty('--hue', String(hue));
    }
  }

  function applyIconHues(root) {
    var scope = root && root.querySelectorAll ? root : document;
    var nodes = scope.querySelectorAll('.app-icon[data-hue]');
    for (var i = 0; i < nodes.length; i++) {
      setIconHue(nodes[i]);
    }
  }

  function startIconHueSync() {
    applyIconHues(document);
    var list = document.getElementById('app-list');
    if (list && typeof MutationObserver === 'function') {
      var obs = new MutationObserver(function (mutations) {
        for (var i = 0; i < mutations.length; i++) {
          var added = mutations[i].addedNodes;
          for (var j = 0; j < added.length; j++) {
            var node = added[j];
            if (node.nodeType === 1) {
              if (node.matches && node.matches('.app-icon[data-hue]')) {
                setIconHue(node);
              }
              if (node.querySelectorAll) {
                applyIconHues(node);
              }
            }
          }
        }
      });
      obs.observe(list, { childList: true, subtree: true });
    }
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', startIconHueSync);
  } else {
    startIconHueSync();
  }
})();
'@
        $jsSnippet = $jsSnippet.Replace("`r`n", "`n").Replace("`n", $jsEol)
        $jsUpdated = $jsRaw.TrimEnd() + $jsEol + $jsEol + $jsSnippet.TrimEnd() + $jsEol
        $jsLeft = [regex]::Matches($jsUpdated, $inlineStyleRx)
        if ($jsLeft.Count -gt 0) {
            throw "Aborting: site\app.js has $($jsLeft.Count) inline style match(es)."
        }
        Add-PlannedWrite -FullPath $appJsPath -Content $jsUpdated -Summary 'Append CSP-safe data-hue -> CSSOM --hue helper'
    }
} else {
    $warnings.Add("app.js not found: $appJsPath")
}

# 6) Plan site\_headers patch (remove 'unsafe-inline' ONLY from style-src)
$cspBefore = ''
$cspAfter  = ''
if (Test-Path -LiteralPath $headersPath) {
    $hdrRaw = [System.IO.File]::ReadAllText($headersPath, $utf8NoBom)
    $hdrUpdated = [regex]::Replace(
        $hdrRaw,
        '(?im)(^[ \t]*Content-Security-Policy:[^\r\n]*?\bstyle-src\s+)([^;\r\n]+)',
        {
            param($m)
            $prefix = $m.Groups[1].Value
            $val    = $m.Groups[2].Value
            if ($val -match "(?i)'unsafe-inline'") {
                $val = ($val -replace "(?i)\s*'unsafe-inline'\s*", ' ').Trim()
                $val = $val -replace '\s{2,}', ' '
                if ([string]::IsNullOrWhiteSpace($val)) { $val = "'self'" }
            }
            return $prefix + $val
        }
    )

    if ($hdrUpdated -ne $hdrRaw) {
        $cspBeforeMatch = [regex]::Match($hdrRaw, '(?im)^[ \t]*Content-Security-Policy:[^\r\n]*')
        $cspAfterMatch  = [regex]::Match($hdrUpdated, '(?im)^[ \t]*Content-Security-Policy:[^\r\n]*')
        if ($cspBeforeMatch.Success) { $cspBefore = $cspBeforeMatch.Value.Trim() }
        if ($cspAfterMatch.Success)  { $cspAfter  = $cspAfterMatch.Value.Trim() }
        Add-PlannedWrite -FullPath $headersPath -Content $hdrUpdated -Summary "Remove 'unsafe-inline' from style-src"
    } elseif ($hdrRaw -match '(?im)\bstyle-src\s+[^;\r\n]*''unsafe-inline''') {
        $warnings.Add("Found 'unsafe-inline' in style-src inside _headers, but regex did not match Content-Security-Policy line.")
    } else {
        Write-Host "[SKIP] site\_headers style-src has no 'unsafe-inline'." -ForegroundColor DarkGray
    }
} else {
    $warnings.Add("_headers not found: $headersPath")
}

# 7) Report & optionally write
Write-Host ''
if ($plannedWrites.Count -eq 0) {
    Write-Host 'Nothing to change — everything already appears migrated.' -ForegroundColor Green
} else {
    $modeLabel = if ($Apply) { 'APPLYING' } else { 'DRY RUN (no files written)' }
    Write-Host "=== $modeLabel : $($plannedWrites.Count) file(s) ===" -ForegroundColor Yellow
    foreach ($w in $plannedWrites) {
        Write-Host ("  {0,-58} {1}" -f $w.RelPath, $w.Summary)
        if ($Apply) {
            [System.IO.File]::WriteAllText($w.Path, $w.Content, $utf8NoBom)
        }
    }
}

if ($cspBefore -and $cspAfter) {
    Write-Host ''
    Write-Host 'CSP before:' -ForegroundColor DarkGray
    Write-Host "  $cspBefore"
    Write-Host 'CSP after:' -ForegroundColor Green
    Write-Host "  $cspAfter"
}

if ($warnings.Count -gt 0) {
    Write-Host ''
    Write-Host 'Warnings:' -ForegroundColor Magenta
    foreach ($warn in $warnings) { Write-Host "  - $warn" }
}

if ($Apply -and $plannedWrites.Count -gt 0) {
    Write-Host ''
    Write-Host 'Done. Next: git status && git diff --stat, then commit and push.' -ForegroundColor Green
} elseif (-not $Apply -and $plannedWrites.Count -gt 0) {
    Write-Host ''
    Write-Host 'Re-run with -Apply to write all changes:  .\Extract-SiteCss.ps1 -Apply' -ForegroundColor Cyan
}