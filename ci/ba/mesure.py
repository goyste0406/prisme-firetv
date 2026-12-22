"""Mesure (GitHub Actions) : pour combien de films trouve-t-on une bande-annonce officielle Apple, et par quel chemin ?"""
import json,sys,time,urllib.request,urllib.parse,re,unicodedata
i,n=int(sys.argv[1]),int(sys.argv[2]); T=json.load(open("ci/ba/titres.json"))[i::n]
UA={"User-Agent":"prisme-sonde/1.0"}
def g(u,pause=0):
    for k in range(3):
        try:
            time.sleep(pause)
            return json.load(urllib.request.urlopen(urllib.request.Request(u,headers=UA),timeout=20))
        except Exception as e:
            err=str(e); time.sleep(8*(k+1))
    print("ERREUR",u[:120],err); return None
def fold(s): return re.sub(r"[^a-z0-9]+"," ",unicodedata.normalize("NFKD",s.lower()).encode("ascii","ignore").decode()).strip()
def ok(r,t,strict=True):
    if r.get("kind")!="feature-movie" or not r.get("previewUrl"): return False
    y=int((r.get("releaseDate")or"0")[:4]); nm=fold(r.get("trackName",""))
    names={fold(x) for x in (t["fr"],t["en"],t["o"]) if fold(x)}
    if nm not in names:
        if strict: return False
        ms=abs(r.get("trackTimeMillis",0)/60000-t["m"])<=4
        if not (ms and any(nm.startswith(x+" ") or x.startswith(nm+" ") for x in names)): return False
    return abs(y-t["y"])<=1 or (not strict and abs(r.get("trackTimeMillis",0)/60000-t["m"])<=3)
res=[]
for t in T:
    R={"g":t["g"],"t":t["fr"]}
    for name,cc,media,term in [("fr_all_fr","fr","all",t["fr"]),("fr_mov_fr","fr","movie",t["fr"]),("us_all_en","us","all",t["en"]),("us_mov_en","us","movie",t["en"]),("ca_mov_fr","ca","movie",t["fr"])]:
        d=g("https://itunes.apple.com/search?"+urllib.parse.urlencode(dict(term=term,country=cc,media=media,limit=50)),3)
        L=(d or {}).get("results",[])
        s=[r for r in L if ok(r,t)]; l=[r for r in L if ok(r,t,False)]
        R[name]=[len(L),bool(s),bool(l)]
        if l: R["url"]=l[0]["previewUrl"]
    q=g("https://www.wikidata.org/w/api.php?action=query&list=search&format=json&srsearch="+urllib.parse.quote(f"haswbstatement:P4947={t['id']}"),.3)
    ids=[]
    for h in ((q or {}).get("query",{}).get("search") or [])[:1]:
        e=g(f"https://www.wikidata.org/w/api.php?action=wbgetclaims&format=json&entity={h['title']}",.3)
        c=(e or {}).get("claims",{})
        for p in ("P6398","P9586","P9751"): R[p]=[x["mainsnak"].get("datavalue",{}).get("value") for x in c.get(p,[])]
        ids=R.get("P6398") or []
    if ids:
        for cc in ("fr","us"):
            d=g(f"https://itunes.apple.com/lookup?id={','.join(ids)}&country={cc}",3)
            L=[r for r in (d or {}).get("results",[]) if r.get("previewUrl")]
            R["wd_"+cc]=bool(L)
            if L: R.setdefault("url",L[0]["previewUrl"])
    res.append(R)
s=json.dumps(res,ensure_ascii=False)
print(s)
import collections
for r in res: print("::notice title=ba::"+json.dumps(r,ensure_ascii=False).replace("%","%25"))
