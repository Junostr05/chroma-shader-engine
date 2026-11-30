//! WGSL (Chroma contract) -> MSL.
//!
//! The user's `chroma` source is sandwiched between the engine's prelude and epilogue,
//! checked against the contract's rules, parsed and validated by naga, then written as MSL.

use crate::libs;
use naga::back::msl;
use naga::valid::{Capabilities, ValidationFlags, Validator};
use naga::{AddressSpace, Module, Scalar, TypeInner, VectorSize};
use std::collections::{BTreeMap, HashSet};
use std::sync::OnceLock;

pub const PRELUDE: &str = include_str!("prelude.wgsl");
pub const EPILOGUE: &str = include_str!("epilogue.wgsl");
pub const STATE_EPILOGUE: &str = include_str!("epilogue_state.wgsl");
pub const LYRICS_PRELUDE: &str = include_str!("prelude_lyrics.wgsl");
pub const MAX_USER_BYTES: usize = 128 * 1024;
pub const VS_NAME: &str = "chroma_vs";
pub const FS_NAME: &str = "chroma_fs";
pub const BAR_FIELDS: &str = include_str!("prelude_bar_fields.wgsl");
pub const BAR_PRELUDE: &str = include_str!("prelude_bar.wgsl");
const BAR_REFUSAL: &str = "a tab bar shader writes behind, glass or front";
const STUB: &str = "fn chroma(uv: vec2f) -> vec4f { return vec4f(0.0); }";
const STATE_STUB: &str = "fn chromaUpdate(slot: u32, old: vec4f) -> vec4f { return old; }";
pub const STATE_NAME: &str = "chroma_state_fs";

/// What a manifest asks of the module.
#[derive(Debug, Clone, Default)]
pub struct Config {
    pub params: Vec<ParamSpec>,
    pub libs: Vec<String>,
    /// "state" is in the manifest's uses: the module also gets the state pass.
    pub state: bool,
    /// "params32" is in uses: 32 param slots instead of 16.
    pub params32: bool,
    /// "lyrics" is in uses: the lyrics functions and texture exist.
    pub lyrics: bool,
    /// The manifest's texts, in order: `labels.<id>` is the slot.
    pub labels: Vec<String>,
    /// Which converter writes the MSL.
    pub converter: Converter,
    /// Some for a tab bar shader.
    pub bar: Option<Bar>,
}

/// A tab bar shader: the layers its manifest lists, and the one this compile draws.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct Bar {
    pub layers: Vec<String>,
    pub entry: String,
}

pub const BAR_LAYERS: [&str; 3] = ["behind", "glass", "front"];

/// The contract's WGSL for the kind: a bar module has the bar block where a player's has the lyrics, the bar's
/// helpers, and none of the player's element ids.
fn base_prelude(bar: bool) -> &'static str {
    if !bar {
        return PRELUDE;
    }
    static CELL: OnceLock<String> = OnceLock::new();
    CELL.get_or_init(|| {
        let swap = |src: &str, name: &str, with: &str| -> String {
            let open = format!("//<{name}>");
            let close = format!("//</{name}>");
            let a = src.find(&open).expect("prelude marker");
            let b = src.find(&close).expect("prelude marker") + close.len();
            format!("{}{}{}", &src[..a], with, &src[b..])
        };
        let s = swap(PRELUDE, "lyrics-fields", BAR_FIELDS);
        let s = swap(&s, "player-ids", "");
        format!("{s}{BAR_PRELUDE}")
    })
}

#[derive(Debug, Clone)]
pub struct CompileError {
    pub message: String,
    /// 1-based line in the user's source; 0 when unknown or outside it.
    pub line: u32,
    pub column: u32,
}

