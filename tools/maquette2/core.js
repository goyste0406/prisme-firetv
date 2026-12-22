/* Données de la maquette : catalogues (IndexedDB + copie en ligne), fiches TMDB (fichiers de la page), profil. */
const $ = (s, r = document) => r.querySelector(s), $$ = (s, r = document) => [...r.querySelectorAll(s)];
const esc = s => String(s ?? "").replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const nf = n => Math.round(n || 0).toLocaleString("fr-FR").replace(/[\u202f\u00a0]/g, " "), pl = (n, a, b) => nf(n) + " " + (n > 1 ? b || a + "s" : a);
const hash = s => { let h = 7; for (let i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) | 0; return h >>> 0 };
const strip = s => s.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase(), norm = s => strip(s).replace(/&/g, "et").replace(/[^\p{L}\p{N}]+/gu, "");
const KN = { f: ["film", "films"], s: ["série", "séries"], l: ["chaîne", "chaînes"] };

/* ---------- réglages et profil : dans ce navigateur ---------- */
const LSK = "prisme-m2"; const U = { tab: "accueil", ideas: {}, fav: [], prog: {}, size: 1, provs: [], seenAt: 0, qual: {} };
try { Object.assign(U, JSON.parse(localStorage.getItem(LSK) || "{}")) } catch (e) { }
const save = () => { try { localStorage.setItem(LSK, JSON.stringify(U)) } catch (e) { } };
const on = id => U.ideas[id] ?? !!(IDEAS.find(i => i.id === id) || {}).on;

/* ---------- gros catalogues : IndexedDB ---------- */
const idb = (() => { let p; const open = () => p = p || new Promise((ok, ko) => { try { const r = indexedDB.open("prisme-m2", 1); r.onupgradeneeded = () => r.result.createObjectStore("kv"); r.onsuccess = () => ok(r.result); r.onerror = () => ko(r.error) } catch (e) { ko(e) } });
  const run = (m, f) => open().then(d => new Promise((ok, ko) => { const t = d.transaction("kv", m), r = f(t.objectStore("kv")); t.oncomplete = () => ok(r && r.result); t.onabort = t.onerror = () => ko(t.error) }));
  return { get: k => run("readonly", s => s.get(k)), set: (k, v) => run("readwrite", s => s.put(v, k)), del: k => run("readwrite", s => s.delete(k)) } })();

