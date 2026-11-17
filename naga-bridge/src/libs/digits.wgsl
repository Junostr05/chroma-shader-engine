// lib digits@1: seven-segment digits as a signed distance, in units of the cell's height.
// A cell is CHROMA_DIGIT_WIDTH wide and 1 tall, origin at its bottom left; digit 10 is a minus, 11 a point.

const CHROMA_DIGIT_WIDTH: f32 = 0.6;
const CHROMA_DIGIT_STROKE: f32 = 0.085;

// Segments a b c d e f g as bits 0..6.
fn chromaDigitMask(digit: i32) -> u32 {
    switch digit {
        case 0: { return 63u; }       // abcdef
        case 1: { return 6u; }        // bc
        case 2: { return 91u; }       // abdeg
        case 3: { return 79u; }       // abcdg
        case 4: { return 102u; }      // bcfg
        case 5: { return 109u; }      // acdfg
        case 6: { return 125u; }      // acdefg
        case 7: { return 7u; }        // abc
        case 8: { return 127u; }      // abcdefg
        case 9: { return 111u; }      // abcdfg
        case 10: { return 64u; }      // g
        default: { return 0u; }
    }
}

fn chromaDigitStroke(p: vec2f, digit: i32, stroke: f32) -> f32 {
    let x0 = 0.1;
    let x1 = 0.5;
    let y0 = 0.09;
    let ym = 0.5;
    let y1 = 0.91;
    var d = 10.0;
    if (digit == 11) {
        return length(p - vec2f(0.3, y0)) - stroke * 0.75;
    }
    let m = chromaDigitMask(digit);
    if ((m & 1u) != 0u) { d = min(d, distance(p, vec2f(clamp(p.x, x0, x1), y1))); }
    if ((m & 2u) != 0u) { d = min(d, distance(p, vec2f(x1, clamp(p.y, ym, y1)))); }
    if ((m & 4u) != 0u) { d = min(d, distance(p, vec2f(x1, clamp(p.y, y0, ym)))); }
    if ((m & 8u) != 0u) { d = min(d, distance(p, vec2f(clamp(p.x, x0, x1), y0))); }
    if ((m & 16u) != 0u) { d = min(d, distance(p, vec2f(x0, clamp(p.y, y0, ym)))); }
    if ((m & 32u) != 0u) { d = min(d, distance(p, vec2f(x0, clamp(p.y, ym, y1)))); }
    if ((m & 64u) != 0u) { d = min(d, distance(p, vec2f(clamp(p.x, x0, x1), ym))); }
    return d - stroke * 0.5;
}

fn chromaDigit(p: vec2f, digit: i32) -> f32 {
    return chromaDigitStroke(p, digit, CHROMA_DIGIT_STROKE);
}

// The whole part of `value` (0 and up) in `digits` cells, leading zeros included. Spans x 0..digits * 0.6.
fn chromaNumberStroke(p: vec2f, value: f32, digits: i32, stroke: f32) -> f32 {
    let n = clamp(digits, 1, 8);
    let width = CHROMA_DIGIT_WIDTH;
    if (p.x < 0.0 || p.x >= f32(n) * width) {
        return 10.0;
    }
    let cell = i32(floor(p.x / width));
    var top = 1.0;
    for (var i = 0; i < n; i++) { top *= 10.0; }
    let v = floor(clamp(value, 0.0, top - 1.0));
    var divisor = 1.0;
    for (var i = 0; i < n - 1 - cell; i++) { divisor *= 10.0; }
    let digit = i32(floor(v / divisor) % 10.0);
    return chromaDigitStroke(vec2f(p.x - f32(cell) * width, p.y), digit, stroke);
}

fn chromaNumber(p: vec2f, value: f32, digits: i32) -> f32 {
    return chromaNumberStroke(p, value, digits, CHROMA_DIGIT_STROKE);
}
