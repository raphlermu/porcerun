# Robot « Bons plans running » : lit des flux RSS publics de bons plans et garde ceux qui parlent de course à pied.
import json, re, sys, urllib.request, xml.etree.ElementTree as ET
from email.utils import parsedate_to_datetime

FEEDS = [
    "https://www.dealabs.com/rss/groupe/running",
    "https://www.dealabs.com/rss/groupe/chaussures-running",
    "https://www.dealabs.com/rss/groupe/trail",
    "https://www.dealabs.com/rss/groupe/montres-connectees",
    "https://www.dealabs.com/rss/search?q=running",
    "https://www.dealabs.com/rss/search?q=trail",
    "https://www.dealabs.com/rss/search?q=chaussures+running",
    "https://www.dealabs.com/rss/search?q=kiprun",
    "https://www.dealabs.com/rss/search?q=montre+gps",
    "https://www.dealabs.com/search/rss?q=running",
    "https://www.dealabs.com/rss/groupe/sport",
    "https://www.dealabs.com/rss/groupe/chaussures",
    "https://www.dealabs.com/rss/groupe/decathlon",
    "https://www.dealabs.com/rss/nouveaux",
    "https://www.dealabs.com/rss/hot",
]
KEYS = re.compile(r"running|trail|course à pied|marathon|kiprun|kalenji|evadict|asics|hoka|brooks|saucony|salomon|on running|cloudmonster|new balance|mizuno|garmin forerunner|coros|suunto|polar|montre gps|frontale|chaussettes de running|gilet d.hydratation|lampe frontale|novablast|pegasus|speedgoat|clifton|adizero", re.I)
BAD = re.compile(r"\bvélo\b|velo électrique|trottinette|football|basket-ball|ski\b|moto|casque|piles?\b|batterie|chargeur|aspirateur|télé|tv\b|smartphone|ordinateur|pneu|voiture|jouet|lego", re.I)
NS = {"media": "http://search.yahoo.com/mrss/", "pepper": "http://www.pepper.com/rss"}

def get(url):
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 (Porcerun bons plans; +https://github.com/raphlermu/porcerun)"})
    with urllib.request.urlopen(req, timeout=20) as r:
        return r.read()

deals, seen = [], set()
for f in FEEDS:
    try:
        root = ET.fromstring(get(f))
    except Exception as e:
        print("flux ignoré", f, e, file=sys.stderr)
        continue
    for it in root.iter("item"):
        title = (it.findtext("title") or "").strip()
        link = (it.findtext("link") or "").strip()
        if not title or not link or link in seen:
            continue
        desc = re.sub("<[^>]+>", " ", it.findtext("description") or "")
        if not KEYS.search(title) or BAD.search(title):
            continue
        seen.add(link)
        img = None
        m = it.find("media:content", NS)
        if m is not None:
            img = m.get("url")
        if not img:
            mm = re.search(r'<img[^>]+src="([^"]+)"', it.findtext("description") or "")
            img = mm.group(1) if mm else None
        merchant = price = None
        p = it.find("pepper:merchant", NS)
        if p is not None:
            merchant = p.get("name")
            price = p.get("price")
        if not price:
            mp = re.search(r"(\d+[,.]?\d*)\s?€", title)
            price = mp.group(0) if mp else None
        rawdesc = re.sub("<[^>]+>", " ", it.findtext("description") or "")
        old = None
        mo = re.search(r"au lieu de\s*(\d+(?:[,.]\d+)?)\s?€", title + " " + rawdesc, re.I) or re.search(r"(?:prix (?:de base|habituel|conseillé|public)|PVC|initialement)\D{0,15}(\d+(?:[,.]\d+)?)\s?€", rawdesc, re.I)
        if mo:
            old = mo.group(1) + "€"
        try:
            date = parsedate_to_datetime(it.findtext("pubDate")).isoformat()
        except Exception:
            date = None
        deals.append({"title": title[:140], "url": link, "image": img, "merchant": merchant, "price": price, "old": old, "date": date})

# garder les bons plans des 7 derniers jours déjà trouvés
import datetime
try:
    old = json.loads(get("https://github.com/raphlermu/porcerun/releases/download/android-latest/deals.json")).get("deals", [])
except Exception:
    old = []
limit = (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(days=7)).isoformat()
for d in old:
    t = d.get("title") or ""
    if d.get("url") not in seen and (d.get("date") or "") >= limit and KEYS.search(t) and not BAD.search(t):
        deals.append(d)
        seen.add(d.get("url"))
deals.sort(key=lambda d: d["date"] or "", reverse=True)
json.dump({"deals": deals[:30]}, open("deals.json", "w"), ensure_ascii=False)
print(len(deals), "bons plans trouvés")
