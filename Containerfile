# The Avola Starhaven system image: Fedora's atomic base plus plain Hyprland.

# The package set from Avola-Packages, named by fingerprint. The workflow
# reads this line and checks the set's proof of origin before building.
ARG SET_IMAGE=ghcr.io/markus-peter/avola-starhaven@sha256:eeb09d857722dbc257e0a220040a44d90704372511c2f5de032546677c2e02ca

FROM ${SET_IMAGE} AS set

# The shell and the themes, fetched and prepared in a stage that is thrown away.
FROM quay.io/fedora-ostree-desktops/base-atomic:45 AS art
# The desktop shell from Avola-OS-Starhaven-Shell, at one fixed commit.
ARG SHELL_COMMIT=76623fca749f9b4a53e76871bc9f18e851ccbad1
# Supernova from Avola-Starhaven-Themes, at one fixed commit.
ARG THEMES_COMMIT=f5670b03f086f485e727c90cda32d6dc7b91ac61
COPY build_files/art.sh /tmp/art.sh
RUN SHELL_COMMIT="${SHELL_COMMIT}" THEMES_COMMIT="${THEMES_COMMIT}" bash /tmp/art.sh

# SLIDE, PTLA-portal and PLUG, built in a stage that is thrown away.
FROM quay.io/fedora-ostree-desktops/base-atomic:45 AS apps
# From Avola-Starhaven-Apps, at one fixed commit.
ARG APPS_COMMIT=2042159b2a288caff40a2fc8631d7309f6c32f1a
COPY build_files/apps.sh /tmp/apps.sh
RUN APPS_COMMIT="${APPS_COMMIT}" bash /tmp/apps.sh

FROM quay.io/fedora-ostree-desktops/base-atomic:45

ARG IMAGE_VERSION=45.local
COPY system_files/ /
COPY --from=art /out/ /
COPY --from=apps /out/ /

# The set and build.sh are only visible during this step; they are not kept.
RUN --mount=type=bind,from=set,source=/,target=/run/avola-set \
    --mount=type=bind,source=build_files,target=/run/avola-build \
    IMAGE_VERSION="${IMAGE_VERSION}" bash /run/avola-build/build.sh

LABEL org.opencontainers.image.title="Avola Starhaven" \
      org.opencontainers.image.description="Avola Starhaven, a Hyprland desktop on Fedora Atomic" \
      org.opencontainers.image.source="https://github.com/Markus-Peter/Avola-OS-Starhaven" \
      org.opencontainers.image.version="${IMAGE_VERSION}"

RUN bootc container lint
