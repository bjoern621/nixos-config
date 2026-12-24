.pragma library

// Brush strokes of the weather sky, painted as maps without color. shaders/paint.frag
// colors them. Channels of a map:
//   red    tone, 0..1 along the layer's deep, mid and lit color.
//          Sky map: height of the stroke, 0 top, 1 foot of the sky.
//   green  place of the stroke across the scene, 0 left, 1 right
//   blue   thickness of the paint
//   alpha  coverage
// Size alone shapes a map (the moon's: size and phase). Hour and weather act in the shader.
//
// Scene, back to front: ridge, plain with hedges, field with a path, poplars along the
// path, windmill. Fixed seeds keep every stroke in place across repaints and screens.

// Vanishing point of path and furrows, shares of the scene.
var FAR_X = 0.57, FAR_Y = 0.70;
// Windmill: hub, foot and sail length, shares of the scene (sail: of its height).
var MILL_X = 0.80, HUB_Y = 0.475, MILL_FOOT = 0.84, SAIL = 0.27;
// Reach of the painted light around sun and moon, share of scene height.
var ORB_REACH = 0.62;

// Foot of the painted sky, share of scene height. Land covers the rest.
var SKY_FOOT = 0.8;
// Lit window of the mill, share of scene height.
var LAMP_Y = 0.66;

function clamp(v, a, b) { return v < a ? a : (v > b ? b : v); }

// Park-Miller generator. Returned function gives the next number in lo..hi.
function steady(seed) {
    // Small seeds start on near-equal numbers, so spread them.
    var s = seed * 7368787 % 2147483647;
    return function (lo, hi) { s = s * 16807 % 2147483647; return lo + (hi - lo) * (s / 2147483647); };
}

function ink(tone, place, thick) {
    return "rgb(" + Math.round(clamp(tone, 0, 1) * 255) + "," + Math.round(clamp(place, 0, 1) * 255) + "," + Math.round(clamp(thick, 0, 1) * 255) + ")";
}

// One pull of the brush, centered on x, y: bristles side by side, each with its own
// length and load of paint, all bent the same way.
function dab(ctx, rnd, x, y, angle, len, wid, tone, place) {
    var ux = Math.cos(angle), uy = Math.sin(angle), bend = rnd(-0.13, 0.13) * len, load = rnd(0.35, 0.65);
    var n = Math.max(2, Math.round(wid / 1.9)), step = wid / n;
    ctx.lineCap = "round";
    ctx.lineWidth = step * 1.45;
    for (var i = 0; i < n; i++) {
        var off = (i + 0.5) * step - wid / 2, a = -len / 2 * rnd(0.8, 1.08), b = len / 2 * rnd(0.72, 1.12);
        // Paint piles up along the edges of the brush.
        var rim = i === 0 || i === n - 1 ? 0.08 : 0;
        ctx.strokeStyle = ink(tone + rnd(-0.025, 0.025), place, load + rim + rnd(-0.17, 0.17));
        ctx.beginPath();
        ctx.moveTo(x + ux * a - uy * off, y + uy * a + ux * off);
        ctx.quadraticCurveTo(x - uy * (off + bend), y + ux * (off + bend), x + ux * b - uy * off, y + uy * b + ux * off);
        ctx.stroke();
    }
}

// Round patch with the wavering edge of thick paint.
function blot(ctx, rnd, x, y, r, tone, place) {
    var n = 14, i, p = [];
    for (i = 0; i < n; i++) {
        var a = 6.2832 * i / n, q = r * rnd(0.9, 1.08);
        p.push([x + Math.cos(a) * q, y + Math.sin(a) * q]);
    }
    ctx.fillStyle = ink(tone, place, 0.5);
    ctx.beginPath();
    ctx.moveTo((p[n - 1][0] + p[0][0]) / 2, (p[n - 1][1] + p[0][1]) / 2);
    for (i = 0; i < n; i++) {
        var c = p[i], d = p[(i + 1) % n];
        ctx.quadraticCurveTo(c[0], c[1], (c[0] + d[0]) / 2, (c[1] + d[1]) / 2);
    }
    ctx.fill();
}