impl CompileError {
    fn new(message: impl Into<String>, line: u32, column: u32) -> Self {
        CompileError { message: message.into(), line, column }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Converter {
    #[default]
    Naga,
    SpirvCross,
}

#[derive(Debug)]
pub struct Compiled {
    pub msl: String,
    /// With SPIRV-Cross each entry point is its own source: the vertex function's, and the state pass'.
    pub vs_msl: Option<String>,
    pub state_msl: Option<String>,
    pub vs_name: String,
    pub fs_name: String,
    pub state_name: Option<String>,
}

/// One manifest parameter, as the bridge needs it: its id and kind.
#[derive(Debug, Clone, PartialEq)]
pub enum ParamKind {
    Float,
    Toggle,
    Choice,
    Color,
}

#[derive(Debug, Clone)]
pub struct ParamSpec {
    pub id: String,
    pub kind: ParamKind,
}

pub const PARAM_SLOTS: usize = 16;
pub const PARAM_SLOTS_32: usize = 32;

/// WGSL keywords and reserved words, which can't name a param.
const WGSL_RESERVED: &[&str] = &[
    "alias", "break", "case", "const", "const_assert", "continue", "continuing", "default", "diagnostic", "discard",
    "else", "enable", "false", "fn", "for", "if", "let", "loop", "override", "requires", "return", "struct",
    "switch", "true", "var", "while", "bool", "f16", "f32", "i32", "u32", "array", "atomic", "ptr", "sampler",
    "vec2", "vec3", "vec4", "mat2x2", "mat3x3", "mat4x4", "abstract", "active", "alignas", "alignof", "as", "asm",
    "async", "attribute", "auto", "await", "become", "cast", "catch", "class", "coherent", "common", "compile",
    "concept", "crate", "debugger", "decltype", "delete", "demote", "do", "enum", "explicit", "export", "extends",
    "extern", "external", "fallthrough", "filter", "final", "finally", "friend", "from", "fxgroup", "get", "goto",
    "groupshared", "highp", "impl", "implements", "import", "inline", "instanceof", "interface", "layout", "lowp",
    "macro", "match", "mediump", "meta", "mod", "module", "move", "mut", "mutable", "namespace", "new", "nil",
    "noexcept", "noinline", "nullptr", "of", "operator", "package", "packoffset", "partition", "pass", "patch",
    "precise", "precision", "premerge", "priv", "protected", "pub", "public", "readonly", "ref", "regardless",
    "register", "reinterpret_cast", "require", "resource", "restrict", "self", "set", "shared", "sizeof", "smooth",
    "snorm", "static", "std", "subroutine", "super", "target", "template", "this", "throw", "trait", "try", "type",
    "typedef", "typeid", "typename", "typeof", "union", "unless", "unorm", "unsafe", "unsized", "use", "using",
    "varying", "virtual", "volatile", "wgsl", "where", "with", "writeonly", "yield", "frame", "params",
];

fn valid_param_id(id: &str) -> bool {
    let mut c = id.chars();
    id.len() <= 32
        && c.next().is_some_and(|f| f.is_ascii_lowercase())
        && c.all(|x| x.is_ascii_alphanumeric())
}

/// The `params` global: a struct with one field per manifest param, filled from the frame's param slots.
pub fn params_block(specs: &[ParamSpec], params32: bool) -> Result<String, CompileError> {
    let limit = if params32 { PARAM_SLOTS_32 } else { PARAM_SLOTS };
    let mut fields = String::new();
    let mut loads = String::new();
    let mut slot = 0usize;
    let mut seen = HashSet::new();
    for p in specs {
        if !valid_param_id(&p.id) {
            return Err(CompileError::new(format!("`{}` is not a valid param id", p.id), 0, 0));
        }
        if WGSL_RESERVED.contains(&p.id.as_str()) {
            return Err(CompileError::new(format!("`{}` is a WGSL reserved word and can't be a param id", p.id), 0, 0));
        }
        if !seen.insert(p.id.clone()) {
            return Err(CompileError::new(format!("param id `{}` is used twice", p.id), 0, 0));
        }
        let (ty, load, width) = match p.kind {
            ParamKind::Float | ParamKind::Toggle => ("f32", format!("chromaSlot({slot})"), 1),
            ParamKind::Choice => ("i32", format!("i32(round(chromaSlot({slot})))"), 1),
            ParamKind::Color => (
                "vec3f",
                format!("vec3f(chromaSlot({}), chromaSlot({}), chromaSlot({}))", slot, slot + 1, slot + 2),
                3,
            ),
        };
        slot += width;
        if slot > limit {
            return Err(CompileError::new(
                format!("the params need {slot} slots; there are {limit}"),
                0,
                0,
            ));
        }
        fields.push_str(&format!("    {}: {},\n", p.id, ty));
        loads.push_str(&format!("    p.{} = {};\n", p.id, load));
    }
    if specs.is_empty() {
        fields.push_str("    chromaNone: f32,\n");
    }
    Ok(format!(
        "struct ChromaParams {{\n{fields}}}\nvar<private> params: ChromaParams;\nfn chromaSlot(i: i32) -> f32 {{\n    let v = frame.paramSlots[i / 4];\n    switch i % 4 {{\n        case 0: {{ return v.x; }}\n        case 1: {{ return v.y; }}\n        case 2: {{ return v.z; }}\n        default: {{ return v.w; }}\n    }}\n}}\nfn chromaLoadParams() -> ChromaParams {{\n    var p: ChromaParams;\n{loads}    return p;\n}}\n"
    ))
}

/// Lines in front of the user's first line in the assembled source.
fn user_line_offset(prefix: &str) -> u32 {
    prefix.matches('\n').count() as u32 + 1
}

/// `labels.<id>`: the slot of each of the manifest's texts.
pub fn labels_block(ids: &[String]) -> Result<String, CompileError> {
    if ids.is_empty() {
        return Ok(String::new());
    }
    if ids.len() > 8 {
        return Err(CompileError::new("at most 8 texts", 0, 0));
    }
    let mut seen = HashSet::new();
    for id in ids {
        if !valid_param_id(id) || WGSL_RESERVED.contains(&id.as_str()) {
            return Err(CompileError::new(format!("`{id}` is not a valid text id"), 0, 0));
        }
        if !seen.insert(id.clone()) {
            return Err(CompileError::new(format!("text id `{id}` is used twice"), 0, 0));
        }
    }
    let fields: String = ids.iter().map(|i| format!("    {i}: i32,\n")).collect();
    let values: Vec<String> = (0..ids.len()).map(|i| format!("{i}")).collect();
    Ok(format!("struct ChromaLabels {{\n{fields}}}\nconst labels = ChromaLabels({});\n", values.join(", ")))
}

/// Everything in front of the user's code: the prelude, the generated `params`, the requested libraries.
fn prefix_of(params: &str, libs: &str, bar: bool) -> String {
    format!("{}{params}{libs}", base_prelude(bar))
}

fn assemble(user: &str, prefix: &str, state: bool, bar: Option<&Bar>) -> String {
    let tail = if state { STATE_EPILOGUE } else { "" };
    match bar {
        None => format!("{prefix}\n{user}\n{EPILOGUE}{tail}"),
        Some(b) => {
            let epilogue = include_str!("epilogue_bar.wgsl").replace("CHROMA_ENTRY", &b.entry);
            format!("{prefix}\n{user}\n{epilogue}{tail}")
        }
    }
}

/// What a shader must define, standing in for the user's code.
fn stub(state: bool, bar: Option<&Bar>) -> String {
    let mut s = match bar {
        None => STUB.to_string(),
        Some(b) => b.layers.iter().map(|l| format!("fn {l}(uv: vec2f) -> vec4f {{ return vec4f(0.0); }}\n")).collect(),
    };
    if state {
        s.push('\n');
        s.push_str(STATE_STUB);
    }
    s
}

fn map_location(abs_line: u32, abs_col: u32, user: &str, prefix: &str) -> (u32, u32) {
    let off = user_line_offset(prefix);
    let user_lines = user.matches('\n').count() as u32 + 1;
    if abs_line > off && abs_line <= off + user_lines {
        (abs_line - off, abs_col)
    } else {
        (0, 0)
    }
}

// ---- source checks -----------------------------------------------------

struct Token {
    text: String,
    line: u32,
    column: u32,
    after_at: bool,
    /// The last significant character before this token ('\0' at the start).
    prev: char,
    /// The identifier before this token, empty if none.
    prev_word: String,
    /// Brace nesting depth (0 = module scope).
    depth: u32,
}

/// Identifier tokens of `src` with comments skipped.
fn tokens(src: &str) -> Vec<Token> {
    let chars: Vec<char> = src.chars().collect();
    let mut out = Vec::new();
    let (mut i, mut line, mut col) = (0usize, 1u32, 1u32);
    let mut prev = '\0';
    let mut prev_at = false;
    let mut prev_word = String::new();
    let mut depth = 0u32;
    let n = chars.len();
    let adv = |i: &mut usize, line: &mut u32, col: &mut u32, c: char| {
        *i += 1;
        if c == '\n' {
            *line += 1;
            *col = 1;
        } else {
            *col += 1;
        }
    };
    while i < n {
        let c = chars[i];
        if c == '/' && i + 1 < n && chars[i + 1] == '/' {
            while i < n && chars[i] != '\n' {
                let ch = chars[i];
                adv(&mut i, &mut line, &mut col, ch);
            }
            continue;
        }
        if c == '/' && i + 1 < n && chars[i + 1] == '*' {
            let mut depth = 0;
            while i < n {
                if chars[i] == '/' && i + 1 < n && chars[i + 1] == '*' {
                    depth += 1;
                    adv(&mut i, &mut line, &mut col, '/');
                    adv(&mut i, &mut line, &mut col, '*');
                } else if chars[i] == '*' && i + 1 < n && chars[i + 1] == '/' {
                    depth -= 1;
                    adv(&mut i, &mut line, &mut col, '*');
                    adv(&mut i, &mut line, &mut col, '/');
                    if depth == 0 {
                        break;
                    }
                } else {
                    let ch = chars[i];
                    adv(&mut i, &mut line, &mut col, ch);
                }
            }
            continue;
        }
        if c.is_alphabetic() || c == '_' {
            let (sl, sc) = (line, col);
            let mut text = String::new();
            while i < n && (chars[i].is_alphanumeric() || chars[i] == '_') {
                text.push(chars[i]);
                let ch = chars[i];
                adv(&mut i, &mut line, &mut col, ch);
            }
            let before = std::mem::replace(&mut prev_word, text.clone());
            out.push(Token { text, line: sl, column: sc, after_at: prev_at, prev, prev_word: before, depth });
            prev = 'a';
            prev_at = false;
            continue;
        }
        if c.is_whitespace() {
            adv(&mut i, &mut line, &mut col, c);
            continue;
        }
        prev_at = c == '@';
        if c == '{' { depth += 1; }
        if c == '}' { depth = depth.saturating_sub(1); }
        prev = c;
        adv(&mut i, &mut line, &mut col, c);
    }
    out
}

const FORBIDDEN_ATTRIBUTES: &[&str] = &[
    "vertex", "fragment", "compute", "group", "binding", "builtin", "location", "interpolate",
    "invariant", "workgroup_size", "id", "blend_src",
];

const LYRICS_NAMES: &[&str] = &["lyricsReady", "lyricsTiming", "lyricIndex", "lyricCount", "lyricLines", "lyricWords"];

fn check_source(user: &str, lyrics: bool) -> Result<(), CompileError> {
    if user.len() > MAX_USER_BYTES {
        return Err(CompileError::new(
            format!("the shader is {} bytes; the limit is {}", user.len(), MAX_USER_BYTES),
            0,
            0,
        ));
    }
    for t in tokens(user) {
        if t.after_at && FORBIDDEN_ATTRIBUTES.contains(&t.text.as_str()) {
            return Err(CompileError::new(
                format!("@{} is owned by the contract and can't be used in a shader", t.text),
                t.line,
                t.column,
            ));
        }
        let statement_start = matches!(t.prev, '\0' | ';' | '}');
        if !t.after_at && statement_start && matches!(t.text.as_str(), "enable" | "requires" | "override" | "diagnostic") {
            return Err(CompileError::new(
                format!("`{}` is not allowed: the contract owns directives and overrides", t.text),
                t.line,
                t.column,
            ));
        }
        let declares = t.depth == 0
            && (matches!(t.prev_word.as_str(), "const" | "fn" | "struct" | "alias")
                || (t.prev_word == "private" && t.prev == '>'));
        if declares && is_reserved(&t.text) {
            return Err(CompileError::new(format!("`{}` is a reserved name", t.text), t.line, t.column));
        }
        // The contract's own names are meant; a local of the shader's own called lyricLines is fine.
        let frame_member = t.prev == '.' && t.prev_word == "frame" && LYRICS_NAMES.contains(&t.text.as_str());
        if !lyrics && (t.text.starts_with("chromaLyric") || t.text.starts_with("CHROMA_LYRIC") || frame_member) {
            return Err(CompileError::new(
                format!("`{}` is part of the lyrics: add \"lyrics\" to uses in the manifest", t.text),
                t.line,
                t.column,
            ));
        }
        if t.text == "textureSample" || t.text == "textureSampleBias" {
            return Err(CompileError::new(
                format!("{} is rejected: use textureSampleLevel(..., 0.0)", t.text),
                t.line,
                t.column,
            ));
        }
    }
    Ok(())
}

fn is_reserved(name: &str) -> bool {
    if name == "chromaUpdate" {
        return false;      // the one name a shader defines for the contract
    }
    if name == "frame" || name == "params" || name.starts_with("CHROMA_") {
        return true;
    }
    for p in ["chroma", "Chroma"] {
        if let Some(rest) = name.strip_prefix(p) {
            if let Some(c) = rest.chars().next() {
                if c.is_ascii_uppercase() || c.is_ascii_digit() || c == '_' {
                    return true;
                }
            }
        }
    }
    false
}

fn module_names(m: &Module) -> HashSet<String> {
    let mut s = HashSet::new();
    for (_, f) in m.functions.iter() {
        if let Some(n) = &f.name {
            s.insert(n.clone());
        }
    }
    for (_, g) in m.global_variables.iter() {
        if let Some(n) = &g.name {
            s.insert(n.clone());
        }
    }
    for (_, c) in m.constants.iter() {
        if let Some(n) = &c.name {
            s.insert(n.clone());
        }
    }
    for (_, t) in m.types.iter() {
        if let Some(n) = &t.name {
            s.insert(n.clone());
        }
    }
    s
}

fn prelude_module() -> &'static (Module, HashSet<String>) {
    static CELL: OnceLock<(Module, HashSet<String>)> = OnceLock::new();
    CELL.get_or_init(|| {
        let src = assemble(STUB, &prefix_of(&params_block(&[], false).unwrap(), "", false), false, None);
        let module = naga::front::wgsl::parse_str(&src).expect("the prelude must parse");
        let names = module_names(&module);
        (module, names)
    })
}

/// The same for a tab bar module, whose bar block takes the lyrics' bytes.
pub fn bar_frame_layout() -> (Vec<(String, u32)>, u32) {
    let b = Bar { layers: vec!["behind".into()], entry: "behind".into() };
    let src = assemble(&stub(false, Some(&b)), &prefix_of(&params_block(&[], false).unwrap(), "", true), false, Some(&b));
    layout_of(&naga::front::wgsl::parse_str(&src).expect("the bar prelude must parse"))
}

/// Byte offset of every member of `ChromaFrame`, and its total size.
pub fn frame_layout() -> (Vec<(String, u32)>, u32) {
    layout_of(&prelude_module().0)
}

fn layout_of(module: &Module) -> (Vec<(String, u32)>, u32) {
    for (_, t) in module.types.iter() {
        if t.name.as_deref() == Some("ChromaFrame") {
            if let TypeInner::Struct { members, span } = &t.inner {
                let list = members
                    .iter()
                    .map(|m| (m.name.clone().unwrap_or_default(), m.offset))
                    .collect();
                return (list, *span);
            }
        }
    }
    (Vec::new(), 0)
}

// ---- what a shader needs ------------------------------------------------

/// The `uses` and libraries a shader's source asks for, so a shader taken from Chroma runs with whatever manifest
/// it came with (or none): what the source reads is switched on.
#[derive(Debug, Default, PartialEq)]
pub struct Inferred {
    pub uses: Vec<String>,
    pub libs: Vec<String>,
}

const FRAME_USES: &[(&str, &[&str])] = &[
    ("lyrics", &["lyricsReady", "lyricsTiming", "lyricIndex", "lyricCount", "lyricLines", "lyricWords"]),
    ("touch", &["touches", "touchTimes", "tap", "touchCount", "touchDown", "sinceTouch", "pinch", "tapCount", "downCount", "upCount", "newTaps", "newDowns", "newUps"]),
    ("layout", &["elementRects", "elementStates", "tapElement", "downElement", "touchElements"]),
    ("device", &["safeArea", "isTablet", "aspectRatio", "pixelsPerPoint", "landscape"]),
    ("tilt", &["tilt"]),
    ("smooth", &["tiltSmooth", "levelSmooth", "bassSmooth"]),
    ("clip", &["clipReady"]),
    ("text", &["textReady", "textAspect"]),
    ("disc", &["discReady", "discReal"]),
    ("logo", &["logoReady", "logoAspect", "logoReal"]),
    ("photo", &["photoReady"]),
    ("phase", &["beatPhase", "beatConfidence"]),
];

const NAME_USES: &[(&str, &[&str], &[&str])] = &[
    // (use, exact names, prefixes)
    ("lyrics", &[], &["chromaLyric", "CHROMA_LYRIC"]),
    ("layout", &["chromaElement", "chromaElementState", "chromaElementSdf", "chromaInside", "chromaElementUv"], &["CHROMA_ELEMENT"]),
    ("device", &["chromaSafeArea"], &[]),
    ("clip", &["chromaClip", "chromaArtwork"], &[]),
    ("text", &["chromaText"], &[]),
    ("disc", &["chromaDisc", "chromaDiscMaterial", "chromaDiscTexture", "chromaDiscMaterialTexture"], &[]),
    ("logo", &["chromaLogo", "chromaLogoFit", "chromaLogoTexture"], &[]),
    ("photo", &["chromaPhoto", "chromaPhotoBlur", "chromaPhotoTexture"], &[]),
    ("mips", &["chromaCoverBlur"], &[]),
    ("previous", &["chromaPrevious"], &[]),
    ("state", &["chromaUpdate"], &[]),
];

const LIB_NAMES: &[(&str, &[&str], &[&str])] = &[
    ("hash", &["chromaPcg", "chromaHashUnit", "chromaHashBits"], &["chromaHash1", "chromaHash2", "chromaHash3"]),
    ("noise", &["chromaPerlin", "chromaSimplex", "chromaNoise3", "chromaFbm", "chromaVoronoi", "chromaGradient2"], &[]),
    ("sdf", &["chromaRotate", "chromaFill", "chromaRectSdf"], &["chromaSd", "chromaOp"]),
    ("color", &["chromaToLinear", "chromaToSrgb", "chromaOklab", "chromaFromOklab", "chromaMixOklab", "chromaHsv", "chromaRgbToHsv", "chromaPalette", "chromaLuminance"], &[]),
    ("ease", &["chromaSmootherstep", "chromaPulse"], &["chromaEase"]),
    ("digits", &[], &["chromaDigit", "chromaNumber", "CHROMA_DIGIT"]),
];

pub fn infer(user: &str) -> Inferred {
    let mut out = Inferred::default();
    let add = |list: &mut Vec<String>, name: &str| {
        if !list.iter().any(|x| x == name) {
            list.push(name.to_string());
        }
    };
    for t in tokens(user) {
        let frame_member = t.prev == '.' && t.prev_word == "frame";
        if frame_member {
            for (u, names) in FRAME_USES {
                if names.contains(&t.text.as_str()) {
                    add(&mut out.uses, u);
                }
            }
        }
        for (u, names, prefixes) in NAME_USES {
            // `chromaUpdate` counts only where the shader defines it.
            if *u == "state" && t.prev_word != "fn" {
                continue;
            }
            if names.contains(&t.text.as_str()) || prefixes.iter().any(|p| t.text.starts_with(p)) {
                add(&mut out.uses, u);
            }
        }
        for (l, names, prefixes) in LIB_NAMES {
            if names.contains(&t.text.as_str()) || prefixes.iter().any(|p| t.text.starts_with(p)) {
                add(&mut out.libs, l);
            }
        }
    }
    out
}

// ---- compile -----------------------------------------------------------

fn bind(buffer: Option<u8>, texture: Option<u8>, sampler: Option<u8>) -> msl::BindTarget {
    msl::BindTarget {
        buffer,
        texture,
        sampler: sampler.map(msl::BindSamplerTarget::Resource),
        ..Default::default()
    }
}

fn resource_map() -> msl::BindingMap {
    let mut m = BTreeMap::new();
    let rb = |binding| naga::ResourceBinding { group: 0, binding };
    m.insert(rb(0), bind(Some(0), None, None));
    m.insert(rb(1), bind(None, None, Some(0)));
    for b in 2..=14u32 {
        m.insert(rb(b), bind(None, Some((b - 2) as u8), None));
    }
    m
}

pub fn compile(user: &str, config: &Config) -> Result<Compiled, CompileError> {
    let bar = config.bar.as_ref();
    if let Some(b) = bar {
        let known = |l: &String| BAR_LAYERS.contains(&l.as_str());
        if b.layers.is_empty() || !b.layers.iter().all(known) || !b.layers.contains(&b.entry) {
            return Err(CompileError::new("`layers` lists 1 to 3 of behind, glass, front", 0, 0));
        }
        if config.lyrics {
            return Err(CompileError::new("a tab bar shader can't use lyrics", 0, 0));
        }
    }
    check_source(user, config.lyrics)?;
    let params = params_block(&config.params, config.params32)?;
    let libs = libs::assemble(&config.libs).map_err(|m| CompileError::new(m, 0, 0))?;
    let labels = labels_block(&config.labels)?;
    let lyrics = if config.lyrics { LYRICS_PRELUDE } else { "" };
    let prefix = prefix_of(&params, &format!("{lyrics}{labels}{libs}"), bar.is_some());
    let state = config.state;
    let src = assemble(user, &prefix, state, bar);
    // The names the engine itself declares (prelude, params, libraries): not the shader's, so not checked.
    let engine_names = {
        let m = naga::front::wgsl::parse_str(&assemble(&stub(state, bar), &prefix, state, bar))
            .map_err(|e| CompileError::new(format!("a library does not parse: {}", e.message()), 0, 0))?;
        module_names(&m)
    };

    if let Some(b) = bar {
        let defined: Vec<Token> = tokens(user).into_iter().filter(|t| t.depth == 0 && t.prev_word == "fn").collect();
        if let Some(t) = defined.iter().find(|t| t.text == "chroma") {
            return Err(CompileError::new(BAR_REFUSAL, t.line, t.column));
        }
        for layer in BAR_LAYERS {
            let found = defined.iter().find(|t| t.text == layer);
            let listed = b.layers.iter().any(|l| l == layer);
            match (found, listed) {
                (Some(t), false) => {
                    return Err(CompileError::new(format!("`{layer}` is defined but the manifest's `layers` doesn't list it"), t.line, t.column));
                }
                (None, true) => {
                    return Err(CompileError::new(format!("`layers` lists `{layer}`: define `fn {layer}(uv: vec2f) -> vec4f`"), 0, 0));
                }
                _ => {}
            }
        }
    }

    let module = naga::front::wgsl::parse_str(&src).map_err(|e| {
        let (l, c) = e
            .location(&src)
            .map(|loc| map_location(loc.line_number, loc.line_position, user, &prefix))
            .unwrap_or((0, 0));
        CompileError::new(e.message().to_string(), l, c)
    })?;

    // Contract rules that need the parsed module.
    let prelude_names = &engine_names;
    let loc_of = |span: naga::Span| {
        let l = span.location(&src);
        map_location(l.line_number, l.line_position, user, &prefix)
    };
    for (h, f) in module.functions.iter() {
        if let Some(n) = &f.name {
            if !prelude_names.contains(n) && is_reserved(n) {
                let (l, c) = loc_of(module.functions.get_span(h));
                return Err(CompileError::new(format!("`{n}` is a reserved name"), l, c));
            }
        }
    }
    for (h, g) in module.global_variables.iter() {
        if let Some(n) = &g.name {
            if prelude_names.contains(n) {
                continue;
            }
            let (l, c) = loc_of(module.global_variables.get_span(h));
            if is_reserved(n) {
                return Err(CompileError::new(format!("`{n}` is a reserved name"), l, c));
            }
            if g.space != AddressSpace::Private {
                return Err(CompileError::new(
                    format!("module-scope variable `{n}` must be var<private>"),
                    l,
                    c,
                ));
            }
        }
    }
    for (h, c) in module.constants.iter() {
        if let Some(n) = &c.name {
            if !prelude_names.contains(n) && is_reserved(n) {
                let (l, col) = loc_of(module.constants.get_span(h));
                return Err(CompileError::new(format!("`{n}` is a reserved name"), l, col));
            }
        }
    }
    for (h, t) in module.types.iter() {
        if let Some(n) = &t.name {
            if !prelude_names.contains(n) && is_reserved(n) {
                let (l, c) = loc_of(module.types.get_span(h));
                return Err(CompileError::new(format!("`{n}` is a reserved name"), l, c));
            }
        }
    }

    let required: Vec<&str> = match bar {
        None => vec!["chroma"],
        Some(b) => b.layers.iter().map(String::as_str).collect(),
    };
    for name in required {
        let signature_ok = module.functions.iter().any(|(_, f)| {
            f.name.as_deref() == Some(name)
                && f.arguments.len() == 1
                && is_vec(&module.types[f.arguments[0].ty].inner, VectorSize::Bi)
                && f.result.as_ref().is_some_and(|r| is_vec(&module.types[r.ty].inner, VectorSize::Quad))
        });
        if !signature_ok {
            return Err(CompileError::new(format!("the shader must define exactly `fn {name}(uv: vec2f) -> vec4f`"), 0, 0));
        }
    }

    if state {
        let update_ok = module.functions.iter().any(|(_, f)| {
            f.name.as_deref() == Some("chromaUpdate")
                && f.arguments.len() == 2
                && matches!(module.types[f.arguments[0].ty].inner, TypeInner::Scalar(Scalar::U32))
                && is_vec(&module.types[f.arguments[1].ty].inner, VectorSize::Quad)
                && f.result.as_ref().is_some_and(|r| is_vec(&module.types[r.ty].inner, VectorSize::Quad))
        });
        if !update_ok {
            return Err(CompileError::new(
                "\"state\" is in uses: define `fn chromaUpdate(slot: u32, old: vec4f) -> vec4f`",
                0,
                0,
            ));
        }
    }

    let info = Validator::new(ValidationFlags::all(), Capabilities::empty())
        .validate(&module)
        .map_err(|e| {
            let (l, c) = e
                .location(&src)
                .map(|loc| map_location(loc.line_number, loc.line_position, user, &prefix))
                .unwrap_or((0, 0));
            CompileError::new(e.as_inner().to_string(), l, c)
        })?;

    if config.converter == Converter::SpirvCross {
        let one = |name: &str, stage: naga::ShaderStage| crate::spvcross::entry_to_msl(&module, &info, name, stage)
            .map_err(|m| CompileError::new(m, 0, 0));
        return Ok(Compiled {
            msl: one(FS_NAME, naga::ShaderStage::Fragment)?,
            vs_msl: Some(one(VS_NAME, naga::ShaderStage::Vertex)?),
            state_msl: if state { Some(one(STATE_NAME, naga::ShaderStage::Fragment)?) } else { None },
            vs_name: VS_NAME.to_string(),
            fs_name: FS_NAME.to_string(),
            state_name: if state { Some(STATE_NAME.to_string()) } else { None },
        });
    }

    let mut options = msl::Options::default();
    options.lang_version = (3, 0);
    options.fake_missing_bindings = false;
    options.force_loop_bounding = true;
    let mut entries = vec![VS_NAME, FS_NAME];
    if state {
        entries.push(STATE_NAME);
    }
    for name in entries {
        options.per_entry_point_map.insert(
            name.to_string(),
            msl::EntryPointResources { resources: resource_map(), ..Default::default() },
        );
    }
    let pipeline = msl::PipelineOptions {
        entry_point: None,
        allow_and_force_point_size: false,
        vertex_pulling_transform: false,
        ..Default::default()
    };
    let (msl_src, translation) = msl::write_string(&module, &info, &options, &pipeline)
        .map_err(|e| CompileError::new(format!("MSL backend: {e}"), 0, 0))?;

    let name_of = |wanted: &str| -> Result<String, CompileError> {
        for (i, ep) in module.entry_points.iter().enumerate() {
            if ep.name == wanted {
                return translation.entry_point_names[i]
                    .clone()
                    .map_err(|e| CompileError::new(format!("MSL backend: {e}"), 0, 0));
            }
        }
        Err(CompileError::new(format!("entry point {wanted} missing"), 0, 0))
    };
    Ok(Compiled {
        vs_name: name_of(VS_NAME)?,
        fs_name: name_of(FS_NAME)?,
        state_name: if state { Some(name_of(STATE_NAME)?) } else { None },
        msl: msl_src,
        vs_msl: None,
        state_msl: None,
    })
}

fn is_vec(t: &TypeInner, size: VectorSize) -> bool {
    matches!(t, TypeInner::Vector { size: s, scalar } if *s == size && *scalar == Scalar::F32)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn compile_plain(src: &str) -> Result<Compiled, CompileError> {
        compile(src, &Config::default())
    }

    #[test]
    fn simple_shader_compiles() {
        let c = compile_plain("fn chroma(uv: vec2f) -> vec4f { return vec4f(uv, frame.level, 1.0); }").unwrap();
        assert!(c.msl.contains("chroma_fs"));
        println!("{}", c.msl);
    }

    #[test]
    fn spectrum_and_texture_compile() {
        compile_plain(
            "fn chroma(uv: vec2f) -> vec4f {
                let p = chromaPoint(uv);
                let s = chromaSpectrum(uv.x) + chromaWave(uv.x);
                let c = chromaCover(uv).rgb + chromaPrevious(uv).rgb;
                return vec4f(c * s * length(p), 1.0);
            }",
        )
        .unwrap();
    }

