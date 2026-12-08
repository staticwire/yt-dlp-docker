#!/usr/bin/env bash
# Builds both images of versions.env for one platform and runs them the way they are meant to be
# used: read-only root, no network, a tmpfs with exec for the self-extracting yt-dlp binary.
# Usage: smoke-test.sh linux/amd64   (run from the root of the repository, on a native runner)
set -euo pipefail

platform=${1:?usage: smoke-test.sh <platform>}
out=$(.github/scripts/read-versions.sh versions.env)
version=$(sed -n 's/^version=//p' <<<"$out")
args=()
while IFS= read -r arg; do
  args+=(--build-arg "$arg")
done < <(sed -n '/^build-args<</,/^EOF_/{/^build-args<</d;/^EOF_/d;p}' <<<"$out")
declare -A want=()
for arg in "${args[@]}"; do
  [[ "$arg" == --build-arg ]] && continue
  want[${arg%%=*}]=${arg#*=}
done

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

docker buildx build --platform "$platform" "${args[@]}" --target runtime --load -t smoke:runtime .
docker buildx build --platform "$platform" "${args[@]}" --target bin --output type=local,dest="$tmp/bin" .

run() {
  docker run --rm --read-only --tmpfs /tmp:exec --network none "$@"
}
fail() {
  echo "::error::$platform: $*" >&2
  exit 1
}

got=$(run smoke:runtime --version)
[[ "$got" == "$version" ]] || fail "expected yt-dlp $version, got '$got'"

got=$(run --entrypoint ffmpeg smoke:runtime -hide_banner -version | head -1)
[[ "$got" == "ffmpeg version ${want[FFMPEG_VERSION]}-"* ]] || fail "unexpected ffmpeg: '$got'"
got=$(run --entrypoint ffprobe smoke:runtime -hide_banner -version | head -1)
[[ "$got" == "ffprobe version ${want[FFMPEG_VERSION]}-"* ]] || fail "unexpected ffprobe: '$got'"
got=$(run --entrypoint deno smoke:runtime --version | head -1)
[[ "$got" == "deno ${want[DENO_VERSION]} "* ]] || fail "unexpected deno: '$got'"

# yt-dlp must find all three tools on its own; the URL only makes it print its debug header
debug=$(run smoke:runtime -v --simulate "about:blank" 2>&1 || true)
grep -qE "^\[debug\] exe versions: ffmpeg ${want[FFMPEG_VERSION]}-.*ffprobe ${want[FFMPEG_VERSION]}-" <<<"$debug" ||
  fail "yt-dlp does not find ffmpeg and ffprobe: $(grep 'exe versions' <<<"$debug")"
grep -qE "^\[debug\] JS runtimes: .*deno-${want[DENO_VERSION]}" <<<"$debug" ||
  fail "yt-dlp does not find deno: $(grep 'JS runtimes' <<<"$debug")"

# The encoders that yt-dlp's audio extraction and video conversion rely on
for codec in libopus libmp3lame aac flac libvorbis; do
  run --entrypoint ffmpeg smoke:runtime -hide_banner -loglevel error \
    -f lavfi -i sine=duration=1 -c:a "$codec" -f null - || fail "ffmpeg cannot encode with $codec"
done
run --entrypoint ffmpeg smoke:runtime -hide_banner -loglevel error \
  -f lavfi -i testsrc=duration=1:size=320x240 -c:v libx264 -f null - || fail "ffmpeg cannot encode with libx264"

[[ "$(run --entrypoint id smoke:runtime -u)" == 10001 ]] || fail "the image does not run as uid 10001"

# The bin image holds the same verified binary
bin=$(sha256sum "$tmp/bin/yt-dlp" | cut -d' ' -f1)
runtime=$(run --entrypoint sha256sum smoke:runtime /usr/local/bin/yt-dlp | cut -d' ' -f1)
[[ "$bin" == "$runtime" ]] || fail "the bin and runtime images hold different yt-dlp binaries"
[[ "$(find "$tmp/bin" -mindepth 1 | wc -l)" == 1 ]] || fail "the bin image holds more than /yt-dlp"

echo "$platform: yt-dlp $version, ffmpeg ${want[FFMPEG_VERSION]}, deno ${want[DENO_VERSION]}: OK"
