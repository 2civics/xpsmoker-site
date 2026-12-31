<#
.SYNOPSIS
    Fixes audit issues across the xpsmoker-site repo without modifying article bodies.

.DESCRIPTION
    Applies targeted, idempotent fixes to:
      - store-ids.json & pad-config.json (ReleasePulse repo name, hardcoded v1.1.2 note,
        Vista/XP TCP/IP/Windows Server metadata alignment)
      - site/articles/index.html (adds theme.js, removes stale TODO, adds 6 missing X.com buttons,
        cleans footer markup)
      - site/articles.js (removes duplicate theme toggle logic)
      - .github/workflows/sync-and-deploy.yml (adds inline --hue style, removes dead mirror code,
        upgrades user-attachments stripping, cleans inline replace_block)
      - scripts/update-pad-files.py (URL-encodes release tag in GitHub API URL, fixes CRLF shebang)
      - site/index.html (root-relative favicons, Articles footer link, XP TCP/IP static fallback)
      - site/site.css (adds .btn-store:hover border/background)
      - site/article.js (adds Tab focus trap inside open lightbox)
      - site/articles/*.html (head/meta/JSON-LD/comment/footer chrome only; article bodies untouched)

.PARAMETER ReleasePulseRepo
    Explicitly set the real GitHub repo name ('Release-Pulse' or 'ReleasePulse').
    If omitted, the script checks GitHub's API to detect which one exists.

.PARAMETER SkipLineEndingNormalization
    Keep existing CRLF/LF line endings instead of normalizing modified files to LF.

.EXAMPLE
    .\Invoke-SiteAuditFixes.ps1 -WhatIf
    .\Invoke-SiteAuditFixes.ps1
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [ValidateSet('', 'Release-Pulse', 'ReleasePulse')]
    [string]$ReleasePulseRepo = '',

    [switch]$SkipLineEndingNormalization
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = (Get-Location).Path
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$ChangedFiles = New-Object System.Collections.Generic.List[string]
$Notes = New-Object System.Collections.Generic.List[string]

function Resolve-RepoFile {
    param([Parameter(Mandatory)][string[]]$Candidates)
    foreach ($rel in $Candidates) {
        $full = Join-Path $RepoRoot $rel
        if (Test-Path -LiteralPath $full -PathType Leaf) {
            return $full
        }
    }
    return $null
}

function Read-TextFile {
    param([Parameter(Mandatory)][string]$Path)
    return [System.IO.File]::ReadAllText($Path, $Utf8NoBom)
}

function Write-TextFileIfChanged {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Original,
        [Parameter(Mandatory)][string]$Updated,
        [Parameter(Mandatory)][string]$Summary
    )

    $final = if ($SkipLineEndingNormalization) { $Updated } else { $Updated -replace "`r`n", "`n" -replace "`r", "`n" }
    if ($final -ceq $Original) {
        return
    }

    $rel = $Path.Substring($RepoRoot.Length).TrimStart('\', '/')
    if ($PSCmdlet.ShouldProcess($rel, $Summary)) {
        [System.IO.File]::WriteAllText($Path, $final, $Utf8NoBom)
        $ChangedFiles.Add("$rel  [$Summary]")
    }
}

function Format-JsonClean {
    param([Parameter(Mandatory)][object]$Object)
    $json = $Object | ConvertTo-Json -Depth 20
    # Undo PS 5.1 HTML-safe unicode escaping for ordinary punctuation
    $json = $json -replace '\\u0027', "'"
    $json = $json -replace '\\u0026', '&'
    $json = $json -replace '\\u003c', '<'
    $json = $json -replace '\\u003e', '>'
    # Normalize PS 5.1's 4-space indentation to 2-space indentation
    $lines = $json -replace "`r`n", "`n" -split "`n"
    $normalized = foreach ($line in $lines) {
        if ($line -match '^( +)(.*)$') {
            $spaces = $matches[1].Length
            $indent = ' ' * [int]($spaces / 2)
            $indent + $matches[2]
        } else {
            $line
        }
    }
    $out = ($normalized -join "`n") + "`n"
    # Sanity-check round-trip before returning
    $null = $out | ConvertFrom-Json
    return $out
}

function Test-GitHubRepoExists {
    param([Parameter(Mandatory)][string]$Owner, [Parameter(Mandatory)][string]$Repo)
    try {
        $headers = @{
            'User-Agent' = 'xpsmoker-site-audit-fix'
            'Accept'     = 'application/vnd.github+json'
        }
        $null = Invoke-RestMethod -Uri "https://api.github.com/repos/$Owner/$Repo" -Headers $headers -Method Get -TimeoutSec 10
        return $true
    } catch {
        return $false
    }
}

function Get-ArticleBodyContent {
    param([Parameter(Mandatory)][string]$Html)
    $m = [regex]::Match($Html, '<div class="article-body">([\s\S]*?)</div>\s*<aside class="article-cta"')
    if ($m.Success) { return $m.Groups[1].Value }
    return $null
}

# ---------------------------------------------------------------------------
# 1. Resolve canonical ReleasePulse repo name (Release-Pulse vs ReleasePulse)
# ---------------------------------------------------------------------------
$detectedRepo = $ReleasePulseRepo
if (-not $detectedRepo) {
    $hasHyphen = Test-GitHubRepoExists -Owner '2civics' -Repo 'Release-Pulse'
    $noHyphen  = Test-GitHubRepoExists -Owner '2civics' -Repo 'ReleasePulse'
    if ($hasHyphen -and -not $noHyphen) {
        $detectedRepo = 'Release-Pulse'
    } elseif ($noHyphen -and -not $hasHyphen) {
        $detectedRepo = 'ReleasePulse'
    } else {
        $Notes.Add('Could not uniquely auto-detect Release-Pulse vs ReleasePulse on GitHub (offline or ambiguous). Re-run with -ReleasePulseRepo <name> to sync store-ids.json and pad-config.json.')
    }
}
if ($detectedRepo) {
    Write-Host "Canonical ReleasePulse repo: 2civics/$detectedRepo" -ForegroundColor Cyan
}

# ---------------------------------------------------------------------------
# 2. Load archive-metadata.json (source of truth for sameAs & XP TCP/IP)
# ---------------------------------------------------------------------------
$archiveMetaPath = Resolve-RepoFile @('archive-metadata.json')
$authorSameAs = @()
if ($archiveMetaPath) {
    $archiveMeta = (Read-TextFile $archiveMetaPath) | ConvertFrom-Json
    if ($archiveMeta.person -and $archiveMeta.person.sameAs) {
        $authorSameAs = @($archiveMeta.person.sameAs)
    }
} else {
    $Notes.Add('archive-metadata.json not found; skipping BlogPosting sameAs sync.')
}

# ---------------------------------------------------------------------------
# 3. Fix store-ids.json
# ---------------------------------------------------------------------------
$storeIdsPath = Resolve-RepoFile @('store-ids.json')
if ($storeIdsPath -and $detectedRepo) {
    $orig = Read-TextFile $storeIdsPath
    $updated = $orig
    if ($detectedRepo -eq 'Release-Pulse' -and $orig -match '"ReleasePulse"\s*:') {
        $updated = [regex]::Replace($updated, '"ReleasePulse"(\s*:)', '"Release-Pulse"$1')
    } elseif ($detectedRepo -eq 'ReleasePulse' -and $orig -match '"Release-Pulse"\s*:') {
        $updated = [regex]::Replace($updated, '"Release-Pulse"(\s*:)', '"ReleasePulse"$1')
    }
    Write-TextFileIfChanged -Path $storeIdsPath -Original $orig -Updated $updated -Summary "sync key to $detectedRepo"
}

# ---------------------------------------------------------------------------
# 4. Fix pad-config.json
# ---------------------------------------------------------------------------
$padConfigPath = Resolve-RepoFile @('pad-config.json')
if ($padConfigPath) {
    $orig = Read-TextFile $padConfigPath
    $padObj = $orig | ConvertFrom-Json
    $padChanges = New-Object System.Collections.Generic.List[string]

    $fullVistaOs = 'Windows Vista Starter,Windows Vista Home Basic,Windows Vista Home Premium,Windows Vista Business,Windows Vista Enterprise,Windows Vista Ultimate'
    $singleVistaApps = @('bad-shortcut-killer', 'refreshpc', 'registry-smoker', 'waresoft-sudoku', 'xp-tcp-ip-repair')

    foreach ($app in $padObj.apps) {
        # Sync ReleasePulse repo name & info_url
        if ($app.slug -eq 'release-pulse' -and $detectedRepo) {
            if ($app.repo -ne $detectedRepo) {
                $app.repo = $detectedRepo
                $padChanges.Add("release-pulse repo -> $detectedRepo")
            }
            $expectedInfoUrl = "https://github.com/2civics/$detectedRepo"
            if ($app.info_url -ne $expectedInfoUrl) {
                $app.info_url = $expectedInfoUrl
                $padChanges.Add("release-pulse info_url -> $expectedInfoUrl")
            }
        }

        # Remove hardcoded v1.1.2 release note from pwshhost-studio char_desc_2000
        if ($app.slug -eq 'pwshhost-studio') {
            $staleNote = ' Version 1.1.2 also fixes stale .ps1 signature block stripping, tightens UTF-8 BOM and CRLF normalization, and adds full post-sign .ps1 verification via Get-AuthenticodeSignature and signtool.exe.'
            if ($app.char_desc_2000.Contains($staleNote)) {
                $app.char_desc_2000 = $app.char_desc_2000.Replace($staleNote, '')
                $padChanges.Add('removed hardcoded v1.1.2 note from pwshhost-studio')
            }
        }

        # Standardize single Vista edition -> all 6 Vista editions (matches vista-smoker-pro)
        if ($singleVistaApps -contains $app.slug) {
            if ($app.os_support -match '(?<!Windows Vista Starter,)Windows Vista Home Basic(?!,Windows Vista Home Premium)') {
                $app.os_support = $app.os_support -replace 'Windows Vista Home Basic', $fullVistaOs
                $padChanges.Add("$($app.slug) Vista editions expanded")
            }
        }

        # Align security-audit-system-repair-studio sys_reqs (PAD 3.11 has no modern Windows Server os_support enum)
        if ($app.slug -eq 'security-audit-system-repair-studio') {
            if ($app.sys_reqs -eq 'Windows 10 or Windows 11') {
                $app.sys_reqs = 'Windows 10, Windows 11, or Windows Server'
                $padChanges.Add('security-audit sys_reqs includes Windows Server')
            }
        }

        # Align xp-tcp-ip-repair with archive-metadata.json ("Windows XP and later")
        if ($app.slug -eq 'xp-tcp-ip-repair') {
            $changedXp = $false
            if ($app.sys_reqs -eq 'Windows XP (legacy 2003-2015 archive release)') {
                $app.sys_reqs = 'Windows XP or later (legacy 2003-2015 archive release)'
                $changedXp = $true
            }
            if ($app.char_desc_80 -eq 'Legacy network-stack repair and troubleshooting utility for Windows XP.') {
                $app.char_desc_80 = 'Legacy network-stack repair utility for Windows XP and later.'
                $changedXp = $true
            }
            if ($app.char_desc_250 -like '*for Windows XP from Danny Wareham*') {
                $app.char_desc_250 = $app.char_desc_250.Replace('for Windows XP from Danny Wareham', 'for Windows XP and later from Danny Wareham')
                if ($app.char_desc_250.Length -gt 250) {
                    throw "xp-tcp-ip-repair char_desc_250 exceeded 250 chars ($($app.char_desc_250.Length))"
                }
                $changedXp = $true
            }
            if ($app.char_desc_450 -like '*for Windows XP.*') {
                $app.char_desc_450 = $app.char_desc_450.Replace('for Windows XP.', 'for Windows XP and later.')
                if ($app.char_desc_450.Length -gt 450) {
                    throw "xp-tcp-ip-repair char_desc_450 exceeded 450 chars ($($app.char_desc_450.Length))"
                }
                $changedXp = $true
            }
            if ($app.char_desc_2000 -like '*for Windows XP.*') {
                $app.char_desc_2000 = $app.char_desc_2000.Replace('for Windows XP.', 'for Windows XP and later.')
                $changedXp = $true
            }
            if ($changedXp) {
                $padChanges.Add('xp-tcp-ip-repair aligned to Windows XP and later')
            }
        }
    }

    if ($padChanges.Count -gt 0) {
        $updated = Format-JsonClean $padObj
        Write-TextFileIfChanged -Path $padConfigPath -Original $orig -Updated $updated -Summary ($padChanges -join '; ')
    }
}

# ---------------------------------------------------------------------------
# 5. Fix .github/workflows/sync-and-deploy.yml
# ---------------------------------------------------------------------------
$workflowPath = Resolve-RepoFile @('.github/workflows/sync-and-deploy.yml', 'sync-and-deploy.yml')
if ($workflowPath) {
    $orig = Read-TextFile $workflowPath
    $updated = $orig
    $wfChanges = New-Object System.Collections.Generic.List[string]

    # 5a. Add inline style="--hue: {hue}" alongside data-hue on monogram icons
    $newIcon1 = 'f''<div class="app-icon has-img" data-hue="{hue}" style="--hue: {hue}" '''
    if ($updated.Contains('f''<div class="app-icon has-img" data-hue="{hue}" ''')) {
        $updated = $updated.Replace('f''<div class="app-icon has-img" data-hue="{hue}" ''', $newIcon1)
        $wfChanges.Add('inline --hue on icon.has-img')
    }
    $newIcon2 = 'f''<div class="app-icon" data-hue="{hue}" style="--hue: {hue}" aria-hidden="true">'''
    if ($updated.Contains('f''<div class="app-icon" data-hue="{hue}" aria-hidden="true">''')) {
        $updated = $updated.Replace('f''<div class="app-icon" data-hue="{hue}" aria-hidden="true">''', $newIcon2)
        $wfChanges.Add('inline --hue on monogram icon')
    }

    # 5b. Remove unused mirrored_files variable
    if ($updated -match '(?m)^          mirrored_files = 0\r?\n') {
        $updated = [regex]::Replace($updated, '(?m)^          mirrored_files = 0\r?\n', '')
        $updated = [regex]::Replace($updated, '(?m)^              mirrored_files \+= sum\(1 for f in files if f\.get\("mirrored"\)\)\r?\n', '')
        $wfChanges.Add('removed unused mirrored_files counter')
    }

    # 5c. Remove dead Copy /dl/ link button branch (MIRRORED is hardcoded false)
    $deadDlPattern = '(?m)^                  if f0\.get\("mirrored"\) and repo:\r?\n                      dl_short = "/dl/" \+ urllib\.parse\.quote\(repo, safe=""\)\r?\n                      actions\.append\(\r?\n                          f''<button type="button" class="btn btn-sm" ''\r?\n                          f''data-copy-path="\{esc\(dl_short\)\}">Copy /dl/ link</button>''\r?\n                      \)\r?\n'
    if ([regex]::IsMatch($updated, $deadDlPattern)) {
        $updated = [regex]::Replace($updated, $deadDlPattern, '')
        $wfChanges.Add('removed dead Copy /dl/ link branch')
    }

    # 5d. Upgrade release-notes user-attachments filtering to match update-pad-files.py
    $oldNotesBlock = @'
              raw_notes = app.get("notes") if isinstance(app.get("notes"), str) else ""
              notes = "\n".join(
                  line for line in raw_notes.splitlines()
                  if "github.com/user-attachments/" not in line
              ).strip()
'@
    $newNotesBlock = @'
              raw_notes = app.get("notes") if isinstance(app.get("notes"), str) else ""
              raw_notes = re.sub(
                  r"<img\b[^>]*github\.com/user-attachments/[^>]*>",
                  "",
                  raw_notes,
                  flags=re.I | re.S,
              )
              clean_note_lines = []
              for _line in raw_notes.splitlines():
                  _s = re.sub(
                      r"!\[[^\]]*\]\(\s*<?https?://github\.com/user-attachments/[^)\s>]+>?\s*(?:\"[^\"]*\"|'[^']*')?\s*\)",
                      "",
                      _line,
                      flags=re.I,
                  )
                  if "github.com/user-attachments/" in _s.lower():
                      continue
                  _stripped = _s.strip()
                  if re.fullmatch(r"</?(p|div|br)\b[^>]*>", _stripped, flags=re.I):
                      continue
                  if re.fullmatch(r"<(p|div)\b[^>]*>\s*</\1>", _stripped, flags=re.I):
                      continue
                  clean_note_lines.append(_s)
              notes = "\n".join(clean_note_lines).strip()
'@
    $oldNotesLf = $oldNotesBlock -replace "`r`n", "`n"
    $updatedLf = $updated -replace "`r`n", "`n"
    if ($updatedLf.Contains($oldNotesLf)) {
        $updated = $updatedLf.Replace($oldNotesLf, ($newNotesBlock -replace "`r`n", "`n"))
        $wfChanges.Add('upgraded user-attachments stripping')
    }

    # 5e. Support inline replace_block() to remove redundant page.replace hack
    $oldReplaceBlock = @'
          def replace_block(doc, start_marker, end_marker, inner_html):
              pat = re.compile(
                  re.escape(start_marker) + r".*?" + re.escape(end_marker),
                  re.S,
              )
              if not pat.search(doc):
                  raise SystemExit(
                      f"Missing {start_marker} / {end_marker} markers in dist/index.html."
                  )
              replacement = f"{start_marker}\n{inner_html}\n{end_marker}"
              return pat.sub(lambda _: replacement, doc, count=1)
'@
    $newReplaceBlock = @'
          def replace_block(doc, start_marker, end_marker, inner_html, inline=False):
              pat = re.compile(
                  re.escape(start_marker) + r".*?" + re.escape(end_marker),
                  re.S,
              )
              if not pat.search(doc):
                  raise SystemExit(
                      f"Missing {start_marker} / {end_marker} markers in dist/index.html."
                  )
              sep = "" if inline else "\n"
              replacement = f"{start_marker}{sep}{inner_html}{sep}{end_marker}"
              return pat.sub(lambda _: replacement, doc, count=1)
'@
    $updatedLf = $updated -replace "`r`n", "`n"
    $oldRbLf = $oldReplaceBlock -replace "`r`n", "`n"
    if ($updatedLf.Contains($oldRbLf)) {
        $updated = $updatedLf.Replace($oldRbLf, ($newReplaceBlock -replace "`r`n", "`n"))
        $oldStatusReplace = @'
              page = replace_block(page, "<!-- ARCHIVE_STATUS_SSR_START -->", "<!-- ARCHIVE_STATUS_SSR_END -->", arch_status)
              # Inline status replacement without extra newlines inside <span>
              page = page.replace(
                  f"<!-- ARCHIVE_STATUS_SSR_START -->\n{arch_status}\n<!-- ARCHIVE_STATUS_SSR_END -->",
                  f"<!-- ARCHIVE_STATUS_SSR_START -->{arch_status}<!-- ARCHIVE_STATUS_SSR_END -->",
                  1,
              )
'@
        $newStatusReplace = '              page = replace_block(page, "<!-- ARCHIVE_STATUS_SSR_START -->", "<!-- ARCHIVE_STATUS_SSR_END -->", arch_status, inline=True)'
        $updated = $updated.Replace(($oldStatusReplace -replace "`r`n", "`n"), $newStatusReplace)
        $wfChanges.Add('added inline=True to replace_block')
    }

    $summary = if ($wfChanges.Count -gt 0) { $wfChanges -join '; ' } else { 'normalize line endings' }
    Write-TextFileIfChanged -Path $workflowPath -Original $orig -Updated $updated -Summary $summary
}

# ---------------------------------------------------------------------------
# 6. Fix scripts/update-pad-files.py
# ---------------------------------------------------------------------------
$padScriptPath = Resolve-RepoFile @('scripts/update-pad-files.py', 'update-pad-files.py')
if ($padScriptPath) {
    $orig = Read-TextFile $padScriptPath
    $updated = $orig
    $oldApiUrl = 'url = f"https://api.github.com/repos/{owner}/{repo}/releases/tags/{tag}"'
    $newApiUrl = 'url = f"https://api.github.com/repos/{owner}/{repo}/releases/tags/{urllib.parse.quote(tag, safe='''')}"'
    $summary = 'normalize LF line endings for Linux shebang'
    if ($updated.Contains($oldApiUrl)) {
        $updated = $updated.Replace($oldApiUrl, $newApiUrl)
        $summary = 'URL-encode tag in GitHub API URL + normalize LF'
    }
    Write-TextFileIfChanged -Path $padScriptPath -Original $orig -Updated $updated -Summary $summary
}

# ---------------------------------------------------------------------------
# 7. Fix site/index.html (home page)
# ---------------------------------------------------------------------------
$homeIndexPath = Resolve-RepoFile @('site/index.html', 'index.html')
if ($homeIndexPath) {
    $orig = Read-TextFile $homeIndexPath
    $updated = $orig
    $homeChanges = New-Object System.Collections.Generic.List[string]

    # Root-relative favicon paths
    $faviconMap = [ordered]@{
        'href="favicon.ico"'          = 'href="/favicon.ico"'
        'href="favicon-96x96.png"'    = 'href="/favicon-96x96.png"'
        'href="apple-touch-icon.png"' = 'href="/apple-touch-icon.png"'
        'href="favicon.svg"'          = 'href="/favicon.svg"'
    }
    $favFixed = $false
    foreach ($k in $faviconMap.Keys) {
        if ($updated.Contains($k)) {
            $updated = $updated.Replace($k, $faviconMap[$k])
            $favFixed = $true
        }
    }
    if ($favFixed) { $homeChanges.Add('root-relative favicons') }

    # Add Articles link in footer
    $oldFooterLine = '<code>Get-FileHash</code>. · <a href="/privacy/">Privacy Policy</a>'
    $newFooterLine = '<code>Get-FileHash</code>. · <a href="/articles/">Articles</a> · <a href="/privacy/">Privacy Policy</a>'
    if ($updated.Contains($oldFooterLine)) {
        $updated = $updated.Replace($oldFooterLine, $newFooterLine)
        $homeChanges.Add('added Articles link to footer')
    }

    # Sync static fallback for XP TCP/IP Repair to match archive-metadata.json
    $oldXpCard = @'
        <article class="archive-item" id="archive-xp-tcp-ip-repair" data-category="utility" data-archive-key="xp-tcp-ip-repair">
          <div class="archive-item-head">
            <h3>XP TCP/IP Repair</h3>
            <span class="badge badge-os">Windows XP</span>
          </div>
          <p>Network-stack repair and troubleshooting utility for Windows XP.</p>
'@
    $newXpCard = @'
        <article class="archive-item" id="archive-xp-tcp-ip-repair" data-category="utility" data-archive-key="xp-tcp-ip-repair">
          <div class="archive-item-head">
            <h3>XP TCP/IP Repair</h3>
            <span class="badge badge-os">Windows</span>
          </div>
          <p>Network-stack repair and troubleshooting utility for Windows XP and later.</p>
'@
    $updatedLf = $updated -replace "`r`n", "`n"
    if ($updatedLf.Contains(($oldXpCard -replace "`r`n", "`n"))) {
        $updated = $updatedLf.Replace(($oldXpCard -replace "`r`n", "`n"), ($newXpCard -replace "`r`n", "`n"))
        $homeChanges.Add('synced XP TCP/IP static fallback')
    }

    # Sync static JSON-LD fallback for XP TCP/IP Repair
    $oldXpLd = @'
      {
        "@type": "SoftwareApplication",
        "@id": "https://xpsmoker.com/#xp-tcp-ip-repair",
        "name": "XP TCP/IP Repair",
        "operatingSystem": "Windows XP",
        "applicationCategory": "UtilitiesApplication",
        "description": "Network-stack repair and troubleshooting utility for Windows XP.",
'@
    $newXpLd = @'
      {
        "@type": "SoftwareApplication",
        "@id": "https://xpsmoker.com/#xp-tcp-ip-repair",
        "name": "XP TCP/IP Repair",
        "operatingSystem": "Windows",
        "applicationCategory": "UtilitiesApplication",
        "description": "Network-stack repair and troubleshooting utility for Windows XP and later.",
'@
    $updatedLf = $updated -replace "`r`n", "`n"
    if ($updatedLf.Contains(($oldXpLd -replace "`r`n", "`n"))) {
        $updated = $updatedLf.Replace(($oldXpLd -replace "`r`n", "`n"), ($newXpLd -replace "`r`n", "`n"))
        $homeChanges.Add('synced XP TCP/IP JSON-LD fallback')
    }

    $summary = if ($homeChanges.Count -gt 0) { $homeChanges -join '; ' } else { 'normalize line endings' }
    Write-TextFileIfChanged -Path $homeIndexPath -Original $orig -Updated $updated -Summary $summary
}

# ---------------------------------------------------------------------------
# 8. Fix site/site.css (.btn-store:hover)
# ---------------------------------------------------------------------------
$cssPath = Resolve-RepoFile @('site/site.css', 'site.css')
if ($cssPath) {
    $orig = Read-TextFile $cssPath
    $updated = $orig
    if ($updated -notmatch '\.btn-store:hover\s*\{') {
        $storeRule = ".btn-store {`n  background: var(--store-soft);`n  border-color: var(--store);`n  color: var(--store);`n}"
        $storeWithHover = $storeRule + "`n`n.btn-store:hover {`n  border-color: var(--store);`n  background: color-mix(in srgb, var(--store) 22%, transparent);`n}"
        $updatedLf = $updated -replace "`r`n", "`n"
        if ($updatedLf.Contains($storeRule)) {
            $updated = $updatedLf.Replace($storeRule, $storeWithHover)
        }
    }
    Write-TextFileIfChanged -Path $cssPath -Original $orig -Updated $updated -Summary 'add .btn-store:hover style'
}

# ---------------------------------------------------------------------------
# 9. Fix site/article.js (Tab focus trap inside open lightbox)
# ---------------------------------------------------------------------------
$articleJsPath = Resolve-RepoFile @('site/article.js', 'article.js')
if ($articleJsPath) {
    $orig = Read-TextFile $articleJsPath
    $updated = $orig
    $oldKeyHandler = @'
    document.addEventListener("keydown", (e) => {
      if (e.key === "Escape" && !lightbox.hidden) {
        closeLightbox();
      }
    });
'@
    $newKeyHandler = @'
    document.addEventListener("keydown", (e) => {
      if (lightbox.hidden) return;
      if (e.key === "Escape") {
        closeLightbox();
        return;
      }
      if (e.key === "Tab") {
        const focusables = Array.from(
          lightbox.querySelectorAll('a[href], button:not([disabled]), [tabindex]:not([tabindex="-1"])')
        ).filter((el) => !el.hidden && el.offsetParent !== null);
        if (focusables.length === 0) return;
        const first = focusables[0];
        const last = focusables[focusables.length - 1];
        if (e.shiftKey && document.activeElement === first) {
          e.preventDefault();
          last.focus();
        } else if (!e.shiftKey && document.activeElement === last) {
          e.preventDefault();
          first.focus();
        }
      }
    });
'@
    $updatedLf = $updated -replace "`r`n", "`n"
    if ($updatedLf.Contains(($oldKeyHandler -replace "`r`n", "`n"))) {
        $updated = $updatedLf.Replace(($oldKeyHandler -replace "`r`n", "`n"), ($newKeyHandler -replace "`r`n", "`n"))
    }
    Write-TextFileIfChanged -Path $articleJsPath -Original $orig -Updated $updated -Summary 'add lightbox Tab focus trap + LF'
}

# ---------------------------------------------------------------------------
# 10. Fix site/articles.js (remove duplicate theme toggle logic)
# ---------------------------------------------------------------------------
$articlesJsPath = Resolve-RepoFile @('site/articles.js', 'articles.js')
if ($articlesJsPath) {
    $orig = Read-TextFile $articlesJsPath
    $updated = $orig -replace "`r`n", "`n"
    $artJsChanged = $false

    $dupVars = "      const THEME_KEY = `"xpsmoker-theme`";`n      const root = document.documentElement;`n      const themeBtn = document.getElementById(`"theme-toggle`");`n"
    if ($updated.Contains($dupVars)) {
        $updated = $updated.Replace($dupVars, '')
        $artJsChanged = $true
    }

    $dupBlockPattern = '(?s)\n      function getSavedTheme\(\) \{.*?\n      if \(window\.matchMedia\) \{\n        window\.matchMedia\("\(prefers-color-scheme: light\)"\)\.addEventListener\("change", \(\) => \{\n          if \(!getSavedTheme\(\)\) applyTheme\(""\);\n        \}\);\n      \}\n'
    if ([regex]::IsMatch($updated, $dupBlockPattern)) {
        $updated = [regex]::Replace($updated, $dupBlockPattern, "`n")
        $artJsChanged = $true
    }

    if ($artJsChanged) {
        Write-TextFileIfChanged -Path $articlesJsPath -Original $orig -Updated $updated -Summary 'remove duplicate theme toggle logic'
    }
}

# ---------------------------------------------------------------------------
# 11. Fix site/articles/index.html
# ---------------------------------------------------------------------------
$articlesIndexPath = Resolve-RepoFile @('site/articles/index.html', 'articles/index.html')
if ($articlesIndexPath) {
    $orig = Read-TextFile $articlesIndexPath
    $updated = $orig -replace "`r`n", "`n"
    $aiChanges = New-Object System.Collections.Generic.List[string]

    # Add /theme.js right before /site.css
    if ($updated -notmatch '<script\s+src="/theme\.js"></script>') {
        $target = "  <!-- Prevent theme flash when navigating between pages -->`n`n  <link rel=`"stylesheet`" href=`"/site.css?v=1`">"
        $replacement = "  <!-- Prevent theme flash when navigating between pages -->`n  <script src=`"/theme.js`"></script>`n`n  <link rel=`"stylesheet`" href=`"/site.css?v=1`">"
        if ($updated.Contains($target)) {
            $updated = $updated.Replace($target, $replacement)
        } else {
            $updated = $updated.Replace('  <link rel="stylesheet" href="/site.css?v=1">', "  <script src=`"/theme.js`"></script>`n  <link rel=`"stylesheet`" href=`"/site.css?v=1`">")
        }
        $aiChanges.Add('added theme.js')
    }

    # Remove stale TODO comment
    if ($updated -match '(?m)^[ \t]*<!-- TODO: Replace placeholder DEV and X\.com URLs after publishing -->\n') {
        $updated = [regex]::Replace($updated, '(?m)^[ \t]*<!-- TODO: Replace placeholder DEV and X\.com URLs after publishing -->\n', '')
        $aiChanges.Add('removed stale TODO comment')
    }

    # Add 6 missing X.com buttons matching verified URLs from individual article pages
    $missingXLinks = [ordered]@{
        'pwshhost-studio'                = 'https://x.com/2civicswaresoft/status/2134608346405650852'
        'router-dns-dashboard'           = 'https://x.com/2civicswaresoft/status/2131867672438517961'
        'waresoft-software-archive'      = 'https://x.com/2civicswaresoft/status/2130314518118953161'
        'windows-fix-studio'             = 'https://x.com/2civicswaresoft/status/2130120054603698422'
        'fios-xt8-brume-3-wifi-uploads'  = 'https://x.com/2civicswaresoft/status/2129683914453352781'
        'psgallery-manager'              = 'https://x.com/2civicswaresoft/status/2129162178447937953'
    }
    $xAdded = 0
    foreach ($slug in $missingXLinks.Keys) {
        $xUrl = $missingXLinks[$slug]
        $cardActionsPattern = "(?s)(<a class=`"btn btn-primary btn-sm`" href=`"/articles/$([regex]::Escape($slug))`">Read article</a>\s*<a class=`"btn btn-sm`" href=`"https://dev\.to/[^`"]+`" target=`"_blank`" rel=`"noopener noreferrer`">DEV</a>)(\s*</div>)"
        $m = [regex]::Match($updated, $cardActionsPattern)
        if ($m.Success -and ($m.Value -notmatch 'X\.com')) {
            $btn = "`n              <a class=`"btn btn-sm`" href=`"$xUrl`" target=`"_blank`" rel=`"noopener noreferrer`">X.com</a>"
            $updated = $updated.Substring(0, $m.Index) + $m.Groups[1].Value + $btn + $m.Groups[2].Value + $updated.Substring($m.Index + $m.Length)
            $xAdded++
        }
    }
    if ($xAdded -gt 0) { $aiChanges.Add("added $xAdded missing X.com buttons") }

    # Clean footer disclaimer whitespace/indentation
    $updatedNewFooter = $updated -replace '\n\s+<div class="wrap footer-disclaimer">(.*?)</div>\s*</footer>', "`n    <div class=`"wrap footer-disclaimer`">`$1</div>`n  </footer>"
    if ($updatedNewFooter -cne $updated) {
        $updated = $updatedNewFooter
        $aiChanges.Add('normalized footer markup')
    }

    $summary = if ($aiChanges.Count -gt 0) { $aiChanges -join '; ' } else { 'normalize line endings' }
    Write-TextFileIfChanged -Path $articlesIndexPath -Original $orig -Updated $updated -Summary $summary
}

# ---------------------------------------------------------------------------
# 12. Fix individual article HTML chrome ONLY (article bodies strictly untouched)
# ---------------------------------------------------------------------------
$articlesDir = $null
foreach ($cand in @('site/articles', 'articles')) {
    $full = Join-Path $RepoRoot $cand
    if (Test-Path -LiteralPath $full -PathType Container) {
        $articlesDir = $full
        break
    }
}

if ($articlesDir) {
    $articleFiles = Get-ChildItem -LiteralPath $articlesDir -Filter '*.html' -File |
        Where-Object { $_.Name -ne 'index.html' } |
        Sort-Object Name

    foreach ($file in $articleFiles) {
        $orig = Read-TextFile $file.FullName
        $updated = $orig -replace "`r`n", "`n"
        $origBody = Get-ArticleBodyContent $orig
        $aChanges = New-Object System.Collections.Generic.List[string]

        # 12a. Remove stale TODO comments
        if ($updated -match '(?m)^[ \t]*<!-- TODO: Replace placeholder DEV and X\.com URLs after publishing -->\n') {
            $updated = [regex]::Replace($updated, '(?m)^[ \t]*<!-- TODO: Replace placeholder DEV and X\.com URLs after publishing -->\n', '')
            $aChanges.Add('removed stale TODO')
        }

        # 12b. Add missing og:image:type matching the og:image extension
        if ($updated -notmatch '<meta property="og:image:type"') {
            $ogMatch = [regex]::Match($updated, '<meta property="og:image" content="([^"]+)">')
            if ($ogMatch.Success) {
                $imgUrl = $ogMatch.Groups[1].Value.ToLowerInvariant()
                $mime = $null
                if ($imgUrl -match '\.jpe?g$')     { $mime = 'image/jpeg' }
                elseif ($imgUrl -match '\.webp$')  { $mime = 'image/webp' }
                elseif ($imgUrl -match '\.png$')   { $mime = 'image/png' }
                if ($mime) {
                    $updated = $updated.Replace(
                        $ogMatch.Value,
                        "$($ogMatch.Value)`n  <meta property=`"og:image:type`" content=`"$mime`">"
                    )
                    $aChanges.Add("added og:image:type ($mime)")
                }
            }
        }

        # 12c. Add missing article:modified_time when JSON-LD has dateModified != datePublished
        if ($updated -notmatch '<meta property="article:modified_time"') {
            $dm = [regex]::Match($updated, '"dateModified"\s*:\s*"([^"]+)"')
            $dp = [regex]::Match($updated, '"datePublished"\s*:\s*"([^"]+)"')
            if ($dm.Success -and $dp.Success -and $dm.Groups[1].Value -ne $dp.Groups[1].Value) {
                $pubTag = [regex]::Match($updated, '<meta property="article:published_time" content="[^"]+">')
                if ($pubTag.Success) {
                    $updated = $updated.Replace(
                        $pubTag.Value,
                        "$($pubTag.Value)`n  <meta property=`"article:modified_time`" content=`"$($dm.Groups[1].Value)`">"
                    )
                    $aChanges.Add('added article:modified_time')
                }
            }
        }

        # 12d. Sync BlogPosting JSON-LD author.sameAs from archive-metadata.json
        if ($authorSameAs.Count -gt 0) {
            $sameAsLines = ($authorSameAs | ForEach-Object { "        `"$_`"" }) -join ",`n"
            $sameAsReplacement = "`"sameAs`": [`n$sameAsLines`n      ]"
            $sameAsPattern = '(?s)"sameAs": \[\s*"https://www\.gravatar\.com/reallyxylophone1e91ac5c2a"\s*\]'
            if ([regex]::IsMatch($updated, $sameAsPattern)) {
                $updated = [regex]::Replace($updated, $sameAsPattern, $sameAsReplacement)
                $aChanges.Add('synced JSON-LD author.sameAs')
            }
        }

        # 12e. Fix stray leading hard tab on pwshhost-studio post-nav
        if ($updated -match '(?m)^\t(<a class="post-nav-link is-next")') {
            $updated = [regex]::Replace($updated, '(?m)^\t(<a class="post-nav-link is-next")', '        $1')
            $aChanges.Add('fixed leading tab indentation')
        }

        # 12f. Normalize extra blank line and unindented </footer>
        $updatedNewFooter = $updated -replace '\n\s+<div class="wrap footer-disclaimer">(.*?)</div>\s*</footer>', "`n    <div class=`"wrap footer-disclaimer`">`$1</div>`n  </footer>"
        if ($updatedNewFooter -cne $updated) {
            $updated = $updatedNewFooter
            $aChanges.Add('normalized footer markup')
        }

        # SAFETY GUARD: Guarantee article body was NOT modified
        $newBody = Get-ArticleBodyContent $updated
        if ($null -ne $origBody) {
            $origBodyLf = $origBody -replace "`r`n", "`n"
            $newBodyLf  = $newBody -replace "`r`n", "`n"
            if ($origBodyLf -cne $newBodyLf) {
                throw "Safety abort: article body unexpectedly changed in $($file.Name)!"
            }
        }

        # Informational check for ReleasePulse body link (do NOT edit)
        if ($file.Name -eq 'releasepulse.html' -and $detectedRepo) {
            if ($orig -match 'github\.com/2civics/(Release-?Pulse)' -and $matches[1] -ne $detectedRepo) {
                $Notes.Add("releasepulse.html body links to 2civics/$($matches[1]) while live repo is 2civics/$detectedRepo (left untouched per request).")
            }
        }

        $summary = if ($aChanges.Count -gt 0) { $aChanges -join '; ' } else { 'normalize line endings' }
        Write-TextFileIfChanged -Path $file.FullName -Original $orig -Updated $updated -Summary $summary
    }
}

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
Write-Host ""
if ($ChangedFiles.Count -gt 0) {
    Write-Host "Updated $($ChangedFiles.Count) file(s):" -ForegroundColor Green
    foreach ($entry in $ChangedFiles) {
        Write-Host "  - $entry"
    }
} else {
    Write-Host "No files needed changes." -ForegroundColor Yellow
}

if ($Notes.Count -gt 0) {
    Write-Host ""
    Write-Host "Notes:" -ForegroundColor Yellow
    foreach ($n in $Notes) {
        Write-Host "  * $n"
    }
}

Write-Host ""
Write-Host "Done. Run 'git diff' to review changes (all article bodies were left untouched)." -ForegroundColor Cyan