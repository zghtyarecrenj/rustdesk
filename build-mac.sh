#!/bin/bash
# Builds the patched RustDesk on an Apple Silicon Mac, with the steps of the GitHub workflow.
# Run inside the source tree:  bash build-mac.sh
# Tools go to .mac-build/ in this folder. Homebrew packages are the exception. Safe to run again.
set -euo pipefail
cd "$(dirname "$0")"
SRC=$PWD; T=$SRC/.mac-build
FLUTTER=3.44.9
FLUTTER_SHA=9b5849dec51d5f6f9ee55f5e8fb67d07236369e2f5ab4c834a9a81d96f826dc0
VCPKG_COMMIT=9e593bb18ea69cc5095e012465dcd675a822ed0d
export MACOSX_DEPLOYMENT_TARGET=12.3 RUSTUP_TOOLCHAIN=1.81
step() { printf '\n\033[1m== %s\033[0m\n' "$*"; }
die() { printf '\n%s\n' "$*" >&2; exit 1; }

step "Checking this Mac"
[ "$(uname -sm)" = "Darwin arm64" ] || die "This script is for Apple Silicon Macs."
case $SRC in *" "*) die "Move this folder to a path without spaces.";; esac
xcodebuild -version 2>/dev/null || die "Xcode is missing (the Command Line Tools alone are not enough).
Install it from the App Store, open it once, then run:
  sudo xcode-select -s /Applications/Xcode.app && sudo xcodebuild -license accept"
command -v brew >/dev/null || die "Homebrew is missing. Install it from https://brew.sh first."
LIBCLANG_PATH="$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain/usr/lib"; export LIBCLANG_PATH
[ -f "$LIBCLANG_PATH/libclang.dylib" ] || die "libclang.dylib is not in $LIBCLANG_PATH"

step "Homebrew packages"
for f in rustup cocoapods gnu-sed nasm pkgconf cmake ninja autoconf automake libtool; do
  brew list --formula "$f" >/dev/null 2>&1 || brew install "$f"
done

step "Rust $RUSTUP_TOOLCHAIN"
mkdir -p "$T"
export RUSTUP_HOME=$T/rustup CARGO_HOME=$T/cargo PUB_CACHE=$T/pub XDG_CONFIG_HOME=$T/config
mkdir -p "$XDG_CONFIG_HOME"
PATH="$(brew --prefix rustup)/bin:$T/flutter/bin:$PATH"; export PATH
rustup toolchain install "$RUSTUP_TOOLCHAIN" --profile minimal --component rustfmt
cargo -V

step "Flutter $FLUTTER"
if [ ! -f "$T/flutter/.ready" ]; then
  Z=$T/flutter.zip
  curl -fL --retry 3 -o "$Z" "https://storage.googleapis.com/flutter_infra_release/releases/stable/macos/flutter_macos_arm64_$FLUTTER-stable.zip"
  echo "$FLUTTER_SHA  $Z" | shasum -a 256 -c -
  rm -rf "$T/flutter"; unzip -q "$Z" -d "$T"; rm "$Z"
  # https://github.com/flutter/flutter/issues/133533
  sed -i '' 's/_setFramesEnabledState(false);/\/\/_setFramesEnabledState(false);/g' "$T/flutter/packages/flutter/lib/src/scheduler/binding.dart"
  touch "$T/flutter/.ready"
fi
flutter config --no-enable-swift-package-manager --no-analytics >/dev/null
flutter precache --macos

step "RustDesk sources"
git submodule update --init --recursive --depth 1
git checkout -q -- flutter build.py Cargo.toml   # so that a second run patches fresh files
tar xzf mac-bridge.tgz
(PATH="$(brew --prefix gnu-sed)/libexec/gnubin:$PATH"; bash .github/patches/apply_flutter_3.44_source_patches.sh >/dev/null)
V=$MACOSX_DEPLOYMENT_TARGET
sed -i '' "s/MACOSX_DEPLOYMENT_TARGET\=[0-9]*.[0-9]*/MACOSX_DEPLOYMENT_TARGET=$V/" build.py
sed -i '' "s/platform :osx, '.*'/platform :osx, '$V'/" flutter/macos/Podfile
sed -i '' "s/osx_minimum_system_version = \"[0-9]*.[0-9]*\"/osx_minimum_system_version = \"$V\"/" Cargo.toml
sed -i '' "s/MACOSX_DEPLOYMENT_TARGET = [0-9]*.[0-9]*;/MACOSX_DEPLOYMENT_TARGET = $V;/" flutter/macos/Runner.xcodeproj/project.pbxproj
(cd flutter && flutter pub get --enforce-lockfile >/dev/null)

step "Video and audio libraries (vcpkg)"
export VCPKG_ROOT=$T/vcpkg VCPKG_DISABLE_METRICS=1
[ -d "$VCPKG_ROOT/.git" ] || git clone -q --filter=blob:none https://github.com/microsoft/vcpkg "$VCPKG_ROOT"
git -C "$VCPKG_ROOT" checkout -q "$VCPKG_COMMIT"
[ -x "$VCPKG_ROOT/vcpkg" ] || "$VCPKG_ROOT/bootstrap-vcpkg.sh" -disableMetrics
"$VCPKG_ROOT/vcpkg" install --triplet arm64-osx --x-install-root="$VCPKG_ROOT/installed"

step "RustDesk"
python3 build.py --flutter --hwcodec --unix-file-copy-paste --screencapturekit
APP=$SRC/flutter/build/macos/Build/Products/Release/RustDesk.app
codesign --force --deep --sign - "$APP"
codesign --force --sign - --entitlements flutter/macos/Runner/Release.entitlements "$APP"
codesign --verify --deep --strict "$APP"

step "Done"
echo "Quit RustDesk, then install the new one with:"
echo "  rm -rf /Applications/RustDesk.app && ditto '$APP' /Applications/RustDesk.app"