// Broad strokes that roll across the sky in long waves.
function sky(ctx, w, h) {
    var rnd = steady(7), u = h / 200, end = h * SKY_FOOT, x, y;
    for (y = 0; y < end; y += 6)
        for (x = 0; x < w; x += 12) {
            ctx.fillStyle = ink(y / end, x / w, 0.5);
            ctx.fillRect(x, y, 13, 7);
        }
    var cell = 12.5 * u, spots = [];
    for (y = -cell; y < end + cell; y += cell * 0.72)
        for (x = -cell; x < w + cell; x += cell * 1.25)
            spots.push([x + rnd(-0.7, 0.7) * cell, y + rnd(-0.7, 0.7) * cell, rnd(0, 1)]);
    spots.sort(function (a, b) { return a[2] - b[2]; });
    for (var i = 0; i < spots.length; i++) {
        x = spots[i][0]; y = spots[i][1];
        var roll = 0.42 * Math.sin(x / (74 * u) + 1.4 * Math.sin(y / (46 * u))) - 0.1;
        dab(ctx, rnd, x, y, roll + rnd(-0.12, 0.12), rnd(24, 44) * u, rnd(6, 10.5) * u, y / end + rnd(-0.085, 0.085), x / w);
    }
}

// Sun or moon in the middle of a square map: a disc in rings of strokes, light broken up around it.
// r: radius of the disc. phase: 0..1 for a moon (0.5 full), undefined for the sun.
function orb(ctx, size, r, phase) {
    var rnd = steady(11), c = size / 2, i, a, q;
    var lit = phase === undefined ? 1 : (1 - Math.cos(6.2832 * phase)) / 2;
    var count = Math.round(c * 2.1);
    for (i = 0; i < count; i++) {
        q = r * 1.25 + (c - r * 1.7) * Math.pow(i / count, 0.8);
        a = rnd(0, 6.2832);
        var far = (q - r) / (c - r);
        ctx.globalAlpha = Math.pow(1 - far, 1.6) * 0.72 * (0.25 + 0.75 * lit);
        dab(ctx, rnd, c + Math.cos(a) * q, c + Math.sin(a) * q, a + 1.5708 + 0.16, rnd(0.5, 0.95) * (r * 0.9 + q * 0.3), rnd(3, 6) * r / 14, 0.62 - 0.62 * far + rnd(-0.08, 0.08), 0.5);
    }
    ctx.globalAlpha = 1;
    if (lit > 0.985 || phase === undefined) {
        blot(ctx, rnd, c, c, r * 1.02, 0.95, 0.5);
    } else {
        ctx.save();
        lune(ctx, c, r, phase);
        ctx.clip();
        blot(ctx, rnd, c, c, r * 1.1, 0.95, 0.5);
    }
    for (i = 0; i < 46; i++) {
        q = r * Math.sqrt(rnd(0, 0.82));
        a = rnd(0, 6.2832);
        var tone = 0.93 - 0.1 * (Math.cos(a) + Math.sin(a)) * q / r + rnd(-0.06, 0.06);
        dab(ctx, rnd, c + Math.cos(a) * q, c + Math.sin(a) * q, a + 1.5708, r * rnd(0.3, 0.62), r * rnd(0.16, 0.26), tone, 0.5);
    }
    if (phase !== undefined) {
        blot(ctx, rnd, c - r * 0.3, c - r * 0.2, r * 0.17, 0.62, 0.5);
        blot(ctx, rnd, c + r * 0.27, c + r * 0.12, r * 0.13, 0.66, 0.5);
        blot(ctx, rnd, c - r * 0.05, c + r * 0.38, r * 0.11, 0.64, 0.5);
        if (lit <= 0.985)
            ctx.restore();
    }
}

// Path around the lit part of the moon. The terminator crosses each row at
// cos(2 pi phase) of its half width. Waxing moon: lit on the right.
function lune(ctx, c, r, phase) {
    var k = Math.cos(6.2832 * phase), side = phase < 0.5 ? 1 : -1, n = 24, i, t;
    ctx.beginPath();
    for (i = 0; i <= n; i++) {
        t = Math.PI * i / n;
        var x = c + side * Math.sin(t) * r, y = c - Math.cos(t) * r;
        i === 0 ? ctx.moveTo(x, y) : ctx.lineTo(x, y);
    }
    for (i = n; i >= 0; i--) {
        t = Math.PI * i / n;
        ctx.lineTo(c + side * k * Math.sin(t) * r, c - Math.cos(t) * r);
    }
    ctx.closePath();
}