    #[test]
    fn private_state_is_allowed() {
        compile_plain("var<private> t: f32; fn chroma(uv: vec2f) -> vec4f { t = frame.time; return vec4f(t); }").unwrap();
    }

    #[test]
    fn error_line_is_in_user_source() {
        let e = compile_plain("// one\nfn chroma(uv: vec2f) -> vec4f {\n  return vec4f(nope);\n}").unwrap_err();
        assert_eq!(e.line, 3, "{e:?}");
    }

    #[test]
    fn forbidden_things_are_rejected() {
        for bad in [
            "@fragment fn f() {} fn chroma(uv: vec2f) -> vec4f { return vec4f(0.0); }",
            "@group(0) @binding(9) var<uniform> u: vec4f; fn chroma(uv: vec2f) -> vec4f { return u; }",
            "enable f16; fn chroma(uv: vec2f) -> vec4f { return vec4f(0.0); }",
            "override k: f32 = 1.0; fn chroma(uv: vec2f) -> vec4f { return vec4f(k); }",
            "var<workgroup> w: f32; fn chroma(uv: vec2f) -> vec4f { return vec4f(w); }",
            "fn chromaMine() {} fn chroma(uv: vec2f) -> vec4f { return vec4f(0.0); }",
            "const params = 1.0; fn chroma(uv: vec2f) -> vec4f { return vec4f(0.0); }",
            "fn chroma(uv: vec2f) -> vec4f { return textureSample(chromaCoverTexture, chromaSampler, uv); }",
            "fn chroma(uv: vec2f) -> vec3f { return vec3f(0.0); }",
        ] {
            assert!(compile_plain(bad).is_err(), "should be rejected: {bad}");
        }
    }

