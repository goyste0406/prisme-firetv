#!/usr/bin/env python3
"""Sagas, studios, chaînes d'origine, plateformes, durées : données de « Explorer » et « Parcourir » de la maquette.
Réutilise telecharger.py (cache, clé). Relançable.   python3 parcours.py demander | ranger"""
import json, sys, collections, base64, os
from telecharger import *
N = {"f": 3200, "s": 1500}
P = Base("parcours")
F = {k: json.load((SORTIE / f"{k}.json").open()) for k in N}

def demander():
    t = [(k, r[0]) for k in N for r in F[k][:N[k]] if f"{k}{r[0]}" not in P.d]
    def un(x):
        k, i = x; d = api(f"{TYPES[k]}/{i}", append_to_response="credits,watch/providers")
        if not d: return
        fr = (d.get("watch/providers", {}).get("results", {}).get("FR") or {}).get("flatrate") or []
        c = d.get("belongs_to_collection")
        P.mets(f"{k}{i}", {"rt": d.get("runtime") or (d.get("episode_run_time") or [0])[0] or 0, "pays": d.get("origin_country") or [], "bk": d.get("backdrop_path") or "",
            "col": [c["id"], c["name"], c.get("backdrop_path") or ""] if c else None,
            "co": [[z["id"], z["name"], z.get("logo_path") or ""] for z in d.get("production_companies" if k == "f" else "networks", [])],
            "pf": [[z["provider_name"], z["logo_path"]] for z in fr],
            "re": [z["name"] for z in (d.get("credits", {}).get("crew", []) if k == "f" else d.get("created_by", [])) if k == "s" or z.get("job") == "Director"],
            "sa": [[z["season_number"], z["episode_count"]] for z in d.get("seasons", []) if z["season_number"] > 0]})
    tous(t, un, 32)

PF = [("Netflix", "netflix"), ("Disney+", "disney"), ("Prime Video", "amazon prime|prime video"), ("Apple TV+", "apple tv"), ("Canal+", "canal"), ("Max", "hbo|^max"), ("Paramount+", "paramount"),
      ("Arte", "arte"), ("France TV", "france"), ("M6+", "m6|6play"), ("TF1+", "tf1")]

