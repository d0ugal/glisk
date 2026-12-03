#!/usr/bin/env bash
# Build the demo volumes the README screenshots and GIF are captured from.
#
# Three invented volumes, each with a different shape, so the captures show
# how glisk handles different kinds of data:
#
#   workstation  deep trees of many small files: repos, node_modules, caches
#   games        a flat library of a few very large files
#   datasets     hundreds of evenly sized shards, checkpoints and daily logs,
#                enough to fold into glisk's "N more items" buckets
#
# Every file is sparse (truncate), so terabytes cost no disk space and the
# tree builds in seconds. glisk sizes files by their apparent size (like
# `du --apparent-size`), so they still map out at full size. Sizes come from a
# seeded generator, so each run builds the same tree and the captures only
# change when the UI does.
#
# usage: fixture.sh <dir>   (creates <dir>/workstation, games and datasets)
set -euo pipefail

out=${1:?usage: fixture.sh <dir>}
rm -rf "$out"
mkdir -p "$out"

KB=1024
MB=$((1024 * KB))
GB=$((1024 * MB))

# Deterministic pseudo-random numbers: a small LCG, seeded once.
seed=7
rand() { # rand <min> <max>: sets $R to an integer in [min, max]
	seed=$(((seed * 1103515245 + 12345) % 2147483648))
	R=$(($1 + (seed >> 8) % ($2 - $1 + 1)))
}

# file <path> <bytes>
# Each file gets a few extra bytes so no two siblings tie on size: glisk orders
# ties by directory read order, which would shuffle the layout between runs.
n=0
file() {
	n=$((n + 1))
	mkdir -p "${1%/*}"
	truncate -s "$(($2 + n))" "$1"
}

# --- workstation: deep and fragmented -----------------------------------------
w=$out/workstation

# A JS monorepo: apps and packages, each with its own node_modules full of
# small files, plus build output and a large git pack.
for app in web admin docs; do
	for pkg in react react-dom typescript esbuild webpack lodash date-fns \
		eslint prettier vite rollup babel-core postcss tailwindcss jest \
		playwright-core sharp next @swc-core three; do
		rand 3 14
		files=$R
		for ((i = 1; i <= files; i++)); do
			rand 4 9000
			file "$w/Code/monorepo/apps/$app/node_modules/$pkg/dist/chunk-$i.js" $((R * KB))
		done
	done
	rand 40 180
	file "$w/Code/monorepo/apps/$app/.next/cache/webpack.pack" $((R * MB))
done
for pkg in ui icons utils config api-client; do
	for i in 1 2 3 4 5 6; do
		rand 2 300
		file "$w/Code/monorepo/packages/$pkg/src/module-$i.ts" $((R * KB))
	done
done
file "$w/Code/monorepo/.git/objects/pack/pack-a41f.pack" $((2 * GB + 300 * MB))

# A mobile app with platform build output.
file "$w/Code/mobile-app/ios/Pods/Pods.xcodeproj" $((4 * MB))
for pod in Firebase GoogleMaps Realm Lottie Sentry Alamofire; do
	rand 80 600
	file "$w/Code/mobile-app/ios/Pods/$pod/$pod.framework" $((R * MB))
done
for v in debug release; do
	rand 400 900
	file "$w/Code/mobile-app/android/app/build/outputs/app-$v.apk" $((R * MB))
	rand 1 3
	file "$w/Code/mobile-app/android/.gradle/caches/transforms-$v.bin" $((R * GB))
done

# A Python sandbox: a venv with heavyweight wheels and a scratch dataset.
for whl in torch nvidia-cudnn nvidia-cublas triton scipy numpy pandas \
	pyarrow opencv jax; do
	rand 30 2400
	file "$w/Code/ml-sandbox/.venv/lib/python3.13/site-packages/$whl/_core.so" $((R * MB))
done
file "$w/Code/ml-sandbox/data/scratch.parquet" $((6 * GB))

# A handful of small Go and Rust services.
for svc in api-gateway billing auth notifier search; do
	rand 50 400
	file "$w/Code/services/$svc/target/release/$svc" $((R * MB))
	rand 1 6
	file "$w/Code/services/$svc/target/debug/incremental/$svc.bin" $((R * GB))
done

# Tool caches.
for c in go-build pip npm cargo bazel; do
	rand 20 60
	entries=$R
	for ((i = 1; i <= entries; i++)); do
		rand 1 220
		file "$w/.cache/$c/$(printf %02x "$i")/entry" $((R * MB))
	done
done

# Container images and VM disks: few files, large.
for layer in 3f9a 7c21 a0b4 c3d8 e57f 19ee 5b02 88c1 d4f0 2a6d; do
	rand 80 2200
	file "$w/Docker/overlay2/$layer/diff/layer.tar" $((R * MB))
done
file "$w/Docker/volumes/postgres-data/base.db" $((9 * GB))
file "$w/VMs/windows-11.vhdx" $((64 * GB))
file "$w/VMs/ubuntu-server.qcow2" $((22 * GB))

# --- games: flat and chunky ------------------------------------------------------
g=$out/games

for title in "Starfall Tactics" "Ironwood" "Deep Signal" "Moonlit Harbour" \
	"Rally Circuit 26" "Hollow Crown" "Skyward Freight" "Neon Drift" \
	"Frostline" "The Last Lighthouse" "Orbital Gardens" "Kettle & Crow"; do
	rand 2 9
	paks=$R
	for ((i = 0; i < paks; i++)); do
		rand 2 18
		file "$g/Library/$title/Content/pak$i.pak" $((R * GB))
	done
	rand 200 2400
	file "$g/Library/$title/Binaries/game.exe" $((R * MB))
	rand 100 900
	file "$g/Shader Cache/$title.cache" $((R * MB))
done
for i in 1 2 3 4; do
	rand 20 60
	file "$g/Installers/setup-$i.bin" $((R * GB))
done
for i in $(seq 1 40); do
	rand 3 12
	file "$g/Captures/clip-$(printf %03d "$i").mp4" $((R * 100 * MB))
done

# --- datasets: many uniform shards --------------------------------------------
d=$out/datasets

# Satellite tiles: 160 shards of 4 GB, split by zoom level.
for z in 12 13 14 15; do
	for ((i = 0; i < 40; i++)); do
		file "$d/imagery/tiles/z$z/shard-$(printf %04d "$i").tar" $((4 * GB))
	done
done

# Sequencing runs: a few lanes of compressed reads per run.
for run in R2401 R2402 R2403 R2404 R2405 R2406; do
	for lane in 1 2 3 4; do
		rand 18 30
		file "$d/genomics/$run/L00${lane}_R1.fastq.gz" $((R * GB))
		file "$d/genomics/$run/L00${lane}_R2.fastq.gz" $((R * GB))
	done
done

# Model checkpoints: same-sized saves every 5k steps, for two models.
for model in vision-base vision-large; do
	[[ $model == vision-large ]] && size=28 || size=9
	for step in $(seq 5000 5000 120000); do
		file "$d/checkpoints/$model/step-$step.safetensors" $((size * GB))
	done
done

# A year of daily sensor logs, each a few hundred MB.
for day in $(seq 1 365); do
	rand 200 700
	file "$d/sensor-logs/2025/day-$(printf %03d "$day").parquet" $((R * MB))
done

echo "fixture: $(find "$out" -type f | wc -l) files under $out"
