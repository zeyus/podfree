#!/usr/bin/env bash
# Makes the app's generated images from src-res/ (needs rsvg-convert and
# ImageMagick), then runs flutter_launcher_icons.
#   src-res/generated/icon-*.png      launcher icon sources (pubspec: flutter_launcher_icons)
#   android/.../drawable-xxxhdpi/pf_* media-button icons (notification, lock screen, car)
#   web/favicon.*, web/icons/*        browser tab, home screen, installed web app
#   assets/icon/app.png               the About page
set -euo pipefail
cd "$(dirname "$0")/.."
SRC=../src-res
OUT=$SRC/generated
mkdir -p "$OUT"

# --- launcher -------------------------------------------------------------
# Full icon (iOS, macOS, Windows, web, legacy Android): the logo on black.
cp "$SRC/App-logo.png" "$OUT/icon.png"
# Adaptive foreground: the figure at 48 % of the canvas height, centred, so
# its wing tips stay inside a circular mask (visible radius 1/3 of 108 dp).
rsvg-convert -h 520 "$SRC/App-logo.svg" -o "$OUT/figure.png"
magick -size 1080x1080 xc:none "$OUT/figure.png" -gravity center -composite \
  "$OUT/icon-foreground.png"
# Monochrome (Android 13 themed icons): the figure's solid parts, with the white
# outlines and the grey headband as gaps. The system tints it.
magick "$OUT/icon-foreground.png" -alpha extract "$OUT/a.png"
magick "$OUT/icon-foreground.png" -alpha off -fx \
  '(r>0.8 && g>0.8 && b>0.8) || (abs(r-0.196)<0.05 && abs(g-0.196)<0.05 && abs(b-0.196)<0.05) ? 0 : 1' \
  "$OUT/k.png"
magick "$OUT/a.png" "$OUT/k.png" -compose multiply -composite \
  -background white -alpha shape "$OUT/icon-monochrome.png"
rm "$OUT/a.png" "$OUT/k.png"
rm "$OUT/figure.png"

# --- media buttons ----------------------------------------------------------
# White on transparent, 96 px (24 dp at xxxhdpi; Android scales down).
RES=android/app/src/main/res/drawable-xxxhdpi
mkdir -p "$RES"
FONT=$(fc-match -f '%{file}' 'Roboto:bold')
arrow() { # the "replay" arc with its arrowhead at 12 o'clock, pointing left
  magick -size 96x96 xc:none -fill none -stroke white -strokewidth 8 \
    -draw 'arc 14,18 82,86 -80,210' \
    -stroke none -fill white -draw 'polygon 30,18 50,4 50,32' "$1"
}
TMP=$(mktemp -d); trap "rm -rf $TMP" EXIT
arrow "$TMP/arc.png"
for s in 5 10 15 20 30 45 60 90 120; do
  size=$([ ${#s} -ge 3 ] && echo 24 || echo 32)
  for dir in back forward; do
    flip=$([ $dir = forward ] && echo -flop || echo)
    magick "$TMP/arc.png" $flip -font "$FONT" -pointsize $size -fill white \
      -gravity center -annotate +0+6 "$s" "$RES/pf_${dir}_$s.png"
  done
done
# Next chapter: "skip next" over a chapter rule.
magick -size 96x96 xc:none -fill white \
  -draw 'polygon 22,14 22,58 56,36' -draw 'rectangle 60,14 68,58' \
  -draw 'roundrectangle 18,70 78,78 3,3' "$RES/pf_next_chapter.png"

dart run flutter_launcher_icons

# --- web and the About page -------------------------------------------------
# After flutter_launcher_icons, which makes icons/Icon-{192,512}.png, but uses the
# same full-bleed picture for the maskable ones and a 16 px favicon.
png() { magick "$1" "${@:3}" -strip -define png:exclude-chunks=date,time "$2"; }
# Maskable: a launcher may cut off everything outside a circle of 80 % of the width.
for s in 192 512; do
  png "$OUT/icon-foreground.png" web/icons/Icon-maskable-$s.png \
    -background black -alpha remove -gravity center -crop 82%x82%+0+0 +repage -resize ${s}x$s
done
# iOS home screen: the system rounds it.
png "$OUT/icon.png" web/icons/apple-touch-icon.png -resize 180x180
# Browser tab: the figure alone, on nothing, with bolder outlines than the logo's.
sed -e 's/viewBox="0 0 1397.315 1537.46"/viewBox="-90 -20 1577 1577"/' \
  -e 's/stroke-width:6/stroke-width:14/g' "$SRC/App-logo.svg" > web/favicon.svg
rsvg-convert -w 48 -h 48 web/favicon.svg -o "$TMP/favicon.png"
png "$TMP/favicon.png" web/favicon.png
# In the app: drawn at up to 64 dp.
mkdir -p assets/icon
png "$OUT/icon.png" assets/icon/app.png -resize 256x256 -colors 64
