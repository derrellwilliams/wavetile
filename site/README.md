# wavetile.com

The marketing site: static HTML/CSS/JS with no build step. Colors, fonts and icons come from the app's `DesignSystem` package.

## Deploy (Vercel)
1. In Vercel, choose **Add New → Project**, import `derrellwilliams/wavetile`, and set **Root Directory** to `site`.
2. Set Framework Preset to **Other**. Leave the build and output settings empty.
3. In Domains, add `wavetile.com` and `www.wavetile.com`, with www redirecting to the apex.
4. In Cloudflare DNS, add the records Vercel shows, set to **DNS only** (gray cloud). Vercel issues the TLS certificate itself.

Commits that don't touch `site/` skip the deploy (`ignoreCommand` in `vercel.json`).

## Analytics
Vercel Web Analytics: each page loads `/_vercel/insights/script.js`, so add the tag to new pages. Vercel's docs also show an inline `window.va` snippet; leave it out, because the CSP blocks inline scripts and only custom events need it. The script 404s in a local preview. Website only: the app has no analytics, and `privacy.html` says so.

## Preview locally
```sh
python3 -m http.server -d site 8080   # then open http://localhost:8080
```
Clean URLs (`/privacy`) only work on Vercel. Locally, use `/privacy.html`.

## At launch

Follow the canonical [launch-day checklist](../docs/LAUNCH.md#launch-day--after-the-app-store-listing-is-live) for the App Store badge, Smart App Banner, QR code, structured data and sitemap updates. Track completion there.

## Screenshots
`assets/screens/*.webp` are 924×2000 phone captures, ten of them in the home page marquee (made from the 1206×2622 App Store set in `docs/app-store-screenshots/`; the marquee takes 12 s per screen, so change its 120 s in `styles.css` and `main.js` together when the count changes). Before launch, replace these with captures from a demo library with licensed or public-domain artwork (see `docs/LAUNCH.md`).
