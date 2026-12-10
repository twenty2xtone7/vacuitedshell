#!/usr/bin/env bash
# Build the C++ QML plugin from this tree and install it user-locally.
#
# The shell imports the plugin from $XDG_DATA_HOME/caelestia/qml first (see the
# QML_IMPORT_PATH pragma in shell.qml) and falls back to /usr/lib/qt6/qml.
# Updating the system copy needs root; this keeps a local build in sync without it.
#
#   scripts/build-plugin-local.sh            build, install, restart the shell
#   scripts/build-plugin-local.sh --no-reload
set -euo pipefail

repo="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
data="${XDG_DATA_HOME:-$HOME/.local/share}"
build="${XDG_CACHE_HOME:-$HOME/.cache}/vacuited/shell-build-local"
dest="$data/caelestia/qml"

cmake -S "$repo" -B "$build" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$HOME/.local" \
    -DINSTALL_LIBDIR="$data/caelestia/lib" \
    -DINSTALL_QMLDIR="$dest" \
    -DENABLE_MODULES="extras;plugin" \
    -DVERSION=local \
    -DGIT_REVISION="$(git -C "$repo" rev-parse --short HEAD 2>/dev/null || echo unknown)" \
    -DDISTRIBUTOR=vacuited
cmake --build "$build" -j 3
cmake --install "$build"

printf 'Installed the plugin to %s\n' "$dest"
if [[ "${1:-}" != "--no-reload" ]]; then
    caelestia shell -d -r
fi
