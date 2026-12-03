#!/usr/bin/env bash
# List the screenshots that look different between two capture directories.
#
# Byte equality is too strict: Chrome's anti-aliasing can shift a pixel's value
# by one or two between runs. A PNG counts as changed when its PSNR against the
# old one falls below 75 dB. Rendering noise measures ~89 dB, while a single
# fully changed pixel at 2760x1600 is already ~68 dB. New PNGs count as
# changed; the GIF is never compared (no two recordings are frame-identical),
# it is refreshed whenever any PNG changes.
#
# usage: compare.sh <old dir> <new dir>   prints changed file names, one a line
set -euo pipefail

old=$(cd "${1:?usage: compare.sh <old> <new>}" && pwd)
new=$(cd "${2:?usage: compare.sh <old> <new>}" && pwd)
FFMPEG_IMAGE=lscr.io/linuxserver/ffmpeg:8.0.1
THRESHOLD=75

for f in "$new"/*.png; do
	name=${f##*/}
	if [[ ! -f $old/$name ]]; then
		echo "$name"
		continue
	fi
	cmp -s "$old/$name" "$f" && continue

	psnr=$(docker run --rm --entrypoint /usr/local/bin/ffmpeg \
		-v "$old:/old:ro" -v "$new:/new:ro" "$FFMPEG_IMAGE" \
		-hide_banner -i "/old/$name" -i "/new/$name" -lavfi psnr -f null - 2>&1 |
		sed -n 's/.*average:\([0-9.inf]*\).*/\1/p')
	# A size change makes ffmpeg fail, leaving psnr empty: that is a change.
	if [[ $psnr == inf ]]; then
		continue
	elif [[ -z $psnr ]] || awk -v p="$psnr" -v t="$THRESHOLD" 'BEGIN { exit !(p < t) }'; then
		echo "$name"
	fi
done
