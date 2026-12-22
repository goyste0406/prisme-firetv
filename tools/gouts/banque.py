#!/usr/bin/env python3
"""Fabrique la banque du test « Mes goûts » (IPTVPerso/gouts.json) : grands succès et classiques vus par beaucoup de monde.

Films internationaux : les plus notés sur TMDB, deux au plus par saga. Films français et séries : listes choisies ici.
Relançable ; la clé TMDB est ajoutée par l'environnement ou lue dans TMDB_TOKEN. Cache : tools/tmdb/cache.
"""
import concurrent.futures as cf, json, pathlib, sys, unicodedata, re
ICI = pathlib.Path(__file__).resolve().parent; sys.path.insert(0, str(ICI.parent / "tmdb"))
from telecharger import api
CACHE = ICI.parent / "tmdb" / "cache"; SORTIE = ICI.parent.parent / "IPTVPerso" / "gouts.json"

FILMS_FR = """Intouchables|Léon|Le Fabuleux Destin d'Amélie Poulain|Le Cinquième Élément|La Haine|Astérix & Obélix : Mission Cléopâtre|The Artist|Anatomie d'une chute|Qu'est-ce qu'on a fait au Bon Dieu ?|Arthur et les Minimoys|Demain tout commence|Taxi|Les Choristes|Bienvenue chez les Ch'tis|La Famille Bélier|Les Quatre Cents Coups|Persepolis|Nikita|Le Chant du loup|Le Comte de Monte-Cristo|Le Dîner de cons|Les Visiteurs|Astérix & Obélix contre César|À bout de souffle|Banlieue 13|Babysitting|OSS 117 : Le Caire, nid d'espions|OSS 117 : Rio ne répond plus|Jeux d'enfants|Les Rivières pourpres|Amour|Le Pacte des loups|Le Prénom|Un prophète|Alibi.com|La Môme|Delicatessen|Les Petits Mouchoirs|Le Sens de la fête|Les Misérables|Le Grand Bleu|20 Ans d'écart|Le Grand Bain|Ne le dis à personne|Ma vie de courgette|Boîte noire|La Grande Vadrouille|Astérix : Le Domaine des dieux|De rouille et d'os|Les Trois Mousquetaires : D'Artagnan|BAC Nord|Le Jeu|L'Arnacœur|Les 12 travaux d'Astérix|120 battements par minute|Un long dimanche de fiançailles|La Cité de la peur|Au revoir là-haut|Les Tuche|LOL (Laughing Out Loud)|Le Samouraï|Le Scaphandre et le Papillon|Polisse|Brice de Nice|Les Bronzés font du ski|RRRrrrr!!!|L'Auberge espagnole|La Marche de l'empereur|Les Profs|La Boum|Rien à déclarer|Kirikou et la Sorcière|Le Petit Nicolas|Le Salaire de la peur|Les Diaboliques|Supercondriaque|Nos jours heureux|8 femmes|Les Aventures de Rabbi Jacob|La Belle Époque|Le père Noël est une ordure|Papa ou maman|L'Amour ouf|La Rafle|Coco avant Chanel|Mesrine : L'Instinct de mort|L'Aile ou la Cuisse|Le Règne animal|Hors normes|Adieu les cons|Joyeux Noël|Pierrot le fou|Le Corniaud|Le Gendarme de Saint-Tropez|La Folie des grandeurs|Les Tontons flingueurs|La Soupe aux choux|Fantômas|Les Bronzés|La Chèvre|Les Compères|Le Professionnel|L'As des as|Peur sur la ville|Le Magnifique|Un singe en hiver|Cyrano de Bergerac|Jean de Florette|Manon des sources|Le Placard|La Vérité si je mens !|La Vérité si je mens ! 2|Podium|Camping|Tais-toi !|Le Vieux Fusil|Un éléphant ça trompe énormément|Trois hommes et un couffin|La Vie est un long fleuve tranquille|Indochine|La Gloire de mon père|Le Château de ma mère|Astérix et Cléopâtre|La Guerre des boutons#1962|Welcome|Indigènes|Chocolat|Un p'tit truc en plus|En fanfare|Tanguy|Hibernatus|Le Grand Restaurant|Les Sous-doués|Tout ce qui brille|Patients|Radiostars|Case départ|Pattaya|Les Kaïra|La Nuit du 12|Novembre|La French|Le Convoyeur|De battre mon cœur s'est arrêté|36 quai des Orfèvres|Les Seigneurs|Paris, je t'aime|Ensemble, c'est tout|Prête-moi ta main|Hors de prix|Mon idole|Sur mes lèvres|La Reine Margot|Le Bossu|Vidocq|Le Roi et l'Oiseau|Mon oncle|Les Vacances de Monsieur Hulot|Et Dieu… créa la femme|Plein soleil|Le Cercle rouge|Borsalino|La Piscine|César et Rosalie|Les Valseuses|Tenue de soirée|Subway|Police Python 357|Garde à vue|Buffet froid|Série noire"""
SERIES = """Friends|Game of Thrones|Breaking Bad|La casa de papel|Stranger Things|Les Simpson|Grey's Anatomy|Lupin|Dr House|The Big Bang Theory|The Walking Dead|Kaamelott|Squid Game|Prison Break|How I Met Your Mother|Peaky Blinders|Esprits criminels|HPI|Desperate Housewives|Mercredi|The Crown|Narcos|Le Bureau des légendes|Dix pour cent|Sherlock|Vikings|The Office|La Chronique des Bridgerton|The Last of Us|Better Call Saul|Lost : Les Disparus|Dexter|The Boys|The Witcher|The Mandalorian|Black Mirror|Chernobyl|Westworld|True Detective|Fargo|Mindhunter|Ozark|You|13 Reasons Why|Riverdale|Supernatural|Vampire Diaries|The Originals|Lucifer|Flash|Arrow|Marvel's Daredevil|WandaVision|Loki|Euphoria|Sex Education|Modern Family|Brooklyn Nine-Nine|South Park|Rick et Morty|Les Griffin|Futurama|Malcolm|Scrubs|Mon oncle Charlie|Suits, avocats sur mesure|Mentalist|Castle|Bones|NCIS : Enquêtes Spéciales|Les Experts|Les Experts : Miami|24 heures chrono|Homeland|Mr. Robot|Orange Is the New Black|House of Cards|The Handmaid's Tale : La Servante écarlate|Downton Abbey|Outlander|Rome|Les Soprano|Sur écoute|Mad Men|Six Feet Under|Boardwalk Empire|Band of Brothers|Le Pacifique|Spartacus|Sons of Anarchy|Yellowstone|Shameless|Weeds|Californication|Gossip Girl|Pretty Little Liars|Les Frères Scott|Newport Beach|Dawson|Beverly Hills, 90210|Buffy contre les vampires|Charmed|Smallville|Heroes|Fringe|X-Files : Aux frontières du réel|Twin Peaks|Stargate SG-1|Battlestar Galactica|Doctor Who|Star Trek|Urgences|Good Doctor|Columbo|MacGyver|L'Agence tous risques|K 2000|Magnum|Starsky et Hutch|Alerte à Malibu|Walker, Texas Ranger|Le Prince de Bel-Air|La Fête à la maison|Une nounou d'enfer|Notre belle-famille|Ma famille d'abord|Seinfeld|Sex and the City|Ally McBeal|Monk|Cold Case : Affaires classées|Les Experts : Manhattan|FBI : Portés disparus|New York, unité spéciale|The Shield|The Closer : L.A. Enquêtes prioritaires|Hawaii 5-0|Lie to Me|Person of Interest|Blacklist|Blindspot|How to Get Away with Murder|Scandal|Quantico|This Is Us|Empire|Glee|New Girl|2 Broke Girls|Mr. Bean|La Petite Maison dans la prairie|Dallas|Zorro#1957|Chapeau melon et bottes de cuir|Amicalement vôtre|Les Mystères de l'Ouest|Mission impossible|La Quatrième Dimension|Ma sorcière bien-aimée|Happy Days|Drôles de dames|Dragon Ball Z|Naruto|One Piece|L'Attaque des Titans|Death Note|Demon Slayer|Pokémon|Les Chevaliers du Zodiaque|Nicky Larson|Olive et Tom|Les Mystérieuses Cités d'or|Batman : La Série animée|Avatar, le dernier maître de l'air|Arcane|Bob l'éponge|Scooby-Doo, où es-tu ?|Tom et Jerry#1965|Elite|Dark|La Fabuleuse Madame Maisel|Ted Lasso|Succession|Severance|The White Lotus|Big Little Lies|Adolescence|DAHMER - Monstre : L'Histoire de Jeffrey Dahmer|The Haunting of Hill House|American Horror Story|Altered Carbon|Shōgun|House of the Dragon|Le Seigneur des anneaux : Les Anneaux de pouvoir|The Bear|Fallout|Reacher|Jack Ryan|The Night Manager|Gomorra|Le Jeu de la dame|Emily in Paris|Virgin River|Plus belle la vie|Demain nous appartient|Un si grand soleil|Joséphine, ange gardien|Julie Lescaut|Navarro|Commissaire Moulin|Les Cordier, juge et flic|Alice Nevers, le juge est une femme|Section de recherches|Candice Renoir|Balthazar|Capitaine Marleau|Un village français|Engrenages|Braquo|Les Revenants|Caméra Café#2001|Un gars, une fille|Scènes de ménages|Nos chers voisins|Fais pas ci, fais pas ça|Clem|Les Petits Meurtres d'Agatha Christie|Bref|Baron Noir|La Flamme|Zone blanche|Le Bazar de la Charité|Les Combattantes|Platane|Hero Corp|Hélène et les Garçons|Le Miel et les Abeilles|Premiers baisers|Totally Spies !|Oggy et les Cafards|Les Aventures de Tintin|Il était une fois… la Vie|Il était une fois… l'Homme|Ulysse 31|Astrid et Raphaëlle|Tandem|Cat's Eyes#1983|Goldorak|Capitaine Flam|Lucky Luke|Titans|Superman & Loïs|Smash|Once Upon a Time|Sense8|The Expanse|Foundation|Silo|Star Wars : Andor|Obi-Wan Kenobi|Ahsoka|Boba Fett|Marvel's The Punisher|Marvel's Jessica Jones|Moon Knight|Gotham|Peacemaker|Snowpiercer|The 100|Teen Wolf|True Blood|Penny Dreadful|Hannibal|Bates Motel|Ghost Whisperer|Medium|Médium|Good Omens|Sandman|Locke & Key|Umbrella Academy|Les Désastreuses Aventures des orphelins Baudelaire|Merlin|Kaamelott|Versailles|Marco Polo|The Last Kingdom|Les Tudors|Luther|Broadchurch|Bodyguard|Sex Education|Skins|Misfits|Fleabag|Derry Girls|Community|Parks and Recreation|30 Rock|Arrested Development|Family Business|The IT Crowd|Only Murders in the Building|Young Sheldon|Sabrina, l'apprentie sorcière|Les Nouvelles Aventures de Sabrina|Hannah Montana|Violetta|Les Sorciers de Waverly Place|Lizzie McGuire|Phinéas et Ferb|Les Razmoket|Beavis et Butt-Head|American Dad!|Archer|BoJack Horseman|One Punch Man|My Hero Academia|Jujutsu Kaisen|Fullmetal Alchemist : Brotherhood|Hunter x Hunter|Bleach|Dragon Ball|Cowboy Bebop|Neon Genesis Evangelion|Sailor Moon|Inspecteur Gadget|Les Schtroumpfs#1981|Alf|Côte Ouest|Dynastie#1981|Santa Barbara|Melrose Place|Dr Quinn, femme médecin|Les Feux de l'amour|Les Rues de San Francisco|Kojak|Hawaï police d'État|Deux flics à Miami|Clair de lune|Code Quantum|Sliders : Les Mondes parallèles|Le Caméléon|Profiler|JAG|New York, police judiciaire|FBI|Chicago Fire|Chicago Med|9-1-1|S.W.A.T.|The Rookie : Le Flic de Los Angeles|Station 19|Private Practice|Nip/Tuck|Brothers & Sisters|Damages|The Good Wife|Better Things|Billions|Your Honor|Mare of Easttown|Sharp Objects|The Undoing|Manifest|Le Problème à 3 corps|Alice in Borderland|Vis a vis|Ginny & Georgia|Outer Banks|Heartstopper|Mes premières fois|La Reine Charlotte : Un chapitre Bridgerton|Inventing Anna|The Gentlemen|Baby Reindeer : Mon petit renne|Griselda|El Chapo|Black Bird|Slow Horses|The Morning Show|See|Tulsa King|1883|1923|Landman|Lioness"""
EXCLUS = {"Cinquante Nuances de Grey", "Sexe entre amis", "Obsession", "365 jours", "Nymphomaniac : Volume 1", "Nymphomaniac : Volume 2", "After - Chapitre 1", "Love", "Salò ou les 120 Journées de Sodome", "Cinquante nuances plus sombres", "Cinquante nuances plus claires", "L'Empire des sens"}

