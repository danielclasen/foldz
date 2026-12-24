# The foldz image: the binary with file capabilities for its RT thread,
# libmxl from the samplez builder it is built and tested with, and the
# licences of everything shipped.
FROM ghcr.io/danielclasen/samplez-builder:latest@sha256:6d963359a0c1d09bf5deafca2653b9704e005ba44fa91f0486e512d0b8be4fa7 AS build

SHELL ["/bin/bash", "-euo", "pipefail", "-c"]

# renovate: datasource=crate depName=cargo-about
ARG CARGO_ABOUT_VERSION=0.9.3
# Caps cargo's parallel jobs when set.
ARG CARGO_BUILD_JOBS

RUN apt-get update \
 && apt-get install -y --no-install-recommends libcap2-bin \
 && rm -rf /var/lib/apt/lists/*

RUN --mount=type=cache,target=/usr/local/cargo/registry \
    cargo install --locked --root /opt/cargo-about --features cli \
      ${CARGO_BUILD_JOBS:+--jobs "$CARGO_BUILD_JOBS"} \
      "cargo-about@${CARGO_ABOUT_VERSION}" \
 && /opt/cargo-about/bin/cargo-about --version

WORKDIR /src
COPY . .
# cap_sys_nice and cap_ipc_lock are permitted, not effective: exec never
# fails without them, and samplez raises what the container grants
# (`capabilities.add`) into its effective set at start.
RUN --mount=type=cache,target=/usr/local/cargo/registry \
    --mount=type=cache,target=/usr/local/cargo/git \
    --mount=type=cache,target=/src/target \
    cargo build --release --locked --bin foldz \
      ${CARGO_BUILD_JOBS:+--jobs "$CARGO_BUILD_JOBS"} \
 && install -Dm0755 target/release/foldz /out/usr/local/bin/foldz \
 && setcap cap_sys_nice,cap_ipc_lock=p /out/usr/local/bin/foldz \
 && getcap /out/usr/local/bin/foldz \
 && install -Dm0644 LICENSE /out/usr/share/licenses/foldz/LICENSE \
 && /opt/cargo-about/bin/cargo-about generate --locked --fail \
      -o /out/usr/share/licenses/foldz/THIRD-PARTY.txt about.hbs

# The binary and the licences of the crates in it, attached to a release.
FROM scratch AS dist
COPY --from=build /out/usr/local/bin/foldz /out/usr/share/licenses/foldz/THIRD-PARTY.txt /

FROM debian:trixie-20261218@sha256:db311a288aef4e4e0a3c2c1de9a948150774c7a16ac449fc117c899faff8902c

SHELL ["/bin/bash", "-euo", "pipefail", "-c"]

# libmxl is a C++ library; the base image ships libstdc++6 for apt.
COPY --from=build /opt/mxl/lib/libmxl.so.1.1 /opt/mxl/lib/libmxl.so.1.1
RUN ln -s libmxl.so.1.1 /opt/mxl/lib/libmxl.so.1 \
 && ln -s libmxl.so.1 /opt/mxl/lib/libmxl.so
COPY --from=build /opt/mxl/share/licenses /opt/mxl/share/licenses
COPY --from=build /out/ /

# 65532 owns nothing in the image; a deployment runs it as the uid that
# owns the MXL domain.
USER 65532:65532
ENTRYPOINT ["/usr/local/bin/foldz"]
CMD ["--config", "/etc/foldz/config.json"]