/* ---------- fiches TMDB : fichiers posés à côté de la page, rien à retélécharger ---------- */
const T = { ok: false, made: "", f: null, s: null, key: { f: null, s: null }, sub: { f: null, s: null }, byId: { f: null, s: null }, back: new Set() };
const J = u => fetch(u).then(r => { if (!r.ok) throw new Error(r.status); return r.json() });
async function loadTmdb() {
  let m; try { m = await J("tmdb/meta.json") } catch (e) { return false }
  T.meta = m; T.made = m.made; T.back = new Set(m.back || []);
  for (const k of ["f", "s"]) { const a = await J(`tmdb/${k}.json`), n = a.length; // [id, titre, titre d'origine, année, genres, note×10, votes, n° d'affiche]
    T[k] = a; const by = new Map(), key = new Map(); for (let i = 0; i < n; i++) { const r = a[i]; by.set(r[0], i); for (const t of r[2] ? [r[1], r[2]] : [r[1]]) { const z = norm(t); if (!z) continue; const o = key.get(z); if (o) { if (o[o.length - 1] !== i) o.push(i) } else key.set(z, [i]) } } const sub = new Map(); for (let i = 0; i < n; i++) { const c = a[i][1].search(/ ?[:–] | - /); if (c > 1) { const z = norm(a[i][1].slice(0, c)); if (z && !key.has(z)) { const o = sub.get(z); if (o) o.push(i); else sub.set(z, [i]) } } } T.byId[k] = by; T.key[k] = key; T.sub[k] = sub }
  return T.ok = true;
}
const GEN = { 28: "Action", 12: "Aventure", 16: "Animation", 35: "Comédie", 80: "Policier", 99: "Documentaire", 18: "Drame", 10751: "Familial", 14: "Fantastique", 36: "Histoire", 27: "Horreur", 10402: "Musique", 9648: "Mystère", 10749: "Romance", 878: "Science-Fiction", 10770: "Téléfilm", 53: "Thriller", 10752: "Guerre", 37: "Western", 10759: "Action", 10762: "Jeunesse", 10763: "Actualités", 10764: "Téléréalité", 10765: "Science-Fiction", 10766: "Feuilleton", 10767: "Talk-show", 10768: "Guerre" };
function matchCat(cat) { // relie chaque titre à sa fiche ; seuls les titres sans fiche sont cherchés
  let hit = 0, tot = 0; if (!T.ok) return [0, cat.f.n + cat.s.n];
  for (const k of ["f", "s"]) { const K = cat[k], keys = K.k.split("\n"), names = K.t.split("\n"), M = T.key[k], A = T[k];
    for (let i = 0; i < K.n; i++) { tot++; if (K.tm[i] && T.byId[k].has(K.tm[i])) { hit++; continue } if (K.x[i] && T.byId[k].has(K.x[i])) { K.tm[i] = K.x[i]; hit++; continue }
      const y = K.y[i], L = M.get(keys[i]) || M.get(norm(names[i])) || (y ? T.sub[k].get(keys[i]) : null); if (!L) continue; let b = -1, bs = -1;
      for (const j of L) { const d = y ? Math.abs(A[j][3] - y) : 0; if (d > (k === "s" ? 3 : 1)) continue; const s = 10 - d * 4 + Math.log10(A[j][6] + 1); if (s > bs) { bs = s; b = j } }
      if (b >= 0) { K.tm[i] = A[b][0]; hit++ } } }
  return [hit, tot];
}
const OV = {}; async function overview(k, id) { const i = T.ok ? T.byId[k].get(id) : undefined; if (i === undefined) return null; const sh = i / 2500 | 0, key = k + sh; OV[key] = OV[key] || J(`tmdb/${k}-txt-${sh}.json`).catch(() => { delete OV[key]; return null }); const a = await OV[key]; return a && a[i % 2500] }

/* affiches : par paquets de 50, chargées à la demande */
const PK = new Map(); const PER = 50;
function posterPack(n) { let p = PK.get(n); if (p) { PK.delete(n); PK.set(n, p); return p } p = J(`tmdb/p/${n}.json`).then(a => a.map(b => { const s = atob(b), u = new Uint8Array(s.length); for (let i = 0; i < s.length; i++)u[i] = s.charCodeAt(i); return URL.createObjectURL(new Blob([u], { type: "image/jpeg" })) })).catch(() => { PK.delete(n); return null }); PK.set(n, p);
  if (PK.size > 30) { const [k, v] = PK.entries().next().value; PK.delete(k); v.then(a => a && setTimeout(() => a.forEach(u => URL.revokeObjectURL(u)), 4000)) } return p }
function hydrate(root) { for (const im of $$("img[data-p]", root)) { const n = +im.dataset.p; im.removeAttribute("data-p"); posterPack(n / PER | 0).then(a => { if (a && a[n % PER]) { im.onload = () => im.classList.add("ok"); im.src = a[n % PER] } }) } }