// Crest of the ridge, [x, y] in shares of the scene.
var CREST = [[-0.02, 0.665], [0.06, 0.64], [0.12, 0.60], [0.17, 0.615], [0.25, 0.52], [0.29, 0.555], [0.345, 0.475], [0.40, 0.55], [0.44, 0.535], [0.53, 0.63], [0.60, 0.605], [0.66, 0.645], [0.74, 0.62], [0.83, 0.655], [0.92, 0.63], [1.02, 0.67]];

function crestAt(x) {
    for (var i = 1; i < CREST.length - 1 && CREST[i][0] < x; i++) {}
    var a = CREST[i - 1], b = CREST[i];
    return { y: a[1] + (b[1] - a[1]) * (x - a[0]) / (b[0] - a[0]), up: b[1] < a[1] };
}

// Broken rock: every face takes strokes down its own slope, lit on the left.
function ridge(ctx, w, h) {
    var rnd = steady(41), u = h / 200, foot = 0.76, i;
    ctx.fillStyle = ink(0.4, 0.5, 0.5);
    ctx.beginPath();
    ctx.moveTo(-9, h * foot);
    for (i = 0; i < CREST.length; i++)
        ctx.lineTo(CREST[i][0] * w, CREST[i][1] * h + 1.5 * u);
    ctx.lineTo(w + 9, h * foot);
    ctx.fill();
    for (i = 0; i < 620; i++) {
        var x = rnd(0, 1), c = crestAt(x), t = Math.pow(rnd(0, 1), 1.3), y = c.y + 0.012 + (foot - c.y) * t;
        // A face leans, so its shade reaches past the summit further down.
        var face = crestAt(clamp(x - 0.05 * t, 0, 1));
        var tone = (face.up ? 0.78 : 0.2) + (face.up ? -0.25 : 0.2) * t + rnd(-0.1, 0.1);
        dab(ctx, rnd, x * w, y * h, face.up ? 2.2 + rnd(-0.2, 0.2) : 0.85 + rnd(-0.2, 0.2), rnd(8, 17) * u, rnd(3.5, 6.5) * u, tone, x);
    }
}

// Flat land up to the ridge, a hedge and clumps of trees on it.
function plain(ctx, w, h) {
    var rnd = steady(53), u = h / 200, i, x, y;
    ctx.fillStyle = ink(0.6, 0.5, 0.5);
    ctx.fillRect(0, h * 0.715, w, h * 0.12);
    for (i = 0; i < 420; i++) {
        x = rnd(0, 1); y = rnd(0.71, 0.83);
        var strip = Math.sin(x * 9 + y * 90) + Math.sin(x * 23 - y * 40);
        dab(ctx, rnd, x * w, y * h, rnd(-0.05, 0.05), rnd(16, 38) * u, rnd(2.5, 5) * u, 0.66 + 0.15 * strip + rnd(-0.07, 0.07), x);
    }
    for (i = 0; i < 230; i++) {
        x = rnd(0, 1);
        var tall = Math.max(0, Math.sin(x * 21 + 1) + Math.sin(x * 47)) * 0.022;
        y = 0.722 - rnd(0, 1) * tall;
        dab(ctx, rnd, x * w, y * h, rnd(-1.9, -1.2), rnd(4, 8) * u, rnd(3, 5) * u, 0.1 + rnd(-0.08, 0.14) + (0.722 - y) * 5, x);
    }
}

function fieldEdge(x) { return 0.80 + 0.018 * Math.sin(x * 5.2 + 0.6); }

