# syntax=docker/dockerfile:1
# Moon River for Linux (x86-64). First, in this folder, `bin/assets DATABASE` and `bin/build-offline`: what they
# make in public/ and head.html comes from showcase, which isn't here to build from.
#   docker build --platform linux/amd64 --build-arg BUILD=$(git describe --always --dirty) -t moon-river .     (or podman)
#   test/image.sh moon-river                                (tries it, with events that are made up)

FROM ruby:4.0-slim-trixie AS build
# As in .github/workflows/ci.yml.
ARG MOONBIT=1.0.0-rc3+59b6157b9
RUN apt-get update -qq && apt-get install --no-install-recommends -yq build-essential curl git ca-certificates
WORKDIR /src
RUN mkdir -p .toolchain/home && \
    curl -fsSL https://cli.moonbitlang.com/install/unix.sh | HOME=/src/.toolchain/home bash -s -- "$MOONBIT"
COPY .moon-version moon.mod ./
COPY bin/moon bin/
RUN bin/moon update
COPY . .
# The commit, for the log: git isn't here to ask.
ARG BUILD=unknown
RUN BUILD="$BUILD" bin/build && strip bin/moon-river

FROM debian:trixie-slim AS typst
ARG TYPST_VERSION=0.15.1
ARG TYPST_SHA256=a6d077d0a95eed5a2eba715b2dae06be954f624ccbf85758a03f389ded33118c
RUN apt-get update -qq && apt-get install --no-install-recommends -yq curl xz-utils ca-certificates && \
    curl -fsSLo /tmp/typst.tar.xz "https://github.com/typst/typst/releases/download/v$TYPST_VERSION/typst-x86_64-unknown-linux-musl.tar.xz" && \
    echo "$TYPST_SHA256  /tmp/typst.tar.xz" | sha256sum -c && \
    tar -xJf /tmp/typst.tar.xz --strip-components=1 -C /usr/local/bin typst-x86_64-unknown-linux-musl/typst

FROM debian:trixie-slim
# htpasswd for signing in, and what fetching events from the cloud needs.
RUN apt-get update -qq && apt-get install --no-install-recommends -yq apache2-utils ca-certificates libssl3t64 && \
    rm -rf /var/lib/apt/lists/* && useradd --create-home moon
COPY --from=typst /usr/local/bin/typst /usr/local/bin/
WORKDIR /app
COPY --from=build /src/bin/moon-river /src/bin/as-moon bin/
COPY head.html ./
COPY typst typst
COPY public public
# It starts as root only to be given its disk.
ENTRYPOINT ["bin/as-moon"]
ENV LISTEN=0.0.0.0 PORT=3000
EXPOSE 3000
CMD ["bin/moon-river"]