    #[test]
    fn diagnostic_attribute_on_function_is_fine() {
        compile_plain("@diagnostic(off, derivative_uniformity) fn chroma(uv: vec2f) -> vec4f { return vec4f(0.0); }").unwrap();
    }

    #[test]
    fn params_are_readable_by_id() {
        let specs = [
            ParamSpec { id: "speed".into(), kind: ParamKind::Float },
            ParamSpec { id: "tint".into(), kind: ParamKind::Color },
            ParamSpec { id: "mirror".into(), kind: ParamKind::Toggle },
            ParamSpec { id: "phosphor".into(), kind: ParamKind::Choice },
        ];
        let src = "fn chroma(uv: vec2f) -> vec4f {
            var c = params.tint * params.speed;
            if (params.mirror > 0.5) { c = c.bgr; }
            switch params.phosphor { case 1: { c = c * 0.5; } default: {} }
            return vec4f(c, 1.0);
        }";
        compile(src, &Config { params: specs.to_vec(), ..Default::default() }).unwrap();
        // 16 slots only
        let many: Vec<ParamSpec> = (0..6).map(|i| ParamSpec { id: format!("c{i}"), kind: ParamKind::Color }).collect();
        assert!(compile(src, &Config { params: many.clone(), ..Default::default() }).is_err());
        let plain = "fn chroma(uv: vec2f) -> vec4f { return vec4f(params.c5, 1.0); }";
        assert!(compile(plain, &Config { params: many, params32: true, ..Default::default() }).is_ok());
        let keyword = [ParamSpec { id: "type".into(), kind: ParamKind::Float }];
        assert!(compile(src, &Config { params: keyword.to_vec(), ..Default::default() }).is_err());
    }

    #[test]
    fn param_error_lines_stay_in_user_source() {
        let specs = [ParamSpec { id: "speed".into(), kind: ParamKind::Float }];
        let e = compile("// a\nfn chroma(uv: vec2f) -> vec4f { return vec4f(params.nope); }", &Config { params: specs.to_vec(), ..Default::default() }).unwrap_err();
        assert_eq!(e.line, 2, "{e:?}");
    }

    fn with(libs: &[&str], state: bool) -> Config {
        Config { bar: None, params: vec![], libs: libs.iter().map(|s| s.to_string()).collect(), state, params32: false, lyrics: false, labels: vec![], converter: Converter::Naga }
    }

    #[test]
    fn state_pass_compiles() {
        let src = "fn chromaUpdate(slot: u32, old: vec4f) -> vec4f {
            if (slot == 0u && frame.beat > 0.99) { return old + vec4f(1.0, 0.0, 0.0, 0.0); }
            return old;
        }
        fn chroma(uv: vec2f) -> vec4f { return vec4f(chromaState(0u).x * 0.1, uv, 1.0); }";
        let c = compile(src, &with(&[], true)).unwrap();
        assert!(c.state_name.is_some());
        assert!(c.msl.contains("chroma_state_fs"));
        // "state" without chromaUpdate is an error, and chromaUpdate without "state" is just a function.
        assert!(compile("fn chroma(uv: vec2f) -> vec4f { return vec4f(0.0); }", &with(&[], true)).is_err());
        assert!(compile(src, &with(&[], false)).is_ok());
    }

    #[test]
    fn every_library_compiles_and_is_usable() {
        let src = "fn chroma(uv: vec2f) -> vec4f {
            let p = chromaPoint(uv) * 3.0;
            var v = chromaPerlin(p) + chromaSimplex(p) + chromaNoise3(vec3f(p, frame.time)) + chromaFbm(p, 5);
            v += chromaVoronoi(p).x + chromaHash21(p) + chromaHash11(p.x) + chromaHash22(p).x + chromaHash33(vec3f(p, 1.0)).y;
            v += chromaHashUnit(chromaPcg(chromaHashBits(p.x)));
            let g = chromaGradient2(floor(p));
            var d = chromaSdCircle(p, 1.0) + chromaSdBox(p, vec2f(1.0)) + chromaSdRoundBox(p, vec2f(1.0), 0.2);
            d += chromaSdSegment(p, vec2f(0.0), vec2f(1.0)) + chromaSdRing(p, 1.0, 0.1) + chromaSdTriangle(p, 1.0);
            d += chromaSdHexagon(p, 1.0) + chromaSdStar(p, 1.0, 5, 3.0) + chromaRotate(p, 1.0).x;
            d = chromaOpSmoothUnion(chromaOpUnion(d, 1.0), chromaOpSubtract(d, chromaOpIntersect(d, 2.0)), 0.3);
            d += chromaFill(chromaOpOutline(d, 0.1), chromaPixel()) + chromaRectSdf(uv, vec4f(0.1, 0.1, 0.3, 0.2), 0.05);
            var c = chromaMixOklab(frame.color0.rgb, frame.color1.rgb, 0.5) + chromaHsv(0.3, 0.5, 0.5);
            c += chromaRgbToHsv(c) + chromaPalette(v, vec3f(0.5), vec3f(0.5), vec3f(1.0), vec3f(0.0, 0.3, 0.6));
            c += vec3f(chromaLuminance(c)) + chromaToSrgb(chromaToLinear(c));
            var e = chromaEaseInQuad(v) + chromaEaseOutQuad(v) + chromaEaseInOutQuad(v) + chromaEaseInCubic(v);
            e += chromaEaseOutCubic(v) + chromaEaseInOutCubic(v) + chromaEaseInOutSine(v) + chromaEaseOutExpo(v);
            e += chromaEaseOutBack(v) + chromaEaseOutElastic(v) + chromaEaseOutBounce(v);
            e += chromaSmootherstep(0.0, 1.0, v) + chromaPulse(frame.time, 1.0, 0.3);
            let n = chromaNumber(p, frame.bpm, 3) + chromaDigit(p, 7) + chromaDigitStroke(p, 11, 0.14);
            return vec4f(c * e + vec3f(g.x * d * n), 1.0);
        }";
        compile(src, &with(&["hash", "noise@1", "sdf", "color", "ease", "digits"], false)).unwrap();
        // noise brings hash along; an unlisted library is not there
        compile("fn chroma(uv: vec2f) -> vec4f { return vec4f(chromaPerlin(uv)); }", &with(&["noise"], false)).unwrap();
        assert!(compile("fn chroma(uv: vec2f) -> vec4f { return vec4f(chromaPerlin(uv)); }", &with(&[], false)).is_err());
        assert!(compile("fn chroma(uv: vec2f) -> vec4f { return vec4f(0.0); }", &with(&["nope"], false)).is_err());
        assert!(compile("fn chroma(uv: vec2f) -> vec4f { return vec4f(0.0); }", &with(&["noise@2"], false)).is_err());
    }

    #[test]
    fn library_errors_do_not_move_user_lines() {
        let e = compile("\n\nfn chroma(uv: vec2f) -> vec4f { return vec4f(nope); }", &with(&["noise", "sdf"], true)).unwrap_err();
        assert_eq!(e.line, 3, "{e:?}");
    }

    #[test]
    fn lyrics_text_and_labels() {
        let lyric = "fn chroma(uv: vec2f) -> vec4f {
            let a = chromaLyric(uv * vec2f(frame.lyricLines[1].z, 1.0), 1);
            let w = chromaLyricWordAt(1, uv.x) + i32(chromaLyricSung(1, 0) + frame.lyricIndex + chromaLyricWord(2, 3).x);
            return vec4f(a, f32(w), f32(CHROMA_LYRIC_WORDS), 1.0);
        }";
        compile(lyric, &Config { lyrics: true, ..Default::default() }).unwrap();
        let e = compile(lyric, &Config::default()).unwrap_err();
        assert!(e.message.contains("lyrics"), "{e:?}");
        assert_eq!(e.line, 2);
        assert!(compile("fn chroma(uv: vec2f) -> vec4f { return vec4f(f32(chromaText(uv, 0))); }", &Config::default()).is_ok());
        let labels = Config { labels: vec!["title".into(), "clock".into()], ..Default::default() };
        compile(
            "fn chroma(uv: vec2f) -> vec4f {
                let size = chromaLabelSize(labels.title);
                let a = chromaLabel(uv, labels.clock, vec4f(0.1, 0.1, size)).a;
                let t = chromaLabelTyped(uv, labels.title, vec4f(0.1, 0.5, size), frame.time * 10.0);
                return vec4f(a + t.a + f32(chromaLabelChars(labels.title)) + chromaLabelCharX(labels.clock, 3), 0.0, 0.0, 1.0);
            }",
            &labels,
        )
        .unwrap();
        // without texts, `labels` is just an unknown name
        assert!(compile("fn chroma(uv: vec2f) -> vec4f { return vec4f(f32(labels.title)); }", &Config::default()).is_err());
    }

    #[test]
    fn layout_and_device_helpers() {
        compile_plain(
            "fn chroma(uv: vec2f) -> vec4f {
                let d = chromaElementSdf(uv, CHROMA_ELEMENT_PLAY, 0.1);
                let s = chromaElementState(CHROMA_ELEMENT_PLAY);
                let r = chromaElement(CHROMA_ELEMENT_COVER);
                let u = chromaElementUv(uv, CHROMA_ELEMENT_COVER);
                let k = exp(-max(d, 0.0) * 10.0) * s.x * (0.5 + 0.5 * s.y) + chromaInside(uv, CHROMA_ELEMENT_LIKE);
                let t = frame.touches[0].z + frame.touchTimes[1].x + frame.tap.z + frame.touchCount + f32(frame.tapElement);
                return vec4f(k * chromaSafeArea(uv), r.x + u.x + t + f32(CHROMA_ELEMENTS) + frame.aspectRatio, frame.tiltSmooth.x, 1.0);
            }",
        )
        .unwrap();
    }

    #[test]
    fn own_names_may_look_like_lyrics_names() {
        let src = "fn chroma(uv: vec2f) -> vec4f {
            var lyricLines = 3.0;
            let lyricCount = lyricLines * 2.0;
            return vec4f(lyricCount, uv, 1.0);
        }";
        compile_plain(src).unwrap();
        // but the frame's own members still need "lyrics" in uses
        let e = compile_plain("fn chroma(uv: vec2f) -> vec4f { return vec4f(frame.lyricLines[1].z); }").unwrap_err();
        assert!(e.message.contains("lyrics"), "{e:?}");
    }

    #[test]
    fn disc_logo_photo_mips_and_phase() {
        let src = "fn chroma(uv: vec2f) -> vec4f {
            let d = chromaDisc(uv);
            let m = chromaDiscMaterial(uv);
            let l = chromaLogoFit(uv, vec4f(0.1, 0.7, 0.8, 0.2)) + chromaLogo(chromaPoint(uv));
            let p = chromaPhoto(uv) + chromaPhotoBlur(uv, 0.5) + chromaCoverBlur(uv, frame.beatPhase);
            return vec4f(d.rgb + m + l.rgb + p.rgb, frame.discReady + frame.discReal + frame.logoReady + frame.logoAspect
                + frame.logoReal + frame.photoReady + frame.beatConfidence);
        }";
        compile_plain(src).unwrap();
        let i = infer(src);
        for u in ["disc", "logo", "photo", "mips", "phase"] {
            assert!(i.uses.iter().any(|x| x == u), "{u} not inferred: {i:?}");
        }
    }

    #[test]
    fn infers_what_a_shader_uses() {
        let i = infer(
            "var lyricLines = 1.0;
            fn chromaUpdate(slot: u32, old: vec4f) -> vec4f { return old; }
            fn chroma(uv: vec2f) -> vec4f {
                let a = frame.lyricLines[1].z + frame.touches[0].x + f32(frame.tapElement);
                let b = chromaPerlin(uv) + chromaSdCircle(uv, 1.0) + chromaEaseOutQuad(0.5) + chromaHash21(uv);
                let c = chromaPrevious(uv).r + chromaElementSdf(uv, CHROMA_ELEMENT_PLAY, 0.1) + frame.tiltSmooth.x;
                return vec4f(a + b + c);
            }",
        );
        for u in ["lyrics", "touch", "layout", "previous", "state", "smooth"] {
            assert!(i.uses.iter().any(|x| x == u), "{u} in {:?}", i.uses);
        }
        assert!(!i.uses.iter().any(|x| x == "tilt"), "tiltSmooth is not tilt: {:?}", i.uses);
        for l in ["noise", "sdf", "ease", "hash"] {
            assert!(i.libs.iter().any(|x| x == l), "{l} in {:?}", i.libs);
        }
        // a plain local called like a frame member asks for nothing
        assert_eq!(infer("fn chroma(uv: vec2f) -> vec4f { var tap = 1.0; return vec4f(tap); }"), Inferred::default());
        // and the inferred set compiles
        let src = "fn chroma(uv: vec2f) -> vec4f { return vec4f(frame.lyricLines[1].z + chromaPerlin(uv)); }";
        let i = infer(src);
        let cfg = Config { libs: i.libs, lyrics: i.uses.iter().any(|u| u == "lyrics"), ..Default::default() };
        compile(src, &cfg).unwrap();
    }

    #[test]
    fn frame_layout_is_known() {
        let (members, size) = frame_layout();
        assert_eq!(size, 3584);
        let off = |n: &str| members.iter().find(|(m, _)| m == n).unwrap().1;
        assert_eq!(off("time"), 20);
        assert_eq!(off("color0"), 128);
        assert_eq!(off("elementRects"), 2224);
    }
}

