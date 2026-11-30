#!/bin/sh
# Builds the WGSL -> MSL bridge as one static library for Apple Silicon and Intel.
set -e
export PATH="$HOME/.cargo/bin:$PATH"
cd "$(dirname "$0")"
for target in aarch64-apple-darwin x86_64-apple-darwin; do
    MACOSX_DEPLOYMENT_TARGET=14.4 cargo build --release --target "$target"
done
mkdir -p lib
lipo -create -output lib/libchroma_bridge.a \
    target/aarch64-apple-darwin/release/libchroma_bridge.a \
    target/x86_64-apple-darwin/release/libchroma_bridge.a
