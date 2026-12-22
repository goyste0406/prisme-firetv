#!/usr/bin/env python3
"""Télécharge les fiches TMDB une seule fois et les range pour la maquette (tools/maquette2/tmdb).

Relançable à tout moment : les réponses sont gardées dans le cache, seules les fiches absentes sont demandées.
La clé n'est jamais écrite ici : elle est ajoutée par l'environnement, ou lue dans TMDB_TOKEN.
  python3 telecharger.py liste        les titres les plus connus, année par année
  python3 telecharger.py fiches       résumé, distribution
  python3 telecharger.py manquants f  titres sans fiche (fichier : k<TAB>titre<TAB>année)
  python3 telecharger.py images       affiches et grandes images
  python3 telecharger.py ranger       écrit les fichiers de la maquette
"""
import base64, concurrent.futures as cf, datetime, json, os, pathlib, sys, threading, time, urllib.error, urllib.parse, urllib.request

ICI = pathlib.Path(__file__).resolve().parent
CACHE = pathlib.Path(os.environ.get("TMDB_CACHE", ICI / "cache")); SORTIE = pathlib.Path(os.environ.get("TMDB_SORTIE", ICI.parent / "maquette2" / "tmdb"))
AFFICHES, FONDS = 10500, 110  # la page est limitée à 256 Mo en tout
FIN = time.time() + float(os.environ.get("TMDB_DUREE", "50"))  # s'arrête proprement ; relancer pour continuer
FR = {"f": 6, "s": 25}  # les titres français ont moins de votes dans le monde : ils comptent davantage ici
TYPES = {"f": "movie", "s": "tv"}
verrou = threading.Lock()

def lire(url, essais=5):
    h = {"User-Agent": "catalogue/1.0", "Accept": "application/json"}
    if "api." in url: h["Authorization"] = "Bearer " + os.environ.get("TMDB_TOKEN", "x")
    for n in range(essais):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=h), timeout=20) as r: return r.read()
        except urllib.error.HTTPError as e:
            if e.code in (401, 403): sys.exit(f"TMDB refuse la clé ({e.code})")
            if e.code == 404: return None
            time.sleep(float(e.headers.get("Retry-After") or 1 + n))
        except OSError: time.sleep(1 + n)
    return None

def api(chemin, **q):
    b = lire(f"https://api.themoviedb.org/3/{chemin}?" + urllib.parse.urlencode({"language": "fr-FR", **q})); return json.loads(b) if b else None

class Base:
    """Une ligne JSON par élément, ajoutée au fur et à mesure : une coupure ne perd rien."""
    def __init__(s, nom):
        CACHE.mkdir(parents=True, exist_ok=True); s.p = CACHE / f"{nom}.jsonl"; s.d = {}
        if s.p.exists():
            for l in s.p.open():
                try: k, v = json.loads(l); s.d[k] = v
                except ValueError: pass
        s.f = s.p.open("a")
    def mets(s, k, v):
        with verrou: s.d[k] = v; s.f.write(json.dumps([k, v], ensure_ascii=False, separators=(",", ":")) + "\n")

def court(k, x):
    return [x["id"], x.get("title") or x.get("name") or "", x.get("original_title") or x.get("original_name") or "", int((x.get("release_date") or x.get("first_air_date") or "0")[:4] or 0), x.get("genre_ids", [])[:3], round(x.get("vote_average", 0) * 10), x.get("vote_count", 0), x.get("popularity", 0), x.get("poster_path") or "", x.get("backdrop_path") or "", x.get("overview") or "", x.get("original_language") or ""]

def tous(taches, f, n=24):
    fait = 0
    with cf.ThreadPoolExecutor(n) as ex:
        for ok in ex.map(lambda t: time.time() < FIN and (f(t), True)[1], taches): fait += bool(ok)
    print(f"{fait}/{len(taches)} demandes", "(relancer pour continuer)" if fait < len(taches) else "terminé"); return fait == len(taches)

def liste():
    T = Base("titres"); P = Base("pages"); an = datetime.date.today().year; L = []
    for a in range(an + 1, 1929, -1):
        mf = 75 if a >= 2010 else 50 if a >= 1990 else 25 if a >= 1970 else 8; L += [("f", a, p, "") for p in range(1, mf + 1)]
        ms = 24 if a >= 2010 else 12 if a >= 1990 else 4; L += [("s", a, p, "") for p in range(1, ms + 1)] if a >= 1955 else []
        L += [("f", a, p, "fr") for p in range(1, 13)] + ([("s", a, p, "fr") for p in range(1, 7)] if a >= 1970 else [])
    vides = set()
    def une(t):
        k, a, p, lg = t; c = f"{k}{a}{lg}-{p}"
        if c in P.d or any(v[0] == (k, a, lg) and p > v[1] for v in list(vides)): return
        q = {"sort_by": "vote_count.desc", "page": p, "include_adult": "false", ("primary_release_year" if k == "f" else "first_air_date_year"): a}
        if lg: q["with_original_language"] = lg
        r = api("discover/" + TYPES[k], **q)
        if not r: return
        for x in r["results"]: T.mets(f"{k}{x['id']}", court(k, x))
        P.mets(c, r["total_pages"])
        if p >= r["total_pages"]: vides.add(((k, a, lg), p))
    return tous([t for t in L if f"{t[0]}{t[1]}{t[3]}-{t[2]}" not in P.d], une)

