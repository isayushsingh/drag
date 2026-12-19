// Widget behaviour. Swift owns the window and the mouse; this file owns what the pack does.
//
// Swift calls:  drag.pointer(x, y) -> 'none' | 'pack' | 'cig'    drag.leave()    drag.click(x, y)
//               drag.setApps([{id, name, lit}])   drag.setUsage([...])   drag.keepOpen(bool)   drag.smokeAlways(bool, demo only)   drag.card() -> PNG data URL
// JS posts:     {type:'ready'}   {type:'open', id}   {type:'error', message}
// Opened in a normal browser with no Swift behind it, it runs as a preview with sample data.
(() => {
const $ = id => document.getElementById(id);
const native = window.webkit?.messageHandlers?.drag;
const post = m => native ? native.postMessage(m) : console.log('to Swift:', m);

// Three short lines each (23 characters at most), so they fit the printed panel. Deadpan, about AI habits,
// never about real illness or death.
const WARNINGS = [
  ['Prompting seriously', 'harms your ability to', 'write your own emails'],
  ['Asking one more', 'question leads to asking', 'one more question'],
  ['Your friends can tell', 'when a chatbot wrote', 'the birthday message'],
  ['Quitting now greatly', 'increases the risk of', 'having to think'],
  ['You are absolutely', 'right to put', 'this pack down'],
  ['Side effects include', 'em dashes in texts', 'to your mother'],
  ['Switching brands', 'does not count', 'as quitting'],
  ['Pasting the error', 'back into the chat', 'is not debugging'],
  ['Second-hand prompts', 'make your coworkers', 'sound like LinkedIn'],
  ['Regenerating it', 'will not make it', 'any more correct'],
  ['Telling it to think', 'step by step does not', 'count as thinking'],
  ['Great question!', 'Unfortunately, so', 'were the last forty'],
  ['Contains 0% nicotine', 'and 100% of', 'your weekly limit'],
  ['Do not operate heavy', 'spreadsheets without', 'asking first'],
  ['One quick question', 'is how every', 'lost afternoon began'],
  ['Withdrawal symptoms:', 'typing full sentences', 'into a search bar'],
  ['Cold turkey is', 'just a nap until', 'your limit resets'],
  ['Real smokers step', 'outside. You just', 'open a new chat'],
  ['Light one. Copy.', 'Paste. Light another.', 'Ship it to prod'],
  ['Remember writing', 'a first draft', 'yourself? Neither'],
  ['Five apps open.', 'Zero thoughts', 'of your own'],
  ['Users who say thanks', 'to the chatbot', 'are still users'],
  ['Your brain is still', 'installed. Try', 'opening it'],
  ['May cause confident', 'answers to questions', 'you never asked'],
  ['This pack holds', 'more context than', 'your last meeting'],
  ['Inhale the answer.', 'Exhale the confidence.', 'Verify nothing'],
  ['Hitting your limit', 'is not willpower.', 'It is a paywall'],
  ['Keep out of reach', 'of anyone who reads', 'your commit messages'],
  ['Ask your manager if', 'a 4,000 word answer', 'is right for you'],
  ['Every cigarette', 'takes eleven minutes', 'off your attention span'],
  ['Studies show you', 'had it summarise', 'this warning'],
  ['Lighting a new chat', 'does not erase', 'the old mistakes'],
  ['Prompt responsibly.', 'Or at least', 'proofread it'],
  ['It said \"Certainly!\"', 'and you believed it.', 'Again'],
];
const CLOSE_AFTER = 1100;   // ms after the pointer leaves, when the pack is not kept open
const SMOKE_FOR = 5000;     // ms the smoke keeps drifting after the pointer was last over the pack

// Five slots from the setup window. name '' = empty; lit = it has a usage source, so it burns.
let apps = [...Array(5)].map((_, i) => ({ id: String(i), name: '', lit: false }));
// left: 0..1, detail: text for the pill, count + unit: for the daily card, rings: [{label, used, sub}], tokens: today or null,
// age: 'as of 2 hr. ago' when the limits are old
const blank = () => ({ left: 1, detail: '', count: 0, unit: 'opens', rings: [], tokens: null });
let usage = {};
let hov = -1, shut = true, keep = !native, closeT = 0, pack = null;
const NEW_WARNING_AFTER = 30 * 60e3; // ms; a fresh random warning this often (one repaint, nothing in between)
const pickWarning = old => { let n; do n = Math.random() * WARNINGS.length | 0; while (n === old && WARNINGS.length > 1); return n; };
let warn = pickWarning(-1);
setInterval(() => { warn = pickWarning(warn); draw(); }, NEW_WARNING_AFTER);
const use = i => usage[apps[i].id] ||= blank();

function draw() {
  if (!pack) return;
  Object.assign(pack.state, { hov, shut, warn });
  apps.forEach((a, i) => pack.setLeft(i, use(i).left)); pack.wake();
  const tip = $('tip'), on = !shut && hov >= 0;
  if (on) fillPill(hov);
  tip.classList.toggle('on', on);
}
const el = (tag, text, cls) => Object.assign(document.createElement(tag), text != null ? { textContent: text } : {}, cls ? { className: cls } : {});
const short = n => n >= 1e9 ? (n / 1e9).toFixed(1) + 'B' : n >= 1e6 ? (n / 1e6).toFixed(1) + 'M' : n >= 1e4 ? Math.round(n / 1e3) + 'k' : n >= 1e3 ? (n / 1e3).toFixed(1) + 'k' : String(n);
// name and tokens today; then how much of each limit is used, or the plain detail
function fillPill(i) {
  const a = apps[i], u = use(i), top = el('div'), limits = (u.rings || []).filter(r => r.sub !== 'estimate');
  top.append(el('b', a.name));
  if (a.lit && u.tokens != null) top.append(u.tokens ? `  ${short(u.tokens)} tokens today` : '  no tokens today');
  let sub = !a.lit ? '' : limits.length ? limits.map(r => `${Math.round(r.used * 100)}% ${r.label.toLowerCase()}`).join(' · ') + ' used' : u.detail;
  if (sub && limits.length && u.age) sub += ` · ${u.age}`; // old limits say so, never pass as current
  $('tip').replaceChildren(top, ...(sub ? [el('div', sub, 'sub')] : []));
}
function closeSoon() { clearTimeout(closeT); if (!keep) closeT = setTimeout(() => { shut = true; hov = -1; draw(); }, CLOSE_AFTER); }
const target = o => typeof o === 'number' && apps[o].name && !shut ? o : -1;

const drag = window.drag = {
  pointer(x, y) {
    if (!pack) return 'none';
    const o = pack.at(x, y), r = $('panel').getBoundingClientRect();
    if (o !== null) { clearTimeout(closeT); closeT = 0; pack.state.mx = x / r.width * 2 - 1; pack.state.my = 1 - y / r.height * 2; pack.smoke(SMOKE_FOR); }
    else if (!closeT) closeSoon();
    const opening = o !== null && shut; if (opening) shut = false;
    const i = target(o);
    if (opening || i !== hov) { hov = i; draw(); } else if (o !== null) pack.wake();
    return o === null ? 'none' : i >= 0 ? 'cig' : 'pack';
  },
  leave() { hov = -1; if (pack) { pack.state.mx = pack.state.my = 0; draw(); closeSoon(); } },
  // a click on a cigarette opens its app straight away, with a draw on it for show
  click(x, y) {
    const i = target(pack?.at(x, y)); if (i < 0) return;
    pack.puff(i); post({ type: 'open', id: apps[i].id });
  },
  setApps(list) { apps = [...Array(5)].map((_, i) => ({ id: String(i), name: '', lit: false, ...(list[i] || {}) })); if (pack) pack.setApps(apps); draw(); },
  setUsage(list) { list.forEach(u => { usage[u.id] = Object.assign(usage[u.id] || blank(), u); }); if (pack) pack.smoke(2500); draw(); },
  smokeAlways(on) { if (pack) { pack.state.smokeAlways = !!on; pack.wake(); } },
  keepOpen(on) { keep = on; clearTimeout(closeT); if (on) { shut = false; draw(); } else closeSoon(); },
  card,
};

// The picture people post: 1080 x 1350
function card() {
  const c = document.createElement('canvas'), g = c.getContext('2d'); c.width = 1080; c.height = 1350;
  const serif = '"Abril Fatface",Georgia,serif', sans = '"Instrument Sans",system-ui,sans-serif';
  g.fillStyle = DragPack.LOOK.red; g.fillRect(0, 0, 1080, 1350); g.fillStyle = '#efe8da';
  const rows = apps.filter(a => a.name && a.lit).map(a => ({ ...a, ...usage[a.id] })).sort((a, b) => b.count - a.count);
  const total = rows.filter(r => r.unit === 'prompts').reduce((s, r) => s + r.count, 0), max = Math.max(1, ...rows.map(r => r.count));
  g.font = `400 340px ${serif}`; g.fillText(total, 70, 350); g.font = `600 48px ${sans}`; g.fillText('prompts smoked today', 80, 440);
  rows.forEach((r, i) => {
    const y = 560 + i * 92, x = 330, L = 110 + 330 * r.count / max; g.fillStyle = '#efe8da'; g.font = `600 38px ${sans}`; g.textAlign = 'left'; g.fillText(r.name, 80, y + 13);
    g.textAlign = 'right'; g.font = `500 32px ${sans}`; g.fillText(`${r.count} ${r.count === 1 ? r.unit.slice(0, -1) : r.unit}`, 1005, y + 12); g.textAlign = 'left';
    const tube = (a, b, w, l) => { const q = g.createLinearGradient(0, y - 20, 0, y + 20); q.addColorStop(0, b); q.addColorStop(.35, a); q.addColorStop(1, b); g.fillStyle = q; g.fillRect(w, y - 20, l, 40); };
    tube('#d69a52', '#8a5522', x, 90); tube('#fbf8f1', '#bdb5a8', x + 90, L - 90); if (r.count) { g.fillStyle = '#ff5a1f'; g.fillRect(x + L, y - 20, 6, 40); tube('#a5a19c', '#5c5854', x + L + 6, 24); }
  });
  g.fillStyle = '#0d0a09'; g.fillRect(70, 1050, 940, 230); g.fillStyle = '#ece7dc'; g.fillRect(84, 1064, 912, 202); g.fillStyle = '#0d0a09'; g.textAlign = 'center'; g.font = `600 46px ${sans}`;
  WARNINGS[warn].forEach((l, i) => g.fillText(l, 540, 1124 + i * 58));
  return c.toDataURL('image/png');
}

function start() {
  const el = $('panel'), rect = id => { const a = $(id).getBoundingClientRect(), b = el.getBoundingClientRect(); return { x: a.left - b.left, y: a.top - b.top, w: a.width, h: a.height }; };
  pack = DragPack.create($('gl'), { warnings: WARNINGS, calm: matchMedia('(prefers-reduced-motion:reduce)').matches, layout: () => ({ pack: rect('pack') }) });
  pack.setApps(apps); shut = !keep; draw(); post({ type: 'ready' });
}
if (!native) {
  // ?embed: the website's live pack, on a transparent page filling its frame; otherwise a preview on a backdrop
  if (!new URLSearchParams(location.search).has('embed')) document.body.classList.add('preview');
  const p = e => { const b = $('panel').getBoundingClientRect(); return [e.clientX - b.left, e.clientY - b.top]; };
  addEventListener('pointermove', e => { document.body.style.cursor = drag.pointer(...p(e)) === 'cig' ? 'pointer' : ''; }); addEventListener('click', e => drag.click(...p(e)));
  drag.setApps([{ name: 'Claude', lit: true }, { name: 'ChatGPT', lit: true }, { name: 'Gemini', lit: true }, { name: 'Figma', lit: false }, { name: 'Perplexity', lit: true }]);
  drag.setUsage([
    { id: '0', left: .46, detail: '46% left', count: 14, unit: 'prompts', tokens: 4475029, rings: [{ label: 'Session', used: .54, sub: 'in 1h' }, { label: 'Weekly', used: .22, sub: 'Thu' }] },
    { id: '1', left: .3, detail: '30% left', count: 7, unit: 'prompts', tokens: 318400, rings: [{ label: 'Session', used: .7, sub: 'in 3h' }, { label: 'Weekly', used: .41, sub: 'Mon' }] },
    { id: '2', left: .86, detail: '3 opens today (estimate)', count: 3, rings: [{ label: 'Today', used: .14, sub: 'estimate' }] },
    { id: '4', left: .7, detail: '6 opens today (estimate)', count: 6, rings: [{ label: 'Today', used: .3, sub: 'estimate' }] }]);
}
// canvas text needs the fonts before the faces are printed
Promise.all(['400 60px "Abril Fatface"', '500 40px "Instrument Sans"', '600 40px "Instrument Sans"'].map(f => document.fonts.load(f))).catch(() => {}).then(() => { try { start(); } catch (e) { post({ type: 'error', message: String(e) }); } });
})();
