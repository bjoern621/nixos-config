.pragma library

// Colors, light and weather of the painted sky in SkyScene.qml. Hour-driven; condition
// comes from the forecast. scene(h,inp) derives the values every layer reads, colors
// included. SkyPaint.js paints strokes without color, shaders/paint.frag adds these colors.
// Lightning state lives in a plain object P owned by SkyScene.qml; stepStorm advances it.

// Reference sun times the sky palette + arc geometry are tuned around. The real
// sunrise/sunset come from the forecast; warp() maps clock hour into this frame
// so the whole scene tracks them without retuning every keyframe.
var SUNR = 6, SUNS = 20;
// Lightning timing in ms, not frames: a dropped frame must not stretch the flash.
var FLASH_MS = 600, BOLT_GAP_MS = 2600, BOLT_JITTER_MS = 3400;

function clamp(v, a, b) { return v < a ? a : (v > b ? b : v); }

// Clock hour -> reference-frame hour, so real sunrise sr lands on SUNR and real
// sunset ss on SUNS. Piecewise-linear across night/day/night; midnight stays
// fixed. Bad or default (sr=SUNR, ss=SUNS) data collapses to the identity map.
function warp(h, sr, ss) {
    if (!(sr > 0) || !(ss > sr) || !(ss < 24)) return h;
    if (h < sr) return h / sr * SUNR;
    if (h < ss) return SUNR + (h - sr) / (ss - sr) * (SUNS - SUNR);
    return SUNS + (h - ss) / (24 - ss) * (24 - SUNS);
}

// Day-of-year (1..365) + latitude (deg) -> seasonal solar geometry.
// decl: declination sinusoid, 0 near the March equinox (day ~81).
// altScale: fraction of the zenith the noon sun reaches, so the arc rides low in
// winter, high in summer. season: -1 deep winter .. +1 midsummer, hemisphere-aware.
function solar(doy, lat) {
    var s = Math.sin(2 * Math.PI / 365 * (doy - 81));
    var noonElev = 90 - Math.abs(lat - 23.44 * s);
    return { altScale: clamp(noonElev / 90, 0.08, 1), season: clamp(s * (lat < 0 ? -1 : 1), -1, 1) };
}
function lerp(a, b, f) { return a + (b - a) * f; }

// OKLab perceptual color space (Björn Ottosson). Every color blend runs through it
// so mixes move on a natural hue/lightness path, not the greyed midpoint
// sRGB interpolation gives between saturated colors.
function _srgbLin(c) { c /= 255; return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4); }
function _linSrgb(c) { c = c <= 0.0031308 ? 12.92 * c : 1.055 * Math.pow(c, 1 / 2.4) - 0.055; return c < 0 ? 0 : (c > 1 ? 255 : c * 255); }
function _toLab(c) {
    var r = _srgbLin(c[0]), g = _srgbLin(c[1]), b = _srgbLin(c[2]);
    var l = Math.cbrt(0.4122214708*r + 0.5363325363*g + 0.0514459929*b);
    var m = Math.cbrt(0.2119034982*r + 0.6806995451*g + 0.1073969566*b);
    var s = Math.cbrt(0.0883024619*r + 0.2817188376*g + 0.6299787005*b);
    return [0.2104542553*l + 0.7936177850*m - 0.0040720468*s,
            1.9779984951*l - 2.4285922050*m + 0.4505937099*s,
            0.0259040371*l + 0.7827717662*m - 0.8086757660*s];
}
function _fromLab(L) {
    var l = L[0] + 0.3963377774*L[1] + 0.2158037573*L[2];
    var m = L[0] - 0.1055613458*L[1] - 0.0638541728*L[2];
    var s = L[0] - 0.0894841775*L[1] - 1.2914855480*L[2];
    l = l*l*l; m = m*m*m; s = s*s*s;
    return [_linSrgb( 4.0767416621*l - 3.3077115913*m + 0.2309699292*s),
            _linSrgb(-1.2684380046*l + 2.6097574011*m - 0.3413193965*s),
            _linSrgb(-0.0041960863*l - 0.7034186147*m + 1.7076147010*s)];
}
// Perceptual color lerp. Every blend of two colors runs through it.
function lc(a, b, f) {
    var la = _toLab(a), lb = _toLab(b);
    return _fromLab([la[0]+(lb[0]-la[0])*f, la[1]+(lb[1]-la[1])*f, la[2]+(lb[2]-la[2])*f]);
}
// Color as shaders/paint.frag takes it: OKLab in xyz, w free for a strength.
function paintColor(c, w) { var l = _toLab(c); return Qt.vector4d(l[0], l[1], l[2], w || 0); }
function shade(c, f) { return [c[0]*f, c[1]*f, c[2]*f]; }

