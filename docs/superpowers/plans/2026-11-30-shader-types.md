# Shader Types and Tab Bar Shader Implementation Plan

> **For agentic workers:** executed natively in this session (superpowers:executing-plans).

**Goal:** Pick a shader type by tab (Player, Tab Bar); the app compiles, previews, inspects and documents each by its contract.

**Architecture:** `ShaderKind` read from the manifest. The Rust bridge assembles a bar module from the same prelude with
the lyrics block and player element names swapped out, one compile per layer. Swift adds a bar scene model, a Metal
compositor and a few kind switches.

**Tech Stack:** Swift/SwiftUI/Metal, Rust (naga 30, SPIRV-Cross).

**Spec:** `docs/superpowers/specs/2026-11-30-shader-types-design.md` and `docs/contract/tab-bar-shaders.md`.

## Global Constraints
- Player shaders compile and draw as in 1.0.8.
- Part C values verbatim: overflow 0..120 default 24; idle 0/10/30 default 0; fps 30/60 default 60; scale 0.25..1 default 0.5.
- Frame struct size is unchanged; Swift reads offsets from the bridge, never hard-codes them.
- All UI strings through `tr(en, de)`.
- No commit or release until the user asks.

## Review Focus
1. Switching many times between a player and a bar shader: no crash, no stale textures or pipelines.
2. `layers` not matching the functions defined: a sentence naming the layer; the last good shader keeps running.
3. Recording or snapshot of a bar shader: the whole screen with page, glass, glyphs and layers.
4. Library shaders without `kind`: unchanged.
5. iPad or landscape chosen when a bar shader is opened: a usable preview, no crash.

---

### Task 1: Compiler
**Files:** `naga-bridge/src/prelude.wgsl` (markers), new `prelude_bar.wgsl` (bar block fields), `prelude_bar_helpers.wgsl`,
`epilogue_bar.wgsl`, `compile.rs`, `lib.rs`, `include/chroma_bridge.h`.
**Interfaces produced:** config lines `kind|bar`, `layer|<behind|glass|front>` (one per listed layer), `entry|<layer>`
(which layer this compile emits as fragment). C ABI unchanged. `chroma_frame_layout()` stays; new
`chroma_bar_frame_layout()`.
- [ ] Tests first (`cargo test`): `bar_layers_compile` (three layers, each `entry`, naga and spirvcross);
  `bar_frame_offsets` (bar size == player size; `barLayer` at the player's `lyricsReady` offset; `barCanvas` +16,
  `barRect` +32, `barTab` +48, `barPress` +64, `barMorph` +80, `barInfo` +96, `barTrack` +112, `barRadii` +128,
  `barReserved` +256); `bar_refuses_chroma` ("a tab bar shader writes behind, glass or front"); `bar_layer_mismatch`
  (listed but missing, defined but unlisted: message names the layer); `bar_has_no_player_names`
  (`CHROMA_ELEMENT_PLAY`, `frame.lyricIndex` fail); `doc_examples_compile` (the C4 glow example).
- [ ] Implement; run until green; `./build.sh`.

### Task 2: Manifest and kinds
**Files:** new `ShaderKind.swift`; `Manifest.swift`, `ShaderValidation` users, `ShaderConverter.swift`.
**Produces:** `enum ShaderKind: String, CaseIterable { case player, bar }`; `ShaderManifest.kind`, `.layers: [BarLayer]`,
`.overflow: Int`, `.idle: Int`; `bridgeConfig(entry: BarLayer?)`; `ShaderKind.of(manifestJSON:) -> ShaderKind`;
`ShaderKind.template`, `.defaultManifest(name:)`.
- [ ] Parse and refuse per C8/C6, `layout` implied. Validation compiles every listed layer.

### Task 3: Bar scene model
**Files:** new `BarScene.swift`.
**Produces:** `@MainActor @Observable final class BarScene` with settings (`capsuleShown`, `buttons`, `contracted`,
`shrinkOnScroll`, `slidAway`, `handOff`, `reduceMotion`, `hiddenLayers`), input (`pointerDown/Moved/Up(CGPoint)`,
`scroll(by:)`), `step(dt:now:playing:) -> BarFrame` (canvas size and origin, element rects in canvas points bottom
left, radii, states, tab/press/morph/info/track vectors, touches, glass pieces, glyph key).
- [ ] Geometry from the spec at 393 pt, springs for contraction, bubble, lens, press.

### Task 4: Rendering
**Files:** new `BarRenderer.swift` (pipelines per layer, per-layer previous, state, composite), new `BarArtwork.swift`
(CoreGraphics page and glyph textures), `ShaderRenderer.swift` (dispatch on kind), `Governor.swift` (limits per kind).
**Produces:** `BarRenderer.load(source:manifest:) -> ShaderFailure?`, `encode(into:display:...)`.
- [ ] Order: page, behind, glass pieces (blur + edge bend), glass layer, glyphs, front.
- [ ] Idle fps and Reduce Motion (C10); capture, recording, benchmark and cost map go through `encode`.

### Task 5: UI
**Files:** `SidebarView.swift`, `ShaderStore.swift`, `ContentView.swift`, new `BarOverlay.swift`, `InspectorView.swift`,
new `BarInspector.swift`, `SettingsView.swift`, `AppCommands.swift`.
- [ ] Segmented Player/Tab Bar; New Shader makes the tab's kind; last selection per tab; inspector and buttons follow.

### Task 6: Documentation, agents, examples
**Files:** new `ChromaBarSpec.swift` (verbatim doc text), `ChromaDocs.swift`, `MCPTools.swift`, `MCPMore.swift`,
`Examples/bar-glow.example.{wgsl,json}`, `Examples/bar-layers.example.{wgsl,json}`.
- [ ] `get_reference(kind)`, `create_shader(kind)`, kind in list/read, instructions mention both.

### Task 7: Verify
- [ ] `cargo test`; build; over MCP: both bar examples compile and run, mismatch error text, snapshots expanded and
  contracted compared with `docs/contract/tab-bar-reference.jpg`, element rects via a debug shader, recording with
  sound, every library shader still compiles and draws.
