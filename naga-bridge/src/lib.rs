//! C ABI of the Chroma WGSL -> MSL bridge. See `include/chroma_bridge.h`.

pub mod compile;
pub mod libs;
pub mod spvcross;

use std::ffi::{c_char, CStr, CString};
use std::ptr;

#[repr(C)]
pub struct ChromaCompileResult {
    /// MSL source, NULL on error.
    pub msl: *mut c_char,
    /// Name of the vertex entry point in the MSL, NULL on error.
    pub vertex_name: *mut c_char,
    /// Name of the fragment entry point in the MSL, NULL on error.
    pub fragment_name: *mut c_char,
    /// Name of the state pass' fragment entry point, NULL without "state".
    pub state_name: *mut c_char,
    /// Error message, NULL on success.
    pub error: *mut c_char,
    /// With SPIRV-Cross, the vertex and the state function's sources (NULL: they are in `msl`).
    pub vertex_msl: *mut c_char,
    pub state_msl: *mut c_char,
    /// 1-based line and column of the error in the user's source; 0 when unknown.
    pub error_line: u32,
    pub error_column: u32,
}

fn cstring(s: String) -> *mut c_char {
    CString::new(s.replace('\0', " ")).unwrap().into_raw()
}

fn parse_config(text: &str) -> Result<compile::Config, String> {
    let mut config = compile::Config::default();
    for line in text.lines().filter(|l| !l.trim().is_empty()) {
        let parts: Vec<&str> = line.split('|').map(str::trim).collect();
        match parts.as_slice() {
            ["param", id, kind] => {
                let kind = match *kind {
                    "float" => compile::ParamKind::Float,
                    "toggle" => compile::ParamKind::Toggle,
                    "choice" => compile::ParamKind::Choice,
                    "color" => compile::ParamKind::Color,
                    other => return Err(format!("unknown param kind `{other}`")),
                };
                config.params.push(compile::ParamSpec { id: id.to_string(), kind });
            }
            ["lib", name] => config.libs.push(name.to_string()),
            ["use", "state"] => config.state = true,
            ["use", "params32"] => config.params32 = true,
            ["use", "lyrics"] => config.lyrics = true,
            ["label", id] => config.labels.push(id.to_string()),
            ["converter", "spirvcross"] => config.converter = compile::Converter::SpirvCross,
            ["converter", _] => {}
            ["kind", "bar"] => { config.bar.get_or_insert_with(Default::default); }
            ["kind", _] => {}
            ["layer", name] => config.bar.get_or_insert_with(Default::default).layers.push(name.to_string()),
            ["entry", name] => config.bar.get_or_insert_with(Default::default).entry = name.to_string(),
            ["use", _] => {}
            _ => return Err(format!("bad config line `{line}`")),
        }
    }
    Ok(config)
}

/// `config` is NULL or lines of "param|id|kind" (kind: float, toggle, choice, color; in manifest order),
/// "lib|name[@version]" and "use|state".
///
/// # Safety
/// `source` and `config` must be valid NUL-terminated UTF-8 strings (`config` may be NULL).
#[no_mangle]
pub unsafe extern "C" fn chroma_compile(source: *const c_char, config: *const c_char) -> *mut ChromaCompileResult {
    let mut result = ChromaCompileResult {
        msl: ptr::null_mut(),
        vertex_name: ptr::null_mut(),
        fragment_name: ptr::null_mut(),
        state_name: ptr::null_mut(),
        error: ptr::null_mut(),
        vertex_msl: ptr::null_mut(),
        state_msl: ptr::null_mut(),
        error_line: 0,
        error_column: 0,
    };
    if source.is_null() {
        result.error = cstring("no source".into());
        return Box::into_raw(Box::new(result));
    }
    match CStr::from_ptr(source).to_str() {
        Err(_) => result.error = cstring("the source is not valid UTF-8".into()),
        Ok(src) => match (if config.is_null() {
            Ok(compile::Config::default())
        } else {
            CStr::from_ptr(config).to_str().map_err(|_| "the config is not valid UTF-8".to_string()).and_then(parse_config)
        })
        .map_err(|m| compile::CompileError { message: m, line: 0, column: 0 })
        .and_then(|cfg| compile::compile(src, &cfg))
        {
            Ok(c) => {
                result.msl = cstring(c.msl);
                result.vertex_name = cstring(c.vs_name);
                result.fragment_name = cstring(c.fs_name);
                result.state_name = c.state_name.map(cstring).unwrap_or(ptr::null_mut());
                result.vertex_msl = c.vs_msl.map(cstring).unwrap_or(ptr::null_mut());
                result.state_msl = c.state_msl.map(cstring).unwrap_or(ptr::null_mut());
            }
            Err(e) => {
                result.error = cstring(e.message);
                result.error_line = e.line;
                result.error_column = e.column;
            }
        },
    }
    Box::into_raw(Box::new(result))
}

/// # Safety
/// `result` must come from `chroma_compile` and not be freed twice.
#[no_mangle]
pub unsafe extern "C" fn chroma_compile_free(result: *mut ChromaCompileResult) {
    if result.is_null() {
        return;
    }
    let r = Box::from_raw(result);
    for p in [r.msl, r.vertex_name, r.fragment_name, r.state_name, r.error, r.vertex_msl, r.state_msl] {
        if !p.is_null() {
            drop(CString::from_raw(p));
        }
    }
}

/// The layout of the `frame` uniform: "size N\n" then "name offset\n" per member.
/// Free with `chroma_string_free`.
#[no_mangle]
pub extern "C" fn chroma_frame_layout() -> *mut c_char {
    layout_text(compile::frame_layout())
}

/// The same for a tab bar shader's `frame`.
#[no_mangle]
pub extern "C" fn chroma_bar_frame_layout() -> *mut c_char {
    layout_text(compile::bar_frame_layout())
}

fn layout_text((members, size): (Vec<(String, u32)>, u32)) -> *mut c_char {
    let mut s = format!("size {size}\n");
    for (n, o) in members {
        s.push_str(&format!("{n} {o}\n"));
    }
    cstring(s)
}

/// # Safety
/// `s` must come from a function of this library and not be freed twice.
#[no_mangle]
pub unsafe extern "C" fn chroma_string_free(s: *mut c_char) {
    if !s.is_null() {
        drop(CString::from_raw(s));
    }
}

/// What a shader's source needs: lines of "use|name" and "lib|name". Free with `chroma_string_free`.
///
/// # Safety
/// `source` must be a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn chroma_infer(source: *const c_char) -> *mut c_char {
    let text = if source.is_null() { "" } else { CStr::from_ptr(source).to_str().unwrap_or("") };
    let i = compile::infer(text);
    let mut s = String::new();
    for u in i.uses {
        s.push_str(&format!("use|{u}\n"));
    }
    for l in i.libs {
        s.push_str(&format!("lib|{l}\n"));
    }
    cstring(s)
}
