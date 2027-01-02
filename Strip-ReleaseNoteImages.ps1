#Requires -Version 5.1
<#
.SYNOPSIS
    Strips all images from release notes on xpsmoker.com and fixes /scripts/ heading spacing.

.DESCRIPTION
    Updates only:
      1. .github/workflows/sync-and-deploy.yml (both main catalog and /scripts/ pre-render steps)
      2. site/app.js (client-side fallback cleanNotes)
      3. site/site.css (excludes .page-scripts from .page-home .brand h1 line-height: 0)
      4. site/scripts/index.html (bumps /site.css cache-bust to ?v=10)
    Leaves README screenshots, scripts-config.json, and all other HTML pages untouched.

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
$BackupRoot = Join-Path $env:TEMP ('xpsmoker-strip-rn-images-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
$BackupCreated = $false
$CssVersion = '10'

function Resolve-RepoPath([string]$RelPath) {
    return Join-Path $RepoRoot ($RelPath -replace '/', [IO.Path]::DirectorySeparatorChar)
}

function Read-Utf8([string]$Path) {
    return [System.IO.File]::ReadAllText($Path, $Utf8NoBom)
}

function Backup-Once([string]$FullPath) {
    if (-not (Test-Path -LiteralPath $FullPath)) { return }
    if (-not $script:BackupCreated) {
        New-Item -ItemType Directory -Path $BackupRoot -Force | Out-Null
        $script:BackupCreated = $true
    }
    $rootLen = $RepoRoot.TrimEnd('\', '/').Length
    $rel = $FullPath.Substring($rootLen).TrimStart('\', '/')
    $dest = Join-Path $BackupRoot $rel
    $destDir = Split-Path -Parent $dest
    if ($destDir -and -not (Test-Path -LiteralPath $destDir)) {
        New-Item -ItemType Directory -Path $destDir -Force | Out-Null
    }
    Copy-Item -LiteralPath $FullPath -Destination $dest -Force
}

function Write-RepoFile([string]$RelPath, [string]$Content, [string]$ActionLabel) {
    $full = Resolve-RepoPath $RelPath
    if ((Read-Utf8 $full) -ceq $Content) {
        Write-Host "[skip] $RelPath (already up to date)" -ForegroundColor DarkGray
        return
    }
    if ($PSCmdlet.ShouldProcess($RelPath, $ActionLabel)) {
        Backup-Once $full
        [System.IO.File]::WriteAllText($full, $Content, $Utf8NoBom)
        Write-Host "[done] $RelPath" -ForegroundColor Green
    }
}

function Detect-Newline([string]$Text) {
    if ($Text.Contains("`r`n")) { return "`r`n" }
    return "`n"
}

function Get-IndentStep([string]$Outer, [string]$Inner) {
    if ($Inner.StartsWith($Outer) -and $Inner.Length -gt $Outer.Length) {
        return $Inner.Substring($Outer.Length)
    }
    return '    '
}

# --- 0. Validate repository root ---
$RepoRoot = (Resolve-Path -LiteralPath $RepoRoot).Path
$RequiredFiles = @(
    '.github/workflows/sync-and-deploy.yml',
    'site/app.js',
    'site/site.css',
    'site/scripts/index.html'
)
foreach ($req in $RequiredFiles) {
    if (-not (Test-Path -LiteralPath (Resolve-RepoPath $req))) {
        throw "Missing expected file '$req' under '$RepoRoot'."
    }
}

# --- 1. Patch .github/workflows/sync-and-deploy.yml ---
$wfRel = '.github/workflows/sync-and-deploy.yml'
$wfOrig = Read-Utf8 (Resolve-RepoPath $wfRel)
$wf = $wfOrig -replace "\r\r\n|\r\n|\r", "`n"
$wfChanged = $false

$mainMarker = '- name: Pre-render static catalog into dist/index.html'
$scriptsMarker = '- name: Pre-render static scripts catalog into dist/scripts/index.html'
$padMarker = '- name: Update PAD 3.11 XML files'

$iMain = $wf.IndexOf($mainMarker)
$iScripts = $wf.IndexOf($scriptsMarker)
$iPad = $wf.IndexOf($padMarker)
if ($iMain -lt 0 -or $iScripts -le $iMain -or $iPad -le $iScripts) {
    throw 'Could not locate pre-render step boundaries in sync-and-deploy.yml.'
}

$partBefore = $wf.Substring(0, $iMain)
$partMain = $wf.Substring($iMain, $iScripts - $iMain)
$partScripts = $wf.Substring($iScripts, $iPad - $iScripts)
$partAfter = $wf.Substring($iPad)

# 1a. Main catalog pre-render step
if (-not $partMain.Contains('<picture\b[^>]*>.*?</picture>')) {
    $mainPat = @'
^(?<ind>[ \t]*)raw_notes = app\.get\("notes"\) if isinstance\(app\.get\("notes"\), str\) else ""(?:[ \t]*\n)+[ \t]*raw_notes = re\.sub\([\s\S]*?(?:[ \t]*\n)+[ \t]*for _line in raw_notes\.splitlines\(\):(?:[ \t]*\n)+(?<inner>[ \t]*)_s = re\.sub\([\s\S]*?(?:[ \t]*\n)+[ \t]*notes = "\\n"\.join\(clean_note_lines\)\.strip\(\)(?:[ \t]*\n)+[ \t]*notes_html = ""(?:[ \t]*\n)+[ \t]*if notes:(?:[ \t]*\n)+[ \t]*rendered_notes, is_rendered = render_markdown_gfm\(notes, repo\)(?:[ \t]*\n)+[ \t]*if is_rendered:(?:[ \t]*\n)+[ \t]*notes_html = \((?:[ \t]*\n)+[ \t]*f'<details data-nosnippet>'(?:[ \t]*\n)+[ \t]*f'<summary>Release notes</summary>'(?:[ \t]*\n)+[ \t]*f'<div class="notes-body">\{rendered_notes\}</div>'(?:[ \t]*\n)+[ \t]*f'</details>'(?:[ \t]*\n)+[ \t]*\)(?:[ \t]*\n)+[ \t]*else:(?:[ \t]*\n)+[ \t]*notes_html = \((?:[ \t]*\n)+[ \t]*f'<details data-nosnippet>'(?:[ \t]*\n)+[ \t]*f'<summary>Release notes</summary>'(?:[ \t]*\n)+[ \t]*f'<pre class="notes-body is-raw">\{rendered_notes\}</pre>'(?:[ \t]*\n)+[ \t]*f'</details>'(?:[ \t]*\n)+[ \t]*\)
'@ -replace "`r?`n", ''
    $rxMain = [regex]::new($mainPat, [System.Text.RegularExpressions.RegexOptions]::Multiline)
    $mMain = $rxMain.Match($partMain)
    if (-not $mMain.Success) {
        throw 'Could not find release-notes block inside Pre-render static catalog step.'
    }
    $ind = $mMain.Groups['ind'].Value
    $step = Get-IndentStep $ind $mMain.Groups['inner'].Value
    $mainRep = @'
__I__raw_notes = app.get("notes") if isinstance(app.get("notes"), str) else ""
__I___parts = re.split(r"(```.*?```|~~~.*?~~~)", raw_notes, flags=re.S)
__I__for _idx in range(0, len(_parts), 2):
__I____S___t = _parts[_idx]
__I____S___t = re.sub(r"<picture\b[^>]*>.*?</picture>", "", _t, flags=re.I | re.S)
__I____S___t = re.sub(r"""<img\b(?:"[^"]*"|'[^']*'|[^>'"])*>""", "", _t, flags=re.I | re.S)
__I____S___t = re.sub(r"""<a\b(?:"[^"]*"|'[^']*'|[^>'"])*>\s*</a>""", "", _t, flags=re.I | re.S)
__I____S___t = re.sub(
__I____S____S__r"""\[!\[[^\]]*\]\(\s*(?:<[^>]+>|[^)\s]+)(?:\s+(?:"[^"]*"|'[^']*'))?\s*\)\]\(\s*(?:<[^>]+>|[^)\s]+)(?:\s+(?:"[^"]*"|'[^']*'))?\s*\)""",
__I____S____S__"",
__I____S____S___t,
__I____S____S__flags=re.I,
__I____S__)
__I____S___t = re.sub(
__I____S____S__r"""!\[[^\]]*\]\(\s*(?:<[^>]+>|[^)\s]+)(?:\s+(?:"[^"]*"|'[^']*'))?\s*\)""",
__I____S____S__"",
__I____S____S___t,
__I____S____S__flags=re.I,
__I____S__)
__I____S___t = re.sub(r"\[!\[[^\]]*\]\[[^\]]*\]\]\([^)]*\)", "", _t)
__I____S___t = re.sub(r"\[!\[[^\]]*\]\[[^\]]*\]\]\[[^\]]*\]", "", _t)
__I____S___t = re.sub(r"!\[[^\]]*\]\[[^\]]*\]", "", _t)
__I____S___parts[_idx] = _t
__I__raw_notes = "".join(_parts)
__I__clean_note_lines = []
__I__for _s in raw_notes.splitlines():
__I____S__if "github.com/user-attachments/" in _s.lower():
__I____S____S__continue
__I____S___stripped = _s.strip()
__I____S__if re.fullmatch(r"</?(p|div|br)\b[^>]*>", _stripped, flags=re.I):
__I____S____S__continue
__I____S__if re.fullmatch(r"<(p|div)\b[^>]*>\s*</\1>", _stripped, flags=re.I):
__I____S____S__continue
__I____S__clean_note_lines.append(_s)
__I__notes = re.sub(r"\n{3,}", "\n\n", "\n".join(clean_note_lines).strip())
__I__notes_html = ""
__I__if notes:
__I____S__rendered_notes, is_rendered = render_markdown_gfm(notes, repo)
__I____S__if is_rendered:
__I____S____S__rendered_notes = re.sub(r"<picture\b[^>]*>.*?</picture>", "", rendered_notes, flags=re.I | re.S)
__I____S____S__rendered_notes = re.sub(r"""<img\b(?:"[^"]*"|'[^']*'|[^>'"])*>""", "", rendered_notes, flags=re.I | re.S)
__I____S____S__rendered_notes = re.sub(r"""<a\b(?:"[^"]*"|'[^']*'|[^>'"])*>\s*</a>""", "", rendered_notes, flags=re.I | re.S)
__I____S____S__rendered_notes = re.sub(r"<(p|div)\b[^>]*>\s*</\1>", "", rendered_notes, flags=re.I | re.S).strip()
__I____S__if rendered_notes:
__I____S____S__if is_rendered:
__I____S____S____S__notes_html = (
__I____S____S____S____S__f'<details data-nosnippet>'
__I____S____S____S____S__f'<summary>Release notes</summary>'
__I____S____S____S____S__f'<div class="notes-body">{rendered_notes}</div>'
__I____S____S____S____S__f'</details>'
__I____S____S____S__)
__I____S____S__else:
__I____S____S____S__notes_html = (
__I____S____S____S____S__f'<details data-nosnippet>'
__I____S____S____S____S__f'<summary>Release notes</summary>'
__I____S____S____S____S__f'<pre class="notes-body is-raw">{rendered_notes}</pre>'
__I____S____S____S____S__f'</details>'
__I____S____S____S__)
'@
    $mainRep = ($mainRep -replace "`r?`n", "`n").Replace('__I__', $ind).Replace('__S__', $step)
    $partMain = $partMain.Substring(0, $mMain.Index) + $mainRep + $partMain.Substring($mMain.Index + $mMain.Length)
    $wfChanged = $true
} else {
    Write-Host '[skip] sync-and-deploy.yml (main catalog release notes already patched)' -ForegroundColor DarkGray
}

# 1b. Scripts catalog pre-render step
if (-not $partScripts.Contains('<picture\b[^>]*>.*?</picture>')) {
    $scrPat = @'
^(?<ind>[ \t]*)raw_notes = str\(item\.get\("notes"\) or ""\)(?:[ \t]*\n)+[ \t]*raw_notes = re\.sub\(r"<img\\b\[\^>\]\*github\\\.com/user-attachments/\[\^>\]\*>", "", raw_notes, flags=re\.I \| re\.S\)(?:[ \t]*\n)+[ \t]*clean_lines = \[ln for ln in raw_notes\.splitlines\(\) if "github\.com/user-attachments/" not in ln\.lower\(\)\](?:[ \t]*\n)+[ \t]*notes = "\\n"\.join\(clean_lines\)\.strip\(\)(?:[ \t]*\n)+[ \t]*notes_html = ""(?:[ \t]*\n)+[ \t]*if notes:(?:[ \t]*\n)+(?<inner>[ \t]*)r_notes, is_gfm = render_md\(notes, repo\)(?:[ \t]*\n)+[ \t]*tag = "div" if is_gfm else "pre"(?:[ \t]*\n)+[ \t]*cls = "notes-body" if is_gfm else "notes-body is-raw"(?:[ \t]*\n)+[ \t]*notes_html = f'<details data-nosnippet><summary>Release notes</summary><\{tag\} class="\{cls\}">\{r_notes\}</\{tag\}></details>'
'@ -replace "`r?`n", ''
    $rxScr = [regex]::new($scrPat, [System.Text.RegularExpressions.RegexOptions]::Multiline)
    $mScr = $rxScr.Match($partScripts)
    if (-not $mScr.Success) {
        throw 'Could not find release-notes block inside Pre-render static scripts catalog step.'
    }
    $ind = $mScr.Groups['ind'].Value
    $step = Get-IndentStep $ind $mScr.Groups['inner'].Value
    $scrRep = @'
__I__raw_notes = str(item.get("notes") or "")
__I___parts = re.split(r"(```.*?```|~~~.*?~~~)", raw_notes, flags=re.S)
__I__for _idx in range(0, len(_parts), 2):
__I____S___t = _parts[_idx]
__I____S___t = re.sub(r"<picture\b[^>]*>.*?</picture>", "", _t, flags=re.I | re.S)
__I____S___t = re.sub(r"""<img\b(?:"[^"]*"|'[^']*'|[^>'"])*>""", "", _t, flags=re.I | re.S)
__I____S___t = re.sub(r"""<a\b(?:"[^"]*"|'[^']*'|[^>'"])*>\s*</a>""", "", _t, flags=re.I | re.S)
__I____S___t = re.sub(
__I____S____S__r"""\[!\[[^\]]*\]\(\s*(?:<[^>]+>|[^)\s]+)(?:\s+(?:"[^"]*"|'[^']*'))?\s*\)\]\(\s*(?:<[^>]+>|[^)\s]+)(?:\s+(?:"[^"]*"|'[^']*'))?\s*\)""",
__I____S____S__"",
__I____S____S___t,
__I____S____S__flags=re.I,
__I____S__)
__I____S___t = re.sub(
__I____S____S__r"""!\[[^\]]*\]\(\s*(?:<[^>]+>|[^)\s]+)(?:\s+(?:"[^"]*"|'[^']*'))?\s*\)""",
__I____S____S__"",
__I____S____S___t,
__I____S____S__flags=re.I,
__I____S__)
__I____S___t = re.sub(r"\[!\[[^\]]*\]\[[^\]]*\]\]\([^)]*\)", "", _t)
__I____S___t = re.sub(r"\[!\[[^\]]*\]\[[^\]]*\]\]\[[^\]]*\]", "", _t)
__I____S___t = re.sub(r"!\[[^\]]*\]\[[^\]]*\]", "", _t)
__I____S___parts[_idx] = _t
__I__raw_notes = "".join(_parts)
__I__clean_lines = []
__I__for _s in raw_notes.splitlines():
__I____S__if "github.com/user-attachments/" in _s.lower():
__I____S____S__continue
__I____S___stripped = _s.strip()
__I____S__if re.fullmatch(r"</?(p|div|br)\b[^>]*>", _stripped, flags=re.I):
__I____S____S__continue
__I____S__if re.fullmatch(r"<(p|div)\b[^>]*>\s*</\1>", _stripped, flags=re.I):
__I____S____S__continue
__I____S__clean_lines.append(_s)
__I__notes = re.sub(r"\n{3,}", "\n\n", "\n".join(clean_lines).strip())
__I__notes_html = ""
__I__if notes:
__I____S__r_notes, is_gfm = render_md(notes, repo)
__I____S__if is_gfm:
__I____S____S__r_notes = re.sub(r"<picture\b[^>]*>.*?</picture>", "", r_notes, flags=re.I | re.S)
__I____S____S__r_notes = re.sub(r"""<img\b(?:"[^"]*"|'[^']*'|[^>'"])*>""", "", r_notes, flags=re.I | re.S)
__I____S____S__r_notes = re.sub(r"""<a\b(?:"[^"]*"|'[^']*'|[^>'"])*>\s*</a>""", "", r_notes, flags=re.I | re.S)
__I____S____S__r_notes = re.sub(r"<(p|div)\b[^>]*>\s*</\1>", "", r_notes, flags=re.I | re.S).strip()
__I____S__if r_notes:
__I____S____S__tag = "div" if is_gfm else "pre"
__I____S____S__cls = "notes-body" if is_gfm else "notes-body is-raw"
__I____S____S__notes_html = f'<details data-nosnippet><summary>Release notes</summary><{tag} class="{cls}">{r_notes}</{tag}></details>'
'@
    $scrRep = ($scrRep -replace "`r?`n", "`n").Replace('__I__', $ind).Replace('__S__', $step)
    $partScripts = $partScripts.Substring(0, $mScr.Index) + $scrRep + $partScripts.Substring($mScr.Index + $mScr.Length)
    $wfChanged = $true
} else {
    Write-Host '[skip] sync-and-deploy.yml (scripts catalog release notes already patched)' -ForegroundColor DarkGray
}

if ($wfChanged) {
    $wfNew = $partBefore + $partMain + $partScripts + $partAfter
    $badCont = [regex]::Matches($wfNew, '\\[ \t]*\n[ \t]*\n').Count
    if ($badCont -gt 0) {
        throw "Detected $badCont broken backslash continuation(s) in sync-and-deploy.yml."
    }
    Write-RepoFile $wfRel $wfNew 'Strip all images from release notes in both pre-render steps'
}

# --- 2. Patch site/app.js (client-side fallback) ---
$appJsRel = 'site/app.js'
$appJs = Read-Utf8 (Resolve-RepoPath $appJsRel)
$ajNl = Detect-Newline $appJs

if (-not $appJs.Contains('<picture\b[^>]*>')) {
    $ajPat = '^(?<ind>[ \t]*)const cleanNotes = app\.notes\r?\n[ \t]*\.replace\(/<img\\b\[\^>\]\*github\\\.com\\/user-attachments\\/\[\^>\]\*>/gi, ""\)\r?\n[ \t]*\.split\(/\\r\?\\n/\)\r?\n[ \t]*\.filter\(\(line\) => !line\.toLowerCase\(\)\.includes\("github\.com/user-attachments/"\)\)\r?\n[ \t]*\.join\("\\n"\)\r?\n[ \t]*\.trim\(\);'
    $rxAj = [regex]::new($ajPat, [System.Text.RegularExpressions.RegexOptions]::Multiline)
    $mAj = $rxAj.Match($appJs)
    if (-not $mAj.Success) {
        throw 'Could not find cleanNotes block in site/app.js.'
    }
    $ind = $mAj.Groups['ind'].Value
    $ajRep = @'
__I__const cleanNotes = app.notes
__I__  .split(/(```[\s\S]*?```|~~~[\s\S]*?~~~)/)
__I__  .map((part, idx) => {
__I__    if (idx % 2 === 1) return part;
__I__    return part
__I__      .replace(/<picture\b[^>]*>[\s\S]*?<\/picture>/gi, "")
__I__      .replace(/<img\b(?:"[^"]*"|'[^']*'|[^>'"])*>/gi, "")
__I__      .replace(/<a\b(?:"[^"]*"|'[^']*'|[^>'"])*>\s*<\/a>/gi, "")
__I__      .replace(/\[!\[[^\]]*\]\(\s*(?:<[^>]+>|[^)\s]+)(?:\s+(?:"[^"]*"|'[^']*'))?\s*\)\]\(\s*(?:<[^>]+>|[^)\s]+)(?:\s+(?:"[^"]*"|'[^']*'))?\s*\)/gi, "")
__I__      .replace(/!\[[^\]]*\]\(\s*(?:<[^>]+>|[^)\s]+)(?:\s+(?:"[^"]*"|'[^']*'))?\s*\)/gi, "")
__I__      .replace(/\[!\[[^\]]*\]\[[^\]]*\]\]\([^)]*\)/g, "")
__I__      .replace(/\[!\[[^\]]*\]\[[^\]]*\]\]\[[^\]]*\]/g, "")
__I__      .replace(/!\[[^\]]*\]\[[^\]]*\]/g, "");
__I__  })
__I__  .join("")
__I__  .split(/\r?\n/)
__I__  .filter((line) => {
__I__    const s = line.trim();
__I__    if (s.toLowerCase().includes("github.com/user-attachments/")) return false;
__I__    if (/^<\/?(p|div|br)\b[^>]*>$/i.test(s)) return false;
__I__    if (/^<(p|div)\b[^>]*>\s*<\/\1>$/i.test(s)) return false;
__I__    return true;
__I__  })
__I__  .join("\n")
__I__  .replace(/\n{3,}/g, "\n\n")
__I__  .trim();
'@
    $ajRep = ($ajRep -replace "`r?`n", $ajNl).Replace('__I__', $ind)
    $appJsNew = $appJs.Substring(0, $mAj.Index) + $ajRep + $appJs.Substring($mAj.Index + $mAj.Length)
    Write-RepoFile $appJsRel $appJsNew 'Strip all images from release notes in app.js fallback'
} else {
    Write-Host '[skip] site/app.js (already patched)' -ForegroundColor DarkGray
}