def plat(s): return re.sub(r"[^a-z0-9]+", "", "".join(c for c in unicodedata.normalize("NFD", s.lower().replace("œ", "oe")) if not unicodedata.combining(c)))
def catalogue():
    D = {"f": {}, "s": {}}
    for l in open(CACHE / "titres.jsonl"):
        try: k, v = json.loads(l)
        except ValueError: continue
        fr = len(v) > 11 and v[11] == "fr"
        if fr or k not in D[k[0]]: D[k[0]][k] = (v, fr)
    return D

def trouver(D, k, titres, fr=False):
    P = {}
    for v, f in D[k].values():
        for t in {v[1], v[2]}: P.setdefault(plat(t), []).append((v, f))
    ids, absents = [], []
    for t in dict.fromkeys(titres):
        t, _, an = t.partition("#")   # « titre#année » quand plusieurs œuvres portent ce nom
        if an:
            q = {"primary_release_year" if k == "f" else "first_air_date_year": an}
            r = [x for x in (api("search/" + ("movie" if k == "f" else "tv"), query=t, **q) or {}).get("results", []) if x.get("poster_path")]
            if r: x = max(r, key=lambda x: x["vote_count"]); ids.append(x["id"]); absents.append(f"{t} ({an}) → {x.get('title') or x.get('name')} ({x['vote_count']})")
            else: absents.append(f"{t} ({an}) → RIEN")
            continue
        L = [x for x in P.get(plat(t), []) if x[1] or not fr] or P.get(plat(t), [])
        if L: ids.append(max(L, key=lambda x: x[0][6])[0][0]); continue
        r = (api("search/" + ("movie" if k == "f" else "tv"), query=t) or {}).get("results", [])
        r = [x for x in r if x.get("poster_path") and plat(t) in (plat(x.get("title") or x.get("name") or ""), plat(x.get("original_title") or x.get("original_name") or ""))] or r[:1]
        if r: x = max(r, key=lambda x: x["vote_count"]); ids.append(x["id"]); absents.append(f"{t} → {x.get('title') or x.get('name')} ({(x.get('release_date') or x.get('first_air_date') or '')[:4]}, {x['vote_count']})")
        else: absents.append(t + " → RIEN")
    return ids, absents

