// lib hash@1: hashes from the exact bits of the input, so equal inputs give equal outputs and inputs a hair
// apart give unrelated ones.

fn chromaPcg(v: u32) -> u32 {
    let s = v * 747796405u + 2891336453u;
    let w = ((s >> ((s >> 28u) + 4u)) ^ s) * 277803737u;
    return (w >> 22u) ^ w;
}

fn chromaHashUnit(v: u32) -> f32 {
    return f32(chromaPcg(v)) / 4294967295.0;
}

fn chromaHashBits(x: f32) -> u32 {
    let b = bitcast<u32>(x);
    return select(b, 0u, b == 0x80000000u);   // -0 hashes like 0
}

fn chromaHash11(p: f32) -> f32 {
    return chromaHashUnit(chromaHashBits(p));
}

fn chromaHash21(p: vec2f) -> f32 {
    return chromaHashUnit(chromaHashBits(p.x) + chromaPcg(chromaHashBits(p.y)));
}

fn chromaHash22(p: vec2f) -> vec2f {
    let h = chromaPcg(chromaHashBits(p.x) + chromaPcg(chromaHashBits(p.y)));
    return vec2f(f32(h) / 4294967295.0, chromaHashUnit(h));
}

fn chromaHash33(p: vec3f) -> vec3f {
    let h = chromaPcg(chromaHashBits(p.x) + chromaPcg(chromaHashBits(p.y) + chromaPcg(chromaHashBits(p.z))));
    let h2 = chromaPcg(h);
    return vec3f(f32(h) / 4294967295.0, f32(h2) / 4294967295.0, chromaHashUnit(h2));
}
