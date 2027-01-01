<div align="center">
  <a href="https://xpsmoker.com">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="docs/readme-header-dark.svg" />
      <source media="(prefers-color-scheme: light)" srcset="docs/readme-header-light.svg" />
      <img src="docs/readme-header-dark.svg" alt="XPsmoker.com — Windows software by Danny Wareham" width="880" />
    </picture>
  </a>

  <br /><br />

  <a href="https://xpsmoker.com">
    <img src="https://img.shields.io/badge/Visit-xpsmoker.com-0ea5e9?style=for-the-badge&labelColor=0f172a&logo=cloudflare&logoColor=38bdf8" alt="Live Site" />
  </a>
  <a href="https://github.com/2civics/xpsmoker-site/actions/workflows/sync-and-deploy.yml">
    <img src="https://img.shields.io/github/actions/workflow/status/2civics/xpsmoker-site/sync-and-deploy.yml?style=for-the-badge&label=Deploy&labelColor=0f172a&color=0ea5e9&logo=githubactions&logoColor=38bdf8" alt="Sync & Deploy Status" />
  </a>
  <img src="https://img.shields.io/badge/Runtime-Cloudflare%20Workers-0284c7?style=for-the-badge&labelColor=0f172a&logo=cloudflareworkers&logoColor=38bdf8" alt="Cloudflare Workers" />
  <img src="https://img.shields.io/badge/Binaries-Zero%20Committed-0284c7?style=for-the-badge&labelColor=0f172a" alt="No Committed Binaries" />

  <p>
    <sub>
      Source and automated deployment workflow for <a href="https://xpsmoker.com"><strong>xpsmoker.com</strong></a> (<code>www.xpsmoker.com</code>), hosted on Cloudflare Workers Static Assets.
    </sub>
  </p>
</div>

---

## How It Works

Every run discovers public, non-fork `2civics` repositories, links directly to `.exe` release assets on GitHub Releases, builds `/apps.json`, updates PAD 3.11 XML files, pre-renders `dist/index.html`, pulls screenshots from each repo's `README.md`, and deploys the generated `./dist` bundle to the `xpsmoker-site` Worker (skipping unchanged daily scheduled runs). Binaries are never committed to this repo.

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>Auto-Discovery Catalog</h3>
      Scans public, non-fork <code>2civics</code> repos (excluding <code>EXCLUDE_JSON</code>, currently <code>["xpsmoker-site"]</code>) and features each repo's latest non-draft, non-prerelease release with at least one <code>.exe</code> asset.
    </td>
    <td width="50%" valign="top">
      <h3>Direct GitHub Release Links</h3>
      Links every non-draft <code>.exe</code> release asset directly to its GitHub Releases download URL instead of mirroring binaries locally.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>Short Links &amp; Verification</h3>
      Generates <code>/dl/&lt;repo&gt;</code> <code>302</code> redirects in <code>_redirects</code> when the latest stable release has a single <code>.exe</code> asset, linking to GitHub Releases with SHA-256 and PowerShell <code>Get-FileHash</code> copy helpers in the UI.
    </td>
    <td width="50%" valign="top">
      <h3>README Screenshot Scraper</h3>
      Extracts up to <strong>6 screenshots</strong> per repo from <code>README.md</code> for the lightbox gallery, automatically skipping badges, <code>.svg</code>, <code>.ico</code>, workflow icons, HTML comments, and code blocks.
    </td>
  </tr>
</table>

## Build & Deploy Pipeline

```mermaid
flowchart LR
  A[2civics Public Repos]:::slate --> B[GitHub Actions<br/>sync-and-deploy.yml]:::cyan
  B --> C[Link .exe Release Assets]:::slate
  B --> D[Build /apps.json & _redirects]:::slate
  B --> E[Scrape README Screenshots]:::slate
  C & D & E --> F[./dist Static Bundle]:::cyan
  F --> G[Wrangler Deploy]:::slate
  G --> H[xpsmoker.com]:::cyan

  classDef slate fill:#0f172a,stroke:#334155,color:#f8fafc,stroke-width:1.5px;
  classDef cyan fill:#082f49,stroke:#38bdf8,color:#e0f2fe,stroke-width:2px;
```

### Workflow Triggers

| Trigger | When It Runs |
| :--- | :--- |
| **Push to `main`** | Changes touching `site/**`, `store-ids.json`, `archive-metadata.json`, `pad-config.json`, `scripts/update-pad-files.py`, `wrangler.toml`, or `.github/workflows/sync-and-deploy.yml` *(README, `SECURITY.md`, & `docs/` edits do not trigger a deploy)* |
| **Manual Run** | **Actions → Sync GitHub Releases & Deploy → Run workflow** |
| **Webhook** | `repository_dispatch` with event type `release-published` |
| **Schedule** | Daily at `06:00 UTC` (`0 6 * * *`) — rebuilds `./dist` and skips deploy when the SHA-256 fingerprint matches the cached last deploy |

## Repository Layout

| Path | Purpose |
| :--- | :--- |
| `site/index.html` | Static catalog page pre-rendered at build time (with `/apps.json` fallback), including search, sorting, screenshot lightbox, theme toggle, and SHA-256 / PowerShell `Get-FileHash` copy helpers. |
| `site/icons/` | Optional app icons named after the repo (e.g., `MyApp.png`). Falls back to generated monograms when absent. |
| `store-ids.json` | Optional map of repo name to Microsoft Store ID for Store buttons. |
| `archive-metadata.json` | Metadata, categories, and JSON-LD config for the WareSoft Software Archive pre-render. |
| `pad-config.json` | Configuration for generating PAD 3.11 XML feeds. |
| `scripts/update-pad-files.py` | Builds PAD 3.11 XML files into `dist/pad/` from `dist/apps.json`. |
| `wrangler.toml` | Cloudflare Workers config pointing `[assets]` at `./dist`. |
| `.github/workflows/sync-and-deploy.yml` | Release sync, screenshot scraper, catalog pre-render, PAD XML builder, binary guard, and Wrangler deploy job. |
| `SECURITY.md` | Security reporting policy and scope for `xpsmoker.com` and this repo. |
| `docs/` | Theme-aware SVG header banners used only by this README. |

## Common Updates

- **Update the frontend:** Edit files under `site/` (such as `site/index.html`) and push to `main`.
- **Add a custom app icon:** Drop a file into `site/icons/` matching the repo name (case-insensitive) with a `.svg`, `.png`, `.webp`, `.ico`, `.jpg`, or `.jpeg` extension, then push to `main`.
- **Skip a repo:** Add its name to `EXCLUDE_JSON` inside `.github/workflows/sync-and-deploy.yml`.
- **Add a Microsoft Store link:** Add an entry to `store-ids.json` and push to `main`:
  ```json
  {
    "RepoName": "9XXXXXXXXXXX"
  }
  ```

> [!IMPORTANT]
> Don't upload files manually in the Cloudflare dashboard—the next workflow run replaces the entire `./dist` asset bundle from GitHub.

## Required GitHub Actions Secrets

Set under **Settings → Secrets and variables → Actions → Repository secrets**:

| Secret | Value / Scope |
| :--- | :--- |
| `CLOUDFLARE_ACCOUNT_ID` | 32-character Cloudflare account ID |
| `CLOUDFLARE_API_TOKEN` | API token with **Workers Scripts: Edit** permission *(covered by the **Edit Cloudflare Workers** preset)* |