def fiche(k, i):
    f = CACHE / "gouts" / f"{k}{i}.json"
    if f.exists(): return json.loads(f.read_text())
    d = api(("movie/" if k == "f" else "tv/") + str(i), append_to_response="credits,keywords," + ("release_dates" if k == "f" else "content_ratings"))
    f.parent.mkdir(exist_ok=True)
    if d: f.write_text(json.dumps(d))
    return d

def ligne(k, d):
    L = [x for x in d["credits"]["cast"]][:5]; kw = d["keywords"].get("keywords") or d["keywords"].get("results") or []
    if k == "f":
        R = [c["certification"] for r in d["release_dates"]["results"] if r["iso_3166_1"] == "FR" for c in r["release_dates"] if c["certification"]]
        dr = [c["name"] for c in d["credits"]["crew"] if c["job"] == "Director"][:2]
    else: R = [r["rating"] for r in d["content_ratings"]["results"] if r["iso_3166_1"] == "FR" and r["rating"]]; dr = [c["name"] for c in d["created_by"]][:2]
    c = next((m.group() for x in R for m in [re.search(r"1[0268]", x)] if m), "0" if R else "")
    return {"i": d["id"], "t": d.get("title") or d.get("name"), "y": int((d.get("release_date") or d.get("first_air_date") or "0")[:4] or 0), "g": ", ".join(g["name"] for g in d["genres"]), "r": d.get("runtime") or 0,
            "v": round(d["vote_average"], 1), "n": d["vote_count"], "p": d["poster_path"], "b": d["backdrop_path"] or "", "o": (d["overview"] or "")[:230].rsplit(" ", 1)[0] + "…" if len(d["overview"] or "") > 230 else d["overview"] or "",
            "c": ",".join(d.get("origin_country") or [x["iso_3166_1"] for x in d.get("production_countries", [])]), "d": ", ".join(dr), "a": [x["name"] for x in L], "k": "|".join(f"{x['id']}:{x['name']}" for x in kw[:14]), "x": c, "s": (d.get("belongs_to_collection") or {}).get("id", 0)}

