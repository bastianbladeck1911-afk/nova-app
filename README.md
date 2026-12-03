# Relief

Nova – Butler und Alltagsbegleiter als native App für iPhone, iPad und Apple Watch. Privates Projekt, öffentlich einsehbar; ohne eigenen Nova-Server nicht nutzbar.

Die App ist eine Wand aus Putz. Vier Regeln, überall gleich:

| Zeichen | Bedeutung |
|---|---|
| **Erhaben** | die Hauptsache eines Bereichs, nur zum Lesen |
| **Nische** | Taste – alles, was in die Wand eingelassen ist, kann man antippen |
| **Licht** | an, läuft, gewählt. Lampenfarbe = Lampe · Blau = Nova arbeitet · Orange = Nova hört zu oder braucht dich · Weiß = hier bist du |
| **Pfeil** | öffnet Näheres |

## Aufbau

```text
Relief/
├── Wand/            die Putzwand: Regeln, Höhenbild (CoreGraphics), Zeichner und Shader (Metal), Bausteine
└── Ansichten/       Heute, Zuhause, Aufträge, Chat, Leiste – bis Etappe 1 mit Beispieldaten
ReliefUhr/           Uhr-App
kern/                Butler-Kern für den Nova-Server (ab Etappe 1)
ci/bildprobe.sh      fotografiert die App im Simulator mit echter Gerätemaske
codemagic.yaml       Prüfbau mit Bildprobe · TestFlight
```

So zeichnet die Wand: Das Layout meldet jede Nische und jede erhabene Schrift mit ihrem Ort. Daraus entsteht ein Höhenbild
(grau = Wand, hell = erhaben, dunkel = vertieft). Die Grafikkarte zeichnet es weich, backt Putzkorn, Tageslicht und
Schlagschatten einmal ein und rechnet danach je Bild nur noch die Lichter. Beim Blättern gleitet die gebackene Wand mit dem Inhalt.

## Bauen

Kein Mac nötig: gebaut wird bei Codemagic, gestartet von Hand oder über die Codemagic-API.

- `pruefbau`: Simulatorbau, unsignierter Gerätebau samt Uhr-App, Bildprobe (iPhone hell/dunkel, iPad, Uhr).
- `testflight`: Archiv, Signatur in Apples Cloud, Upload. Braucht die Variablengruppe `relief` und den App-Eintrag in App Store Connect.

Bildproben-Startwerte: `-ansicht heute|zuhause|chat|auftraege -uhrzeit 09:10 -still 1`.
