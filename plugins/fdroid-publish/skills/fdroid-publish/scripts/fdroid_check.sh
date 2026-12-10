#!/usr/bin/env bash
# Run F-Droid's own build of an app in F-Droid's buildserver container, the way the fdroiddata CI does.
#
# Release mode (after the tag and the GitHub release with the signed APK are published):
#   fdroid_check.sh METADATA.yml [versionCode]
#   Builds the commit named in the metadata from the public repo, downloads the signed APK (Binaries:) and
#   compares. Prints REPRODUCIBLE and exits 0 when F-Droid would publish the developer's own APK.
#
# Local mode (before releasing; nothing needs to be pushed):
#   fdroid_check.sh --local REPO_DIR COMMIT METADATA.yml [versionCode]
#   Builds COMMIT from the local git repo REPO_DIR (it must be committed there; submodules are fetched from their
#   own URLs) and prints the SHA-256 of F-Droid's unsigned APK. Compare it with the unsigned release APK you build
#   yourself from the same commit in a fresh clone (app-release-unsigned.apk).
#
# versionCode defaults to the last build entry in the metadata. METADATA.yml must be named <applicationId>.yml.
# Needs podman (or CONTAINER=docker) and network. Work files and build.log go to OUT (default ./build/fdroid-check).
set -euo pipefail

IMAGE=${IMAGE:-registry.gitlab.com/fdroid/fdroidserver:buildserver-trixie}
CONTAINER=${CONTAINER:-podman}
OUT=${OUT:-$PWD/build/fdroid-check}

LOCAL_REPO="" LOCAL_COMMIT=""
if [ "${1:-}" = --local ]; then
  LOCAL_REPO=$(cd "${2:?--local REPO_DIR COMMIT METADATA.yml}" && pwd)
  LOCAL_COMMIT=$(git -C "$LOCAL_REPO" rev-parse "${3:?commit}^{commit}")
  shift 3
fi
META=$(realpath "${1:?usage: fdroid_check.sh [--local REPO_DIR COMMIT] METADATA.yml [versionCode]}")
APPID=$(basename "$META" .yml)
VERCODE=${2:-$(grep -E '^ +versionCode:' "$META" | tail -1 | awk '{print $2}')}

rm -rf "$OUT" && mkdir -p "$OUT/metadata"
if [ -n "$LOCAL_REPO" ]; then
  # Build the local commit: Repo -> the mounted repo, commit -> COMMIT, no reference APK to compare with.
  python3 - "$META" "$OUT/metadata/$APPID.yml" "$VERCODE" "$LOCAL_COMMIT" <<'EOF'
import re, sys
src, dst, vercode, commit = sys.argv[1:]
lines = open(src).read().splitlines(keepends=True)
out, in_entry = [], False
for l in lines:
    if re.match(r'^(Binaries|AllowedAPKSigningKeys):', l):
        continue
    if l.startswith('Repo:'):
        l = 'Repo: /src\n'
    m = re.match(r'^ +versionCode: *(\d+)', l)
    if m:
        in_entry = (m.group(1) == vercode)
    elif re.match(r'^  - ', l):
        in_entry = False
    if in_entry and re.match(r'^ +commit:', l):
        l = re.sub(r'commit:.*', 'commit: ' + commit, l)
    out.append(l)
open(dst, 'w').write(''.join(out))
EOF
  MOUNT=(-v "$LOCAL_REPO:/src:ro,z")
else
  cp "$META" "$OUT/metadata/"
  MOUNT=()
fi
printf 'sdk_path: /opt/android-sdk\n' > "$OUT/config.yml"
chmod 600 "$OUT/config.yml"

echo "F-Droid build of $APPID:$VERCODE${LOCAL_COMMIT:+ (local commit $LOCAL_COMMIT)} in $IMAGE"
echo "log: $OUT/build.log (first run: 15-30 min)"
"$CONTAINER" run --rm -v "$OUT:/fdroiddata:Z" "${MOUNT[@]}" "$IMAGE" bash -c '
  set -e
  source /etc/profile.d/bsenv.sh
  git clone -q --depth 1 https://gitlab.com/fdroid/fdroidserver.git $fdroidserver
  git config --system --add safe.directory "*"
  chown -R vagrant /fdroiddata $home_vagrant
  cd /fdroiddata
  sudo --preserve-env --user vagrant env PATH=$fdroidserver:$PATH PYTHONPATH=$fdroidserver HOME=$home_vagrant \
    fdroid build --verbose --test --on-server --no-tarball '"$APPID:$VERCODE"' || rc=$?
  chown -R 0:0 /fdroiddata   # rootless podman: container root is the host user, so the host can delete OUT
  exit ${rc:-0}
' > "$OUT/build.log" 2>&1 || true
grep -E 'ERROR|CRITICAL|BUILD (SUCCESSFUL|FAILED)|Successfully built' "$OUT/build.log" || true

APK="$OUT/tmp/${APPID}_$VERCODE.apk"
if [ -n "$LOCAL_REPO" ]; then
  [ -e "$APK" ] || { echo "BUILD FAILED: see $OUT/build.log"; exit 1; }
  echo "F-Droid's unsigned APK: $APK"
  sha256sum "$APK"
  echo "Compare with sha256sum of app-release-unsigned.apk built from $LOCAL_COMMIT in a fresh clone."
elif [ -e "$OUT/tmp/binaries/${APPID}_$VERCODE.binary.apk" ]; then
  # fdroidserver keeps the downloaded reference APK only when it matched the build.
  echo "REPRODUCIBLE: F-Droid's build of $VERCODE matches the published signed APK."
else
  echo "NOT REPRODUCIBLE (or build failed): see $OUT/build.log; F-Droid's unsigned build is under $OUT/tmp/."
  exit 1
fi
