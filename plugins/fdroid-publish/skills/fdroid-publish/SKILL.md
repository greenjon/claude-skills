---
name: fdroid-publish
description: Publish an Android app on F-Droid as a reproducible build signed with the developer's own key, so F-Droid ships the same APK as GitHub. Use when the user wants to get their app onto F-Droid, submit to fdroiddata, set up reproducible builds, or fix an F-Droid build/verification failure. Covers auditing the build, the metadata file, a local check in F-Droid's own buildserver container, the release rules and the fdroiddata merge request.
---

# Publishing an app on F-Droid (reproducible build)

Goal: F-Droid builds each tagged release from source, finds it byte-identical to the developer's signed APK on the
GitHub release (apart from the signature), and publishes **the developer's** APK. Installs from F-Droid and GitHub then
update each other, and the developer keeps one signing key.

Every F-Droid build takes 10–25 minutes and a published release can never be changed. So: fix everything you can find in
advance (step 2), prove the build matches **locally before releasing** (step 4), and only then tag and release.

Scope: Gradle apps, GitHub (or GitLab) releases signed locally with the developer's own key, Linux with podman or docker.
Flutter/React Native, apps signed only by Play App Signing, and apps that need anti-features: see "Out of scope" at the end.

## 0. Ask first

- Application ID, repo URL, license (SPDX id), and whether the developer is the author (F-Droid asks).
- Where the signed release APK comes from and **its asset name** on the release (it goes into a URL template).
- Whether the user has a GitLab account. The merge request needs a fork of https://gitlab.com/fdroid/fdroiddata under
  their account. Check for `glab` (`glab auth status`); otherwise give them the web steps.
- Network use: does the app talk to a non-free service? That may need an `AntiFeatures:` entry (NonFreeNet etc.).

### Tell the user how likely acceptance is, before any real work

F-Droid reviewers usually reject **new apps less than about 3 months old** (judged by the first commit and the
first public release), unless the developer already has apps on F-Droid; even then a very young app may be turned
away or asked to wait. Check before investing hours:

- App age: `git log --reverse --format='%ad %s' --date=short | head -1` and the date of the first release/tag.
- Existing F-Droid apps by the developer: ask, and search a fdroiddata clone
  (`grep -l -i -E 'github.com/<owner>/|AuthorName: <name>' metadata/*.yml`) or https://f-droid.org/packages/.

Then say plainly what to expect, for example: "Your app is 3 weeks old and you have no apps on F-Droid, so the merge
request will most likely be closed as too young. The reproducible-build work (steps 1–4) is still worth doing now: it
also improves your GitHub releases, and you can open the MR when the app is older." Let the user decide whether to go
ahead, do the preparation only, or wait. If they go ahead, mention the app's age and the developer's existing F-Droid
apps in the MR's review notes.

Never publish a release, push a tag, push to the fork or open the MR without the user's go-ahead. Show them the MR text
before opening it.

## 1. Signing key

`apksigner verify --print-certs <release.apk>` → the `SHA-256 digest` of the signer goes into `AllowedAPKSigningKeys`
(lowercase, no colons). It must be the key every release is signed with from now on.

## 2. Audit the build for reproducibility (before any F-Droid run)

Read the app's `build.gradle(.kts)`, release script/CI and any native build. Fix what applies; each item has cost a
failed build somewhere:

