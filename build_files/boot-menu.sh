#!/usr/bin/bash
# Draws GRUB's menu in Supernova's look: logo and entries on the left, the star on the right, like
# the disk password that follows.   boot-menu.sh <picture> <logo> <folder to write to>
#
# After the choice GRUB lays a text window over the menu. Fedora's signed GRUB can only make it
# black, and never smaller than 80 x 24 letters (640 x 384). So the left half of the picture is
# just as black, and the window opens there: the entries go, logo and star stay.
# Plain JPEG: Fedora's signed GRUB reads nothing else.
set -euo pipefail
src=$1 logo=$2 out=$3
bar='#210c0f' red='#e5343a'
sans=/usr/share/fonts/adwaita-sans-fonts/AdwaitaSans-Regular.ttf
mono=/usr/share/fonts/adwaita-mono-fonts/AdwaitaMono-Regular.ttf
jpeg=(-depth 8 -colorspace sRGB -type TrueColor -interlace none -sampling-factor 1x1 -strip)
work=$(mktemp -d)
mkdir -p "$out"

# 4:3, wider screens cut off the top and bottom. The drawing is 16:9 with the star at 68 %; here it
# goes to 80 %, and the sky above and below is a reflection. Black up to 60 %: on a screen of
# 1024 x 768 the text window reaches that far.
w=1920 h=1440 size=2036
magick "$src" -resize "${size}x" "$work/star.png"
magick "$work/star.png" -virtual-pixel mirror -define distort:viewport="${w}x$h+$((size * 68 / 100 - w * 80 / 100))-$(((h - size * 9 / 16) / 2))" \
    -distort SRT 0 +repage "$work/picture.png"
flat=$((w * 60 / 100)) fade=$((w * 6 / 100))
magick -size "${h}x$flat" xc:black -size "${h}x$fade" gradient:black-white -size "${h}x$((w - flat - fade))" xc:white \
    -append -rotate -90 -resize "${w}x$h!" "$work/mask.png"
magick -size "${w}x$h" xc:black "$work/picture.png" "$work/mask.png" -composite "${jpeg[@]}" -quality 90 "JPEG:$out/back.jpg"
magick "$logo" -resize 540x -background black -alpha remove -alpha off "${jpeg[@]}" -quality 95 "JPEG:$out/logo.jpg"
magick "$logo" -resize 360x -background black -alpha remove -alpha off "${jpeg[@]}" -quality 95 "JPEG:$out/logo-sb.jpg"
magick -size 8x8 xc:black "${jpeg[@]}" -quality 95 "JPEG:$out/terminal_box_c.jpg"
magick -size 18x8 "xc:$bar" -fill "$red" -draw 'rectangle 0,0 3,7' "${jpeg[@]}" -quality 95 "JPEG:$out/sel_w.jpg"
magick -size 8x8 "xc:$bar" "${jpeg[@]}" -quality 95 "JPEG:$out/sel_c.jpg"
magick -background black -fill '#8b8e96' -font "$sans" -pointsize 15 'label:Up/Down to choose  ·  Enter to start' \
    "${jpeg[@]}" -quality 95 "JPEG:$out/hint-sb.jpg"
grub2-mkfont -s 26 -o "$out/avola-26.pf2" "$sans" 2>/dev/null
grub2-mkfont -s 20 -o "$out/avola-20.pf2" "$sans" 2>/dev/null
# For the text window. Only plain letters: tall signs would make its lines too high.
grub2-mkfont -s 13 -r 0x20-0x7e -o "$out/avola-mono-13.pf2" "$mono" 2>/dev/null
high() { identify -format '%h\n' "$out/$1"; }

common() {   # <width of the text window>
    cat <<THEME
desktop-image: "back.jpg"
desktop-image-scale-method: "crop"
desktop-color: "#000000"
title-text: ""
message-color: "#8B8E96"
terminal-left: "0"
terminal-top: "50%-24"
terminal-width: "$1"
terminal-height: "50%+24"
terminal-border: "0"
terminal-box: "terminal_box_*.jpg"
THEME
}
{ common 50%; cat <<THEME; } > "$out/theme.txt"
message-font: "Adwaita Sans Regular 20"
terminal-font: "Adwaita Mono Regular 13"

+ image { file = "logo.jpg" left = 7% top = 50%-$(($(high logo.jpg) + 60)) width = 540 height = $(high logo.jpg) }

+ boot_menu {
  left = 7% top = 50%+0 width = 43% height = 280
  item_font = "Adwaita Sans Regular 26" selected_item_font = "Adwaita Sans Regular 26"
  item_color = "#A9ABB2" selected_item_color = "#FFFFFF"
  selected_item_pixmap_style = "sel_*.jpg"
  item_height = 54 item_spacing = 8 item_padding = 16
  icon_width = 0 icon_height = 0 item_icon_space = 0 scrollbar = false
}

+ label {
  id = "__timeout__" left = 7%+4 top = 100%-90 width = 540 align = "left"
  color = "#8B8E96" font = "Adwaita Sans Regular 20" text = "Starts in %d s  ·  Up/Down to choose  ·  Enter to start"
}
THEME
{ common 640; cat <<THEME; } > "$out/theme-sb.txt"

+ image { file = "logo-sb.jpg" left = 7% top = 50%-$(($(high logo-sb.jpg) + 50)) width = 360 height = $(high logo-sb.jpg) }

+ boot_menu {
  left = 7% top = 50%+0 width = 440 height = 200
  item_color = "#A9ABB2" selected_item_color = "#FFFFFF"
  selected_item_pixmap_style = "sel_*.jpg"
  item_height = 32 item_spacing = 6 item_padding = 12
  icon_width = 0 icon_height = 0 item_icon_space = 0 scrollbar = false
}

+ label { id = "__timeout__" left = 7% top = 100%-92 width = 440 align = "left" color = "#8B8E96" text = "Starts in %d s" }

+ image {
  file = "hint-sb.jpg" left = 7% top = 100%-64
  width = $(identify -format '%w height = %h' "$out/hint-sb.jpg")
}
THEME
rm -rf "$work"
