/* Déplacements à la télécommande, par zones : barre du haut, menu de gauche, contenu, panneau. Haut et bas ne partent jamais dans le menu. */
const NAVZ = [["bar", ".tabs"], ["gauche", ".side,.rub,.kb,.az"], ["panneau", ".psd"]], zoneOf = e => (NAVZ.find(z => e.closest(z[1])) || ["contenu"])[0];
const MEMO = {}, lieu = () => { const t = S.stack[S.stack.length - 1]; return t ? S.stack.length + t.t + (t.id || t.k || "") : S.tab + S.uni + (S.tab === "settings" ? S.set : "") };
const quitter = c => { if (zoneOf(c) === "contenu" && !c.dataset.id.startsWith("gf:")) MEMO[lieu()] = c.dataset.id };
const suite = (q, r) => Math.min(q.bottom, r.bottom) - Math.max(q.top, r.top) > Math.min(q.height, r.height) * .5;
const cadreV = e => { let p = e.parentElement; while (p && p !== scr && !/auto|scroll/.test(getComputedStyle(p).overflowY)) p = p.parentElement; return p && p !== scr ? p : null };

/* case d'entrée dans le contenu : celle qu'on a quittée, sinon celle prévue, sinon la première visible */
function entree(L, memo) {
  const C = L.filter(e => zoneOf(e) === "contenu"), W = BR(scr);
  const vu = e => { const q = BR(e), p = cadreV(e), c = p ? BR(p) : W; return q.top >= c.top - 4 && q.bottom <= W.bottom + 4 && q.left >= W.left - 4 };
  const m = memo && C.find(e => e.dataset.id === MEMO[lieu()]);
  return m && vu(m) ? m : C.find(e => e.matches(".gp.now") && vu(e)) || C.find(e => e.hasAttribute("data-default") && vu(e)) || C.find(vu) || C[0];
}
const proche = (L, a, x) => {
  let best = null, bs = 1e9; const m = x === "x" ? (a.left + a.right) / 2 : (a.top + a.bottom) / 2;
  for (const e of L) { const b = BR(e), lo = x === "x" ? b.left : b.top, hi = x === "x" ? b.right : b.bottom, g = Math.max(0, lo - m, m - hi) * 4 + Math.abs((lo + hi) / 2 - m) * .2; if (g < bs - .5) { bs = g; best = e } }
  return best;
};

function cible(c, d, L) {
  const a = BR(c), z = zoneOf(c), W = BR(scr), k = W.width / 1280, H = d === "left" || d === "right", sg = d === "left" || d === "up" ? -1 : 1, Z = L.filter(e => e !== c && zoneOf(e) === z);
  if (z === "bar") {
    if (H) { const T = L.filter(e => zoneOf(e) === "bar"); return T[T.indexOf(c) + sg] }
    if (d === "up") return null;
    return (!S.stack.length && S.tab === "settings" && $(".rub .sel", view)) || proche(L.filter(e => e.dataset.id.startsWith("gf:")), a, "x") || entree(L) || L.find(e => zoneOf(e) === "gauche");
  }
  if (H) {
    const bande = c.closest(".sx"), P = Z.filter(e => bande ? bande.contains(e) : !e.closest(".sx") && suite(a, BR(e)));
    let best = null, bs = 1e9; for (const e of P) { const b = BR(e), g = sg > 0 ? b.left - a.left : a.left - b.left; if (g > 3 * k && g < bs) { bs = g; best = e } }
    if (best) return best;
    if (z === "contenu" && d === "left") {
      const G = L.filter(e => zoneOf(e) === "gauche"); if (!G.length) return null; quitter(c);
      if (G[0].closest(".az")) { const t = (c.querySelector("b,.t,.ti,h4") || c).textContent.trim().normalize("NFD").toUpperCase()[0] || ""; return G.find(e => e.dataset.id === "az:" + (/[A-Z]/.test(t) ? t : "#")) || proche(G, a, "y") }
      if (c.closest(".gridp") || G[0].closest(".kb")) return G.find(e => e.dataset.id === MEMO["g" + lieu()]) || proche(G, a, "y");
      return G.find(e => e.classList.contains("sel")) || G[0];
    }
    if (z === "gauche" && d === "right") { MEMO["g" + lieu()] = c.dataset.id; return entree(L, 1) }
    return null;
  }
  /* haut, bas : la ligne la plus proche, puis la case la mieux alignée dans cette ligne */
  let bs = 1e9, first = null;
  for (const e of Z) { const b = BR(e), g = sg > 0 ? b.top - a.bottom : a.top - b.bottom; if (g > -12 * k && (sg > 0 ? b.top > a.top + 8 * k : b.top < a.top - 8 * k) && g < bs) { bs = g; first = e } }
  if (!first) { if (d !== "up" || z === "panneau") return null; quitter(c); const t = $(".tab.sel", scr); return t && t.offsetParent ? t : null }
  const f0 = BR(first), row = first.closest(".sx"), B = Z.filter(e => row ? row.contains(e) : !e.closest(".sx") && suite(f0, BR(e)));
  const gd = c.closest(".gd"); if (gd && first.closest(".gd")) { const x = Math.max(a.left, BR(gd).left) + 14 * k; return B.find(e => { const b = BR(e); return b.left <= x && b.right >= x }) || proche(B, a, "x") }
  const V = B.filter(e => { const b = BR(e); return b.left >= W.left - 4 && b.right <= W.right + 4 });
  return proche(V.length ? V : B, a, "x");
}