| Problem | Fix |
|---|---|
| ART baseline profile (`assets/dexopt/baseline.prof`) differs between machines | `tasks.matching { it.name.contains("ArtProfile") }.configureEach { enabled = false }` in the app module (if `assets/dexopt/` is still in the APK afterwards, also exclude it in `packaging.resources.excludes`) |
| Google's encrypted dependency blob in the signing block (F-Droid rejects it) | `android { dependenciesInfo { includeInApk = false; includeInBundle = false } }` |
| AGP writes the git commit into `META-INF/version-control-info.textproto` | Build the release APK from **exactly the tagged commit with a clean tree**. Release scripts that bump the version, build, and commit afterwards are wrong: commit the bump first, then build. Refuse to release from a dirty tree. |
| F-Droid strips the `signingConfigs { }` block; `signingConfigs.getByName("release")` then crashes Gradle | Use `signingConfigs.findByName("release")?.takeIf { it.storeFile != null }` |
| Native code: the checkout path ends up in `__FILE__`/debug info | Add `-ffile-prefix-map=<project root>/=` to C/C++ flags (CMake: `target_compile_options`; other build systems: their CFLAGS) |
| Native code: GNU build ID is hashed over the unstripped .so, whose debug info holds NDK and CMake build paths | `-Wl,--build-id=none` on the app's own shared libraries (Android doesn't need it) |
| NDK version not pinned | `ndkVersion = "x.y.z"` in Gradle and `ndk: x.y.z` in the metadata |
| Native build scripts that swallow errors (`make … || true`) | Make them fail loudly; otherwise F-Droid builds an app with missing libraries |
| Stale native objects reused by the release build | Release script cleans native build dirs before building |
| Prebuilt jars/.so/.zip/firmware in the repo or submodules | F-Droid's scanner refuses them: build them from source, or `scandelete:` files the app doesn't use |
| Non-deterministic generated code or timestamps (build dates, `BuildConfig` time, random IDs) | Remove, or derive from the commit (e.g. `git log -1 --format=%ct`) |

Also: dependencies must come from repositories F-Droid accepts (Maven Central, Google). Proprietary libraries (Play
Services, Firebase, crash reporters with closed SDKs) block inclusion; they need a flavor without them.

## 3. Metadata file and store listing

- Copy `templates/metadata.yml` (in this skill's folder) to `docs/fdroid/<appid>.yml` in the app repo (the repo's copy is the source for the
  merge request) and fill it in. Notes:
  - `commit:` must be the **full commit hash** of the release tag, not the tag name (F-Droid policy).
  - `Binaries:` is the release asset URL with `%v` for versionName, e.g.
    `https://github.com/<owner>/<repo>/releases/download/v%v/<asset-name>.apk`.
  - `UpdateCheckMode: Tags ^v[0-9.]+$` + `AutoUpdateMode: Version`: after inclusion, F-Droid's bot adds every new
    `vX.Y.Z` tag on its own. Tags with suffixes (`-beta`) are ignored by this pattern.
  - `subdir:` is the app module (usually `app`); `build:`/`prebuild:` commands run in it.
  - Buildserver has **no `make`/`gcc`**: install with `sudo: [apt-get update, apt-get install -y make gcc libc6-dev]`.
    CMake from the SDK: `build: [sdkmanager 'cmake;X.Y.Z', …]` (or whatever version Gradle asks for).
  - `submodules: true` if the build needs them.
- Store listing in the app repo, Fastlane layout (F-Droid reads it from the tagged commit):
  `fastlane/metadata/android/en-US/{title.txt, short_description.txt (≤80 chars), full_description.txt,
  images/icon.png (512×512), images/phoneScreenshots/1.png…, changelogs/<versionCode>.txt}`.
- **Screenshots:** check `fastlane/metadata/android/en-US/images/phoneScreenshots/` (and the README). F-Droid lists apps
  without them, but a listing with none looks unfinished and reviewers ask for them. If there are none, suggest to the
  user that you run the app in an emulator and capture some, and ask before doing it:
  - Use an emulator (`emulator -list-avds`; create one with `avdmanager` if needed), not the user's phone, and never
    the user's real data, accounts or personal files. Generate demo content instead (e.g. placeholder media, sample
    entries with made-up names).
  - Clean status bar: SystemUI demo mode (`adb shell settings put global sysui_demo_allowed 1`, then
    `am broadcast -a com.android.systemui.demo -e command enter`, `… -e command clock -e hhmm 1000`,
    `… -e command notifications -e visible false`, `… -e command network -e wifi show -e level 4 -e fully true`).
  - Drive the UI with `adb shell input tap/swipe` (find coordinates with `uiautomator dump`), capture with
    `adb exec-out screencap -p > N.png`, and look at each capture before keeping it.
  - 3–6 shots of the main screens, named `1.png`, `2.png`, …; leave demo mode and shut the emulator down afterwards.
- Document the release rules for the developer in `docs/fdroid/README.md` (see step 6).

## 4. Prove it matches, locally, before releasing

