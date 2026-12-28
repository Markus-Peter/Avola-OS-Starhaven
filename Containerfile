# The Avola Starhaven system image: Fedora's atomic base plus plain Hyprland.

# The package set from Avola-Packages, named by fingerprint. The workflow
# reads this line and checks the set's proof of origin before building.
ARG SET_IMAGE=ghcr.io/markus-peter/avola-starhaven@sha256:5b310ef1a96e62a543d86f3e22e63ef855ad9299d0dafd3e17a010ee3489bb0c

FROM ${SET_IMAGE} AS set

FROM quay.io/fedora-ostree-desktops/base-atomic:45

ARG IMAGE_VERSION=45.local

COPY system_files/ /

# The set and build.sh are only visible during this step; they are not kept.
RUN --mount=type=bind,from=set,source=/,target=/run/avola-set \
    --mount=type=bind,source=build_files,target=/run/avola-build \
    IMAGE_VERSION="${IMAGE_VERSION}" bash /run/avola-build/build.sh

LABEL org.opencontainers.image.title="Avola Starhaven" \
      org.opencontainers.image.description="Avola Starhaven, a Hyprland desktop on Fedora Atomic" \
      org.opencontainers.image.source="https://github.com/Markus-Peter/Avola-OS-Starhaven" \
      org.opencontainers.image.version="${IMAGE_VERSION}"

RUN bootc container lint
