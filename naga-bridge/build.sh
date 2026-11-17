#!/bin/sh
# Builds the WGSL -> MSL bridge as a static library for Apple Silicon.
set -e
export PATH="$HOME/.cargo/bin:$PATH"
cd "$(dirname "$0")"
MACOSX_DEPLOYMENT_TARGET=14.4 cargo build --release --target aarch64-apple-darwin
mkdir -p lib
cp target/aarch64-apple-darwin/release/libchroma_bridge.a lib/libchroma_bridge.a
