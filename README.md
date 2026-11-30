# TapDeck (Arbeitstitel)

Macht das Mac-Trackpad zu einem MIDI-Eingabegerät. Die App erzeugt einen virtuellen MIDI-Port namens **TapDeck**, den Ableton Live und jede andere DAW wie einen angeschlossenen Controller sieht. Auf dem Trackpad liegen Noten, keine Samples: Welcher Sound erklingt, entscheidet das Drum Rack in der DAW.

## Bauen und starten

Voraussetzung: macOS 13 oder neuer und die Xcode Command Line Tools (`xcode-select --install`). Ein vollständiges Xcode ist nicht nötig.

```bash
cd tapdeck
./scripts/build.sh --run
```

Die fertige App liegt danach unter `build/TapDeck.app`. Schlägt der Build fehl, bitte die komplette Terminal-Ausgabe zurückschicken.

## Updates

Liegt das Projekt in einem GitHub-Repository, baut GitHub bei jeder Änderung auf `main` die App und veröffentlicht sie als Release (`.github/workflows/build.yml`). Die App prüft beim Start das neueste Release. Gibt es eine neuere Version, erscheint oben der Knopf „Update installieren“: Er lädt die neue Version, ersetzt die App und startet sie neu. Der Repository-Name steht in `Sources/TapDeck/Updater.swift`. Das Repository muss öffentlich sein, damit die App die Releases ohne Anmeldung lesen kann.

Die App ist nicht von Apple signiert und notarisiert. Beim allerersten Öffnen einer heruntergeladenen Version blockiert macOS sie deshalb: Systemeinstellungen, Datenschutz & Sicherheit, „Dennoch öffnen“. Spätere Updates über den Knopf sind davon nicht betroffen.

## In Ableton einrichten

1. TapDeck starten (der MIDI-Port existiert nur, solange die App läuft).
2. Ableton: Einstellungen, Link/Tempo/MIDI. Beim Eingang **TapDeck** den Haken bei **Track** setzen.
3. Eine MIDI-Spur mit Drum Rack anlegen, „MIDI From“ auf **TapDeck** stellen und die Spur scharf schalten.
4. In TapDeck **Spielen** drücken (⌘↩) und auf dem Trackpad trommeln.

Das 4 × 4-Layout beginnt unten links bei C1, genau wie die Pads im Drum Rack.

## Bedienung

| Aktion | Wie |
| --- | --- |
| Spielmodus starten | Knopf „Spielen“ oder ⌘↩ |
| Spielmodus beenden | Esc |
| Take sichern (Capture) | Leertaste im Spielmodus, sonst der Knopf |
| Aufnahme starten und stoppen | R im Spielmodus, sonst der Knopf |
| Pad auswählen und vorhören | Pad anklicken |
| Pads tauschen | ein Pad auf ein anderes ziehen |
| Note zuweisen | Pad wählen, dann im Drum-Rack-Raster rechts die Zielnote anklicken. Die Auswahl springt zum nächsten Pad. |
| Verbindung prüfen | „Einrichtung“, dann „Alle Pads durchspielen“ |
| Fenster im Vordergrund halten | Knopf „Fixieren“ |
| Finger und Druck als Flüssigkeit anzeigen | Knopf „Visualisierung“, im Spielmodus V |
| Take in die DAW bringen | Take-Kachel in eine MIDI-Spur ziehen |

Im Spielmodus wird der Mauszeiger festgehalten und ausgeblendet, damit Schläge nichts anklicken. Die Tastatur funktioniert weiter.

## Die drei Modi

**Pads** ist das präzise Raster zum Auslösen von Sounds, mit frei wählbarer Größe (bis 6 × 8) und einer Note pro Pad.

**Fingerdrumming** nutzt wenige große Flächen und den vollen Dynamikumfang: Wie stark der Finger landet, bestimmt die Velocity. Jeder Modus merkt sich sein eigenes Layout und seine eigenen Anschlag-Einstellungen.

**Modulation** macht das Trackpad zum Ausdrucks-Controller für Effekte und Parameter. Bis zu zwei Finger senden je X-Position, Y-Position und Druck als MIDI-Controller (voreingestellt CC 20 bis 25). Zum Zuweisen in Ableton beim Eingang „TapDeck“ auch **Remote** anhaken, die MIDI-Map einschalten (⌘M), einen Regler anklicken und in TapDeck bei der gewünschten Quelle **Senden** drücken. So kommt nur dieser eine Controller an. Modulation wird nicht in Takes aufgezeichnet.

## Capture-Regel

Alles, was gespielt wird, landet in einem Puffer, ohne dass eine Aufnahme laufen muss.

- Der Puffer enthält immer die aktuelle Phrase, höchstens die letzten 2 Minuten.
- Eine Phrase endet, wenn 5 Sekunden lang nichts gespielt wird (einstellbar von 2 bis 12 Sekunden). Sie bleibt im Puffer, bis wieder gespielt wird.
- Beginnt danach eine neue Phrase, wandert die alte als „Auto“-Take in die Leiste, statt verloren zu gehen. Es bleiben die letzten 10 Takes.
- **Capture** sichert die aktuelle Phrase sofort als Take.
- **Aufnahme** nimmt ohne Pausenregel und ohne Zeitlimit auf, bis gestoppt wird.

Takes werden als `.mid` unter `Musik/TapDeck` gespeichert. Der erste Schlag liegt auf der Eins, die Länge wird auf volle Takte aufgerundet. Damit das Timing in der DAW stimmt, muss das BPM-Feld in TapDeck zum Projekttempo passen.

## Bekannte Grenzen des MVP

- Systemgesten mit drei oder vier Fingern (Mission Control, Schreibtisch wechseln) lösen weiterhin aus. Wer mit vielen Fingern trommelt, schaltet sie am besten unter Systemeinstellungen, Trackpad, Weitere Gesten ab.
- Die Anschlagstärke wird aus Auflagefläche und Druck des Fingers berechnet. Die Startwerte sind geschätzt. Im Bereich „Anschlag“ zeigt die Zeile „Sensor“ die Rohwerte, mit denen sich das kalibrieren lässt.
- Tempo und Taktposition werden noch nicht mit der DAW synchronisiert.
- Die App liest das Trackpad über eine nicht öffentliche macOS-Schnittstelle (MultitouchSupport). Das ist für den direkten Vertrieb in Ordnung, nicht aber für den Mac App Store.

## Aufbau

```
Sources/CMultitouch   C-Brücke zur Multitouch-Schnittstelle des Systems
Sources/TapDeck
  TouchEngine.swift   Trackpad-Frames zu MIDI-Noten, läuft außerhalb des UI-Threads
  MIDIOutput.swift    virtueller CoreMIDI-Port
  CaptureBuffer.swift Puffer und Phrasenlogik
  MIDIFileWriter.swift .mid-Export
  AppState.swift      Einstellungen, Spielmodus, Takes
  Theme.swift         Design-Tokens (Farben, Abstände, Schrift)
  Views/              Oberfläche
```
