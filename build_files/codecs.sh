#!/usr/bin/bash
# Full video codecs from RPM Fusion instead of Fedora's cut-down ones.
set -euo pipefail
names() { rpm -qa --qf '%{NAME}\n' | sort -u; }
# The base first gets today's versions, so that both sources fit together. Never the kernel.
dnf -y upgrade --refresh --exclude='kernel*'
names > /tmp/before
if rpm -q ffmpeg-free >/dev/null; then
    dnf -y swap ffmpeg-free ffmpeg --allowerasing
else
    dnf -y install --setopt=install_weak_deps=False --allowerasing ffmpeg
fi
dnf -y install --setopt=install_weak_deps=False \
    gstreamer1-plugins-bad-freeworld gstreamer1-plugins-ugly gstreamer1-plugin-libav
# Decoding H.264 and H.265 on the graphics card. Never with --allowerasing: that
# once removed all graphics drivers. Without it the processor does the work.
dnf -y swap mesa-dri-drivers mesa-va-drivers-freeworld || echo "::warning::Fedora's graphics drivers stay, H.264 on the processor"
names > /tmp/after
if comm -23 /tmp/before /tmp/after | grep -vE -- '-free($|-)|^mesa-dri-drivers$|^mesa-va-drivers$'; then
    echo "the codecs removed the packages above" >&2
    exit 1
fi
ffmpeg -hide_banner -encoders > /tmp/encoders 2>/dev/null
grep -q libx264 /tmp/encoders
grep -q libx265 /tmp/encoders
! rpm -q libdvdcss
rm -f /tmp/before /tmp/after /tmp/encoders
