#!/usr/bin/bash
# Builds SLIDE, PTLA-portal and PLUG in a stage that is thrown away; /out is copied.
set -euxo pipefail
# /root is a dangling link here; cargo needs a home.
export HOME=/tmp/home CARGO_HOME=/tmp/home/cargo
mkdir -p "$CARGO_HOME"
dnf -y install --setopt=install_weak_deps=False git cmake gcc-c++ qt6-qtbase-devel qt6-qtdeclarative-devel \
    cargo sqlite-devel dbus-devel pkgconf-pkg-config
src=/tmp/apps
git init -q "$src"
git -C "$src" fetch -q --depth 1 https://github.com/Markus-Peter/Avola-Starhaven-Apps "$APPS_COMMIT"
git -C "$src" checkout -q FETCH_HEAD
[[ $(git -C "$src" rev-parse HEAD) == "$APPS_COMMIT" ]]

build() {
    cmake -S "$src/$1" -B "/tmp/build-$1" -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr
    cmake --build "/tmp/build-$1" -j"$(nproc)"
    DESTDIR=/out cmake --install "/tmp/build-$1"
}
build bootc-image-switcher
build ptla
(cd "$src/app-plug/engine" && cargo test --locked)
build app-plug
for file in bin/bootc-image-switcher libexec/bootc-image-switcher/helper bin/ptla libexec/ptla/backend \
    share/ptla/catalogue/pages.json bin/app-plug libexec/app-plug/plugd libexec/app-plug/window; do
    [[ -e /out/usr/$file ]]
done