/* défilement : une rangée est montrée entière, avec son titre, et jamais sous la barre du haut */
show = function (e) {
  const z = zoneOf(e), R = BR(scr).width / 1280; if (z === "bar") { for (const p of $$(".page,.det,.lmain", scr)) p.scrollTop = 0; return }
  const s = e.closest(".sx"); if (s) { const r = BR(e), q = BR(s), a = (r.left - q.left) / R, b = (r.right - q.left) / R, m = parseFloat(getComputedStyle(s).paddingLeft); if (a < m) s.scrollLeft += a - m; else if (b > s.clientWidth - 70) s.scrollLeft += b - s.clientWidth + 96 }
  const p = cadreV(e); if (!p) return; if (e.closest(".hero,.lh,.dt")) { p.scrollTop = 0; return }
  const haut = p.matches(".page:not(.flat),.det") ? 100 : p.matches(".side,.rub") ? 40 : 6, q = BR(p), bas = Math.min(p.clientHeight, (BR(scr).bottom - q.top) / R), sec = z === "contenu" && e.closest(".row,.panel"), t = x => (BR(x).top - q.top) / R, b = x => (BR(x).bottom - q.top) / R;
  let h = t(e) - 14, l = b(e) + 18; if (sec && b(sec) - t(sec) < bas - haut) { h = t(sec); l = b(sec) - 6 }
  if (h < haut) { p.scrollTop += h - haut; const o = p.scrollTop; if (o < 90 && z === "contenu") { p.scrollTop = 0; if (b(e) > bas - 10) p.scrollTop = o } } else if (l > bas) p.scrollTop += Math.min(l - bas, h - haut);
  /* direct : le grand bandeau est montré en entier ou pas du tout */
  const lh = $(".lh", p); if (lh && p.scrollTop > 0 && b(lh) > haut) p.scrollTop += Math.max(0, Math.min(b(lh) - haut, t(e) - 60 - haut));
};

move = function (d) {
  const c = cur1(), L = foci(); if (!c) { const e = entree(L) || L[0]; S.foc = e && e.dataset.id; return mark() }
  if (c.hasAttribute("data-seek") && (d === "left" || d === "right")) { if (!S.pl.live) { S.pl.t = Math.max(0, Math.min(96, S.pl.t + (d === "left" ? -1 : 1))); const b = $("#pbar"); if (b) b.style.width = S.pl.t + "%" } return }
  let b = cible(c, d, L); if (!b) return;
  /* « Parcourir » : un onglet s'ouvre au passage, on y revient sur l'onglet ouvert, on en descend sur la première case */
  const P = e => { const x = e.closest(".chips"); return neuf() && x && x.querySelector('[data-act^="bt:"]') ? x : null }, pc = P(c), pb = P(b);
  if (pb && pb !== pc) b = pb.querySelector(".sel") || b;
  else if (pc && d === "down" && b.closest(".row") === c.closest(".row")) { const s = b.closest(".sx"); if (s) { s.scrollLeft = 0; b = s.querySelector("[data-f]") } }
  else if (pc && pb && b.dataset.act.startsWith("bt:")) { S.foc = b.dataset.id; const [, k, v] = b.dataset.act.split(":"); return ACT.bt(k, v) }
  S.foc = b.dataset.id; show(b); mark(); if (b.closest(".vg")) vgDraw();
};

/* TV en direct : OK sur un univers ferme le menu et va sur la première chaîne ; Retour revient à l'accueil du direct */
const versContenu = () => { const e = entree(foci()); if (e) { S.foc = e.dataset.id; mark() } };
const un0 = ACT.uni; ACT.uni = u => { un0(u); if (S.tab === "live") versContenu() };
const gbN = goBack; goBack = function () { const c = cur1(); if (S.tab === "live" && !S.stack.length && S.uni && c && zoneOf(c) !== "bar") { S.uni = ""; S.foc = null; draw(); return versContenu() } gbN() }; ACT.back = () => goBack();

/* contour des affiches : clair par défaut, coloré au choix */
IDEAS.unshift({ id: "vif", th: 1, app: 1, on: 0, go: "th-films", g: "Le contour des affiches", t: "Contour coloré autour des affiches", d: "Éteint : un contour clair et discret. Allumé : la première version, aux couleurs du logo. Bascule pour comparer.", v: "" });
const barN = bar; bar = function () { scr.classList.toggle("vif", !!on("vif")); return barN() };
