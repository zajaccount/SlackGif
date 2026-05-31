#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

CONFIG=${1:-release}
APP_NAME="SlackGif"
APP_DIR="$APP_NAME.app"
BIN_DIR="$APP_DIR/Contents/MacOS"
RES_DIR="$APP_DIR/Contents/Resources"

echo "Building ($CONFIG)..."
swift build -c "$CONFIG" --arch arm64

BIN_PATH=".build/arm64-apple-macosx/$CONFIG/$APP_NAME"

echo "Assembling $APP_DIR..."
rm -rf "$APP_DIR"
mkdir -p "$BIN_DIR" "$RES_DIR"
cp "$BIN_PATH" "$BIN_DIR/$APP_NAME"
cp Info.plist "$APP_DIR/Contents/Info.plist"

echo "Ad-hoc signing (stable identity so macOS permissions stick)..."
codesign --force --sign - --deep "$APP_DIR"

echo
echo "Built: $(pwd)/$APP_DIR"
echo "Launch: open '$(pwd)/$APP_DIR'"
