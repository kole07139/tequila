#!/usr/bin/env python3
"""Legge una prova di misura-tasti.ps1 (tasti.csv + log di Tequila) e dice, per ogni pressione, quale pulsante parte e per quanto e' sbagliato.

    analizza.py CARTELLA [CARTELLA ...] [--json uscita.json]

In ogni cartella: tasti.csv e log-estratto.txt (o tequila-native.log). La disposizione in vigore e' quella dell'ultima riga
"keyboard controls: active pad sources seat=None": Tequila ne scrive una a ogni cambio."""
import csv, json, re, statistics as st, sys
from datetime import datetime
from pathlib import Path

GIUSTA = (10, 6, 5, 7)                       # corsa, salto, accovacciati, ricarica con la disposizione Standard
POSTO = {"Shift": 0, "Spazio": 1, "Ctrl": 2, "R": 3}
RIGA = re.compile(r"^(\S+Z)\s.*active pad sources seat=None sprint_or_handbrake=(\d+) jump=(\d+) crouch_or_horn=(\d+) reload=(\d+)")
FPS = re.compile(r"^(\S+Z)\s.*render::frames: ([\d.]+) fps")


def ora(s):
    return datetime.fromisoformat(s.replace("Z", "+00:00")).timestamp()


def leggi(cartella):
    cartella = Path(cartella)
    log = next(p for p in (cartella / "log-estratto.txt", cartella / "tequila-native.log") if p.exists())
    cambi, fps = [], []
    for riga in log.read_text(encoding="utf-8", errors="replace").splitlines():
        if m := RIGA.match(riga):
            cambi.append((ora(m[1]), tuple(int(x) for x in m.groups()[1:])))
        elif m := FPS.match(riga):
            fps.append((ora(m[1]), float(m[2])))
    with open(cartella / "tasti.csv", encoding="utf-8-sig") as f:
        cicli = list(csv.DictReader(f))
    return cambi, fps, cicli


def in_vigore(cambi, t):
    prima = [d for quando, d in cambi if quando <= t]
    return prima[-1] if prima else None


def analizza(cartella):
    cambi, fps, cicli = leggi(cartella)
    if not cicli:
        raise SystemExit(f"{cartella}: nessun ciclo")
    da, a = ora(cicli[0]["tab_giu"]), ora(cicli[-1]["tasto_su"]) + 2
    righe = []
    for c in cicli:
        t = {k: ora(c[k]) for k in ("tab_giu", "tab_su", "tasto_giu", "tasto_su")}
        posto = POSTO[c["tasto"]]
        alla_chiusura = in_vigore(cambi, t["tab_su"])
        alla_pressione = in_vigore(cambi, t["tasto_giu"])
        if alla_chiusura is None or alla_pressione is None:
            raise SystemExit(f"{cartella}: il log non dice la disposizione prima del ciclo {c['n']}")
        torna = next((q for q, d in cambi if q > t["tab_su"] and d == GIUSTA), None)
        ritardo = 0.0 if alla_chiusura == GIUSTA else (None if torna is None else (torna - t["tab_su"]) * 1000)
        sbagliato = alla_pressione[posto] != GIUSTA[posto]
        # Un tasto tenuto resta sul pulsante con cui e' partito finche' non si lascia (HeldLayout in mnk.rs).
        righe.append(dict(n=int(c["n"]), tasto=c["tasto"], modo=c["modo"], ritardo_ms=int(c["ritardo_ms"]),
                          classica_alla_chiusura=alla_chiusura != GIUSTA, pulsante=alla_pressione[posto], atteso=GIUSTA[posto],
                          sbagliato=sbagliato, torna_giusta_ms=ritardo,
                          tenuto_sbagliato_ms=(t["tasto_su"] - t["tasto_giu"]) * 1000 if sbagliato else 0.0))
    nel_tratto = [v for q, v in fps if da <= q <= a]
    tocchi = [r for r in righe if r["modo"] == "tocco"]
    tenuti = [r for r in righe if r["modo"] == "tenuto"]
    ritardi = [r["torna_giusta_ms"] for r in righe if r["torna_giusta_ms"] is not None]
    per_ritardo = {}
    for r in tocchi:
        v = per_ritardo.setdefault(r["ritardo_ms"], [0, 0])
        v[0] += r["sbagliato"]
        v[1] += 1
    per_tasto = {k: [sum(r["sbagliato"] for r in tocchi if r["tasto"] == k), sum(r["tasto"] == k for r in tocchi)] for k in POSTO}
    return dict(cartella=str(cartella), cicli=len(righe), fps_mediana=st.median(nel_tratto) if nel_tratto else None,
                fps_minimo=min(nel_tratto, default=None), fps_massimo=max(nel_tratto, default=None),
                cambi_nel_tratto=sum(da <= q <= a for q, _ in cambi),
                ruote_con_disposizione_persa=sum(r["classica_alla_chiusura"] for r in righe),
                tocchi_sbagliati=sum(r["sbagliato"] for r in tocchi), tocchi=len(tocchi),
                tenuti_sbagliati=sum(r["sbagliato"] for r in tenuti), tenuti=len(tenuti),
                ritardo_mediano_ms=st.median(ritardi) if ritardi else None, ritardo_massimo_ms=max(ritardi, default=None),
                senza_ritorno=sum(r["torna_giusta_ms"] is None for r in righe),
                per_ritardo={k: per_ritardo[k] for k in sorted(per_ritardo)}, per_tasto=per_tasto, righe=righe)


if __name__ == "__main__":
    args = sys.argv[1:]
    uscita = args.pop(args.index("--json") + 1) if "--json" in args else None
    esiti = [analizza(c) for c in args if c != "--json"]
    for e in esiti:
        print(json.dumps({k: v for k, v in e.items() if k != "righe"}, ensure_ascii=False, indent=1))
    if uscita:
        Path(uscita).write_text(json.dumps(esiti, ensure_ascii=False, indent=1))
