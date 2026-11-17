import Foundation

/// "Dither Smoke" from the Chroma Workshop: flowing smoke as a dot pattern in the cover's colours.
enum DitherSmoke {
    static let example = ShaderExample(name: "Dither Smoke", manifest: manifest, source: source)

    static let manifest = #"""
    {
      "contract": 1,
      "name": "Dither Smoke",
      "fps": 60,
      "uses": [
        "previous",
        "lyrics"
      ],
      "scale": 0.5,
      "params": [
        {
          "id": "square",
          "type": "toggle",
          "label": "Square dots",
          "default": false
        },
        {
          "id": "cover",
          "type": "toggle",
          "label": "Cover colors",
          "default": true
        },
        {
          "id": "lyrics",
          "type": "toggle",
          "label": "Lyrics",
          "default": false
        },
        {
          "id": "lyricsmoke",
          "type": "toggle",
          "label": "Lyrics: smoke (off: karaoke)",
          "default": true
        },
        {
          "id": "gust",
          "type": "toggle",
          "label": "Color wave on song change",
          "default": true
        },
        {
          "id": "react",
          "max": 2,
          "min": 0,
          "step": 0.05,
          "type": "float",
          "label": "Reactivity",
          "default": 0.9
        },
        {
          "id": "speed",
          "max": 2,
          "min": 0,
          "step": 0.05,
          "type": "float",
          "label": "Speed",
          "default": 1
        },
        {
          "id": "swirl",
          "max": 3,
          "min": 0,
          "step": 0.05,
          "type": "float",
          "label": "Beat swirls",
          "default": 1.8
        },
        {
          "id": "drops",
          "max": 2,
          "min": 0,
          "step": 0.05,
          "type": "float",
          "label": "Drops & build-ups",
          "default": 1
        },
        {
          "id": "breath",
          "max": 3,
          "min": 0,
          "step": 0.05,
          "type": "float",
          "label": "Tempo breathing",
          "default": 1.4
        },
        {
          "id": "detail",
          "max": 3,
          "min": 0,
          "step": 0.05,
          "type": "float",
          "label": "Fine motion",
          "default": 1.9
        },
        {
          "id": "density",
          "max": 1,
          "min": 0,
          "step": 0.05,
          "type": "float",
          "label": "Smoke amount",
          "default": 0.3
        },
        {
          "id": "linger",
          "max": 6,
          "min": 0.8,
          "step": 0.1,
          "type": "float",
          "label": "Smoke lifetime (s)",
          "default": 1.8
        },
        {
          "id": "colors",
          "max": 4,
          "min": 2,
          "step": 1,
          "type": "float",
          "label": "Cover colors: count",
          "default": 2
        },
        {
          "id": "cell",
          "max": 16,
          "min": 4,
          "step": 0.5,
          "type": "float",
          "label": "Grid size",
          "default": 7
        },
        {
          "id": "grain",
          "max": 1,
          "min": 0,
          "step": 0.05,
          "type": "float",
          "label": "Grain",
          "default": 0.35
        }
      ],
      "description": "v6 · Flowing smoke as a dot pattern in cover colors: bass drives the current, beats swirl the clouds, build-ups draw it in, drops blast it out, each new song ripples out from the cover."
    }
    """#

    static let source = #"""
    const BG: vec3f = vec3f(0.075, 0.075, 0.15);
    const INK: vec3f = vec3f(0.93, 0.90, 0.82);
    fn hash11(n: f32) -> f32 {
        var p = fract(n * 0.1031);
        p *= p + 33.33;
        p *= p + p;
        return fract(p);
    }
    fn hash21(p: vec2f) -> f32 {
        return hash11(p.x + p.y * 157.0);
    }
    fn hash31(p: vec3f) -> f32 {
        return hash11(p.x + p.y * 157.0 + p.z * 113.0);
    }
    fn vnoise(p: vec2f) -> f32 {
        let i = floor(p);
        let f = fract(p);
        let u = f * f * (3.0 - 2.0 * f);
        return mix(mix(hash21(i), hash21(i + vec2f(1.0, 0.0)), u.x),
                   mix(hash21(i + vec2f(0.0, 1.0)), hash21(i + vec2f(1.0, 1.0)), u.x), u.y);
    }
    fn vnoiseD(p: vec2f) -> vec3f {
        let i = floor(p);
        let f = fract(p);
        let u = f * f * (3.0 - 2.0 * f);
        let du = 6.0 * f * (1.0 - f);
        let a = hash21(i);
        let b = hash21(i + vec2f(1.0, 0.0));
        let c = hash21(i + vec2f(0.0, 1.0));
        let d = hash21(i + vec2f(1.0, 1.0));
        let k = a - b - c + d;
        return vec3f(a + (b - a) * u.x + (c - a) * u.y + k * u.x * u.y,
                     du.x * ((b - a) + k * u.y),
                     du.y * ((c - a) + k * u.x));
    }
    fn vnoise3D(p: vec3f) -> vec2f {
        let i = floor(p);
        let f = fract(p);
        let u = f * f * (3.0 - 2.0 * f);
        let du = 6.0 * f.xy * (1.0 - f.xy);
        let a0 = hash31(i);
        let b0 = hash31(i + vec3f(1.0, 0.0, 0.0));
        let c0 = hash31(i + vec3f(0.0, 1.0, 0.0));
        let d0 = hash31(i + vec3f(1.0, 1.0, 0.0));
        let a1 = hash31(i + vec3f(0.0, 0.0, 1.0));
        let b1 = hash31(i + vec3f(1.0, 0.0, 1.0));
        let c1 = hash31(i + vec3f(0.0, 1.0, 1.0));
        let d1 = hash31(i + vec3f(1.0, 1.0, 1.0));
        let k0 = a0 - b0 - c0 + d0;
        let k1 = a1 - b1 - c1 + d1;
        let g0 = vec2f(du.x * ((b0 - a0) + k0 * u.y), du.y * ((c0 - a0) + k0 * u.x));
        let g1 = vec2f(du.x * ((b1 - a1) + k1 * u.y), du.y * ((c1 - a1) + k1 * u.x));
        return mix(g0, g1, u.z);
    }
    fn vnoise3(p: vec3f) -> f32 {
        let i = floor(p);
        let f = fract(p);
        let u = f * f * (3.0 - 2.0 * f);
        let a = mix(mix(hash31(i), hash31(i + vec3f(1.0, 0.0, 0.0)), u.x),
                    mix(hash31(i + vec3f(0.0, 1.0, 0.0)), hash31(i + vec3f(1.0, 1.0, 0.0)), u.x), u.y);
        let b = mix(mix(hash31(i + vec3f(0.0, 0.0, 1.0)), hash31(i + vec3f(1.0, 0.0, 1.0)), u.x),
                    mix(hash31(i + vec3f(0.0, 1.0, 1.0)), hash31(i + vec3f(1.0, 1.0, 1.0)), u.x), u.y);
        return mix(a, b, u.z);
    }
    fn curl(p: vec2f, t: f32, w: f32) -> vec2f {
        var g = 0.8 * vnoiseD(p * 0.8 + vec2f(t * 0.31 + w * 0.9, -t * 0.17 + w * 0.5)).yz;
        g += 0.45 * 1.7 * vnoiseD(p * 1.7 + vec2f(-t * 0.23 - w * 0.7, t * 0.41 + w * 0.8) + 7.3).yz;
        g += (0.1 + 0.24 * frame.treble * params.react * params.detail) * 3.6
               * vnoiseD(p * 3.6 + vec2f(t * 0.5 + w * 1.1, t * 0.3 - w * 0.6) + 19.1).yz;
        return vec2f(g.y, -g.x);
    }
    fn strands(p: vec2f, t: f32, w: f32) -> vec2f {
        let a = 0.5 + 0.9 * sin(w * 0.45);
        let ca = cos(a);
        let sa = sin(a);
        let q = vec2f(p.x * ca + p.y * sa, -p.x * sa + p.y * ca);
        let n = vnoiseD(vec2f(q.x * 0.38 + t * 0.1 - w * 0.35, q.y * 2.3 + 3.1 + w * 0.25));
        let gx = 0.38 * n.y;
        let gy = 2.3 * n.z;
        let g = vec2f(gx * ca - gy * sa, gx * sa + gy * ca);
        return vec2f(g.y, -g.x);
    }
    fn ripples(p: vec2f, tf: f32) -> vec2f {
        let g = 6.5 * vnoise3D(vec3f(p * 6.5, tf));
        return vec2f(g.y, -g.x);
    }
    fn beatRand(id: f32, k: u32) -> f32 {
        var x = u32(max(id, 0.0)) * 4u + k;
        x = x * 747796405u + 2891336453u;
        x = ((x >> ((x >> 28u) + 4u)) ^ x) * 277803737u;
        x = (x >> 22u) ^ x;
        return f32(x) / 4294967295.0;
    }
    struct Beat { u: vec2f, dir: vec2f, h: f32 }
    fn beatDraw(id: f32) -> Beat {
        let u = vec2f(0.15) + 0.7 * vec2f(beatRand(id, 0u), beatRand(id, 1u));
        let a = beatRand(id, 3u) * 6.2831853;
        return Beat(u, vec2f(cos(a), sin(a)), beatRand(id, 2u));
    }
    fn beatTag(id: f32) -> f32 {
        return (id - 256.0 * floor(id / 256.0) + 0.5) / 256.0;
    }
    fn beatInfo(id: f32) -> Beat {
        let slot = id - 4.0 * floor(id / 4.0);
        let A = cornerPatch(27.0 + 2.0 * slot);
        let B = cornerPatch(28.0 + 2.0 * slot);
        if (abs(B.b - beatTag(id)) < 0.001) { return Beat(A.xy, B.xy * 2.0 - 1.0, A.z); }
        return beatDraw(id);
    }
    fn beatSpot(b: Beat, t: f32) -> vec2f {
        let c = chromaPoint(b.u) + b.dir * 0.15 * min(t, 3.0);
        return clamp(c, chromaPoint(vec2f(0.1)), chromaPoint(vec2f(0.9)));
    }
    fn kick(p: vec2f, j: f32, t0: f32, interval: f32, e: f32, b0: Beat) -> vec2f {
        let id = frame.beatCount - j;
        if (id < 1.0) { return vec2f(0.0); }
        let t = t0 + j * interval;
        let x = t / 0.22;
        let env = x * exp(1.0 - x) * (1.0 - smoothstep(2.6 * interval, 3.6 * interval, t));
        if (env < 0.01) { return vec2f(0.0); }
        var b = b0;
        if (j > 0.5) { b = beatInfo(id); }
        let r = p - beatSpot(b, t);
        let rr = dot(r, r);
        if (rr > 4.0) { return vec2f(0.0); }
        let h = b.h;
        let strength = (1.05 + 0.75 * h) * params.react * params.swirl * (0.5 + 0.7 * e);
        let spin = select(-1.0, 1.0, h > 0.5);
        let fall = exp(-rr / 0.4);
        let tangential = vec2f(-r.y, r.x) * spin * 2.4;
        let radial = r * 1.1;
        return (tangential + radial) * fall * env * strength;
    }
    fn puff(p: vec2f, t0: f32, e: f32, b0: Beat) -> f32 {
        if (frame.beatCount < 1.0 || t0 > 1.2) { return 0.0; }
        let r = p - beatSpot(b0, t0);
        let rr = dot(r, r);
        if (rr > 1.0) { return 0.0; }
        let h = b0.h;
        let amount = (0.7 + 0.6 * h) * params.react * params.swirl * (0.6 + 0.6 * e) * (0.6 + 0.8 * frame.bass);
        return amount * exp(-rr / 0.07) * exp(-t0 / 0.25) / 0.25;
    }
    fn source(p: vec2f, T: f32, w: f32) -> f32 {
        let q = p * 2.1 + vec2f(w * 0.6, -T * 0.08 + w * 0.3);
        let a = vnoise3(vec3f(q, T * 0.09 + w * 0.3));
        if (a < 0.1538) { return 0.0; }
        let n = 0.65 * a + 0.35 * vnoise3(vec3f(q * 2.3 + 4.0, T * 0.17 + w * 0.5));
        return smoothstep(0.45, 0.75, n);
    }
    fn halftone(a: f32, off: vec2f, s: f32, n2: f32) -> f32 {
        let sq = params.square > 0.5;
        let dist = select(length(off), max(abs(off.x), abs(off.y)), sq);
        let rmax = s * select(0.72, 0.52, sq);
        let cap = s * select(0.65, 0.5, sq);
        let k = sqrt(clamp(a, 0.0, 1.0)) * rmax / cap;
        let k2 = k * k;
        var r = cap * k / sqrt(sqrt(sqrt(1.0 + k2 * k2 * k2 * k2)));
        let rmin = s * select(0.17, 0.15, sq);
        if (r < rmin) {
            let amin = (rmin / rmax) * (rmin / rmax);
            r = select(0.0, rmin, n2 < a / amin);
        }
        return clamp(r - dist + 0.5, 0.0, 1.0) * min(2.0 * r, 1.0);
    }
    fn lum(c: vec3f) -> f32 {
        return dot(c, vec3f(0.2126, 0.7152, 0.0722));
    }
    fn seen(a: vec3f, b: vec3f) -> f32 {
        let dl = lum(a) - lum(b);
        return abs(dl) + 0.25 * length(a - b - vec3f(dl));
    }
    fn lift(c: vec3f) -> vec3f {
        let l = max(lum(c), 1e-3);
        let mx = max(c.r, max(c.g, c.b));
        return c * mix(clamp(0.32 / l, 1.0, 1.0 / max(mx, 1e-3)), 1.0, smoothstep(0.16, 0.32, l));
    }
    fn coverAt(u: vec2f) -> vec3f {
        return textureSampleLevel(chromaCoverTexture, chromaSampler, vec2f(u.x, 1.0 - u.y), 0.0).rgb;
    }
    fn coverSpot(k: f32) -> vec3f {
        let ang = k * 2.3999632 + 0.7;
        let c = 0.5 + vec2f(cos(ang), sin(ang)) * (0.12 + 0.3 * fract(k * 0.618034 + 0.2));
        let o = 3.0 / 256.0;
        return 0.25 * (coverAt(c + vec2f(o, o)) + coverAt(c + vec2f(-o, o)) + coverAt(c + vec2f(o, -o)) + coverAt(c - vec2f(o, o)));
    }
    fn vivid(c: vec3f, a: vec3f, b: vec3f, d: vec3f) -> f32 {
        let mx = max(c.r, max(c.g, c.b));
        let sat = (mx - min(c.r, min(c.g, c.b))) / max(mx, 1e-3);
        let apart = min(seen(c, a), min(seen(c, b), seen(c, d)));
        return sat * smoothstep(0.12, 0.45, mx) * smoothstep(0.08, 0.3, apart);
    }
    struct Best { c: vec3f, s: f32 }
    fn better(bst: Best, c: vec3f, a: vec3f, b: vec3f, d: vec3f) -> Best {
        let sc = vivid(c, a, b, d);
        if (sc > bst.s) { return Best(c, sc); }
        return bst;
    }
    fn pickColour(a: vec3f, b: vec3f, d: vec3f, fallback: vec3f) -> vec3f {
        var bst = Best(fallback, 0.12);
        bst = better(bst, coverSpot(0.0), a, b, d);
        bst = better(bst, coverSpot(1.0), a, b, d);
        bst = better(bst, coverSpot(2.0), a, b, d);
        bst = better(bst, coverSpot(3.0), a, b, d);
        bst = better(bst, coverSpot(4.0), a, b, d);
        bst = better(bst, coverSpot(5.0), a, b, d);
        bst = better(bst, coverSpot(6.0), a, b, d);
        bst = better(bst, coverSpot(7.0), a, b, d);
        bst = better(bst, coverSpot(8.0), a, b, d);
        bst = better(bst, coverSpot(9.0), a, b, d);
        return bst.c;
    }
    fn apart(c: vec3f, bg: vec3f) -> vec3f {
        let need = 0.3 - seen(c, bg);
        if (need <= 0.0) { return c; }
        if (lum(bg) < 0.45) {
            return c + (vec3f(1.0) - c) * clamp(need / max(1.0 - lum(c), 0.05), 0.0, 0.85);
        }
        return c * (1.0 - clamp(need / max(lum(c), 0.05), 0.0, 0.85));
    }
    struct Five { bg: vec3f, s0: vec3f, s1: vec3f, s2: vec3f, s3: vec3f }
    fn coverColours(withCover: bool) -> Five {
        var a = lift(frame.color0.rgb);
        var b = lift(frame.color1.rgb);
        if (seen(a, b) < 0.06) { b = a; }
        let n = clamp(round(params.colors), 2.0, 4.0);
        var c = a;
        var d = b;
        if (n > 2.5 && withCover) { c = lift(pickColour(a, b, b, mix(a, vec3f(1.0), 0.4))); }
        if (n > 3.5 && withCover) { d = lift(pickColour(a, b, c, mix(b, vec3f(1.0), 0.4))); }
        var bg = frame.color2.rgb;
        var li = min(lum(a), lum(b));
        var sn = min(seen(bg, a), seen(bg, b));
        if (n > 2.5) { li = min(li, lum(c)); sn = min(sn, seen(bg, c)); }
        if (n > 3.5) { li = min(li, lum(d)); sn = min(sn, seen(bg, d)); }
        let lg = max(lum(bg), 1e-3);
        let weak = 1.0 - smoothstep(0.26, 0.38, sn);
        let goal = max(li - 0.42, li * 0.2);
        bg = mix(bg, bg * min(goal / lg, 1.0), weak);
        let lo = vec3f(0.07);
        let hi = vec3f(0.93);
        bg = clamp(bg, lo, hi);
        a = apart(a, bg);
        b = apart(b, bg);
        c = apart(c, bg);
        d = apart(d, bg);
        a = clamp(a, lo, hi);
        b = clamp(b, lo, hi);
        c = clamp(c, lo, hi);
        d = clamp(d, lo, hi);
        var f = Five(clamp(bg, lo, hi), a, b, a, b);
        if (n > 2.5) { f.s2 = c; f.s3 = a; }
        if (n > 3.5) { f.s3 = d; }
        return f;
    }
    fn hueField(p: vec2f, w: f32) -> f32 {
        let n = vnoise(p * 0.65 + vec2f(w * 0.7, -w * 0.45) + 31.0);
        return clamp((n - 0.2) / 0.6, 0.0, 1.0) * 3.0;
    }
    const MEM_G: f32 = 0.024;
    struct Pal { bg: vec3f, s0: vec3f, s1: vec3f, s2: vec3f, s3: vec3f, o0: vec3f, o1: vec3f, o2: vec3f, flat: f32, r2: f32, dsum: vec3f }
    fn segO(bg: vec3f, a: vec3f, b: vec3f, rdir: vec3f) -> vec3f {
        var n = cross(a - bg, b - bg);
        if (dot(n, n) > 1e-12) {
            n = normalize(n);
            return select(n, -n, dot(n, rdir) < 0.0);
        }
        let d = a - bg;
        return normalize(rdir - d * (dot(rdir, d) / max(dot(d, d), 1e-4)) + vec3f(1e-5));
    }
    fn palRef(f: Five) -> vec3f {
        let da = f.s0 - f.bg;
        let dn = normalize(da + vec3f(1e-5));
        var rdir = cross(dn, vec3f(1.0, 0.0, 0.0));
        let rb = cross(dn, vec3f(0.0, 1.0, 0.0));
        let rc = cross(dn, vec3f(0.0, 0.0, 1.0));
        if (dot(rb, rb) > dot(rdir, rdir)) { rdir = rb; }
        if (dot(rc, rc) > dot(rdir, rdir)) { rdir = rc; }
        let n2 = cross(f.s2 - f.bg, f.s3 - f.bg);
        if (dot(n2, n2) > 1e-3) { rdir = n2; }
        let n1 = cross(f.s1 - f.bg, f.s2 - f.bg);
        if (dot(n1, n1) > 1e-3) { rdir = n1; }
        let n0 = cross(da, f.s1 - f.bg);
        if (dot(n0, n0) > 1e-3) { rdir = n0; }
        return normalize(rdir) * 0.5 + vec3f(0.5);
    }
    fn palRefQ(f: Five) -> vec3f {
        return normalize(toHalf(palRef(f)) * 2.0 - 1.0);
    }
    fn makePal(f: Five, rdir: vec3f) -> Pal {
        let o0 = segO(f.bg, f.s0, f.s1, rdir);
        let o1 = segO(f.bg, f.s1, f.s2, o0);
        let o2 = segO(f.bg, f.s2, f.s3, o1);
        let flat = select(0.0, 1.0, length(o0 - o1) < 1e-4 && length(o1 - o2) < 1e-4);
        let dA = f.s0 - f.bg;
        let dB = f.s1 - f.bg;
        let dC = f.s2 - f.bg;
        let dD = f.s3 - f.bg;
        let r2 = 1.3 * max(max(dot(dA, dA), dot(dB, dB)), max(dot(dC, dC), dot(dD, dD))) + 0.002;
        return Pal(f.bg, f.s0, f.s1, f.s2, f.s3, o0, o1, o2, flat, r2, dA + dB + dC + dD);
    }
    fn inkAt(P: Pal, h: f32) -> vec3f {
        var c = mix(P.s0, P.s1, smoothstep(0.08, 0.92, h));
        c = mix(c, P.s2, smoothstep(1.08, 1.92, h));
        return mix(c, P.s3, smoothstep(2.08, 2.92, h));
    }
    fn sideAt(P: Pal, h: f32) -> vec3f {
        var o = mix(P.o0, P.o1, smoothstep(0.92, 1.08, h));
        o = mix(o, P.o2, smoothstep(1.92, 2.08, h));
        return normalize(o + vec3f(1e-6));
    }
    var<private> MP: Pal;
    var<private> WPREV: f32;
    var<private> LABELON: f32;
    var<private> LYRON: f32;
    var<private> TBOX: vec3f;
    var<private> LYRP: vec3f;
    var<private> WON: f32;
    var<private> WPROG: f32;
    var<private> WDIR: f32;
    var<private> WA: Pal;
    const WIPE_T: f32 = 1.5;
    fn waveFront(prog: f32) -> f32 {
        let far = max(max(length(chromaPoint(vec2f(0.0))), length(chromaPoint(vec2f(1.0, 0.0)))),
                      max(length(chromaPoint(vec2f(0.0, 1.0))), length(chromaPoint(vec2f(1.0)))));
        let e = 1.0 - (1.0 - prog) * (1.0 - prog);
        return mix(0.15, far + 0.45, 0.25 * prog + 0.75 * e);
    }
    fn wipeAhead(u: vec2f, prog: f32, seed: f32) -> f32 {
        let p = chromaPoint(u);
        let r = length(p);
        let dir = p / max(r, 1e-3);
        let wob = 0.34 * (vnoise(dir * 1.3 + vec2f(seed * 37.0, prog * 1.1)) - 0.5)
                + 0.16 * (vnoise(dir * 3.4 + vec2f(seed * 71.0 + 5.0, prog * 2.3)) - 0.5);
        return r + wob * min(r, 1.0) - waveFront(prog);
    }
    fn wipeW(u: vec2f, prog: f32, seed: f32) -> f32 {
        return 1.0 - smoothstep(-0.18, 0.12, wipeAhead(u, prog, seed));
    }
    fn wipeSide(PA: Pal, PB: Pal, h: f32, d: vec3f, w: f32) -> vec3f {
        let sA = select(sideAt(PA, h), PA.o0, PA.flat > 0.5);
        let sB = select(sideAt(PB, h), PB.o0, PB.flat > 0.5);
        let o = mix(sA, sB, w);
        return normalize(o - d * (dot(o, d) / max(dot(d, d), 1e-4)) + vec3f(1e-6));
    }
    fn decodeWipe(c: vec3f, u: vec2f, w: f32) -> vec2f {
        let h = hueField(chromaPoint(u), WPREV);
        let bg = mix(WA.bg, MP.bg, w);
        let d = mix(inkAt(WA, h), inkAt(MP, h), w) - bg;
        let o = wipeSide(WA, MP, h, d, w);
        let q = c - bg;
        let dd = dot(d, d);
        if (dd < 0.003) { return vec2f(0.0); }
        let m = dot(q, o) / MEM_G + 0.5;
        let cov = dot(q, d) / dd;
        let r = q - d * cov - o * ((m - 0.5) * MEM_G);
        if (cov < -0.25 || cov > 1.25 || m < -0.6 || m > 1.6 || dot(r, r) > 0.004) { return vec2f(0.0); }
        return vec2f(1.0, clamp(m, 0.0, 1.0));
    }
    fn labelBox(pxs: vec2f) -> vec2f {
        let res = frame.resolution;
        let g = max(2.0, floor(res.y / 420.0));
        let y0 = res.y * 0.835 - 7.0 * g;
        if (pxs.x > res.x - 12.0 * 6.0 * g && pxs.y > y0 - 2.0 * g && pxs.y < y0 + 9.0 * g) { return vec2f(y0 - 2.0 * g, y0 + 9.0 * g); }
        if (pxs.x < (12.0 * 6.0 + 8.0) * g && pxs.y > y0 - 11.0 * g && pxs.y < y0 + 9.0 * g) { return vec2f(y0 - 11.0 * g, y0 + 9.0 * g); }
        return vec2f(-1.0);
    }
    fn toHalf(c: vec3f) -> vec3f {
        let ulp = exp2(floor(log2(max(c, vec3f(1e-4)))) - 10.0);
        return round(c / ulp) * ulp;
    }
    fn approach(a: vec3f, b: vec3f, dt: f32) -> vec3f {
        let dv = b - a;
        let l = length(dv);
        if (l < 0.004) { return b; }
        return a + dv * (min(l, l * dt * 2.2 + dt * 0.3) / l);
    }
    fn decodeCore(c: vec3f, u: vec2f) -> vec2f {
        let pxs = u * frame.resolution;
        if (pxs.y < 3.0 && pxs.x < 85.0) { return vec2f(1.0, 0.0); }
        if (WON > 0.5) {
            let w = wipeW(u, WPROG, WDIR);
            if (w < 0.999) { return decodeWipe(c, u, w); }
        }
        let overlay = LYRON > 0.5 && inLyricsArea(chromaPoint(u));
        if (overlay) {
            let r = decodeMix(c, u);
            if (r.x > 0.5) { return r; }
        }
        let tol = select(0.004, 0.0002, overlay);
        let q = c - MP.bg;
        if (MP.flat > 0.5 && !overlay) {
            let m = dot(q, MP.o0) / MEM_G + 0.5;
            let qi = q - MP.o0 * ((m - 0.5) * MEM_G);
            if (m < -0.6 || m > 1.6 || dot(qi, qi) > MP.r2 || dot(qi, MP.dsum) < -0.02) { return vec2f(0.0); }
            return vec2f(1.0, clamp(m, 0.0, 1.0));
        }
        let h = hueField(chromaPoint(u), WPREV);
        let d = inkAt(MP, h) - MP.bg;
        let o = sideAt(MP, h);
        let cov = dot(q, d) / max(dot(d, d), 1e-4);
        let m = dot(q, o) / MEM_G + 0.5;
        let w = q - d * cov - o * (m - 0.5) * MEM_G;
        if (dot(d, d) < 0.003 || cov < -0.25 || cov > 1.25 || m < -0.6 || m > 1.6 || dot(w, w) > tol) { return vec2f(0.0); }
        return vec2f(1.0, clamp(m, 0.0, 1.0));
    }
    fn inLyricsArea(p: vec2f) -> bool {
        return abs(p.x) < TBOX.x && p.y < TBOX.y && p.y > TBOX.z;
    }
    fn decodeMix(c: vec3f, u: vec2f) -> vec2f {
        let h = hueField(chromaPoint(u), WPREV);
        let d = inkAt(MP, h) - MP.bg;
        let e = LYRP - MP.bg;
        let o = select(sideAt(MP, h), MP.o0, MP.flat > 0.5) * MEM_G;
        let q = c - MP.bg;
        let eo = cross(e, o);
        let det = dot(d, eo);
        let ld = length(d);
        let le = length(e);
        if (ld < 0.05 || le < 0.05 || abs(det) < 0.25 * ld * le * MEM_G) { return vec2f(0.0); }
        let a = dot(q, eo) / det;
        let b = dot(d, cross(q, o)) / det;
        let m = dot(d, cross(e, q)) / det;
        if (a < -0.15 || a > 1.15 || b < -0.15 || b > 1.15 || m < -1.1 || m > 1.1) { return vec2f(0.0); }
        return vec2f(1.0, clamp(m + 0.5, 0.0, 1.0));
    }
    fn decodeRGB(c: vec3f, u: vec2f) -> f32 {
        if (LABELON > 0.5) {
            let pxs = u * frame.resolution;
            let bx = labelBox(pxs);
            if (bx.x >= 0.0) {
                let res = frame.resolution;
                let ub = vec2f(u.x, (bx.x - 1.5) / res.y);
                let ut = vec2f(u.x, (bx.y + 1.5) / res.y);
                let db = decodeCore(chromaPrevious(ub).rgb, ub);
                let dtp = decodeCore(chromaPrevious(ut).rgb, ut);
                let k = clamp((pxs.y - bx.x) / max(bx.y - bx.x, 1.0), 0.0, 1.0);
                return mix(db.x * db.y, dtp.x * dtp.y, k);
            }
        }
        let d = decodeCore(c, u);
        if (d.x > 0.5) { return d.y; }
        let o = 6.0 / frame.resolution;
        var sum = 0.0;
        var n = 0.0;
        let u1 = u + vec2f(o.x, 0.0);
        let u2 = u - vec2f(o.x, 0.0);
        let u3 = u + vec2f(0.0, o.y);
        let u4 = u - vec2f(0.0, o.y);
        let d1 = decodeCore(chromaPrevious(u1).rgb, u1);
        let d2 = decodeCore(chromaPrevious(u2).rgb, u2);
        let d3 = decodeCore(chromaPrevious(u3).rgb, u3);
        let d4 = decodeCore(chromaPrevious(u4).rgb, u4);
        sum = d1.x * d1.y + d2.x * d2.y + d3.x * d3.y + d4.x * d4.y;
        n = d1.x + d2.x + d3.x + d4.x;
        return select(0.0, sum / n, n > 0.5);
    }
    fn fairRound(x: f32, n: f32) -> f32 {
        let ulp = bitcast<f32>(bitcast<u32>(max(abs(x), 1e-4)) & 0x7F800000u) * 0.0009765625;
        return x + (n - 0.5) * ulp;
    }
    fn readMem(u: vec2f) -> f32 {
        return decodeRGB(chromaPrevious(u).rgb, u);
    }
    fn cornerPatch(i: f32) -> vec3f {
        return chromaPrevious(vec2f(2.0 * i + 1.0, 1.0) / frame.resolution).rgb;
    }
    fn okFive(f: Five) -> bool {
        return min(min(dot(f.s0 - f.bg, f.s0 - f.bg), dot(f.s1 - f.bg, f.s1 - f.bg)), min(dot(f.s2 - f.bg, f.s2 - f.bg), dot(f.s3 - f.bg, f.s3 - f.bg))) > 0.003
            && all(f.bg > vec3f(0.03)) && all(f.bg < vec3f(0.97))
            && all(f.s0 < vec3f(0.97)) && all(f.s1 < vec3f(0.97)) && all(f.s2 < vec3f(0.97)) && all(f.s3 < vec3f(0.97));
    }
    fn breathPhase(dt: f32, t0: f32, interval: f32) -> f32 {
        let m = cornerPatch(0.0);
        var ph = 0.0;
        if (m.g < 0.001 && m.b > 0.999) { ph = clamp(m.r, 0.0, 1.0); }
        let rate = 0.25 / interval;
        ph = fract(ph + dt * rate);
        if (frame.beatCount > 0.0 && t0 < 0.8 * interval) {
            let err = fract(4.0 * (ph - t0 * rate) + 0.5) - 0.5;
            ph = fract(ph - 0.25 * err * min(1.0, dt * 2.5));
        }
        return ph;
    }
    struct Lyr { cov: f32, emit: f32, tint: f32, dots: f32, shade: f32, burst: f32, pull: vec2f }
    fn glyph(ch: i32) -> vec2u {
        switch (ch) {
            case 0: { return vec2u(0x84210u, 0x421Fu); }
            case 1: { return vec2u(0x8C544u, 0x1084u); }
            case 2: { return vec2u(0xF463Eu, 0x5251u); }
            case 3: { return vec2u(0x71084u, 0x108Eu); }
            case 4: { return vec2u(0x74610u, 0x422Eu); }
            case 5: { return vec2u(0x7C20Eu, 0x043Eu); }
            case 6: { return vec2u(0x74631u, 0x462Eu); }
            case 7: { return vec2u(0x8E6B3u, 0x4631u); }
            case 8: { return vec2u(0xFC21Eu, 0x4210u); }
            case 9: { return vec2u(0x8EEB5u, 0x4631u); }
            case 10: { return vec2u(0xF4631u, 0x463Eu); }
            case 11: { return vec2u(0xFC21Eu, 0x421Fu); }
            case 12: { return vec2u(0x7463Fu, 0x4631u); }
            case 13: { return vec2u(0xF463Eu, 0x463Eu); }
            case 14: { return vec2u(0x8C631u, 0x462Eu); }
            case 15: { return vec2u(0x8C631u, 0x4544u); }
            case 16: { return vec2u(0x8C63Fu, 0x4631u); }
            case 17: { return vec2u(0x03180u, 0x3180u); }
            default: { return vec2u(0u, 0u); }
        }
    }
    fn glyphOn(ch: i32, col: i32, row: i32) -> bool {
        let g = glyph(ch);
        var bits = g.x;
        var r = row;
        if (row >= 4) { bits = g.y; r = row - 4; }
        let nrows = select(4, 3, row >= 4);
        let shift = u32((nrows - 1 - r) * 5 + (4 - col));
        return ((bits >> shift) & 1u) == 1u;
    }
    fn labelText(t: i32) -> vec4u {
        switch (t) {
            case 0: { return vec4u(0x0A418820u, 0x3FFF9CDFu, 0x3FFFFFFFu, 0x3FFFFFFFu); }
            case 1: { return vec4u(0x0A418820u, 0x3FF420DFu, 0x3FFFFFFFu, 0x3FFFFFFFu); }
            case 2: { return vec4u(0x3E2300C4u, 0x3F15A8C9u, 0x3FFFFFFFu, 0x3FFFFFFFu); }
            case 3: { return vec4u(0x3E97340Cu, 0x3E25BCC4u, 0x3FFFFFFFu, 0x3FFFFFFFu); }
            default: { return vec4u(0x20431CC9u, 0x3FF5A4C2u, 0x3FFFFFFFu, 0x3FFFFFFFu); }
        }
    }
    fn labelLen(t: i32) -> f32 {
        switch (t) {
            case 0: { return 9.0; }
            case 1: { return 10.0; }
            case 2: { return 11.0; }
            case 3: { return 11.0; }
            default: { return 10.0; }
        }
    }
    fn labelChar(t: i32, i: i32) -> i32 {
        let w = labelText(t);
        var v = w.x;
        if (i >= 6) { v = w.y; }
        if (i >= 12) { v = w.z; }
        if (i >= 18) { v = w.w; }
        return i32((v >> u32((i % 6) * 5)) & 31u);
    }
    fn labelDots(px: vec2f, t: i32, x0: f32, y0: f32, g: f32) -> f32 {
        let n = labelLen(t);
        let lp = (px - vec2f(x0, y0)) / g;
        if (lp.x < 0.0 || lp.x >= n * 6.0 || lp.y < 0.0 || lp.y >= 7.0) { return 0.0; }
        let ci = i32(floor(lp.x / 6.0));
        let col = i32(floor(lp.x)) - ci * 6;
        let row = 6 - i32(floor(lp.y));
        if (col > 4) { return 0.0; }
        let ch = labelChar(t, ci);
        if (ch > 17 || !glyphOn(ch, col, row)) { return 0.0; }
        let d = length(fract(lp) - 0.5) * g;
        return clamp(0.46 * g - d + 0.5, 0.0, 1.0);
    }
    fn labelsDots(px: vec2f) -> f32 {
        let res = frame.resolution;
        let g = max(2.0, floor(res.y / 420.0));
        let y0 = res.y * 0.835 - 7.0 * g;
        let tl = select(1, 0, params.lyrics > 0.5);
        let a = labelDots(px, tl, res.x - labelLen(tl) * 6.0 * g - 6.0 * g, y0, g);
        let b = labelDots(px, 2, 6.0 * g, y0, g);
        let c = labelDots(px, select(4, 3, params.cover > 0.5), 6.0 * g, y0 - 9.0 * g, g);
        return max(a, max(b, c));
    }
    fn lyricFit(c: vec3f, f: Five) -> f32 {
        let readable = smoothstep(0.28, 0.6, abs(lum(c) - lum(f.bg)));
        let d0 = min(min(seen(c, f.s0), seen(c, f.s1)), min(seen(c, f.s2), seen(c, f.s3)));
        let dl0 = abs(lum(c) - lum(f.s0));
        let chroma = min(min(length(c - f.s0), length(c - f.s1)), min(length(c - f.s2), length(c - f.s3)));
        let distinct = smoothstep(0.12, 0.4, max(d0, 0.5 * chroma + 0.5 * dl0));
        let mx = max(c.r, max(c.g, c.b));
        let sat = (mx - min(c.r, min(c.g, c.b))) / max(mx, 1e-3);
        return readable * distinct * (0.65 + 0.35 * sat);
    }
    fn betterLyric(bst: Best, c: vec3f, f: Five, bonus: f32) -> Best {
        let sc = lyricFit(c, f) * bonus;
        if (sc > bst.s) { return Best(c, sc); }
        return bst;
    }
    fn pickLyric(f: Five, withCover: bool) -> vec3f {
        var b = Best(vec3f(0.96, 0.95, 0.92), lyricFit(vec3f(0.96, 0.95, 0.92), f));
        b = betterLyric(b, vec3f(1.0, 0.78, 0.3), f, 1.0);
        b = betterLyric(b, vec3f(1.0, 0.47, 0.42), f, 1.0);
        b = betterLyric(b, vec3f(0.45, 0.86, 1.0), f, 1.0);
        b = betterLyric(b, vec3f(0.72, 1.0, 0.45), f, 1.0);
        b = betterLyric(b, vec3f(0.9, 0.55, 1.0), f, 1.0);
        b = betterLyric(b, vec3f(0.06, 0.06, 0.07), f, 1.0);
        if (withCover) {
            b = betterLyric(b, lift(frame.color0.rgb), f, 1.15);
            b = betterLyric(b, lift(frame.color1.rgb), f, 1.15);
            b = betterLyric(b, lift(coverSpot(0.0)), f, 1.15);
            b = betterLyric(b, lift(coverSpot(1.0)), f, 1.15);
            b = betterLyric(b, lift(coverSpot(2.0)), f, 1.15);
            b = betterLyric(b, lift(coverSpot(3.0)), f, 1.15);
            b = betterLyric(b, lift(coverSpot(4.0)), f, 1.15);
            b = betterLyric(b, lift(coverSpot(5.0)), f, 1.15);
            b = betterLyric(b, lift(coverSpot(6.0)), f, 1.15);
            b = betterLyric(b, lift(coverSpot(7.0)), f, 1.15);
            b = betterLyric(b, lift(coverSpot(8.0)), f, 1.15);
            b = betterLyric(b, lift(coverSpot(9.0)), f, 1.15);
        }
        return clamp(b.c, vec3f(0.03), vec3f(0.97));
    }
    fn spring(t: f32) -> f32 {
        let x = max(t, 0.0);
        let w = 10.0;
        let z = 0.65;
        let wd = w * sqrt(1.0 - z * z);
        return 1.0 - exp(-z * w * x) * (cos(wd * x) + (z * w / wd) * sin(wd * x));
    }
    fn rowLocal(pc: vec2f, w: f32, h: f32, y0: f32) -> vec2f {
        return vec2f(pc.x / h + 0.5 * w, (pc.y - y0) / h);
    }
    fn inRow(l: vec2f, w: f32) -> bool {
        return l.x >= 0.0 && l.x < w && l.y >= 0.0 && l.y <= 1.0;
    }
    fn rowValue(row: i32, l: vec2f) -> vec2f {
        let pos = frame.position;
        let wi = chromaLyricWordAt(row, l.x);
        let c = chromaLyric(l, row);
        if (wi < 0) { return vec2f(c * 0.4, 0.0); }
        let wd = chromaLyricWord(row, wi);
        let timed = frame.lyricsTiming > 0.5;
        let sung = select(1.0, chromaLyricSung(row, wi), timed);
        let tw = pos - wd.z;
        let singing = smoothstep(-0.05, 0.05, tw) * (1.0 - smoothstep(wd.w, wd.w + 0.35, pos));
        let xs = mix(wd.x, wd.y, sung);
        let lit = select(1.0, smoothstep(xs + 0.12, xs - 0.12, l.x), timed);
        let pop = 0.2 * exp(-max(tw, 0.0) * 5.0) * step(0.0, tw);
        return vec2f(c * (0.5 + 0.5 * lit) * (1.0 + pop), c * singing);
    }
    const LY_HMAX: f32 = 0.3;
    const LY_WIDE: f32 = 1.8;
    const LY_TALL: f32 = 0.78;
    fn wordStart(row: i32, i: i32) -> f32 { return chromaLyricWord(row, i).x; }
    fn wordEnd(row: i32, i: i32) -> f32 { return chromaLyricWord(row, i).y; }
    fn layoutLine(row: i32, fr: f32) -> vec4f {
        let L = frame.lyricLines[row];
        let n = min(i32(L.w), 24);
        if (n < 2 || L.z <= 0.0) { return vec4f(24.0 / 32.0, 24.0 / 32.0, L.z / 64.0, 1.0); }
        let total = L.z;
        let last = wordEnd(row, n - 1);
        var bestH = min(LY_HMAX * fr, LY_WIDE * fr / max(last, 0.1));
        var k1 = 24;
        var k2 = 24;
        var w2 = 1e9;
        var b2 = 1;
        for (var k = 1; k < n; k++) {
            let w = max(wordEnd(row, k - 1), last - wordStart(row, k));
            if (w < w2) { w2 = w; b2 = k; }
        }
        let h2 = min(min(LY_HMAX * fr, LY_WIDE * fr / max(w2, 0.1)), LY_TALL * fr / 2.05);
        if (h2 > bestH * 1.08) { bestH = h2; k1 = b2; }
        if (n >= 3) {
            var w3 = 1e9;
            var c1 = 1;
            var c2 = 2;
            for (var i = 1; i < n - 1; i++) {
                let wa = wordEnd(row, i - 1);
                let si = wordStart(row, i);
                for (var j = i + 1; j < n; j++) {
                    let w = max(max(wa, wordEnd(row, j - 1) - si), last - wordStart(row, j));
                    if (w < w3) { w3 = w; c1 = i; c2 = j; }
                }
            }
            let h3 = min(min(LY_HMAX * fr, LY_WIDE * fr / max(w3, 0.1)), LY_TALL * fr / 3.1);
            if (h3 > bestH * 1.08) { bestH = h3; k1 = c1; k2 = c2; }
        }
        return vec4f(f32(k1) / 32.0, f32(k2) / 32.0, total / 64.0, 1.0);
    }
    struct Shp { a1: f32, a2: f32, e0: f32, e1: f32, e2: f32, n: f32, w: f32, h: f32, bh: f32, mw: f32 }
    fn lineGeometry(row: i32, k1i: i32, k2i: i32) -> Shp {
        let L = frame.lyricLines[row];
        let nw = min(i32(L.w), 24);
        let k1 = max(k1i, 1);
        let k2 = max(k2i, k1 + 1);
        var sh = Shp(0.0, 0.0, L.z, L.z, L.z, 1.0, L.z, 0.0, 0.0, L.z);
        if (nw >= 1) { sh.e0 = wordEnd(row, nw - 1); }
        if (k1 < nw) {
            sh.n = 2.0;
            sh.e0 = wordEnd(row, k1 - 1);
            sh.a1 = wordStart(row, k1);
            sh.e1 = wordEnd(row, nw - 1);
            if (k2 < nw) {
                sh.n = 3.0;
                sh.e1 = wordEnd(row, k2 - 1);
                sh.a2 = wordStart(row, k2);
                sh.e2 = wordEnd(row, nw - 1);
            }
        }
        return sh;
    }
    fn packShapeA(sh: Shp) -> vec3f { return vec3f(sh.e0, sh.a1, sh.e1) / 64.0; }
    fn packShapeB(sh: Shp, nw: f32) -> vec3f { return vec3f(sh.a2 / 64.0, sh.e2 / 64.0, (sh.n * 32.0 + nw) / 128.0); }
    fn unpackShape(A: vec3f, B: vec3f, row: i32) -> Shp {
        let L = frame.lyricLines[row];
        let code = round(B.z * 128.0);
        let n = floor(code / 32.0);
        let nw = code - n * 32.0;
        var sh = Shp(A.y * 64.0, B.x * 64.0, A.x * 64.0, A.z * 64.0, B.y * 64.0, n, 0.0, 0.0, 0.0, 0.0);
        let last = select(select(sh.e0, sh.e1, n > 1.5), sh.e2, n > 2.5);
        let nwL = min(L.w, 24.0);
        if (n >= 0.5 && abs(nw - nwL) < 0.5 && nwL >= 1.0 && abs(last - wordEnd(row, i32(nwL) - 1)) < 0.06) { sh.w = 1.0; }
        return sh;
    }
    fn finishShape(shIn: Shp, row: i32, fr: f32) -> Shp {
        var sh = shIn;
        sh.w = frame.lyricLines[row].z;
        sh.mw = max(sh.e0, max(select(0.0, sh.e1 - sh.a1, sh.n > 1.5), select(0.0, sh.e2 - sh.a2, sh.n > 2.5)));
        sh.h = min(min(LY_HMAX * fr, LY_WIDE * fr / max(sh.mw, 0.1)), LY_TALL * fr / (1.05 * sh.n - 0.05));
        sh.bh = sh.h * (1.05 * sh.n - 0.05);
        return sh;
    }
    fn blockShape(row: i32, fr: f32) -> Shp {
        let pr = 14.0 + 2.0 * f32(row);
        var sh = unpackShape(cornerPatch(pr), cornerPatch(pr + 1.0), row);
        if (sh.w < 0.5 && row < 3) { sh = unpackShape(cornerPatch(pr + 2.0), cornerPatch(pr + 3.0), row); }
        if (sh.w < 0.5) {
            let L = frame.lyricLines[row];
            let nw = min(i32(L.w), 24);
            sh = lineGeometry(row, select(24, (nw + 1) / 2, nw >= 4 && L.z > 7.0), 24);
        }
        return finishShape(sh, row, fr);
    }
    fn textBox(fr: f32) -> vec3f {
        let s0 = blockShape(0, fr);
        let s1 = blockShape(1, fr);
        let s2 = blockShape(2, fr);
        let s3 = blockShape(3, fr);
        let yC = 0.1 * fr;
        let SN = 0.6;
        let gap = 0.07 * fr;
        let m = 0.2;
        let hw = 0.5 * max(max(s0.mw * s0.h, s1.mw * s1.h), max(s2.mw * s2.h, s3.mw * s3.h));
        let top = yC + max(0.5 * max(s1.bh, s2.bh), 0.5 * s0.bh + gap + s0.bh * SN);
        let bottom = min(yC - 0.5 * s1.bh - gap - s2.bh * SN - gap - s3.bh * SN, yC - 0.5 * s0.bh);
        return vec3f(hw + m, top + m, bottom - m);
    }
    fn nearRow(l: vec2f, w: f32) -> bool {
        return l.x >= -0.15 && l.x < w + 0.15 && l.y >= -0.15 && l.y <= 1.15;
    }
    fn blockLocal(pc: vec2f, sh: Shp, cy: f32, h: f32) -> vec4f {
        let top = cy + 0.5 * h * (1.05 * sh.n - 0.05);
        let j = clamp(floor((top - pc.y + 0.025 * h) / (1.05 * h)), 0.0, sh.n - 1.0);
        var st = 0.0;
        var en = sh.e0;
        if (j > 0.5) { st = sh.a1; en = sh.e1; }
        if (j > 1.5) { st = sh.a2; en = sh.e2; }
        let rw = en - st;
        let l = rowLocal(pc, rw, h, top - j * 1.05 * h - h);
        return vec4f(l.x + st, l.y, select(0.0, 1.0, inRow(l, rw)), select(0.0, 1.0, nearRow(l, rw)));
    }
    fn glyphEdge(row: i32, l: vec2f, h: f32) -> f32 {
        let r = 3.2 / max(h * 0.5 * min(frame.resolution.x, frame.resolution.y), 1.0);
        let d = 0.7071 * r;
        var m = max(max(chromaLyric(l + vec2f(r, 0.0), row), chromaLyric(l - vec2f(r, 0.0), row)),
                    max(chromaLyric(l + vec2f(0.0, r), row), chromaLyric(l - vec2f(0.0, r), row)));
        m = max(m, max(max(chromaLyric(l + vec2f(d, d), row), chromaLyric(l - vec2f(d, d), row)),
                       max(chromaLyric(l + vec2f(d, -d), row), chromaLyric(l + vec2f(-d, d), row))));
        let r2 = 0.5 * r;
        let d2 = 0.5 * d;
        m = max(m, max(max(chromaLyric(l + vec2f(r2, 0.0), row), chromaLyric(l - vec2f(r2, 0.0), row)),
                       max(chromaLyric(l + vec2f(0.0, r2), row), chromaLyric(l - vec2f(0.0, r2), row))));
        m = max(m, max(max(chromaLyric(l + vec2f(d2, d2), row), chromaLyric(l - vec2f(d2, d2), row)),
                       max(chromaLyric(l + vec2f(d2, -d2), row), chromaLyric(l + vec2f(-d2, d2), row))));
        return smoothstep(0.12, 0.5, max(m, chromaLyric(l, row)));
    }
    fn dissolveRow(row: i32, sh: Shp, pc: vec2f, pq: vec2f, cy: f32, h: f32, age: f32) -> vec3f {
        if (age > 0.35) { return vec3f(0.0, 0.0, 1.0); }
        let bhh = 0.5 * h * (1.05 * sh.n - 0.05);
        if (abs(pq.x) > 0.5 * sh.mw * h + 0.05 || abs(pq.y - cy) > bhh + 0.05) { return vec3f(0.0, 0.0, 1.0); }
        var v = 0.0;
        let l = blockLocal(pc, sh, cy, h);
        if (l.z > 0.5) { v = chromaLyric(l.xy, row) * (1.0 - smoothstep(0.0, 0.2, age)); }
        var burst = 0.0;
        let lp = blockLocal(pq, sh, cy, h);
        if (lp.z > 0.5) { burst = chromaLyric(lp.xy, row) * (1.0 - smoothstep(0.18, 0.32, age)); }
        return vec3f(v, burst, smoothstep(0.0, 0.12, age));
    }
    fn liveRow(row: i32, sh: Shp, pc: vec2f, pq: vec2f, cy: f32, h: f32, bright: f32, fill: bool) -> vec3f {
        if (abs(pq.x) > (0.5 * sh.mw + 0.25) * h || abs(pq.y - cy) > (0.5 * (1.05 * sh.n - 0.05) + 0.25) * h) { return vec3f(0.0); }
        let le = blockLocal(pq, sh, cy, h);
        var edge = 0.0;
        if (le.w > 0.5) { edge = glyphEdge(row, le.xy, h); }
        let l = blockLocal(pc, sh, cy, h);
        if (l.z < 0.5) { return vec3f(0.0, edge, 0.0); }
        if (fill) {
            let rv = rowValue(row, l.xy);
            return vec3f(min(rv.x, 1.0) * bright, edge, rv.y);
        }
        return vec3f(chromaLyric(l.xy, row) * bright, edge, 0.0);
    }
    struct Form { v: f32, tint: f32, pull: vec2f }
    fn assembleRow(row: i32, sh: Shp, pc: vec2f, pq: vec2f, cy: f32, h: f32, age: f32) -> Form {
        var f = Form(0.0, 0.0, vec2f(0.0));
        let p = clamp(age / 0.9, 0.0, 1.0);
        let hw = 0.5 * sh.mw * h;
        let bhh = 0.5 * h * (1.05 * sh.n - 0.05);
        let q = pq - vec2f(0.0, cy);
        let nearest = clamp(q, -vec2f(hw, bhh), vec2f(hw, bhh));
        let dist = length(q - nearest);
        if (dist > 0.4) { return f; }
        f.pull = -(q - nearest) / max(dist, 1e-3) * (1.0 - smoothstep(0.0, 0.4, dist)) * step(1e-3, dist)
                 * (1.0 - smoothstep(0.5, 1.0, p)) * 0.35;
        let l = blockLocal(pc, sh, cy, h);
        if (l.z < 0.5) { return f; }
        let c = chromaLyric(l.xy, row);
        if (c < 0.02) { return f; }
        let o = 0.07;
        let inner = min(min(chromaLyric(l.xy + vec2f(o, 0.0), row), chromaLyric(l.xy - vec2f(o, 0.0), row)),
                        min(chromaLyric(l.xy + vec2f(0.0, 1.3 * o), row), chromaLyric(l.xy - vec2f(0.0, 1.3 * o), row)));
        let deep = clamp(inner / max(c, 0.01), 0.0, 1.0);
        let r = hash21(floor(l.xy * vec2f(14.0, 10.0)) + vec2f(f32(row) * 3.1 + 11.0, 2.7));
        let thr = 0.02 + deep * 0.5 + r * 0.25;
        let shown = smoothstep(thr, thr + 0.15, p);
        f.v = c * 0.55 * shown;
        f.tint = 1.0 - smoothstep(thr + 0.08, thr + 0.4, p);
        return f;
    }
    fn lyricsLayer(px: vec2f, s: f32) -> Lyr {
        var out = Lyr(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, vec2f(0.0));
        let ready = frame.lyricsReady;
        if (ready <= 0.0) { return out; }
        let res = frame.resolution;
        let fr = max(frame.focusRadius, 0.35);
        let smoke = params.lyricsmoke > 0.5;
        let ts = max(s * 0.45, 2.5);
        let tcell = floor(px / ts);
        let tc = (tcell + 0.5) * ts;
        let pc = chromaPoint(tc / res);
        let pq = chromaPoint(px / res);
        if (abs(pq.x) > 1.35 * fr || pq.y > 1.35 * fr || pq.y < -1.6 * fr) { return out; }
        let pos = frame.position;
        let L0 = frame.lyricLines[0];
        let L1 = frame.lyricLines[1];
        let L2 = frame.lyricLines[2];
        let s0 = blockShape(0, fr);
        let s1 = blockShape(1, fr);
        let s2 = blockShape(2, fr);
        let s3 = blockShape(3, fr);
        let yC = 0.1 * fr;
        let SN = 0.6;
        let SA = 0.42;
        let gap = 0.07 * fr;
        var solid = 0.0;
        var edge = 0.0;
        var dv = 0.0;
        var tint = 0.0;
        var em = 0.0;
        var burst = 0.0;
        var pull = vec2f(0.0);
        var vis = 1.0;
        if (smoke) {
            let trig0 = min(L0.y + 0.5, L1.x);
            let trig1 = min(L1.y + 0.5, select(1e9, L2.x, L2.z > 0.0));
            let wave = (clamp(pq.x / max(0.5 * s1.mw * s1.h, 0.1), -1.0, 1.0) + 1.0) * 0.09;
            let g0 = select(1.0, spring(pos - trig0 - wave), s0.w > 0.0);
            let k1 = mix(SN, 1.0, g0);
            let y1 = mix(yC - 0.5 * s0.bh - gap - 0.5 * s1.bh * SN, yC, g0);
            if (s1.w > 0.0) {
                if (pos < trig1) {
                    let r = liveRow(1, s1, pc, pq, y1, s1.h * k1, 1.0, true);
                    solid = r.x; edge = r.y; em = r.z * 0.5;
                } else {
                    let d = dissolveRow(1, s1, pc, pq, y1, s1.h * k1, pos - trig1);
                    dv = d.x; burst = d.y; tint = d.z;
                }
            }
            let g1 = select(0.0, spring(pos - trig1 - wave), pos > trig1);
            let y2n = y1 - 0.5 * s1.bh * k1 - gap - 0.5 * s2.bh * SN;
            let k2 = mix(SN, 1.0, g1);
            let y2 = mix(y2n, yC, g1);
            if (s2.w > 0.0) {
                let age = pos - trig0;
                if (age < 0.9) {
                    let d = assembleRow(2, s2, pc, pq, y2, s2.h * k2, age);
                    if (d.v > dv) { dv = d.v; tint = d.tint; }
                    pull += d.pull;
                } else {
                    let r = liveRow(2, s2, pc, pq, y2, s2.h * k2, 0.55, false);
                    solid = max(solid, r.x); edge = max(edge, r.y * smoothstep(0.9, 1.1, age));
                }
            }
            if (pos > trig1 && L2.z > 0.0 && s3.w > 0.0) {
                let age = pos - trig1;
                let y3 = y2 - 0.5 * s2.bh * k2 - gap - 0.5 * s3.bh * SN;
                if (age < 0.9) {
                    let d = assembleRow(3, s3, pc, pq, y3, s3.h * SN, age);
                    if (d.v > dv) { dv = d.v; tint = d.tint; }
                    pull += d.pull;
                } else {
                    let r = liveRow(3, s3, pc, pq, y3, s3.h * SN, 0.55, false);
                    solid = max(solid, r.x); edge = max(edge, r.y * smoothstep(0.9, 1.1, age));
                }
            }
            if (s0.w > 0.0 && pos - trig0 < 0.35) {
                let d = dissolveRow(0, s0, pc, pq, yC, s0.h, pos - trig0);
                if (d.x > dv) { dv = d.x; tint = d.z; }
                burst = max(burst, d.y);
            }
        } else {
            let since = pos - L1.x;
            let mv = spring(since);
            let curA = 1.0 - smoothstep(L1.y + 0.6, L1.y + 1.8, pos);
            let preA = smoothstep(L2.x - 1.4, L2.x - 0.3, pos) * step(0.001, L2.z);
            vis = max(curA, preA);
            let yN = yC - 0.5 * s1.bh - gap - 0.5 * s2.bh * SN;
            let yN0 = yC - 0.5 * s0.bh - gap - 0.5 * s1.bh * SN;
            let yA = yN - 0.5 * s2.bh * SN - gap - 0.5 * s3.bh * SA;
            let yA0 = yC - 0.5 * s0.bh - gap - s1.bh * SN - gap - 0.5 * s2.bh * SA;
            if (s1.w > 0.0 && curA > 0.001) {
                let r = liveRow(1, s1, pc, pq, mix(yN0, yC, mv), s1.h * mix(SN, 1.0, mv), curA, true);
                solid = r.x; edge = r.y * curA; em = r.z * curA * 0.5;
            }
            if (s0.w > 0.0 && mv < 1.0) {
                let r = liveRow(0, s0, pc, pq, mix(yC, yC + 0.5 * s0.bh + gap + 0.5 * s0.bh * SN, mv), s0.h * mix(1.0, SN, mv), 1.0 - mv, false);
                solid = max(solid, r.x); edge = max(edge, r.y * (1.0 - mv));
            }
            if (s2.w > 0.0) {
                let r = liveRow(2, s2, pc, pq, mix(yA0, yN, mv), s2.h * mix(SA, SN, mv), 0.55 * vis, false);
                solid = max(solid, r.x); edge = max(edge, r.y * vis);
            }
            if (s3.w > 0.0) {
                let r = liveRow(3, s3, pc, pq, yA, s3.h * SA, 0.3 * mv * vis, false);
                solid = max(solid, r.x); edge = max(edge, r.y * mv * vis);
            }
        }
        let n2 = hash21(tcell + vec2f(17.0, 3.0));
        out.cov = halftone(solid * 1.3, px - tc, ts, n2) * ready;
        out.shade = edge * ready;
        out.dots = halftone(dv * 1.3, px - tc, ts, n2) * ready;
        out.tint = tint;
        out.emit = em * ready * 2.2;
        out.burst = burst * ready;
        out.pull = pull * ready;
        return out;
    }
    fn chroma(uv: vec2f) -> vec4f {
        let res = frame.resolution;
        let px = uv * res;
        let p = chromaPoint(uv);
        let react = params.react;
        let e = clamp(frame.energy * react, 0.0, 1.0);
        let dt = clamp(frame.deltaTime, 0.0, 0.05);
        let live = frame.playing;
        let T = frame.motion * 0.4 * params.speed;
        let cur = Five(cornerPatch(1.0), cornerPatch(2.0), cornerPatch(3.0), cornerPatch(4.0), cornerPatch(5.0));
        let haveCur = okFive(cur);
        var drawF = cur;
        if (!haveCur) {
            var quick = Five(BG, INK, INK, INK, INK);
            if (params.cover > 0.5) { quick = coverColours(false); }
            drawF = Five(toHalf(quick.bg), toHalf(quick.s0), toHalf(quick.s1), toHalf(quick.s2), toHalf(quick.s3));
        }
        let fp = cornerPatch(12.0);
        let fpOK = abs(fp.b - 0.75) < 0.01;
        let still = haveCur && fpOK && fp.g < 0.5;
        let rp = cornerPatch(35.0) * 2.0 - 1.0;
        var rdir = vec3f(0.0);
        if (still && dot(rp, rp) > 0.8) { rdir = normalize(rp); } else { rdir = palRefQ(drawF); }
        let P = makePal(drawF, rdir);
        MP = P;
        if (!still) {
            let old = Five(cornerPatch(6.0), cornerPatch(7.0), cornerPatch(8.0), cornerPatch(9.0), cornerPatch(10.0));
            let same = all(old.bg == drawF.bg) && all(old.s0 == drawF.s0) && all(old.s1 == drawF.s1) && all(old.s2 == drawF.s2) && all(old.s3 == drawF.s3);
            if (!same && okFive(old)) { MP = makePal(old, palRefQ(old)); }
        }
        WPREV = (frame.time - frame.deltaTime) * 0.15 * params.speed;
        let lbl = cornerPatch(13.0);
        LABELON = select(0.0, 1.0, abs(lbl.b - 0.7) < 0.06 && lbl.r > 0.0);
        LYRON = select(0.0, 1.0, params.lyrics > 0.5 && frame.lyricsReady > 0.0);
        if (LYRON > 0.5) {
            let tbp = cornerPatch(22.0);
            TBOX = vec3f(tbp.x * 2.0, tbp.y * 4.0 - 2.0, tbp.z * 4.0 - 2.0);
        }
        let lcp = cornerPatch(11.0);
        LYRP = select(vec3f(0.96, 0.95, 0.92), lcp, all(lcp > vec3f(0.02)) && all(lcp < vec3f(0.98)));
        let inPatch = px.y < 2.0 && px.x < 84.0;
        let sum26 = cornerPatch(26.0);
        var st24 = vec3f(0.0);
        var st25 = vec3f(0.0);
        if (sum26.b > 0.5) {
            st24 = cornerPatch(24.0);
            st25 = cornerPatch(25.0);
        }
        let A5 = Five(cornerPatch(36.0), cornerPatch(37.0), cornerPatch(38.0), cornerPatch(39.0), cornerPatch(40.0));
        let sweepAge = (1.0 - st25.r) * 4.0;
        let wipeOK = st25.r > 0.0 && params.gust > 0.5 && sweepAge < WIPE_T && okFive(A5);
        let wprog = clamp(sweepAge / WIPE_T, 0.0, 1.0);
        let wps = cornerPatch(41.0);
        WON = select(0.0, 1.0, wps.b > 0.5);
        var PA = P;
        if (wipeOK || WON > 0.5) { PA = makePal(A5, palRefQ(A5)); }
        WA = PA;
        WPROG = clamp((1.0 - wps.r) * 4.0 / WIPE_T, 0.0, 1.0);
        WDIR = wps.g;
        let pdt = dt * select(1.0, 5.0, wipeOK);
        if (inPatch && px.x >= 54.0) {
            let k = floor(px.x * 0.5);
            if (k > 40.5) { return vec4f(select(0.0, st25.r, wipeOK), st25.g, select(0.0, 1.0, wipeOK), 1.0); }
            if (k > 35.5) {
                var c = select(drawF.bg, A5.bg, wipeOK);
                if (k > 36.5) { c = select(drawF.s0, A5.s0, wipeOK); }
                if (k > 37.5) { c = select(drawF.s1, A5.s1, wipeOK); }
                if (k > 38.5) { c = select(drawF.s2, A5.s2, wipeOK); }
                if (k > 39.5) { c = select(drawF.s3, A5.s3, wipeOK); }
                return vec4f(c, 1.0);
            }
            if (k > 34.5) {
                return vec4f(palRef(drawF), 1.0);
            }
            let slot = floor((k - 27.0) * 0.5);
            let bc = frame.beatCount;
            let id = bc - (bc - slot - 4.0 * floor((bc - slot) / 4.0));
            if (id < 1.0) { return vec4f(0.0, 0.0, 0.0, 1.0); }
            let b = beatDraw(id);
            if (k - 27.0 - 2.0 * slot < 0.5) { return vec4f(b.u, b.h, 1.0); }
            return vec4f(b.dir * 0.5 + 0.5, beatTag(id), 1.0);
        }
        if (inPatch && px.x >= 46.0) {
            let st23 = cornerPatch(23.0);
            let o24 = cornerPatch(24.0);
            let o25 = cornerPatch(25.0);
            let L = 0.5 * frame.level + 0.5 * frame.bass;
            var slow = st23.r;
            var fast = st23.g;
            var ten = st23.b;
            if (slow <= 0.0 && fast <= 0.0) { slow = max(L, 0.45); fast = L; }
            var dFresh = max(o24.r - dt / 8.0, 0.0);
            var dS = o24.g;
            var snap = o24.b;
            if (live > 0.5) {
                slow += (L - slow) * (1.0 - exp(-dt / 10.0));
                fast += (L - fast) * (1.0 - exp(-dt / 0.6));
                snap += (L - snap) * (1.0 - exp(-dt / 0.2));
                let secN = clamp((fast - slow) / max(slow, 0.08), -1.0, 1.0);
                ten += (min(max(-secN, 0.0) * 2.0, 1.0) - ten) * (1.0 - exp(-dt / 3.0));
                let jump = (snap - slow) / max(slow, 0.08);
                if (jump > 0.45 && ten > 0.12 && o24.r < 0.25) {
                    dFresh = 1.0;
                    dS = clamp(ten * 2.5, 0.4, 1.0);
                    ten *= 0.3;
                }
            }
            let k = floor(px.x * 0.5);
            let rn = hash21(px + vec2f(fract(frame.time * 3.3) * 97.0, 5.0));
            if (k < 23.5) {
                return vec4f(fairRound(slow, rn), fairRound(fast, fract(rn * 7.1)), fairRound(ten, fract(rn * 3.7)), 1.0);
            }
            if (k < 24.5) { return vec4f(dFresh, dS, fairRound(snap, fract(rn * 5.3)), 1.0); }
            var sF = max(o25.r - dt / 4.0, 0.0);
            var ang = o25.g;
            let pos = frame.position;
            if (o25.b > 0.0 && pos < o25.b * 1024.0 - 2.0 && pos < 5.0) {
                sF = 1.0;
                ang = fract(sin(frame.time * 12.9898) * 43758.547);
            }
            if (k < 25.5) { return vec4f(sF, ang, clamp(pos / 1024.0, 0.0, 0.999), 1.0); }
            let secS = clamp((fast - slow) / max(slow, 0.08), -1.0, 1.0);
            return vec4f(secS * 0.5 + 0.5, ten, select(0.0, 1.0, dFresh > 0.0 || sF > 0.0), 1.0);
        }
        if (inPatch && px.x >= 24.0 && px.x < 26.0) {
            let f00 = readMem(vec2f(0.2, 0.2)) + readMem(vec2f(0.5, 0.2)) + readMem(vec2f(0.8, 0.2))
                    + readMem(vec2f(0.2, 0.5)) + readMem(vec2f(0.5, 0.5)) + readMem(vec2f(0.8, 0.5))
                    + readMem(vec2f(0.2, 0.8)) + readMem(vec2f(0.5, 0.8)) + readMem(vec2f(0.8, 0.8));
            var want = Five(BG, INK, INK, INK, INK);
            if (params.cover > 0.5) { want = coverColours(true); }
            let moving = !haveCur
                || any(toHalf(approach(drawF.bg, want.bg, pdt)) != drawF.bg) || any(toHalf(approach(drawF.s0, want.s0, pdt)) != drawF.s0)
                || any(toHalf(approach(drawF.s1, want.s1, pdt)) != drawF.s1) || any(toHalf(approach(drawF.s2, want.s2, pdt)) != drawF.s2)
                || any(toHalf(approach(drawF.s3, want.s3, pdt)) != drawF.s3);
            return vec4f(f00 / 9.0, select(0.25, 1.0, moving), 0.75, 1.0);
        }
        if (inPatch && px.x >= 44.0) {
            if (params.lyrics < 0.5 || frame.lyricsReady <= 0.0) { return vec4f(0.0, 0.0, 0.0, 1.0); }
            let tb = textBox(max(frame.focusRadius, 0.35));
            return vec4f(tb.x / 2.0, (tb.y + 2.0) / 4.0, (tb.z + 2.0) / 4.0, 1.0);
        }
        if (inPatch && px.x >= 28.0) {
            let k = floor(px.x * 0.5) - 14.0;
            let row = i32(floor(k * 0.5));
            let part = k - 2.0 * f32(row);
            let pr = 14.0 + 2.0 * f32(row);
            let A0 = cornerPatch(pr);
            let B0 = cornerPatch(pr + 1.0);
            if (unpackShape(A0, B0, row).w > 0.5) { return vec4f(select(A0, B0, part > 0.5), 1.0); }
            if (row < 3) {
                let A1 = cornerPatch(pr + 2.0);
                let B1 = cornerPatch(pr + 3.0);
                if (unpackShape(A1, B1, row).w > 0.5) { return vec4f(select(A1, B1, part > 0.5), 1.0); }
            }
            let lay = layoutLine(row, max(frame.focusRadius, 0.35));
            let sh = lineGeometry(row, i32(lay.x * 32.0 + 0.5), i32(lay.y * 32.0 + 0.5));
            let nw = min(frame.lyricLines[row].w, 24.0);
            return vec4f(select(packShapeA(sh), packShapeB(sh, nw), part > 0.5), 1.0);
        }
        if (inPatch && px.x >= 26.0) {
            let lp = cornerPatch(13.0);
            let stateNow = (select(0.0, 1.0, params.lyrics > 0.5) + select(0.0, 2.0, params.cover > 0.5)) * 0.25;
            let valid = abs(lp.b - 0.7) < 0.06;
            let held = valid && lp.b < 0.7;
            let paused = frame.playing < 0.5;
            var timer = 1.0;
            if (valid && abs(lp.g - stateNow) < 0.1) { timer = max(lp.r - dt / 2.6, 0.0); }
            if (paused) {
                if (!held && lp.r < 0.5) { timer = 1.0; }
                else { timer = max(timer, 0.9); }
            } else if (held) {
                timer = min(timer, 0.3);
            }
            return vec4f(timer, stateNow, select(0.75, 0.65, paused), 1.0);
        }
        if (inPatch && px.x >= 22.0 && px.x < 24.0) {
            var wantL = Five(BG, INK, INK, INK, INK);
            if (params.cover > 0.5) { wantL = coverColours(true); }
            let tgtL = pickLyric(wantL, params.cover > 0.5);
            let prevL = cornerPatch(11.0);
            var nxtL = tgtL;
            if (haveCur && all(prevL > vec3f(0.02)) && all(prevL < vec3f(0.98))) { nxtL = approach(prevL, tgtL, dt); }
            return vec4f(toHalf(nxtL), 1.0);
        }
        if (inPatch && px.x >= 2.0) {
            let k = floor(px.x * 0.5);
            if (k > 5.5) {
                var c = drawF.bg;
                if (k > 6.5) { c = drawF.s0; }
                if (k > 7.5) { c = drawF.s1; }
                if (k > 8.5) { c = drawF.s2; }
                if (k > 9.5) { c = drawF.s3; }
                return vec4f(c, 1.0);
            }
            var want = Five(BG, INK, INK, INK, INK);
            if (params.cover > 0.5) { want = coverColours(true); }
            var tgt = want.bg;
            var now = drawF.bg;
            if (k > 1.5) { tgt = want.s0; now = drawF.s0; }
            if (k > 2.5) { tgt = want.s1; now = drawF.s1; }
            if (k > 3.5) { tgt = want.s2; now = drawF.s2; }
            if (k > 4.5) { tgt = want.s3; now = drawF.s3; }
            var nxt = tgt;
            if (haveCur) { nxt = approach(now, tgt, pdt); }
            return vec4f(toHalf(nxt), 1.0);
        }
        let wander = frame.time * 0.15 * params.speed;
        var vel = curl(p, T, wander) * 0.27 * (0.45 + 1.8 * frame.bass * react + 0.7 * frame.level * react);
        let midLead = 0.35 + 0.65 * smoothstep(-0.05, 0.25, frame.mid - frame.bass);
        vel += strands(p, T, wander) * 0.34 * params.detail * clamp(frame.mid * react, 0.0, 1.5) * midLead;
        let detail = clamp((0.6 * frame.mid + frame.treble) * react, 0.0, 1.5);
        vel += ripples(p, frame.time * 1.8 + T * 0.6) * 0.03 * params.detail * (0.2 + detail);
        vel += vec2f(0.0, 0.1);
        let t0 = -log(max(frame.beat, 1e-4)) / 5.0;
        let interval = select(0.5, 60.0 / frame.bpm, frame.bpm > 40.0);
        let phase = breathPhase(dt, t0, interval);
        let bAmt = params.breath * min(react, 1.5) * (0.35 + 0.65 * frame.level) * live;
        let breath = sin(6.2831853 * phase);
        vel += p * (bAmt * 0.035 * 6.2831853 * 0.25 / interval) * cos(6.2831853 * phase);
        var b0 = Beat(vec2f(0.5), vec2f(0.0), 0.0);
        if (params.swirl > 0.0 && frame.beatCount >= 1.0) {
            b0 = beatInfo(frame.beatCount);
            vel += kick(p, 0.0, t0, interval, e, b0);
            vel += kick(p, 1.0, t0, interval, e, b0);
            vel += kick(p, 2.0, t0, interval, e, b0);
            vel += kick(p, 3.0, t0, interval, e, b0);
        }
        let drops = params.drops;
        let secV = (sum26.r * 2.0 - 1.0) * live * step(0.001, sum26.r);
        let lp = length(p);
        let outward = p / max(lp, 1e-3);
        var after = 0.0;
        var dStr = 0.0;
        var dropAge = 8.0;
        var stir = 0.0;
        var push = vec2f(0.0);
        if (sum26.b > 0.5) {
            dropAge = (1.0 - st24.r) * 8.0;
            dStr = select(0.0, st24.g * drops, st24.r > 0.0);
            after = dStr * (1.0 - smoothstep(1.0, 5.0, dropAge));
            let xb = dropAge / 0.18;
            push = outward * dStr * 2.2 * xb * exp(1.0 - xb) * exp(-lp * 0.4);
            if (wipeOK) {
                let x = wipeAhead(uv, wprog, st25.g);
                stir = smoothstep(0.25, -0.1, x) * exp(min(x, 0.0) / 0.7);
                if (stir > 0.001) {
                    let force = 0.35 + 1.3 * vnoise(outward * 2.1 + vec2f(st25.g * 53.0, sweepAge * 0.9));
                    let xa = (x + 0.12) / 0.2;
                    let xb = (x + 0.55) / 0.3;
                    let pulse = exp(-xa * xa) - 0.3 * exp(-xb * xb);
                    let g = vnoiseD(p * 1.7 + vec2f(st25.g * 31.0 + sweepAge * 0.6, 7.0)).yz;
                    let wake = smoothstep(-0.05, -0.4, x) * stir;
                    push += outward * (2.0 * force * pulse) + vec2f(g.y, -g.x) * (1.5 * wake);
                }
            }
        }
        let excite = clamp(1.0 + drops * 0.3 * secV + 0.5 * after, 0.5, 2.0);
        let gather = drops * sum26.g * (1.0 - st24.r) * live;
        vel = vel * excite - outward * gather * 0.45 * smoothstep(0.0, 0.35, lp) + push;
        vel *= params.speed * 0.85 * (0.15 + 0.85 * live);
        let s = params.cell;
        let cell = floor(px / s);
        let centre = (cell + 0.5) * s;
        var ink = 0.0;
        var lyrEmit = 0.0;
        var lyrBurst = 0.0;
        var lyrTint = 0.0;
        var lyrDots = 0.0;
        var lyrShade = 0.0;
        var lyrCol = P.s0;
        if (params.lyrics > 0.5) {
            let ly = lyricsLayer(px, s);
            ink = ly.cov;
            lyrEmit = ly.emit;
            lyrBurst = ly.burst;
            vel += ly.pull;
            lyrTint = ly.tint;
            lyrDots = ly.dots;
            lyrShade = ly.shade;
            lyrCol = LYRP;
        }
        let toUv = 0.5 * min(res.x, res.y) / res;
        let back = vel * dt * toUv;
        let prevHere = readMem(uv - back);
        let prevCell = readMem(centre / res - back);
        let src = source(p, T, wander) * (0.55 + 0.6 * e) * (0.6 + 0.8 * params.density);
        let fill = select(0.0, clamp(fp.r, 0.0, 1.0), fpOK);
        let full = smoothstep(0.22, 0.5, fill);
        var keep = exp(-dt / (params.linger * (1.0 - 0.55 * full)));
        let band = chromaSpectrum(0.04 + 0.86 * uv.x);
        let drive = 0.2 + 1.45 * frame.level * react + 1.65 * band * react;
        var feed = src * dt * 0.36 * 2.5 / params.linger * drive;
        if (params.swirl > 0.0) { feed += puff(p, t0, e, b0) * dt; }
        feed += lyrEmit * dt * 1.5;
        feed *= 1.0 - 0.85 * full;
        feed *= max(1.0 + drops * 0.4 * secV + 0.6 * after, 0.3) * (1.0 + 0.3 * stir);
        if (dStr > 0.0 && dropAge < 1.0) {
            let ringR = max(frame.focusRadius, 0.35) + 2.0 * (1.0 - exp(-dropAge * 2.2));
            let rq = (lp - ringR) / 0.1;
            feed += dStr * exp(-rq * rq) * (1.0 - smoothstep(0.2, 1.0, dropAge)) * dt * 5.0;
        }
        feed += lyrBurst * dt * 14.0;
        let evap = dt * 0.07 * smoothstep(0.08, 0.35, fill);
        let dens = clamp(prevHere * keep - evap + feed * (1.0 - prevHere), 0.0, 1.0);
        var v = max(prevCell * keep - evap + feed * (1.0 - prevCell), 0.0);
        v = smoothstep(0.13, 0.78, v);
        v = v * v * (0.75 + 0.45 * e) * (0.78 + 0.58 * frame.level * react);
        v *= 1.0 + 0.08 * bAmt * breath;
        let n = hash21(cell + vec2f(0.37, 0.11));
        let tick = floor(frame.time * 8.0);
        let tr = clamp(frame.treble * react, 0.0, 1.5) * live * min(params.detail, 1.5);
        let sh = hash21(cell + vec2f(tick * 0.618, tick * 0.371));
        let n2 = select(hash21(cell * 1.31 + vec2f(7.0, 2.0)), sh, sh < 0.3 * tr);
        v += (n - 0.5) * params.grain * 0.5 * smoothstep(0.06, 0.3, v);
        v += (sh - 0.5) * 0.14 * tr * smoothstep(0.04, 0.25, v);
        let cov = halftone(v, px - centre, s, n2);
        let h = hueField(p, wander);
        var bgC = P.bg;
        var inkC = inkAt(P, h);
        var sideC = select(sideAt(P, h), P.o0, P.flat > 0.5);
        if (wipeOK) {
            let w = wipeW(uv, wprog, st25.g);
            if (w < 0.999) {
                bgC = mix(PA.bg, P.bg, w);
                inkC = mix(inkAt(PA, h), inkC, w);
                sideC = wipeSide(PA, P, h, inkC - bgC, w);
            }
        }
        var col = mix(bgC, inkC, cov);
        col = mix(col, bgC, 0.9 * lyrShade);
        col = mix(col, mix(lyrCol, inkC, lyrTint), lyrDots);
        col = mix(col, lyrCol, ink);
        var st = dens;
        let fr = hash21(px + vec2f(fract(frame.time * 7.13) * 251.0, fract(frame.time * 3.71) * 173.0));
        if (inPatch) { return vec4f(phase, 0.0, 1.0, 1.0); }
        if (LABELON > 0.5) {
            let la = smoothstep(0.0, 0.3, lbl.r) * (1.0 - smoothstep(0.93, 1.0, lbl.r));
            let labelCol = LYRP;
            col = mix(col, labelCol, labelsDots(px) * la);
        }
        col += sideC * (MEM_G * (st - 0.5));
        col.r = fairRound(col.r, fr);
        col.g = fairRound(col.g, fract(fr * 7.31 + 0.5));
        col.b = fairRound(col.b, fract(fr * 5.17 + 0.3));
        return vec4f(col, 1.0);
    }
    """#
}
