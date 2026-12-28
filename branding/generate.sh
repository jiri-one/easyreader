#!/bin/sh
set -eu
cd "$(dirname "$0")"
res=../app/android/app/src/main/res
linux=../app/linux/icons/hicolor
id=one.jiri.easyreader

# The launcher may mask the 108 dp foreground to a 66 dp circle.
foreground() {
    sed -e '/id="background"/d' \
        -e 's/id="book"/id="book" transform="translate(24.3 24.3) scale(0.55)"/' icon.svg
}

for density in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do
    folder="$res/mipmap-${density%%:*}"
    size=${density##*:}
    mkdir -p "$folder"
    rsvg-convert -w "$size" -o "$folder/ic_launcher.png" icon.svg
    foreground | rsvg-convert -w "$((size * 9 / 4))" -o "$folder/ic_launcher_foreground.png"
done

mkdir -p "$linux/256x256/apps"
rsvg-convert -w 256 -o "$linux/256x256/apps/$id.png" icon.svg