// Furrows and a path that run to the vanishing point.
function field(ctx, w, h) {
    var rnd = steady(61), u = h / 200, i, x, y, vx = FAR_X * w, vy = FAR_Y * h;
    ctx.fillStyle = ink(0.5, 0.5, 0.5);
    ctx.beginPath();
    ctx.moveTo(0, h);
    for (i = 0; i <= 20; i++)
        ctx.lineTo(w * i / 20, (fieldEdge(i / 20) + 0.01) * h);
    ctx.lineTo(w, h);
    ctx.fill();
    for (i = 0; i < 900; i++) {
        x = rnd(-0.02, 1.02);
        var edge = fieldEdge(x), t = Math.pow(i / 900, 0.8);
        y = edge + 0.005 + (1.02 - edge) * clamp(t + rnd(-0.12, 0.12), 0, 1);
        var near = clamp((y - 0.78) / 0.22, 0, 1);
        // Far off the ground lies flat to the eye, close by the rows turn to the viewer.
        var a = Math.atan2((y * h - vy) * (0.25 + 0.75 * near), x * w - vx + (x < FAR_X ? -40 : 40) * u * (1 - near));
        // Rows keep one width on the ground, so they count by the slope of the line.
        var row = Math.sin((x * w - vx) / (y * h - vy) * 1.9);
        dab(ctx, rnd, x * w, y * h, a, rnd(12, 26) * u * (0.5 + near), rnd(2.4, 4.4) * u * (0.6 + 0.7 * near), 0.44 + 0.24 * row + rnd(-0.1, 0.1), x);
    }
    for (i = 0; i < 210; i++) {
        var f = Math.pow(i / 210, 1.3) * 0.98 + 0.02, off = rnd(-1, 1);
        x = vx + (0.055 * w - vx) * f + off * 20 * u * f;
        y = vy + (1.06 * h - vy) * f + off * 5 * u * f;
        if (y < fieldEdge(x / w) * h)
            continue;
        dab(ctx, rnd, x, y, 2.86 + rnd(-0.08, 0.08), rnd(16, 30) * u * (0.3 + f), rnd(3, 6) * u * (0.4 + f), 0.93 + rnd(-0.12, 0.07), x / w);
    }
}

// Poplars along the path, [x, y of the foot, height] in shares of the scene height and width.
var POPLARS = [[0.468, 0.775, 0.13], [0.437, 0.79, 0.17], [0.398, 0.81, 0.225], [0.345, 0.84, 0.30], [0.27, 0.885, 0.41]];

function poplars(ctx, w, h) {
    var rnd = steady(67), i, k;
    for (k = 0; k < POPLARS.length; k++) {
        var px = POPLARS[k][0] * w, py = POPLARS[k][1] * h, tall = POPLARS[k][2] * h, wide = tall * 0.115, place = POPLARS[k][0];
        // Shade on the ground.
        for (i = 0; i < 9; i++)
            dab(ctx, rnd, px + rnd(0, 1) * tall * 0.4, py + rnd(-0.02, 0.03) * tall, 0.06, tall * 0.2, tall * 0.035, 0.08 + rnd(0, 0.08), place);
        dab(ctx, rnd, px, py - tall * 0.05, 1.57, tall * 0.14, tall * 0.04, 0.02, place);
        var count = Math.round(50 + tall * 0.9);
        for (i = 0; i < count; i++) {
            var t = Math.pow(i / count, 0.9), side = rnd(-1, 1);
            var half = wide * Math.pow(Math.sin(Math.PI * Math.pow(0.06 + 0.92 * t, 0.62)), 0.8);
            var lean = Math.sin(t * 5 + k) * wide * 0.12;
            var tone = 0.46 - 0.34 * side + 0.1 * t + rnd(-0.16, 0.16);
            dab(ctx, rnd, px + side * half + lean, py - tall * (0.07 + 0.88 * t), -1.57 + side * 0.2 + rnd(-0.1, 0.1), tall * rnd(0.09, 0.17), tall * rnd(0.022, 0.038), tone, place);
        }
    }
}