/* ---------- bibliothèque : tous les fournisseurs réunis, un titre = une affiche ---------- */
const PROV = {}; // id → catalogue chargé
let LIB = null; const COLS = ["#f59e0b", "#ec4899", "#22c55e", "#3b82f6", "#a855f7", "#ef4444"];
function demoCat() { // le petit fournisseur de démonstration
  const now = Date.now() / 1000 | 0, mk = (L, gi) => { const g = [...new Set(L.map(gi))], n = L.length; return { n, t: L.map(x => x.t).join("\n"), k: L.map(x => norm(x.t)).join("\n"), y: Uint16Array.from(L, x => x.y || 0), c: Uint16Array.from(L, x => g.indexOf(gi(x))), a: Uint32Array.from(L, (x, i) => now - 86400 * (i * 2 + 1)), v: Uint8Array.from(L, (x, i) => 16 | 4 | (i % 3 ? 0 : 8) | (i % 4 ? 0 : 32)), q: Uint16Array.from(L, (x, i) => 1 + i % 3), s: Uint8Array.from(L, (x, i) => 1 + hash(x.t) % 6), e: Uint16Array.from(L, x => 8 + hash(x.t) % 50), x: new Uint32Array(n), tm: new Uint32Array(n), cats: g.map(z => ({ n: z, k: L.filter(x => gi(x) === z).length, fr: 1, on: 1 })) } };
  return { f: mk(DEMO.films, x => x.g), s: mk(DEMO.series, x => x.g), l: mk(DEMO.live.map(x => ({ t: x[0], g: x[1] })), x => x.g), flux: 260, adult: 0, ms: 0 };
}
function buildLib() {
  const t0 = performance.now(), L = {}; const ids = U.provs.filter(p => !p.off && PROV[p.id]).map(p => p.id); const src = ids.length ? ids : ["demo"]; if (!ids.length) PROV.demo = PROV.demo || demoCat(); if (T.ok && PROV.demo && !PROV.demo.m) { matchCat(PROV.demo); PROV.demo.m = 1 }
  for (const k of ["f", "s", "l"]) {
    let cap = 0; for (const p of src) cap += PROV[p][k].n; const O = { n: 0, t: [], k: [], y: new Uint16Array(cap), a: new Uint32Array(cap), v: new Uint8Array(cap), q: new Uint16Array(cap), s: new Uint8Array(cap), e: new Uint16Array(cap), tm: new Uint32Array(cap), pm: new Uint8Array(cap), g: new Uint16Array(cap), nw: new Uint8Array(cap) }; const ix = new Map(), G = new Map(); O.cats = [];
    src.forEach((pid, pi) => { const K = PROV[pid][k], t = K.t.split("\n"), ky = K.k.split("\n"), bit = 1 << Math.min(pi, 7); const cmap = K.cats.map(c => { const nm = c.n.replace(/^\s*[\[(|]?\s*(FR|VOSTFR|VF)\s*[\])|:\-–]+\s*/i, "").trim() || c.n; let i = G.get(nm); if (i === undefined) { i = O.cats.length; G.set(nm, i); O.cats.push({ n: nm, k: 0 }) } return i });
      for (let i = 0; i < K.n; i++) { if (!K.cats[K.c[i]].on) continue; const key = k === "l" ? ky[i] : K.tm[i] ? "#" + K.tm[i] : ky[i] + "|" + K.y[i]; let j = ix.get(key);
        if (j === undefined) { j = O.n++; ix.set(key, j); O.t.push(t[i]); O.k.push(ky[i]); O.y[j] = K.y[i]; O.a[j] = K.a[i]; O.s[j] = K.s[i]; O.e[j] = K.e[i]; O.tm[j] = K.tm[i]; O.g[j] = cmap[K.c[i]]; O.cats[O.g[j]].k++; O.nw[j] = K.nw ? K.nw[i] : 0 } else if (K.a[i] > O.a[j]) O.a[j] = K.a[i];
        O.v[j] |= K.v[i]; O.q[j] = Math.min(65535, O.q[j] + K.q[i]); O.pm[j] |= bit } });
    const all = Array.from({ length: O.n }, (_, i) => i); O.recent = all.slice().sort((a, b) => O.a[b] - O.a[a] || b - a); O.fiches = 0; for (let i = 0; i < O.n; i++) if (O.tm[i]) O.fiches++; O.hay = "\n" + O.k.join("\n") + "\n"; L[k] = O; }
  L.src = src; L.ms = performance.now() - t0; LIB = L; memo.clear(); return L;
}
const memo = new Map(); const once = (k, f) => { if (!memo.has(k)) memo.set(k, f()); return memo.get(k) };
/* un titre, prêt à afficher */
function item(k, i) {
  const O = LIB[k]; if (!O || i < 0 || i >= O.n) return null; const id = O.tm[i], j = T.ok && id ? T.byId[k].get(id) : undefined, r = j !== undefined ? T[k][j] : null;
  const o = { k, i, id: k + ":" + O.k[i] + O.y[i], t: r ? r[1] : O.t[i], y: O.y[i] || (r ? r[3] : 0), v: O.v[i], q: O.q[i], tm: id, g: r ? r[4].map(x => GEN[x]).filter(Boolean) : [O.cats[O.g[i]].n], r: r ? r[5] / 10 : 0, p: r ? r[7] : -1, a: O.a[i], s: O.s[i], e: O.e[i], fiche: !!r, pm: O.pm[i], nw: O.nw[i] };
  if (!r && k !== "l") { const d = once("demo" + k, () => new Map((k === "f" ? DEMO.films : DEMO.series).map(x => [norm(x.t), x]))).get(O.k[i]); if (d) { o.r = d.r; o.x = d.x; o.g = [d.g]; o.t = d.t } }
  const h = hash(o.t) % 360; o.c = [`hsl(${h} 46% 40%)`, `hsl(${(h + 40) % 360} 50% 12%)`]; return o;
}
const findId = id => { const k = id[0], z = id.slice(2), O = LIB[k]; if (!O) return null; const m = once("ids" + k, () => { const M = new Map(); for (let i = 0; i < O.n; i++)M.set(O.k[i] + O.y[i], i); return M }); const i = m.get(z); return i === undefined ? null : item(k, i) };
const vote = (k, i) => { const O = LIB[k], j = T.ok && O.tm[i] ? T.byId[k].get(O.tm[i]) : undefined; return j === undefined ? 0 : T[k][j][5] + Math.min(20, Math.log10(T[k][j][6] + 1) * 5) };
const QN = v => v & 8 ? "4K" : v & 4 ? "1080p" : v & 2 ? "720p" : "SD", LN = v => [v & 16 && "VF", v & 64 && "MULTI", v & 32 && "VOSTFR"].filter(Boolean).join(" · ");

