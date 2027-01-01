#Requires -Version 5.1
<#
.SYNOPSIS
    Patches xpsmoker-site in place to render GitHub release notes Markdown as static GFM HTML.
.PARAMETER RepoRoot
    Path to the local xpsmoker-site repository root. Defaults to the current directory.
.PARAMETER Backup
    Creates a .bak copy next to each file before modifying it.
.EXAMPLE
    .\Patch-XpSmokerMarkdownNotes.ps1 -WhatIf
.EXAMPLE
    .\Patch-XpSmokerMarkdownNotes.ps1 -RepoRoot "C:\src\xpsmoker-site" -Backup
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

$rootPath = (Resolve-Path -LiteralPath $RepoRoot).ProviderPath

$files = [ordered]@{
    Workflow = Join-Path $rootPath '.github\workflows\sync-and-deploy.yml'
    Css      = Join-Path $rootPath 'site\site.css'
    Html     = Join-Path $rootPath 'site\index.html'
    Js       = Join-Path $rootPath 'site\app.js'
}

foreach ($entry in $files.GetEnumerator()) {
    if (-not (Test-Path -LiteralPath $entry.Value -PathType Leaf)) {
        throw "Required file not found ($($entry.Key)): $($entry.Value)"
    }
}

$pyHelpers = @'
def externalize_links(markup):
    def _patch_anchor(match):
        attrs = match.group(1)
        if not re.search(r'\bhref\s*=\s*["\']https?://', attrs, flags=re.I):
            return match.group(0)
        if not re.search(r'\btarget\s*=', attrs, flags=re.I):
            attrs += ' target="_blank"'
        rel_match = re.search(r'\brel\s*=\s*(["\'])(.*?)\1', attrs, flags=re.I)
        if rel_match:
            quote, val = rel_match.group(1), rel_match.group(2)
            tokens = val.split()
            for tok in ("noopener", "noreferrer"):
                if tok not in tokens:
                    tokens.append(tok)
            new_rel = f'rel={quote}{" ".join(tokens)}{quote}'
            attrs = attrs[:rel_match.start()] + new_rel + attrs[rel_match.end():]
        else:
            attrs += ' rel="noopener noreferrer"'
        return f"<a{attrs}>"
    return re.sub(r"<a\b([^>]*)>", _patch_anchor, markup, flags=re.I)

def render_markdown_gfm(md_text, repo_name):
    payload = json.dumps({
        "text": md_text,
        "mode": "gfm",
        "context": f"{owner}/{repo_name}" if repo_name else owner,
    }).encode("utf-8")
    headers = {
        "Accept": "application/vnd.github+json",
        "Content-Type": "application/json",
        "User-Agent": "xpsmoker-sync",
    }
    if gh_token:
        headers["Authorization"] = f"Bearer {gh_token}"
    req = urllib.request.Request(
        "https://api.github.com/markdown",
        data=payload,
        headers=headers,
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=20) as resp:
            rendered = resp.read().decode("utf-8", errors="replace").strip()
        if rendered:
            return externalize_links(rendered), True
    except Exception as exc:
        print(f"::warning::Markdown render failed for {repo_name}: {exc}")
    return esc(md_text), False
'@

$cssBlock = @'
:where(body.page-home) .notes-body {
  margin: 0;
  padding: 10px 12px 12px;
  border-top: 1px solid var(--border);
  font-family: var(--sans);
  font-size: 0.85rem;
  line-height: 1.5;
  color: var(--muted);
  overflow-wrap: anywhere;
  max-height: 280px;
  overflow-y: auto;
}

:where(body.page-home) .notes-body.is-raw {
  white-space: pre-wrap;
}

:where(body.page-home) .notes-body > :first-child {
  margin-top: 0;
}

:where(body.page-home) .notes-body > :last-child {
  margin-bottom: 0;
}

:where(body.page-home) .notes-body h1,
:where(body.page-home) .notes-body h2,
:where(body.page-home) .notes-body h3,
:where(body.page-home) .notes-body h4 {
  margin: 0.9rem 0 0.35rem;
  font-size: 0.88rem;
  font-weight: 650;
  line-height: 1.3;
  color: var(--text);
}

:where(body.page-home) .notes-body p {
  margin: 0 0 0.55rem;
}

:where(body.page-home) .notes-body ul,
:where(body.page-home) .notes-body ol {
  margin: 0 0 0.6rem;
  padding-left: 1.25rem;
}

