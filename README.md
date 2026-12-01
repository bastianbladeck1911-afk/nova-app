<div align="center">

<img src="Nova/Assets.xcassets/AppIcon.appiconset/symbol-1024.png" width="120" alt="Nova">

# Nova

**Ein persönlicher KI-Assistent – als native App für iPhone, iPad und Apple Watch.**

Nova plant den Tag, erledigt Aufträge selbstständig, steuert das Zuhause und meldet sich von selbst, wenn eine Entscheidung ansteht.

![iOS 26](https://img.shields.io/badge/iOS-26-000?logo=apple&logoColor=white)
![watchOS 11](https://img.shields.io/badge/watchOS-11-000?logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-F05138?logo=swift&logoColor=white)
![SwiftUI](https://img.shields.io/badge/SwiftUI-Liquid%20Glass-0A84FF)
[![TestFlight](https://github.com/bastianbladeck1911-afk/nova-app/actions/workflows/testflight.yml/badge.svg)](https://github.com/bastianbladeck1911-afk/nova-app/actions/workflows/testflight.yml)

</div>

---

## Überblick

| | |
|---|---|
| **Heute** | Begrüßung, Wetter am aktuellen Standort, die zwei wichtigsten Meldungen, Kalender und Erinnerungen – auf einem Himmel, der sich nach Tageszeit und Wetter färbt. |
| **Zuhause** | Licht, Szenen, Fernseher und Haustür im Stil von Apple Home. Die Tür öffnet nur mit Face ID über einen Schlüssel im Secure Enclave. |
| **Projekte** | Jedes Projekt hat einen eigenen Chat mit Nova, Routinen und Notizen. Nova arbeitet als Agent und fragt nur nach, wenn wirklich etwas zu entscheiden ist. |
| **Frag Nova** | Schreiben, sprechen oder ein Foto zeigen – die Antwort erscheint Wort für Wort. |
| **Aktivität** | Von links hereinwischen: was Nova gerade tut, worauf sie wartet, was erledigt ist. |
| **Apple Watch** | Auf die Uhr sprechen genügt: „Licht im Wohnzimmer aus“, „Erinnere mich um 19 Uhr …“. |

## Was Nova besonders macht

- **Meldet sich von selbst** – Mitteilungen mit Antwort-Knöpfen, bei Rückfragen auf Wunsch auch als echter Anruf (CallKit).
- **Live-Aktivität** – „Nova arbeitet“ erscheint in der Dynamic Island, auch wenn die App geschlossen ist.
- **„Hey Siri, frag Nova“** – über App Intents, mit Antwort per Sprache.
- **Handelt auf dem Gerät** – legt echte Einträge in Apples Erinnerungen an, wenn Nova das per stillem Push anstößt.
- **Bewegung mit Sinn** – Regen, Schnee und Sterne im Himmel, Zoom von der Projektkarte ins Projekt, Kacheln, die beim Scrollen hereinschweben. „Bewegung reduzieren“ wird respektiert.

## Aufbau

```mermaid
flowchart LR
    subgraph Geräte
        A[iPhone / iPad] --- W[Apple Watch]
    end
    A -- "HTTPS (privates Netz)" --> S[Nova-Server]
    S --> C[Claude als Agent]
    S --> H[Home Assistant]
    S -- "Push, Anruf, Live-Aktivität" --> A
```

Die App ist bewusst schlank: Denken und Handeln passiert auf dem Nova-Server, die App zeigt den Stand sofort aus dem Speicher und frischt im Hintergrund auf.
Zugangsdaten liegen nie in der App, sondern in einem Tresor auf dem Server, der sie nur benutzt und nie herausgibt.

## Projektstruktur

```text
Nova/
├── Hauptansicht.swift     Tabs, Seitenleiste, Wischgesten
├── Heute/                 Startseite und Detailblätter
├── Zuhause/               Smart Home, Haustür mit Secure Enclave
├── Projekte/              Projektliste und Chat
├── Frag/                  Fragen mit Text, Sprache, Kamera
├── Aktivitaet/            Was Nova gerade tut
├── Einstellungen/
├── Oberflaeche/           Himmel, Glas-Bausteine, Bewegung
└── Kern/                  Server, Stand, Push und Anrufe, Live-Aktivität, Uhr-Empfang
NovaUhr/                   watchOS-App (Sprachaufnahme)
NovaWidgets/               Live-Aktivität und Dynamic Island
project.yml                XcodeGen-Projektbeschreibung
```

## Bauen

Das Xcode-Projekt wird mit [XcodeGen](https://github.com/yonaskolb/XcodeGen) aus `project.yml` erzeugt:

```sh
brew install xcodegen
xcodegen generate
open Nova.xcodeproj
```

Jeder Stand auf `main` wird automatisch auf einem Mac bei GitHub gebaut, in Apples Cloud signiert und zu TestFlight hochgeladen (`.github/workflows/testflight.yml`).
Benötigte Secrets: `ASC_KEY_P8`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `NOVA_URL`.

## Hinweis

Privates Projekt, öffentlich einsehbar. Ohne eigenen Nova-Server ist die App nicht nutzbar.
Alle Rechte vorbehalten.