function isDay(h) { return h >= SUNR && h < SUNS; }

// 3-stop sky keyframes [hour, top, mid, horizon], from sunrise/sunset palettes.
var SKY = [
    [0,   [14,22,58],  [26,42,92],  [52,74,122]],
    [4.5, [30,40,88],  [74,68,124], [150,106,136]],
    [6,   [62,92,160], [156,140,186],[255,190,132]],
    [7.5, [84,144,206],[156,190,222],[255,224,170]],
    [10,  [64,138,208],[128,184,228],[224,234,228]],
    [13,  [48,122,204],[108,176,232],[212,234,240]],
    [16,  [70,134,196],[140,182,214],[240,226,196]],
    [18,  [74,92,158], [220,142,124],[255,208,134]],
    [19.5,[56,48,116], [198,92,108],[255,166,92]],
    [21,  [26,34,80],  [70,62,118], [136,92,126]],
    [24,  [14,22,58],  [26,42,92],  [52,74,122]]
];
function skyAt(h) {
    var a, b, f;
    for (var i = 1; i < SKY.length; i++) {
        if (h <= SKY[i][0]) { a = SKY[i-1]; b = SKY[i]; f = (h - a[0]) / (b[0] - a[0]); break; }
    }
    if (!a) { a = SKY[SKY.length-1]; b = a; f = 0; }
    return { top: lc(a[1],b[1],f), mid: lc(a[2],b[2],f), hor: lc(a[3],b[3],f) };
}

// Mild seasonal cast on the sky palette. season: -1 winter .. +1 summer. Summer
// warms; winter cools, desaturates and dims. Subtle by design so the time-of-day
// palette still leads and only the character shifts across the year.
function tintSeason(sky, season) {
    if (!season) return sky;
    var target = season > 0 ? [255,236,200] : [206,220,246], wf = 0.09 * Math.abs(season);
    function ap(c) {
        var o = lc(c, target, wf);
        if (season < 0) {
            var g = (o[0] + o[1] + o[2]) / 3;
            o = shade(lc(o, [g,g,g], 0.14 * -season), 1 - 0.06 * -season);
        }
        return o;
    }
    return { top: ap(sky.top), mid: ap(sky.mid), hor: ap(sky.hor) };
}

var SEV = { clear:0, partly:0.12, cloudy:0.46, fog:0.5, rain:0.66, snow:0.44, thunder:0.82 };
// Bad weather pulls the sky toward one gray, darker at night and under rain.
function grade(sky, S) {
    if (S.sev <= 0) return sky;
    var slate = lc([34,42,70], S.storming ? [74,84,112] : S.raining ? [106,118,140] : [146,158,178], S.dl), m = S.sev * 0.92;
    return { top: lc(sky.top,slate,m), mid: lc(sky.mid,slate,m), hor: lc(sky.hor,lc(slate,[232,234,238],0.35*S.dl),m*0.8) };
}
// 0 at night, 1 by day, one ramp through each twilight.
function daylight(h) {
    function ease(x) { x = clamp(x, 0, 1); return x * x * (3 - 2 * x); }
    return ease((h - SUNR + 1.2) / 1.5) * ease((SUNS + 1.2 - h) / 1.5);
}

