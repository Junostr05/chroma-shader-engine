// lib noise@1 (needs hash): gradient noise, simplex, 3D noise, fbm, voronoi.

// The unit gradient Perlin and simplex use at a whole-number lattice cell.
fn chromaGradient2(cell: vec2f) -> vec2f {
    let a = chromaHash21(cell) * CHROMA_TAU;
    return vec2f(cos(a), sin(a));
}

// Perlin noise, -1..1.
fn chromaPerlin(p: vec2f) -> f32 {
    let i = floor(p);
    let f = p - i;
    let u = f * f * f * (f * (f * 6.0 - vec2f(15.0)) + vec2f(10.0));
    let a = dot(chromaGradient2(i), f);
    let b = dot(chromaGradient2(i + vec2f(1.0, 0.0)), f - vec2f(1.0, 0.0));
    let c = dot(chromaGradient2(i + vec2f(0.0, 1.0)), f - vec2f(0.0, 1.0));
    let d = dot(chromaGradient2(i + vec2f(1.0, 1.0)), f - vec2f(1.0, 1.0));
    return clamp(mix(mix(a, b, u.x), mix(c, d, u.x), u.y) * 1.4142, -1.0, 1.0);
}

// Simplex noise, -1..1.
fn chromaSimplex(p: vec2f) -> f32 {
    let F2 = 0.36602540378;
    let G2 = 0.21132486540;
    let s = (p.x + p.y) * F2;
    let i = floor(p + vec2f(s));
    let t = (i.x + i.y) * G2;
    let x0 = p - (i - vec2f(t));
    var o = vec2f(0.0, 1.0);
    if (x0.x > x0.y) { o = vec2f(1.0, 0.0); }
    let x1 = x0 - o + vec2f(G2);
    let x2 = x0 - vec2f(1.0) + vec2f(2.0 * G2);
    var n = 0.0;
    let r0 = 0.5 - dot(x0, x0);
    if (r0 > 0.0) { let q = r0 * r0; n += q * q * dot(chromaGradient2(i), x0); }
    let r1 = 0.5 - dot(x1, x1);
    if (r1 > 0.0) { let q = r1 * r1; n += q * q * dot(chromaGradient2(i + o), x1); }
    let r2 = 0.5 - dot(x2, x2);
    if (r2 > 0.0) { let q = r2 * r2; n += q * q * dot(chromaGradient2(i + vec2f(1.0)), x2); }
    return clamp(n * 70.0, -1.0, 1.0);
}

fn chromaGradient3(cell: vec3f) -> vec3f {
    let g = chromaHash33(cell) * 2.0 - vec3f(1.0);
    return g / max(length(g), 1.0e-4);
}

// 3D gradient noise, -1..1.
fn chromaNoise3(p: vec3f) -> f32 {
    let i = floor(p);
    let f = p - i;
    let u = f * f * f * (f * (f * 6.0 - vec3f(15.0)) + vec3f(10.0));
    var v: array<f32, 8>;
    for (var k = 0; k < 8; k++) {
        let o = vec3f(f32(k & 1), f32((k >> 1) & 1), f32((k >> 2) & 1));
        v[k] = dot(chromaGradient3(i + o), f - o);
    }
    let x0 = mix(v[0], v[1], u.x);
    let x1 = mix(v[2], v[3], u.x);
    let x2 = mix(v[4], v[5], u.x);
    let x3 = mix(v[6], v[7], u.x);
    return clamp(mix(mix(x0, x1, u.y), mix(x2, x3, u.y), u.z) * 1.15, -1.0, 1.0);
}

// Fractal Brownian motion of Perlin noise, -1..1 (at most 8 octaves).
fn chromaFbm(p: vec2f, octaves: i32) -> f32 {
    var sum = 0.0;
    var amp = 0.5;
    var norm = 0.0;
    var q = p;
    let n = clamp(octaves, 1, 8);
    for (var i = 0; i < n; i++) {
        sum += amp * chromaPerlin(q);
        norm += amp;
        q = q * 2.0 + vec2f(17.3, 9.1);
        amp *= 0.5;
    }
    return sum / norm;
}

// x: distance to the nearest feature point, y: to the second nearest, z: the nearest cell's hash.
fn chromaVoronoi(p: vec2f) -> vec4f {
    let i = floor(p);
    let f = p - i;
    var d1 = 8.0;
    var d2 = 8.0;
    var id = 0.0;
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            let c = vec2f(f32(x), f32(y));
            let o = chromaHash22(i + c);
            let d = length(c + o - f);
            if (d < d1) { d2 = d1; d1 = d; id = chromaHash21(i + c + vec2f(31.7, 11.3)); }
            else if (d < d2) { d2 = d; }
        }
    }
    return vec4f(d1, d2, id, 0.0);
}
