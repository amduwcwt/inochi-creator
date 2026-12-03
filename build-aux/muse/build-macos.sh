#!/usr/bin/env bash
# Muse build-base: macOS build script for the inochi-creator fork.
#
# Reproduces build kit v12 (~/workspace/inochi-spike/kit/build-creator.command)
# as an in-repo, CI-runnable script. Run from the creator repo root.
# Every deviation from upstream sources that the kit applied at build time
# lives either in this script (build-time steps) or in committed source
# commits on this branch (the LDC ICE rewrites) -- see commit history.
set -euo pipefail

# --- toolchain (kit v12: brew install ldc cmake sdl2 dub freetype)
# The brew sdl2 package is not linked by the build (SDL is compiled from
# i2d-imgui's deps submodule); it is installed for parity with the kit env.
brew install ldc cmake sdl2 dub freetype
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

# kit v12: newer CMake refuses the legacy cmake_minimum_required versions
# used under i2d-imgui/deps; 3.5 is the floor that accepts them.
export CMAKE_POLICY_VERSION_MINIMUM=3.5

# The deps configure below does find_package(freetype) in config mode;
# brew's freetype ships freetypeConfig.cmake under the brew prefix, so put
# that prefix on CMake's search path. Exported so the deps cmake call (and
# any other cmake call in this script) inherits it.
export CMAKE_PREFIX_PATH="$(brew --prefix)"

# --- sources (kit v12: i2d-imgui pinned at v0.8.0; dcv-i2d from upstream)
if [ ! -d i2d-imgui ]; then
  git clone https://github.com/amduwcwt/i2d-imgui.git --recurse-submodules i2d-imgui
fi
git -C i2d-imgui fetch --tags --quiet || true
git -C i2d-imgui checkout -q v0.8.0
git -C i2d-imgui submodule update --init --recursive
rm -rf i2d-imgui/deps/build_macOS_cimguiDynamic i2d-imgui/libs/darwin

# kit v12: SDL -Werror demotion. deps/SDL is a submodule of i2d-imgui
# (libsdl-org/SDL), so this patch is applied to the checkout at build time;
# it is not committed to any fork. Patch: build-aux/muse/patches/.
if grep -q 'declaration-after-statement kept as warning only' i2d-imgui/deps/SDL/CMakeLists.txt; then
  echo "sdl werror patch already applied"
else
  git -C i2d-imgui/deps/SDL apply "$(pwd)/build-aux/muse/patches/sdl-werror-demotion.patch"
  echo "sdl werror patch applied"
fi

if [ ! -d dcv-i2d ]; then
  git clone https://github.com/Inochi2D/dcv-i2d
fi

# kit v12: register the pinned local packages, then pin i2d-imgui in
# dub.selections.json. A fresh CI checkout has no dub.selections.json,
# and without the pin dub silently resolves the newest registry release
# in the ~>0.8.0 range (0.8.1) instead of the add-local package; that
# package's deps build then fails (run 47003663670: its FetchContent-
# pulled cimgui master dropped the in-tree freetype path, and its
# config-mode find_package(freetype) finds no config package). Create
# the selections file when it is missing so the pin always lands.
dub add-local i2d-imgui/ "0.8.0" || true
dub add-local dcv-i2d/ "0.3.0" || true
python3 -c "import json, os; p='dub.selections.json'; d=json.load(open(p)) if os.path.exists(p) else {'fileVersion': 1, 'versions': {}}; d.setdefault('versions',{})['i2d-imgui']='0.8.0'; json.dump(d, open(p,'w'), indent=2); print('pinned i2d-imgui ->', d['versions']['i2d-imgui'])"

# kit v12: imgui pre-seed -- freetype optional deps off. The deps build is a
# universal binary while brew freetype is arm64-only; harfbuzz/png/brotli
# support pulls in conflicting pieces, so the kit disables all three.
cmake -S i2d-imgui/deps -B i2d-imgui/deps/build_macOS_cimguiDynamic \
  -DFT_DISABLE_HARFBUZZ=ON -DFT_DISABLE_PNG=ON -DFT_DISABLE_BROTLI=ON

# --- build + bundle (kit v12)
dub build --compiler=ldc2 --config=osx-full --arch=arm64-apple-macos
bash build-aux/osx/osxbundle.sh
ls -la "out/Inochi Creator.app/Contents/MacOS/"
