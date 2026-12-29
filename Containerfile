# The Avola Starhaven system image: Fedora's atomic base plus plain Hyprland.

# The package set from Avola-Packages, named by fingerprint. The workflow
# reads this line and checks the set's proof of origin before building.
ARG SET_IMAGE=ghcr.io/markus-peter/avola-starhaven@sha256:eeb09d857722dbc257e0a220040a44d90704372511c2f5de032546677c2e02ca

FROM ${SET_IMAGE} AS set

FROM quay.io/fedora-ostree-desktops/base-atomic:45

ARG IMAGE_VERSION=45.local
# The desktop shell from Avola-OS-Starhaven-Shell, at one fixed commit.
ARG SHELL_COMMIT=705a347fac1cc29c99340bf5e942c66eab2fdba8

COPY system_files/ /

# The set and build.sh are only visible during this step; they are not kept.
RUN --mount=type=bind,from=set,source=/,target=/run/avola-set \
    --mount=type=bind,source=build_files,target=/run/avola-build \
    IMAGE_VERSION="${IMAGE_VERSION}" SHELL_COMMIT="${SHELL_COMMIT}" bash /run/avola-build/build.sh

LABEL org.opencontainers.image.title="Avola Starhaven" \
      org.opencontainers.image.description="Avola Starhaven, a Hyprland desktop on Fedora Atomic" \
      org.opencontainers.image.source="https://github.com/Markus-Peter/Avola-OS-Starhaven" \
      org.opencontainers.image.version="${IMAGE_VERSION}"

RUN bootc container lint
