#!/bin/sh
# Builds Turgai for the Raspberry Pi, a Linux arm64 executable for Debian 13, in Docker on this
# Mac, into dist/pi: the executable and the resource bundles it needs beside it.
#
# The private packages come from the clones SwiftPM keeps in .build/repositories, mirrored into
# the container, which has no GitHub login.
#
# To install it on the Pi, copy dist/pi there and run `sudo ./install.sh` in it. Turgai needs
# libcurl there (`apt install libcurl4t64`).
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

# The private packages, as Package.swift names them.
private_packages="doppel sqlite-event-store"

# SwiftPM's own clones, fetched as the package resolves: they hold the pinned revisions.
swift package resolve

mounts=""
mirrors=""
for name in $private_packages; do
    clone=$(ls -d .build/repositories/"$name"-* | head -1)
    mounts="$mounts -v $root/$clone:/mirrors/$name.git:ro"
    mirrors="$mirrors swift package config set-mirror --original https://github.com/turgai-labs/$name.git --mirror file:///mirrors/$name.git &&"
done

mkdir -p dist
# A Swift release build needs room: every core of this Mac, and half its memory. An engine's own
# default, such as Apple's container's 1 GB, leaves the compiler swapping.
cpus=$(sysctl -n hw.ncpu)
memory="$(( $(sysctl -n hw.memsize) / 2 / 1073741824 ))g"
# The build's own scratch volume keeps what's built between runs; TURGAI_BUILD_VOLUME names another,
# for a build from nothing. The sources go in on its input,
# as this Mac has them: read through a mount, a file changed moments ago can come in cut short.
# shellcheck disable=SC2086
(cd "$root" && tar cf - --exclude=./.build --exclude=./.build-llama --exclude=./Clients --exclude=./.git \
    --exclude=./dist .) | docker run --rm -i \
    --cpus "$cpus" --memory "$memory" \
    $mounts \
    -v "${TURGAI_BUILD_VOLUME:-turgai-linux-release}":/build \
    -v "$root/dist":/dist \
    swift:6.4-trixie bash -c "
        set -e
        git config --global --add safe.directory '*'
        mkdir -p /work/norby
        tar xf - -C /work/norby
        cd /work/norby
        $mirrors true
        swift build -c release --static-swift-stdlib --product Turgai --scratch-path /build
        rm -rf /dist/pi
        mkdir -p /dist/pi
        cp /build/release/Turgai /dist/pi/turgai
        strip /dist/pi/turgai
        cp -R /build/release/Turgai_TurgaiBrand.bundle /build/release/swift-transformers_Hub.bundle /dist/pi/
    "

cp "$root/scripts/install-pi.sh" "$root/dist/pi/install.sh"
echo "Built into $root/dist/pi"