:where(body.page-home) .notes-body li {
  margin-bottom: 0.28rem;
}

:where(body.page-home) .notes-body strong {
  color: var(--text);
  font-weight: 650;
}

:where(body.page-home) .notes-body code {
  font-family: var(--mono);
  font-size: 0.88em;
  padding: 0.08em 0.32em;
  border-radius: 4px;
  background: var(--surface);
  border: 1px solid var(--border);
  color: var(--accent);
}

:where(body.page-home) .notes-body pre {
  margin: 0.5rem 0 0.6rem;
  padding: 8px 10px;
  border-radius: 6px;
  border: 1px solid var(--border);
  background: var(--surface);
  overflow-x: auto;
  white-space: pre;
}

:where(body.page-home) .notes-body pre code {
  background: none;
  border: 0;
  padding: 0;
  color: var(--text);
  font-size: 0.84em;
}

:where(body.page-home) .notes-body blockquote {
  margin: 0.5rem 0;
  padding: 4px 10px;
  border-left: 3px solid var(--accent);
  color: var(--muted);
}

:where(body.page-home) .notes-body hr {
  border: 0;
  border-top: 1px solid var(--border);
  margin: 0.75rem 0;
}

:where(body.page-home) .notes-body table {
  width: 100%;
  border-collapse: collapse;
  margin: 0.5rem 0 0.6rem;
  font-size: 0.82rem;
}

:where(body.page-home) .notes-body th,
:where(body.page-home) .notes-body td {
  border: 1px solid var(--border);
  padding: 4px 8px;
  text-align: left;
}

:where(body.page-home) .notes-body th {
  color: var(--text);
  background: var(--surface);
}
'@

$plans = New-Object System.Collections.Generic.List[object]

# --- 1. .github/workflows/sync-and-deploy.yml ---
$ymlPath = $files.Workflow
$ymlText = Read-Utf8Text -Path $ymlPath
$ymlEol  = Get-Eol -Content $ymlText

$stepStartMarker = '- name: Pre-render static catalog into dist/index.html'
$stepEndMarker   = '- name: Update PAD 3.11 XML files'

$startIdx = $ymlText.IndexOf($stepStartMarker)
if ($startIdx -lt 0) {
    throw "Could not find step '$stepStartMarker' in $ymlPath"
}
$endIdx = $ymlText.IndexOf($stepEndMarker, $startIdx)
if ($endIdx -lt 0) {
    throw "Could not find step '$stepEndMarker' after Pre-render step in $ymlPath"
}

$pre  = $ymlText.Substring(0, $startIdx)
$step = $ymlText.Substring($startIdx, $endIdx - $startIdx)
$post = $ymlText.Substring($endIdx)

$ymlOps = New-Object System.Collections.Generic.List[string]

# 1a. env block (GH_TOKEN + OWNER)
if (-not [regex]::IsMatch($step, '(?m)^[ \t]*GH_TOKEN:[ \t]*\$\{\{')) {
    $rxEnv = [regex]::new('(?m)^([ \t]*env:[ \t]*\r?\n)([ \t]*)(SITE_URL:[^\r\n]*\r?\n)')
    if (-not $rxEnv.IsMatch($step)) {
        throw "Could not find env/SITE_URL block in Pre-render step of $ymlPath"
    }
    $step = $rxEnv.Replace($step, {
        param($m)
        $m.Groups[1].Value +
        $m.Groups[2].Value + 'GH_TOKEN: ${{ secrets.GITHUB_TOKEN }}' + $ymlEol +
        $m.Groups[2].Value + 'OWNER: "2civics"' + $ymlEol +
        $m.Groups[2].Value + $m.Groups[3].Value
    }, 1)
    $ymlOps.Add('env: GH_TOKEN & OWNER')
}

# 1b. urllib imports
if (-not [regex]::IsMatch($step, '(?m)^[ \t]*import urllib\.request\b')) {
    $rxImp = [regex]::new('(?m)^([ \t]*)import urllib\.parse[ \t]*\r?\n')
    if (-not $rxImp.IsMatch($step)) {
        throw "Could not find 'import urllib.parse' in Pre-render step of $ymlPath"
    }
    $step = $rxImp.Replace($step, {
        param($m)
        $ind = $m.Groups[1].Value
        $ind + 'import urllib.error' + $ymlEol +
        $ind + 'import urllib.parse' + $ymlEol +
        $ind + 'import urllib.request' + $ymlEol
    }, 1)
    $ymlOps.Add('imports: urllib.error/request')
}

