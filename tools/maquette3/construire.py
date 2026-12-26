"""Assemble la maquette du nouveau thème : maquette2 (moteur, inchangé) + theme.css, theme.js, titres, visages. Usage : construire.py <dossier>"""
import pathlib, re, sys
M3 = pathlib.Path(__file__).resolve().parent; M2 = M3.parent / "maquette2"; O = pathlib.Path(sys.argv[1]).resolve(); O.mkdir(parents=True, exist_ok=True)
def rem(s, *P):
    for a, b in P:
        assert a in s, a[:60]
        s = s.replace(a, b)
    return s
for n in ["app.css", "demo.js", "nouveau.js", "gouts.js", "rangees.js", "gouts.json"]: (O / n).write_text((M2 / n).read_text())
(O / "ui.js").write_text(rem((M2 / "ui.js").read_text(), ("const setBg =", "let setBg =")))
(O / "worker.js").write_text((M2 / "worker.js").read_text().replace("prisme-m2", "prisme-m3"))
(O / "core.js").write_text((M2 / "core.js").read_text().replace("prisme-m2", "prisme-m3"))
a = (M2 / "atelier.js").read_text().replace("prisme-m2", "prisme-m3")
a, n = re.subn(r'g = !n \? "Déjà.*? : "";', 'g = i.g || "";', a, count=1); assert n
a = rem(a, ('["oui", "Je garde"]', '["oui", i.th ? "J\'aime" : "Je garde"]'), ("Object.assign(GOTO, GOTO_X);", "Object.assign(GOTO, GOTO_X); for (const [k, , , go] of PAGES) GOTO[\"th-\" + k] = go;"), ("if (T.ok) { rematch() } re();", "if (T.ok) { rematch(); semer() } re();"), ('<p class="sm2">${i.v}</p>', '${i.v ? `<p class="sm2">${i.v}</p>` : ""}'))
(O / "atelier.js").write_text(a)
h = rem((M2 / "index.html").read_text(), ("<title>Maquette prisme Apple TV</title>", "<title>Maquette prisme, nouveau thème</title>"), ('content="Maquette interactive', 'content="Nouveau thème Ruban de lumière (noir profond, couleurs du logo). Maquette interactive'), ('<link rel="stylesheet" href="app.css">', '<link rel="stylesheet" href="app.css"><link rel="stylesheet" href="theme.css">'), ("<h1>Maquette prisme</h1>", '<h1><img src="logo.webp" alt="">prisme</h1>'), ("Appli Apple TV, à essayer et à modifier ensemble", "Nouveau thème « Ruban de lumière », à essayer page par page"), (">Améliorations</button>", ">Thème et fonctions</button>"), ("<h2>Ce qui change dans prisme</h2><p>Allume ou coupe une idée : la télé change aussitôt. Donne ton avis, je le retrouve ici quand on reprend le travail.</p>", "<h2>Le nouveau thème</h2><p>Choisis une page pour la voir sur la télé, puis donne ton avis : je le retrouve ici quand on reprend le travail. L'appli et l'autre maquette ne changent pas.</p>"), ("dans TV en direct, je voudrais voir les matchs du soir en premier", "sur la page Films, je voudrais un ruban plus discret"), ('<script src="atelier.js">', '<script src="theme.js"></script><script src="nav.js"></script><script src="atelier.js">'))
(O / "index.html").write_text(h)
for n, src in [("tmdb", M2 / "tmdb"), *[(x, M3 / x) for x in ["theme.css", "theme.js", "nav.js", "logo.webp", "titres.json", "gens.json", "fonts"]]]:
    if not (O / n).is_symlink(): (O / n).symlink_to(src)
