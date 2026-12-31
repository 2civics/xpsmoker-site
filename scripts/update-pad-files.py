#!/usr/bin/env python3
"""Generate/update PAD 3.11 XML files from apps.json + pad-config.json.

Zero third-party dependencies (Python 3.9+ stdlib only).
Reads exact byte sizes from apps.json sizeBytes first, then GitHub Releases API
(using GITHUB_TOKEN when available), then HTTP HEAD Content-Length, and only
falls back to rounded sizeMb * 1024 * 1024 as a last resort.
Automatically mirrors remote README screenshots into <out-dir>/screenshots/
as .png, .jpg, or .gif (verified by magic bytes) so Application_Screenshot_URL
always uses a direct same-origin image URL with a PAD 3.11-valid extension.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from datetime import datetime, timezone
from pathlib import Path


def clean_text(text: str, max_len: int | None = None) -> str:
    if not text:
        return ""
    for src, dst in (
        ("\u2014", " - "),
        ("\u2013", "-"),
        ("\u2018", "'"),
        ("\u2019", "'"),
        ("\u201c", '"'),
        ("\u201d", '"'),
        ("\u00a0", " "),
        ("\u00b7", "-"),
    ):
        text = text.replace(src, dst)
    text = re.sub(r"[\x00-\x08\x0b\x0c\x0e-\x1f]", "", text)
    text = re.sub(r"\s+", " ", text).strip()
    if max_len and len(text) > max_len:
        text = text[: max_len - 3].rstrip() + "..."
    return text


def clean_release_notes(md: str) -> str:
    if not md:
        return ""
    # Strip HTML <img> tags (single- or multi-line) pointing at GitHub user-attachments
    md = re.sub(
        r"<img\b[^>]*github\.com/user-attachments/[^>]*>",
        "",
        md,
        flags=re.I | re.S,
    )
    lines = []
    for raw in md.splitlines():
        s = raw.strip()
        if not s or s == "---":
            continue
        # Strip inline Markdown images pointing at GitHub user-attachments
        s = re.sub(
            r"!\[[^\]]*\]\(\s*<?https?://github\.com/user-attachments/[^)\s>]+>?\s*(?:\"[^\"]*\"|'[^']*')?\s*\)",
            "",
            s,
            flags=re.I,
        )
        # Drop any line still referencing github.com/user-attachments/ (matches sync-and-deploy.yml)
        if "github.com/user-attachments/" in s.lower():
            continue
        s = s.strip()
        if not s or s == "---":
            continue
        # Skip empty HTML wrapper tags left behind after stripping an <img> tag
        if re.fullmatch(r"</?(p|div|br)\b[^>]*>", s, flags=re.I):
            continue
        if re.fullmatch(r"<(p|div)\b[^>]*>\s*</\1>", s, flags=re.I):
            continue
        s = re.sub(r"^#+\s*", "", s)
        s = re.sub(r"\*\*(.*?)\*\*", r"\1", s)
        s = re.sub(r"`([^`]+)`", r"\1", s)
        lines.append(s)
    return clean_text(" ".join(lines), max_len=2000)


def parse_iso_date(iso_str: str) -> tuple[str, str, str]:
    if not iso_str:
        now = datetime.now(timezone.utc)
        return f"{now.year:04d}", f"{now.month:02d}", f"{now.day:02d}"
    s = iso_str.strip()
    if s.endswith("Z"):
        s = s[:-1] + "+00:00"
    dt = datetime.fromisoformat(s)
    return f"{dt.year:04d}", f"{dt.month:02d}", f"{dt.day:02d}"


def load_apps_json(path_or_url: str) -> list[dict]:
    if path_or_url.startswith(("http://", "https://")):
        req = urllib.request.Request(path_or_url, headers={"User-Agent": "xpsmoker-pad-updater/1.0"})
        with urllib.request.urlopen(req, timeout=30) as resp:
            return json.loads(resp.read().decode("utf-8"))
    return json.loads(Path(path_or_url).read_text(encoding="utf-8"))


def fetch_github_release_assets(owner: str, repo: str, tag: str) -> dict[str, dict]:
    url = f"https://api.github.com/repos/{owner}/{repo}/releases/tags/{urllib.parse.quote(tag, safe='')}"
    headers = {
        "Accept": "application/vnd.github+json",
        "User-Agent": "xpsmoker-pad-updater/1.0",
    }
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if token:
        headers["Authorization"] = f"Bearer {token}"
    try:
        req = urllib.request.Request(url, headers=headers)
        with urllib.request.urlopen(req, timeout=20) as resp:
            data = json.loads(resp.read().decode("utf-8"))
        return {
            a["name"]: {
                "size": int(a.get("size", 0)),
                "browser_download_url": a.get("browser_download_url", ""),
            }
            for a in data.get("assets", [])
            if a.get("name")
        }
    except (urllib.error.URLError, TimeoutError, KeyError, ValueError) as exc:
        print(f"  [warn] GitHub API lookup skipped for {repo}@{tag}: {exc}", file=sys.stderr)
        return {}


def head_content_length(url: str) -> int | None:
    try:
        req = urllib.request.Request(url, method="HEAD", headers={"User-Agent": "xpsmoker-pad-updater/1.0"})
        with urllib.request.urlopen(req, timeout=15) as resp:
            val = resp.headers.get("Content-Length")
            if val and val.isdigit() and int(val) > 0:
                return int(val)
    except (urllib.error.URLError, TimeoutError, ValueError):
        pass
    return None


def resolve_exact_size(
    file_entry: dict,
    repo: str,
    tag: str,
    site_root: Path,
    gh_assets: dict[str, dict],
) -> tuple[int, str]:
    fname = file_entry.get("name", "")
    raw_bytes = file_entry.get("sizeBytes")
    if isinstance(raw_bytes, (int, float)) and int(raw_bytes) > 0:
        return int(raw_bytes), "apps-json"

    if fname in gh_assets and gh_assets[fname]["size"] > 0:
        return gh_assets[fname]["size"], "github-api"

    dl_url = file_entry.get("downloadUrl", "")
    if dl_url.startswith("https://"):
        cl = head_content_length(dl_url)
        if cl:
            return cl, "http-head"

    raw_mb = file_entry.get("sizeMb", 0)
    mb_val = float(raw_mb) if raw_mb else 0.0
    return int(round(mb_val * 1024 * 1024)), "sizeMb-approx"


ALLOWED_SCREENSHOT_EXTS = (".png", ".jpg", ".gif")
MAX_SCREENSHOT_BYTES = 25 * 1024 * 1024  # Matches Cloudflare Workers Static Assets 25 MiB limit


def detect_screenshot_ext(data: bytes) -> str:
    """Return '.png', '.jpg', or '.gif' based strictly on image magic bytes."""
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return ".png"
    if data.startswith(b"\xff\xd8\xff"):
        return ".jpg"
    if data.startswith((b"GIF87a", b"GIF89a")):
        return ".gif"
    return ""


def find_local_screenshot(screenshots_dir: Path, slug: str, pad_base_url: str) -> str:
    for ext in ALLOWED_SCREENSHOT_EXTS:
        cand = screenshots_dir / f"{slug}{ext}"
        if cand.is_file():
            return f"{pad_base_url}/screenshots/{slug}{ext}"
    return ""


def mirror_screenshot(
    slug: str,
    raw_url: str,
    screenshots_dir: Path,
    pad_base_url: str,
    cache: dict[str, tuple[str, bytes] | None],
) -> tuple[str, str]:
    """Download raw_url and save as <slug>.(png|jpg|gif) in screenshots_dir.

    Returns (final_url, status_label). Falls back to an existing local file
    or raw_url if download fails or the response is not PNG/JPEG/GIF.
    """
    if raw_url not in cache:
        req = urllib.request.Request(
            raw_url,
            headers={
                "User-Agent": "xpsmoker-pad-updater/1.0",
                "Accept": "image/png,image/jpeg,image/gif,image/*;q=0.8,*/*;q=0.5",
            },
        )
        try:
            with urllib.request.urlopen(req, timeout=25) as resp:
                cl = resp.headers.get("Content-Length")
                if cl and cl.isdigit() and int(cl) > MAX_SCREENSHOT_BYTES:
                    print(
                        f"  [warn] Screenshot for {slug} exceeds 25 MiB ({cl} B); keeping original URL",
                        file=sys.stderr,
                    )
                    cache[raw_url] = None
                else:
                    data = resp.read(MAX_SCREENSHOT_BYTES + 1)
                    if len(data) > MAX_SCREENSHOT_BYTES:
                        print(
                            f"  [warn] Screenshot for {slug} exceeds 25 MiB; keeping original URL",
                            file=sys.stderr,
                        )
                        cache[raw_url] = None
                    else:
                        ext = detect_screenshot_ext(data)
                        if not ext:
                            if len(data) >= 12 and data[:4] == b"RIFF" and data[8:12] == b"WEBP":
                                reason = "unsupported WebP format (PAD 3.11 expects PNG/JPG/GIF)"
                            else:
                                reason = "response is not a valid PNG/JPEG/GIF image"
                            print(
                                f"  [warn] Screenshot for {slug} skipped ({reason}); keeping fallback URL",
                                file=sys.stderr,
                            )
                            cache[raw_url] = None
                        else:
                            cache[raw_url] = (ext, data)
        except (urllib.error.URLError, TimeoutError, ValueError, OSError) as exc:
            print(
                f"  [warn] Screenshot download failed for {slug} ({raw_url}): {exc}",
                file=sys.stderr,
            )
            cache[raw_url] = None

    fetched = cache[raw_url]
    if not fetched:
        existing = find_local_screenshot(screenshots_dir, slug, pad_base_url)
        if existing:
            return existing, "existing-local"
        return raw_url, "remote-fallback"

    ext, data = fetched
    screenshots_dir.mkdir(parents=True, exist_ok=True)
    target = screenshots_dir / f"{slug}{ext}"
    for other_ext in ALLOWED_SCREENSHOT_EXTS:
        if other_ext != ext:
            stale = screenshots_dir / f"{slug}{other_ext}"
            if stale.is_file():
                stale.unlink()
    if not target.is_file() or target.read_bytes() != data:
        target.write_bytes(data)
    return f"{pad_base_url}/screenshots/{slug}{ext}", f"mirrored:{slug}{ext} ({len(data)} B)"


def add_text(parent: ET.Element, tag: str, value: str) -> ET.Element:
    el = ET.SubElement(parent, tag)
    el.text = "" if value is None else str(value)
    return el


def build_pad_xml(entry: dict) -> bytes:
    root = ET.Element("XML_DIZ_INFO")

    mp = ET.SubElement(root, "MASTER_PAD_VERSION_INFO")
    add_text(mp, "MASTER_PAD_VERSION", "3.11")
    add_text(mp, "MASTER_PAD_EDITOR", "XPsmoker PAD Generator 1.0")
    add_text(
        mp,
        "MASTER_PAD_INFO",
        "Portable Application Description, or PAD for short, is a data set used by software authors to share structured release information with software directories (archived PAD 3.11 specification).",
    )

    ci = ET.SubElement(root, "Company_Info")
    add_text(ci, "Company_Name", entry["company_name"])
    add_text(ci, "Address_1", "")
    add_text(ci, "Address_2", "")
    add_text(ci, "City_Town", "")
    add_text(ci, "State_Province", "")
    add_text(ci, "Zip_Postal_Code", "")
    add_text(ci, "Country", entry.get("country", ""))
    add_text(ci, "Company_WebSite_URL", entry["company_website_url"])

    contact = ET.SubElement(ci, "Contact_Info")
    add_text(contact, "Author_First_Name", entry["author_first_name"])
    add_text(contact, "Author_Last_Name", entry["author_last_name"])
    add_text(contact, "Author_Email", entry["author_email"])
    add_text(contact, "Contact_First_Name", entry["contact_first_name"])
    add_text(contact, "Contact_Last_Name", entry["contact_last_name"])
    add_text(contact, "Contact_Email", entry["contact_email"])

    support = ET.SubElement(ci, "Support_Info")
    add_text(support, "Sales_Email", entry["sales_email"])
    add_text(support, "Support_Email", entry["support_email"])
    add_text(support, "General_Email", entry["general_email"])
    add_text(support, "Sales_Phone", "")
    add_text(support, "Support_Phone", "")
    add_text(support, "General_Phone", "")
    add_text(support, "Fax_Phone", "")

    pi = ET.SubElement(root, "Program_Info")
    add_text(pi, "Program_Name", entry["program_name"])
    add_text(pi, "Program_Version", entry["version"])
    add_text(pi, "Program_Release_Month", entry["rel_month"])
    add_text(pi, "Program_Release_Day", entry["rel_day"])
    add_text(pi, "Program_Release_Year", entry["rel_year"])
    add_text(pi, "Program_Cost_Dollars", "0")
    add_text(pi, "Program_Cost_Other_Code", "")
    add_text(pi, "Program_Cost_Other", "")
    add_text(pi, "Program_Type", "Freeware")
    add_text(pi, "Program_Release_Status", entry["release_status"])
    add_text(pi, "Program_Install_Support", "Install and Uninstall")
    add_text(pi, "Program_OS_Support", entry["os_support"])
    add_text(pi, "Program_Language", "English")
    add_text(pi, "Program_Change_Info", entry["change_info"])
    add_text(pi, "Program_Specific_Category", entry["specific_category"])
    add_text(pi, "Program_Category_Class", entry["category_class"])
    add_text(pi, "Program_System_Requirements", entry["sys_reqs"])

    fi = ET.SubElement(pi, "File_Info")
    add_text(fi, "File_Size_Bytes", str(entry["size_bytes"]))
    add_text(fi, "File_Size_K", str(entry["size_kb"]))
    add_text(fi, "File_Size_MB", f"{entry['size_mb']:.2f}")

    exp = ET.SubElement(pi, "Expire_Info")
    add_text(exp, "Has_Expire_Info", "N")
    add_text(exp, "Expire_Count", "")
    add_text(exp, "Expire_Based_On", "Days")
    add_text(exp, "Expire_Other_Info", "")
    add_text(exp, "Expire_Month", "")
    add_text(exp, "Expire_Day", "")
    add_text(exp, "Expire_Year", "")

    pd = ET.SubElement(root, "Program_Descriptions")
    en = ET.SubElement(pd, "English")
    add_text(en, "Keywords", clean_text(entry["keywords"], 255))
    add_text(en, "Char_Desc_45", clean_text(entry["char_desc_45"], 45))
    add_text(en, "Char_Desc_80", clean_text(entry["char_desc_80"], 80))
    add_text(en, "Char_Desc_250", clean_text(entry["char_desc_250"], 250))
    add_text(en, "Char_Desc_450", clean_text(entry["char_desc_450"], 450))
    add_text(en, "Char_Desc_2000", clean_text(entry["char_desc_2000"], 2000))

    wi = ET.SubElement(root, "Web_Info")
    au = ET.SubElement(wi, "Application_URLs")
    add_text(au, "Application_Info_URL", entry["info_url"])
    add_text(au, "Application_Order_URL", "")
    add_text(au, "Application_Screenshot_URL", entry["screenshot_url"])
    add_text(au, "Application_Icon_URL", entry["icon_url"])
    add_text(au, "Application_XML_File_URL", entry["xml_url"])

    du = ET.SubElement(wi, "Download_URLs")
    add_text(du, "Primary_Download_URL", entry["primary_dl"])
    add_text(du, "Secondary_Download_URL", entry["secondary_dl"])
    add_text(du, "Additional_Download_URL_1", "")
    add_text(du, "Additional_Download_URL_2", "")

    perm = ET.SubElement(root, "Permissions")
    add_text(perm, "Distribution_Permissions", entry["distribution_permissions"])
    add_text(perm, "EULA", entry["eula"])

    ET.indent(root, space="  ", level=0)
    body = ET.tostring(root, encoding="unicode", xml_declaration=False)
    return ('<?xml version="1.0" encoding="UTF-8"?>\n' + body + "\n").encode("utf-8")


def main() -> int:
    parser = argparse.ArgumentParser(description="Update PAD 3.11 XML files from apps.json")
    parser.add_argument("--config", default="pad-config.json", help="Path to pad-config.json")
    parser.add_argument("--apps-json", default="site/apps.json", help="Path or URL to apps.json")
    parser.add_argument("--site-root", default="site", help="Site root folder (retained for CLI compatibility)")
    parser.add_argument("--out-dir", default="site/pad", help="Output folder for *.xml files")
    parser.add_argument("--skip-github-api", action="store_true", help="Do not query GitHub Releases API")
    parser.add_argument("--skip-http-head", action="store_true", help="Do not run HTTP HEAD for Content-Length")
    parser.add_argument("--skip-screenshots", action="store_true", help="Do not download/mirror remote screenshots")
    args = parser.parse_args()

    cfg = json.loads(Path(args.config).read_text(encoding="utf-8"))
    defaults = cfg["defaults"]
    apps_list = load_apps_json(args.apps_json)
    apps_by_repo = {a.get("repo", ""): a for a in apps_list if a.get("repo")}
    site_root = Path(args.site_root)
    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    gh_cache: dict[tuple[str, str], dict[str, dict]] = {}
    screenshot_cache: dict[str, tuple[str, bytes] | None] = {}
    owner = defaults.get("github_owner", "2civics")
    pad_base_url = defaults["pad_base_url"].rstrip("/")
    screenshots_dir = out_dir / "screenshots"
    updated = 0

    for item in cfg["apps"]:
        repo = item["repo"]
        slug = item["slug"]
        file_match = item.get("file_match", "")
        app = apps_by_repo.get(repo)
        if not app:
            print(f"[warn] Skipping {slug}: repo '{repo}' not found in apps.json", file=sys.stderr)
            continue

        files = app.get("files") or []
        if not files and app.get("downloadUrl"):
            files = [{"name": Path(app["downloadUrl"]).name, "downloadUrl": app["downloadUrl"], "sizeMb": app.get("sizeMb", "")}]

        if file_match:
            matched = [f for f in files if f.get("name", "").lower() == file_match.lower()]
        else:
            matched = files[:1]

        if not matched:
            print(f"[warn] Skipping {slug}: no matching asset '{file_match}' in {repo}", file=sys.stderr)
            continue

        fobj = matched[0]
        fname = fobj.get("name", "")
        tag = (app.get("version") or "").strip()
        ver_clean = tag[1:] if tag.startswith(("v", "V")) else tag
        rel_year, rel_month, rel_day = parse_iso_date(app.get("publishedAt", ""))

        cache_key = (repo, tag)
        if not args.skip_github_api and cache_key not in gh_cache and tag:
            gh_cache[cache_key] = fetch_github_release_assets(owner, repo, tag)
        gh_assets = gh_cache.get(cache_key, {})

        fobj_for_size = {**fobj, "downloadUrl": ""} if args.skip_http_head else fobj
        size_bytes, size_src = resolve_exact_size(fobj_for_size, repo, tag, site_root, gh_assets)
        size_kb = int(round(size_bytes / 1024))
        size_mb = size_bytes / (1024 * 1024)

        gh_dl = (
            gh_assets[fname]["browser_download_url"]
            if fname in gh_assets and gh_assets[fname].get("browser_download_url")
            else (
                f"https://github.com/{owner}/{repo}/releases/download/"
                f"{urllib.parse.quote(tag, safe='')}/{urllib.parse.quote(fname, safe='')}"
                if tag and fname
                else ""
            )
        )
        raw_dl = (fobj.get("downloadUrl") or "").strip()
        site_origin = defaults["company_website_url"].rstrip("/").lower()
        is_local_mirror = raw_dl.startswith("/") or (
            raw_dl.lower().startswith(site_origin + "/downloads/")
        )
        if raw_dl.startswith("https://") and not is_local_mirror:
            primary_dl = raw_dl
        else:
            primary_dl = gh_dl
        if not primary_dl.startswith("https://"):
            raise RuntimeError(f"No direct HTTPS GitHub download URL resolved for {slug} ({repo}@{tag}/{fname})")
        secondary_dl = gh_dl if (gh_dl and gh_dl != primary_dl) else ""

        ss_override = (item.get("screenshot_url_override") or "").strip()
        ss_list = app.get("screenshots") or []
        raw_ss_url = (app.get("screenshotUrl") or (ss_list[0] if ss_list else "")).strip()
        ss_status = "none"
        if ss_override:
            screenshot_url = ss_override
            ss_status = "override"
        elif raw_ss_url:
            if not args.skip_screenshots and raw_ss_url.startswith(("https://", "http://")):
                screenshot_url, ss_status = mirror_screenshot(
                    slug, raw_ss_url, screenshots_dir, pad_base_url, screenshot_cache
                )
            else:
                screenshot_url = raw_ss_url
                ss_status = "remote-skip"
        else:
            local_ss = find_local_screenshot(screenshots_dir, slug, pad_base_url)
            if local_ss:
                screenshot_url = local_ss
                ss_status = "local-auto"
            else:
                screenshot_url = ""

        icon_override = (item.get("icon_url_override") or "").strip()
        local_icon_name = f"{slug}_icon.png"
        local_icon_path = out_dir / "icons" / local_icon_name
        app_icon = (app.get("iconUrl") or "").strip()
        if icon_override:
            icon_url = icon_override
        elif local_icon_path.is_file():
            icon_url = f"{pad_base_url}/icons/{local_icon_name}"
        elif app_icon.startswith("https://") and not app_icon.lower().endswith(".ico"):
            icon_url = app_icon
        else:
            icon_url = defaults["icon_url"]

        entry = {
            **defaults,
            **item,
            "version": ver_clean,
            "rel_year": rel_year,
            "rel_month": rel_month,
            "rel_day": rel_day,
            "change_info": clean_release_notes(app.get("notes", "")),
            "size_bytes": size_bytes,
            "size_kb": size_kb,
            "size_mb": size_mb,
            "info_url": item.get("info_url") or app.get("githubUrl") or defaults["company_website_url"],
            "screenshot_url": screenshot_url,
            "icon_url": icon_url,
            "xml_url": f"{pad_base_url}/{slug}.xml",
            "primary_dl": primary_dl,
            "secondary_dl": secondary_dl,
            "distribution_permissions": item.get("distribution_permissions") or defaults["distribution_default"],
            "eula": item.get("eula") or defaults["eula_default"],
        }

        out_path = out_dir / f"{slug}.xml"
        out_path.write_bytes(build_pad_xml(entry))
        print(
            f"Updated {out_path} | v{ver_clean} | {rel_year}-{rel_month}-{rel_day} "
            f"| {size_bytes} B ({size_src}) | ss={ss_status}"
        )
        updated += 1

    print(f"Done: {updated} PAD 3.11 XML file(s) written to {out_dir}")
    return 0 if updated > 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())