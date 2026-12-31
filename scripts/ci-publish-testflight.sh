#!/usr/bin/env bash
# CI half of the TestFlight release (.github/workflows/testflight.yml). Adapted from ourostack/gatefold's
# scripts/ci-publish-testflight.sh. Two halves, so that Ouro Feel and the build wait for a Mac at the same time:
#   build    on a Mac, beside Ouro Feel: picks the next build number, archives and exports with the long-lived signing
#            identity the workflow installed, and uploads. The build is then with Apple and with nobody else.
#   testers  on Linux, once Ouro Feel has passed on the same commit: waits for App Store Connect to process the build, then
#            hands it to the internal and external ("Poopalz Pals") groups through apple-distribution-kit, which also
#            submits it for beta review.
#
# Inputs (environment):
#   APPLE_DISTRIBUTION_KIT_BIN, APPLE_DISTRIBUTION_KIT_CONFIG   the pinned kit and its App Store Connect key config
#   POOPALZ_SIGNING_XCCONFIG, POOPALZ_EXPORT_OPTIONS_PLIST      build: written by `signing profiles`
#   POOPALZ_BUILD_NUMBER                                         build: optional override; else the number after Apple's highest
#                                                                testers: the build to hand on
#   POOPALZ_VERSION                                              testers: that build's version
#   POOPALZ_WHATS_NEW_FILE                                       testers: their notes (at most 4000 characters)
#   APP_REVIEW_CONTACT_PHONE, APP_REVIEW_CONTACT_EMAIL           testers: beta review contact (secrets, never in the repo)
#   POOPALZ_ARTIFACT_DIR                                         where answers and logs are kept
# No key, token, issuer ID or certificate is printed.
set -euo pipefail
cd "$(dirname "$0")/.."

MANIFEST="distribution/apple-distribution.json"
BUNDLE_ID="com.poopalz.app"
GROUPS_IN_MANIFEST=("Poopalz Internal" "Poopalz Pals")
out="${POOPALZ_ARTIFACT_DIR:-$PWD/build/ci-testflight}"
mkdir -p "$out"

fail() { echo "ci-publish-testflight: $*" >&2; exit 1; }
kit() { node "$APPLE_DISTRIBUTION_KIT_BIN" "$@"; }
asc_get() {
  local body
  body="$(kit asc get "$@" --config "$APPLE_DISTRIBUTION_KIT_CONFIG" --json)" \
    || { printf '%s\n' "$body" | jq -c '.error // .' >&2 || true; echo "App Store Connect GET failed: $*" >&2; return 1; }
  printf '%s\n' "$body"
}

needs() { for v in "$@"; do [[ -n "${!v:-}" ]] || fail "$v is not set"; done; }
needs KIT_WHY APPLE_DISTRIBUTION_KIT_BIN APPLE_DISTRIBUTION_KIT_CONFIG

find_app() {
  asc_get --path /v1/apps --query "filter[bundleId]=$BUNDLE_ID" --query limit=1 > "$out/asc-app.json"
  app_id="$(jq -r '.result.data[0].id // empty' "$out/asc-app.json")"
  [[ -n "$app_id" ]] || fail "no App Store Connect app for $BUNDLE_ID"
}

