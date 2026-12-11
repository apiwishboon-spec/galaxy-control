# Release and Distribution

This guide covers the local build, the `.pkg` installer, GitHub releases and the Cloudflare Pages
download site.

## 1. Version and artifacts

The version comes from `Config/GalaxyControl-Info.plist` (`CFBundleShortVersionString`). The release
scripts produce:

| Artifact | Path | Purpose |
| --- | --- | --- |
| App | `dist/Galaxy Control.app` | release application bundle |
| Zip | `dist/GalaxyControl-1.0.zip` | manual install |
| Installer | `dist/GalaxyControl-1.0.pkg` | normal install with license agreement |
| Checksums | `dist/*.sha256` | download verification |

Build everything:

```sh
./Scripts/test.sh
./Scripts/release.sh
./Scripts/package-pkg.sh
```

`package-pkg.sh` installs the app into `/Applications`, shows
`Installer/welcome.html`, the full Apache 2.0 text from `Installer/license.txt`, and
`Installer/conclusion.html`. Rebuild the package whenever the license, welcome copy or app changes.
The generated `Installer/license.txt` mirrors the repository `LICENSE`; update both together.

## 2. Signing

Check available identities:

```sh
security find-identity -v -p codesigning
```

A public build needs two certificates from the Apple Developer Program:

- **Developer ID Application** — signs the app and widget.
- **Developer ID Installer** — signs the `.pkg`.

Build the app with a Developer ID Application identity and hardened runtime:

```sh
CODE_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
DEVELOPMENT_TEAM="TEAMID" \
./Scripts/release.sh
```

Then sign the package:

```sh
PKG_SIGN_IDENTITY="Developer ID Installer: Your Name (TEAMID)" \
./Scripts/package-pkg.sh
```

Without these variables the scripts produce an **ad-hoc signed app and an unsigned package**. That
is fine for local testing, but macOS will warn on other Macs and the build is not notarized.

## 3. Notarization

Store a notarytool profile once:

```sh
xcrun notarytool store-credentials "galaxycontrol-notary" \
  --apple-id "you@example.com" \
  --team-id "TEAMID" \
  --password "app-specific-password"
```

Then build the signed package with notarization enabled:

```sh
CODE_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
DEVELOPMENT_TEAM="TEAMID" \
./Scripts/release.sh

PKG_SIGN_IDENTITY="Developer ID Installer: Your Name (TEAMID)" \
NOTARY_PROFILE="galaxycontrol-notary" \
./Scripts/package-pkg.sh
```

The script submits with `notarytool --wait` and staples the ticket to the package. Verify:

```sh
pkgutil --check-signature dist/GalaxyControl-1.0.pkg
spctl --assess --type install -vv dist/GalaxyControl-1.0.pkg
```

The app has no App Group entitlement, so no provisioning profile is required. The widget has its
own sandbox container, which is what `SharedStore` writes to.

## 4. GitHub release

The repository is `apiwishboon-spec/galaxy-control`. Tags drive the workflow in
`.github/workflows/release.yml`.

Manual release:

```sh
git tag v1.0.0
git push origin v1.0.0

gh release create v1.0.0 \
  "dist/GalaxyControl-1.0.pkg#macOS installer" \
  "dist/GalaxyControl-1.0.zip#Application archive" \
  "dist/GalaxyControl-1.0.pkg.sha256#Installer SHA-256" \
  "dist/GalaxyControl-1.0.zip.sha256#Archive SHA-256" \
  --title "Galaxy Control 1.0" \
  --notes-file docs/RELEASE_NOTES.md
```

The website uses the `releases/latest/download/<asset>` URLs and also refreshes version labels from
the GitHub API. Keep asset names stable:

- `GalaxyControl-1.0.pkg`
- `GalaxyControl-1.0.zip`

If the version changes, update the static fallback URLs in `website/index.html` and
`website/_redirects`, or keep a `latest` asset name convention.

## 5. Cloudflare Pages

The site is a static folder in `website/` with no build step.

### Option A — connect the GitHub repository (recommended)

1. Open the Cloudflare dashboard → **Workers & Pages → Create → Pages → Connect to Git**.
2. Select `apiwishboon-spec/galaxy-control`.
3. Framework preset: **None**.
4. Build command: leave empty.
5. Build output directory: `website`.
6. Deploy. Every push to `main` redeploys the site.

### Option B — direct upload with Wrangler

```sh
npx wrangler pages project create galaxy-control --production-branch main
npx wrangler pages deploy website --project-name galaxy-control --branch main
```

The project URL is `https://galaxy-control.apiwish-boon.workers.dev`. If you use a custom domain, update:

- `website/robots.txt` (sitemap URL)
- `website/sitemap.xml` (`<loc>`)
- `website/index.html` (`og:url` and `og:image`)
- `docs/RELEASE.md` and this list

### Site checklist

- [ ] `website/index.html` opens without console errors.
- [ ] `.pkg` and `.zip` links resolve to the latest release.
- [ ] `og.png` (1200×630) is present.
- [ ] `_headers` and `_redirects` are deployed.
- [ ] Mobile layout has no horizontal scroll.
- [ ] Cookie-free: the site uses no analytics or third-party requests.
- [ ] Download buttons still work if the GitHub API is rate-limited (static fallback URLs).

## 6. Trust and Gatekeeper

Ad-hoc builds do not carry a Developer ID. Users will see “Apple could not verify…” on first launch
or when opening the package. The site documents the **Open Anyway** path and labels the build as
ad-hoc. Once Developer ID signing and notarization are configured, update the notice on the site and
in `Installer/conclusion.html`, then remove the caveat from the FAQ.