def ranger():
    import re
    meta = json.loads((SORTIE / "meta.json").read_text()); base = 10500; dimg = CACHE / "img" / "x"; dimg.mkdir(parents=True, exist_ok=True)
    out, img, pris = {"date": datetime.date.today().isoformat()}, [], set()
    def im(chemin, t):
        if not chemin: return -1
        c = (chemin, t)
        if c not in img: img.append(c)
        return base + img.index(c)
    for k in N:
        ids = [r[0] for r in F[k][:N[k]] if f"{k}{r[0]}" in P.d]; D = {i: P.d[f"{k}{i}"] for i in ids}
        def fond(L):
            for i in L:
                b = D[i]["bk"]
                if b and b not in pris: pris.add(b); return im(b, "w300")
            return im(D[L[0]]["bk"], "w300")
        col, co, pf, re_ = collections.OrderedDict(), collections.OrderedDict(), {}, collections.OrderedDict()
        for i in ids:
            d = D[i]
            if d["col"]: col.setdefault(d["col"][0], [d["col"], []])[1].append(i)
            for c in d["co"]: co.setdefault(c[0], [c, []])[1].append(i)
            for n, l in d["pf"]:
                for nom, rx in PF:
                    if re.search(rx, n, re.I) and not re.search("channel", n, re.I): e = pf.setdefault(nom, [l, []]); e[1].append(i) if i not in e[1] else 0; break
            for n in d["re"]: re_.setdefault(n, []).append(i)
        an = {r[0]: r[3] for r in F[k]}
        sag = sorted((v for v in col.values() if len(v[1]) >= 2), key=lambda v: min(ids.index(i) for i in v[1]))[:70] if k == "f" else []
        noms, stu = set(), []
        for c, L in sorted(co.values(), key=lambda v: -len(v[1])):
            if c[2] and len(L) >= 3 and c[1].lower() not in noms: noms.add(c[1].lower()); stu.append((c, L))
        fr = {i for i in ids if "FR" in D[i]["pays"]}
        stu = stu[:26] + [x for x in stu[26:] if len(fr & set(x[1])) > len(x[1]) * .6][:8]  # les plus gros, puis les français
        out[k] = {"sagas": [[re.sub(r"( -)? ?[(]?(Saga|Collection)[)]?$|^(Saga|Collection) ", "", c[1]).strip(), sorted(L, key=lambda i: an[i]), im(c[2], "w300") if c[2] else fond(L)] for c, L in sag],
                  "studios": [[c[1], L, fond(L), im(c[2], "w154")] for c, L in stu],
                  "plateformes": [[n, L, fond(L), im(l, "w92")] for n, (l, L) in sorted(pf.items(), key=lambda v: -len(v[1][1])) if len(L) >= 4],
                  "auteurs": [[n, L] for n, L in sorted(re_.items(), key=lambda v: -len(v[1])) if len(L) >= 3][:60],
                  "fr": sorted(fr, key=ids.index), "rt": {str(i): D[i]["rt"] for i in ids if D[i]["rt"]}}
        if k == "s": out[k]["saisons"] = {str(i): [x[1] for x in D[i]["sa"]] for i in ids if D[i]["sa"]}
        tr = []
        for p in range(1, 6): tr += [x["id"] for x in api(f"trending/{TYPES[k]}/week", page=p)["results"]]
        out[k]["top"] = tr
        g = {}
        for r in F[k][:N[k]]:
            for x in r[4]: g.setdefault(x, []).append(r[0]) if r[0] in D else 0
        out[k]["genres"] = {str(x): fond(L) for x, L in g.items() if len(L) > 3}
    def une(c):
        f = dimg / (c[1] + c[0][1:])
        if not f.exists(): b = lire(f"https://image.tmdb.org/t/p/{c[1]}{c[0]}"); b and f.write_bytes(b)
    tous(img, une, 32)
    from PIL import Image; import io
    def leger(c, t):  # la page est limitée à 256 Mo en tout
        f = dimg / (t + c[1:])
        if not f.exists(): return ""
        b = io.BytesIO(); Image.open(f).convert("RGBA" if t == "w154" else "RGB").save(b, "WEBP", quality=80 if t != "w300" else 62); return base64.b64encode(b.getvalue()).decode()
    def sombre(c):  # logo trop sombre pour le fond : la maquette le passe en blanc, comme le halo de l'appli
        f = dimg / ("w154" + c[1:]); 
        if not f.exists(): return 0
        L = [(r + g + b) / 3 for r, g, b, a in Image.open(f).convert("RGBA").getdata() if a > 128]; return int(bool(L) and sum(L) / len(L) < 85)
    for k in N:
        for e in out[k]["studios"]: e.append(sombre(img[e[3] - base][0]))
    b64 = [leger(c, t) for c, t in img]
    for i in range(0, len(b64), 50): (SORTIE / "p" / f"{(base + i) // 50}.json").write_text(json.dumps(b64[i:i + 50], separators=(",\n", ":")))
    det, ac = Base("details").d, {k: {} for k in N}
    for k in N:
        for r in F[k][:N[k]]:
            for n in det.get(f"{k}{r[0]}", [""])[0].split(", ")[:5]: n and ac[k].setdefault(n, []).append(r[0])
    out["acteurs"] = [[n, ac["f"].get(n, []), ac["s"].get(n, [])] for n in sorted(set(ac["f"]) | set(ac["s"]), key=lambda n: -len(ac["f"].get(n, [])) - len(ac["s"].get(n, []))) if len(ac["f"].get(n, [])) + len(ac["s"].get(n, [])) >= 4]
    print(len(out["acteurs"]), "acteurs")
    (SORTIE / "parcours.json").write_text(json.dumps(out, ensure_ascii=False, separators=(",", ":")))
    print(len(img), "images", sum(map(len, b64)) / 1e6, "Mo ; json", (SORTIE / "parcours.json").stat().st_size / 1e6)
    for k in N: print(k, {x: len(v) for x, v in out[k].items()}); print([(a[0], len(a[1])) for a in out[k]["sagas"][:14]], [(a[0], len(a[1])) for a in out[k]["studios"]], [(a[0], len(a[1])) for a in out[k]["plateformes"]], [(a[0], len(a[1])) for a in out[k]["auteurs"][:8]])

if __name__ == "__main__": {"demander": demander, "ranger": ranger}[sys.argv[1]]()
