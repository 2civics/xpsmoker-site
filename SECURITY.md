# Security Policy

This policy covers **xpsmoker.com** and the source files in this repository (`2civics/xpsmoker-site`), which hosts a static site served through Cloudflare Workers Static Assets.

Because the site is static HTML, CSS, and JavaScript with no user accounts, login system, database, or contact forms, most common web app vulnerabilities don't apply here. Still, I want a clear, private way for anyone to flag a problem if they spot one.

## How to Report a Security Issue

Please **do not** open a public GitHub issue for a potential security vulnerability.

Instead, report it privately through GitHub's built-in advisory tool:

- **Private report:** [Submit a private security advisory](https://github.com/2civics/xpsmoker-site/security/advisories/new)

*(Note: `xpsmoker.com` does not accept incoming email, so GitHub is the only supported reporting channel.)*

When sending a report, it helps to include:

- The page URL, file path, or PAD 3.11 XML feed involved
- A short description of the issue and why it matters
- Steps to reproduce it (or a screenshot showing the problem)

## What to Expect

I maintain this site as a solo project in my spare time. I typically aim to acknowledge new reports within **7 days**, figure out whether it's something I can fix on my end, and follow up privately in the GitHub advisory thread.

If a report is valid, I'll work on a fix and coordinate timing before anything is discussed publicly. If you're checking something in good faith, please stick to non-destructive tests and avoid disrupting access for other visitors.

## What Is in Scope

Issues specific to this repository and live site, such as:

- Cross-site scripting (XSS), HTML injection, or Content Security Policy (CSP) bypasses
- Tampered, hijacked, or suspicious download links in pages or PAD 3.11 XML files (primary downloads point directly to GitHub Releases)
- Unexpected redirects or misconfigured security headers
- Secrets, tokens, or credentials accidentally committed to the repository
- Flaws in any build scripts or workflows stored in this repo

## What Is Out of Scope

- **Individual PowerShell or WPF utilities:** Report security issues in the specific utility's own repository under [github.com/2civics](https://github.com/2civics) rather than here.
- **WareSoft Software Archive (2003–2015):** Legacy installers in [2civics/WareSoft-Software-Archive](https://github.com/2civics/WareSoft-Software-Archive) are preserved as-is for historical reference and do not receive security updates or patches.
- **Antivirus false positives or heuristics:** Flag these in a public [GitHub Issue](https://github.com/2civics/xpsmoker-site/issues) (or in the matching tool repository) instead of a private security report.
- **Non-security bugs and typos:** Layout glitches, broken info links, spelling fixes, or general suggestions belong in [GitHub Issues](https://github.com/2civics/xpsmoker-site/issues).
- **Third-party infrastructure:** Issues with Cloudflare Workers, GitHub itself, or automated scanner warnings that have no real impact on a static site.