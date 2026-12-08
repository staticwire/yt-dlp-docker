# Supply chain

## Sources and checks

| Part | Source | Check |
| --- | --- | --- |
| yt-dlp | release assets of [yt-dlp/yt-dlp](https://github.com/yt-dlp/yt-dlp/releases) | OpenPGP signature of `SHA2-256SUMS` by the pinned release key, then SHA-256 |
| FFmpeg, ffprobe | `*-gpl` builds of [yt-dlp/FFmpeg-Builds](https://github.com/yt-dlp/FFmpeg-Builds), the ones yt-dlp tests against | SHA-256 pinned in `versions.env` |
| Deno | official image `denoland/deno:bin-<version>` | digest pinned in `versions.env` |
| Base | official `debian:<version>-slim` | digest pinned in the `Dockerfile` |

The yt-dlp key is `yt-dlp-signing-key.asc`, a copy of upstream
[`public.key`](https://github.com/yt-dlp/yt-dlp/blob/master/public.key), pinned by fingerprint
`AC0C BBE6 848D 6A87 3464  AF4E 57CF 6593 3B5A 7581` and checked with `sqv`. FFmpeg-Builds
publishes checksums but no signature, so its archives are pinned when an update is proposed, and
their checksums must match the digests GitHub recorded when the archives were uploaded.
FFmpeg is a development-branch build, not a numbered release; `ffplay` is left out.
`/usr/share/licenses/ffmpeg/SOURCE` in the image names the source it was built from.

## Updates

`versions.env` pins every input. `update.yml` proposes newer ones daily in a pull request that
merges after CI:

- yt-dlp: each release, at once.
- FFmpeg: the last build of each month, once it is 7 days old (upstream keeps those, it prunes
  the daily ones).
- Deno: the newest stable release of the same major version after a 7-day cooldown. A new major
  version is moved by hand.

A failed update or publish run, and an update that has not merged after two days, open an issue.

Dependabot updates actions and images with the same cooldown; digest and patch updates of images
merge after CI, the rest waits for review.

## Attestations and signatures

Each image index carries SLSA v1 provenance and, for the runtime image, an SPDX SBOM of its amd64
image, both made with [`actions/attest`](https://github.com/actions/attest), plus a keyless
cosign signature. All three are signed by the reusable workflow
`.github/workflows/build-image.yml`, which is what makes the provenance
[SLSA Build Level 3](https://docs.github.com/en/actions/how-tos/secure-your-work/use-artifact-attestations/increase-security-rating).
Images are pushed by digest and tagged only after they are attested and signed. A version tag
never moves: if a registry already has it on another digest, the run stops.

```sh
IMAGE=docker.io/staticwire/yt-dlp-docker
DIGEST=$(docker buildx imagetools inspect "$IMAGE:<tag>" --format '{{json .Manifest.Digest}}' | tr -d '"')

gh attestation verify "oci://$IMAGE@$DIGEST" --repo staticwire/yt-dlp-docker \
  --signer-workflow staticwire/yt-dlp-docker/.github/workflows/build-image.yml \
  --source-ref refs/heads/main --deny-self-hosted-runners

# SBOM of the runtime image
gh attestation verify "oci://$IMAGE@$DIGEST" --repo staticwire/yt-dlp-docker \
  --signer-workflow staticwire/yt-dlp-docker/.github/workflows/build-image.yml \
  --source-ref refs/heads/main --deny-self-hosted-runners \
  --predicate-type https://spdx.dev/Document/v2.3
```

## Workflow hardening

Actions are pinned by commit SHA and images by digest. Workflows start from `permissions: {}`,
and checkouts keep no credentials. The job that pushes an image cannot sign it. The job that
signs and attests it runs no build or SBOM tool. syft, which makes the SBOM, runs in a job with
no permission, token or registry login. The mirror job, which copies verified tags to
Docker Hub, signs the copies.

zizmor (pedantic), actionlint and shellcheck run on every pull request. Builds are reproducible
(`SOURCE_DATE_EPOCH`, `rewrite-timestamp`). Each architecture is tested on a native runner before
anything is pushed, and the published image is run again by its digest on both.

## Local build

```sh
docker buildx build --target runtime --load -t yt-dlp-docker:dev \
  $(sed -n 's/^\([A-Z0-9_]*\)=\(.*\)$/--build-arg \1=\2/p' versions.env) .
.github/scripts/smoke-test.sh linux/amd64   # the tests of CI
```