send_build() {
needs POOPALZ_SIGNING_XCCONFIG POOPALZ_EXPORT_OPTIONS_PLIST
lane() { BUNDLE_ID="$BUNDLE_ID" node "$(dirname "$APPLE_DISTRIBUTION_KIT_BIN")/../testflight/lane.mjs" "$@"; }
# A group set to get every build would get this one before Ouro Feel has passed it.
lane held-back
key_id="$(jq -er .keyId "$APPLE_DISTRIBUTION_KIT_CONFIG")"
issuer_id="$(jq -er .issuerId "$APPLE_DISTRIBUTION_KIT_CONFIG")"
key_path="$(jq -er .privateKeyPath "$APPLE_DISTRIBUTION_KIT_CONFIG")"
provider_id="$(jq -er .team.providerPublicId "$MANIFEST")"
version="$(sed -nE 's/^ *MARKETING_VERSION: *"?([0-9.]+)"?.*/\1/p' project.yml | head -1)"
[[ -n "$version" ]] || fail "could not read MARKETING_VERSION from project.yml"
# Apple closes a number once it approves it, so the kit moves past those.
version="$(kit store next-version --bundle-id "$BUNDLE_ID" --project "$version" --config "$APPLE_DISTRIBUTION_KIT_CONFIG")"
[[ "$version" =~ ^[0-9.]+$ ]] || fail "the kit gave no version number: $version"

# 1. The next build number.
if [[ -n "${POOPALZ_BUILD_NUMBER:-}" ]]; then
  [[ "$POOPALZ_BUILD_NUMBER" =~ ^[0-9]+$ ]] || fail "POOPALZ_BUILD_NUMBER must be a number"
  build="$POOPALZ_BUILD_NUMBER"
else
  # Counts what Apple is still taking in too, because another run can have sent it minutes ago.
  build="$(lane number)"
  [[ "$build" =~ ^[0-9]+$ ]] || fail "the kit gave no build number: $build"
fi
{ echo "build=$build"; echo "version=$version"; } >> "${GITHUB_OUTPUT:-/dev/null}"
echo "Building Poopalz $version ($build) from $(git rev-parse --short HEAD)"

# 2. Archive and export, signed manually with the imported identity (no Apple calls from xcodebuild).
xcodegen generate
xcodebuild archive -project Poopalz.xcodeproj -scheme Poopalz -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$out/Poopalz.xcarchive" \
  -xcconfig "$POOPALZ_SIGNING_XCCONFIG" CURRENT_PROJECT_VERSION="$build" MARKETING_VERSION="$version" > "$out/archive.log" 2>&1 \
  || { tail -80 "$out/archive.log"; fail "archive failed"; }
xcodebuild -exportArchive -archivePath "$out/Poopalz.xcarchive" -exportPath "$out/export" \
  -exportOptionsPlist "$POOPALZ_EXPORT_OPTIONS_PLIST" > "$out/export.log" 2>&1 \
  || { tail -80 "$out/export.log"; fail "export failed"; }
ipa="$out/export/Poopalz.ipa"
[[ -f "$ipa" ]] || fail "no IPA at $ipa"
ipa_build="$(unzip -p "$ipa" 'Payload/*.app/Info.plist' | plutil -extract CFBundleVersion raw -o - - 2>/dev/null || true)"
[[ "$ipa_build" == "$build" ]] || fail "the IPA is build ${ipa_build:-unknown}, expected $build"
shasum -a 256 "$ipa" | tee "$out/Poopalz.ipa.sha256"

# 3. Upload, without altool's own hour-long wait: step 4 judges the build by its processing state. Ouro Feel is testing this
# commit meanwhile, and step 5 comes only after its pass.
upload_ok=true
kit xcode run --why "$KIT_WHY" --kind altool-upload --mode apply --feel-later --package-path "$ipa" --platform ios --no-wait \
  --api-key "$key_id" --api-issuer "$issuer_id" --p8-file-path "$key_path" \
  --provider-public-id "$provider_id" --json > "$out/altool-upload.raw" || upload_ok=false
jq --arg k "$key_id" --arg i "$issuer_id" \
  'def scrub: reduce ([$k, $i][] | select(length > 0)) as $s (.; split($s) | join("[REDACTED]"));
   del(.command, .argv, .args) | if type == "object" then (.stdout, .stderr) |= (if type == "string" then scrub else . end) else . end' \
  "$out/altool-upload.raw" > "$out/altool-upload.json" 2>/dev/null || : > "$out/altool-upload.json"
: > "$out/altool-upload.raw"
if [[ "$upload_ok" == false ]]; then
  upload_log="$(jq -r '[.stdout, .stderr] | map(strings) | join("\n")' "$out/altool-upload.json" 2>/dev/null || true)"
  grep -q '^UPLOAD SUCCEEDED' <<< "$upload_log" && ! grep -q 'UPLOAD FAILED' <<< "$upload_log" \
    || { cat "$out/altool-upload.json"; fail "upload failed"; }
  echo "::warning::altool logged UPLOAD SUCCEEDED but exited non-zero; the processing state decides."
fi
echo "Build $build is with Apple. It goes to testers once Ouro Feel has passed on this commit."
}

give_to_testers() {
needs POOPALZ_BUILD_NUMBER POOPALZ_VERSION POOPALZ_WHATS_NEW_FILE APP_REVIEW_CONTACT_PHONE APP_REVIEW_CONTACT_EMAIL
[[ -s "$POOPALZ_WHATS_NEW_FILE" ]] || fail "the What's New file is empty"
(( $(wc -m < "$POOPALZ_WHATS_NEW_FILE") <= 4000 )) || fail "What's New is over 4000 characters"
build="$POOPALZ_BUILD_NUMBER" version="$POOPALZ_VERSION"
find_app

# 4. Wait for processing (up to an hour).
build_id=""
for attempt in $(seq 1 120); do
  asc_get --path /v1/builds --query "filter[app]=$app_id" --query "filter[version]=$build" \
    --query "filter[preReleaseVersion.version]=$version" --query limit=5 > "$out/asc-build-poll.json" || true
  state="$(jq -r '[.result.data[]?.attributes.processingState] | unique | join(",")' "$out/asc-build-poll.json" 2>/dev/null || true)"
  build_id="$(jq -r '.result.data[]? | select(.attributes.processingState == "VALID") | .id' "$out/asc-build-poll.json" 2>/dev/null | head -1)"
  [[ -n "$build_id" ]] && break
  [[ "$state" == *FAILED* || "$state" == *INVALID* ]] && fail "App Store Connect processing ended $state"
  echo "build $build not processed yet (state=${state:-not listed}, check $attempt/120)"
  sleep 30
done
[[ -n "$build_id" ]] || fail "build $build was not processed within an hour"
date -u +%FT%TZ > "$out/processed-at.txt"
echo "Build $build is processed ($build_id)"

# 5. Groups, notes, beta app details, beta review details and the beta review submission, through the kit.
asc_get --path "/v1/builds/$build_id/buildBetaDetail" > "$out/asc-build-beta-detail.json"
detail_id="$(jq -r '.result.data.id // empty' "$out/asc-build-beta-detail.json")"
[[ -n "$detail_id" ]] || fail "no build beta detail for $build_id"
asc_get --path "/v1/apps/$app_id/betaAppReviewDetail" > "$out/asc-beta-review-detail.json"
review_detail_id="$(jq -r '.result.data.id // empty' "$out/asc-beta-review-detail.json")"
asc_get --path "/v1/apps/$app_id/betaGroups" --query limit=200 > "$out/asc-beta-groups.json"
group_args=()
for name in "${GROUPS_IN_MANIFEST[@]}"; do
  id="$(jq -r --arg n "$name" '.result.data[]? | select(.attributes.name == $n) | .id' "$out/asc-beta-groups.json" | head -1)"
  [[ -n "$id" ]] && group_args+=(--group-id "$name=$id")
done
notes="$(cat "$POOPALZ_WHATS_NEW_FILE")"
jq --arg notes "$notes" --arg phone "$APP_REVIEW_CONTACT_PHONE" --arg email "$APP_REVIEW_CONTACT_EMAIL" \
  '(.channels[] | select(.id == "ios-testflight") | .testflight) |= (.build.whatsNew = $notes
     | .betaReview.contactPhone = $phone | .betaReview.contactEmail = $email)' \
  "$MANIFEST" > "$out/apple-distribution.release.json"
