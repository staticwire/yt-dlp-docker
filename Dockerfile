# syntax=docker/dockerfile:1
# check=skip=InvalidDefaultArgInFrom

# Two images from one file:
#   --target bin      FROM scratch with only the official yt-dlp binary at /yt-dlp
#   --target runtime  yt-dlp with FFmpeg, ffprobe and Deno on Debian slim, ready to run
#
# Every input is pinned in versions.env, which the workflows pass as build arguments:
#   docker buildx build --target runtime $(sed -n 's/^\([A-Z0-9_]*\)=\(.*\)$/--build-arg \1=\2/p' versions.env) .
#
# Only the fetch and verify stages run commands, and they run on the build platform, so a
# multi-arch build needs no emulation.

ARG YT_DLP_VERSION=
ARG FFMPEG_RELEASE=
ARG FFMPEG_VERSION=
ARG FFMPEG_SHA256_AMD64=
ARG FFMPEG_SHA256_ARM64=
ARG DENO_VERSION=
ARG DENO_DIGEST=

# Fingerprint of the yt-dlp release signing key (public.key of the yt-dlp repository), which
# signs SHA2-256SUMS of every release. The key itself is yt-dlp-signing-key.asc; the build fails
# when the sums are signed by any other key.
ARG YT_DLP_SIGNER=AC0CBBE6848D6A873464AF4E57CF65933B5A7581

# curlimages/curl provides curl and BusyBox without a package manager
FROM --platform=$BUILDPLATFORM curlimages/curl:8.23.0@sha256:3fb7e13e5d179a845c97d78204f3f1064d1907037f26a3ebf91710571151fd93 AS fetch
ARG TARGETARCH
ARG YT_DLP_VERSION
WORKDIR /tmp/dl
RUN set -eu; \
    : "${TARGETARCH:?}" "${YT_DLP_VERSION:?}"; \
    case "${TARGETARCH}" in \
        amd64) asset=yt-dlp_linux ;; \
        arm64) asset=yt-dlp_linux_aarch64 ;; \
        *) echo "unsupported architecture: ${TARGETARCH}" >&2; exit 1 ;; \
    esac; \
    base="https://github.com/yt-dlp/yt-dlp/releases/download/${YT_DLP_VERSION}"; \
    curl -fsSL --proto '=https' --tlsv1.2 -o "${asset}" "${base}/${asset}"; \
    curl -fsSL --proto '=https' --tlsv1.2 -o SHA2-256SUMS "${base}/SHA2-256SUMS"; \
    curl -fsSL --proto '=https' --tlsv1.2 -o SHA2-256SUMS.sig "${base}/SHA2-256SUMS.sig"; \
    printf '%s\n' "${asset}" > asset

# Debian ships sqv, the OpenPGP signature verifier of Sequoia that apt uses, so the signature is
# checked without installing anything.
FROM --platform=$BUILDPLATFORM debian:13.8-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0 AS verify
ARG YT_DLP_SIGNER
WORKDIR /tmp/dl
COPY yt-dlp-signing-key.asc /tmp/key.asc
COPY --from=fetch /tmp/dl/ ./
# 1. SHA2-256SUMS must carry a valid signature of the pinned key; sqv prints the fingerprint of
#    the certificate that made it.
# 2. The asset must have exactly one line in the signed sums and match it.
RUN set -eu; \
    signer="$(sqv --keyring /tmp/key.asc --signature-file SHA2-256SUMS.sig SHA2-256SUMS)"; \
    if [ "${signer}" != "${YT_DLP_SIGNER:?}" ]; then \
        echo "SHA2-256SUMS is signed by '${signer}', expected ${YT_DLP_SIGNER}" >&2; exit 1; \
    fi; \
    asset="$(cat asset)"; \
    grep -E "^[0-9a-f]{64}  ${asset}\$" SHA2-256SUMS > expected; \
    [ "$(wc -l < expected)" -eq 1 ]; \
    sha256sum -c --strict expected; \
    install -m 0755 "${asset}" /yt-dlp; \
    install -d -m 1777 /out/downloads

