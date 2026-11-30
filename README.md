# Chroma Shader Engine

A native macOS app for writing audio-reactive shaders for Chroma and seeing them run. You write WGSL; the app compiles it to Metal and draws it inside a mock-up of the phone it is meant for, driven by whatever your Mac is playing.

## Shader types

The switch above the shader list chooses what you are making. The preview, inspector and documentation follow it.

| Type | What it draws | Manifest |
|---|---|---|
| **Player** | The full player screen, behind and around the controls | no `kind` |
| **Tab Bar** | The tab bar and mini player, in up to three layers: `behind`, `glass`, `front` | `"kind": "bar"` |

The tab bar contract is in [docs/contract/tab-bar-shaders.md](docs/contract/tab-bar-shaders.md). The documentation for each type is also in the app under Settings.

The tab bar preview is an approximation: the glass is imitated, the contracted and landscape layouts are estimated, and the cost map is available for player shaders only.

## Features

- Code editor with live compiling; the last shader that compiled keeps running while you fix errors
- Preview with device mock-ups, parameters from the manifest, and examples to start from
- Sound from the Mac's audio, a test signal or an audio file
- A governor that lowers resolution or frame rate when a shader is too expensive
- Version history for every shader
- Recording at 720p, 1080p or 1440p in H.264 or H.265, and PNG snapshots
- Full screen visualizer (player shaders), detachable preview and code windows
- Access for AI agents over MCP
- English and German

## Install

Requires an Apple Silicon Mac with macOS 14.4 or later.

1. Download the DMG from [Releases](https://github.com/Junostr05/chroma-shader-engine/releases).
2. Drag the app into Applications.
3. The app is not notarized, so the first launch needs a right-click on the app and **Open**. If macOS still refuses, allow it under System Settings → Privacy & Security.

macOS asks for permission to listen to system audio, which is how shaders react to your music. Asking Spotify or Music what is playing needs a second permission.

## Connect an agent

Open **Connect Agents …** in the app menu, turn on agent access, and copy the command shown for Claude Code or Codex. The server only listens on this Mac (127.0.0.1) and requires a secret key. The commands use `python3`.

## Shortcuts

| Action | Keys |
|---|---|
| New shader | ⌘N |
| Save | ⌘S |
| Duplicate / Rename | ⌘D / ⌘R |
| Copy all code | ⇧⌘C |
| Show editor / inspector | ⌥⌘E / ⌥⌘I |
| Detach preview / code | ⌥⌘P / ⌥⌘K |
| Full screen visualizer | ⇧⌘F |
| Record preview | ⌥⌘R |
| Save snapshot | ⇧⌘S |

## Build from source

You need Xcode (developed with 27.2; older versions are untested) and Rust.

```bash
rustup target add aarch64-apple-darwin
```

Build the compiler bridge first. Xcode links its static library but does not build it:

```bash
./naga-bridge/build.sh
```

```bash
xcodebuild -project "Chroma Shader Engine.xcodeproj" -scheme "Chroma Shader Engine" -configuration Release build
```

Compiler tests:

```bash
cargo test --manifest-path naga-bridge/Cargo.toml
```

## Layout

| Path | Contents |
|---|---|
| `Chroma Shader Engine/` | The SwiftUI and Metal app |
| `Chroma Shader Engine/Examples/` | Example shaders with their manifests |
| `naga-bridge/` | Rust library that turns WGSL into Metal Shading Language |
| `docs/` | Shader contract and design notes |
| `tools/` | App icon script |

## Credits

This app exists because of **[Chroma](https://chroma.pw)**. The shaders written here are for the Chroma project: the shader contract and its documentation come from Chroma, and the preview imitates Chroma's player and tab bar. All credit for them goes to the Chroma project.
