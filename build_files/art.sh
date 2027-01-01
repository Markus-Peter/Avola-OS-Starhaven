#!/usr/bin/bash
# Runs in a throwaway build stage. Everything under /out goes into the image.
set -euo pipefail

dnf -y install --setopt=install_weak_deps=False qt6-qtshadertools qt6-qtdeclarative-devel ImageMagick \
    grub2-tools-extra adwaita-sans-fonts adwaita-mono-fonts

fetch() {   # <repository> <commit> <folder>
    mkdir -p "$3"
    curl -fsSL --retry 3 "https://github.com/Markus-Peter/$1/archive/$2.tar.gz" | tar -xz -C "$3" --strip-components=1
}
fetch Avola-OS-Starhaven-Shell "${SHELL_COMMIT}" /tmp/shell
fetch Avola-Starhaven-Themes "${THEMES_COMMIT}" /tmp/themes

# A typing mistake in the shell stops here, not after an hour in the test.
# (qmllint does not know Quickshell; only its word on the grammar counts.)
/usr/lib64/qt6/bin/qmllint /tmp/shell/shell/*.qml > /tmp/lint 2>&1 || true
if grep -A3 '\[syntax' /tmp/lint; then
    echo "BUILD CHECK FAILED: the shell has syntax errors" >&2
    exit 1
fi

# Newer JavaScript that Qt's engine does not know: it fails only when the line runs.
if grep -nE '\.(flatMap|flat|fromEntries|replaceAll|trimStart|trimEnd|findLast|matchAll|toSorted)\(' /tmp/shell/shell/*.qml; then
    echo "BUILD CHECK FAILED: the shell uses functions Qt does not have" >&2
    exit 1
fi

# Every text in every language, with the same gaps for names and numbers.
if ! python3 /tmp/shell/tools/texts.py; then
    echo "BUILD CHECK FAILED: translations are missing" >&2
    exit 1
fi

# The shell, without its repository files.
mkdir -p /out/usr/share/avola/themes /out/usr/share/sounds /out/usr/share/sddm/themes/avola-supernova
cp -r /tmp/shell/shell /out/usr/share/avola/shell
for shader in accent glow night motion particles; do
    /usr/lib64/qt6/bin/qsb --qt6 -o "/out/usr/share/avola/shell/$shader.frag.qsb" "/out/usr/share/avola/shell/$shader.frag"
done

# Supernova is part of the system. The others can be loaded in the settings: the list with their
# checksums and a small picture of each lie here.
cp -r /tmp/themes/supernova /tmp/themes/index.json /out/usr/share/avola/themes/
mkdir /out/usr/share/avola/themes/previews
for preview in /tmp/themes/*/preview.jpg; do
    name=$(basename "$(dirname "$preview")")
    magick "$preview" -resize 640 -strip -quality 85 "/out/usr/share/avola/themes/previews/$name.jpg"
done
# Programs look for sounds in one common folder; the themes keep a link.
for sounds in /out/usr/share/avola/themes/*/sounds/*/; do
    name=$(basename "$sounds")
    mv "$sounds" "/out/usr/share/sounds/$name"
    ln -s "/usr/share/sounds/$name" "${sounds%/}"
done

# The login screen's picture: Shockwave in Supernova's red.
paper=/tmp/themes/supernova/wallpapers/supernova-shockwave/contents
magick "$paper/accent/dark/3840x2160.jpg" -colorspace sRGB +level-colors 'black,#E5383B' /tmp/accent.png
magick "$paper/images_dark/3840x2160.jpg" /tmp/accent.png -compose plus -composite -quality 88 \
    /out/usr/share/sddm/themes/avola-supernova/background.jpg

# The same picture behind the start and the disk password, small enough for the start files.
boot=/out/usr/share/plymouth/themes/avola-supernova
mkdir -p "$boot"
magick /out/usr/share/sddm/themes/avola-supernova/background.jpg -resize 1920x1080 -strip "PNG24:$boot/background.png"

# And in GRUB's menu.
bash /tmp/boot-menu.sh "$boot/background.png" /tmp/avola-logo.png /out/usr/share/avola/boot-menu/theme