// Tower and cap of the mill, h tall and 0.7 h wide.
function mill(ctx, w, h) {
    var rnd = steady(71), i, y, c = w / 2, top = h * 0.2, foot = h * 0.97;
    function half(y) { return h * (0.115 + 0.115 * Math.pow((y - top) / (foot - top), 1.4)); }
    for (i = 0; i < 10; i++)
        dab(ctx, rnd, c + rnd(0.05, 0.45) * w, foot - rnd(-0.01, 0.02) * h, 0.03, w * 0.3, h * 0.03, 0.06, MILL_X);
    ctx.fillStyle = ink(0.6, MILL_X, 0.5);
    ctx.beginPath();
    ctx.moveTo(c - half(top), top); ctx.lineTo(c + half(top), top); ctx.lineTo(c + half(foot), foot); ctx.lineTo(c - half(foot), foot);
    ctx.fill();
    for (i = 0; i < 150; i++) {
        y = rnd(top, foot);
        var side = rnd(-0.86, 0.86);
        dab(ctx, rnd, c + side * half(y), y, 1.57 - side * 0.1 + rnd(-0.08, 0.08), h * rnd(0.07, 0.13), h * rnd(0.024, 0.04), 0.74 - 0.27 * side + rnd(-0.08, 0.08), MILL_X);
    }
    // Gallery around the tower, door, cap.
    y = h * 0.62;
    for (i = 0; i < 3; i++)
        dab(ctx, rnd, c, y + i * h * 0.012, 0, half(y) * 2.9, h * 0.018, 0.12 + 0.07 * i, MILL_X);
    dab(ctx, rnd, c - h * 0.01, h * 0.89, 1.57, h * 0.12, h * 0.07, 0.05, MILL_X);
    for (i = 0; i < 46; i++) {
        var a = rnd(3.2416, 6.1832), q = Math.sqrt(rnd(0, 1));
        dab(ctx, rnd, c + Math.cos(a) * h * 0.125 * q, top + h * 0.01 + Math.sin(a) * h * 0.14 * q, a + 1.57, h * 0.07, h * 0.03, 0.12 - 0.13 * Math.cos(a) * q + rnd(-0.04, 0.05), MILL_X);
    }
}

// Four sails around the middle of a square map.
function sails(ctx, size) {
    var rnd = steady(73), c = size / 2, k, i;
    for (k = 0; k < 4; k++) {
        var a = k * 1.5708, ux = Math.cos(a), uy = Math.sin(a);
        for (i = 0; i < 13; i++) {
            var q = c * (0.28 + 0.66 * i / 12), off = c * 0.085;
            dab(ctx, rnd, c + ux * q - uy * off, c + uy * q + ux * off, a + 1.57, c * 0.15, c * 0.045, 0.86 + rnd(-0.14, 0.12), MILL_X);
        }
        dab(ctx, rnd, c + ux * c * 0.5, c + uy * c * 0.5, a, c * 0.92, c * 0.045, 0.1, MILL_X);
    }
    blot(ctx, rnd, c, c, c * 0.07, 0.05, MILL_X);
}

// One cloud, 130 s wide and 62 s tall: billows piled from the back to the front, each lit from
// the upper left, on a flat shaded base. Every seed piles another shape.
function cloud(ctx, s, seed) {
    var rnd = steady(100 + 37 * seed), lobes = [], n = 9 + seed % 4, peak = rnd(-0.4, 0.4), i, j;
    for (i = 0; i < n; i++) {
        var x = -1 + 2 * (i + 0.5) / n + rnd(-0.06, 0.06);
        var tall = Math.exp(-3.2 * (x - peak) * (x - peak)) * rnd(0.75, 1.05), r = 6.5 + 8.5 * tall;
        lobes.push([65 + x * 50, 47 - r * 0.45 - 17 * tall, r]);
        if (tall > 0.35)
            lobes.push([65 + x * 44 + rnd(-6, 6), 48 - r * 0.5 - rnd(0, 7) * tall, r * rnd(0.62, 0.85)]);
    }
    lobes.sort(function (a, b) { return a[1] - b[1]; });
    for (i = 0; i < lobes.length; i++) {
        var cx = lobes[i][0], cy = lobes[i][1], q = lobes[i][2];
        // The foot of the pile lies in the shade of the rest.
        var low = clamp((cy - 28) / 26, 0, 1);
        blot(ctx, rnd, cx * s, cy * s, q * s, 0.5 - 0.2 * low, 0.5);
        var count = Math.round(10 + q * 1.3);
        for (j = 0; j < count; j++) {
            var a = rnd(0, 6.2832), d = q * Math.sqrt(rnd(0.02, 0.92));
            var light = -(Math.cos(a) * 0.45 + Math.sin(a) * 0.9) * d / q;
            dab(ctx, rnd, (cx + Math.cos(a) * d) * s, (cy + Math.sin(a) * d) * s, a + 1.57 + rnd(-0.14, 0.14), q * rnd(0.7, 1.2) * s, q * rnd(0.24, 0.38) * s, 0.66 + 0.42 * light - 0.3 * low + rnd(-0.07, 0.07), 0.5);
        }
    }
    for (i = 0; i < 20; i++) {
        x = rnd(-0.92, 0.92);
        dab(ctx, rnd, (65 + x * 50) * s, (51 + rnd(-2.5, 3.5) * (1 - x * x)) * s, rnd(-0.06, 0.06), rnd(12, 26) * s, rnd(2.4, 4.4) * s, 0.14 + rnd(-0.12, 0.16), 0.5);
    }
}