`scripts/fdroid_check.sh` (in this skill's folder, next to this file; copy it into the app repo's `scripts/` so the
developer keeps it for later releases) runs `fdroid build` in F-Droid's own buildserver image
(`registry.gitlab.com/fdroid/fdroidserver:buildserver-trixie`), the same thing the fdroiddata CI does.

**Local mode, before any release** — builds a commit from the local repo, no tag or release needed:

```sh
scripts/fdroid_check.sh --local <path/to/app-repo> <commit> docs/fdroid/<appid>.yml
```

It prints the SHA-256 of F-Droid's unsigned APK. Then build the **unsigned** release APK of the same commit yourself, in
a *fresh clone in a different directory* (no signing key → AGP writes `app-release-unsigned.apk`), and compare SHA-256.
Equal = reproducible. Commit the work in progress first (a scratch clone with a throwaway commit is fine) — AGP embeds
the commit hash, so both sides must build the same commit.

If they differ: unzip both and `diff -r`, then look inside the differing file (`cmp -l`, `llvm-readelf -n` for build
IDs, `strings | grep /home` for paths, `diffoscope` if installed). Fix, rebuild both, repeat. Read
`reference/troubleshooting.md` (in this skill's folder) for failures seen before.

**Release mode, after publishing** — the real check, against the GitHub APK:

```sh
scripts/fdroid_check.sh docs/fdroid/<appid>.yml [versionCode]
```

Prints `REPRODUCIBLE` when F-Droid would publish the developer's APK.

The first run downloads the image, the NDK and all submodules with full history; expect 15–30 minutes. Run it in the
background.

## 5. Release

With the user's OK: bump version, commit (including the Fastlane changelog), tag `vX.Y.Z`, build the signed APK from
that clean commit, verify its signer, push, create the GitHub release with the APK under the agreed asset name. Put the
tag's full commit hash in the metadata `commit:`, run the release-mode check.

## 6. Merge request to fdroiddata

1. Clone (shallow is fine) `https://gitlab.com/fdroid/fdroiddata.git`, add the user's fork as a remote, branch named
   after the app ID from `master`, copy the yml to `metadata/<appid>.yml`.
2. Lint in the buildserver image (fdroiddata's real `config/` dir is needed, hence the clone):
   `fdroid lint <appid>` and `fdroid rewritemeta <appid>` — rewritemeta must not change the file.
3. Commit `New app: <appid>`, one app per MR.
4. Fill in `.gitlab/merge_request_templates/Default.md`: what the app does, why it exists, "I'm the author", a link to
   the screenshots, and review notes (reproducible build verified locally, any `sudo`/`scandelete`/native-build
   explanations, why there is no ABI split if the APK is large). Tick only what is true.
5. Show the user the MR text. After their OK: push the branch to the fork and open the MR against `fdroid/fdroiddata`
   `master`, titled `New app: <App Name>` (`glab mr create --repo fdroid/fdroiddata --head <user>/fdroiddata
   --source-branch <branch> --target-branch master --title … --description "$(cat mr.md)"`).
6. The MR pipeline repeats the build check. Reviewers comment on the MR; answer there.

Rules to hand the developer for every later release:
- Commit the changelog `fastlane/metadata/android/en-US/changelogs/<versionCode>.txt`, tag `vX.Y.Z`, build from the clean
  tagged commit, upload the APK under the same asset name. Nothing to do on F-Droid; the bot picks it up in a few days.
- **Never replace an asset on an existing release.** If a release is wrong, ship a new version.
- If F-Droid reports a mismatch (the bot disables that build): run the release-mode check, diff, fix, release again.

## Out of scope / here be dragons

- **Play App Signing only** (no local key): the developer can't produce the APK F-Droid compares against. Either they
  sign GitHub releases with their own upload key (then F-Droid and Play installs won't update each other), or F-Droid
  signs with its own key (not reproducible, and can't be switched later).
- **Flutter / React Native**: possible, but needs the framework SDK as a submodule or srclib pinned to an exact
  version; follow fdroiddata's `templates/build-flutter.yml` / `build-react-native.yml`.
- **ABI splits**: allowed, but then each split APK must be published and match; keep one universal APK unless it's huge.
- **Anti-features** (tracking, non-free network services, ads): declare them; ask the user, don't guess.
