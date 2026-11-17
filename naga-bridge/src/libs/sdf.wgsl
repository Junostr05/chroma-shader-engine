// lib sdf@1: signed distance shapes and operators. Negative inside.

fn chromaSdCircle(p: vec2f, r: f32) -> f32 {
    return length(p) - r;
}

// `half` is the box's half size.
fn chromaSdBox(p: vec2f, half: vec2f) -> f32 {
    let d = abs(p) - half;
    return length(max(d, vec2f(0.0))) + min(max(d.x, d.y), 0.0);
}

fn chromaSdRoundBox(p: vec2f, half: vec2f, radius: f32) -> f32 {
    let r = min(radius, min(half.x, half.y));
    return chromaSdBox(p, half - vec2f(r)) - r;
}

fn chromaSdSegment(p: vec2f, a: vec2f, b: vec2f) -> f32 {
    let pa = p - a;
    let ba = b - a;
    let h = clamp(dot(pa, ba) / max(dot(ba, ba), 1.0e-9), 0.0, 1.0);
    return length(pa - ba * h);
}

// A ring of the given radius and total thickness.
fn chromaSdRing(p: vec2f, radius: f32, thickness: f32) -> f32 {
    return abs(length(p) - radius) - thickness * 0.5;
}

// An equilateral triangle, pointing up, with circumradius r.
fn chromaSdTriangle(p: vec2f, r: f32) -> f32 {
    let k = sqrt(3.0);
    var q = vec2f(abs(p.x) - r * 0.5 * k, p.y + r * 0.5);
    if (q.x + k * q.y > 0.0) { q = vec2f(q.x - k * q.y, -k * q.x - q.y) * 0.5; }
    q.x -= clamp(q.x, -r * k, 0.0);
    return -length(q) * sign(q.y);
}

// A regular hexagon with circumradius r.
fn chromaSdHexagon(p: vec2f, r: f32) -> f32 {
    let k = vec3f(-0.866025404, 0.5, 0.577350269);
    var q = abs(p);
    q -= 2.0 * min(dot(k.xy, q), 0.0) * k.xy;
    q -= vec2f(clamp(q.x, -k.z * r * 0.866025404, k.z * r * 0.866025404), r * 0.866025404);
    return length(q) * sign(q.y);
}

// An n-pointed star: r the outer radius, m how pointy (2 = a polygon, up to n).
fn chromaSdStar(p: vec2f, r: f32, n: i32, m: f32) -> f32 {
    let nf = f32(max(n, 3));
    let an = CHROMA_PI / nf;
    let en = CHROMA_PI / clamp(m, 2.0, nf);
    let acs = vec2f(cos(an), sin(an));
    let ecs = vec2f(cos(en), sin(en));
    let bn = (atan2(abs(p.x), p.y) % (2.0 * an)) - an;
    var q = length(p) * vec2f(cos(bn), abs(sin(bn)));
    q -= r * acs;
    q += ecs * clamp(-dot(q, ecs), 0.0, r * acs.y / ecs.y);
    return length(q) * sign(q.x);
}

fn chromaRotate(p: vec2f, angle: f32) -> vec2f {
    let c = cos(angle);
    let s = sin(angle);
    return vec2f(c * p.x - s * p.y, s * p.x + c * p.y);
}

fn chromaOpUnion(a: f32, b: f32) -> f32 { return min(a, b); }
fn chromaOpSubtract(a: f32, b: f32) -> f32 { return max(a, -b); }
fn chromaOpIntersect(a: f32, b: f32) -> f32 { return max(a, b); }

fn chromaOpSmoothUnion(a: f32, b: f32, k: f32) -> f32 {
    let kk = max(k, 1.0e-6);
    let h = max(kk - abs(a - b), 0.0) / kk;
    return min(a, b) - h * h * kk * 0.25;
}

// The outline of a shape, `thickness` wide.
fn chromaOpOutline(d: f32, thickness: f32) -> f32 { return abs(d) - thickness * 0.5; }

// 1 inside, 0 outside, with an anti-aliased edge `edge` wide (use chromaPixel()).
fn chromaFill(d: f32, edge: f32) -> f32 {
    let e = max(edge, 1.0e-6);
    return 1.0 - smoothstep(-e, e, d);
}

// A rect given in uv (x, y bottom left, width, height) as a rounded box, in chromaPoint's units.
fn chromaRectSdf(uv: vec2f, rect: vec4f, radius: f32) -> f32 {
    let scale = frame.resolution * (2.0 / min(frame.resolution.x, frame.resolution.y));
    let centre = rect.xy + rect.zw * 0.5;
    return chromaSdRoundBox((uv - centre) * scale, rect.zw * 0.5 * scale, radius);
}
