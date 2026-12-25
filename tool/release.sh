#!/usr/bin/env bash
# Test, build and sign the APK here, then push main and publish the APK.
# Use this instead of `git push`: nothing is pushed unless the APK is ready.
set -euo pipefail
cd "$(dirname "$0")/.."

# SHA-256 of the permanent signing certificate (public, not a secret).
CERT=653b78b52abb8f75694e3610f440b0163eb59fd53e13660571b3cd50132fa698
REPO=TAKIGOKUL/PSC-Leveler
APK=build/app/outputs/flutter-apk/app-release.apk

die() { echo "Stopped: $*" >&2; exit 1; }

# The app needs Flutter 3.50.4 or newer; prefer the copy kept for it.
if [ -x "$HOME/development/flutter-3.50.4/bin/flutter" ]; then
  export PATH="$HOME/development/flutter-3.50.4/bin:$PATH"
fi

[ -f "$HOME/keystores/psc-blaster/key.properties" ] || die "the signing key is not on this computer."
[ -z "$(git status --porcelain)" ] || die "commit your changes first."
git fetch -q origin main
git merge-base --is-ancestor origin/main HEAD || die "GitHub has newer commits; run git pull first."
commit=$(git rev-parse HEAD)

last=$(gh release list -R "$REPO" -L 200 --json tagName \
  -q '[.[].tagName | select(test("^build-[0-9]+$")) | ltrimstr("build-") | tonumber] | max // 0')
build=$((last + 1))

echo "Testing..."
flutter pub get >/dev/null
flutter test --reporter failures-only

echo "Building build $build..."
flutter build apk --release --build-number="$build"

sdk=$(sed -n 's/^sdk.dir=//p' android/local.properties)
apksigner=$(find "$sdk/build-tools" -maxdepth 2 -name apksigner | sort -V | tail -n 1)
[ -n "$apksigner" ] || die "apksigner was not found in the Android SDK."
certs=$("$apksigner" verify --print-certs "$APK") || die "the APK is not signed."
grep -q "$CERT" <<<"$certs" || die "the APK is signed with the wrong key."

[ -z "$(git status --porcelain)" ] && [ "$(git rev-parse HEAD)" = "$commit" ] \
  || die "the code changed during the build; run this again."
cp "$APK" build/psc-blaster.apk

echo "Pushing and publishing..."
git push origin "$commit:refs/heads/main"
gh release create "build-$build" build/psc-blaster.apk -R "$REPO" --target "$commit" --latest \
  --title "PSC Blaster build $build" \
  --notes "Android: download psc-blaster.apk and open it on the phone. It installs over build 10 or newer and keeps your progress."
