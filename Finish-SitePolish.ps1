<#
.SYNOPSIS
    All-in-one polish script for xpsmoker.com article pages and assets.

.DESCRIPTION
    Performs the full polish pass safely and idempotently (UTF-8 without BOM,
    preserving each file's existing line endings, with full -WhatIf support):
      1. Moves any stray .ps1 / .psm1 helper scripts out of site\ into the repo root
         so Cloudflare Pages does not publish them. (Identical duplicates are removed;
         conflicting files with different contents are flagged and left untouched.)
      2. Optionally downscales site\articles\img\xfinity-fios-mid-split-cover.webp
         from 2048x819 to 1200x480 WebP (preserving exact 5:2 ratio) if ImageMagick
         (magick), ffmpeg, libwebp (dwebp + cwebp), or Python with Pillow is installed.
         If none is available, keeps the original file cleanly without error.
      3. Syncs cover image dimensions (og:image:width/height, cover <img> width/height,
         and site\articles\index.html card thumbnail width/height) to the REAL pixel
         dimensions of every article's cover image on disk.
      4. Fixes security-audit-system-repair-studio.html:
         - Aligns JSON-LD "keywords" with article:tag / .badge-tag
           ("powershell, windows, security, opensource").
         - Restores the missing Install-Script code block (with Copy button),
           PowerShell Desktop Shortcut Creator note, and GitHub repo link paragraph.
      5. Adds "aspect-ratio: 1000 / 420;" to ".cover-btn img" across every article
         HTML page so all cover banners render at one uniform height (matching
         .article-thumb on /articles/) with object-fit: cover and no stretching.
      6. Runs Audit-SitePages-v3.ps1 automatically at the end if found in the repo root
         (unless -WhatIf or -SkipAudit is passed).

.EXAMPLE
    .\Finish-SitePolish.ps1 -WhatIf
    .\Finish-SitePolish.ps1
    .\Finish-SitePolish.ps1 -SkipResize
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$SitePath,
    [int]$MaxCoverWidth = 1200,
    [int]$WebpQuality = 85,
    [switch]$SkipResize,
    [switch]$SkipCss,
    [switch]$SkipMoveScripts,
    [switch]$SkipAudit
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# Auto-detect site\ folder whether run from xpsmoker-site\, site\, or site\articles\
if (-not $SitePath) {
    if (Test-Path -LiteralPath ".\site\articles\index.html") {
        $SitePath = ".\site"
    } elseif (Test-Path -LiteralPath ".\articles\index.html") {
        $SitePath = "."
    } elseif (Test-Path -LiteralPath ".\index.html") {
        $SitePath = ".."
    } else {
        throw "Could not find site\articles\index.html. Run from xpsmoker-site\, site\, or site\articles\, or pass -SitePath."
    }
}

$siteDir     = (Resolve-Path -LiteralPath $SitePath).ProviderPath
$repoRoot    = Split-Path -Path $siteDir -Parent
$articlesDir = Join-Path $siteDir "articles"
$indexPath   = Join-Path $articlesDir "index.html"
$utf8NoBom   = [System.Text.UTF8Encoding]::new($false)

function Replace-First {
    param([string]$InputText, [string]$Pattern, [string]$Replacement)
    $rx = [regex]::new($Pattern)
    return $rx.Replace($InputText, $Replacement, 1)
}

function Replace-FirstEval {
    param([string]$InputText, [string]$Pattern, [System.Text.RegularExpressions.MatchEvaluator]$Evaluator)
    $rx = [regex]::new($Pattern)
    return $rx.Replace($InputText, $Evaluator, 1)
}

function Get-AttrVal {
    param([string]$Tag, [string]$Name)
    $m = [regex]::Match($Tag, '(?is)(?:^|\s)' + [regex]::Escape($Name) + '\s*=\s*"([^"]*)"')
    if ($m.Success) { return $m.Groups[1].Value }
    $m = [regex]::Match($Tag, "(?is)(?:^|\s)" + [regex]::Escape($Name) + "\s*=\s*'([^']*)'")
    if ($m.Success) { return $m.Groups[1].Value }
    return $null
}

function Get-UInt24LE {
    param([byte[]]$b, [int]$off)
    return ([int]$b[$off]) -bor ([int]$b[$off + 1] -shl 8) -bor ([int]$b[$off + 2] -shl 16)
}

function Get-ImageSizeFast {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    [byte[]]$b = [System.IO.File]::ReadAllBytes($Path)
    $len = $b.Length
    if ($len -lt 12) { return $null }

    # PNG
    if ($len -ge 24 -and $b[0] -eq 0x89 -and $b[1] -eq 0x50 -and $b[2] -eq 0x4E -and $b[3] -eq 0x47) {
        $w = ([int]$b[16] -shl 24) -bor ([int]$b[17] -shl 16) -bor ([int]$b[18] -shl 8) -bor [int]$b[19]
        $h = ([int]$b[20] -shl 24) -bor ([int]$b[21] -shl 16) -bor ([int]$b[22] -shl 8) -bor [int]$b[23]
        return [pscustomobject]@{ Format = "PNG"; Width = $w; Height = $h; Bytes = $len }
    }

    # GIF
    if ($len -ge 10 -and $b[0] -eq 0x47 -and $b[1] -eq 0x49 -and $b[2] -eq 0x46) {
        $w = [int]$b[6] -bor ([int]$b[7] -shl 8)
        $h = [int]$b[8] -bor ([int]$b[9] -shl 8)
        return [pscustomobject]@{ Format = "GIF"; Width = $w; Height = $h; Bytes = $len }
    }

    # JPEG
    if ($b[0] -eq 0xFF -and $b[1] -eq 0xD8) {
        $i = 2
        while ($i + 9 -lt $len) {
            if ($b[$i] -ne 0xFF) { $i++; continue }
            while ($i -lt $len -and $b[$i] -eq 0xFF) { $i++ }
            if ($i -ge $len) { break }
            $marker = $b[$i]
            $i++
            if ($marker -eq 0xD9 -or $marker -eq 0xDA) { break }
            if ($i + 2 -gt $len) { break }
            $segLen = ([int]$b[$i] -shl 8) -bor [int]$b[$i + 1]
            if ($marker -in @(0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF)) {
                if ($i + 7 -lt $len) {
                    $h = ([int]$b[$i + 3] -shl 8) -bor [int]$b[$i + 4]
                    $w = ([int]$b[$i + 5] -shl 8) -bor [int]$b[$i + 6]
                    return [pscustomobject]@{ Format = "JPEG"; Width = $w; Height = $h; Bytes = $len }
                }
            }
            if ($segLen -lt 2) { break }
            $i += $segLen
        }
        return $null
    }

    # WebP (RIFF....WEBP)
    if ($len -ge 30 -and $b[0] -eq 0x52 -and $b[1] -eq 0x49 -and $b[2] -eq 0x46 -and $b[3] -eq 0x46 -and
        $b[8] -eq 0x57 -and $b[9] -eq 0x45 -and $b[10] -eq 0x42 -and $b[11] -eq 0x50) {
        $chunk = [System.Text.Encoding]::ASCII.GetString($b, 12, 4)
        if ($chunk -eq "VP8X" -and $len -ge 30) {
            $w = (Get-UInt24LE -b $b -off 24) + 1
            $h = (Get-UInt24LE -b $b -off 27) + 1
            return [pscustomobject]@{ Format = "WEBP"; Width = $w; Height = $h; Bytes = $len }
        }
        if ($chunk -eq "VP8L" -and $len -ge 25 -and $b[20] -eq 0x2F) {
            $bits = [int]$b[21] -bor ([int]$b[22] -shl 8) -bor ([int]$b[23] -shl 16) -bor (([int]$b[24] -band 0x0F) -shl 24)
            $w = ($bits -band 0x3FFF) + 1
            $h = (($bits -shr 14) -band 0x3FFF) + 1
            return [pscustomobject]@{ Format = "WEBP"; Width = $w; Height = $h; Bytes = $len }
        }
        if ($chunk -eq "VP8 " -and $len -ge 30 -and $b[23] -eq 0x9D -and $b[24] -eq 0x01 -and $b[25] -eq 0x2A) {
            $w = ([int]$b[26] -bor ([int]$b[27] -shl 8)) -band 0x3FFF
            $h = ([int]$b[28] -bor ([int]$b[29] -shl 8)) -band 0x3FFF
            return [pscustomobject]@{ Format = "WEBP"; Width = $w; Height = $h; Bytes = $len }
        }
    }

    return $null
}

function Find-WebpResizer {
    $magick = Get-Command magick -ErrorAction SilentlyContinue
    if ($magick) { return [pscustomobject]@{ Kind = "magick"; Exe = $magick.Source } }

    $ffmpeg = Get-Command ffmpeg -ErrorAction SilentlyContinue
    if ($ffmpeg) { return [pscustomobject]@{ Kind = "ffmpeg"; Exe = $ffmpeg.Source } }

    $dwebp = Get-Command dwebp -ErrorAction SilentlyContinue
    $cwebp = Get-Command cwebp -ErrorAction SilentlyContinue
    if ($dwebp -and $cwebp) {
        return [pscustomobject]@{ Kind = "libwebp"; Exe = $cwebp.Source; Dwebp = $dwebp.Source }
    }

    foreach ($pyName in @("py", "python", "python3")) {
        $pyCmd = Get-Command $pyName -ErrorAction SilentlyContinue
        if (-not $pyCmd) { continue }
        try {
            $probe = & $pyCmd.Source -c "from PIL import Image; print('PIL_OK')" 2>$null
            if ($LASTEXITCODE -eq 0 -and ($probe | Out-String).Trim() -eq "PIL_OK") {
                return [pscustomobject]@{ Kind = "pillow"; Exe = $pyCmd.Source }
            }
        } catch {
            # Ignore Store alias stubs or broken interpreters
        }
    }

    return $null
}

function Invoke-WebpResize {
    param(
        [object]$Tool,
        [string]$SrcPath,
        [int]$TargetW,
        [int]$TargetH,
        [int]$Quality
    )
    $tmpDir  = [System.IO.Path]::GetTempPath()
    $tmpWebp = [System.IO.Path]::Combine($tmpDir, "xpsmoker_resize_${PID}.webp")
    $tmpPng  = [System.IO.Path]::Combine($tmpDir, "xpsmoker_resize_${PID}.png")

    try {
        switch ($Tool.Kind) {
            "magick" {
                & $Tool.Exe $SrcPath -resize "${TargetW}x${TargetH}!" -quality $Quality $tmpWebp
            }
            "ffmpeg" {
                & $Tool.Exe -y -loglevel error -i $SrcPath -vf "scale=${TargetW}:${TargetH}:flags=lanczos" -c:v libwebp -quality $Quality $tmpWebp
            }
            "libwebp" {
                & $Tool.Dwebp -quiet $SrcPath -o $tmpPng
                if ($LASTEXITCODE -ne 0) { throw "dwebp failed with exit code $LASTEXITCODE." }
                & $Tool.Exe -quiet -q $Quality -resize $TargetW $TargetH $tmpPng -o $tmpWebp
            }
            "pillow" {
                $pyScript = "import sys; from PIL import Image; im = Image.open(sys.argv[1]); im = im.resize((int(sys.argv[2]), int(sys.argv[3])), Image.Resampling.LANCZOS); im.save(sys.argv[4], 'WEBP', quality=int(sys.argv[5]), method=6)"
                & $Tool.Exe -c $pyScript $SrcPath $TargetW $TargetH $tmpWebp $Quality
            }
            default {
                throw "Unknown resizer tool kind: $($Tool.Kind)"
            }
        }

        if ($LASTEXITCODE -ne 0) {
            throw "$($Tool.Kind) exited with code $LASTEXITCODE."
        }
        if (-not (Test-Path -LiteralPath $tmpWebp -PathType Leaf)) {
            throw "$($Tool.Kind) did not produce output file."
        }

        $origInfo = Get-ImageSizeFast $SrcPath
        $newInfo  = Get-ImageSizeFast $tmpWebp
        if (-not $newInfo -or $newInfo.Format -ne "WEBP" -or $newInfo.Width -ne $TargetW -or $newInfo.Height -ne $TargetH) {
            throw "Resized output validation failed (got $(if ($newInfo) { "$($newInfo.Format) $($newInfo.Width)x$($newInfo.Height)" } else { "unreadable" }))."
        }

        if ($newInfo.Bytes -ge $origInfo.Bytes) {
            Write-Host "  [skip] Resized WebP ($($newInfo.Bytes) bytes) was not smaller than original ($($origInfo.Bytes) bytes); keeping original."
            return $false
        }

        [System.IO.File]::Copy($tmpWebp, $SrcPath, $true)
        $savedKb = [Math]::Round(($origInfo.Bytes - $newInfo.Bytes) / 1024, 1)
        Write-Host ("  [ok]   Downscaled {0}: {1}x{2} ({3:N1} KB) -> {4}x{5} ({6:N1} KB, saved {7:N1} KB) via {8}" -f `
            (Split-Path -Leaf $SrcPath), $origInfo.Width, $origInfo.Height, ($origInfo.Bytes / 1024), `
            $newInfo.Width, $newInfo.Height, ($newInfo.Bytes / 1024), $savedKb, $Tool.Kind)
        return $true
    } finally {
        foreach ($tf in @($tmpWebp, $tmpPng)) {
            if (Test-Path -LiteralPath $tf) { Remove-Item -LiteralPath $tf -Force -ErrorAction SilentlyContinue }
        }
    }
}

function Update-ImgTagDims {
    param([string]$Html, [string]$ImgSrc, [string]$Width, [string]$Height)
    $esc = [regex]::Escape($ImgSrc)
    $pat = '(?is)<img\b[^>]*\bsrc="' + $esc + '"[^>]*>'
    return [regex]::Replace($Html, $pat, {
        param($m)
        $tag = $m.Value
        $tag = Replace-First -InputText $tag -Pattern '(?is)(\bwidth=")\d+(")'  -Replacement ('${1}' + $Width  + '${2}')
        $tag = Replace-First -InputText $tag -Pattern '(?is)(\bheight=")\d+(")' -Replacement ('${1}' + $Height + '${2}')
        return $tag
    })
}

Write-Host "=== XPsmoker Site Polish ==="
Write-Host "Repo root : $repoRoot"
Write-Host "Site dir  : $siteDir`n"

# ------------------------------------------------------------------------------
# Step 1: Move stray .ps1 / .psm1 helper scripts out of site\ into repo root
# ------------------------------------------------------------------------------
if (-not $SkipMoveScripts) {
    Write-Host "[1/5] Checking for helper scripts inside site\..."
    $strayScripts = @(Get-ChildItem -LiteralPath $siteDir -Recurse -File | Where-Object {
        $_.Extension -in @(".ps1", ".psm1")
    })
    if ($strayScripts.Count -eq 0) {
        Write-Host "  [skip] No .ps1/.psm1 files found inside site\."
    } else {
        foreach ($sf in $strayScripts) {
            $dest = Join-Path $repoRoot $sf.Name
            if (Test-Path -LiteralPath $dest -PathType Leaf) {
                $srcHash  = (Get-FileHash -LiteralPath $sf.FullName -Algorithm SHA256).Hash
                $destHash = (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash
                if ($srcHash -eq $destHash) {
                    if ($PSCmdlet.ShouldProcess($sf.FullName, "Remove identical duplicate (already in repo root)")) {
                        Remove-Item -LiteralPath $sf.FullName -Force
                        Write-Host "  [ok]   Removed identical duplicate from site\: $($sf.Name)"
                    } else {
                        Write-Host "  [plan] Would remove identical duplicate from site\: $($sf.Name)"
                    }
                } else {
                    Write-Warning "  [warn] Conflict: $($sf.Name) exists in BOTH site\ ($($sf.LastWriteTime)) and repo root ($((Get-Item -LiteralPath $dest).LastWriteTime)) with different contents. Move it manually."
                }
            } else {
                if ($PSCmdlet.ShouldProcess($sf.FullName, "Move to $dest")) {
                    Move-Item -LiteralPath $sf.FullName -Destination $dest
                    Write-Host "  [ok]   Moved $($sf.Name) -> $repoRoot"
                } else {
                    Write-Host "  [plan] Would move $($sf.Name) -> $repoRoot"
                }
            }
        }
    }
} else {
    Write-Host "[1/5] Skipping stray script check (-SkipMoveScripts)."
}

# ------------------------------------------------------------------------------
# Step 2: Optional downscale of oversized xfinity-fios-mid-split-cover.webp
# ------------------------------------------------------------------------------
Write-Host "`n[2/5] Checking xfinity-fios-mid-split-cover.webp size..."
$xfinityCover = Join-Path $articlesDir "img\xfinity-fios-mid-split-cover.webp"
$plannedDims  = @{}

if (-not $SkipResize -and (Test-Path -LiteralPath $xfinityCover -PathType Leaf)) {
    $xInfo = Get-ImageSizeFast $xfinityCover
    if ($xInfo -and $xInfo.Format -eq "WEBP" -and $xInfo.Width -gt $MaxCoverWidth) {
        $targetW = $MaxCoverWidth
        $targetH = [int][Math]::Round($targetW * $xInfo.Height / $xInfo.Width)
        $resizer = Find-WebpResizer
        if ($resizer) {
            if ($PSCmdlet.ShouldProcess($xfinityCover, "Downscale $($xInfo.Width)x$($xInfo.Height) -> ${targetW}x${TargetH} via $($resizer.Kind)")) {
                try {
                    $didResize = Invoke-WebpResize -Tool $resizer -SrcPath $xfinityCover -TargetW $targetW -TargetH $targetH -Quality $WebpQuality
                    if ($didResize) {
                        $plannedDims["/articles/img/xfinity-fios-mid-split-cover.webp"] = @{ Width = [string]$targetW; Height = [string]$targetH }
                    }
                } catch {
                    Write-Warning "  [warn] Resize failed ($($_.Exception.Message)); keeping original $($xInfo.Width)x$($xInfo.Height) file."
                }
            } else {
                Write-Host ("  [plan] Would downscale xfinity-fios-mid-split-cover.webp: {0}x{1} ({2:N1} KB) -> {3}x{4} via {5}" -f `
                    $xInfo.Width, $xInfo.Height, ($xInfo.Bytes / 1024), $targetW, $targetH, $resizer.Kind)
                $plannedDims["/articles/img/xfinity-fios-mid-split-cover.webp"] = @{ Width = [string]$targetW; Height = [string]$targetH }
            }
        } else {
            Write-Host "  [info] No WebP encoder found (magick, ffmpeg, dwebp+cwebp, or Python+Pillow). Keeping $($xInfo.Width)x$($xInfo.Height) and matching HTML to it."
            Write-Host "         (Optional: install one via 'winget install Gyan.FFmpeg' or 'winget install ImageMagick.ImageMagick' and re-run.)"
        }
    } elseif ($xInfo) {
        Write-Host "  [skip] xfinity-fios-mid-split-cover.webp is already $($xInfo.Width)x$($xInfo.Height) (<= ${MaxCoverWidth}px wide)."
    }
} elseif ($SkipResize) {
    Write-Host "  [skip] Resize skipped (-SkipResize)."
} else {
    Write-Host "  [skip] xfinity-fios-mid-split-cover.webp not found."
}

# ------------------------------------------------------------------------------
# Step 3 & 4 & 5: Update article pages (cover dims, security-audit fixes, CSS)
# ------------------------------------------------------------------------------
Write-Host "`n[3/5] Updating article pages (cover dims, security-audit content/keywords, uniform cover CSS)..."
$articleFiles = @(Get-ChildItem -LiteralPath $articlesDir -Filter "*.html" -File | Where-Object { $_.Name -ne "index.html" } | Sort-Object Name)
$indexDimSpecs = [System.Collections.Generic.List[object]]::new()
$htmlChanged = 0

foreach ($file in $articleFiles) {
    $slug    = [System.IO.Path]::GetFileNameWithoutExtension($file.Name)
    $text    = [System.IO.File]::ReadAllText($file.FullName, $utf8NoBom)
    $nl      = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $updated = $text
    $notes   = [System.Collections.Generic.List[string]]::new()

    # 3a. Sync cover image dimensions to actual pixel dimensions on disk (or planned WhatIf dims)
    $covM = [regex]::Match($updated, '(?is)<button\b[^>]*class="cover-btn"[^>]*>.*?<img\b[^>]*>')
    if ($covM.Success) {
        $covImgTag = [regex]::Match($covM.Value, '(?is)<img\b[^>]*>').Value
        $covSrc    = Get-AttrVal -Tag $covImgTag -Name "src"
        if ($covSrc -and $covSrc.StartsWith("/")) {
            $wStr = $null
            $hStr = $null
            if ($plannedDims.ContainsKey($covSrc)) {
                $wStr = $plannedDims[$covSrc].Width
                $hStr = $plannedDims[$covSrc].Height
            } else {
                $diskPath = Join-Path $siteDir ($covSrc.TrimStart('/').Replace('/', '\'))
                $info = Get-ImageSizeFast $diskPath
                if ($info) {
                    $wStr = [string]$info.Width
                    $hStr = [string]$info.Height
                }
            }

            if ($wStr -and $hStr) {
                $indexDimSpecs.Add([pscustomobject]@{ Slug = $slug; Img = $covSrc; Width = $wStr; Height = $hStr })

                $ogBefore = $updated
                $updated  = Replace-First -InputText $updated -Pattern '(?is)(<meta\s+property="og:image:width"\s+content=")\d+(")'  -Replacement ('${1}' + $wStr + '${2}')
                $updated  = Replace-First -InputText $updated -Pattern '(?is)(<meta\s+property="og:image:height"\s+content=")\d+(")' -Replacement ('${1}' + $hStr + '${2}')
                if ($updated -ne $ogBefore) { $notes.Add("og:image ${wStr}x${hStr}") }

                $imgBefore = $updated
                $updated   = Update-ImgTagDims -Html $updated -ImgSrc $covSrc -Width $wStr -Height $hStr
                if ($updated -ne $imgBefore) { $notes.Add("cover img ${wStr}x${hStr}") }
            }
        }
    }

    # 3b. Fix security-audit-system-repair-studio.html (keywords + missing trailing section)
    if ($slug -eq "security-audit-system-repair-studio") {
        $kwPat = '(?is)"keywords"\s*:\s*"powershell,\s*windows,\s*security,\s*audit,\s*opensource"'
        if ([regex]::IsMatch($updated, $kwPat)) {
            $updated = Replace-First -InputText $updated -Pattern $kwPat -Replacement '"keywords": "powershell, windows, security, opensource"'
            $notes.Add("JSON-LD keywords")
        }

        if (-not $updated.Contains("Install-Script -Name Invoke-Win11SecurityAuditAndRepair -Scope CurrentUser")) {
            $tailPat = '(?is)(<p>If you want to try it out, you can install it directly from the PowerShell Gallery:</p>)(\s*</div>\s*<aside\s+class="article-cta")'
            if ([regex]::IsMatch($updated, $tailPat)) {
                $missingBlock = @(
                    '',
                    '          <div class="code-block">',
                    '            <div class="code-head">',
                    '              <span>PowerShell</span>',
                    '              <button type="button" class="btn btn-sm code-copy">Copy</button>',
                    '            </div>',
                    '            <pre><code class="language-powershell">Install-Script -Name Invoke-Win11SecurityAuditAndRepair -Scope CurrentUser</code></pre>',
                    '          </div>',
                    '',
                    '          <p>If you want a clean Desktop icon that opens the window without leaving a black terminal box sitting behind it, you can generate a hidden shortcut in a couple of clicks using <a href="https://github.com/2civics/PowerShell-Desktop-Shortcut-Creator" target="_blank" rel="noopener noreferrer">PowerShell Desktop Shortcut Creator</a>.</p>',
                    '',
                    '          <p>You can grab the full source code and follow updates on GitHub at <a href="https://github.com/2civics/Security-Audit-System-Repair-Studio" target="_blank" rel="noopener noreferrer">https://github.com/2civics/Security-Audit-System-Repair-Studio</a>.</p>'
                ) -join $nl

                $updated = Replace-FirstEval -InputText $updated -Pattern $tailPat -Evaluator {
                    param($m)
                    return $m.Groups[1].Value + $nl + $missingBlock + $m.Groups[2].Value
                }
                $notes.Add("restored Install-Script + closing paragraphs")
            } else {
                Write-Warning "  [warn] Could not find truncated tail marker in $($file.Name)."
            }
        }
    }

    # 3c. Add aspect-ratio: 1000 / 420; to .cover-btn img for uniform cover height across all articles
    if (-not $SkipCss) {
        $cssPat = '(?is)(\.cover-btn\s+img\s*\{)([^}]*)(\})'
        $cssM   = [regex]::Match($updated, $cssPat)
        if ($cssM.Success -and $cssM.Groups[2].Value -notmatch '(?i)\baspect-ratio\s*:') {
            $cssBody = $cssM.Groups[2].Value
            if ($cssBody -match '(?im)^([ \t]*)height:\s*auto;[ \t]*(?=\r?$)') {
                $newCssBody = Replace-FirstEval -InputText $cssBody -Pattern '(?im)^([ \t]*)(height:\s*auto;[ \t]*)(?=\r?$)' -Evaluator {
                    param($m)
                    $indent = $m.Groups[1].Value
                    return $indent + $m.Groups[2].Value.TrimEnd("`r", "`n") + $nl + $indent + "aspect-ratio: 1000 / 420;"
                }
            } else {
                $newCssBody = $cssBody.TrimEnd() + $nl + "      aspect-ratio: 1000 / 420;" + $nl + "    "
            }
            $updated = Replace-FirstEval -InputText $updated -Pattern $cssPat -Evaluator {
                param($m)
                return $m.Groups[1].Value + $newCssBody + $m.Groups[3].Value
            }
            $notes.Add("cover aspect-ratio CSS")
        }
    }

    if ($updated -ne $text) {
        if ($PSCmdlet.ShouldProcess($file.FullName, "Update: $($notes -join ', ')")) {
            [System.IO.File]::WriteAllText($file.FullName, $updated, $utf8NoBom)
            $htmlChanged++
            Write-Host "  [ok]   $($file.Name) ($($notes -join ', '))"
        } else {
            Write-Host "  [plan] $($file.Name) ($($notes -join ', '))"
        }
    } else {
        Write-Host "  [skip] $($file.Name) (already up to date)"
    }
}

# ------------------------------------------------------------------------------
# Step 4: Sync card thumbnail dimensions in site\articles\index.html
# ------------------------------------------------------------------------------
Write-Host "`n[4/5] Syncing card thumbnail dimensions in articles\index.html..."
if (Test-Path -LiteralPath $indexPath -PathType Leaf) {
    $idxText  = [System.IO.File]::ReadAllText($indexPath, $utf8NoBom)
    $idxUpd   = $idxText
    $idxNotes = [System.Collections.Generic.List[string]]::new()

    foreach ($spec in $indexDimSpecs) {
        $before = $idxUpd
        $idxUpd = Update-ImgTagDims -Html $idxUpd -ImgSrc $spec.Img -Width $spec.Width -Height $spec.Height
        if ($idxUpd -ne $before) {
            $idxNotes.Add("$($spec.Slug) $($spec.Width)x$($spec.Height)")
        }
    }

    if ($idxUpd -ne $idxText) {
        if ($PSCmdlet.ShouldProcess($indexPath, "Update card image dims: $($idxNotes -join ', ')")) {
            [System.IO.File]::WriteAllText($indexPath, $idxUpd, $utf8NoBom)
            $htmlChanged++
            Write-Host "  [ok]   articles\index.html ($($idxNotes -join ', '))"
        } else {
            Write-Host "  [plan] articles\index.html ($($idxNotes -join ', '))"
        }
    } else {
        Write-Host "  [skip] articles\index.html (already up to date)"
    }
} else {
    Write-Warning "  [warn] Missing $indexPath"
}

Write-Host "`nDone. HTML files updated: $htmlChanged."

# ------------------------------------------------------------------------------
# Step 5: Run Audit-SitePages-v3.ps1 automatically if present in repo root
# ------------------------------------------------------------------------------
$auditScript = Join-Path $repoRoot "Audit-SitePages-v3.ps1"
if (-not $SkipAudit -and -not $WhatIfPreference -and (Test-Path -LiteralPath $auditScript -PathType Leaf)) {
    Write-Host "`n[5/5] Running Audit-SitePages-v3.ps1..."
    & $auditScript -SitePath $siteDir
} elseif ($WhatIfPreference) {
    Write-Host "`n[5/5] Audit skipped under -WhatIf. Re-run without -WhatIf to apply changes and audit."
} elseif ($SkipAudit) {
    Write-Host "`n[5/5] Audit skipped (-SkipAudit)."
} else {
    Write-Host "`n[5/5] Audit-SitePages-v3.ps1 not found in $repoRoot (run it manually to verify)."
}