def classe(T, k):
    an = datetime.date.today().year  # connus et bien notés d'abord, avec un coup de pouce aux récents
    return sorted((v for c, v in T.d.items() if c[0] == k and v[1]), key=lambda v: -(v[6] * (3 if v[3] >= an - 1 else 1) * (FR[k] if len(v) > 11 and v[11] == "fr" else 1) + v[7] * 5))

def fiches():
    T, D = Base("titres"), Base("details"); L = [("f", v[0]) for v in classe(T, "f")[:45000]] + [("s", v[0]) for v in classe(T, "s")[:15000]]
    def une(t):
        k, i = t; r = api(f"{TYPES[k]}/{i}", append_to_response="credits")
        if r: D.mets(f"{k}{i}", [", ".join(c["name"] for c in r["credits"]["cast"][:6]), ", ".join(c["name"] for c in (r.get("created_by") if k == "s" else [c for c in r["credits"]["crew"] if c["job"] == "Director"]) or [])[:80]])
    return tous([t for t in L if f"{t[0]}{t[1]}" not in D.d], une)

def manquants(f):
    T, C = Base("titres"), Base("cherches"); L = [l.rstrip("\n").split("\t") for l in open(f)]
    def une(t):
        q = {"query": t[1], "include_adult": "false"}
        if t[2] != "0": q["year" if t[0] == "f" else "first_air_date_year"] = t[2]
        r = api("search/" + TYPES[t[0]], **q)
        if r is None: return
        for x in r["results"][:3]: T.mets(f"{t[0]}{x['id']}", court(t[0], x))
        C.mets("|".join(t), len(r["results"]))
    return tous([t for t in L if len(t) == 3 and "|".join(t) not in C.d], une)

def choix(T):
    P = [v for v in classe(T, "f") if v[8]][:AFFICHES * 2 // 3]; Q = [v for v in classe(T, "s") if v[8]][:AFFICHES - len(P)]; return P, Q

def images():
    T = Base("titres"); d = CACHE / "img"; (d / "p").mkdir(parents=True, exist_ok=True); (d / "b").mkdir(exist_ok=True); P, Q = choix(T)
    L = [("p", v[8], "w154") for v in P + Q] + [("b", v[9], "w1280") for v in ([v for v in P if v[9]][:FONDS * 3 // 5] + [v for v in Q if v[9]][:FONDS * 2 // 5])]
    def une(t):
        b = lire(f"https://image.tmdb.org/t/p/{t[2]}{t[1]}")
        if b: (d / t[0] / t[1][1:]).write_bytes(b)
    return tous([t for t in L if not (d / t[0] / t[1][1:]).exists()], une, 32)

def ranger():
    T, D = Base("titres"), Base("details"); d = CACHE / "img"; (SORTIE / "p").mkdir(parents=True, exist_ok=True); (SORTIE / "b").mkdir(exist_ok=True); P, Q = choix(T); num, back, paq = {}, [], []
    o = CACHE / "ordre.json"; avant = json.loads(o.read_text()) if o.exists() else []; deja = set(avant)  # numéros stables : les nouvelles affiches vont à la suite
    ordre = [a for a in dict.fromkeys(avant + [v[8] for v in P + Q if v[8] not in deja]) if a in deja or (d / "p" / a[1:]).exists()][:AFFICHES]; o.write_text(json.dumps(ordre))
    for a in ordre: num[a] = len(paq); paq.append(base64.b64encode((d / "p" / a[1:]).read_bytes()).decode())
    for i in range(0, len(paq), 50): (SORTIE / "p" / f"{i // 50}.json").write_text(json.dumps(paq[i:i + 50], separators=(",\n", ":")))
    for k, v in [("f", v) for v in [v for v in P if v[9]][:FONDS * 3 // 5]] + [("s", v) for v in [v for v in Q if v[9]][:FONDS * 2 // 5]]:
        f = d / "b" / v[9][1:] if v[9] else None
        if f and f.exists(): (SORTIE / "b" / f"{k}{v[0]}.jpg").write_bytes(f.read_bytes()); back.append(f"{k}{v[0]}")
    n = {}
    for k in "fs":
        L = classe(T, k)[:45000 if k == "f" else 15000]; n[k] = len(L)
        ecrire = lambda nom, X: (SORTIE / nom).write_text("[\n" + ",\n".join(json.dumps(x, ensure_ascii=False, separators=(",", ":")) for x in X) + "\n]")
        ecrire(f"{k}.json", [[v[0], v[1], v[2] if v[2] != v[1] else "", v[3], v[4], v[5], v[6], num.get(v[8], -1)] for v in L])
        for i in range(0, len(L), 2500): ecrire(f"{k}-txt-{i // 2500}.json", [[v[10][:420].rsplit(" ", 1)[0] + "…" if len(v[10]) > 420 else v[10], *D.d.get(f"{k}{v[0]}", ["", ""])] for v in L[i:i + 2500]])
    (SORTIE / "meta.json").write_text(json.dumps({"made": datetime.datetime.now().isoformat(), "posters": len(paq), "back": back, **n})); print(n, len(paq), "affiches", len(back), "fonds")

if __name__ == "__main__":
    a = sys.argv[1:] or ["liste"]; r = {"liste": liste, "fiches": fiches, "manquants": manquants, "images": images, "ranger": ranger}[a[0]](*a[1:]); sys.exit(3 if r is False else 0)