// Paints of the land by season: [deep, mid, lit] in white light.
var LAND = {
    field: {
        spring: [[84,122,62],[136,168,84],[214,196,150]],
        summer: [[150,120,54],[214,178,86],[240,222,168]],
        autumn: [[112,84,58],[170,126,76],[222,192,146]],
        winter: [[98,92,82],[146,136,112],[206,196,176]],
        snow:   [[136,160,206],[212,222,240],[242,238,238]]
    },
    plain: {
        spring: [[46,84,64],[122,160,92],[188,202,122]],
        summer: [[44,82,60],[140,162,88],[226,196,106]],
        autumn: [[92,66,52],[160,132,84],[214,168,92]],
        winter: [[66,68,74],[128,130,114],[176,170,144]],
        snow:   [[78,92,124],[200,212,236],[240,242,248]]
    },
    trees: {
        spring: [[34,72,56],[94,146,70],[186,204,104]],
        summer: [[20,60,58],[54,122,72],[164,194,88]],
        autumn: [[98,50,38],[206,122,44],[248,194,86]],
        winter: [[52,46,54],[110,94,86],[172,150,126]],
        snow:   [[56,62,84],[140,152,180],[244,246,252]]
    }
};
var RIDGE = [[78,94,142],[132,146,184],[206,204,214]], RIDGE_SNOW = [[104,122,168],[182,194,222],[248,248,252]];
var MILL = [[70,46,50],[158,112,88],[246,226,196]];

// Weights of the four seasons, sum 1. Southern latitudes run half a year ahead.
function seasons(doy, lat) {
    var a = 2 * Math.PI / 365 * (doy - 81) + (lat < 0 ? Math.PI : 0), s = Math.sin(a), c = Math.cos(a);
    var w = { summer: Math.max(0, s), winter: Math.max(0, -s), spring: Math.max(0, c), autumn: Math.max(0, -c) };
    var sum = w.summer + w.winter + w.spring + w.autumn;
    for (var k in w) w[k] /= sum;
    return w;
}
function inSeason(paints, weights) {
    return [0,1,2].map(function (i) {
        var lab = [0,0,0];
        for (var k in weights) {
            var l = _toLab(paints[k][i]);
            for (var j = 0; j < 3; j++) lab[j] += l[j] * weights[k];
        }
        return _fromLab(lab);
    });
}
// Paint under a colored light, seen through air. haze: 0 paint alone, 1 air alone.
function ramp(paints, light, air, haze) {
    return paints.map(function (c) {
        return paintColor(lc([c[0]*light[0]/255, c[1]*light[1]/255, c[2]*light[2]/255], air, haze || 0));
    });
}

// Sun, moon and the light over the scene. x in shares of the width, y and r in px,
// disc and light: strengths. low: 0 noon .. 1 horizon and night, warms every color.
// Past the horizon the sun fades over the twilight, then the moon takes over the light.
function bodies(hour, h, sev, altScale, phase) {
    var topY = h * 0.13, foot = h * 0.72, a = clamp(1-sev*0.9,0,1);
    // p: share of the day passed. np: share of the night passed. dark: hours to the nearer end of the night.
    var p = clamp((hour-SUNR)/(SUNS-SUNR),0,1), nh = hour < SUNR ? hour+24 : hour, np = clamp((nh-SUNS)/(SUNR+24-SUNS),0,1);
    var dark = isDay(hour) ? 0 : Math.min(nh-SUNS, SUNR+24-nh), dusk = clamp(1-dark/1.2,0,1);
    // The noon-sun fraction scales the height: low in winter, still clear of the ridge.
    var arc = Math.sin(p*Math.PI), low = 1-arc;
    var sun = { x: p, y: foot - arc*(0.25+0.75*altScale)*(foot-topY) + dark*h*0.12, r: h*(0.058 + 0.026*low), disc: a*(1-sev*0.75)*dusk };
    var moon = { x: np, y: foot - Math.sin(np*Math.PI)*(foot-topY), r: h*0.058, disc: isDay(hour) ? 0 : (1-sev*0.62)*clamp(dark/0.8,0,1) };
    // Light tracks illumination: a full moon halos brightly, a new moon barely.
    var litFrac = (1 - Math.cos(2*Math.PI*phase)) / 2, sunlit = dusk > 0, from = sunlit ? sun : moon;
    return { sun: sun, moon: moon, low: low, sunlit: sunlit, lightX: from.x, lightY: from.y,
             light: sunlit ? 0.9*a*dusk*dusk : (1-sev*0.7)*(0.08+0.42*litFrac)*clamp(dark-1.2,0,1) };
}

