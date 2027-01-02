# The Avola Starhaven system image: Fedora's atomic base plus plain Hyprland.

# The package set from Avola-Packages, named by fingerprint. The workflow
# reads this line and checks the set's proof of origin before building.
ARG SET_IMAGE=ghcr.io/markus-peter/avola-starhaven@sha256:da42d49fc2959d3cea5c0c89b65ed571e239207aad818a670941a335e98c5786

FROM ${SET_IMAGE} AS set

# The shell and the themes, fetched and prepared in a stage that is thrown away.
FROM quay.io/fedora-ostree-desktops/base-atomic:45 AS art
# The desktop shell from Avola-OS-Starhaven-Shell, at one fixed commit.
ARG SHELL_COMMIT=c5929179f42ac2bba57529d467628725614f1514
# Supernova from Avola-Starhaven-Themes, at one fixed commit.
ARG THEMES_COMMIT=ddcfd8fb1cd749c0091b96c9118ff39224d1894f
COPY build_files/art.sh build_files/boot-menu.sh /tmp/
COPY system_files/usr/share/plymouth/themes/avola-supernova/logo.png /tmp/avola-logo.png
RUN SHELL_COMMIT="${SHELL_COMMIT}" THEMES_COMMIT="${THEMES_COMMIT}" bash /tmp/art.sh

# SLIDE, PTLA-portal and PLUG, built in a stage that is thrown away.
FROM quay.io/fedora-ostree-desktops/base-atomic:45 AS apps
# From Avola-Starhaven-Apps, at one fixed commit.
ARG APPS_COMMIT=3aef3d831f61fd5d0c2d112d65f9a106f6578dbc
COPY build_files/apps.sh /tmp/apps.sh
RUN APPS_COMMIT="${APPS_COMMIT}" bash /tmp/apps.sh

FROM quay.io/fedora-ostree-desktops/base-atomic:45

ARG IMAGE_VERSION=45.local
# 1 for builds that are published: they need the real keys.
ARG REAL_BUILD=0
COPY system_files/ /
COPY --from=art /out/ /
COPY --from=apps /out/ /

# The set, build.sh and the key for the drivers are only visible during this step; they are not kept.
RUN --mount=type=secret,id=MOK_KEY \
    --mount=type=bind,from=set,source=/,target=/run/avola-set \
    --mount=type=bind,source=build_files,target=/run/avola-build \
    IMAGE_VERSION="${IMAGE_VERSION}" REAL_BUILD="${REAL_BUILD}" bash /run/avola-build/build.sh

LABEL org.opencontainers.image.title="Avola Starhaven" \
      org.opencontainers.image.description="Avola Starhaven, a Hyprland desktop on Fedora Atomic" \
      org.opencontainers.image.source="https://github.com/Markus-Peter/Avola-OS-Starhaven" \
      org.opencontainers.image.version="${IMAGE_VERSION}"

RUN bootc container lint