#[cfg(test)]
mod spirv_cross_tests {
    use super::*;

    #[test]
    fn spirv_cross_writes_separate_sources() {
        let config = Config { converter: Converter::SpirvCross, state: true, ..Default::default() };
        let src = "fn chroma(uv: vec2f) -> vec4f { return vec4f(uv, textureSampleLevel(chromaCoverTexture, chromaSampler, uv, 2.0).r * frame.level, 1.0); }
                   fn chromaUpdate(slot: u32, old: vec4f) -> vec4f { return old + vec4f(frame.deltaTime); }";
        let c = compile(src, &config).unwrap();
        let vs = c.vs_msl.unwrap();
        assert!(vs.contains(&c.vs_name) && c.msl.contains(&c.fs_name));
        assert!(c.state_msl.unwrap().contains("chroma_state_fs"));
        if let Ok(dir) = std::env::var("CHROMA_DUMP") {
            std::fs::write(format!("{dir}/fs.metal"), &c.msl).unwrap();
            std::fs::write(format!("{dir}/vs.metal"), &vs).unwrap();
        }
    }

    fn bar_config(layers: &[&str], entry: &str) -> Config {
        Config { bar: Some(Bar { layers: layers.iter().map(|s| s.to_string()).collect(), entry: entry.into() }), ..Default::default() }
    }

