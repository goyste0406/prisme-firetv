"""Mesure 2 (GitHub Actions) : image et langue des bandes-annonces Apple trouvées par l'identifiant exact, et contenu des pages publiques Apple TV."""
import json,sys,time,urllib.request,urllib.parse,re,subprocess
i,n=int(sys.argv[1]),int(sys.argv[2]); T=json.load(open("ci/ba/titres.json"))[i::n]
def g(u,pause=0,raw=False,h={}):
    for k in range(3):
        try:
            time.sleep(pause); d=urllib.request.urlopen(urllib.request.Request(u,headers={"User-Agent":"prisme-sonde/1.0",**h}),timeout=25).read()
            return d.decode("utf8","ignore") if raw else json.loads(d)
        except Exception as e: err=str(e); time.sleep(4)
    return "ERR "+err if raw else None
def probe(u):
    try:
        d=json.loads(subprocess.run(["ffprobe","-v","error","-of","json","-show_streams",u],capture_output=True,text=True,timeout=40).stdout)
        v=[s for s in d["streams"] if s["codec_type"]=="video"][0]
        return [v["width"],v["height"],[s.get("tags",{}).get("language") for s in d["streams"] if s["codec_type"]=="audio"],round(float(v.get("duration") or 0))]
    except Exception as e: return str(e)[:80]
ids={t["id"]:t for t in T}
q='SELECT ?t ?i ?a WHERE { VALUES ?t { %s } ?f wdt:P4947 ?t . OPTIONAL { ?f wdt:P6398 ?i } OPTIONAL { ?f wdt:P9586 ?a } }'%" ".join('"%d"'%x for x in ids)
d=g("https://query.wikidata.org/sparql?format=json&query="+urllib.parse.quote(q))
W={}
for b in (d or {}).get("results",{}).get("bindings",[]):
    w=W.setdefault(int(b["t"]["value"]),(set(),set()))
    if "i" in b: w[0].add(b["i"]["value"])
    if "a" in b: w[1].add(b["a"]["value"])
res=[]
for t in T:
    I,A=W.get(t["id"],(set(),set())); R={"g":t["g"],"t":t["fr"],"y":t["y"],"i":len(I),"a":len(A)}
    if I:
        for cc in ("fr","ca","us"):
            d=g("https://itunes.apple.com/lookup?id=%s&country=%s"%(",".join(sorted(I)),cc),2.5)
            L=[r for r in (d or {}).get("results",[]) if r.get("previewUrl")]
            if L: R[cc]=[L[0].get("trackName"),(L[0].get("releaseDate")or"")[:4],probe(L[0]["previewUrl"])]
    for a in sorted(A)[:1]:
        p=g("https://tv.apple.com/fr/movie/"+a,.5,True)
        m=sorted(set(re.findall(r'https://[^"\\ ]+?\.m3u8[^"\\ ]*',p)))
        R["page"]=[len(p),len(m),m[:1],p[:60] if p.startswith("ERR") else ""]
        if m and len(res)<3: R["hls"]=g(m[0],0,True)[:900]
    res.append(R)
print(json.dumps(res,ensure_ascii=False))
