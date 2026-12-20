#!/usr/bin/env bash
# Reads versions.env, checks the format of every value, and prints GitHub step outputs:
#   version     the yt-dlp version
#   inputs      SHA-256 over what reaches the runtime image: versions.env and the Dockerfile
#               from the deno stage on, both without comments and blank lines, and the license
#               of Deno
#   build-args  one KEY=VALUE per line, for docker buildx --build-arg
# The values become build arguments and tags, so anything unexpected stops the run.
set -euo pipefail

file=${1:?usage: read-versions.sh versions.env}
root=$(dirname "$file")

declare -A pattern=(
  [YT_DLP_VERSION]='^[0-9]{4}\.[0-9]{2}\.[0-9]{2}(\.[0-9]+)?$'
  [FFMPEG_RELEASE]='^autobuild-[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{2}-[0-9]{2}$'
  [FFMPEG_VERSION]='^N-[0-9]+-g[0-9a-f]+$'
  [FFMPEG_SHA256_AMD64]='^[0-9a-f]{64}$'
  [FFMPEG_SHA256_ARM64]='^[0-9a-f]{64}$'
  [DENO_VERSION]='^[0-9]+\.[0-9]+\.[0-9]+$'
  [DENO_DIGEST]='^sha256:[0-9a-f]{64}$'
)

declare -A value=()
while IFS= read -r line || [[ -n "$line" ]]; do
  [[ -z "$line" || "$line" == \#* ]] && continue
  if [[ ! "$line" =~ ^([A-Z0-9_]+)=(.*)$ ]]; then
    echo "::error::$file: unexpected line: $line" >&2
    exit 1
  fi
  key=${BASH_REMATCH[1]}
  val=${BASH_REMATCH[2]}
  if [[ -z "${pattern[$key]+x}" ]]; then
    echo "::error::$file: unknown key $key" >&2
    exit 1
  fi
  if [[ -n "${value[$key]+x}" ]]; then
    echo "::error::$file: $key is set twice" >&2
    exit 1
  fi
  if [[ ! "$val" =~ ${pattern[$key]} ]]; then
    echo "::error::$file: $key has an unexpected value: '$val'" >&2
    exit 1
  fi
  value[$key]=$val
done <"$file"

for key in "${!pattern[@]}"; do
  if [[ -z "${value[$key]+x}" ]]; then
    echo "::error::$file: $key is missing" >&2
    exit 1
  fi
done

runtime=$(sed -n '/^FROM denoland\/deno:.* AS deno$/,$p' "$root/Dockerfile")
if [[ -z "$runtime" ]]; then
  echo "::error::$root/Dockerfile has no deno stage" >&2
  exit 1
fi

inputs=$({
  grep -vE '^[[:space:]]*(#|$)' "$file"
  grep -vE '^[[:space:]]*(#|$)' <<<"$runtime"
  cat "$root/licenses/deno-LICENSE.md"
} | sha256sum | cut -d' ' -f1)

echo "version=${value[YT_DLP_VERSION]}"
echo "inputs=$inputs"
delimiter="EOF_$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')"
echo "build-args<<$delimiter"
for key in $(printf '%s\n' "${!value[@]}" | sort); do
  echo "$key=${value[$key]}"
done
echo "$delimiter"
