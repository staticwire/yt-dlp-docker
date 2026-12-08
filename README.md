# yt-dlp-docker

Container images of [yt-dlp](https://github.com/yt-dlp/yt-dlp) built only from official upstream
releases, each part verified, every image signed and attested (amd64 and arm64).

| Image | Contents | For |
| --- | --- | --- |
| `<version>` | yt-dlp, FFmpeg, ffprobe and Deno on Debian slim, runs as uid 10001 | running yt-dlp |
| `<version>-bin` | only the yt-dlp binary at `/yt-dlp`, `FROM scratch` | `COPY --from` into your own image |

Registries: `ghcr.io/staticwire/yt-dlp-docker` and `docker.io/staticwire/yt-dlp-docker`. Each
image is pushed to both under the same digest and tagged only after it is attested and signed.

This project is not affiliated with or endorsed by the yt-dlp, FFmpeg or Deno projects.

## Usage

```sh
docker run --rm --read-only --tmpfs /tmp:exec \
  --user "$(id -u):$(id -g)" -v "$PWD:/downloads" \
  ghcr.io/staticwire/yt-dlp-docker:<version> <URL>
```

Files land in the mounted `/downloads`. The yt-dlp binary unpacks itself into `/tmp` at start, so
a read-only root filesystem needs a writable, executable `/tmp`.

To take only the binary into your own image:

```dockerfile
COPY --from=ghcr.io/staticwire/yt-dlp-docker:<version>-bin@sha256:<digest> /yt-dlp /usr/local/bin/yt-dlp
```

Pin the digest that you verified (see [Verifying an image](#verifying-an-image)); a tag alone is
a name that a registry can move.

## What is inside

| Part | Source | Check |
| --- | --- | --- |
| yt-dlp | `yt-dlp_linux` / `yt-dlp_linux_aarch64` of the [release](https://github.com/yt-dlp/yt-dlp/releases) | OpenPGP signature of `SHA2-256SUMS` by the pinned yt-dlp release key, then SHA-256 |
| FFmpeg, ffprobe | `linux64-gpl` / `linuxarm64-gpl` of [yt-dlp/FFmpeg-Builds](https://github.com/yt-dlp/FFmpeg-Builds), the builds that yt-dlp tests against | SHA-256 pinned in `versions.env` from the release's `checksums.sha256` |
| Deno | official image `denoland/deno:bin-<version>` | image digest pinned in `versions.env` |
| Base | official `debian:<version>-slim` | image digest pinned in the `Dockerfile` |

yt-dlp needs FFmpeg to merge and convert formats and Deno to solve YouTube's JavaScript
challenges. The FFmpeg builds are full GPL builds of the FFmpeg development branch, not of a
numbered release; `ffplay` is left out. FFmpeg-Builds publishes checksums but no signature, so
its archives are pinned by SHA-256 when an update is proposed and checked on every build.

The image is large, about 555 MB unpacked: the two FFmpeg binaries are statically linked with
every codec and take 172 MB each. If you only need the yt-dlp binary, use the `-bin` image.

## Tags

- `<version>-bin` is published once per yt-dlp version and never rebuilt.
- `<version>` is the first runtime image of a yt-dlp version. When another build input changes
  while yt-dlp does not (FFmpeg, Deno, a base image, the Dockerfile), the new image gets
  `<version>-r2`, `-r3` and so on. These tags are
  published once and never rebuilt either.
- `latest` and `latest-bin` move to the newest images.

## Updates

`versions.env` pins every input. A daily workflow proposes newer inputs in a pull request, which
merges once CI has built and tested both images on both architectures:

- yt-dlp: each new release, the same day.
- FFmpeg: the last build of each month. FFmpeg-Builds keeps those builds long after it prunes the
  daily ones.
- Deno: the newest stable release once it is at least 7 days old.

Base images, actions and tool images come through Dependabot, also after a 7-day cooldown.

## Supply chain

Every published image index carries:

| What | How | Signed by |
| --- | --- | --- |
| SLSA v1 build provenance | [`actions/attest`](https://github.com/actions/attest), stored on GitHub and pushed next to the image | Sigstore certificate of `build-image.yml` |
| SBOM (SPDX 2.3, from syft), runtime image only | `actions/attest` with the SBOM as predicate, stored the same way | Sigstore certificate of `build-image.yml` |
| Signature of the digest | keyless `cosign sign`, logged in the public Rekor log | Sigstore certificate of `build-image.yml` |
| BuildKit provenance (`mode=max`) | attestation manifest inside the index | unsigned, informational |

The `-bin` image gets no SBOM: it holds one file, and the signed upstream sums already give its
SHA-256.

**SLSA Build Level 3.** The build, the push, the attestations and the signature all run in the
reusable workflow [`.github/workflows/build-image.yml`](.github/workflows/build-image.yml), which
`publish.yml` calls. GitHub documents that artifact attestations reach
[SLSA v1 Build Level 3 when they are made in a reusable workflow](https://docs.github.com/en/actions/how-tos/secure-your-work/use-artifact-attestations/increase-security-rating):
the signing certificate names the reusable workflow, a calling workflow cannot change its steps,
and verifiers pin it with `--signer-workflow`. Each job runs on a fresh GitHub-hosted runner, the
signing key is a short-lived Sigstore certificate bound to the job's OIDC token, and no
long-lived signing key exists.

Other measures:

- Every action is pinned by commit SHA, every base and tool image by digest.
- Workflows start from `permissions: {}`; only the publish job can write packages, attestations
  or request an OIDC token, and only it can read the Docker Hub token, which lives in an
  environment limited to `main`. Checkouts do not persist credentials.
  [zizmor](https://docs.zizmor.sh) (pedantic persona), actionlint and shellcheck check every
  pull request, and OpenSSF Scorecard runs weekly.
- Builds are reproducible: `SOURCE_DATE_EPOCH` is the commit time and BuildKit rewrites every
  timestamp, so the same commit gives the same platform image digests.
- Each architecture is built and tested on a native runner (read-only root, no network) before
  anything is pushed: versions of all four tools, yt-dlp finding FFmpeg and Deno, the common
  encoders, the user id, and the `-bin` binary matching the runtime one.

## Verifying an image

Resolve the digest of a tag once, then verify the digest:

```sh
IMAGE=ghcr.io/staticwire/yt-dlp-docker   # or docker.io/staticwire/yt-dlp-docker
DIGEST=$(docker buildx imagetools inspect "$IMAGE:<tag>" --format '{{json .Manifest.Digest}}' | tr -d '"')

# SLSA provenance, made by build-image.yml on main
gh attestation verify "oci://$IMAGE@$DIGEST" \
  --owner staticwire \
  --signer-workflow staticwire/yt-dlp-docker/.github/workflows/build-image.yml \
  --source-ref refs/heads/main \
  --deny-self-hosted-runners

# SBOM attestation (runtime image)
gh attestation verify "oci://$IMAGE@$DIGEST" \
  --owner staticwire \
  --signer-workflow staticwire/yt-dlp-docker/.github/workflows/build-image.yml \
  --predicate-type https://spdx.dev/Document/v2.3

# cosign signature
cosign verify "$IMAGE@$DIGEST" \
  --certificate-identity https://github.com/staticwire/yt-dlp-docker/.github/workflows/build-image.yml@refs/heads/main \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
```

`gh attestation verify` also takes `--bundle-from-oci` to read the attestation from the registry
instead of the GitHub API.

## Upstream verification

For yt-dlp the build downloads the release asset with `SHA2-256SUMS` and `SHA2-256SUMS.sig` and
fails unless:

1. `SHA2-256SUMS.sig` is a valid OpenPGP signature of `SHA2-256SUMS` made by the yt-dlp release
   signing key, pinned by fingerprint `AC0C BBE6 848D 6A87 3464  AF4E 57CF 6593 3B5A 7581`. The
   key is `yt-dlp-signing-key.asc`, a copy of
   [`public.key`](https://github.com/yt-dlp/yt-dlp/blob/master/public.key) of the yt-dlp
   repository. Verification uses `sqv` (Sequoia) from the pinned Debian base, so nothing is
   installed at build time.
2. The asset has exactly one line in the signed sums, and its SHA-256 matches.

For FFmpeg the archive must match the SHA-256 in `versions.env`, and for Deno the image must
match the digest there. Nothing is modified. If yt-dlp rotates its key, the build fails until the
new key and fingerprint are reviewed and committed here.

## Local build

```sh
docker buildx build --target runtime --load -t yt-dlp-docker:dev \
  $(sed -n 's/^\([A-Z0-9_]*\)=\(.*\)$/--build-arg \1=\2/p' versions.env) .
```

Use `--target bin` for the binary image. `.github/scripts/smoke-test.sh linux/amd64` builds both
and runs the tests of CI.

## License

The files in this repository (Dockerfile, workflows, scripts, documentation) are licensed under MIT, see `LICENSE`. The images also contain yt-dlp (Unlicense), FFmpeg (GPL-3.0-or-later), Deno (MIT) and Debian packages under their own licenses. The license texts of FFmpeg and Deno are in `/usr/share/licenses/` of the runtime image, and `/usr/share/licenses/ffmpeg/SOURCE` names the FFmpeg commit and the FFmpeg-Builds scripts, with the pinned commit of every bundled library, that the binaries were built from.

## Repository settings

The workflows rely on these settings of the GitHub repository:

- Actions: "Allow GitHub Actions to create and approve pull requests" on, so `update.yml` can open
  its pull requests; "Allow auto-merge" on, so they merge after CI.
- A ruleset on `main` that requires pull requests with 0 approvals and the status checks `lint`,
  `zizmor`, `image (amd64)` and `image (arm64)`.
- An environment `release` with the deployment branch policy "main" only, holding the secret
  `DOCKERHUB_TOKEN` (a Docker Hub access token with read and write access to the repository) and
  the variables `DOCKERHUB_USERNAME` and `DOCKERHUB_REPOSITORY` (`staticwire/yt-dlp-docker`).
  Without `DOCKERHUB_REPOSITORY` the images go to GHCR alone.
- After the first publish, the GHCR package set to public.