/* recherche : tout le catalogue est une seule grande chaîne, une frappe se cherche en quelques millisecondes */
function search(q, k, max = 40) { const z = norm(q), O = LIB[k], out = []; if (!z) return out; const off = once("off" + k, () => { const A = new Uint32Array(O.n); let p = 1; for (let i = 0; i < O.n; i++) { A[i] = p; p += O.k[i].length + 1 } return A });
  const at = p => { let a = 0, b = O.n - 1; while (a < b) { const m = (a + b + 1) >> 1; if (off[m] <= p) a = m; else b = m - 1 } return a }; const got = new Set();
  for (const pre of ["\n" + z, z]) { let p = 0; while (got.size < 400 && (p = O.hay.indexOf(pre, p)) >= 0) { const i = at(p + (pre[0] === "\n" ? 1 : 0)); got.add(i); p = off[i] + O.k[i].length } if (got.size >= max) break }
  return [...got].sort((a, b) => (O.k[b].startsWith(z) - O.k[a].startsWith(z)) || vote(k, b) - vote(k, a)).slice(0, max).map(i => item(k, i)) }

/* ---------- importation (dans un fil à part) ---------- */
let IMP = null; // { name, pct, flux, f, s, l, done, err, id }
function importCat(opt) {
  return new Promise((ok, ko) => { let w; try { w = new Worker("worker.js") } catch (e) { return ko(e) }
    IMP = { name: opt.name, pct: 0, flux: 0, f: 0, s: 0, l: 0, ms: 0, id: opt.id, w }; uiImport();
    w.onerror = e => { w.terminate(); IMP.err = "la lecture s'est arrêtée"; uiImport(); ko(new Error(IMP.err)) };
    w.onmessage = async e => { const m = e.data; if (m.ev === "prog") { Object.assign(IMP, m, { pct: m.p }); uiImport() } else if (m.ev === "err") { w.terminate(); IMP.err = m.msg; uiImport(); ko(new Error(m.msg)) } else { w.terminate(); try { ok(await finish(opt, m.cat)) } catch (x) { IMP.err = x.message; uiImport(); ko(x) } } };
    if (opt.files) w.postMessage({ cmd: "files", files: opt.files });
    else w.postMessage({ cmd: "fake", n: opt.n, skip: opt.skip || 0, seed: opt.seed || 7, live: DEMO.live, films: T.ok ? T.f.slice(0, 45000).map(r => [r[1], r[3], GEN[r[4][0]]]) : DEMO.films.map(x => [x.t, x.y, x.g]), series: T.ok ? T.s.slice(0, 15000).map(r => [r[1], r[3]]) : DEMO.series.map(x => [x.t, x.y]) }) });
}
async function finish(opt, cat) {
  const old = PROV[opt.id], p = U.provs.find(x => x.id === opt.id); let diff = null;
  if (old) { diff = {}; for (const k of ["f", "s", "l"]) { const O = old[k], N = cat[k], kk = K => { const a = K.k.split("\n"), m = new Map(); for (let i = 0; i < K.n; i++)m.set(a[i] + "|" + K.y[i], i); return m }; const a = kk(O), b = kk(N); let add = 0, gone = 0; N.nw = new Uint8Array(N.n); for (const [z, i] of b) { const j = a.get(z); if (j === undefined) { add++; N.nw[i] = 1 } else N.tm[i] = O.tm[j] } for (const z of a.keys()) if (!b.has(z)) gone++;
      const sw = new Map(O.cats.map(c => [c.n, c.on])); for (const c of N.cats) if (sw.has(c.n)) c.on = sw.get(c.n); diff[k] = [add, gone] } }
  const kept = old ? old.f.tm.reduce((s, x) => s + (x > 0), 0) + old.s.tm.reduce((s, x) => s + (x > 0), 0) : 0;
  const [hit, tot] = matchCat(cat); cat.m = 1; const rec = { id: opt.id, name: opt.name, col: opt.col || COLS[U.provs.length % COLS.length], kind: opt.files ? "files" : "fake", n: opt.n || 0, at: Date.now(), flux: cat.flux, adult: cat.adult, ms: cat.ms, cnt: { f: cat.f.n, s: cat.s.n, l: cat.l.n }, hit, tot, kept, diff, cloud: 0, off: false };
  if (p) Object.assign(p, rec, { col: p.col }); else U.provs.push(rec); PROV[opt.id] = cat; save();
  let warn = ""; try { await idb.set("cat:" + opt.id, cat) } catch (e) { warn = "Ce navigateur a refusé d'enregistrer le catalogue (place insuffisante ?). Il disparaîtra à la fermeture." }
  buildLib(); Object.assign(IMP, { done: true, pct: 1, rec, warn, files: cat.warn }); uiImport(); return rec;
}
async function dropProv(id) { U.provs = U.provs.filter(p => p.id !== id); delete PROV[id]; save(); buildLib(); await idb.del("cat:" + id).catch(() => { }); cloudDrop(id).catch(() => { }) }

