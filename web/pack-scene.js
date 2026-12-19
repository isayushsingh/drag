// The 3D cigarette pack. Knows nothing about macOS, usage sources or page layout.
// Usage: const pack = DragPack.create(canvas, {warnings, layout, calm})
//   pack.setApps([{name, lit, icon}])  five cigarettes; name '' = a plain spare, lit = has usage, so it burns,
//                                icon = optional image URL printed above the name
//   pack.setLeft(i, 0..1)        how much is left; a lit cigarette's length shows it
//   pack.smoke(ms)  pack.puff(i) smoke drifts for a while; puff = a draw on one cigarette
//   layout(): {pack:{x,y,w,h}}   CSS px inside the canvas
//   state:    {hov, shut, warn, mx, my}  write to it, then call wake()
// It renders only while something is moving or smoking, then stops completely; idle embers are a still frame.
(() => {
const T = THREE;

// ---- look: change these first -------------------------------------------
const LOOK = {
  red: '#720910',        // printed card
  redWorn: '#a8504f',    // where creases have rubbed the ink
  ink: '#efe8da',
  gold: '#b08a4c',
  paper: '#ece7dc',
  cork: '#bd7c3b',
  grain: 26,             // per-pixel noise on print, 0 to 40
  wrinkle: 0.06,        // crease depth (bump scale)
  roughness: 0.86,       // 1 = fully matte
  exposure: 1.0,
};
// pack size, roughly centimetres
const PW = 5.5, D = 2.6, h = D / 2, F = 6.2, B = 7.25, H = 8.8, t = 0.05;
const R_CIG = 0.46, CORK = 2.3, SLOTS = 5;
// App cigarettes stand lit end up. Their tip sits between these heights (pack units) from empty to full.
const BASE = .3, TIP_EMPTY = 8.35, TIP_FULL = 10.6, TIP_SHUT = 8.2, LABEL = 2.15, ICON = .8;
const FACE = .4; // turns the printing on each cigarette toward the viewer, against the pack's own turn
const RIM = 7.25;
// TIP_SHUT: lit tips carry ~.45 of ember and ash above them, and the closed lid's inside is at ~8.73 // top of the inner frame: paper below this is hidden, so the name squeezes into what shows

let seed = 11;
const rnd = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
const canvas = (w, hh) => { const c = document.createElement('canvas'); c.width = w; c.height = hh; return c; };
const texture = (c, srgb = true) => { const x = new T.CanvasTexture(c); if (srgb) x.encoding = T.sRGBEncoding; x.anisotropy = 8; return x; };
const mat = o => { const m = new T.MeshStandardMaterial(Object.assign({ roughness: LOOK.roughness, envMapIntensity: 0.55 }, o)); m.color.convertSRGBToLinear(); return m; };

function noise(g, w, hh, amount) {
  const d = g.getImageData(0, 0, w, hh), p = d.data;
  for (let i = 0; i < p.length; i += 4) { const n = (rnd() + rnd() - 1) * amount; p[i] += n; p[i + 1] += n; p[i + 2] += n; }
  g.putImageData(d, 0, 0);
}

// Random crease lines shared by the colour map (worn ink) and the bump map (relief).
function creases(w, hh, n) {
  const out = [];
  for (let i = 0; i < n; i++) {
    // most creases start at an edge, like a pack carried in a pocket
    const edge = rnd() < 0.75; let x = edge ? (rnd() < 0.5 ? 0 : w) : rnd() * w, y = rnd() * hh;
    let a = edge ? (x ? Math.PI : 0) + (rnd() - 0.5) * 1.7 : rnd() * 6.28; const pts = [[x, y]];
    const k = 4 + (rnd() * 7 | 0), step = Math.min(w, hh) * (0.03 + rnd() * 0.06);
    for (let j = 0; j < k; j++) { a += (rnd() - 0.5) * 0.7; x += Math.cos(a) * step; y += Math.sin(a) * step; pts.push([x, y]); }
    out.push({ pts, s: 0.35 + rnd() * 0.65 });
  }
  return out;
}
const trace = (g, c, dx = 0, dy = 0) => { g.beginPath(); c.pts.forEach(([x, y], i) => i ? g.lineTo(x + dx, y + dy) : g.moveTo(x + dx, y + dy)); g.stroke(); };

function bump(w, hh, lines) {
  const c = canvas(w, hh), g = c.getContext('2d'); g.fillStyle = '#808080'; g.fillRect(0, 0, w, hh); g.lineCap = g.lineJoin = 'round';
  // soft dents
  for (let i = 0; i < 26; i++) {
    const x = rnd() * w, y = rnd() * hh, r = (0.08 + rnd() * 0.2) * Math.max(w, hh), v = rnd() < 0.5 ? '255,255,255' : '0,0,0';
    const q = g.createRadialGradient(x, y, 0, x, y, r); q.addColorStop(0, `rgba(${v},.17)`); q.addColorStop(1, `rgba(${v},0)`); g.fillStyle = q; g.fillRect(0, 0, w, hh);
  }
  lines.forEach(l => {
    for (const [wd, al] of [[22, .07], [12, .12], [5, .25]]) { g.lineWidth = wd; g.strokeStyle = `rgba(255,255,255,${al * l.s})`; trace(g, l, -wd * .4, -wd * .4); g.strokeStyle = `rgba(0,0,0,${al * l.s})`; trace(g, l, wd * .4, wd * .4); }
  });
  noise(g, w, hh, 34); return texture(c, false);
}

// A printed, creased, grainy face. draw(g,w,h) adds the artwork under the wear.
function printed(w, hh, base, worn, n, draw) {
  const c = canvas(w, hh), g = c.getContext('2d'), lines = creases(w, hh, n);
  const paint = () => {
    const keep = seed; seed = 4242;
    g.setTransform(1, 0, 0, 1, 0, 0); g.globalAlpha = 1; g.fillStyle = base; g.fillRect(0, 0, w, hh);
    if (draw) { g.save(); draw(g, w, hh); g.restore(); }
    g.lineCap = g.lineJoin = 'round'; g.strokeStyle = worn;
    lines.forEach(l => { g.globalAlpha = .28 * l.s; g.lineWidth = 2.2; trace(g, l); g.globalAlpha = .07 * l.s; g.lineWidth = 11; trace(g, l); });
    // rubbed edges
    g.globalAlpha = .5; for (let i = 0; i < 420; i++) { const e = rnd() * 4 | 0, k = rnd(), q = rnd() ** 4 * 14, L = 3 + rnd() * 16; g.fillStyle = worn; e < 2 ? g.fillRect(k * w, e ? hh - q : q, L, 1.5) : g.fillRect(e < 3 ? q : w - q, k * hh, 1.5, L); }
    g.globalAlpha = 1; noise(g, w, hh, LOOK.grain); seed = keep;
  };
  paint(); const map = texture(c);
  return { map, bumpMap: bump(w >> 1, hh >> 1, lines.map(l => ({ s: l.s, pts: l.pts.map(p => [p[0] / 2, p[1] / 2]) }))), repaint() { paint(); map.needsUpdate = true; } };
}

function curl(g, x, y, s) { g.beginPath(); g.moveTo(x - s, y + s * .1); g.bezierCurveTo(x - s * .55, y - s * .45, x - s * .25, y + s * .45, x + s * .15, y); g.bezierCurveTo(x + s * .45, y - s * .33, x + s * .7, y - s * .2, x + s, y - s * .02); g.stroke(); }

function create(cv, { warnings, layout, calm = false }) {
  const state = { hov: -1, shut: false, warn: 0, mx: 0, my: 0, smokeUntil: 0, smokeAlways: false, puff: -1, puffUntil: 0 };
  const R = new T.WebGLRenderer({ canvas: cv, alpha: true, antialias: true, powerPreference: 'low-power' });
  R.setPixelRatio(Math.min(devicePixelRatio, 2)); R.setClearColor(0, 0);
  R.outputEncoding = T.sRGBEncoding; R.toneMapping = T.ACESFilmicToneMapping; R.toneMappingExposure = LOOK.exposure;
  R.shadowMap.enabled = true; R.shadowMap.type = T.PCFSoftShadowMap; R.shadowMap.autoUpdate = false; // redrawn only when the pack or a cigarette moves, not for smoke
  const S = new T.Scene(), cam = new T.PerspectiveCamera(24, 1, 1, 200), DIST = 40;

  // Light: one large soft window, weak fill. No hard softboxes, so nothing looks glossy.
  { const e = new T.Scene(), p = (x, y, z, a, b, v) => { const m = new T.Mesh(new T.PlaneGeometry(a, b), new T.MeshBasicMaterial({ color: new T.Color(v, v, v), side: 2 })); m.position.set(x, y, z); m.lookAt(0, 0, 0); e.add(m); };
    e.add(new T.Mesh(new T.SphereGeometry(40, 16, 12), new T.MeshBasicMaterial({ color: 0x77777a, side: 1 })));
    p(-18, 12, 12, 24, 24, 2.6); p(0, 24, 0, 30, 24, 2.2); p(20, 2, 8, 10, 24, 1.1); p(0, -20, 6, 30, 12, .25);
    S.environment = new T.PMREMGenerator(R).fromScene(e, .04).texture; }
  const key = new T.DirectionalLight(0xfff1e2, 1.9); key.position.set(-13, 12, 13); key.castShadow = true;
  key.shadow.mapSize.set(2048, 2048); key.shadow.radius = 5; key.shadow.bias = -.0006; key.shadow.normalBias = .03;
  Object.assign(key.shadow.camera, { left: -16, right: 16, top: 14, bottom: -14, near: 1, far: 60 }); S.add(key, key.target);

  const add = (p, g, m, x = 0, y = 0, z = 0) => { const o = new T.Mesh(g, m); o.position.set(x, y, z); o.castShadow = o.receiveShadow = true; p.add(o); return o; };
  const box = (a, b, c) => new T.BoxGeometry(a, b, c);
  const sweep = (pts, w, b) => { const g = new T.ExtrudeGeometry(new T.Shape(pts.map(p => new T.Vector2(...p))), { depth: w - 2 * b, bevelEnabled: b > 0, bevelSize: b, bevelThickness: b, bevelOffset: -b, bevelSegments: 4 }); g.rotateY(-Math.PI / 2); g.translate(w / 2 - b, 0, 0); return g; };
  const cardMat = (f, o) => mat(Object.assign({ map: f.map, bumpMap: f.bumpMap, bumpScale: LOOK.wrinkle, polygonOffset: true, polygonOffsetFactor: -2 }, o));

  const red = mat({ color: LOOK.red }), redIn = mat({ color: LOOK.paper }), dark = mat({ color: 0x241d1a, roughness: 1 });
  const whiteFace = printed(512, 256, LOOK.paper, '#b8afa0', 12), white = cardMat(whiteFace);
  whiteFace.map.wrapS = whiteFace.map.wrapT = whiteFace.bumpMap.wrapS = whiteFace.bumpMap.wrapT = T.RepeatWrapping;
  whiteFace.map.repeat.set(.18, .3); whiteFace.bumpMap.repeat.set(.18, .3);

  const tilt = new T.Group(), pack = new T.Group(), hit = []; tilt.add(pack); S.add(tilt); pack.position.y = -5.3;

  // body
  hit.push(add(pack, sweep([[-h, 0], [h, 0], [h, F], [-h, B]], PW, .07), red));
  { const top = add(pack, new T.PlaneGeometry(PW - .2, Math.hypot(D, B - F) - .12), dark, 0, (F + B) / 2 + .012, 0); top.rotation.x = -Math.PI / 2 + Math.atan2(B - F, D); }
  // inner frame with the thumb cut-out
  { const s = new T.Shape(), x = PW / 2 - .09; s.moveTo(-x, 5.6); s.lineTo(x, 5.6); s.lineTo(x, 7.2); s.lineTo(2, 7.2); s.bezierCurveTo(1.6, 7.2, 1.7, 6.6, 1.2, 6.6); s.lineTo(-1.2, 6.6); s.bezierCurveTo(-1.7, 6.6, -1.6, 7.2, -2, 7.2); s.lineTo(-x, 7.2);
    hit.push(add(pack, new T.ExtrudeGeometry(s, { depth: .04, bevelEnabled: false }), white, 0, 0, h - .11));
    for (const q of [-1, 1]) hit.push(add(pack, sweep([[-h + .5, 6], [h - .07, 6], [h - .07, 7.2], [-h + .5, 7.6]], .04, 0), white, q * (PW / 2 - .11))); }

  // lid, hinged at the back edge
  const lid = new T.Group(); lid.position.set(0, B, -h); pack.add(lid);
  { const y = v => v - B, L = (g, m, a, b, c) => { const o = add(lid, g, m, a, b, c); hit.push(o); return o; };
    L(box(PW, H - F, t), red, 0, y((H + F) / 2), D - t / 2); L(box(PW, t, D), red, 0, y(H) - t / 2, h); L(box(PW, H - B, t), red, 0, y((H + B) / 2), t / 2);
    L(box(PW - .1, H - F - t, .02), redIn, 0, y((H + F) / 2) - t / 2, D - t - .01); L(box(PW - .1, .02, D - .1), redIn, 0, y(H) - t - .01, h); L(box(PW - .1, H - B - t, .02), redIn, 0, y((H + B) / 2) - t / 2, t + .01);
    for (const q of [-1, 1]) { L(sweep([[0, 0], [D, y(F)], [D, y(H)], [0, y(H)]], t, 0), red, q * (PW / 2 - t / 2), 0, 0); L(sweep([[t, .02], [D - t, y(F) + .04], [D - t, y(H) - t], [t, y(H) - t]], .02, 0), redIn, q * (PW / 2 - t - .01), 0, 0); } }

  // printed faces, laid just above the card
  const plane = (p, w, hh, f, x, y, z) => { const m = add(p, new T.PlaneGeometry(w, hh), cardMat(f), x, y, z); m.castShadow = false; return m; };
  const front = printed(1100, 1240, LOOK.red, LOOK.redWorn, 26, (g, W) => {
    g.fillStyle = LOOK.ink; g.textAlign = 'center'; g.font = '400 300px "Abril Fatface",Georgia,serif'; g.fillText('Drag', W / 2, 500);
    g.fillStyle = '#0d0a09'; g.fillRect(0, 800, W, 420); g.fillStyle = LOOK.paper; g.fillRect(28, 828, W - 56, 364);
    g.fillStyle = '#0d0a09'; g.font = '600 84px "Instrument Sans",Helvetica,sans-serif';
    const lines = warnings[state.warn], fit = Math.min(1, (W - 130) / Math.max(...lines.map(l => g.measureText(l).width))); // a long line shrinks the font, never spills
    g.font = `600 ${84 * fit | 0}px "Instrument Sans",Helvetica,sans-serif`; lines.forEach((l, i) => g.fillText(l, W / 2, 938 + i * 102));
  });
  plane(pack, PW - .1, F - .1, front, 0, F / 2, h + .004);
  const lidFront = printed(1100, 520, LOOK.red, LOOK.redWorn, 12, (g, W, HH) => { g.strokeStyle = LOOK.gold; g.lineWidth = 15; g.lineCap = 'round'; curl(g, W / 2, HH / 2, 190); });
  plane(lid, PW - .04, H - F - .04, lidFront, 0, (H + F) / 2 - B, D + .004);
  const lidTop = plane(lid, PW - .04, D - .04, printed(1100, 520, LOOK.red, LOOK.redWorn, 10), 0, H - B + .004, h); lidTop.rotation.x = -Math.PI / 2;
  { const m = add(pack, new T.PlaneGeometry(PW - .02, .045), dark, 0, F - .012, h + .007); m.castShadow = false; }  // lid seam
  const side = printed(520, 1240, LOOK.red, LOOK.redWorn, 16, (g, W, HH) => { g.translate(W / 2, HH / 2); g.rotate(-Math.PI / 2); g.fillStyle = LOOK.ink; g.textAlign = 'center'; g.font = '400 170px "Abril Fatface",Georgia,serif'; g.fillText('Drag', -330, 56); g.font = '500 52px "Instrument Sans",sans-serif'; g.fillText('Five models. One habit.', 210, 18); });
  for (const q of [-1, 1]) { const m = plane(pack, D - .14, F - .1, side, q * (PW / 2 + .004), F / 2, 0); m.rotation.y = q * Math.PI / 2; }

  // spare cigarettes, filter up, filling the pack behind the app row: origin at the mouth end, runs down
  const tube = (a, l) => { const g = new T.CylinderGeometry(a, a, l, 48, 1, true); g.rotateY(Math.PI); g.translate(0, -l / 2, 0); return g; };
  const tubeUp = (a, l) => { const g = new T.CylinderGeometry(a, a, l, 48, 1, true); g.rotateY(Math.PI); g.translate(0, l / 2, 0); return g; };
  const corkTex = () => { const c = canvas(1024, 1024), x = c.getContext('2d'), W = 1024, HH = 1024; x.fillStyle = LOOK.cork; x.fillRect(0, 0, W, HH);
    for (let j = 0; j < 2200; j++) { const q = rnd(); x.fillStyle = q < .45 ? 'rgba(226,176,104,.45)' : q < .85 ? 'rgba(140,80,30,.32)' : 'rgba(88,44,14,.4)'; x.beginPath(); x.ellipse(rnd() * W, rnd() * HH, 3 + rnd() * 11, 2 + rnd() * 5, rnd() * 3, 0, 7); x.fill(); }
    noise(x, W, HH, LOOK.grain); return texture(c); };
  const cork = mat({ map: corkTex(), roughness: .85 });
  // Cigarette paper that has been in a pocket: long soft creases, a few sharp folds, fine crinkle. The same lines
  // shade the colour faintly, so the wrinkles read under the soft light, not only in relief.
  const PWR = 512, PHR = 1024, folds = creases(PWR, PHR, 34);
  const wrap = canvas(PWR, PHR), paperC = canvas(PWR, PHR);
  { const g = wrap.getContext('2d'), k = paperC.getContext('2d'); g.fillStyle = '#808080'; g.fillRect(0, 0, PWR, PHR); k.fillStyle = '#f3efe6'; k.fillRect(0, 0, PWR, PHR);
    g.lineCap = k.lineCap = g.lineJoin = 'round';
    folds.forEach(l => { for (const [wd, al] of [[14, .1], [6, .22], [2.5, .4]]) { g.lineWidth = wd; g.strokeStyle = `rgba(0,0,0,${al * l.s})`; trace(g, l); g.strokeStyle = `rgba(255,255,255,${al * l.s})`; trace(g, l, wd * .5, wd * .5); }
      k.lineWidth = 3; k.strokeStyle = `rgba(120,104,84,${.13 * l.s})`; trace(k, l); k.lineWidth = 12; k.strokeStyle = `rgba(120,104,84,${.04 * l.s})`; trace(k, l); });
    for (let i = 0; i < 9; i++) { const y = rnd() * PHR, a = .1 + rnd() * .12; g.fillStyle = `rgba(0,0,0,${a})`; g.fillRect(0, y, PWR, 2); g.fillStyle = `rgba(255,255,255,${a})`; g.fillRect(0, y + 2, PWR, 2); } // rolled-in folds round the tube
    noise(g, PWR, PHR, 46); noise(k, PWR, PHR, 9); }
  const wrapTx = texture(wrap, false), paperTx = texture(paperC);
  for (const t of [wrapTx, paperTx]) { t.wrapS = t.wrapT = T.RepeatWrapping; t.repeat.set(1, 3); }
  const paper = mat({ map: paperTx, roughness: .95, bumpMap: wrapTx, bumpScale: .05 });
  // The ember: fire red, with darker char and a few hot orange specks. Bright emissive turns orange in the tone mapper, so keep it moderate.
  const emberC = canvas(256, 64); { const g = emberC.getContext('2d'); g.fillStyle = '#c0300c'; g.fillRect(0, 0, 256, 64);
    for (let i = 0; i < 260; i++) { const q = rnd(); g.fillStyle = q < .4 ? 'rgba(40,6,2,.5)' : q < .85 ? 'rgba(230,50,12,.7)' : 'rgba(255,140,50,.85)'; g.beginPath(); g.ellipse(rnd() * 256, rnd() * 64, 2 + rnd() * 7, 1 + rnd() * 3, 0, 0, 7); g.fill(); } }
  const emberTx = texture(emberC);
  const speckle = (base, dots, n) => { const c = canvas(128, 128), g = c.getContext('2d'); g.fillStyle = base; g.fillRect(0, 0, 128, 128); for (let i = 0; i < n; i++) { g.fillStyle = dots[rnd() * dots.length | 0]; g.fillRect(rnd() * 128, rnd() * 128, 2 + rnd() * 3, 2); } return mat({ map: texture(c), roughness: 1 }); };
  const fibre = speckle('#e9e2d3', ['#ffffff88', '#a99d8866'], 1500);
  const tobacco = speckle('#6b3f1d', ['#9a6230aa', '#3a1f0caa', '#b98345aa'], 2200);
  const ashC = canvas(256, 128); { const g = ashC.getContext('2d'); g.fillStyle = '#85817d'; g.fillRect(0, 0, 256, 128); for (let i = 0; i < 900; i++) { const v = 40 + rnd() * 190 | 0; g.fillStyle = `rgba(${v},${v},${v},.5)`; g.fillRect(rnd() * 256, rnd() * 128, 3 + rnd() * 14, 2 + rnd() * 3); } }
  const ashM = mat({ map: texture(ashC), roughness: 1 });

  { const g = tube(.4, 2), cg = new T.CircleGeometry(.4, 28);
    for (const [z, n] of [[-.06, 6], [-.82, 6]]) for (let i = 0; i < n; i++) { const c = new T.Group(); c.position.set((i - (n - 1) / 2) * .86, 7.72 + rnd() * .12, z); pack.add(c); add(c, g, cork); const k = add(c, cg, fibre); k.rotation.x = -Math.PI / 2; } }

  // The name is printed on the paper just under the ash, reading upward, and moves down as the cigarette burns.
  // Canvas width wraps the tube; the middle of the canvas faces the viewer.
  const LW = 1280, LH = Math.round(LW * LABEL / (2 * Math.PI * R_CIG));
  // len: how much of the sleeve shows. A long name shrinks evenly to fit it; the sleeve is cropped from the top, never squashed.
  const paintLabel = (c, name, len = LABEL) => { const x = c.ctx; c.len = len; x.clearRect(0, 0, LW, LH); c.label.needsUpdate = true; if (!name) return;
    x.save(); x.translate(LW / 2, LH - 40); x.rotate(-Math.PI / 2); x.fillStyle = LOOK.red; x.textBaseline = 'alphabetic'; x.font = '600 118px "Instrument Sans",Helvetica,sans-serif';
    // centre the letters themselves (not the font box) on the tube's front line, the same line as the icon
    const m = x.measureText(name), fit = Math.min(1, (LH * len / LABEL - 80) / m.width); x.scale(fit, fit); x.fillText(name, 0, (m.actualBoundingBoxAscent - m.actualBoundingBoxDescent) / 2); x.restore(); };

  // The app icon, upright, printed just under the ash. Fixed size: it moves down as the cigarette burns but never squeezes.
  const IW = 1280, IH = Math.round(IW * ICON / (2 * Math.PI * R_CIG));
  const paintIcon = (c, url) => { const x = c.ctx; x.clearRect(0, 0, IW, IH); c.icon.needsUpdate = true; c.has = false; c.url = url; if (!url) return;
    const img = new Image(); img.onload = () => { if (c.url !== url) return; const d = IH - 24; x.clearRect(0, 0, IW, IH); x.globalAlpha = .94; x.drawImage(img, IW / 2 - d / 2, 12, d, d); x.globalAlpha = 1;
      noise(x, IW, IH, LOOK.grain * .5); c.icon.needsUpdate = true; c.has = true; wake(); }; img.src = url; };

  const ag = new T.CylinderGeometry(R_CIG - .14, R_CIG - .03, .26, 40, 6); ag.translate(0, .13, 0); { const P = ag.attributes.position;
    for (let j = 0; j < P.count; j++) { const X = P.getX(j), Y = P.getY(j), Z = P.getZ(j), th = Math.atan2(Z, X), k = 1 + .04 * Math.sin(th * 5 + Y * 17) + .03 * Math.sin(th * 9 - Y * 31); P.setX(j, X * k); P.setZ(j, Z * k); } ag.computeVertexNormals(); }
  const ashTop = new T.CircleGeometry(R_CIG - .14, 32);

  const C = [...Array(SLOTS)].map((_, i) => {
    const g = new T.Group(), body = add(g, tubeUp(R_CIG + .006, CORK), cork), pp = add(g, tubeUp(R_CIG, 1), paper, 0, CORK), tip = new T.Group(); g.add(tip);
    const lc = canvas(LW, LH), label = texture(lc), ic = canvas(IW, IH), icon = texture(ic);
    const badge = add(tip, tubeUp(R_CIG + .005, ICON), mat({ map: icon, transparent: true, alphaTest: .05, roughness: .9, depthWrite: false }), 0, -ICON - .12); badge.castShadow = false; badge.rotation.y = FACE;
    const sleeve = add(tip, tubeUp(R_CIG + .004, 1), mat({ map: label, transparent: true, alphaTest: .05, roughness: .95, depthWrite: false, bumpMap: wrapTx, bumpScale: .05 })); sleeve.castShadow = false; sleeve.rotation.y = FACE;
    // lit end: charred ring, ember, a short cone of ash; unlit end: tobacco
    const lit = new T.Group(); tip.add(lit);
    add(lit, tubeUp(R_CIG + .003, .06), mat({ color: 0x2a1710, roughness: 1 }), 0, -.06);
    const em = add(lit, tubeUp(R_CIG - .004, .2), new T.MeshStandardMaterial({ color: 0x1a0200, emissive: 0xff2a08, emissiveMap: emberTx, emissiveIntensity: 1.5, roughness: 1 }), 0, 0);
    const ash = add(lit, ag, ashM, 0, .17); const top = add(ash, ashTop, ashM, 0, .26); top.rotation.x = -Math.PI / 2;
    const raw = add(tip, new T.CircleGeometry(R_CIG, 40), tobacco, 0, .001); raw.rotation.x = -Math.PI / 2;
    const parts = [body, pp, sleeve, badge, ash, em]; parts.forEach(m => m.userData.i = i); pack.add(g);
    return { g, parts, pp, tip, lit, raw, em, ash, sleeve, badge, lc: Object.assign(lc, { ctx: lc.getContext('2d'), label, len: LABEL }), ic: Object.assign(ic, { ctx: ic.getContext('2d'), icon, url: '' }), name: '', burns: false, left: 1, p: 1, l: 0, x: (i - (SLOTS - 1) / 2) * .985 };
  });

  const soft = rgb => { const c = canvas(128, 128), g = c.getContext('2d'), q = g.createRadialGradient(64, 64, 0, 64, 64, 64); q.addColorStop(0, `rgba(${rgb},1)`); q.addColorStop(.4, `rgba(${rgb},.45)`); q.addColorStop(1, `rgba(${rgb},0)`); g.fillStyle = q; g.fillRect(0, 0, 128, 128); return texture(c); };
  const sprite = (tx, op, o = {}) => { const s = new T.Sprite(new T.SpriteMaterial(Object.assign({ map: tx, transparent: true, opacity: op, depthWrite: false }, o))); S.add(s); return s; };
  // Smoke: many small, very soft puffs that overlap into one thin wisp; a few big ones read as blobs over a dark desktop.
  const wisp = (() => { const c = canvas(128, 128), g = c.getContext('2d'), q = g.createRadialGradient(64, 64, 0, 64, 64, 64);
    [[0, .55], [.3, .3], [.6, .09], [1, 0]].forEach(([o, a]) => q.addColorStop(o, `rgba(178,178,186,${a})`)); g.fillStyle = q; g.fillRect(0, 0, 128, 128); return texture(c); })();
  const PUFFS = 24;
  C.forEach((c, i) => { c.puffs = [...Array(PUFFS)].map((_, k) => { const s = sprite(wisp, 0); s.userData.a = (k / PUFFS + i * .13) % 1; s.userData.k = k; return s; }); });
  const floor = sprite(soft('12,9,8'), .42);

  let cw = 1, ch = 1, VW = 1, VH = 1;
  const size = () => { cw = cv.clientWidth || 1; ch = cv.clientHeight || 1; R.setSize(cw, ch, false); cam.aspect = cw / ch; cam.position.set(0, 0, DIST); cam.updateProjectionMatrix(); VH = 2 * DIST * Math.tan(cam.fov * Math.PI / 360); VW = VH * cam.aspect; wake(); };
  const world = r => ({ x: ((r.x + r.w / 2) / cw - .5) * VW, y: (.5 - (r.y + r.h / 2) / ch) * VH, w: r.w / cw * VW, h: r.h / ch * VH });
  const pos = { x: 0, y: 0, s: 1, lid: 1, smoke: 0, first: true }, v = new T.Vector3();
  const ease = x => x < .5 ? 4 * x * x * x : 1 - ((-2 * x + 2) ** 3) / 2;

  let raf = 0, last = 0, warnShown = state.warn;
  function frame(now) {
    raf = 0; const dt = last ? Math.min(.05, (now - last) / 1000) : .016; last = now;
    let moving = false; const snap = calm || pos.first;
    const to = (from, target, rate) => { if (snap || Math.abs(target - from) < .0008) return target; moving = true; return from + (target - from) * (1 - Math.exp(-dt * rate)); };
    if (warnShown !== state.warn) { warnShown = state.warn; front.repaint(); }
    const z = world(layout().pack), time = now / 1000;
    pos.x = to(pos.x, z.x, 7); pos.y = to(pos.y, z.y, 7); pos.s = to(pos.s, Math.min(z.h / 12.1, z.w / 8.8), 7); pos.lid = to(pos.lid, state.shut ? 0 : 1, 6);
    const smoking = state.smokeAlways || now < state.smokeUntil; // smokeAlways: demo recording only, it keeps frames running
    pos.smoke = calm ? 0 : to(pos.smoke, smoking ? 1 : 0, smoking ? 2.5 : 1.2);
    tilt.scale.setScalar(pos.s); tilt.position.set(pos.x, pos.y, 0);
    tilt.rotation.x = to(tilt.rotation.x, .27 - state.my * .08, 7); tilt.rotation.y = to(tilt.rotation.y, -.42 + state.mx * .18, 7);
    lid.rotation.x = -1.9 * ease(pos.lid);
    floor.position.set(pos.x, pos.y - 6.1 * pos.s, -3); floor.scale.set(8.6 * pos.s, 1.2 * pos.s, 1);
    // cigarettes sink during the first part of a close (lid still near upright) and rise only once it is mostly open,
    // so the swinging lid never passes through them
    const open = Math.min(1, Math.max(0, (pos.lid - .6) / .4));
    C.forEach((c, i) => {
      c.p = to(c.p, c.burns ? c.left : 1, 2.2); // a change in usage burns down (or regrows after a reset) slowly
      c.l = to(c.l, state.hov === i && c.name && !state.shut ? .45 : 0, 9);
      let tipY = TIP_EMPTY + (TIP_FULL - TIP_EMPTY) * c.p;
      if (tipY > TIP_SHUT) tipY = TIP_SHUT + (tipY - TIP_SHUT) * open; // sinks so the lid can close over it
      const L = tipY - BASE - CORK; c.pp.scale.y = L; c.tip.position.y = CORK + L;
      // sized from the resting length, so name and icon ride up with the cigarette on hover instead of the sleeve stretching
      const room = tipY - RIM - .1, icon = c.ic.has && room >= ICON + .2 + 1.1; // too short for both: keep the name, drop the icon
      const top = icon ? ICON + .2 : .1, ll = Math.min(LABEL, Math.max(1.1, room - top)); c.sleeve.scale.y = ll; c.sleeve.position.y = -ll - top; c.badge.visible = icon;
      c.lc.label.repeat.y = ll / LABEL; // the bottom of the label at its true size
      if (Math.abs(ll - c.lc.len) > .06) paintLabel(c.lc, c.name, ll);
      c.g.position.set(c.x, BASE + c.l, .75);
      const out = c.burns && c.left > .004; c.lit.visible = c.burns; c.em.visible = out; c.raw.visible = !c.burns;
      const flare = state.puff === i && now < state.puffUntil; if (flare) moving = true;
      c.em.material.emissiveIntensity = flare ? 2.3 + .5 * Math.sin(time * 11) : 1.5 + pos.smoke * .3 * Math.sin(time * 2.3 + i * 1.9);
      c.flare = flare; c.out = out;
    });
    if (moving || snap) R.shadowMap.needsUpdate = true; // smoke and ember below cast no shadows
    S.updateMatrixWorld();
    C.forEach((c, i) => {
      const show = c.out && open > .5; c.em.getWorldPosition(v);
      const amount = show ? Math.max(pos.smoke, c.flare ? 1 : 0) * (c.flare ? 1.7 : 1) : 0;
      c.puffs.forEach(p => { if (amount < .002) { p.material.opacity = 0; return; } moving = true; const sc = pos.s, q = p.userData.a = (p.userData.a + dt * (c.flare ? .32 : .2)) % 1;
        const sway = Math.sin(q * 5 + time * .9 + i * 2) * .38 * q + Math.sin(q * 11 - time * 1.3 + p.userData.k) * .08 * q;
        p.position.set(v.x + sway * sc, v.y + (.3 + q * 2.2) * sc, v.z); p.scale.set((.22 + q * 1.2) * sc, (.3 + q * 1.4) * sc, 1); p.material.opacity = .6 * amount * Math.min(1, q * 6) * (1 - q) ** 1.8; });
    });
    pos.first = false; R.render(S, cam);
    if (moving) raf = requestAnimationFrame(frame); else last = 0;
  }
  function wake() { if (!raf) raf = requestAnimationFrame(frame); }

  const ray = new T.Raycaster(), pt = new T.Vector2();
  // what is under a point, in CSS px inside the canvas: null | 'pack' | cigarette index
  function at(x, y) { pt.set(x / cw * 2 - 1, 1 - y / ch * 2); ray.setFromCamera(pt, cam); const o = ray.intersectObjects([...hit, ...C.flatMap(c => c.parts)])[0]; return !o ? null : o.object.userData.i ?? 'pack'; }

  new ResizeObserver(size).observe(cv); size();
  return {
    state, wake, at,
    setApps(list) { C.forEach((c, i) => { const a = list[i] || {}; c.burns = !!(a.name && a.lit); if (c.name !== (a.name || '')) { c.name = a.name || ''; paintLabel(c.lc, c.name, c.lc.len); } const url = a.name && a.icon || ''; if (c.ic.url !== url) paintIcon(c.ic, url); }); wake(); },
    setLeft(i, left) { if (C[i]) C[i].left = Math.max(0, Math.min(1, left)); wake(); },
    smoke(ms) { state.smokeUntil = Math.max(state.smokeUntil, performance.now() + ms); wake(); },
    puff(i) { state.puff = i; state.puffUntil = performance.now() + 2400; this.smoke(4500); },
    get idle() { return !raf; },
  };
}
window.DragPack = { create, LOOK };
})();
