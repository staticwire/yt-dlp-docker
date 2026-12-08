# Security Policy

## Supported versions

Only the newest published tags (`latest` and `latest-bin`) are supported. Version tags are
published once and never rebuilt; a fix in this repository reaches users as a new revision tag
(`<version>-r<N>`) of the runtime image, or with the next yt-dlp release.

## Reporting a vulnerability

Report vulnerabilities privately through GitHub's Private Vulnerability Reporting. Do not open
public issues for security bugs.

1. Open <https://github.com/staticwire/yt-dlp-docker/security/advisories/new>.
2. Fill in the advisory form: affected tags or digests, reproduction steps, impact, and any
   suggested mitigation.
3. Attach proof-of-concept material to the draft advisory instead of linking to external services.
4. Submit. The advisory stays private between you and the maintainer until it is published.

Reports of vulnerabilities found with AI tools are accepted only with a reproduction that the
reporter ran.

Expect an acknowledgment within 7 days. The project has one maintainer, and there is no SLA for
triage, fix or disclosure after the acknowledgment.

## Scope

In scope:

- `Dockerfile`: any way to get a binary into an image that is not the official yt-dlp release
  asset whose checksum is in the `SHA2-256SUMS` signed by the pinned yt-dlp release key, the
  yt-dlp/FFmpeg-Builds archive with the SHA-256 that `versions.env` pins, or the Deno binary of
  the official image with the digest that `versions.env` pins.
- `.github/scripts/`: any way for an upstream release to put an unexpected value into
  `versions.env`, a tag or a build argument.
- `.github/workflows/`: anything that lets a third party push, re-tag, attest or sign an image of
  `ghcr.io/staticwire/yt-dlp-docker` or `docker.io/staticwire/yt-dlp-docker`, or leaks the
  workflow token or the Docker Hub token.
- Provenance, SBOM and signature: anything that makes `cosign verify` or `gh attestation verify`
  as described in the README accept an image this repository did not build.

Out of scope:

- Vulnerabilities in yt-dlp, FFmpeg or Deno themselves. Report them to
  [yt-dlp](https://github.com/yt-dlp/yt-dlp/security), [FFmpeg](https://ffmpeg.org/security.html)
  or [Deno](https://github.com/denoland/deno/security).
- Issues in third-party GitHub Actions or base images. Report them to their maintainers; this
  repository pins every action by commit SHA and every image by digest.