if __name__ == "__main__":
    D = catalogue()
    inter = sorted((v for v, f in D["f"].values() if not f and v[6] >= (3000 if v[3] < 1992 else 7000) and v[8] and v[1] not in EXCLUS), key=lambda v: -v[6])
    fr, m1 = trouver(D, "f", FILMS_FR.split("|"), True); se, m2 = trouver(D, "s", SERIES.split("|"))
    print("cherchés sur TMDB :", *m1, *m2, sep="\n  ")
    with cf.ThreadPoolExecutor(12) as ex:
        A = list(ex.map(lambda i: fiche("f", i), [v[0] for v in inter])); B = list(ex.map(lambda i: fiche("f", i), dict.fromkeys(fr))); C = list(ex.map(lambda i: fiche("s", i), dict.fromkeys(se)))
    saga, F = {}, []
    for d in filter(None, A):
        s = (d.get("belongs_to_collection") or {}).get("id")
        if s: saga[s] = saga.get(s, 0) + 1
        if not s or saga[s] <= 2: F.append((d["vote_count"], d))
    ids = {d["id"] for _, d in F}
    # un film français a surtout été vu en France : ses votes comptent six fois plus (rang de notoriété)
    F += [(d["vote_count"] * 6, d) for d in filter(None, B) if d["id"] not in ids]
    # un classique a surtout été vu avant TMDB : ses votes comptent davantage
    F = [(n * (2 if int((d.get("release_date") or "2000")[:4]) < 1992 and d.get("origin_country") != ["FR"] else 1), d) for n, d in F]
    films = [ligne("f", d) for _, d in sorted(F, key=lambda x: -x[0]) if d["poster_path"]]
    series = [ligne("s", d) for d in filter(None, C) if d["poster_path"]]   # ordre choisi : les plus connues d'abord
    SORTIE.write_text(json.dumps({"f": films, "s": series}, ensure_ascii=False, separators=(",", ":")))
    print(len(films), "films", len(series), "séries", SORTIE.stat().st_size // 1000, "ko")