/* ---------- copie en ligne (base de la page, visible par toi seul) : catalogue compressé, sans adresse ni mot de passe ---------- */
let DBP = null; const dbUse = () => DBP = DBP || (window.claude && claude.use ? claude.use("db").catch(() => null) : Promise.resolve(null));
const b64 = u => { let s = ""; for (let i = 0; i < u.length; i += 32768) s += String.fromCharCode.apply(null, u.subarray(i, i + 32768)); return btoa(s) }, unb64 = s => { const b = atob(s), u = new Uint8Array(b.length); for (let i = 0; i < b.length; i++)u[i] = b.charCodeAt(i); return u };
const pipe = async (d, st) => new Uint8Array(await new Response(new Blob([d]).stream().pipeThrough(st)).arrayBuffer());
const ARR = ["y", "c", "a", "v", "q", "s", "e", "x", "tm"], TA = { y: Uint16Array, c: Uint16Array, a: Uint32Array, v: Uint8Array, q: Uint16Array, s: Uint8Array, e: Uint16Array, x: Uint32Array, tm: Uint32Array };
const wait = ms => new Promise(r => setTimeout(r, ms));
async function put(ref, data) { for (let n = 0; ; n++) try { return await ref.set(data) } catch (e) { if (n > 5 || !["resource_exhausted", "unavailable"].includes(e.code)) throw e; await wait(800 * 2 ** n + Math.random() * 400) } }
async function cloudSave(id, say) {
  const db = await dbUse(), c = PROV[id], p = U.provs.find(x => x.id === id); if (!db || !c || !p) throw new Error("enregistrement en ligne indisponible dans cet affichage");
  const o = { flux: c.flux, adult: c.adult, ms: c.ms }; for (const k of ["f", "s", "l"]) { const K = c[k]; o[k] = { n: K.n, t: K.t, k: K.k, cats: K.cats }; for (const z of ARR) o[k][z] = Array.from(K[z]).join(",") }
  const z = b64(await pipe(JSON.stringify(o), new CompressionStream("gzip"))), SZ = 200000, n = Math.ceil(z.length / SZ), gen = Date.now().toString(36); const prev = (await db.doc("provs/" + id).get()).data();
  for (let i = 0; i < n; i++) { say && say(i / n); await put(db.doc(`cat-${id}/${gen}-${i}`), { d: z.slice(i * SZ, (i + 1) * SZ) }) }
  p.cloud = Date.now(); const { diff, ...r } = p; await put(db.doc("provs/" + id), { ...JSON.parse(JSON.stringify(r)), gen, parts: n }); save(); say && say(1);
  if (prev && prev.gen && prev.gen !== gen) for (let i = 0; i < prev.parts; i++) await db.doc(`cat-${id}/${prev.gen}-${i}`).delete().catch(() => { });
}
async function cloudDrop(id) { const db = await dbUse(); if (!db) return; const d = (await db.doc("provs/" + id).get()).data(); await db.doc("provs/" + id).delete(); if (d) for (let i = 0; i < (d.parts || 0); i++) await db.doc(`cat-${id}/${d.gen}-${i}`).delete().catch(() => { }) }
async function cloudLoad(d) { const db = await dbUse(); let z = ""; for (let i = 0; i < d.parts; i++) { const s = await db.doc(`cat-${d.id}/${d.gen}-${i}`).get(); if (!s.exists) throw new Error("copie en ligne incomplète"); z += s.data().d }
  const o = JSON.parse(new TextDecoder().decode(await pipe(unb64(z), new DecompressionStream("gzip")))); for (const k of ["f", "s", "l"]) for (const a of ARR) { const L = o[k][a]; o[k][a] = TA[a].from(L ? L.split(",") : []) } return o }
