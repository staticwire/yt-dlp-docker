# yt-dlp-docker

[yt-dlp](https://github.com/yt-dlp/yt-dlp) container images built only from official upstream
releases. Every part is verified, every image is signed and attested. amd64 and arm64.

| Tag | Contents |
| --- | --- |
| `<version>` | yt-dlp, FFmpeg, ffprobe and Deno on Debian slim, non-root |
| `<version>-bin` | only `/yt-dlp`, for `COPY --from` into your own image |

Registries: `ghcr.io/staticwire/yt-dlp-docker`, `docker.io/staticwire/yt-dlp-docker`.

Not affiliated with the yt-dlp, FFmpeg or Deno projects.

## Usage

```sh
docker run --rm --read-only --tmpfs /tmp:exec \
  --user "$(id -u):$(id -g)" -v "$PWD:/downloads" \
  ghcr.io/staticwire/yt-dlp-docker:<version> <URL>
```

yt-dlp unpacks itself into `/tmp`, so a read-only container needs `--tmpfs /tmp:exec`.

```dockerfile
COPY --from=ghcr.io/staticwire/yt-dlp-docker:<version>-bin@sha256:<digest> /yt-dlp /usr/local/bin/yt-dlp
```

## Tags

- `<version>` and `<version>-bin` are published once and never rebuilt.
- A rebuild with newer FFmpeg, Deno or base image for the same yt-dlp gets `<version>-r2`, `-r3`, …
- `latest` and `latest-bin` follow the newest images.

New yt-dlp releases are published the same day. FFmpeg and Deno updates arrive through pull
requests that CI tests on both architectures before they merge.

## Verify

```sh
cosign verify ghcr.io/staticwire/yt-dlp-docker@<digest> \
  --certificate-identity https://github.com/staticwire/yt-dlp-docker/.github/workflows/build-image.yml@refs/heads/main \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
```

Provenance (SLSA Build Level 3), SBOM, upstream checks and the repository settings are described
in [docs/supply-chain.md](docs/supply-chain.md).

## License

This repository is MIT. The images contain yt-dlp (Unlicense), FFmpeg (GPL-3.0-or-later), Deno
(MIT) and Debian packages under their own licenses; see `/usr/share/licenses/` in the image.
