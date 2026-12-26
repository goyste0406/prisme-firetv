"""Images du nouveau thème (maquette3) : titres dessinés et visages, pour les titres qui ont une grande image. Relançable : tout est mis en cache."""
import base64, concurrent.futures as cf, io, json, pathlib, re, subprocess
from PIL import Image, ImageOps
D = pathlib.Path(__file__).parent; C = D / "cache/theme"; OUT = D.parent / "maquette3"
def curl(u, out=None):
    r = subprocess.run(["curl", "-s", "--max-time", "20", "--retry", "3", u], capture_output=True).stdout
    return r
def un(z):
    k, i = z[0], z[1:]; c = C / (z + ".json")
    if not c.exists():
        b = curl(f"https://api.themoviedb.org/3/{'movie' if k == 'f' else 'tv'}/{i}?language=fr-FR&append_to_response=images,{'credits' if k == 'f' else 'aggregate_credits'}&include_image_language=fr,en,null")
        if b'"id"' not in b: return z, [], "?"
        c.write_bytes(b)
    d = json.loads(c.read_bytes()); L = [x for x in d["images"]["logos"] if x["file_path"].endswith(".png") and x["aspect_ratio"] > .8]
    L.sort(key=lambda x: (x["iso_639_1"] != "fr", -x["vote_average"])); f = C / "titres" / (z + ".webp")
    if L and not f.exists():
        try:
            im = Image.open(io.BytesIO(curl("https://image.tmdb.org/t/p/w500" + L[0]["file_path"]))).convert("RGBA"); im = im.crop(im.getchannel("A").getbbox())
            g = [(r * 3 + v * 6 + b) / 10 for r, v, b, a in im.resize((60, 30)).getdata() if a > 120]
            if g and sum(g) / len(g) < 60: # titre sombre : passé en blanc pour rester lisible sur le noir
                a = im.getchannel("A"); im = Image.new("RGBA", im.size, (246, 245, 251, 0)); im.putalpha(a)
            im.thumbnail((520, 220)); im.save(f, quality=86, method=6)
        except Exception as e: print(z, e)
    P = (d.get("credits") or d.get("aggregate_credits") or {}); cr = [x for x in P.get("crew", []) if x.get("job") == "Director"][:2] + d.get("created_by", [])[:2]
    return z, [(x["name"], x["profile_path"]) for x in P.get("cast", [])[:8] + cr if x.get("profile_path")], bool(L)
def tete(n):
    nom, p = n; c = C / ("v" + p[1:])
    if not c.exists(): c.write_bytes(curl("https://image.tmdb.org/t/p/w185" + p))
    try: im = ImageOps.fit(Image.open(c).convert("RGB"), (150, 150), centering=(.5, .28)); b = io.BytesIO(); im.save(b, "WEBP", quality=72); return nom, base64.b64encode(b.getvalue()).decode()
    except Exception: return nom, None
with cf.ThreadPoolExecutor(12) as ex:
    R = list(ex.map(un, json.loads((D.parent / "maquette2/tmdb/meta.json").read_text())["back"])); G = {}
    for _, L, _ in R:
        for n, p in L: G.setdefault(n, p)
    V = {n: b for n, b in ex.map(tete, G.items()) if b}
(OUT / "gens.json").write_text(json.dumps(V, ensure_ascii=False, separators=(",", ":")))
(OUT / "titres.json").write_text(json.dumps({x.stem: base64.b64encode(x.read_bytes()).decode() for x in sorted((C / "titres").glob("*.webp"))}, separators=(",", ":")))
print(len(R), "titres,", sum(1 for r in R if r[2] is True), "logos,", len(V), "visages")
