# 1.0.5 on the website (hold until Apple approves it)

The App Store text is in [LAUNCH.md](LAUNCH.md#whats-new-as-submitted). The site deploys from `main`, so don't make or push these edits before 1.0.5 is live. Delete this file when they're done.

1. `site/changelog.html`: add the section below above 1.0.4, set the month to the release month, and add 1 to the number of every section after it.
2. `site/getting-started.html`: say that Wavetile adapts to iPhone Duo.
3. `site/jellyfin-podcasts.html`: change "Continue Listening and Latest Episodes, with new episodes on Home too" to "Continue Listening, New Episodes and Your Top Shows, with new episodes on Home too".
4. `site/llms.txt`: under Features, add "Adapts to iPhone Duo, folded and open"; in the podcasts line, add "recommended shows".
5. `README.md`: in Features, add a row: `| iPhone Duo | Every screen adapts to both displays; pages split at the fold |`.
6. `site/sitemap.xml`: set `lastmod` to that day for every page changed.
7. Podcasts screenshots (README and site) still say "Latest Episodes"; 1.0.5 says "New Episodes". Retake them when convenient.

```html
  <section class="guide__row">
    <span class="guide__num" aria-hidden="true">01</span>
    <h2>1.0.5 · Month 2026</h2>
    <div class="guide__body">
      <ul>
        <li>iPhone Duo: every screen adapts to both displays, and pages split at the fold, with the queue and chapters beside the art in Now Playing</li>
        <li>Podcasts, reorganized: Continue Listening and New Episodes come first, then Your Top Shows, and Recommended for You has its own page</li>
        <li>Easier sign-in: a new look, a quick intro if you're new to Jellyfin, and clearer messages when Wavetile can't connect</li>
        <li>Text fits better at the largest sizes</li>
        <li>Fixed: pull to refresh could leave a page stuck partway down</li>
        <li>Fixes for servers on http, long titles and offline messages that appeared late</li>
      </ul>
    </div>
  </section>
```