// Colors of every layer: a [deep, mid, lit] ramp each, and the light on them.
function palette(sky, bodies, S, weights) {
    var gray = [188,196,212], snowing = S.snowing, wet = S.storming ? 0.66 : S.raining ? 0.8 : 1;
    var day = lc(lc([255,250,240], sky.hor, 0.6*bodies.low), gray, S.sev*0.6);
    var light = shade(lc([58,72,122], day, S.dl), wet);
    var air = S.fogging ? lc([74,86,118], lc([222,226,230], sky.hor, 0.35), S.dl) : lc(sky.hor, sky.mid, 0.45);
    if (S.fogging)
        sky = { top: lc(sky.top, air, 0.35), mid: lc(sky.mid, air, 0.7), hor: air };
    var murk = S.fogging ? 0.5 : (S.raining || snowing ? 0.22 : 0);
    function land(kind) { return inSeason(LAND[kind], snowing ? { snow: 1 } : weights); }
    var warm = bodies.low*bodies.low;
    var glow = bodies.sunlit ? lc([255,252,238], [255,196,122], warm) : [176,196,230];
    var core = lc([255,253,240], [255,98,62], warm), ring = lc([255,218,138], [255,170,92], warm);
    var storm = S.storming ? [66,74,102] : S.raining ? [84,94,120] : [164,172,190];
    var cloudLit = lc(lc([255,253,248], sky.hor, 0.55*bodies.low), storm, S.sev*0.85), cloudDeep = lc(lc([164,190,222], sky.mid, 0.6*bodies.low), shade(storm, 0.66), S.sev*0.9);
    var nightLit = shade(lc([104,122,166], sky.mid, 0.25), 1 - S.sev*0.3), nightDeep = [38,50,92];
    var top = lc(nightLit, cloudLit, S.dl), under = lc(nightDeep, cloudDeep, S.dl);
    if (S.fogging) { top = lc(top, air, 0.55); under = lc(under, air, 0.65); }
    return {
        sky: [paintColor(sky.top), paintColor(sky.mid), paintColor(sky.hor)],
        sun: [paintColor(lc(sky.mid, ring, 0.6)), paintColor(ring), paintColor(core)],
        moon: [paintColor([92,116,172]), paintColor([170,186,216]), paintColor([248,244,226])],
        ridge: ramp(snowing ? RIDGE_SNOW : RIDGE, light, air, clamp(0.36 + murk, 0, 0.88)),
        plain: ramp(land("plain"), light, air, 0.14 + murk),
        field: ramp(land("field"), light, air, murk*0.35),
        trees: ramp(land("trees"), light, air, 0.04 + murk*0.4),
        mill: ramp(MILL, light, air, 0.04 + murk*0.4),
        cloud: [paintColor(under), paintColor(lc(under, top, 0.6)), paintColor(top)],
        fog: ramp([[196,206,220],[222,226,232],[246,244,240]], light, air, 0.3),
        glow: paintColor(glow, bodies.light),
        // Light on the land below the sun.
        shine: paintColor(lc(glow, core, 0.4), bodies.light*(bodies.sunlit ? 0.16 + 0.3*bodies.low : 0.3)),
        flash: paintColor([255,250,226], 1)
    };
}