# FFmpeg-Builds publishes no signature, so the archive must match the SHA-256 that versions.env
# pins (copied from the checksums.sha256 of the release when update.yml proposed it)
FROM --platform=$BUILDPLATFORM curlimages/curl:8.23.0@sha256:3fb7e13e5d179a845c97d78204f3f1064d1907037f26a3ebf91710571151fd93 AS ffmpeg-fetch
ARG TARGETARCH
ARG FFMPEG_RELEASE
ARG FFMPEG_VERSION
ARG FFMPEG_SHA256_AMD64
ARG FFMPEG_SHA256_ARM64
WORKDIR /tmp/dl
RUN set -eu; \
    : "${TARGETARCH:?}" "${FFMPEG_RELEASE:?}" "${FFMPEG_VERSION:?}"; \
    case "${TARGETARCH}" in \
        amd64) target=linux64; sum="${FFMPEG_SHA256_AMD64:?}" ;; \
        arm64) target=linuxarm64; sum="${FFMPEG_SHA256_ARM64:?}" ;; \
        *) echo "unsupported architecture: ${TARGETARCH}" >&2; exit 1 ;; \
    esac; \
    name="ffmpeg-${FFMPEG_VERSION}-${target}-gpl"; \
    curl -fsSL --proto '=https' --tlsv1.2 -o ffmpeg.tar.xz \
        "https://github.com/yt-dlp/FFmpeg-Builds/releases/download/${FFMPEG_RELEASE}/${name}.tar.xz"; \
    echo "${sum}  ffmpeg.tar.xz" | sha256sum -c; \
    printf '%s\n' "${name}" > name; \
    commit="${FFMPEG_VERSION##*-g}"; \
    { \
        echo "FFmpeg ${FFMPEG_VERSION}, ${name}.tar.xz of yt-dlp/FFmpeg-Builds ${FFMPEG_RELEASE}"; \
        echo "SHA-256 of the archive: ${sum}"; \
        echo; \
        echo "Corresponding source:"; \
        echo "- FFmpeg at commit ${commit}: https://github.com/FFmpeg/FFmpeg/commit/${commit}"; \
        echo "- Build scripts with the pinned commit of every bundled library:"; \
        echo "  https://github.com/yt-dlp/FFmpeg-Builds/tree/${FFMPEG_RELEASE}"; \
        echo "- Binaries and build log: https://github.com/yt-dlp/FFmpeg-Builds/releases/tag/${FFMPEG_RELEASE}"; \
    } > SOURCE

# The archive needs an xz decoder with a large dictionary, which BusyBox and Debian slim lack;
# the tarfile module of Python extracts the three files with its "data" filter, which refuses
# links, devices and paths outside the target directory. Python never reaches the final image.
FROM --platform=$BUILDPLATFORM python:3.15-slim-trixie@sha256:08a4c22c92b79ec821a7ad49768480039ee5b7accac3955228e75366e30abc8e AS ffmpeg
WORKDIR /tmp/dl
COPY --from=ffmpeg-fetch /tmp/dl/ ./
RUN python3 -I -c 'import sys, tarfile; \
name = open("name").read().strip(); \
wanted = {name + "/bin/ffmpeg", name + "/bin/ffprobe", name + "/LICENSE.txt"}; \
tar = tarfile.open("ffmpeg.tar.xz"); \
found = [m for m in tar.getmembers() if m.name in wanted and m.isfile()]; \
len(found) == len(wanted) or sys.exit("missing in the archive: %s" % sorted(wanted - {m.name for m in found})); \
tar.extractall("x", members=found, filter="data")'; \
    name="$(cat name)"; \
    install -D -m 0755 "x/${name}/bin/ffmpeg" /out/bin/ffmpeg; \
    install -D -m 0755 "x/${name}/bin/ffprobe" /out/bin/ffprobe; \
    install -D -m 0644 "x/${name}/LICENSE.txt" /out/licenses/LICENSE.txt; \
    install -D -m 0644 SOURCE /out/licenses/SOURCE

FROM denoland/deno:bin-${DENO_VERSION}@${DENO_DIGEST} AS deno

FROM scratch AS bin
ARG YT_DLP_VERSION
LABEL org.opencontainers.image.title="yt-dlp-docker" \
      org.opencontainers.image.description="Official yt-dlp standalone binary, verified against the signed upstream SHA2-256SUMS" \
      org.opencontainers.image.source="https://github.com/staticwire/yt-dlp-docker" \
      org.opencontainers.image.url="https://github.com/staticwire/yt-dlp-docker" \
      org.opencontainers.image.documentation="https://github.com/staticwire/yt-dlp-docker#readme" \
      org.opencontainers.image.version="${YT_DLP_VERSION}" \
      org.opencontainers.image.licenses="Unlicense"
COPY --from=verify /yt-dlp /yt-dlp

# Runs as an unprivileged user with no entry in /etc/passwd: nothing in the image needs one.
# yt-dlp_linux unpacks itself into /tmp, so a read-only container needs --tmpfs /tmp:exec.
FROM debian:13.8-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0 AS runtime
ARG YT_DLP_VERSION
LABEL org.opencontainers.image.title="yt-dlp-docker" \
      org.opencontainers.image.description="Official yt-dlp with FFmpeg and Deno, every part verified against its upstream" \
      org.opencontainers.image.source="https://github.com/staticwire/yt-dlp-docker" \
      org.opencontainers.image.url="https://github.com/staticwire/yt-dlp-docker" \
      org.opencontainers.image.documentation="https://github.com/staticwire/yt-dlp-docker#readme" \
      org.opencontainers.image.version="${YT_DLP_VERSION}" \
      org.opencontainers.image.licenses="Unlicense AND GPL-3.0-or-later AND MIT"
COPY --from=deno /deno /usr/local/bin/deno
COPY --from=ffmpeg /out/bin/ /usr/local/bin/
COPY --from=ffmpeg /out/licenses/ /usr/share/licenses/ffmpeg/
# The license of Deno, copied from LICENSE.md of the Deno repository; its image ships none
COPY licenses/deno-LICENSE.md /usr/share/licenses/deno/LICENSE.md
COPY --from=verify /yt-dlp /usr/local/bin/yt-dlp
# Writable for any user, like /tmp, so the image also works without a volume and with --user
COPY --from=verify /out/ /
ENV HOME=/tmp \
    XDG_CACHE_HOME=/tmp/.cache
WORKDIR /downloads
USER 10001:10001
ENTRYPOINT ["yt-dlp"]