# --- 3. Fix /scripts/ header spacing in site/site.css ---
$cssRel = 'site/site.css'
$css = Read-Utf8 (Resolve-RepoPath $cssRel)
$oldSel = ':where(body.page-home) .brand h1 {'
$newSel = ':where(body.page-home:not(.page-scripts)) .brand h1 {'

if ($css.Contains($newSel)) {
    Write-Host "[skip] $cssRel (brand h1 selector already fixed)" -ForegroundColor DarkGray
} elseif ($css.Contains($oldSel)) {
    Write-RepoFile $cssRel $css.Replace($oldSel, $newSel) 'Exclude .page-scripts from .page-home .brand h1 line-height: 0'
} else {
    throw "Could not find '$oldSel' in $cssRel."
}

# --- 4. Bump site.css cache-bust to ?v=10 on site/scripts/index.html only ---
$scrHtmlRel = 'site/scripts/index.html'
$scrHtml = Read-Utf8 (Resolve-RepoPath $scrHtmlRel)
$scrHtmlNew = [regex]::Replace($scrHtml, 'href="/site\.css(?:\?v=\d+)?"', "href=`"/site.css?v=$CssVersion`"")
Write-RepoFile $scrHtmlRel $scrHtmlNew "Bump site.css to ?v=$CssVersion on /scripts/ only"

Write-Host ''
if ($BackupCreated) {
    Write-Host "Backups saved to: $BackupRoot" -ForegroundColor Cyan
}
Write-Host 'Done. Review with git diff -w, remove this .ps1 from the repo if inside it, then commit & push to main.' -ForegroundColor Cyan
