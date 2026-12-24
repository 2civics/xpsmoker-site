# xpsmoker-site

Source and deployment workflow for [xpsmoker.com](https://xpsmoker.com) (`www.xpsmoker.com`), hosted on Cloudflare Workers Static Assets.

Every run discovers public, non-fork `2civics` repositories, mirrors eligible `.exe` release assets, builds `/apps.json`, pulls screenshots from each repo's `README.md`, and deploys the generated `./dist` bundle to the `xpsmoker-site` Worker. Binaries aren't committed to this repo.

## Layout

| Path | Purpose |
| :--- | :--- |
| `site/index.html` | Static catalog frontend that renders `/apps.json` with search, sorting, screenshot lightbox, theme toggle, and SHA-256 / PowerShell `Get-FileHash` copy helpers. |
| `site/icons/` | Optional app icons named after the repo (e.g., `MyApp.png`). Falls back to generated monograms if absent. |
| `store-ids.json` | Optional map of repo name to Microsoft Store ID for Store buttons. |
| `wrangler.toml` | Cloudflare Workers config pointing `[assets]` at `./dist`. |
| `.github/workflows/sync-and-deploy.yml` | Release sync, screenshot scraper, manifest builder, and Wrangler deploy job. |

## How sync and deploy works

The workflow runs on:
- Pushes to `main` touching `site/**`, `store-ids.json`, `wrangler.toml`, or `.github/workflows/sync-and-deploy.yml` (edits to this README don't trigger a deploy)
- Manual runs via **Actions → Sync GitHub Releases & Deploy → Run workflow**
- `repository_dispatch` webhooks with event type `release-published`
- Daily schedule at `06:00 UTC` (`0 6 * * *`)

Mirror rules:
- Scans public, non-fork repositories owned by `2civics`, skipping names listed in `EXCLUDE_JSON` (currently `["xpsmoker-site"]`).
- Features the latest non-draft, non-prerelease release that has at least one `.exe` asset.
- Mirrors every non-draft `.exe` at or under **25 MiB** (`26214400` bytes) to `/downloads/<repo>/<tag>/<file>` so older download URLs stay live. Larger files link straight to GitHub Releases.
- Generates `/dl/<repo>` 302 redirects in `_redirects` when a repo's latest stable release contains a single mirrored `.exe`.
- Extracts up to 6 screenshots from each repo's `README.md` (skips badges, `.svg`, `.ico`, workflow icons, HTML comments, and code blocks).

## Common updates

- **Add a Microsoft Store link:** Add an entry to `store-ids.json` and push to `main`:
  ```json
  {
    "RepoName": "9XXXXXXXXXXX"
  }
  ```
- **Add a custom app icon:** Drop a file in `site/icons/` matching the repo name (case-insensitive) with a `.svg`, `.png`, `.webp`, `.ico`, `.jpg`, or `.jpeg` extension, then push to `main`.
- **Skip a repo:** Add its name to `EXCLUDE_JSON` inside `.github/workflows/sync-and-deploy.yml`.
- **Update the frontend:** Edit `site/index.html` and push to `main`. Don't upload files manually in the Cloudflare dashboard—the next workflow run replaces the asset bundle from GitHub.

## Required GitHub Actions secrets

Set under **Settings → Secrets and variables → Actions → Repository secrets**:
- `CLOUDFLARE_ACCOUNT_ID` — 32-character Cloudflare account ID
- `CLOUDFLARE_API_TOKEN` — API token with **Workers Scripts: Edit** permission (the *Edit Cloudflare Workers* preset covers this)
