#!/usr/bin/env bash
# Draws every app icon (web, Android, iOS) from tool/icon.svg. Needs ImageMagick 7 with librsvg.
#   cd app && tool/make_icons.sh
set -euo pipefail
cd "$(dirname "$0")/.."
background='#111418' # also in android/app/src/main/res/values/colors.xml
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

magick -background none -density 192 tool/icon.svg -resize 2048x2048 "$tmp/mark.png"
# Full square (iOS, which rounds it and refuses transparency, and the web's maskable icons).
magick -size 2048x2048 "xc:$background" "$tmp/mark.png" -composite -alpha off "$tmp/square.png"
# Rounded square for places that show the file as it is.
rounded() { # <mark scale %> <output>
  magick -size 2048x2048 xc:none -fill "$background" -draw 'roundrectangle 0,0 2047,2047 460,460' \
    \( "$tmp/mark.png" -resize "$1%" \) -gravity center -composite "$2"
}
rounded 100 "$tmp/rounded.png"
rounded 118 "$tmp/favicon.png" # larger mark: it is read at 16 px
# Android's adaptive layer: 108 dp, of which launchers show the middle 72 dp.
magick -size 2048x2048 xc:none \( "$tmp/mark.png" -resize 66.667% \) -gravity center -composite "$tmp/layer.png"

resize() { magick "$1" -filter Lanczos -resize "$2x$2" -strip "$3"; }

resize "$tmp/favicon.png" 32 web/favicon.png
for size in 192 512; do
  resize "$tmp/rounded.png" "$size" "web/icons/Icon-$size.png"
  resize "$tmp/square.png" "$size" "web/icons/Icon-maskable-$size.png"
done

res=android/app/src/main/res
while read -r density icon layer; do
  resize "$tmp/rounded.png" "$icon" "$res/mipmap-$density/ic_launcher.png"
  resize "$tmp/layer.png" "$layer" "$res/mipmap-$density/ic_launcher_foreground.png"
done <<'SIZES'
mdpi 48 108
hdpi 72 162
xhdpi 96 216
xxhdpi 144 324
xxxhdpi 192 432
SIZES

for file in ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-*.png; do
  name="$(basename "$file" .png)" # Icon-App-83.5x83.5@2x
  points="${name#Icon-App-}"
  size="$(awk -v p="${points%%x*}" -v s="${name##*@}" 'BEGIN { sub("x", "", s); print p * s }')"
  resize "$tmp/square.png" "$size" "$file"
done
