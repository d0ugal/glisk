#!/usr/bin/env bash
# Regenerate the README screenshots and demo GIF.
#
# Builds the glisk image, serves the demo fixture from it, drives the UI with
# Playwright and turns the recording into a GIF. Everything runs in Docker, so
# the only requirement is a Docker daemon.
#
# usage: scripts/demo/run.sh [outdir]   (default: docs/screenshots)
set -euo pipefail

repo=$(cd "$(dirname "$0")/../.." && pwd)
out=$(mkdir -p "${1:-$repo/docs/screenshots}" && cd "${1:-$repo/docs/screenshots}" && pwd)
work=$(mktemp -d)
name=glisk-demo-$$
port=${DEMO_PORT:-18080}

# Keep in step with the Playwright version in package.json.
PLAYWRIGHT_IMAGE=mcr.microsoft.com/playwright:v1.65.1-noble
FFMPEG_IMAGE=lscr.io/linuxserver/ffmpeg:8.0.1

cleanup() {
	docker rm -f "$name" >/dev/null 2>&1 || true
	rm -rf "$work"
}
trap cleanup EXIT

echo "==> building fixture"
"$repo/scripts/demo/fixture.sh" "$work/fixture"

echo "==> building glisk"
docker build -q -t glisk-demo "$repo" >/dev/null

echo "==> starting glisk"
docker run -d --name "$name" -p "127.0.0.1:$port:8080" \
	-v "$work/fixture:/data:ro" \
	-e ROOTS=/data/workstation,/data/games,/data/datasets \
	-e GLISK_PASSWORD=demo \
	-e CACHE_DIR=/tmp \
	-e THROTTLE_SLEEP=0s \
	glisk-demo >/dev/null
for i in $(seq 1 50); do
	curl -fsS "http://127.0.0.1:$port/health" >/dev/null 2>&1 && break
	[[ $i == 50 ]] && {
		docker logs "$name"
		exit 1
	}
	sleep 0.2
done

echo "==> capturing"
mkdir -p "$work/capture"
docker run --rm --network host --ipc host \
	-v "$repo/scripts/demo:/demo:ro" \
	-v "$work/capture:/out" \
	-e GLISK_URL="http://127.0.0.1:$port" \
	-e GLISK_PASSWORD=demo \
	"$PLAYWRIGHT_IMAGE" \
	bash -euc "cp -r /demo /tmp/demo && cd /tmp/demo && npm ci --no-audit --no-fund --silent \
		&& { node capture.mjs /out; rc=\$?; chown -R $(id -u):$(id -g) /out; exit \$rc; }"

echo "==> encoding gif"
# Two passes: build a palette from the whole clip, then dither with it. 880px
# wide at 12fps with an ordered dither keeps the GIF to a few MB.
docker run --rm --user "$(id -u):$(id -g)" --entrypoint /usr/local/bin/ffmpeg -v "$work/capture:/w" "$FFMPEG_IMAGE" -loglevel error -y \
	-ss "$(cat "$work/capture/demo.start")" -i /w/demo.webm \
	-filter_complex "fps=12,scale=880:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=128:stats_mode=full[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle" \
	/w/demo.gif

cp "$work/capture"/*.png "$work/capture/demo.gif" "$out/"
# DEMO_KEEP_VIDEO=dir keeps the raw recording too (CI uploads it for review).
if [[ -n ${DEMO_KEEP_VIDEO:-} ]]; then
	mkdir -p "$DEMO_KEEP_VIDEO"
	cp "$work/capture/demo.webm" "$work/capture/demo.start" "$DEMO_KEEP_VIDEO/"
fi
ls -la "$out"
