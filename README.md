# ScanToFolder – Dokumentenscanner für iPhone und iPad

Mehrseitige Dokumente scannen, daraus ein **durchsuchbares PDF** (Texterkennung) erstellen und direkt in einen
**Ordner in iCloud Drive** ablegen.

## Ablauf

1. **Scannen:** Apples Dokumentenscanner erkennt die Seitenränder und löst automatisch aus. Beliebig viele Seiten
   nacheinander scannen, dann **Sichern**.
2. **Aufbereiten:** Die Seiten werden verkleinert, komprimiert und per Texterkennung (Deutsch/Englisch, auf dem Gerät)
   ausgewertet. Der Text liegt unsichtbar über dem Bild – das PDF ist durchsuchbar, Text lässt sich markieren und kopieren.
3. **Ablegen:** Es erscheinen der Ablageordner und alle Unterordner (aufklappbar, mit Suche und „Zuletzt verwendet“).
   - Dateiname anpassen (Vorschlag aus den Einstellungen, z. B. `2026-12-14-091530 Scan`)
   - Zielordner antippen → **Speichern**. Gibt es den Namen schon, wird „(2)“ angehängt.
   - **E-Mail** öffnet eine neue E-Mail mit dem PDF als Anhang (Empfänger und Betreff aus den Einstellungen).
   - **Cloud** lädt das PDF per WebDAV in die Nextcloud (DMP-Cloud) – wie in Dictate per Upload-Link oder Benutzerkonto.
   - **Teilen** öffnet das übliche Teilen-Menü (Mail, AirDrop, andere Apps …).
   - Weitere Seiten hinzuscannen (+), einzelne Seiten löschen (lange drücken), neuen Ordner anlegen.
4. Nach dem Speichern startet automatisch der nächste Scan (abschaltbar).

## PDF- und Bilddateien übernehmen

Statt zu scannen kann man der App auch vorhandene Dateien übergeben – das Scannen wird dann übersprungen und gleich die
Ablage angezeigt:

- in einer anderen App (Mail, Dateien, Safari …) **Teilen → ScanToFolder** bzw. **Öffnen in → ScanToFolder**
- auf dem Startbildschirm **„PDF oder Bild öffnen“** (mehrere Dateien möglich)
- in der Ablage über **+** weitere Dateien als Seiten anhängen

PDF-Dateien werden unverändert gespeichert (z. B. signierte PDFs bleiben gültig), solange keine Seiten gelöscht oder
hinzugefügt werden. Bilder werden wie Scans aufbereitet (Texterkennung). Bei einer einzelnen Datei wird ihr Name als
Dateiname vorgeschlagen. Nach dem Speichern einer übergebenen Datei startet kein neuer Scan.

## Einstellungen

- **Ablageordner:** ein Ordner in iCloud Drive (Auswahl über „Dateien“)
- **Dateiname:** Bezeichnung, Datum voranstellen
- **E-Mail:** Empfänger, Betreff (Präfix)
- **Cloud:** Zugang per öffentlichem Upload-Link oder Benutzerkonto (WebDAV-Ordneradresse, Benutzer, App-Passwort);
  wahlweise nach dem Upload neuer Scan. Passwörter liegen im Schlüsselbund.
- **Texterkennung**, **Bildqualität** (Klein/Mittel/Hoch), Scanner beim Start öffnen, nach dem Speichern neuer Scan
- **Vorschau anzeigen:** ausgeschaltet zeigt die Ablage nur den Dateinamen und mehr Ordner

## App bauen

Bei jeder Änderung auf `main` baut GitHub Actions die App automatisch (Workflow „App bauen“). Ergebnis ist eine
unsignierte Datei `ScanToFolder.ipa`: Repository → **Actions** → oberster grüner Lauf → **Artifacts** →
**ScanToFolder-ipa**. Installation zum Testen z. B. mit Sideloadly.

## Verteilung über TestFlight

Der Workflow **„TestFlight hochladen“** wird von Hand gestartet (Actions → TestFlight hochladen → Run workflow).

Einmalig vorher:

1. In App Store Connect eine neue App anlegen: Bundle-ID `com.gibbsganich.scantofolder`, Name „ScanToFolder“.
2. Im Repository unter Settings → Secrets and variables → Actions dieselben Secrets wie bei den anderen Apps anlegen:
   `APPLE_TEAM_ID`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`.

Datenschutzerklärung: [DATENSCHUTZ.md](DATENSCHUTZ.md) – Adresse für App Store Connect:
https://github.com/Gibbsganich/scantofolder-ios/blob/main/DATENSCHUTZ.md

## Projektstruktur

- `project.yml` – Projektbeschreibung für XcodeGen (das Xcode-Projekt wird beim Bauen erzeugt)
- `Sources/` – Swift-Quellcode (SwiftUI); `PdfBuilder.swift` Texterkennung und PDF, `FolderStore.swift` iCloud-Ordner
- `.github/workflows/` – Bauen und TestFlight

## Versionen

| Version | Änderungen |
|---|---|
| 1.3.1 | Dateiname nach dem Schema `yyyy-MM-dd-HHmmss Scan` (mit Sekunden) |
| 1.3.0 | Einstellung „Vorschau anzeigen“ (ohne Seitenvorschau mehr Platz für die Ordner); Ordnersuche am Ende der Ordnerliste |
| 1.2.0 | PDF- und Bilddateien übernehmen (Teilen/Öffnen in, „PDF oder Bild öffnen“, Anhängen über +); Scannen wird dabei übersprungen |
| 1.1.0 | Buttons „E-Mail“ (PDF als Anhang) und „Cloud“ (Upload in die Nextcloud) mit Einstellungen wie in Dictate |
| 1.0.0 | Erste Version: mehrseitiger Scan, durchsuchbares PDF, Ordnerbaum aus iCloud, Speichern, Teilen, automatischer neuer Scan |
