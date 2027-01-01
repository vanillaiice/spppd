# How to: builds, releases and the website

[DEVELOPING.md](../../DEVELOPING.md) lists what each build needs installed.
[ARCHITECTURE.md, section 17](../../ARCHITECTURE.md#17-saved-data-builds-tests-and-performance)
says how each is made.

| File | What it's for |
| --- | --- |
| `src/config.lua` | `VERSION` and `VERSION_CODE`. Everything else reads them from here |
| `Makefile`, `bin/`, `tools/` | The builds. `tools/` is `bin/spppd`, which packs the `.love` and the desktop ones |
| `CHANGELOG.md` | What changed, for players |
| `android/` | The Android build |
| `fastlane/metadata/` | The app stores' texts, English and French |
| `site/` | The website, in Astro |
| `web/`, `bin/web-build` | The version that runs in a browser |
| `config/` | Kamal, for the official servers |

## Build it

| Command | Gives you, in `dist/` |
| --- | --- |
| `make zip` | The `.love`. Every other build packs it, so it comes first |
| `make win64 linux macos` | The desktop builds |
| `make apk` | Android. The first one compiles LÖVE, slowly. Later ones take seconds |
| `make web` | The browser version, into `site/public/play/` |

`make all` starts by deleting `dist/`. Don't use it when you want to keep what's in there.

Try each build, not just the game from source. Files can be missing from a build: it only packs
what `gameFiles` in `tools/build.go` lists. Run the `.love` with an empty save folder, to see what a new player gets:

    XDG_DATA_HOME=$(mktemp -d) ./bin/love12 dist/spppd-5.4.0.love

On a phone: `adb install -r dist/spppd-5.4.0-android.apk`, and `adb logcat | grep -i love` for
its errors.

## Release a version

### 1. Get ready

1. On `master`, everything merged, `git status` clean.
2. `git log --oneline v5.4.0..` against Unreleased in `CHANGELOG.md`: is everything a player
   would notice in there?
3. `src/config.lua`: `VERSION = "5.5.0"`, `VERSION_CODE = 50500` (major x 10000 + minor x 100 +
   patch). Android won't update to a code that isn't higher.
4. `CHANGELOG.md`: `## Unreleased` becomes `## 5.5.0 COYOTE (2027-01-01)`. The site and the game
   both read that line, so keep its shape.
5. `README.md`: the version in the download badges, and any counts of cars and tracks.
6. `fastlane/metadata/android/en-US/changelogs/50500.txt` and the `fr-FR` one: the store's
   notes. Delete the last version's.
7. A post in `site/src/content/blog/2027-01-01-spppd-5-5.md`:

   ```
   ---
   title: SPPPD 5.5
   date: 2027-01-01
   description: One line, for the list of posts.
   draft: false
   ---
   ```

8. If what's sent or kept about players changed, `PRIVACY.md`.

### 2. Test

    make test-full
    make test-server
    make test-online
    make test-visual
    make text-check

`make test-visual` can now and then crash inside the graphics driver on the hidden display. Run
it again: if it stops somewhere else, or passes, it wasn't you.

### 3. Tag and build

1. `git commit`, `git tag v5.5.0`, `git push origin master v5.5.0`.
2. `make zip win64 linux macos apk`
3. `make ipa`: the iPhone build, on a GitHub runner, from the tag. So the tag has to be up first.
4. `gh release create v5.5.0 --title "5.5.0 COYOTE" --notes-file notes.md`, with the six
   files after it: the `.love`, the Windows zip, the AppImage, the macOS zip, the APK and the
   IPA. The README and the site link to them by name.

### 4. Put it live

These need the maintainer's `.env` and keys.

1. `make deploy-relay`, only if `server/` changed (new tracks and cars change
   `server/lapdata.json`). Before the site, so nothing asks the old relay for something new.
2. `make check-relay`
3. `make deploy-site`. From now on the game tells people a new version is out, so do it **after**
   the files are on GitHub.
4. `make itch`. `bin/spppd release itch -dry-run` first shows what would go up.

### 5. Check

- Download each file from the site, as a player would, and start the Windows and Android ones.
- `https://spppd.xyz/version.json` has the new version.
- Play one online race.

### If it's bad

Fix it and release 5.5.1. Don't replace files under the same version: people already have the
other ones, and Android won't update.

For the relay, check out the last good tag in another folder and deploy from there:
`git worktree add ../spppd-old v5.4.0`. An older relay with a newer database is fine as long as
tables were only added to.

## The website

    make site-dev               # http://localhost:4321, reloads as you save

It wants the sizes of this version's downloads. Either have the builds in `dist/`, or keep an
old `site/src/downloads.json` and run `cd site && npm run dev`, which works as long as its
version matches `src/config.lua`.

| To change | Edit |
| --- | --- |
| A page | `site/src/pages/<name>.astro` |
| The changelog, privacy, terms, contributing, roadmap or dev page | The Markdown file in the repository's root |
| A blog post | `site/src/content/blog/`. `draft: true` shows it only on your computer |
| Colours, layout | `site/src/styles/`, `site/src/layouts/` |
| Addresses, redirects, headers | `site/Caddyfile` |

**A new page from a Markdown file in the root** needs four places, and the last two only fail when
you deploy:

1. `docs` in `site/src/content.config.ts`.
2. A page, like `site/src/pages/dev.astro`.
3. `PAGES` in `site/src/lib/repo.ts`, so links to the file become links to the page.
4. `.dockerignore`, and the `COPY` line in `site/Dockerfile`.

The site's security policy (in the `Caddyfile`) allows no scripts written inside the page, and none
from other sites. A script that works in `site-dev` and not live has met it. The browser's console
says so.

## The browser version

It's LÖVE 11.4 on plain Lua 5.1: no JIT, no threads, no sockets. Code that only LÖVE 12 has goes
through `src/compat.lua`, and `web.on` (`src/web.lua`) is true there.

Quick check without a browser, on LÖVE 11 if you have it: `make test LOVE=love`.

Then `make web`, `cd site && npm run dev`, and open `/play/`. Errors are in the browser's console.
Try a phone too.

## When it goes wrong

| What you see | Usually |
| --- | --- |
| "downloads.json is for 5.4.0, not 5.5.0" | `make site-downloads`, after the builds |
| "is missing: run make zip..." | A build isn't in `dist/` |
| The site builds here and not in Docker | A file missing from `.dockerignore` or the `Dockerfile` |
| The APK won't install over the old one | Signed with another key, or the code didn't go up |
| `make ipa` can't start a run | The tag isn't pushed |
| The Android version code test fails | `VERSION` and `VERSION_CODE` disagree |
