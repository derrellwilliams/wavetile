# Release checklist

Copy nothing from here into other files; just work down it for each version. Record results in [LAUNCH.md](LAUNCH.md).

## Before submitting

- [ ] The work is committed on `main` and pushed
- [ ] Package tests pass; UI tests if screens changed
- [ ] `scripts/design-system.py --check` and `scripts/grid-lint.py` are clean
- [ ] Dependency advisories rechecked (OSV, all pins in `Package.resolved`)
- [ ] The build is on TestFlight (`/testflight`) and its row is in LAUNCH.md
- [ ] The device checklist for this version is done, and ticked in LAUNCH.md
- [ ] The demo server answers and `demo` can sign in
- [ ] [app-review-notes.md](app-review-notes.md) still matches the app, step by step: sign-in screens, button names, where the profile button is
- [ ] App Store Connect has the same review notes
- [ ] Privacy answers still hold: no new SDK, service or data leaving the device ([privacy-answers.md](privacy-answers.md))
- [ ] What's New is written in LAUNCH.md and pasted into App Store Connect
- [ ] Website release notes are drafted (`docs/release-notes-<version>.md`)

## Submitting

- [ ] **The build number on the version page is the one in LAUNCH.md.** (1.0.5 was first attached to the wrong build.)
- [ ] Save, Add for Review, Submit
- [ ] LAUNCH.md: submission date and state

## After approval

- [ ] LAUNCH.md: approval date; move the version to Live
- [ ] Tag the submitted commit: `git tag -a v<version> <commit> -m "<version> (build <number>)"`, then push the tag
- [ ] Site: changelog, `sitemap.xml` dates, and any page the release changed
- [ ] `site/llms.txt` and `README.md`: features, shelf names, requirements
- [ ] README and site screenshots, if a main screen looks different
- [ ] Bump `MARKETING_VERSION` in `project.yml` before the next build
- [ ] Move what this release didn't finish to [TODO.md](TODO.md), then shorten its LAUNCH.md section to the version row

## A week later

- [ ] Crash reports in Xcode's Organizer
- [ ] Reviews answered, support inbox read
- [ ] Metrics noted in `search-optimization.md`