publish() { # publish MODE MANIFEST
  kit testflight publish --why "$KIT_WHY" --mode "$1" --manifest "$2" --channel ios-testflight \
    --app-id "$app_id" --build-id "$build_id" --build-beta-detail-id "$detail_id" \
    ${review_detail_id:+--beta-app-review-detail-id "$review_detail_id"} ${group_args[@]+"${group_args[@]}"} \
    --artifact "$out/testflight-publish-$1.json" \
    --config "$APPLE_DISTRIBUTION_KIT_CONFIG" --json > "$out/testflight-publish-$1-output.json"
}
release="$out/apple-distribution.release.json"
for mode in dry-run apply; do
  if ! publish "$mode" "$release"; then
    problem="$(jq -r '.error.problem // .error.message // empty' "$out/testflight-publish-$mode-output.json" 2>/dev/null || true)"
    if [[ "$problem" == *"Another build is in review"* ]]; then
      # Apple reviews one build at a time, and the kit sends a build to external groups only with a review
      # submission. So this build goes to internal testers now; the next build after the review ends goes external.
      echo "::warning::Another build is in beta review, so build $build goes to internal testers only."
      jq 'del(.channels[].testflight.betaReview) | .channels[].testflight.groups |= map(select(.type != "external"))' \
        "$release" > "$out/apple-distribution.no-review.json"
      group_args=("--group-id" "Poopalz Internal=$(jq -r '.result.data[]? | select(.attributes.name == "Poopalz Internal") | .id' "$out/asc-beta-groups.json" | head -1)")
      release="$out/apple-distribution.no-review.json"
      publish "$mode" "$release" && continue
    fi
    jq -c '.error // .' "$out/testflight-publish-$mode-output.json" 2>/dev/null || cat "$out/testflight-publish-$mode-output.json"
    fail "testflight publish $mode failed"
  fi
done
# Scrub the review contact from the artifacts before they are uploaded.
for f in "$out"/testflight-publish-*.json "$out"/apple-distribution.*.json; do
  [[ -f "$f" ]] && sed -i.bak -e "s/$APP_REVIEW_CONTACT_PHONE/[REDACTED]/g" -e "s/$APP_REVIEW_CONTACT_EMAIL/[REDACTED]/g" "$f" && rm "$f.bak"
done

# 6. Read back.
asc_get --path "/v1/buildBetaDetails/$detail_id" > "$out/asc-build-beta-detail-after.json"
internal_state="$(jq -r '.result.data.attributes.internalBuildState // empty' "$out/asc-build-beta-detail-after.json")"
external_state="$(jq -r '.result.data.attributes.externalBuildState // empty' "$out/asc-build-beta-detail-after.json")"
jq -n --arg sourceSha "$(git rev-parse HEAD)" --arg version "$version" --arg buildNumber "$build" --arg buildId "$build_id" \
  --arg internal "$internal_state" --arg external "$external_state" --arg uploadedAt "$(jq -r '.result.data[]? | select(.attributes.processingState == "VALID") | .attributes.uploadedDate' "$out/asc-build-poll.json" | head -1)" \
  --arg processedAt "$(cat "$out/processed-at.txt")" \
  '{sourceSha:$sourceSha, version:$version, buildNumber:$buildNumber, buildId:$buildId, internalBuildState:$internal,
    externalBuildState:$external, uploadedAt:$uploadedAt, processedAt:$processedAt}' | tee "$out/testflight-publish-summary.json"
echo "Poopalz $version ($build): internal $internal_state, external $external_state."
}

case "${1:-}" in
  build) send_build ;;
  testers) give_to_testers ;;
  *) fail "say which half: build or testers" ;;
esac
