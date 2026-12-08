#!/usr/bin/env bash
# Prints versions.env with the newest inputs that pass the update policy:
#   yt-dlp  the latest release, at once: its fixes keep downloads working, and the build checks
#           its signature
#   FFmpeg  the last build of the newest finished month, once it is at least 7 days old:
#           yt-dlp/FFmpeg-Builds keeps month-end builds long after it prunes the daily ones, so a
#           pinned build stays downloadable, and the week leaves time to find and pull a bad
#           build, since the builds carry checksums but no signature
#   Deno    the newest stable release of the pinned major version that is at least 7 days old,
#           like Dependabot's cooldown; a new major version waits for a person, because the
#           tests cannot show that YouTube still works with it
# Usage: GH_TOKEN=... resolve-latest.sh versions.env
set -euo pipefail

file=${1:?usage: resolve-latest.sh versions.env}
now=$(date -u +%s)
cutoff=$((now - 7 * 24 * 3600))

current() {
  sed -n "s/^$1=//p" "$file"
}

# yt-dlp
yt_dlp=$(gh api repos/yt-dlp/yt-dlp/releases/latest --jq .tag_name)
if [[ ! "$yt_dlp" =~ ^[0-9]{4}\.[0-9]{2}\.[0-9]{2}(\.[0-9]+)?$ ]]; then
  echo "::error::Unexpected yt-dlp tag: '$yt_dlp'" >&2
  exit 1
fi

# FFmpeg: the newest autobuild tag of an earlier month than the current one, published at least
# 7 days ago
month=$(date -u -d "@$now" +%Y-%m)
ffmpeg_release=$(gh api 'repos/yt-dlp/FFmpeg-Builds/releases?per_page=100' \
  --jq ".[] | select(.draft | not) | select((.published_at | fromdateiso8601) <= $cutoff) | .tag_name" |
  { grep -E '^autobuild-[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{2}-[0-9]{2}$' || true; } |
  awk -v m="autobuild-$month" '$0 < m' | sort | tail -1 || true)
if [[ -z "$ffmpeg_release" ]]; then
  echo "::error::No month-end build found in yt-dlp/FFmpeg-Builds" >&2
  exit 1
fi
sums=$(gh release download "$ffmpeg_release" --repo yt-dlp/FFmpeg-Builds --pattern checksums.sha256 --output -)
line() {
  grep -E "^[0-9a-f]{64}  ffmpeg-N-[0-9]+-g[0-9a-f]+-$1-gpl\.tar\.xz$" <<<"$sums" || true
}
amd64=$(line linux64)
arm64=$(line linuxarm64)
if [[ "$(wc -l <<<"$amd64")" != 1 || "$(wc -l <<<"$arm64")" != 1 || -z "$amd64" || -z "$arm64" ]]; then
  echo "::error::$ffmpeg_release has no single linux64-gpl and linuxarm64-gpl archive" >&2
  exit 1
fi
ffmpeg_version=$(sed -E 's/^.{64}  ffmpeg-(N-[0-9]+-g[0-9a-f]+)-linux64-gpl\.tar\.xz$/\1/' <<<"$amd64")
if [[ "$arm64" != *"ffmpeg-$ffmpeg_version-linuxarm64-gpl.tar.xz" ]]; then
  echo "::error::$ffmpeg_release has different versions for amd64 and arm64" >&2
  exit 1
fi
# GitHub records the SHA-256 of each release asset when it is uploaded; both must agree with
# checksums.sha256, so a replaced checksums file or archive does not go unnoticed
digests=$(gh api "repos/yt-dlp/FFmpeg-Builds/releases/tags/$ffmpeg_release" --jq '.assets[] | "\(.digest)  \(.name)"')
for entry in "$amd64" "$arm64"; do
  if ! grep -qxF "sha256:$entry" <<<"$digests"; then
    echo "::error::The GitHub digest of ${entry:66} in $ffmpeg_release does not match checksums.sha256" >&2
    exit 1
  fi
done

# Deno
deno_major=$(current DENO_VERSION | cut -d. -f1)
if [[ ! "$deno_major" =~ ^[0-9]+$ ]]; then
  echo "::error::Unexpected DENO_VERSION in $file" >&2
  exit 1
fi
deno_releases=$(gh api 'repos/denoland/deno/releases?per_page=50' \
  --jq ".[] | select((.draft or .prerelease) | not) | select((.published_at | fromdateiso8601) <= $cutoff) | .tag_name" |
  { grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' || true; } | sed 's/^v//' | sort -V)
deno=$(grep "^$deno_major\." <<<"$deno_releases" | tail -1 || true)
if [[ -z "$deno" ]]; then
  echo "::error::No Deno $deno_major release found" >&2
  exit 1
fi
newest=$(tail -1 <<<"$deno_releases")
if [[ "${newest%%.*}" != "$deno_major" ]]; then
  echo "::warning::Deno $newest is out; versions.env stays on Deno $deno_major until a person moves it" >&2
fi
deno_digest=$(docker buildx imagetools inspect "denoland/deno:bin-$deno" --format '{{json .Manifest}}' | jq -r .digest)
if [[ ! "$deno_digest" =~ ^sha256:[0-9a-f]{64}$ ]]; then
  echo "::error::Unexpected digest of denoland/deno:bin-$deno: '$deno_digest'" >&2
  exit 1
fi

# Never go back: a pinned input only moves forward
newer() {
  [[ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" == "$2" ]]
}
newer "$(current YT_DLP_VERSION)" "$yt_dlp" || yt_dlp=$(current YT_DLP_VERSION)
if [[ "$ffmpeg_release" < "$(current FFMPEG_RELEASE)" || "$ffmpeg_release" == "$(current FFMPEG_RELEASE)" ]]; then
  ffmpeg_release=$(current FFMPEG_RELEASE)
  ffmpeg_version=$(current FFMPEG_VERSION)
  amd64="$(current FFMPEG_SHA256_AMD64)  -"
  arm64="$(current FFMPEG_SHA256_ARM64)  -"
fi
if ! newer "$(current DENO_VERSION)" "$deno" || [[ "$deno" == "$(current DENO_VERSION)" ]]; then
  deno=$(current DENO_VERSION)
  deno_digest=$(current DENO_DIGEST)
fi

# Values from upstream stay data and never become part of a sed script
declare -A new=(
  [YT_DLP_VERSION]=$yt_dlp
  [FFMPEG_RELEASE]=$ffmpeg_release
  [FFMPEG_VERSION]=$ffmpeg_version
  [FFMPEG_SHA256_AMD64]=${amd64:0:64}
  [FFMPEG_SHA256_ARM64]=${arm64:0:64}
  [DENO_VERSION]=$deno
  [DENO_DIGEST]=$deno_digest
)
while IFS= read -r line || [[ -n "$line" ]]; do
  key=${line%%=*}
  if [[ "$line" == *=* && -n "${new[$key]+x}" ]]; then
    printf '%s=%s\n' "$key" "${new[$key]}"
  else
    printf '%s\n' "$line"
  fi
done <"$file"
