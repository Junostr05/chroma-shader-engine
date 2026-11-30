# Chroma Shader Engine

A native macOS app for writing audio-reactive shaders for Chroma and seeing them run. You write WGSL; the app compiles it to Metal and draws it inside a mock-up of the phone it is meant for, driven by whatever your Mac is playing.

> **Work in progress.** More shader types will be added soon. I will try my best to keep the app up to date.

![A player shader running in the app: shader list, phone preview, code editor and parameters](docs/screenshots/player.png)

## Big feature: connect your AI agent (MCP)

The app has a built-in MCP server, so an agent such as Claude Code or Codex can work on your shaders with you, directly in the running app. It can:

- read the shader documentation, then create, edit and validate shaders
- see the result through snapshots, frame sequences and recordings
- measure performance and read the logs
- change parameters, the device and the sound source to test what it wrote
- go back to earlier versions; every change it makes is saved as one

**To connect:** open **Connect Agents …** in the app menu, turn on agent access, and copy the command shown for Claude Code or Codex. The server only listens on this Mac (127.0.0.1) and requires a secret key. The commands use `python3`.

## Shader types

The switch above the shader list chooses what you are making. The preview, inspector and documentation follow it.

| Type | What it draws | Manifest |
|---|---|---|
| **Player** | The full player screen, behind and around the controls | no `kind` |
| **Tab Bar** | The tab bar and mini player, in up to three layers: `behind`, `glass`, `front` | `"kind": "bar"` |

The tab bar contract is in [docs/contract/tab-bar-shaders.md](docs/contract/tab-bar-shaders.md). The documentation for each type is also in the app under Settings.

The tab bar preview is an approximation: the glass is imitated, the contracted and landscape layouts are estimated, and the cost map is available for player shaders only.

![A tab bar shader: the tab bar and mini player over a mock app page](docs/screenshots/tab-bar.png)

Player shaders can also draw the cover, the title and the lyrics themselves:

![The Now Playing example with cover and lyrics](docs/screenshots/lyrics.png)

## Features

- Code editor with live compiling; the last shader that compiled keeps running while you fix errors
- Preview with device mock-ups, parameters from the manifest, and examples to start from
- Sound from the Mac's audio, a test signal or an audio file
- A governor that lowers resolution or frame rate when a shader is too expensive
- Version history for every shader
- Recording at 720p, 1080p or 1440p in H.264 or H.265, and PNG snapshots
- Full screen visualizer (player shaders), detachable preview and code windows
- **An MCP server for AI agents** (see above)
- English and German

## Install

Requires macOS 14.4 or later.

- **Apple Silicon:** supported.
- **Intel: experimental.** The app has not been tried on a real Intel Mac yet, only as Intel code on Apple Silicon (Rosetta). Expect lower speed. Recordings default to H.264 there. If something fails, please [open an issue](https://github.com/Junostr05/chroma-shader-engine/issues) with your Mac model.

The same DMG runs on both.

1. Download the DMG from [Releases](https://github.com/Junostr05/chroma-shader-engine/releases).
2. Drag the app into Applications.
3. The app is not notarized, so the first launch needs a right-click on the app and **Open**. If macOS still refuses, allow it under System Settings → Privacy & Security.

macOS asks for permission to listen to system audio, which is how shaders react to your music. Asking Spotify or Music what is playing needs a second permission.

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
rustup target add aarch64-apple-darwin x86_64-apple-darwin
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
