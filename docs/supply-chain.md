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
publishes checksums but no signature, so its archives are pinned when an update is proposed.
FFmpeg is a development-branch build, not a numbered release; `ffplay` is left out.
`/usr/share/licenses/ffmpeg/SOURCE` in the image names the source it was built from.

## Updates

`versions.env` pins every input. `update.yml` proposes newer ones daily in a pull request that
merges after CI:

- yt-dlp: each release, at once.
- FFmpeg: the last build of each month (upstream keeps those, it prunes the daily ones).
- Deno: the newest stable release after a 7-day cooldown.

Dependabot updates actions and images with the same cooldown.

## Attestations and signatures

Each image index carries SLSA v1 provenance and, for the runtime image, an SPDX SBOM, both made
with [`actions/attest`](https://github.com/actions/attest), plus a keyless cosign signature. All
three are signed by the reusable workflow `.github/workflows/build-image.yml`, which is what
makes the provenance
[SLSA Build Level 3](https://docs.github.com/en/actions/how-tos/secure-your-work/use-artifact-attestations/increase-security-rating).
Images are pushed by digest and tagged only after they are attested and signed.

```sh
IMAGE=ghcr.io/staticwire/yt-dlp-docker
DIGEST=$(docker buildx imagetools inspect "$IMAGE:<tag>" --format '{{json .Manifest.Digest}}' | tr -d '"')

gh attestation verify "oci://$IMAGE@$DIGEST" --owner staticwire \
  --signer-workflow staticwire/yt-dlp-docker/.github/workflows/build-image.yml \
  --source-ref refs/heads/main --deny-self-hosted-runners

# SBOM of the runtime image
gh attestation verify "oci://$IMAGE@$DIGEST" --owner staticwire \
  --signer-workflow staticwire/yt-dlp-docker/.github/workflows/build-image.yml \
  --predicate-type https://spdx.dev/Document/v2.3
```

## Workflow hardening

Actions are pinned by commit SHA and images by digest. Workflows start from `permissions: {}`,
checkouts keep no credentials, and only the publish job can write packages or get an OIDC token.
zizmor (pedantic), actionlint and shellcheck run on every pull request. Builds are reproducible
(`SOURCE_DATE_EPOCH`, `rewrite-timestamp`) and each architecture is tested on a native runner
before anything is pushed.

## Local build

```sh
docker buildx build --target runtime --load -t yt-dlp-docker:dev \
  $(sed -n 's/^\([A-Z0-9_]*\)=\(.*\)$/--build-arg \1=\2/p' versions.env) .
.github/scripts/smoke-test.sh linux/amd64   # the tests of CI
```

## Repository settings

- Actions: "Allow GitHub Actions to create and approve pull requests" and "Allow auto-merge".
- Ruleset on `main`: pull requests, 0 approvals, required checks `lint`, `zizmor`,
  `image (amd64)`, `image (arm64)`.
- Environment `release`, branch `main` only: secret `DOCKERHUB_TOKEN`, variables
  `DOCKERHUB_USERNAME` and `DOCKERHUB_REPOSITORY`. Without them images go to GHCR only.
- After the first publish: make the GHCR package public.
