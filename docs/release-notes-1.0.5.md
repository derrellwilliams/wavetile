# 1.0.5 release notes (draft, December 26, 2026)

## App Store: What's New

```
Wavetile now fits iPhone Duo.

• iPhone Duo: every screen adapts to both displays, with more albums and shows on the large one
• Now Playing splits at the fold, with artwork on one side and controls on the other
• New to Jellyfin? The first screen now explains what you need and how to get started
• Clearer messages when Wavetile can't connect to your server, with what to try next
• Recent searches have a cleaner look
• Text fits better at the largest sizes, in Settings, filters, buttons and the mini player
• Fixed: pull to refresh could leave a page stuck partway down
```

## Website, once 1.0.5 is live

The site deploys from `main`, so don't push this before Apple approves 1.0.5.

1. In `site/changelog.html`, add this above the 1.0.4 section, set the month to the release month, and add 1 to the number of every section below it.
2. In `site/sitemap.xml`, set the changelog's `lastmod` to that day.
3. Mention iPhone Duo on `site/getting-started.html`.

```html
  <section class="guide__row">
    <span class="guide__num" aria-hidden="true">01</span>
    <h2>1.0.5 · Month 2026</h2>
    <div class="guide__body">
      <ul>
        <li>iPhone Duo: every screen adapts to both displays, with more albums and shows on the large one</li>
        <li>Now Playing splits at the fold, with artwork on one side and controls on the other</li>
        <li>New to Jellyfin? The first screen now explains what you need and how to get started</li>
        <li>Clearer messages when Wavetile can't connect to your server, with what to try next</li>
        <li>Recent searches have a cleaner look</li>
        <li>Text fits better at the largest sizes, in Settings, filters, buttons and the mini player</li>
        <li>Fixed: pull to refresh could leave a page stuck partway down</li>
      </ul>
    </div>
  </section>
```
