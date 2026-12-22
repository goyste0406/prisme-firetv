/* Lecture des listes d'un fournisseur (M3U, listes JSON Xtream, .gz), morceau par morceau : la mémoire reste stable,
   même avec des centaines de milliers de titres. Aucune adresse de flux ni mot de passe n'est gardé. */
const ADULT = /adult|xxx|porn|\+ ?18|18 ?\+|erotic/i;
const strip = s => s.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
const norm = s => strip(s).replace(/&/g, "et").replace(/[^\p{L}\p{N}]+/gu, "");
const TAGS = /\b(4k|uhd|fhd|full ?hd|hdlight|hdr10\+?|hdr|dv|hd|sd|hevc|h\.?26[45]|x26[45]|1080[pi]?|720p?|2160p?|multi|vostfr|vost|vff|vfq|vfi|vf2?|truefrench|french|web(?:-?dl|rip)?|blu-?ray|bdrip|dvdrip|imax|remux|atmos|10 ?bits?|raw|backup|secours)\b/gi;
const LEAD = /^\s*(?:[\[(|]?\s*(?:FR|FRA|VF|VOSTFR|EN|UK|US|DE|ES|IT|AR|PL|TR|NL|PT|BE|CA|QC|4K)\s*[\])|:\-–]+\s*)+/i;
const FOREIGN = /^\s*[\[(|]?\s*(?:EN|UK|US|USA|DE|GER|ES|ESP|IT|ITA|AR|ARA|PL|POL|TR|TUR|NL|PT|BR|RU|RO|AL|EX-?YU|GR|IN|KR|SE|DK|NO|FI)\s*[\])|:\-–]/;
const FRENCH = /(^|[^a-z])(fr|fra|france|french|vf|vff|vfq|vostfr|francais\w*|truefrench|be|qc)([^a-z]|$)/i;
const FRWORD = /cinema|films?|series|dessins|enfant|jeunesse|documentaire|policier|comedie|nouveaute|animation|aventure|spectacle|horreur|guerre|familial|chaines|sport|info|musique|generaliste/;

