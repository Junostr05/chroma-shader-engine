//! The contract's WGSL libraries. A manifest lists them by name, optionally pinned (`noise@1`).

pub struct Lib {
    pub name: &'static str,
    pub source: &'static str,
    pub needs: &'static [&'static str],
}

/// In the order they are assembled (a library only uses earlier ones).
pub const LIBS: &[Lib] = &[
    Lib { name: "hash", source: include_str!("libs/hash.wgsl"), needs: &[] },
    Lib { name: "noise", source: include_str!("libs/noise.wgsl"), needs: &["hash"] },
    Lib { name: "sdf", source: include_str!("libs/sdf.wgsl"), needs: &[] },
    Lib { name: "color", source: include_str!("libs/color.wgsl"), needs: &[] },
    Lib { name: "ease", source: include_str!("libs/ease.wgsl"), needs: &[] },
    Lib { name: "digits", source: include_str!("libs/digits.wgsl"), needs: &[] },
];

/// "noise" or "noise@1" -> the library, or why not.
pub fn find(request: &str) -> Result<&'static Lib, String> {
    let (name, version) = match request.split_once('@') {
        Some((n, v)) => (n, Some(v)),
        None => (request, None),
    };
    if let Some(v) = version {
        if v != "1" {
            return Err(format!("library `{name}` has no version `{v}` (only 1)"));
        }
    }
    LIBS.iter().find(|l| l.name == name).ok_or_else(|| format!("unknown library `{name}`"))
}

/// The WGSL of the requested libraries and what they need, each once, in assembly order.
pub fn assemble(requested: &[String]) -> Result<String, String> {
    let mut wanted = std::collections::HashSet::new();
    for r in requested {
        let lib = find(r)?;
        wanted.insert(lib.name);
        for n in lib.needs {
            wanted.insert(*n);
        }
    }
    let mut out = String::new();
    for lib in LIBS.iter().filter(|l| wanted.contains(l.name)) {
        out.push_str(lib.source);
        if !lib.source.ends_with('\n') {
            out.push('\n');
        }
    }
    Ok(out)
}
