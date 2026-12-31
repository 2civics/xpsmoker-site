<#
.SYNOPSIS
    Wires X, Facebook, LinkedIn, and Copy link sharing across xpsmoker-site articles
    (right-aligned icon bar beside read time) and current program cards (Share popover
    beside GitHub links in both sync-and-deploy.yml SSR and site/app.js), and validates
    or generates per-article Open Graph cover images.
.PARAMETER GenerateOgJpg
    Optional. If ImageMagick ('magick') or Python Pillow ('PIL') is installed, creates
    1200x630 JPG OG cards (*-og.jpg) centered on #080d17 for every article cover and
    wires them into og:image / twitter:image without changing in-page wide banners.
.PARAMETER SkipCssVersionBump
    Keep /site.css?v=1 instead of bumping to ?v=2.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$RepoRoot = '.',
    [string]$SiteUrl = 'https://xpsmoker.com',
    [string]$XHandle = '2civicswaresoft',
    [string]$CssVersion = '2',
    [switch]$GenerateOgJpg,
    [switch]$SkipCssVersionBump
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$RootFull = (Resolve-Path -LiteralPath $RepoRoot).Path.TrimEnd('\', '/')
$SiteDir = Join-Path $RootFull 'site'
$WorkflowPath = Join-Path $RootFull '.github\workflows\sync-and-deploy.yml'
$AppJsPath = Join-Path $SiteDir 'app.js'
$SiteCssPath = Join-Path $SiteDir 'site.css'
$ShareJsPath = Join-Path $SiteDir 'share.js'
$HomeHtmlPath = Join-Path $SiteDir 'index.html'
$ArticlesDir = Join-Path $SiteDir 'articles'
$ArticlesIndexPath = Join-Path $ArticlesDir 'index.html'
$PrivacyHtmlPath = Join-Path $SiteDir 'privacy\index.html'
$SiteUrlClean = $SiteUrl.TrimEnd('/')
$XHandleClean = $XHandle.TrimStart('@')

foreach ($req in @($WorkflowPath, $AppJsPath, $SiteCssPath, $HomeHtmlPath, $ArticlesDir)) {
    if (-not (Test-Path -LiteralPath $req)) {
        throw "Required repo path missing: $req"
    }
}

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
function Read-FileInfoText {
    param([string]$Path)
    $raw = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
    $eol = if ($raw.Contains("`r`n")) { "`r`n" } else { "`n" }
    return [pscustomobject]@{ Text = $raw; Eol = $eol }
}

function Set-Eol {
    param([string]$Text, [string]$Eol)
    return ($Text -replace "`r`n", "`n" -replace "`r", "`n" -replace "`n", $Eol)
}

function Save-TextFile {
    param(
        [string]$Path,
        [string]$NewText,
        [string]$OldText,
        [string]$Label
    )
    if ($NewText -ceq $OldText) {
        Write-Host "[SAME]    $Label" -ForegroundColor DarkGray
        return
    }
    if ($PSCmdlet.ShouldProcess($Path, "Write $Label")) {
        [System.IO.File]::WriteAllText($Path, $NewText, $Utf8NoBom)
        Write-Host "[UPDATED] $Label" -ForegroundColor Green
    }
}

function Replace-OnceExact {
    param(
        [string]$Content,
        [string]$Pattern,
        [string]$Replacement,
        [string]$ContextName
    )
    $rx = [regex]::new($Pattern)
    $matches = $rx.Matches($Content)
    if ($matches.Count -ne 1) {
        throw "Expected exactly 1 match for '$ContextName', found $($matches.Count). Aborting to avoid corrupting files."
    }
    return $rx.Replace($Content, { param($m) $Replacement }, 1)
}

function Get-HtmlText {
    param([string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return '' }
    $stripped = [regex]::Replace($Value, '<[^>]+>', '')
    $decoded = [System.Net.WebUtility]::HtmlDecode($stripped)
    return ($decoded -replace '\s+', ' ').Trim()
}

function Get-ImageInfo {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $len = $bytes.Length
    $w = 0
    $h = 0
    $fmt = ''

    # PNG
    if ($len -ge 24 -and $bytes[0] -eq 0x89 -and $bytes[1] -eq 0x50 -and
        $bytes[2] -eq 0x4E -and $bytes[3] -eq 0x47 -and
        $bytes[12] -eq 0x49 -and $bytes[13] -eq 0x48 -and
        $bytes[14] -eq 0x44 -and $bytes[15] -eq 0x52) {
        $w = ([int]$bytes[16] -shl 24) -bor ([int]$bytes[17] -shl 16) -bor ([int]$bytes[18] -shl 8) -bor [int]$bytes[19]
        $h = ([int]$bytes[20] -shl 24) -bor ([int]$bytes[21] -shl 16) -bor ([int]$bytes[22] -shl 8) -bor [int]$bytes[23]
        $fmt = 'png'
    }
    # GIF
    elseif ($len -ge 10 -and [System.Text.Encoding]::ASCII.GetString($bytes, 0, 3) -eq 'GIF') {
        $w = [int]$bytes[6] -bor ([int]$bytes[7] -shl 8)
        $h = [int]$bytes[8] -bor ([int]$bytes[9] -shl 8)
        $fmt = 'gif'
    }
    # JPEG
    elseif ($len -ge 4 -and $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xD8) {
        $i = 2
        while ($i -lt ($len - 8)) {
            if ($bytes[$i] -ne 0xFF) { $i++; continue }
            while ($i -lt $len -and $bytes[$i] -eq 0xFF) { $i++ }
            if ($i -ge $len) { break }
            $marker = $bytes[$i]; $i++
            if ($marker -eq 0xD9 -or $marker -eq 0xDA) { break }
            if ($marker -eq 0x01 -or ($marker -ge 0xD0 -and $marker -le 0xD7)) { continue }
            if (($i + 2) -gt $len) { break }
            $segLen = ([int]$bytes[$i] -shl 8) -bor [int]$bytes[$i + 1]
            if ($segLen -lt 2 -or ($i + $segLen) -gt $len) { break }
            if ($marker -in @(0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF)) {
                if (($i + 7) -le $len) {
                    $h = ([int]$bytes[$i + 3] -shl 8) -bor [int]$bytes[$i + 4]
                    $w = ([int]$bytes[$i + 5] -shl 8) -bor [int]$bytes[$i + 6]
                    $fmt = 'jpeg'
                }
                break
            }
            $i += $segLen
        }
    }
    # WebP
    elseif ($len -ge 25 -and
            [System.Text.Encoding]::ASCII.GetString($bytes, 0, 4) -eq 'RIFF' -and
            [System.Text.Encoding]::ASCII.GetString($bytes, 8, 4) -eq 'WEBP') {
        $chunk = [System.Text.Encoding]::ASCII.GetString($bytes, 12, 4)
        if ($chunk -eq 'VP8X' -and $len -ge 30) {
            $w = 1 + (([int]$bytes[24]) -bor ([int]$bytes[25] -shl 8) -bor ([int]$bytes[26] -shl 16))
            $h = 1 + (([int]$bytes[27]) -bor ([int]$bytes[28] -shl 8) -bor ([int]$bytes[29] -shl 16))
            $fmt = 'webp'
        }
        elseif ($chunk -eq 'VP8L' -and $bytes[20] -eq 0x2F) {
            $bits = [uint32]$bytes[21] -bor ([uint32]$bytes[22] -shl 8) -bor ([uint32]$bytes[23] -shl 16) -bor ([uint32]$bytes[24] -shl 24)
            $w = [int](($bits -band 0x3FFF) + 1)
            $h = [int]((($bits -shr 14) -band 0x3FFF) + 1)
            $fmt = 'webp'
        }
        elseif ($chunk -eq 'VP8 ' -and $len -ge 30 -and
                $bytes[23] -eq 0x9D -and $bytes[24] -eq 0x01 -and $bytes[25] -eq 0x2A) {
            $w = ([int]$bytes[26] -bor ([int]$bytes[27] -shl 8)) -band 0x3FFF
            $h = ([int]$bytes[28] -bor ([int]$bytes[29] -shl 8)) -band 0x3FFF
            $fmt = 'webp'
        }
    }

    $mime = switch ($fmt) {
        'jpeg' { 'image/jpeg' }
        'png'  { 'image/png' }
        'webp' { 'image/webp' }
        'gif'  { 'image/gif' }
        default { '' }
    }

    return [pscustomobject]@{
        Path   = $Path
        Width  = $w
        Height = $h
        Format = $fmt
        Mime   = $mime
        Bytes  = $len
    }
}

function Update-MetaTag {
    param([string]$Html, [string]$AttrName, [string]$AttrValue, [string]$NewContent)
    $escAttr = [regex]::Escape($AttrValue)
    $encContent = [System.Net.WebUtility]::HtmlEncode($NewContent)
    $p1 = "(?is)(<meta\b[^>]*\b$AttrName=[`"']$escAttr[`"'][^>]*\bcontent=[`"'])[^`"']*([`"'][^>]*>)"
    $p2 = "(?is)(<meta\b[^>]*\bcontent=[`"'])[^`"']*([`"'][^>]*\b$AttrName=[`"']$escAttr[`"'][^>]*>)"
    if ([regex]::IsMatch($Html, $p1)) {
        return ([regex]::new($p1)).Replace($Html, { param($m) "$($m.Groups[1].Value)$encContent$($m.Groups[2].Value)" }, 1)
    }
    if ([regex]::IsMatch($Html, $p2)) {
        return ([regex]::new($p2)).Replace($Html, { param($m) "$($m.Groups[1].Value)$encContent$($m.Groups[2].Value)" }, 1)
    }
    return $Html
}

function Add-ShareScriptTag {
    param([string]$Html, [string]$Eol)
    if ($Html -match '(?i)<script\b[^>]*\bsrc=["'']/share\.js(?:\?[^"'']*)?["'']') {
        return $Html
    }
    $rx = [regex]::new('(?i)</body>')
    if (-not $rx.IsMatch($Html)) {
        throw "No </body> tag found when injecting /share.js"
    }
    return $rx.Replace($Html, { param($m) "  <script src=`"/share.js`" defer></script>$Eol$($m.Value)" }, 1)
}

function Update-CssVersion {
    param([string]$Html)
    if ($SkipCssVersionBump) { return $Html }
    return [regex]::Replace($Html, '(/site\.css\?v=)\d+', { param($m) "$($m.Groups[1].Value)$CssVersion" })
}

function Test-InlineViolations {
    param([string]$Html, [string]$Label)
    $issues = New-Object 'System.Collections.Generic.List[string]'
    if ([regex]::IsMatch($Html, '(?is)<style\b')) {
        $issues.Add('inline <style> tag')
    }
    if ([regex]::IsMatch($Html, '(?is)<[^>]*\sstyle\s*=')) {
        $issues.Add('inline style= attribute')
    }
    if ([regex]::IsMatch($Html, '(?is)<[^>]*\son[a-z]+\s*=')) {
        $issues.Add('inline on*= handler')
    }
    foreach ($sm in [regex]::Matches($Html, '(?is)<script\b([^>]*)>(.*?)</script>')) {
        $attrs = $sm.Groups[1].Value
        $body = $sm.Groups[2].Value.Trim()
        if ($attrs -match '(?i)\bsrc\s*=') { continue }
        if ($attrs -match '(?i)\btype\s*=\s*["'']application/ld\+json["'']') { continue }
        if ($body.Length -gt 0) {
            $issues.Add('inline <script> block')
            break
        }
    }
    if ($issues.Count -gt 0) {
        Write-Host "[CSP-WARN] $Label -> $($issues -join ', ')" -ForegroundColor Yellow
        return $false
    }
    return $true
}

# Detect optional image converter for -GenerateOgJpg
$ImgTool = $null
$PyExe = $null
if (Get-Command 'python3' -ErrorAction SilentlyContinue) { $PyExe = 'python3' }
elseif (Get-Command 'python' -ErrorAction SilentlyContinue) { $PyExe = 'python' }

if ($GenerateOgJpg) {
    if (Get-Command 'magick' -ErrorAction SilentlyContinue) {
        $ImgTool = 'magick'
    } elseif ($PyExe) {
        $pilCheck = & $PyExe -c "import PIL.Image; print('ok')" 2>$null
        if ($pilCheck -eq 'ok') {
            $ImgTool = 'pillow'
        }
    }
    if (-not $ImgTool) {
        Write-Host "[WARN] -GenerateOgJpg requested, but neither ImageMagick ('magick') nor Python Pillow ('PIL') was found." -ForegroundColor Yellow
        Write-Host "       Install one (e.g. 'winget install ImageMagick.ImageMagick' or 'pip install pillow') and re-run with -GenerateOgJpg." -ForegroundColor Yellow
    } else {
        Write-Host "[INFO] OG JPG generator active using: $ImgTool" -ForegroundColor Cyan
    }
}

function ConvertTo-OgJpg {
    param([string]$SrcPath, [string]$DstPath)
    if ($PSCmdlet.ShouldProcess($DstPath, "Generate 1200x630 OG JPEG from $(Split-Path -Leaf $SrcPath)")) {
        if ($ImgTool -eq 'magick') {
            & magick $SrcPath -resize '1200x630>' -background '#080d17' -gravity center -extent '1200x630' -quality 88 -strip $DstPath
            if ($LASTEXITCODE -ne 0) { throw "ImageMagick failed on $SrcPath" }
        } elseif ($ImgTool -eq 'pillow') {
            $py = @'
import sys
from PIL import Image
src, dst = sys.argv[1], sys.argv[2]
im = Image.open(src).convert("RGB")
im.thumbnail((1200, 630), Image.Resampling.LANCZOS)
canvas = Image.new("RGB", (1200, 630), (8, 13, 23))
canvas.paste(im, ((1200 - im.width) // 2, (630 - im.height) // 2))
canvas.save(dst, "JPEG", quality=88, optimize=True)
'@
            & $PyExe -c $py $SrcPath $DstPath
            if ($LASTEXITCODE -ne 0) { throw "Pillow failed on $SrcPath" }
        }
        Write-Host "[OG-JPG]  Generated $(Split-Path -Leaf $DstPath) (1200x630)" -ForegroundColor Cyan
        return $true
    }
    return $false
}

# ---------------------------------------------------------------------------
# 1. Create site/share.js (100% external, zero inline styles, event delegation)
# ---------------------------------------------------------------------------
$shareJsContent = @'
(() => {
  "use strict";

  const copyTimers = new WeakMap();

  function getMenus() {
    return document.querySelectorAll(".share-menu");
  }

  function closeAllMenus(exceptMenu = null) {
    getMenus().forEach((menu) => {
      if (menu === exceptMenu) return;
      const pop = menu.querySelector(".share-popover");
      const toggle = menu.querySelector(".share-toggle");
      if (pop) {
        pop.hidden = true;
        pop.classList.remove("is-align-right");
      }
      if (toggle) toggle.setAttribute("aria-expanded", "false");
      const card = menu.closest(".card");
      if (card) card.classList.remove("is-share-open");
    });
  }

  function positionPopover(pop) {
    pop.classList.remove("is-align-right");
    const rect = pop.getBoundingClientRect();
    if (rect.right > window.innerWidth - 12) {
      pop.classList.add("is-align-right");
    }
  }

  async function copyUrl(btn, url) {
    let ok = false;
    try {
      if (navigator.clipboard && window.isSecureContext) {
        await navigator.clipboard.writeText(url);
        ok = true;
      } else {
        const ta = document.createElement("textarea");
        ta.value = url;
        ta.className = "sr-only";
        ta.setAttribute("readonly", "");
        document.body.appendChild(ta);
        ta.select();
        ok = document.execCommand("copy");
        ta.remove();
      }
    } catch {
      ok = false;
    }

    if (!ok) {
      window.prompt("Copy this link:", url);
      return;
    }

    const labelEl = btn.querySelector(".share-item-label");
    if (labelEl) {
      if (!btn.dataset.idleLabel) btn.dataset.idleLabel = labelEl.textContent || "Copy link";
      labelEl.textContent = "Copied";
    } else {
      if (!btn.dataset.idleAria) btn.dataset.idleAria = btn.getAttribute("aria-label") || "Copy link";
      if (!btn.dataset.idleTitle) btn.dataset.idleTitle = btn.getAttribute("title") || "Copy link";
      btn.setAttribute("aria-label", "Link copied");
      btn.setAttribute("title", "Link copied");
    }

    btn.classList.add("is-copied");
    window.clearTimeout(copyTimers.get(btn));
    const timer = window.setTimeout(() => {
      btn.classList.remove("is-copied");
      if (labelEl) {
        labelEl.textContent = btn.dataset.idleLabel || "Copy link";
      } else {
        btn.setAttribute("aria-label", btn.dataset.idleAria || "Copy link");
        btn.setAttribute("title", btn.dataset.idleTitle || "Copy link");
      }
    }, 1800);
    copyTimers.set(btn, timer);
  }

  document.addEventListener("click", (e) => {
    const target = e.target instanceof Element ? e.target : null;
    if (!target) return;

    const toggle = target.closest(".share-toggle");
    if (toggle) {
      e.stopPropagation();
      const menu = toggle.closest(".share-menu");
      const pop = menu ? menu.querySelector(".share-popover") : null;
      if (!menu || !pop) return;

      const willOpen = pop.hidden;
      closeAllMenus(menu);
      pop.hidden = !willOpen;
      toggle.setAttribute("aria-expanded", String(willOpen));
      const card = menu.closest(".card");
      if (card) card.classList.toggle("is-share-open", willOpen);
      if (willOpen) positionPopover(pop);
      return;
    }

    const copyBtn = target.closest('button[data-share="copy"]');
    if (copyBtn) {
      e.stopPropagation();
      const canonical = document.querySelector('link[rel="canonical"]');
      const menu = copyBtn.closest(".share-menu");
      const url =
        copyBtn.getAttribute("data-share-url") ||
        (menu ? menu.getAttribute("data-share-url") : "") ||
        (canonical ? canonical.getAttribute("href") : "") ||
        window.location.href;
      copyUrl(copyBtn, url);
      return;
    }

    if (target.closest(".share-menu-item[href]")) {
      window.setTimeout(() => closeAllMenus(), 0);
      return;
    }

    if (!target.closest(".share-popover")) {
      closeAllMenus();
    }
  });

  document.addEventListener("keydown", (e) => {
    if (e.key !== "Escape") return;
    const openToggle = document.querySelector('.share-toggle[aria-expanded="true"]');
    if (!openToggle) return;
    closeAllMenus();
    if (typeof openToggle.focus === "function") openToggle.focus();
  });
})();
'@ + "`n"

$oldShareJs = if (Test-Path -LiteralPath $ShareJsPath -PathType Leaf) {
    (Read-FileInfoText $ShareJsPath).Text
} else {
    ''
}
Save-TextFile -Path $ShareJsPath -NewText $shareJsContent -OldText $oldShareJs -Label 'site/share.js'

# ---------------------------------------------------------------------------
# 2. Append/update scoped share rules in site/site.css
# ---------------------------------------------------------------------------
$cssInfo = Read-FileInfoText $SiteCssPath
$cssBlock = @'
/* share-ui:start */
/* ===== 11. Share Bar (Articles) & Share Menu (Current Programs) ===== */
:where(body.page-article) .article-meta-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px 14px;
  flex-wrap: wrap;
  margin-bottom: 12px;
}

:where(body.page-article) .article-meta-row .article-meta {
  margin-bottom: 0;
  gap: 6px 10px;
  flex: 1 1 auto;
  min-width: 0;
}

:where(body.page-article) .share-bar {
  display: inline-flex;
  align-items: center;
  justify-content: flex-end;
  gap: 6px;
  margin-left: auto;
  flex-shrink: 0;
}

:where(body.page-article) .share-icon-btn {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  width: 28px;
  height: 28px;
  padding: 0;
  border-radius: 6px;
  border: 1px solid var(--border);
  background: var(--surface-2);
  color: var(--muted);
  cursor: pointer;
  text-decoration: none;
  transition: border-color 0.12s ease, color 0.12s ease, background 0.12s ease;
}

:where(body.page-article) .share-icon-btn:hover,
:where(body.page-article) .share-icon-btn:focus-visible {
  border-color: var(--border-strong);
  color: var(--accent);
  background: var(--accent-soft);
  text-decoration: none;
}

:where(body.page-article) .share-icon-btn.is-copied {
  border-color: var(--ok);
  color: var(--ok);
  background: var(--ok-soft);
}

.share-icon {
  width: 14px;
  height: 14px;
  display: block;
  flex-shrink: 0;
}

.share-icon-check {
  display: none;
}

.is-copied .share-icon-link {
  display: none;
}

.is-copied .share-icon-check {
  display: block;
}

:where(body.page-home) .card.is-share-open {
  position: relative;
  z-index: 50;
}

:where(body.page-home) .card:has(.share-toggle[aria-expanded="true"]) {
  position: relative;
  z-index: 50;
}

.share-menu {
  position: relative;
  display: inline-flex;
  align-items: center;
}

.share-toggle[aria-expanded="true"] {
  border-color: var(--border-strong);
  background: var(--accent-soft);
  color: var(--accent);
}

.share-popover {
  position: absolute;
  top: calc(100% + 6px);
  left: 0;
  z-index: 60;
  display: flex;
  flex-direction: column;
  min-width: 136px;
  padding: 4px;
  border-radius: var(--radius-sm);
  border: 1px solid var(--border-strong);
  background: var(--surface);
  box-shadow: var(--shadow-hover);
}

.share-popover.is-align-right {
  left: auto;
  right: 0;
}

.share-menu-item {
  display: flex;
  align-items: center;
  gap: 8px;
  width: 100%;
  padding: 6px 10px;
  border: 0;
  border-radius: 6px;
  background: transparent;
  color: var(--text);
  font: inherit;
  font-size: 0.83rem;
  font-weight: 500;
  text-align: left;
  text-decoration: none;
  white-space: nowrap;
  cursor: pointer;
}

.share-menu-item:hover,
.share-menu-item:focus-visible {
  background: var(--accent-soft);
  color: var(--accent);
  text-decoration: none;
}

.share-menu-item.is-copied {
  background: var(--ok-soft);
  color: var(--ok);
}

@media (max-width: 600px) {
  :where(body.page-article) .share-bar {
    margin-left: 0;
    justify-content: flex-start;
  }
}

@media (prefers-reduced-motion: reduce) {
  :where(body.page-article) .share-icon-btn {
    transition: none;
  }
}
/* share-ui:end */
'@
$cssBlockEol = Set-Eol $cssBlock $cssInfo.Eol
$newCss = $cssInfo.Text
if ($newCss -match '/\* share-ui:start \*/') {
    $newCss = ([regex]::new('(?s)/\* share-ui:start \*/.*?/\* share-ui:end \*/')).Replace($newCss, { param($m) $cssBlockEol }, 1)
} else {
    $newCss = $newCss.TrimEnd("`r", "`n") + $cssInfo.Eol + $cssInfo.Eol + $cssBlockEol + $cssInfo.Eol
}
Save-TextFile -Path $SiteCssPath -NewText $newCss -OldText $cssInfo.Text -Label 'site/site.css'

# ---------------------------------------------------------------------------
# 3. Patch .github/workflows/sync-and-deploy.yml (SSR Share menu, current apps only)
# ---------------------------------------------------------------------------
$wfInfo = Read-FileInfoText $WorkflowPath
$wfText = $wfInfo.Text

$pyHelperBlock = @"
          # share-menu-helper:start
          SHARE_ICON_SVG = '<svg class="share-icon" viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="18" cy="5" r="3"/><circle cx="6" cy="12" r="3"/><circle cx="18" cy="19" r="3"/><line x1="8.59" y1="13.51" x2="15.42" y2="17.49"/><line x1="15.41" y1="6.51" x2="8.59" y2="10.49"/></svg>'
          SHARE_ICON_X = '<svg class="share-icon" viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M18.244 2.25h3.308l-7.227 8.26 8.502 11.24H16.17l-5.214-6.817L4.99 21.75H1.68l7.73-8.835L1.254 2.25H8.08l4.713 6.231zm-1.161 17.52h1.833L7.084 4.126H5.117z"/></svg>'
          SHARE_ICON_FB = '<svg class="share-icon" viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M14 13.5h2.5l1-4H14v-2c0-1.03 0-2 2-2h1.5V2.14c-.326-.043-1.557-.14-2.857-.14C11.928 2 10 3.657 10 6.7v2.8H7v4h3V22h4z"/></svg>'
          SHARE_ICON_LI = '<svg class="share-icon" viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M19 3a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2zm-.5 15.5v-5.3a3.26 3.26 0 0 0-3.26-3.26c-.85 0-1.84.52-2.28 1.3v-1.11h-2.79v8.37h2.79v-4.93c0-.77.62-1.4 1.39-1.4a1.4 1.4 0 0 1 1.4 1.4v4.93zM6.88 8.56a1.68 1.68 0 0 0 1.68-1.68c0-.93-.75-1.69-1.68-1.69a1.69 1.69 0 0 0-1.69 1.69c0 .93.76 1.68 1.69 1.68m1.39 9.94v-8.37H5.5v8.37z"/></svg>'
          SHARE_ICON_LINK = '<svg class="share-icon share-icon-link" viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71"/><path d="M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71"/></svg>'
          SHARE_ICON_CHECK = '<svg class="share-icon share-icon-check" viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><polyline points="20 6 9 17 4 12"/></svg>'

          def render_share_menu(title, share_url):
              u = urllib.parse.quote(share_url, safe="")
              t = urllib.parse.quote(f"{title} — Windows tool by Danny Wareham", safe="")
              x_url = f"https://twitter.com/intent/tweet?url={u}&text={t}&via=$XHandleClean"
              fb_url = f"https://www.facebook.com/sharer/sharer.php?u={u}"
              li_url = f"https://www.linkedin.com/sharing/share-offsite/?url={u}"
              return (
                  f'<span class="share-menu" data-share-title="{esc(title)}" data-share-url="{esc(share_url)}">'
                  '<button type="button" class="btn share-toggle" aria-expanded="false" aria-haspopup="menu">'
                  f'{SHARE_ICON_SVG}<span>Share</span></button>'
                  '<span class="share-popover" role="menu" hidden>'
                  f'<a class="share-menu-item" role="menuitem" href="{esc(x_url)}" target="_blank" rel="noopener noreferrer">{SHARE_ICON_X}<span>X</span></a>'
                  f'<a class="share-menu-item" role="menuitem" href="{esc(fb_url)}" target="_blank" rel="noopener noreferrer">{SHARE_ICON_FB}<span>Facebook</span></a>'
                  f'<a class="share-menu-item" role="menuitem" href="{esc(li_url)}" target="_blank" rel="noopener noreferrer">{SHARE_ICON_LI}<span>LinkedIn</span></a>'
                  f'<button type="button" class="share-menu-item" role="menuitem" data-share="copy" data-share-url="{esc(share_url)}">{SHARE_ICON_LINK}{SHARE_ICON_CHECK}<span class="share-item-label">Copy link</span></button>'
                  '</span></span>'
              )
          # share-menu-helper:end
"@
$pyHelperBlock = Set-Eol $pyHelperBlock $wfInfo.Eol

if ($wfText -match '# share-menu-helper:start') {
    $wfText = ([regex]::new('(?s)[ \t]*# share-menu-helper:start.*?# share-menu-helper:end')).Replace($wfText, { param($m) $pyHelperBlock }, 1)
} else {
    $escAnchor = '          def esc\(val\):\r?\n              return html\.escape\(str\(val if val is not None else ""\), quote=True\)'
    $escReplacement = "          def esc(val):$($wfInfo.Eol)              return html.escape(str(val if val is not None else `"`"), quote=True)$($wfInfo.Eol)$($wfInfo.Eol)$pyHelperBlock"
    $wfText = Replace-OnceExact -Content $wfText -Pattern $escAnchor -Replacement $escReplacement -ContextName 'sync-and-deploy.yml def esc(val)'
}

$pyActionBlock = Set-Eol @'
                  # share-menu-action:start
                  if not is_archive_repo:
                      actions.append(render_share_menu(repo, gh_url))
                  # share-menu-action:end
'@ $wfInfo.Eol

if ($wfText -match '# share-menu-action:start') {
    $wfText = ([regex]::new('(?s)[ \t]*# share-menu-action:start.*?# share-menu-action:end')).Replace($wfText, { param($m) $pyActionBlock }, 1)
} else {
    $ghAnchor = '              if gh_url:\r?\n                  actions\.append\(\r?\n                      f''<a class="btn" href="\{esc\(gh_url\)\}" ''\r?\n                      f''target="_blank" rel="noopener noreferrer">GitHub</a>''\r?\n                  \)'
    $ghReplacement = (
        "              if gh_url:$($wfInfo.Eol)" +
        "                  actions.append($($wfInfo.Eol)" +
        "                      f'<a class=`"btn`" href=`"{esc(gh_url)}`" '$($wfInfo.Eol)" +
        "                      f'target=`"_blank`" rel=`"noopener noreferrer`">GitHub</a>'$($wfInfo.Eol)" +
        "                  )$($wfInfo.Eol)" +
        $pyActionBlock
    )
    $wfText = Replace-OnceExact -Content $wfText -Pattern $ghAnchor -Replacement $ghReplacement -ContextName 'sync-and-deploy.yml GitHub button'
}

Save-TextFile -Path $WorkflowPath -NewText $wfText -OldText $wfInfo.Text -Label '.github/workflows/sync-and-deploy.yml'

# ---------------------------------------------------------------------------
# 4. Patch site/app.js (client-side Share menu fallback, current apps only)
# ---------------------------------------------------------------------------
$appInfo = Read-FileInfoText $AppJsPath
$appText = $appInfo.Text

$jsHelperBlock = @'
  /* share-menu-helper:start */
  function makeShareSvg(className, viewBox, mode, shapes) {
    const ns = "http://www.w3.org/2000/svg";
    const svg = document.createElementNS(ns, "svg");
    svg.setAttribute("class", className);
    svg.setAttribute("viewBox", viewBox);
    svg.setAttribute("width", "14");
    svg.setAttribute("height", "14");
    svg.setAttribute("aria-hidden", "true");
    if (mode === "stroke") {
      svg.setAttribute("fill", "none");
      svg.setAttribute("stroke", "currentColor");
      svg.setAttribute("stroke-width", "2");
      svg.setAttribute("stroke-linecap", "round");
      svg.setAttribute("stroke-linejoin", "round");
    } else {
      svg.setAttribute("fill", "currentColor");
    }
    for (const [tag, attrs] of shapes) {
      const node = document.createElementNS(ns, tag);
      for (const [k, v] of Object.entries(attrs)) node.setAttribute(k, v);
      svg.appendChild(node);
    }
    return svg;
  }

  function makeShareMenu(title, shareUrl) {
    const u = encodeURIComponent(shareUrl);
    const t = encodeURIComponent(`${title} — Windows tool by Danny Wareham`);
    const xUrl = `https://twitter.com/intent/tweet?url=${u}&text=${t}&via=__XHANDLE__`;
    const fbUrl = `https://www.facebook.com/sharer/sharer.php?u=${u}`;
    const liUrl = `https://www.linkedin.com/sharing/share-offsite/?url=${u}`;

    const shareSvg = makeShareSvg("share-icon", "0 0 24 24", "stroke", [
      ["circle", { cx: "18", cy: "5", r: "3" }],
      ["circle", { cx: "6", cy: "12", r: "3" }],
      ["circle", { cx: "18", cy: "19", r: "3" }],
      ["line", { x1: "8.59", y1: "13.51", x2: "15.42", y2: "17.49" }],
      ["line", { x1: "15.41", y1: "6.51", x2: "8.59", y2: "10.49" }]
    ]);
    const xSvg = makeShareSvg("share-icon", "0 0 24 24", "fill", [
      ["path", { d: "M18.244 2.25h3.308l-7.227 8.26 8.502 11.24H16.17l-5.214-6.817L4.99 21.75H1.68l7.73-8.835L1.254 2.25H8.08l4.713 6.231zm-1.161 17.52h1.833L7.084 4.126H5.117z" }]
    ]);
    const fbSvg = makeShareSvg("share-icon", "0 0 24 24", "fill", [
      ["path", { d: "M14 13.5h2.5l1-4H14v-2c0-1.03 0-2 2-2h1.5V2.14c-.326-.043-1.557-.14-2.857-.14C11.928 2 10 3.657 10 6.7v2.8H7v4h3V22h4z" }]
    ]);
    const liSvg = makeShareSvg("share-icon", "0 0 24 24", "fill", [
      ["path", { d: "M19 3a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2zm-.5 15.5v-5.3a3.26 3.26 0 0 0-3.26-3.26c-.85 0-1.84.52-2.28 1.3v-1.11h-2.79v8.37h2.79v-4.93c0-.77.62-1.4 1.39-1.4a1.4 1.4 0 0 1 1.4 1.4v4.93zM6.88 8.56a1.68 1.68 0 0 0 1.68-1.68c0-.93-.75-1.69-1.68-1.69a1.69 1.69 0 0 0-1.69 1.69c0 .93.76 1.68 1.69 1.68m1.39 9.94v-8.37H5.5v8.37z" }]
    ]);
    const linkSvg = makeShareSvg("share-icon share-icon-link", "0 0 24 24", "stroke", [
      ["path", { d: "M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71" }],
      ["path", { d: "M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71" }]
    ]);
    const checkSvg = makeShareSvg("share-icon share-icon-check", "0 0 24 24", "stroke", [
      ["polyline", { points: "20 6 9 17 4 12" }]
    ]);
    checkSvg.setAttribute("stroke-width", "2.5");

    return el(
      "span",
      { className: "share-menu", "data-share-title": title, "data-share-url": shareUrl },
      el(
        "button",
        { type: "button", className: "btn share-toggle", "aria-expanded": "false", "aria-haspopup": "menu" },
        shareSvg,
        el("span", { text: "Share" })
      ),
      el(
        "span",
        { className: "share-popover", role: "menu", hidden: true },
        el("a", { className: "share-menu-item", role: "menuitem", href: xUrl, target: "_blank", rel: "noopener noreferrer" }, xSvg, el("span", { text: "X" })),
        el("a", { className: "share-menu-item", role: "menuitem", href: fbUrl, target: "_blank", rel: "noopener noreferrer" }, fbSvg, el("span", { text: "Facebook" })),
        el("a", { className: "share-menu-item", role: "menuitem", href: liUrl, target: "_blank", rel: "noopener noreferrer" }, liSvg, el("span", { text: "LinkedIn" })),
        el("button", { type: "button", className: "share-menu-item", role: "menuitem", "data-share": "copy", "data-share-url": shareUrl }, linkSvg, checkSvg, el("span", { className: "share-item-label", text: "Copy link" }))
      )
    );
  }
  /* share-menu-helper:end */
'@
$jsHelperBlock = Set-Eol ($jsHelperBlock.Replace('__XHANDLE__', $XHandleClean)) $appInfo.Eol

if ($appText -match '/\* share-menu-helper:start \*/') {
    $appText = ([regex]::new('(?s)[ \t]*/\* share-menu-helper:start \*/.*?/\* share-menu-helper:end \*/')).Replace($appText, { param($m) $jsHelperBlock }, 1)
} else {
    $appText = Replace-OnceExact -Content $appText -Pattern '  function safeUrl\(raw\) \{' -Replacement "$jsHelperBlock$($appInfo.Eol)$($appInfo.Eol)  function safeUrl(raw) {" -ContextName 'site/app.js safeUrl()'
}

$jsActionBlock = Set-Eol @'
      /* share-menu-action:start */
      if (String(app.repo || "").toLowerCase() !== "waresoft-software-archive") {
        actions.appendChild(makeShareMenu(app.repo || "Tool", ghUrl));
      }
      /* share-menu-action:end */
'@ $appInfo.Eol

if ($appText -match '/\* share-menu-action:start \*/') {
    $appText = ([regex]::new('(?s)[ \t]*/\* share-menu-action:start \*/.*?/\* share-menu-action:end \*/')).Replace($appText, { param($m) $jsActionBlock }, 1)
} else {
    $appGhAnchor = '    if \(ghUrl\) \{\r?\n      actions\.appendChild\(\r?\n        el\("a", \{\r?\n          className: "btn",\r?\n          href: ghUrl,\r?\n          target: "_blank",\r?\n          rel: "noopener noreferrer",\r?\n          text: "GitHub"\r?\n        \}\)\r?\n      \);\r?\n    \}'
    $appGhRepl = (
        "    if (ghUrl) {$($appInfo.Eol)" +
        "      actions.appendChild($($appInfo.Eol)" +
        "        el(`"a`", {$($appInfo.Eol)" +
        "          className: `"btn`",$($appInfo.Eol)" +
        "          href: ghUrl,$($appInfo.Eol)" +
        "          target: `"_blank`",$($appInfo.Eol)" +
        "          rel: `"noopener noreferrer`",$($appInfo.Eol)" +
        "          text: `"GitHub`"$($appInfo.Eol)" +
        "        })$($appInfo.Eol)" +
        "      );$($appInfo.Eol)" +
        $jsActionBlock + "$($appInfo.Eol)" +
        "    }"
    )
    $appText = Replace-OnceExact -Content $appText -Pattern $appGhAnchor -Replacement $appGhRepl -ContextName 'site/app.js GitHub button'
}

Save-TextFile -Path $AppJsPath -NewText $appText -OldText $appInfo.Text -Label 'site/app.js'

# ---------------------------------------------------------------------------
# 5. Update site/index.html, site/articles/index.html, site/privacy/index.html
# ---------------------------------------------------------------------------
$homeInfo = Read-FileInfoText $HomeHtmlPath
$homeNew = Update-CssVersion (Add-ShareScriptTag -Html $homeInfo.Text -Eol $homeInfo.Eol)
Save-TextFile -Path $HomeHtmlPath -NewText $homeNew -OldText $homeInfo.Text -Label 'site/index.html'

foreach ($extraPage in @($ArticlesIndexPath, $PrivacyHtmlPath)) {
    if (Test-Path -LiteralPath $extraPage -PathType Leaf) {
        $epInfo = Read-FileInfoText $extraPage
        $epNew = Update-CssVersion $epInfo.Text
        $epLabel = $extraPage.Substring($RootFull.Length).TrimStart('\', '/').Replace('\', '/')
        Save-TextFile -Path $extraPage -NewText $epNew -OldText $epInfo.Text -Label $epLabel
    }
}

# ---------------------------------------------------------------------------
# 6. Process all 12 article HTML files: OG cover sync + right-aligned icon bar
# ---------------------------------------------------------------------------
$iconX    = '<svg class="share-icon" viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M18.244 2.25h3.308l-7.227 8.26 8.502 11.24H16.17l-5.214-6.817L4.99 21.75H1.68l7.73-8.835L1.254 2.25H8.08l4.713 6.231zm-1.161 17.52h1.833L7.084 4.126H5.117z"/></svg>'
$iconFb   = '<svg class="share-icon" viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M14 13.5h2.5l1-4H14v-2c0-1.03 0-2 2-2h1.5V2.14c-.326-.043-1.557-.14-2.857-.14C11.928 2 10 3.657 10 6.7v2.8H7v4h3V22h4z"/></svg>'
$iconLi   = '<svg class="share-icon" viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M19 3a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2zm-.5 15.5v-5.3a3.26 3.26 0 0 0-3.26-3.26c-.85 0-1.84.52-2.28 1.3v-1.11h-2.79v8.37h2.79v-4.93c0-.77.62-1.4 1.39-1.4a1.4 1.4 0 0 1 1.4 1.4v4.93zM6.88 8.56a1.68 1.68 0 0 0 1.68-1.68c0-.93-.75-1.69-1.68-1.69a1.69 1.69 0 0 0-1.69 1.69c0 .93.76 1.68 1.69 1.68m1.39 9.94v-8.37H5.5v8.37z"/></svg>'
$iconLink = '<svg class="share-icon share-icon-link" viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71"/><path d="M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71"/></svg>'
$iconChk  = '<svg class="share-icon share-icon-check" viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><polyline points="20 6 9 17 4 12"/></svg>'

$articleFiles = @(Get-ChildItem -LiteralPath $ArticlesDir -Filter '*.html' -File |
    Where-Object { $_.Name -ine 'index.html' } |
    Sort-Object Name)

$ogReport = New-Object 'System.Collections.Generic.List[object]'
$cspOk = $true

foreach ($af in $articleFiles) {
    $aInfo = Read-FileInfoText $af.FullName
    $html = $aInfo.Text
    $eol = $aInfo.Eol
    $relLabel = $af.FullName.Substring($RootFull.Length).TrimStart('\', '/').Replace('\', '/')

    # Canonical URL + Title
    $canonM = [regex]::Match($html, '(?is)<link\b[^>]*\brel=["'']canonical["''][^>]*\bhref=["'']([^"'']+)["'']')
    $pageUrl = if ($canonM.Success) { $canonM.Groups[1].Value.Trim() } else { "$SiteUrlClean/articles/$($af.BaseName)" }

    $h1M = [regex]::Match($html, '(?is)<h1\b[^>]*class=["''][^"'']*\barticle-title\b[^"'']*["''][^>]*>(.*?)</h1>')
    $pageTitle = if ($h1M.Success) { Get-HtmlText $h1M.Groups[1].Value } else { $af.BaseName }

    # Resolve cover image from .cover-btn img (source of truth for article cover)
    $coverM = [regex]::Match($html, '(?is)<button\b[^>]*\bclass=["''][^"'']*\bcover-btn\b[^"'']*["''][^>]*>.*?<img\b[^>]*\bsrc=["'']([^"'']+)["'']')
    $coverSrc = if ($coverM.Success) { $coverM.Groups[1].Value.Trim() } else { '' }
    $ogLocal = $null
    $ogUrl = ''

    if ($coverSrc -and $coverSrc.StartsWith('/')) {
        $coverLocal = [System.IO.Path]::GetFullPath((Join-Path $SiteDir ($coverSrc.TrimStart('/').Replace('/', '\'))))
        if (Test-Path -LiteralPath $coverLocal -PathType Leaf) {
            $stem = [System.IO.Path]::GetFileNameWithoutExtension($coverLocal)
            $dir = Split-Path -Parent $coverLocal
            $ogJpgCand = Join-Path $dir ($stem + '-og.jpg')
            $ogPngCand = Join-Path $dir ($stem + '-og.png')

            if ($GenerateOgJpg -and $ImgTool -and -not (Test-Path -LiteralPath $ogJpgCand -PathType Leaf)) {
                [void](ConvertTo-OgJpg -SrcPath $coverLocal -DstPath $ogJpgCand)
            }

            if (Test-Path -LiteralPath $ogJpgCand -PathType Leaf) {
                $ogLocal = $ogJpgCand
            } elseif (Test-Path -LiteralPath $ogPngCand -PathType Leaf) {
                $ogLocal = $ogPngCand
            } else {
                $ogLocal = $coverLocal
            }

            $relImg = $ogLocal.Substring($SiteDir.Length).TrimStart('\', '/').Replace('\', '/')
            $ogUrl = "$SiteUrlClean/$relImg"
        }
    }

    if ($ogLocal -and $ogUrl) {
        $imgInfo = Get-ImageInfo -Path $ogLocal
        if ($imgInfo -and $imgInfo.Width -gt 0 -and $imgInfo.Height -gt 0) {
            $html = Update-MetaTag -Html $html -AttrName 'property' -AttrValue 'og:image' -NewContent $ogUrl
            if ($imgInfo.Mime) {
                $html = Update-MetaTag -Html $html -AttrName 'property' -AttrValue 'og:image:type' -NewContent $imgInfo.Mime
            }
            $html = Update-MetaTag -Html $html -AttrName 'property' -AttrValue 'og:image:width' -NewContent ([string]$imgInfo.Width)
            $html = Update-MetaTag -Html $html -AttrName 'property' -AttrValue 'og:image:height' -NewContent ([string]$imgInfo.Height)
            $html = Update-MetaTag -Html $html -AttrName 'name' -AttrValue 'twitter:image' -NewContent $ogUrl

            $notes = New-Object 'System.Collections.Generic.List[string]'
            if ($imgInfo.Format -eq 'webp') { $notes.Add('WebP') }
            if ($imgInfo.Width -lt 1200) { $notes.Add('<1200px wide') }
            $ratio = $imgInfo.Width / [double]$imgInfo.Height
            if ($ratio -gt 2.1 -or $ratio -lt 1.7) { $notes.Add(('{0:N2}:1 ratio' -f $ratio)) }

            $ogReport.Add([pscustomobject]@{
                Article = $af.Name
                File    = Split-Path -Leaf $ogLocal
                Size    = "$($imgInfo.Width)x$($imgInfo.Height)"
                Format  = $imgInfo.Format
                Note    = if ($notes.Count -gt 0) { $notes -join ', ' } else { 'Optimal' }
            })
        }
    } else {
        $ogReport.Add([pscustomobject]@{
            Article = $af.Name
            File    = '(unresolved)'
            Size    = '?'
            Format  = '?'
            Note    = 'Cover not found locally'
        })
    }

    # Pre-encoded static share URLs (works even without JavaScript)
    $uEnc = [Uri]::EscapeDataString($pageUrl)
    $tEnc = [Uri]::EscapeDataString($pageTitle)
    $xHref  = [System.Net.WebUtility]::HtmlEncode("https://twitter.com/intent/tweet?url=$uEnc&text=$tEnc&via=$XHandleClean")
    $fbHref = [System.Net.WebUtility]::HtmlEncode("https://www.facebook.com/sharer/sharer.php?u=$uEnc")
    $liHref = [System.Net.WebUtility]::HtmlEncode("https://www.linkedin.com/sharing/share-offsite/?url=$uEnc")
    $cpUrl  = [System.Net.WebUtility]::HtmlEncode($pageUrl)

    $shareBarHtml = @(
        '            <!-- share-bar:start -->',
        '            <div class="share-bar" aria-label="Share this article">',
        "              <a class=`"share-icon-btn`" data-share=`"x`" href=`"$xHref`" target=`"_blank`" rel=`"noopener noreferrer`" aria-label=`"Share on X`" title=`"Share on X`">$iconX</a>",
        "              <a class=`"share-icon-btn`" data-share=`"facebook`" href=`"$fbHref`" target=`"_blank`" rel=`"noopener noreferrer`" aria-label=`"Share on Facebook`" title=`"Share on Facebook`">$iconFb</a>",
        "              <a class=`"share-icon-btn`" data-share=`"linkedin`" href=`"$liHref`" target=`"_blank`" rel=`"noopener noreferrer`" aria-label=`"Share on LinkedIn`" title=`"Share on LinkedIn`">$iconLi</a>",
        "              <button type=`"button`" class=`"share-icon-btn`" data-share=`"copy`" data-share-url=`"$cpUrl`" aria-label=`"Copy link`" title=`"Copy link`">$iconLink$iconChk</button>",
        '            </div>',
        '            <!-- share-bar:end -->'
    ) -join $eol

    if ($html -match '<!-- share-bar:start -->') {
        $html = ([regex]::new('(?s)[ \t]*<!-- share-bar:start -->.*?<!-- share-bar:end -->')).Replace($html, { param($m) $shareBarHtml }, 1)
    } else {
        $metaRx = [regex]::new('(?is)([ \t]*)<div\s+class="article-meta">.*?</div>')
        $metaMatches = $metaRx.Matches($html)
        if ($metaMatches.Count -ne 1) {
            Write-Host "[WARN]    $relLabel -> expected 1 .article-meta block, found $($metaMatches.Count); share bar skipped" -ForegroundColor Yellow
        } else {
            $m = $metaMatches[0]
            if ($m.Value -notmatch '(?i)\bmin\s+read\b') {
                Write-Host "[WARN]    $relLabel -> .article-meta does not contain 'min read'; wrapping anyway" -ForegroundColor Yellow
            }
            $indent = $m.Groups[1].Value
            $innerMeta = ($m.Value -split '\r?\n' | ForEach-Object { "  $_" }) -join $eol
            $wrapped = "$indent<div class=`"article-meta-row`">$eol$innerMeta$eol$shareBarHtml$eol$indent</div>"
            $html = $html.Substring(0, $m.Index) + $wrapped + $html.Substring($m.Index + $m.Length)
        }
    }

    $html = Update-CssVersion (Add-ShareScriptTag -Html $html -Eol $eol)
    Save-TextFile -Path $af.FullName -NewText $html -OldText $aInfo.Text -Label $relLabel
    if (-not (Test-InlineViolations -Html $html -Label $relLabel)) { $cspOk = $false }
}

# Also run CSP inline checks on homepage, articles index, and privacy
foreach ($chkPath in @($HomeHtmlPath, $ArticlesIndexPath, $PrivacyHtmlPath)) {
    if (Test-Path -LiteralPath $chkPath -PathType Leaf) {
        $lbl = $chkPath.Substring($RootFull.Length).TrimStart('\', '/').Replace('\', '/')
        $txt = if ($WhatIfPreference) {
            (Read-FileInfoText $chkPath).Text
        } else {
            (Read-FileInfoText $chkPath).Text
        }
        if (-not (Test-InlineViolations -Html $txt -Label $lbl)) { $cspOk = $false }
    }
}

# ---------------------------------------------------------------------------
# 7. Syntax verification (when not in -WhatIf) + OG image summary table
# ---------------------------------------------------------------------------
if (-not $WhatIfPreference) {
    if (Get-Command 'node' -ErrorAction SilentlyContinue) {
        & node --check $ShareJsPath
        if ($LASTEXITCODE -ne 0) { throw "node --check failed for site/share.js" }
        & node --check $AppJsPath
        if ($LASTEXITCODE -ne 0) { throw "node --check failed for site/app.js" }
        Write-Host "[OK]      JS syntax verified (node --check on share.js & app.js)" -ForegroundColor Green
    }

    if ($PyExe) {
        $wfCheck = (Read-FileInfoText $WorkflowPath).Text
        $pyBlockM = [regex]::Match($wfCheck, '(?s)- name: Pre-render static catalog into dist/index\.html.*?run: \|\r?\n(.*?)\r?\n      - name:')
        if ($pyBlockM.Success) {
            $dedented = ($pyBlockM.Groups[1].Value -split '\r?\n' | ForEach-Object {
                if ($_.Length -ge 10) { $_.Substring(10) } else { '' }
            }) -join "`n"
            $dedented | & $PyExe -c "import ast, sys; ast.parse(sys.stdin.read()); print('[OK]      Python SSR syntax verified (ast.parse)')"
            if ($LASTEXITCODE -ne 0) { throw "Python syntax check failed for sync-and-deploy.yml SSR block" }
        }
    }
}

Write-Host ''
Write-Host '--- Open Graph Cover Audit ---' -ForegroundColor Cyan
$ogReport | Format-Table -AutoSize

if ($cspOk) {
    Write-Host '[OK]      CSP check passed: zero inline <style>, style=, on*=, or inline <script> found.' -ForegroundColor Green
}
Write-Host 'Done! Review changes with `git diff` before pushing.' -ForegroundColor Green