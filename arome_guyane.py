"""Extrait la prévision AROME Outre-mer Guyane (Météo-France, 2,5 km) pour les spots
de l'école et l'écrit dans arome.json, lu par planning-kite.html.

Source : données ouvertes Météo-France (Licence Ouverte 2.0), sans compte ni clé.
https://www.data.gouv.fr/datasets/paquets-arome-outre-mer-guyane-resolution-0-025deg-1

Usage : python arome_guyane.py            (écrit arome.json à côté du script)
Dépendance : pip install eccodes eccodeslib
"""
import datetime as dt
import json
import os
import re
import sys
import tempfile
import urllib.request

import eccodes

BUCKET = "https://meteofrance-pnt.s3.rbx.io.cloud.ovh.net"
# Mêmes spots (et mêmes id) que dans planning-kite.html
SPOTS = {
    "montjoly": (4.9161, -52.2651),
    "kourou": (5.165, -52.64),
    "cayenne": (4.94, -52.33),
    "awala": (5.75, -53.93),
}
KN = 1.943844  # m/s -> nœuds
TZ = dt.timezone(dt.timedelta(hours=-3))  # Guyane, pas d'heure d'été
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "arome.json")


def get(url, timeout=60):
    with urllib.request.urlopen(url, timeout=timeout) as r:
        return r.read()


def latest_run():
    """Dernier run AROME-OM Guyane publié, en remontant jusqu'à 3 jours."""
    now = dt.datetime.now(dt.timezone.utc).replace(minute=0, second=0, microsecond=0)
    now -= dt.timedelta(hours=now.hour % 3)  # les runs sont à 00, 03, 06… UTC
    for back in range(0, 72, 3):
        run = (now - dt.timedelta(hours=back)).strftime("%Y-%m-%dT%H:00:00Z")
        xml = get(f"{BUCKET}/?list-type=2&prefix=pnt/{run}/arome-om/GUYANE/0025/SP1/").decode()
        keys = re.findall(r"<Key>([^<]+)</Key>", xml)
        if any("__048H__" in k for k in keys):  # run complet
            return run
    raise SystemExit("Aucun run AROME-OM Guyane complet trouvé sur les 3 derniers jours.")


def read_points(data, wanted):
    """Lit un fichier GRIB2 et renvoie {shortName: {spot: valeur}} pour les champs voulus."""
    out = {}
    with tempfile.NamedTemporaryFile(suffix=".grib2", delete=False) as f:
        f.write(data)
        path = f.name
    try:
        with open(path, "rb") as f:
            while (g := eccodes.codes_grib_new_from_file(f)) is not None:
                try:
                    name = eccodes.codes_get(g, "shortName")
                    if name in wanted:
                        out[name] = {
                            sid: eccodes.codes_grib_find_nearest(g, lat, lon)[0]["value"]
                            for sid, (lat, lon) in SPOTS.items()
                        }
                finally:
                    eccodes.codes_release(g)
    finally:
        os.unlink(path)
    return out


def main():
    run = latest_run()
    run_t = dt.datetime.strptime(run, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=dt.timezone.utc)
    print("Run AROME-OM Guyane :", run, file=sys.stderr)
    base = f"{BUCKET}/pnt/{run}/arome-om/GUYANE/0025"
    series = {sid: {k: [] for k in ("time", "wind", "gust", "dir", "precip", "cloud", "cloud_low", "cape")} for sid in SPOTS}
    prev_tp = {sid: 0.0 for sid in SPOTS}
    for step in range(1, 49):
        h = f"{step:03d}H"
        try:
            sp1 = read_points(get(f"{base}/SP1/arome-om-GUYANE__0025__SP1__{h}__{run}.grib2"), {"10si", "10wdir", "max_i10fg", "tp"})
            sp2 = read_points(get(f"{base}/SP2/arome-om-GUYANE__0025__SP2__{h}__{run}.grib2"), {"lcc", "mcc", "hcc", "CAPE_INS"})
        except Exception as e:  # une échéance manquante n'arrête pas tout
            print(f"  échéance {h} ignorée : {e}", file=sys.stderr)
            continue
        local = (run_t + dt.timedelta(hours=step)).astimezone(TZ).strftime("%Y-%m-%dT%H:00")
        for sid in SPOTS:
            s = series[sid]
            tp = sp1["tp"][sid]  # cumul depuis le début du run
            l, m, hi = sp2["lcc"][sid], sp2["mcc"][sid], sp2["hcc"][sid]
            s["time"].append(local)
            s["wind"].append(round(sp1["10si"][sid] * KN, 1))
            s["gust"].append(round(sp1["max_i10fg"][sid] * KN, 1))
            s["dir"].append(round(sp1["10wdir"][sid]))
            s["precip"].append(round(max(0.0, tp - prev_tp[sid]), 1))
            # nuages : couches combinées en recouvrement aléatoire
            s["cloud"].append(round(100 * (1 - (1 - l / 100) * (1 - m / 100) * (1 - hi / 100))))
            s["cloud_low"].append(round(l))
            s["cape"].append(round(sp2["CAPE_INS"][sid]))
            prev_tp[sid] = tp
        print(f"  {h} ok", file=sys.stderr)
    doc = {
        "model": "AROME Outre-mer Guyane 0.025° (Météo-France)",
        "run": run,
        "generated": dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "units": {"wind": "kn", "gust": "kn", "dir": "deg", "precip": "mm/h", "cloud": "%", "cape": "J/kg"},
        "spots": series,
    }
    with open(OUT, "w") as f:
        json.dump(doc, f, ensure_ascii=False, separators=(",", ":"))
    print("Écrit :", OUT, file=sys.stderr)


if __name__ == "__main__":
    main()
