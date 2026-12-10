# F-Droid build and verification failures seen in practice

Look up the symptom in `build.log` (or the fdroiddata MR pipeline log).

| Symptom | Cause | Fix |
|---|---|---|
| `ERROR: Found binary at …` / `Found ZIP file archive at …`, "Can't build due to N errors while scanning" | Prebuilt files in the repo or a submodule | Build them from source, or `scandelete:` the paths if the app doesn't use them |
| `make: not found`, `gcc: not found`, `cc: not found` | The buildserver image has no build-essential | `sudo:` → `apt-get update`, `apt-get install -y make gcc libc6-dev` |
| `[CXX1300] CMake 'X' was not found in SDK, PATH, or by cmake.dir` | CMake version not installed | `sdkmanager 'cmake;X'` as the first `build:` (or `prebuild:`) command |
| `SigningConfig with name 'release' not found` | F-Droid removed the `signingConfigs` block; build script uses `getByName` | `signingConfigs.findByName("release")` |
| `Android NDK version 'X' could not be found` (warning) followed by a download | Normal: fdroidserver installs the `ndk:` version | Make sure `ndk:` matches Gradle's `ndkVersion` |
| Build succeeds, APKs differ only in `lib/*/libX.so` | Absolute paths in native code, or the GNU build ID | `-ffile-prefix-map=<root>/=`, `-Wl,--build-id=none`; check with `strings libX.so \| grep /home` and `llvm-readelf -n` |
| APKs differ in `assets/dexopt/baseline.prof(m)` | ART baseline profile is machine-dependent | Disable `*ArtProfile*` tasks (and exclude `assets/dexopt/*` if it persists) |
| APKs differ in `META-INF/version-control-info.textproto` | Release APK was built from another commit or a dirty tree | Build from the clean tagged commit; commit version bumps before building |
| APKs differ in `classes*.dex` | Different compiler inputs: uncommitted changes, generated timestamps, different dependency versions (dynamic versions `1.+`, snapshots) | Pin dependency versions; remove build timestamps; build from the same commit |
| APKs differ in resources/`resources.arsc` | Generated resources with timestamps, or locale/filesystem ordering | Find the generator; make its output deterministic |
| Local check builds 0 native libraries but "succeeds" | Native build script hides errors (`|| true`) | Make it fail when nothing was built |
| `fatal: detected dubious ownership` in local mode | Mounted repo owned by another UID in the container | The script sets `safe.directory`; if running by hand, `git config --global --add safe.directory '*'` |
| MR pipeline: "lint" job fails | Metadata style | Run `fdroid lint` and `fdroid rewritemeta` in a fdroiddata clone; commit what rewritemeta writes |
| Bot later disables a version as "not reproducible" | That release's APK doesn't match (often built from a dirty tree) | Release-mode check on that version, find the cause, ship a new version; never replace the asset |