# 1c. owner and gh_token variables
if (-not [regex]::IsMatch($step, '(?m)^[ \t]*gh_token\s*=\s*os\.environ\.get\("GH_TOKEN"')) {
    $rxVar = [regex]::new('(?m)^([ \t]*)(site_url\s*=\s*os\.environ\.get\("SITE_URL",[^\r\n]*\r?\n)')
    if (-not $rxVar.IsMatch($step)) {
        throw "Could not find site_url assignment in Pre-render step of $ymlPath"
    }
    $step = $rxVar.Replace($step, {
        param($m)
        $ind = $m.Groups[1].Value
        $m.Groups[0].Value +
        $ind + 'owner = os.environ.get("OWNER", "2civics")' + $ymlEol +
        $ind + 'gh_token = os.environ.get("GH_TOKEN", "")' + $ymlEol
    }, 1)
    $ymlOps.Add('vars: owner & gh_token')
}

# 1d. Python GFM helpers after def esc(val):
if (-not [regex]::IsMatch($step, '(?m)^[ \t]*def render_markdown_gfm\(')) {
    $rxEsc = [regex]::new('(?m)^([ \t]*)def esc\(val\):[ \t]*\r?\n[ \t]*return html\.escape\(str\(val if val is not None else ""\), quote=True\)[ \t]*\r?\n')
    if (-not $rxEsc.IsMatch($step)) {
        throw "Could not find 'def esc(val):' helper in Pre-render step of $ymlPath"
    }
    $step = $rxEsc.Replace($step, {
        param($m)
        $ind = $m.Groups[1].Value
        $indented = (($pyHelpers -split '\r?\n') | ForEach-Object {
            if ($_.Length -gt 0) { $ind + $_ } else { '' }
        }) -join $ymlEol
        $m.Groups[0].Value + $ymlEol + $indented + $ymlEol
    }, 1)
    $ymlOps.Add('helpers: externalize_links & render_markdown_gfm')
}