// Long thin strokes that fade out toward both ends and edges of the band.
function fog(ctx, w, h, seed) {
    var rnd = steady(300 + seed), u = h / 46, i;
    for (i = 0; i < 210; i++) {
        var x = rnd(-0.02, 1.02), v = rnd(-1, 1);
        ctx.globalAlpha = 0.5 * (1 - v * v) * (0.55 + 0.45 * Math.sin(x * 7 + seed * 2.1));
        dab(ctx, rnd, x * w, h / 2 + v * h * 0.4, rnd(-0.05, 0.05), rnd(40, 95) * u, rnd(3, 7) * u, 0.5 + rnd(-0.4, 0.4), x);
    }
    ctx.globalAlpha = 1;
}

// Stamps carry their own white, since they fall and twinkle by the hundred. Each fills its box.
function streak(ctx, w, h) {
    var rnd = steady(401), i;
    ctx.lineCap = "round";
    for (i = 0; i < 6; i++) {
        var x = w * (0.22 + 0.112 * i), mid = 1 - Math.abs(i - 2.5) / 3;
        ctx.strokeStyle = "rgba(255,255,255," + rnd(0.45, 0.95) + ")";
        ctx.lineWidth = w * 0.14;
        ctx.beginPath();
        ctx.moveTo(x, h * (0.45 - 0.4 * mid * rnd(0.7, 1)));
        ctx.lineTo(x, h * (0.72 + 0.22 * mid * rnd(0.6, 1)));
        ctx.stroke();
    }
}
function flake(ctx, w, h) {
    var rnd = steady(409), i;
    ctx.lineCap = "round";
    ctx.lineWidth = w * 0.24;
    for (i = 0; i < 7; i++) {
        var a = rnd(0, 6.28), q = w * 0.17;
        ctx.strokeStyle = i < 3 ? "rgba(206,218,242,0.9)" : "rgba(255,255,255,0.95)";
        ctx.beginPath();
        ctx.moveTo(w / 2 + Math.cos(a) * q, h / 2 + Math.sin(a) * q);
        ctx.lineTo(w / 2 - Math.cos(a + 0.7) * q, h / 2 - Math.sin(a + 0.7) * q);
        ctx.stroke();
    }
}
// A bright star: a dab of white in two broken rings.
function star(ctx, w, h) {
    var rnd = steady(419), c = w / 2, i;
    ctx.lineCap = "round";
    for (i = 0; i < 22; i++) {
        var q = c * (i < 9 ? 0.42 : 0.76) * rnd(0.9, 1.1), a = rnd(0, 6.28);
        ctx.strokeStyle = "rgba(255,246,214," + (i < 9 ? 0.5 : 0.24) + ")";
        ctx.lineWidth = c * 0.13;
        ctx.beginPath();
        ctx.arc(c, c, q, a, a + rnd(0.5, 1.1));
        ctx.stroke();
    }
    ctx.fillStyle = "rgba(255,252,238,1)";
    ctx.beginPath();
    ctx.arc(c, c, c * 0.2, 0, 6.2832);
    ctx.fill();
}