let C, seen, t0, bytes, total, lastPost;
function reset() {
  C = { f: kind(), s: kind(), l: kind() }; seen = { flux: 0, adult: 0 }; t0 = Date.now(); bytes = 0; total = 0; lastPost = 0;
}
function kind() { return { ix: new Map(), t: [], k: [], y: [], c: [], a: [], v: [], n: [], s: [], e: [], x: [], cats: new Map(), names: {}, ids: new Set() } }
/* v : 1 SD · 2 720p · 4 1080p · 8 4K · 16 VF · 32 VOSTFR · 64 MULTI */
function flags(n, cat) {
  const z = n + " " + (cat || ""); let v = 0;
  v |= /\b(4k|uhd|2160)/i.test(z) ? 8 : /\b(fhd|1080|full ?hd)/i.test(z) ? 4 : /\b(hd|720)/i.test(z) ? 2 : /\b(sd|480|576)/i.test(z) ? 1 : 4;
  v |= /vost|stfr/i.test(z) ? 32 : /multi/i.test(z) ? 64 : 16; return v;
}
function clean(n) {
  let s = n.replace(LEAD, ""), y = 0;
  const m = s.match(/[\s(\[._-]((?:19[2-9]|20[0-3])\d)(?=[)\]\s._-]|$)(?!.*[\s(\[](?:19[2-9]|20[0-3])\d)/); if (m && m.index > 0) y = +m[1];
  s = s.replace(TAGS, " ").replace(/[ᴴᴰᶠᵁ⁴ᴷˢ]+/g, " "); if (y) s = s.replace(new RegExp("[\\s(\\[._-]*" + y + "[)\\]]?"), " ");
  s = s.replace(/\([\s\-,|]*\)|\[[\s\-,|]*\]/g, " ").replace(/[_|]+/g, " ").replace(/\s{2,}/g, " ").replace(/^[\s\-–:.,]+|[\s\-–:.,]+$/g, "");
  return [s || n.trim(), y];
}
function cat(K, name) { let i = K.cats.get(name); if (i === undefined) { i = K.cats.size; K.cats.set(name, i) } return i }
function add(type, name, catName, o) {
  if (!name) return; seen.flux++;
  if (ADULT.test(name) || ADULT.test(catName || "")) { seen.adult++; return }
  const K = C[type]; let se = 0, ep = 0;
  if (type === "s") { const m = name.match(/^(.*?)[\s._-]*S(\d{1,2})[\s._-]*E(\d{1,3})/i); if (m) { name = m[1]; se = +m[2]; ep = +m[3] } }
  let [t, y] = clean(name); if (o && o.y) y = y || o.y;
  let k = norm(t); if (!k) k = strip(t);
  const key = type === "l" ? k : k + "|" + y, ci = cat(K, catName || "Divers"), v = flags(name, catName);
  let i = K.ix.get(key);
  if (i === undefined) {
    i = K.t.length; K.ix.set(key, i); K.t.push(t); K.k.push(k); K.y.push(y); K.c.push(ci); K.a.push(o && o.a || 0); K.v.push(v); K.n.push(1); K.s.push(se || 0); K.e.push(ep ? 1 : 0); K.x.push(o && o.tm || 0);
  } else { K.v[i] |= v; if (K.n[i] < 60000) K.n[i]++; if (se > K.s[i]) K.s[i] = se; if (ep) K.e[i]++; if (o && o.a > K.a[i]) K.a[i] = o.a }
  if (!(seen.flux & 2047)) tick();
}
function tick(force) { const n = Date.now(); if (!force && n - lastPost < 120) return; lastPost = n;
  postMessage({ ev: "prog", flux: seen.flux, f: C.f.t.length, s: C.s.t.length, l: C.l.t.length, p: total ? Math.min(1, bytes / total) : 0, ms: n - t0 }) }

async function* chunks(file) {
  const head = new Uint8Array(await file.slice(0, 2).arrayBuffer()); let st = file.stream();
  st = st.pipeThrough(new TransformStream({ transform(c, x) { bytes += c.byteLength; x.enqueue(c) } }));
  if (head[0] === 0x1f && head[1] === 0x8b) st = st.pipeThrough(new DecompressionStream("gzip"));
  const r = st.getReader(), d = new TextDecoder(); for (;;) { const { value, done } = await r.read(); if (done) break; yield d.decode(value, { stream: true }) } yield d.decode();
}
async function readFile(file, cats) {
  let mode = 0, rest = "", inf = null, depth = 0, str = false, esc = false, from = -1, ok = 0;
  const line = L => {
    if (L.startsWith("#EXTINF")) { const g = /group-title="([^"]*)"/i.exec(L), j = L.lastIndexOf('",'); let n = j > 0 ? L.slice(j + 2) : L.slice(L.indexOf(",") + 1); n = n.trim() || (/tvg-name="([^"]*)"/i.exec(L) || [])[1] || ""; inf = [n, g ? g[1].trim() : ""] }
    else if (inf && L && L[0] !== "#") { const u = L.toLowerCase(); add(u.includes("/movie/") ? "f" : u.includes("/series/") ? "s" : /\.(mkv|mp4|avi)(\?|$)/.test(u) ? (/s\d{1,2}[\s._-]*e\d{1,3}/i.test(inf[0]) ? "s" : "f") : "l", inf[0], inf[1]); inf = null; ok++ }
  };
  const obj = s => { let o; try { o = JSON.parse(s) } catch (e) { return } ok++;
    if (o.category_name !== undefined && o.stream_id === undefined && o.series_id === undefined && o.name === undefined) { cats.push([file.name, String(o.category_id), o.category_name]); return }
    const type = o.series_id !== undefined ? "s" : (o.stream_type === "live" || o.epg_channel_id !== undefined || o.tv_archive !== undefined) ? "l" : o.stream_id !== undefined ? "f" : null; if (!type) return;
    const cid = String(o.category_id ?? (o.category_ids || [])[0] ?? ""); C[type].ids.add(cid);
    add(type, String(o.name || o.title || ""), "#" + cid, { y: +String(o.year || o.releaseDate || o.release_date || "").slice(0, 4) || 0, a: +(o.added || o.last_modified) || 0, tm: +(o.tmdb || o.tmdb_id) || 0 });
  };
  for await (let c of chunks(file)) {
    if (!mode) { rest += c; const h = rest.replace(/^\uFEFF/, "").trimStart(); if (h.length < 8 && c) continue; mode = h[0] === "[" ? 2 : h[0] === "{" ? 2 : h.startsWith("#EXT") ? 1 : 3; if (mode === 3) throw new Error(/^</.test(h) ? "c'est une page web, pas une liste (lien ou identifiants refusés ?)" : "format non reconnu"); c = rest; rest = "" }
    if (mode === 1) { rest += c; let i = 0, j; while ((j = rest.indexOf("\n", i)) >= 0) { line(rest.slice(i, j).trim()); i = j + 1 } rest = rest.slice(i) }
    else {
      const base = rest.length; rest += c; let start = from; 
      for (let i = base; i < rest.length; i++) { const ch = rest.charCodeAt(i);
        if (str) { if (esc) esc = false; else if (ch === 92) esc = true; else if (ch === 34) str = false; continue }
        if (ch === 34) str = true; else if (ch === 123) { if (!depth++) start = i } else if (ch === 125) { if (!--depth) { obj(rest.slice(start, i + 1)); start = -1 } } }
      if (start < 0) { rest = ""; from = -1 } else { rest = rest.slice(start); from = 0 }
    }
    tick();
  }
  if (mode === 1 && rest.trim()) line(rest.trim());
  if (!ok) throw new Error("aucun titre trouvé dedans");
}
function nameCats(cats) { // les noms des catégories arrivent dans des fichiers à part : reliés par leur numéro
  const files = {}; for (const [f, id, n] of cats) (files[f] = files[f] || []).push([id, n]); const used = {};
  for (const f in files) { const by = /vod|movie|film/i.test(f) ? "f" : /serie/i.test(f) ? "s" : /live|chaine|tv/i.test(f) ? "l" : null; let best = by, bs = -1;
    if (!by) for (const t of ["f", "s", "l"]) { if (used[t]) continue; let h = 0; for (const [id] of files[f]) if (C[t].ids.has(id)) h++; if (h > bs) { bs = h; best = t } }
    if (!best) continue; used[best] = 1; for (const [id, n] of files[f]) C[best].names["#" + id] = n }
}
function pack() {
  const out = { flux: seen.flux, adult: seen.adult, ms: Date.now() - t0 }, tr = [];
  for (const t of ["f", "s", "l"]) { const K = C[t], n = K.t.length, cnt = new Uint32Array(K.cats.size); for (const c of K.c) cnt[c]++;
    const raw = [...K.cats.keys()].map(x => K.names[x] || (x[0] === "#" ? "Catégorie " + x.slice(1) : x));
    const samp = raw.map(() => [0, 0]); for (let i = 0; i < n; i++) { const s = samp[K.c[i]]; if (s[1] < 60) { s[1]++; if (K.v[i] & 112) s[0]++ } }
    const cats = raw.map((nm, i) => { const z = strip(nm), xx = FOREIGN.test(nm) && !FRENCH.test(nm); const fr = FRENCH.test(nm) || (!xx && FRWORD.test(z)); return { n: nm, k: cnt[i], fr: xx ? 0 : fr ? 1 : 2, on: xx ? 0 : 1, ad: ADULT.test(nm) ? 1 : 0 } });
    const o = { t: K.t.join("\n"), k: K.k.join("\n"), n: n, y: Uint16Array.from(K.y), c: Uint16Array.from(K.c), a: Uint32Array.from(K.a), v: Uint8Array.from(K.v), q: Uint16Array.from(K.n), s: Uint8Array.from(K.s), e: Uint16Array.from(K.e), x: Uint32Array.from(K.x), tm: new Uint32Array(n), cats };
    out[t] = o; for (const z of ["y", "c", "a", "v", "q", "s", "e", "x", "tm"]) tr.push(o[z].buffer) }
  return [out, tr];
}
/* fournisseur géant d'essai : vrais titres TMDB s'ils sont là, écrits comme chez un vrai fournisseur (préfixes, versions, doublons) */
function* fake(o) {
  let r = o.seed || 7; const R = n => { r = (r * 1103515245 + 12345) & 0x7fffffff; return (r >>> 9) % n };
  const now = Math.floor(Date.now() / 1000), F = o.films, S = o.series, L = o.live;
  const CF = ["FR | NOUVEAUTÉS 2026", "FR | ACTION", "FR | COMÉDIE", "FR | DRAME", "FR | THRILLER", "FR | SCIENCE-FICTION", "FR | ANIMATION", "FR | POLICIER", "FR | FAMILIAL", "FR | 4K UHD", "FR | CLASSIQUES", "FR | HORREUR", "VOSTFR | CINÉMA DU MONDE", "FR | DOCUMENTAIRES", "FR | NETFLIX", "FR | PRIME VIDEO", "FR | DISNEY+"], XF = ["EN | MOVIES", "DE | FILME", "ES | PELICULAS", "IT | FILM", "AR | AFLAM", "TR | FILMLER", "PL | FILMY"];
  const Q = ["", "", " HD", " FHD", " 4K", " VOSTFR", " MULTI", " 4K HDR"], W = ["Le Dernier", "La Nuit du", "Au-delà du", "Les Ombres du", "Retour au", "Le Secret du", "L'Été du", "La Légende du", "Les Enfants du", "Le Silence du"], X = ["Phare", "Fleuve", "Volcan", "Labyrinthe", "Nord", "Désert", "Miroir", "Royaume", "Corbeau", "Jardin", "Glacier", "Train", "Vent", "Dragon", "Témoin", "Orage", "Pont", "Château", "Refuge", "Loup"];
  const inv = i => `${W[i % 10]} ${X[(i / 10 | 0) % 20]}${i >= 200 ? " " + (2 + (i / 200 | 0)) : ""}`;
  const nL = Math.round(o.n * .08), nF = Math.round(o.n * .52), nS = Math.round(o.n * .4);
  for (let i = 0; i < nL; i++) { const c = L[i % L.length], v = i / L.length | 0; if (v < 6) yield ["l", `FR| ${c[0]}${["", " HD", " FHD", " 4K", " HEVC", " SECOURS"][v]}`, "FR | " + c[1].toUpperCase()]; else yield ["l", `${["UK", "DE", "ES", "IT", "TR", "AR"][i % 6]}| Channel ${i}`, `${["UK", "DE", "ES", "IT", "TR", "AR"][i % 6]} | CHANNELS ${1 + i % 40}`] }
  let made = 0, i = o.skip || 0; while (made < nF) { const t = i < F.length ? F[i] : [inv(i - F.length), 1960 + R(67)], xx = R(100) < 22, n = xx ? 1 : 1 + R(3), g = t[2]; for (let j = 0; j < n && made < nF; j++, made++) { const pre = xx ? XF[i % 7].slice(0, 2) : "FR"; yield ["f", `${pre} - ${t[0]} (${t[1]})${xx ? "" : Q[R(8)]}`, xx ? XF[i % 7] + " " + (1 + R(12)) : i < 160 && t[1] >= 2025 ? CF[0] : g && j === 0 ? "FR | " + g.toUpperCase() : CF[1 + R(16)], { a: now - R(86400 * (i < 400 ? 20 : 900)) }] } i++ }
  made = 0; i = 0; while (made < nS) { const t = i < S.length ? S[i] : [inv(i - S.length) + " : la série", 1990 + R(37)], se = 1 + R(6), xx = R(100) < 20; for (let s = 1; s <= se && made < nS; s++) for (let e = 1, m = 6 + R(8); e <= m && made < nS; e++, made++) yield ["s", `${xx ? "EN" : "FR"} - ${t[0]} (${t[1]}) S${String(s).padStart(2, "0")} E${String(e).padStart(2, "0")}`, xx ? "EN | SERIES " + (1 + i % 20) : ["FR | SÉRIES EN COURS", "FR | SÉRIES NETFLIX", "FR | SÉRIES POLICIÈRES", "FR | SÉRIES CANAL+", "FR | DESSINS ANIMÉS", "VOSTFR | SÉRIES"][i % 6], { a: now - R(86400 * (i < 200 ? 15 : 700)) }]; i++ }
}
onmessage = async e => {
  const m = e.data; reset();
  try {
    const warn = [];
    if (m.cmd === "files") { const cats = []; total = m.files.reduce((s, f) => s + f.size, 0); for (const f of m.files) { try { await readFile(f, cats) } catch (x) { warn.push(f.name + " : " + x.message) } } nameCats(cats) }
    else { total = m.n; let i = 0; for (const x of fake(m)) { add(...x); bytes = ++i; if (!(i % 20000)) { tick(true); await new Promise(z => setTimeout(z, 0)) } } }
    if (!C.f.t.length && !C.s.t.length && !C.l.t.length) throw new Error(warn[0] || "aucun titre trouvé");
    tick(true); const [out, tr] = pack(); out.warn = warn; postMessage({ ev: "done", cat: out }, tr);
  } catch (x) { postMessage({ ev: "err", msg: x.message }) }
};