/* au démarrage : le catalogue de ce navigateur d'abord, sinon la copie en ligne */
async function restore(say) {
  for (const p of U.provs.slice()) if (!PROV[p.id]) { const c = await idb.get("cat:" + p.id).catch(() => null); if (c) PROV[p.id] = c }
  const need = () => U.provs.filter(p => !PROV[p.id]); let ch = Object.keys(PROV).length > 0;
  if (ch) { say(); }
  const db = await dbUse(); if (!db) { if (need().length) U.lost = need().map(p => p.name); return }
  try { const q = await db.collection("provs").get(); for (const s of q.docs) { const d = s.data(), have = U.provs.find(p => p.id === d.id); if (have && PROV[d.id]) continue; try { const c = await cloudLoad(d); PROV[d.id] = c; const { gen, parts, ...r } = d; if (!have) U.provs.push(r); idb.set("cat:" + d.id, c).catch(() => { }); save(); say() } catch (e) { console.warn(e) } } } catch (e) { console.warn(e) }
}
/* après une mise à jour du paquet TMDB : on ne cherche que les titres encore sans fiche */
function rematch() { let ch = 0; for (const p of U.provs) { const c = PROV[p.id]; if (!c) continue; const b = p.hit, [h, t] = matchCat(c); if (h !== b) { p.hit = h; p.tot = t; ch = 1; idb.set("cat:" + p.id, c).catch(() => { }) } } if (ch) save() }
/* les titres inventés par les catalogues d'essai n'existent pas sur TMDB : ils ne comptent pas */
const realBits = () => LIB.src.reduce((s, id, i) => { const p = U.provs.find(x => x.id === id); return p && p.kind === "files" ? s | 1 << Math.min(i, 7) : s }, 0);
function missing(max = 20000) { const out = [], bits = realBits(); for (const k of ["f", "s"]) { const O = LIB[k]; for (const i of O.recent) { if (!O.tm[i] && O.pm[i] & bits) out.push([k, O.t[i], O.y[i]]); if (out.length >= max) return out } } return out }
