<div align="center">

<img src="Relief/Assets.xcassets/AppIcon.appiconset/symbol-1024.png" width="120" alt="Nova">

# Nova

**Ein persönlicher Butler – native App für iPhone, iPad und Apple Watch.**

Drauflosreden genügt: Licht, Termin, Erinnerung, eine Frage oder ein Auftrag kommen an der richtigen Stelle an.

</div>

---

## Die Wand

Die App ist eine Wand aus Putz. Vier Regeln, überall gleich:

| Zeichen | Bedeutung |
|---|---|
| **Erhaben** | die Hauptsache eines Bereichs, nur zum Lesen |
| **Nische** | Taste – alles, was in die Wand eingelassen ist, kann man antippen |
| **Licht** | an, läuft, gewählt. Lampenfarbe = Lampe · Blau = Nova arbeitet · Orange = Nova hört zu oder braucht dich · Weiß = hier bist du |
| **Pfeil** | öffnet Näheres |

Das Layout meldet jede Nische und jede erhabene Schrift mit ihrem Ort. Daraus entsteht ein Höhenbild; die Grafikkarte
zeichnet es weich, backt Putzkorn, Tageslicht und Schlagschatten einmal ein und rechnet danach je Bild nur noch die Lichter.
Beim Blättern gleitet die gebackene Wand mit dem Inhalt hinter Sturz und Sockel.

## Was Nova kann

| | |
|---|---|
| **Heute** | Der nächste Termin steht erhaben in der Wand, darunter was danach kommt, offene Erinnerungen, Zuhause und laufende Aufträge. Termine und Erinnerungen liegen in Apple Kalender und Erinnerungen. |
| **Zuhause** | Jede Lampe eine Nische: tippen schaltet, seitlich ziehen dimmt, halten öffnet das Detailblatt. |
| **Chat** | Schreiben oder sprechen. Nova unterscheidet selbst: „Fr 17 Uhr Pflanzen gießen“ ist eine Erinnerung, „Fr 20 Uhr Fest“ ein Termin. |
| **Aufträge** | Fortschritt in Prozent mit geschätzter Restzeit. Braucht Nova eine Entscheidung, kommt eine Meldung mit Antwort-Knöpfen; tippen führt direkt zur Frage. |
| **Apple Watch** | Aktionstaste drücken und sprechen. Zurück kommt eine Kurzbestätigung. |

## Aufbau

```mermaid
flowchart LR
    subgraph Geräte
        A[iPhone / iPad] --- W[Apple Watch]
    end
    A -- "HTTPS, privates Netz" --> K[Butler-Kern]
    K --> H[Home Assistant]
    K --> N[Nova-Dienst: Aufträge und Fragen]
    N -- "Meldung, Live-Aktivität" --> A
```

Die App ist schlank: Sie zeigt den letzten bekannten Stand sofort und frischt im Hintergrund auf. Denken und Handeln passiert auf dem eigenen Server.
Zugangsdaten liegen weder in der App noch im Kern, sondern in einem Tresor, der sie nur stellvertretend benutzt.

```text
Relief/
├── Wand/            die Putzwand: Regeln, Höhenbild (CoreGraphics), Zeichner und Shader (Metal), Bausteine
├── Ansichten/       Heute, Zuhause, Chat, Aufträge, Zuhören, Leiste
└── Kern/            Verbindung, Stand, Kalender, Zuhören, Meldungen, Live-Aktivität, Uhr-Empfang
ReliefUhr/           Uhr-App
ReliefWidgets/       Live-Aktivität für Sperrbildschirm und Dynamic Island
kern/                Butler-Kern für den eigenen Server (Python, ohne fremde Pakete) mit Tests
ci/                  Bildprobe im Simulator, Prüfung vor jedem Push
```

### Die Sperre

Der Kern entscheidet an genau einer Stelle (`kern/sperre.py`), ob ein Gerät geschaltet werden darf – im Zweifel nicht:
nur Geräte aus einer festen Liste, Gruppen und Szenen nur aus bekannten dimmbaren Lampen, und was nach dem Server klingt, nie.

## Bauen

Kein Mac nötig. Das Xcode-Projekt entsteht mit [XcodeGen](https://github.com/yonaskolb/XcodeGen) aus `project.yml`.

- `Prüfbau` (Zweig `relief`): Simulatorbau, unsignierter Gerätebau mit Uhr-App und Widgets; die Bildprobe mit Gerätemaske läuft auf Wunsch beim Start von Hand.
- `TestFlight` (Zweig `main`): Archiv, Signatur in Apples Cloud, Upload. Secrets: `ASC_KEY_P8`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `NOVA_URL`.

Tests des Kerns: `cd kern && python3 -m unittest discover -s tests`

## Hinweis

Privates Projekt, öffentlich einsehbar. Ohne eigenen Server ist die App nicht nutzbar. Alle Rechte vorbehalten.