# 1e. Render release notes via GitHub /markdown with raw fallback + data-nosnippet
if (-not $step.Contains('render_markdown_gfm(notes, repo)')) {
    $notesPattern = '(?m)^([ \t]*)notes_html = ""[ \t]*\r?\n([ \t]*)if notes:[ \t]*\r?\n([ \t]*)notes_html = \([ \t]*\r?\n[ \t]*f''<details>''[ \t]*\r?\n[ \t]*f''<summary>Release notes</summary>''[ \t]*\r?\n[ \t]*f''<pre class="notes-body">\{esc\(notes\)\}</pre>''[ \t]*\r?\n[ \t]*f''</details>''[ \t]*\r?\n[ \t]*\)[ \t]*\r?\n'
    $rxNotes = [regex]::new($notesPattern)
    if (-not $rxNotes.IsMatch($step)) {
        throw "Could not find notes_html <pre> block in Pre-render step of $ymlPath"
    }
    $step = $rxNotes.Replace($step, {
        param($m)
        $base = $m.Groups[1].Value
        $unit = if ($m.Groups[3].Value.Length -gt $base.Length) {
            $m.Groups[3].Value.Substring($base.Length)
        } else {
            '    '
        }
        $lines = @(
            "${base}notes_html = `"`""
            "${base}if notes:"
            "${base}${unit}rendered_notes, is_rendered = render_markdown_gfm(notes, repo)"
            "${base}${unit}if is_rendered:"
            "${base}${unit}${unit}notes_html = ("
            "${base}${unit}${unit}${unit}f'<details data-nosnippet>'"
            "${base}${unit}${unit}${unit}f'<summary>Release notes</summary>'"
            "${base}${unit}${unit}${unit}f'<div class=`"notes-body`">{rendered_notes}</div>'"
            "${base}${unit}${unit}${unit}f'</details>'"
            "${base}${unit}${unit})"
            "${base}${unit}else:"
            "${base}${unit}${unit}notes_html = ("
            "${base}${unit}${unit}${unit}f'<details data-nosnippet>'"
            "${base}${unit}${unit}${unit}f'<summary>Release notes</summary>'"
            "${base}${unit}${unit}${unit}f'<pre class=`"notes-body is-raw`">{rendered_notes}</pre>'"
            "${base}${unit}${unit}${unit}f'</details>'"
            "${base}${unit}${unit})"
        )
        ($lines -join $ymlEol) + $ymlEol
    }, 1)
    $ymlOps.Add('notes_html: GFM HTML + data-nosnippet')
}

if ($ymlOps.Count -gt 0) {
    $plans.Add([pscustomobject]@{
        Path    = $ymlPath
        Action  = "Patch pre-render step ($($ymlOps -join '; '))"
        Content = $pre + $step + $post
    })
} else {
    Write-Host "[skip] $($files.Workflow) (already patched)" -ForegroundColor DarkGray
}

# --- 2. site/site.css ---
$cssPath    = $files.Css
$cssText    = Read-Utf8Text -Path $cssPath
$cssEol     = Get-Eol -Content $cssText
$cssChanged = $false

if (-not $cssText.Contains(':where(body.page-home) .notes-body.is-raw')) {
    $rxCss = [regex]::new('(?m)^:where\(body\.page-home\)\s+\.notes-body\s*\{[^}]*\}[ \t]*\r?\n?')
    if (-not $rxCss.IsMatch($cssText)) {
        throw "Could not find ':where(body.page-home) .notes-body' rule in $cssPath"
    }
    $cssReplacement = ($cssBlock -replace '\r?\n', $cssEol) + $cssEol
    $cssNew = $rxCss.Replace($cssText, $cssReplacement, 1)
    $cssChanged = $true
    $plans.Add([pscustomobject]@{
        Path    = $cssPath
        Action  = 'Replace .notes-body rule with GFM element styling and .is-raw fallback'
        Content = $cssNew
    })
} else {
    Write-Host "[skip] $cssPath (already patched)" -ForegroundColor DarkGray
}

# --- 3. site/index.html (cache-bust site.css?v=N only when CSS changes) ---
$htmlPath = $files.Html
$htmlText = Read-Utf8Text -Path $htmlPath

if ($cssChanged) {
    $rxHtml = [regex]::new('(<link\s+rel="stylesheet"\s+href="/site\.css\?v=)(\d+)(")')
    $matchHtml = $rxHtml.Match($htmlText)
    if (-not $matchHtml.Success) {
        throw "Could not find '/site.css?v=N' stylesheet link in $htmlPath"
    }
    $oldVer = [int]$matchHtml.Groups[2].Value
    $newVer = $oldVer + 1
    $htmlNew = $rxHtml.Replace($htmlText, ($matchHtml.Groups[1].Value + $newVer + $matchHtml.Groups[3].Value), 1)
    $plans.Add([pscustomobject]@{
        Path    = $htmlPath
        Action  = "Bump stylesheet cache-buster from ?v=$oldVer to ?v=$newVer"
        Content = $htmlNew
    })
} else {
    Write-Host "[skip] $htmlPath (CSS unchanged; no cache-buster bump needed)" -ForegroundColor DarkGray
}

# --- 4. site/app.js (non-SSR fallback) ---
$jsPath = $files.Js
$jsText = Read-Utf8Text -Path $jsPath

if (-not $jsText.Contains('el("pre", { className: "notes-body is-raw", text: cleanNotes })')) {
    $rxJs = [regex]::new('el\("pre",\s*\{\s*className:\s*"notes-body",\s*text:\s*cleanNotes\s*\}\)')
    if (-not $rxJs.IsMatch($jsText)) {
        throw "Could not find raw notes-body <pre> fallback in $jsPath"
    }
    $jsNew = $rxJs.Replace($jsText, 'el("pre", { className: "notes-body is-raw", text: cleanNotes })', 1)
    $plans.Add([pscustomobject]@{
        Path    = $jsPath
        Action  = 'Add is-raw class to non-SSR <pre class="notes-body"> fallback'
        Content = $jsNew
    })
} else {
    Write-Host "[skip] $jsPath (already patched)" -ForegroundColor DarkGray
}

if ($plans.Count -eq 0) {
    Write-Host 'All four files are already up to date. No changes made.' -ForegroundColor Green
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
        Write-Host "[ok] $($plan.Path) — $($plan.Action)" -ForegroundColor Green
        $applied++
    }
}

if ($applied -gt 0) {
    Write-Host ''
    Write-Host "Patched $applied file(s). Next steps:" -ForegroundColor Cyan
    Write-Host '  1. Run: git diff'
    Write-Host '  2. Commit and push to main'
    Write-Host '  3. Check the GitHub Actions log for "Pre-render static catalog into dist/index.html" (zero Markdown render warnings)'
    Write-Host '  4. View source (Ctrl+U) on https://xpsmoker.com/ and verify <div class="notes-body"> with parsed HTML tags'
}