    const THREE: &str = "fn behind(uv: vec2f) -> vec4f { return vec4f(chromaBarSdf(uv, CHROMA_BAR_CAPSULE)); }
        fn glass(uv: vec2f) -> vec4f { return vec4f(chromaBarCoverage(uv, chromaBarTab(0)), chromaBarPixel(), f32(chromaBarIsland(1)), frame.barContracted); }
        fn front(uv: vec2f) -> vec4f { let r = chromaBarRect(CHROMA_BAR_LIT); return vec4f(chromaBarUv(r.xy), f32(frame.barLayer), chromaBarRadius(CHROMA_BAR_LENS) + chromaElementState(CHROMA_BAR_PLAY).y); }";

    #[test]
    fn bar_layers_compile() {
        for converter in [Converter::Naga, Converter::SpirvCross] {
            for entry in BAR_LAYERS {
                let mut cfg = bar_config(&BAR_LAYERS, entry);
                cfg.converter = converter;
                assert!(compile(THREE, &cfg).is_ok(), "{entry}: {:?}", compile(THREE, &cfg).err());
            }
        }
    }

    #[test]
    fn bar_frame_offsets() {
        let (player, size) = frame_layout();
        let (bar, bar_size) = bar_frame_layout();
        assert_eq!(size, bar_size);
        let at = |list: &Vec<(String, u32)>, n: &str| list.iter().find(|m| m.0 == n).unwrap().1;
        let base = at(&player, "lyricsReady");
        for (name, add) in [("barLayer", 0), ("barContracted", 4), ("barHandOff", 8), ("barShown", 12), ("barCanvas", 16), ("barRect", 32),
                            ("barTab", 48), ("barPress", 64), ("barMorph", 80), ("barInfo", 96), ("barTrack", 112), ("barRadii", 128), ("barReserved", 256)] {
            assert_eq!(at(&bar, name), base + add, "{name}");
        }
        assert_eq!(at(&bar, "safeArea"), at(&player, "safeArea"));
        assert_eq!(base, 304 + (base - 304));
    }

