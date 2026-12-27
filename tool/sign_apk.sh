#!/usr/bin/env bash
# Signs a release APK and checks its identity.
#   tool/sign_apk.sh <input.apk> <output.apk> <version name>
# Needs OC_KEYSTORE_FILE and OC_KEYSTORE_PASSWORD, plus ANDROID_HOME.
set -euo pipefail

input=$1 output=$2 version=$3
: "${OC_KEYSTORE_FILE:?}" "${OC_KEYSTORE_PASSWORD:?}"
fail() { echo "error: $*" >&2; rm -f "$output"; exit 1; }

tools=$(find "$ANDROID_HOME/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -1)
apksigner=$tools/apksigner
[ -e "$apksigner" ] || apksigner=$tools/apksigner.bat

# Replaces the throwaway signature of the build job.
"$apksigner" sign --ks "$OC_KEYSTORE_FILE" --ks-type PKCS12 \
  --ks-key-alias "${OC_KEY_ALIAS:-ocmanager}" \
  --ks-pass env:OC_KEYSTORE_PASSWORD --key-pass env:OC_KEYSTORE_PASSWORD \
  --v4-signing-enabled false --out "$output" "$input"

expected=$(tr -d '[:space:]' < "${OC_CERTIFICATE_FILE:-android/release-certificate.sha256}")
actual=$("$apksigner" verify --print-certs "$output" | tr -d '\r' |
  sed -n 's/.*certificate SHA-256 digest: //p' | sort -u)
[ "$actual" = "$expected" ] || fail "signed with $actual, expected $expected"

"$tools/zipalign" -c -p 4 "$output" || fail "the APK is not aligned"

info=$("$tools/aapt2" dump badging "$output" | tr -d '\r')
grep -q "^package: name='io.github.vusiif.ocmanager' " <<< "$info" || fail "wrong package name"
grep -q "^package: .* versionName='$version' " <<< "$info" || fail "version is not $version"
build=$(tr -d '\r' < pubspec.yaml | sed -n 's/^version: .*+\([0-9]*\)$/\1/p')
grep -q "^package: .* versionCode='$build' " <<< "$info" || fail "build number is not $build"
! grep -q '^application-debuggable' <<< "$info" || fail "the APK is debuggable"
echo "signed $output with $actual"