// Derived scene values, computed once per input change and read by every layer.
function scene(h, inp) {
    var base = inp.base;
    // Warp into the reference frame once; sun arc, gradient and day/night all read it.
    var hour = warp(inp.hour, inp.sr, inp.ss);
    // Seasonal solar geometry from place + date: noon sun height and hue cast.
    var sol = (isFinite(inp.lat) && isFinite(inp.doy)) ? solar(inp.doy, inp.lat) : { altScale: 1, season: 0 };
    var sev = SEV[base] || 0, dl = daylight(hour);
    // Wind -> horizontal drift factor, +right. ~1 at 30 km/h from due west; sign
    // flips for an easterly. windDir is the meteorological direction wind blows FROM.
    var windX = -Math.sin((inp.windDir || 0) * Math.PI / 180) * ((inp.wind || 0) / 30);
    // Cloud count from actual cloud_cover, floored to the base's character so rain/thunder
    // stay heavy and a "clear" sky can still carry a wisp at high cover.
    var cloudFloor = ({ clear:0, partly:2, cloudy:4, fog:2, rain:5, snow:4, thunder:6 }[base] || 0);
    // Rain count from precip mm: a floor keeps a rain/thunder code visible even at 0 mm,
    // and it climbs with intensity toward a downpour.
    var rainFloor = base === "thunder" ? 90 : 45;
    var raining = base === "rain" || base === "thunder";
    var S = {
        sev: sev, dl: dl,
        starAlpha: (1 - dl) * (1 - sev * 0.7),
        cloudCount: clamp(Math.max(Math.round((inp.cloud || 0) * 9), cloudFloor), 0, 9),
        cloudOpacity: { clear:0.85, partly:0.97 }[base] || 0.97,
        // Drift scales with wind and keeps the cloud's own base speed as a calm floor.
        driftMag: 0.4 + Math.abs(windX) * 1.6,
        driftDir: windX < 0 ? -1 : 1,
        // Degrees per frame. A mill faces the wind, so speed alone counts.
        sailTurn: 0.4 + clamp((inp.wind || 0) / 30, 0, 2) * 4,
        birds: (base === "clear" || base === "partly") && isDay(hour),
        raining: raining,
        rainCount: raining ? Math.round(clamp(rainFloor + (inp.precip || 0) * 26, rainFloor, 170)) : 0,
        slant: 1.5 + windX * 4,   // horizontal advance per frame, signed by wind
        snowing: base === "snow",
        snowCount: Math.round(clamp(30 + (inp.snow || 0) * 40, 30, 95)),
        gust: windX * 1.2,   // steady sideways push from wind, over the gentle sway
        fogging: base === "fog",
        storming: base === "thunder"
    };
    S.bodies = bodies(hour, h, sev, sol.altScale, inp.moon || 0);
    S.colors = palette(grade(tintSeason(skyAt(hour), sol.season), S), S.bodies, S, seasons(inp.doy || 81, inp.lat || 0));
    return S;
}

// Edge darkening over everything, an ellipse as wide as the scene. Size alone shapes it.
function paintVignette(ctx, w, h) {
    ctx.clearRect(0, 0, w, h);
    ctx.save();
    ctx.scale(w / 2, h / 2);
    var vg = ctx.createRadialGradient(1, 0.95, 0.72, 1, 0.95, 1.42);
    vg.addColorStop(0, "rgba(16,14,40,0)"); vg.addColorStop(1, "rgba(16,14,40,0.34)");
    ctx.fillStyle = vg; ctx.fillRect(0, 0, 2, 2);
    ctx.restore();
}

// Glow around the bolt: stacked wide strokes, widest and faintest first; a blur per frame
// would cost more than the rest of the scene.
var BOLT_GLOW = [[16,[255,246,180],0.12], [9,[255,246,200],0.26]];

// A bolt from the clouds to the land. P.boltPts: its middle line. P.boltBody: outline of the
// stroke, broad at the top, ragged along the edges and thin at the foot.
function strike(w, h, P) {
    var x = Math.random()*w*0.6 + w*0.2, y = h*0.12, n = 9, mid = [], left = [], right = [];
    P.boltX = x / w;
    for (var k = 0; k <= n; k++) {
        var half = (1 - k / n) * h * 0.017 + 0.4;
        mid.push(Qt.point(x, y));
        left.push(Qt.point(x - half * (0.4 + Math.random()), y));
        right.unshift(Qt.point(x + half * (0.4 + Math.random()), y + Math.random()*3));
        x += (Math.random()-0.5)*h*0.17; y += h*0.6/n;
    }
    P.boltPts = mid; P.boltBody = left.concat(right, [left[0]]); P.flash = 1;
}

// Advances flash decay and bolt timing on wall-clock time. Returns true on a new strike,
// whose path then stays fixed for the strike's life: re-rolling it per frame reads as static.
function stepStorm(P, w, h) {
    if (P.nextBolt === undefined) { P.flash = 0; P.nextBolt = BOLT_GAP_MS + Math.random()*BOLT_JITTER_MS; }
    // Clamp covers menu reopen after a long close, where P carries a stale timestamp.
    var now = Date.now(), dt = P.t ? clamp(now - P.t, 0, 120) : 33;
    P.t = now;
    if (P.flash > 0) {
        P.flash -= dt / FLASH_MS;
        return false;
    }
    P.nextBolt -= dt;
    if (P.nextBolt > 0) return false;
    P.nextBolt = BOLT_GAP_MS + Math.random()*BOLT_JITTER_MS;
    strike(w, h, P);
    return true;
}