    #[test]
    fn bar_refuses_chroma() {
        let e = compile("fn chroma(uv: vec2f) -> vec4f { return vec4f(0.0); }", &bar_config(&["behind"], "behind")).unwrap_err();
        assert_eq!(e.message, "a tab bar shader writes behind, glass or front");
        assert_eq!(e.line, 1);
    }

    #[test]
    fn bar_layer_mismatch() {
        let one = "fn behind(uv: vec2f) -> vec4f { return vec4f(0.0); }";
        let e = compile(one, &bar_config(&["behind", "front"], "behind")).unwrap_err();
        assert!(e.message.contains("`front`"), "{}", e.message);
        let two = "fn behind(uv: vec2f) -> vec4f { return vec4f(0.0); }\nfn glass(uv: vec2f) -> vec4f { return vec4f(0.0); }";
        let e = compile(two, &bar_config(&["behind"], "behind")).unwrap_err();
        assert!(e.message.contains("`glass`"), "{}", e.message);
        assert_eq!(e.line, 2);
    }

    #[test]
    fn bar_has_no_player_names() {
        let cfg = bar_config(&["behind"], "behind");
        assert!(compile("fn behind(uv: vec2f) -> vec4f { return chromaElement(CHROMA_ELEMENT_PLAY); }", &cfg).is_err());
        assert!(compile("fn behind(uv: vec2f) -> vec4f { return vec4f(frame.lyricIndex); }", &cfg).is_err());
        let e = compile("\nfn behind(uv: vec2f) -> vec4f { return vec4f(nope); }", &cfg).unwrap_err();
        assert_eq!(e.line, 2);
    }

    #[test]
    fn bar_doc_example_compiles() {
        let doc = include_str!("../../docs/contract/tab-bar-shaders.md");
        let start = doc.find("// The pieces of glass as one shape").expect("the C4 example");
        let end = start + doc[start..].find("```").unwrap();
        let mut cfg = bar_config(&["behind"], "behind");
        cfg.state = false;
        compile(&doc[start..end], &cfg).unwrap();
    }
}
