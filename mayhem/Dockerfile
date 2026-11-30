# syntax=docker/dockerfile:1.7
# Commit image for clice (C++23, Bazel 9, hermetic xclang/libclang 23 toolchain).
FROM ghcr.io/savantenvs/base:20261023

ARG COMMIT
ARG REPO_URL
ARG SOURCE_DATE_EPOCH
ARG SANITIZER_FLAGS
ARG MAYHEM_JOBS=

# Bazel itself, pinned by version + sha256, at a $HOME-independent path. The build's repository
# cache and output root live beside it (mayhem-owned) so build.sh re-runs offline (SPEC §6.5).
USER root
ARG BAZEL_VERSION=9.3.2
ARG BAZEL_SHA256=2e14c55c298752d71e8a0bbd762665ffce5966c9ad00ec5d1a8b82a58e7bfa06
RUN mkdir -p /opt/toolchains/bazel/bin \
 && curl -fsSL -o /opt/toolchains/bazel/bin/bazel \
      https://github.com/bazelbuild/bazel/releases/download/${BAZEL_VERSION}/bazel-${BAZEL_VERSION}-linux-x86_64 \
 && echo "${BAZEL_SHA256}  /opt/toolchains/bazel/bin/bazel" | sha256sum -c - \
 && chmod 755 /opt/toolchains/bazel/bin/bazel \
 && mkdir -p /opt/toolchains/bazel/cache /var/tmp/xclang-thinlto \
 && chown -R 2000:2000 /opt/toolchains/bazel/cache /var/tmp/xclang-thinlto
ENV BAZEL=/opt/toolchains/bazel/bin/bazel

USER mayhem
WORKDIR /mayhem
COPY --chown=2000:2000 . /mayhem

RUN if [ -x /opt/mayhem/ccache/prefill ]; then /opt/mayhem/ccache/prefill bash mayhem/build.sh; \
    else bash mayhem/build.sh; fi

RUN if [ -f mayhem/test.sh ]; then bash mayhem/test.sh; else echo "no mayhem/test.sh"; fi

LABEL org.opencontainers.image.source="${REPO_URL}" \
      org.opencontainers.image.revision="${COMMIT}" \
      rlenv.tier="commit" \
      rlenv.source_date_epoch="${SOURCE_DATE_EPOCH}" \
      rlenv.user="mayhem"

USER mayhem
WORKDIR /mayhem
