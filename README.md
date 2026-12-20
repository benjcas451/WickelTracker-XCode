# Wickel-Tracker (iOS + watchOS)

Native iOS-App zur Erfassung von Wickel-Vorgängen (Urin / Stuhlgang /
Beides, optional Stoffwindel oder Töpfchen), mit eingebetteter watchOS-App. Swift,
SwiftUI, keine externen Abhängigkeiten (kein SPM, keine Pods). Portiert
von einer Flutter-App — Bestandsdaten, Einstellungen und sogar noch
unbestätigte Watch-Einträge werden beim App-Store-Update nahtlos
übernommen (Details unten).

Schwester-Repos: **WickelTracker-Android** (Android + Wear OS, gleicher
Funktionsumfang, gleiches Design) sowie **StillzeitTracker-** und
**MedikamentenTracker-XCode/-Android** (gleiche Architektur- und
Design-Familie).

---

## Targets

| Target | Was | Bundle-ID |
|---|---|---|
| `wickel` | iPhone-App (SwiftUI, iOS 16+) | `org.dwarftsch.wickel` |
| `WickelWatch` | watchOS-App (SwiftUI, watchOS 10+), im App-Bundle eingebettet | `org.dwarftsch.wickel.watchkitapp` |
| `wickelTests` | Unit-Tests (Ansicht „Verlauf“: Einlesen, Maße, Speicher, Lader) | — |
| `wickelUITests` | Bildschirmfotos (`ScreenshotTests`) und Start-Tests | — |

Alle Targets sind bewusst **auf iOS/watchOS beschränkt**
(`SUPPORTED_PLATFORMS`) — macOS/visionOS wieder zu aktivieren bricht
Xcode-Cloud-Workflows und den WatchConnectivity-Code. Ebenso bleibt
`SWIFT_DEFAULT_ACTOR_ISOLATION = nonisolated`; der Code ist unter
`SWIFT_STRICT_CONCURRENCY=complete` warnungsfrei.

## Einrichtung auf einem neuen Gerät

1. Repo klonen, `wickel.xcodeproj` in **Xcode 16 oder neuer** öffnen
   (Projektformat `objectVersion 77` mit synchronisierten Ordner-Gruppen:
   Dateien im Ordner erscheinen automatisch im Target).
2. **Signing:** Automatic Signing; in den Target-Einstellungen das eigene
   Team wählen, falls abweichend. Für Simulator-Builds ist kein
   Zertifikat nötig.
3. Bauen/Starten: Scheme `wickel` (iPhone) bzw. `WickelWatch` (Uhr) auf
   einem Simulator. Das war's — keine weiteren Setup-Schritte.

Watch-Test im Simulator: gekoppeltes Paar booten (`xcrun simctl list
pairs`), iPhone-App starten — sie schiebt den aktuellen Stand per
`updateApplicationContext` auf die Uhr.

## Versionierung & Build-Nummern

- `MARKETING_VERSION`: im Projekt gepflegt, **auf App- und Watch-Target
  identisch halten** (Apple verlangt übereinstimmende
  `CFBundleShortVersionString`). **Konvention:** Major/Minor über alle
  Plattformen identisch; die Patch-Stelle darf pro Plattform divergieren.
- **Xcode Cloud überschreibt die Build-Nummer mit seiner eigenen
  Zählung** — ASC verlangt steigende Nummern nur *innerhalb desselben
  Versions-Strings*. Bei Kollision: Patch-Version anheben oder in ASC →
  Xcode Cloud → „Next Build Number“ setzen.
- **Generischer TestFlight-Installationsfehler?** Erst Geräte-Logs ziehen
  (`sudo log collect --device-name … --last 5m`) statt raten. Bekannter
  Fall in dieser App-Familie: ein DNS-Filter (NextDNS) blockte
  Apple-Endpunkte (`xp.apple.com`), die TestFlight-ServiceExtension
  crashte daran — Fix ist eine Allowlist-Freigabe, kein Build-Problem.
- Die Flutter-App war zuletzt als 1.3.0 (Build ≤ 10) im Store; die
  native App startet als **2.0.0**.

## CI / Releases (`.github/workflows/build-ipa.yml`)

`ci.yml` (bei jedem Pull Request und auf `main`) baut die App unsigniert und
lässt danach die **Unit-Tests** (`wickelTests`) im iOS-Simulator laufen; ein
Lauf, in dem kein Test ausgeführt wurde, gilt als Fehler.

Manuell per *workflow_dispatch*: baut eine **unsignierte IPA**
(inkl. eingebetteter Watch-App) und hängt sie an ein GitHub-Release
(`v<version>-<run_number>`). Unsignierte IPAs sind **nicht**
Transporter-tauglich — App-Store-Uploads laufen über Xcode
(Archive/Organizer) oder Xcode Cloud (beim Anlegen des Workflows nur
iOS-Archive-Aktionen behalten).

## Herkunft & Datenmigration (Flutter → nativ)

Die App ersetzt eine Flutter-App unter derselben Bundle-ID. Beim Update
bleiben alle Nutzerdaten erhalten (im Simulator verifiziert):

- **SQLite:** identische Datei `wickel_demo.db` im Documents-Ordner,
  identisches Schema bis `PRAGMA user_version = 2` inkl. Upgrade-Pfad von
  v1 (`stoffwindel`-Spalte); Version 3 ergänzt die Spalte `toepfchen`. Der `IsoZeit`-Parser toleriert auch die
  Mikrosekunden-Präzision alter Dart-Einträge. `last`/`undo` sortieren
  nach `time`, nicht `id` — Watch-Einträge können nachträglich mit
  älterem Zeitpunkt eintreffen.
- **Einstellungen:** Flutters shared_preferences landet in denselben
  UserDefaults, nur mit Präfix `flutter.`. Einmalige Migration inklusive
  der **Bool**-Einstellung `stoffwindel_enabled`
  (`AppSettings.migrationAusfuehren()`).
- **Watch-Warteschlange:** Die native `WatchBridge` verwendet dieselben
  UserDefaults-Schlüssel (`watch.pendingEntries`, `watch.appliedIds`)
  wie die Flutter-App — beim Update noch unbestätigte Uhr-Einträge gehen
  nicht verloren. Auch das Snapshot-Format an die Uhr ist identisch, die
  installierte Watch-App läuft nahtlos weiter.

## Architektur

```
wickel/                          iPhone-App
  Models.swift                   WickelType/PeriodStats(%)/LastEntry/WickelStats, IsoZeit
  WickelService.swift            Protokoll der Datenquellen + Factory
  DemoService.swift              lokale SQLite (sqflite-kompatibel, v2, C-API)
  ApiService.swift               REST-Client (URLSession; api.php + mTLS via Delegate)
  Netzfehler.swift               Einordnung: nie gesendet vs. mehrdeutig
  OfflineService.swift           Offline-Hülle, Warteschlange + Lesestand,
                                 Verbindungswache (NWPathMonitor)
  CloudflareServiceToken.swift   Service-Token-Header + Erkennung der
                                 Access-Abweisung (Redirect auf die Login-Seite)
  ClientIdentity.swift           PEM (crt/key) -> SecIdentity (Keychain)
  CertSource.swift               client.crt/client.key: App-Ordner oder frei
                                 gewählter Ordner (security-scoped Bookmark)
  AppOrdner.swift                hält den App-Ordner in der Dateien-App sichtbar
  AppSettings.swift              UserDefaults + Flutter-Migration (inkl. Bool)
  LocalBackupService.swift       JSON-Backup (Format kompatibel zu Android/Flutter)
  WatchBridge.swift              Warteschlange+Ack der Uhr, Snapshot-Push, getConnection
  MhTheme.swift                  Minze & Honig 2.0: Rollen hell/dunkel, Figtree, Maße
  MhBausteine.swift              Bausteine des Guides (Kopf, Buttons, Listen, Hinweise …)
  WickelDarstellung.swift        Wickel-Typen: Reihenfolge, Datenfarben, Eintrags-Zeile,
                                 Statistik-Zeile, Toast, Zeitangaben
  MhVerlauf.swift                Ansicht „Verlauf“ (Guide-Baustein, ohne SwiftUI): Modell
                                 des Verlauf-Vertrags, Leser, Maße, Speicher, Lader
  MhDiagramm.swift               Ansicht „Verlauf“ (Guide-Baustein, Swift Charts): Balken,
                                 Kurve, Ring, Legende, Hinweis beim Antippen, Tabelle
  VerlaufModell.swift            woher die Antwort kommt: Server, Zwischenspeicher oder
                                 mitgelieferte Beispielantwort (lokaler Modus)
  Beispiele/wickel-*.json        erfundene Beispielantworten für den lokalen Modus
  Bildschirmfotos.swift          nur Debug: erfundene Testdaten für den UI-Test
  HomeView/HomeViewModel/SettingsView.swift   UI
WickelWatch/                     watchOS-App (aus der Flutter-Ära 1:1 übernommen,
                                 in Minze & Honig 2.0: nur Farben + Schrift)
  WatchStore.swift               Outbox (UUID-dedupliziert), Snapshot-Spiegel, Direktbetrieb
  DirectApi.swift                REST-Client der Uhr (inkl. mTLS)
  ServerConnection.swift         übernommene Verbindung + Persistenz
  ClientIdentity.swift           PEM -> SecIdentity (watchOS)
  MhUhr.swift                    dunkle 2.0-Rollen + Figtree (ohne UIKit)
  WickelType.swift               Typen + Datenfarben
  ContentView.swift              UI
```

**Datenquellen (vom Nutzer wählbar):** Server per mTLS-Client-Zertifikat,
Server per API-Key, Server hinter Cloudflare Access per Service Token oder
lokale SQLite ohne Sync. Die `api.php` verlangt den **API-Key in jedem Fall**
— auch hinter mTLS und auch hinter Access.

Der Cloudflare-Modus (seit 2.1.0) sendet zusätzlich `CF-Access-Client-Id` und
`CF-Access-Client-Secret`. Beide Hälften liegen in eigenen Keychain-Accounts
(`cf-access-client-id`, `cf-access-client-secret`) und gehen nur gemeinsam
raus — ein halbes Token weist Cloudflare genauso ab wie gar keines.

**Access-Abweisung:** Ohne gültiges Token antwortet Cloudflare nicht mit
einem Fehler, sondern leitet auf die Login-Seite des Teams um. `URLSession`
folgt dem, sodass eine HTML-Seite mit Status 200 ankommt. `ApiService` und
`DirectApi` erkennen das am Host der finalen Antwort (Subdomain von
`cloudflareaccess.com`) bzw. an einem 403 mit `cf-ray`-Header und melden es
als Token-Problem. Die Uhr behandelt den Fall wie „Server nicht erreichbar“
und weicht auf das iPhone aus: die Anfrage wurde am Rand abgefangen, hat den
Server also nachweislich nie erreicht.

## Ansicht „Verlauf“ (Diagramme)

Unter dem Titel wechselt ein Schalter zwischen **Eintragen** und **Verlauf**.
Der Verlauf zeigt für 7 Tage, 30 Tage (Standard), 6 Monate und 1 Jahr die
Kennzahlen und Diagramme, die auch die Webseite zeigt.

**Der Server rechnet, die App zeichnet nur.** Sie holt
`GET <Basis>api.php?action=verlauf&zeitraum=7t|30t|6m|1j` (Schutz wie bei
allen anderen Aufrufen) und zeichnet, was im JSON steht – in der Reihenfolge
des Servers, mit dessen Titeln, Namen, Einheiten und Farbrollen (`data-1` …
`data-6`). Format: „Verlauf-Vertrag“, Version 1
([`docs/verlauf-vertrag.md`](docs/verlauf-vertrag.md)). In der App gibt es keine Bündelung, keine
Durchschnitte und keine Zeitzonenlogik; nur die Prozentanteile im Ring, die
Summe im Hinweis und die Achsenskala entstehen in der Oberfläche. Kommt
später ein Diagramm dazu, ändert sich nur der Server. Eine unbekannte
Diagrammart wird übersprungen; bei einer anderen Vertragsversion steht ein
Hinweis, dass die App ein Update braucht.

| Betrieb | Was zu sehen ist |
|---|---|
| Server erreichbar | die frische Antwort; sie wird je Zugang und Zeitraum im Caches-Ordner abgelegt |
| ohne Verbindung | die zuletzt geladene Antwort mit „Stand: … · ohne Verbindung“; wurde der Zeitraum nie geladen, ein Satz und „Erneut versuchen“ |
| Server lehnt ab (400, 401 …) | die Fehlermeldung, kein alter Stand |
| lokaler Modus (SQLite) | eine fest mitgelieferte, erfundene Beispielantwort, als „Beispieldaten“ gekennzeichnet – bewusst keine zweite Rechenlogik in der App |

`MhVerlauf.swift` und `MhDiagramm.swift` sind Bausteine des Design-Guides
(wie `MhTheme.swift`/`MhBausteine.swift`) und enthalten nichts
Wickel-Spezifisches; app-eigen ist nur `VerlaufModell.swift`. Die Uhr-App
hat keine Verlauf-Ansicht.

## Offline-Betrieb

Bricht die Verbindung weg, bleibt die App benutzbar. `OfflineService` legt
sich dafür über die Server-Quelle (nur in den Server-Modi, nicht im Demo).

**Lesen:** Nach jedem erfolgreichen Laden liegt die Statistik als JSON in
`Application Support/Offline/`. Scheitert das Laden an einem Netzwerkfehler,
zeigt die App diesen Stand statt einer Fehlerseite. Ob die Anfrage ankam,
spielt beim Lesen keine Rolle.

**Schreiben:** Ein Eintrag, der nicht rausging, landet in einer Warteschlange
und geht raus, sobald die Verbindung steht. Entscheidend ist `Netzfehler`:

| Fall | `URLError` | Verhalten |
|---|---|---|
| nie gesendet | kein Netz, DNS, Verbindungsaufbau, TLS | in die Warteschlange |
| mehrdeutig | Zeitüberschreitung, Abbruch mitten drin | Fehlermeldung wie bisher |

Der Unterschied verhindert Duplikate: Bei einem Abbruch mitten in der
Übertragung könnte der Server den Eintrag längst haben, ein zweiter Versuch
legte dann einen zweiten an. Die `api.php` kennt keinen
Idempotenz-Schlüssel, deshalb bleibt es in diesen Fällen bei der Meldung.

**`undoLast` wird bewusst nicht vorgemerkt.** Wartet noch ein Eintrag, nimmt
die App ihn direkt aus der Warteschlange — das ist eindeutig der zuletzt
erfasste. Ist die Warteschlange leer, muss der Server ran; offline meldet das
einen Fehler, statt die Rücknahme aufzuheben. Grund: Die API kennt für
`undoLast` keine ID, beim Nachholen träfe es womöglich einen Eintrag, den
jemand anders inzwischen angelegt hat.

**Statistik.** Wartende Einträge erhöhen die Gesamtzahlen der Zeiträume und
setzen den „letzten Eintrag“ — genau das, was die App im Vordergrund zeigt.
Die Prozentanteile bleiben, wie der Server sie gemeldet hat: Sie liessen sich
nur aus Rohdaten neu berechnen, die die API nicht liefert.

**Abgearbeitet** wird vor jedem Laden, beim Zurückkehren aus dem Hintergrund
und sobald `NWPathMonitor` wieder einen Pfad meldet. Beim ersten
Verbindungsfehler bricht der Durchlauf ab, der Rest bleibt in der
Reihenfolge stehen. Vom Server inhaltlich zurückgewiesene Einträge fliegen
raus und werden einmal gemeldet.

Die Ablage hängt am Zugang (Modus + Basis-URL). Die Uhr bleibt aussen vor:
sie führt eine eigene Outbox und bekäme sonst ein „erledigt“ gemeldet,
während der Eintrag noch beim iPhone liegt.

## Watch-Protokoll (WatchConnectivity)

Drei Strecken, alle byte-kompatibel zur abgelösten Flutter-App:

1. **Uhr → iPhone (Einträge):** `{"v":1, "action":"add", "id":<UUID>,
   "type", "time", "stoffwindel", "toepfchen"}` (`toepfchen` nur bei einem
   Töpfchen-Eintrag, fehlt = nein) — parallel per `transferUserInfo`
   (garantiert) und `sendMessage` (schnell). Das iPhone dedupliziert über
   die UUID, legt den Eintrag in der gewählten Datenquelle an und
   bestätigt erst dann (persistente Warteschlange, nichts geht verloren).
2. **iPhone → Uhr (Snapshot):** `updateApplicationContext` mit
   `{lastType, lastTime, lastStoffwindel, lastToepfchen,
   stoffwindelEnabled, toepfchenEnabled, todayTotal, updatedAt}`. Fehlende
   Töpfchen-Felder gelten als „nein“ – alte Uhr und neues iPhone (und
   umgekehrt) arbeiten weiter zusammen.
3. **Direktbetrieb:** Mit `getConnection` übernimmt die Uhr die
   Server-Verbindung des iPhones (bei mTLS inkl. PEMs, base64; im
   Cloudflare-Modus inkl. `cf_access_client_id` und
   `cf_access_client_secret`) und spricht danach selbst mit der API; ist
   der Server nicht erreichbar, fällt der Eintrag automatisch auf den Weg
   über das iPhone zurück. Ein `mode`, den die Uhr nicht kennt, gilt ihr
   als „nichts zu übernehmen“ — eine alte Uhr bleibt damit im Relay
   lauffähig.

## REST-API & Datenmodell

Alle Endpunkte unter `<Basis-URL>api.php`, Antworten JSON.

| Endpunkt | Zweck |
|---|---|
| `POST api.php?action=wickeln` | Eintrag anlegen: `{"typ": "urin", "stoffwindel": false}` (Server stempelt die Zeit selbst); bei einem Töpfchen-Eintrag zusätzlich `"toepfchen": true` |
| `GET api.php?action=stats` | Statistik je Zeitraum mit total + Prozentanteilen je Typ, `stoffwindelPct` und `toepfchenPct`, plus `last` (mit `stoffwindel`, `toepfchen`) |
| `GET api.php?action=verlauf&zeitraum=7t\|30t\|6m\|1j` | Fertig gerechnete Antwort für die Ansicht „Verlauf“ (Verlauf-Vertrag Version 1): Achse, Kennzahlen, Diagramme; 400 bei unbekanntem Zeitraum |
| `GET api.php?action=last` | letzter Eintrag |
| `GET api.php?action=heute` | Anzahl heute |
| `POST api.php?action=undo_last` | letzten Eintrag löschen (404 = keiner vorhanden) |
| `POST api.php?action=undo` | Eintrag nach ID löschen: `{"id": 42}` |

Lokale Tabelle: `entries(id, type, time, stoffwindel, toepfchen)`.

Die App nutzt davon nur `stats`, `wickeln`, `undo_last` und `verlauf`; `last`, `heute` und `undo` sind für
andere Programme da (z. B. Home Assistant).

### Eigenen Server einrichten

Die Server-Seite gehört nicht zu diesem Repo. Wer einen eigenen Server betreiben will, braucht HTTPS, PHP und
MariaDB/MySQL, diese Tabelle und eine `api.php`, die die Aufrufe oben beantwortet und den Header `X-API-Key`
prüft (sonst `401`). Dieselbe Anleitung steht in der App unter Einstellungen → „Aufbau API“ und
„Aufbau Datenbank“.

```sql
CREATE TABLE entries (
  id INT AUTO_INCREMENT PRIMARY KEY,
  type VARCHAR(20) NOT NULL,                        -- urin, stuhlgang, beides
  time DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP, -- UTC
  stoffwindel TINYINT(1) NOT NULL DEFAULT 0,
  toepfchen TINYINT(1) NOT NULL DEFAULT 0           -- nie zugleich mit stoffwindel
) CHARACTER SET utf8mb4;
```

### Stoffwindel und Töpfchen

Beide Funktionen lassen sich in den Einstellungen einzeln einschalten
(je Gerät, anfangs aus) und zeigen dann je eine Umschaltfläche auf der
Startseite und – vom iPhone gespiegelt – auf der Uhr.

- **Ein Eintrag ist entweder Stoffwindel oder Töpfchen, nie beides.** Wer
  die eine Fläche auf „Ja“ stellt, stellt die andere auf „Nein“; beide
  dürfen auf „Nein“ stehen. „Ja“ bleibt stehen, bis man es zurückstellt
  (`Merkmalwahl` in `wickel/Merkmal.swift`, Spiegel in der Watch-App).
- **Senden:** `"toepfchen": true` steht nur im Körper eines
  Töpfchen-Eintrags, sonst fehlt das Feld. Der Server lehnt beides zugleich
  mit `400` ab; der lokale Modus tut dasselbe mit demselben Text.
- **Lesen:** Fehlen `toepfchen` oder `toepfchenPct` in einer Antwort, gelten
  sie als nein bzw. 0 – ein älterer Server bleibt benutzbar.
- **Mitgeführt** wird das Merkmal in der Offline-Warteschlange, im lokalen
  Modus und in der lokalen Sicherung (`"toepfchen": 0|1` je Eintrag, Format
  bleibt 1; ältere Sicherungen ohne das Feld bleiben lesbar).
- **Verlauf:** Das Diagramm „Töpfchen pro Tag“ liefert der Server, sobald
  es im Zeitraum solche Einträge gibt; die App zeichnet es ohne eigenes
  Zutun.

## Sicherung & Gerätewechsel

Auf iOS gibt es kein Gegenstück zu Androids `backup_rules.xml` /
`data_extraction_rules.xml`. Gesteuert wird über die Dateiablage
(`Documents` wird gesichert, `Library/Caches` und `tmp` nicht),
`isExcludedFromBackup` und die Keychain-Attribute.

| | iCloud-Backup | Direkttransfer (Schnellstart) |
|---|---|---|
| Einträge (SQLite) | ✅ | ✅ |
| API-Key & Service Token (Keychain) | ❌ | ✅ |
| Client-Zertifikat | ❌ | ❌ |

Der API-Key und beide Hälften des Cloudflare Service Tokens liegen in der
Keychain, mit `kSecAttrAccessibleAfterFirstUnlock`
und **ohne** `kSecAttrSynchronizable`. Damit sind sie beim Direkttransfer und
im verschlüsselten Finder-Backup dabei, aus einem iCloud-Backup dagegen nicht
wiederherstellbar — die iOS-Entsprechung der Android-Entscheidung
„`<device-transfer>` ja, `<cloud-backup>` nein“. Nach einer Wiederherstellung
aus iCloud ist er einmal neu einzutragen. Die Uhr legt ihre übernommene
Verbindung in `ServerConnectionStore` mit demselben Attribut ab.

Client-Zertifikate (`client.crt` / `client.key`) liegen im App-Ordner der
Dateien-App und sind nach einem Gerätewechsel gegebenenfalls neu abzulegen.
Dafür müssen zwei Dinge zusammenkommen:

1. **`UIFileSharingEnabled` und `LSSupportsOpeningDocumentsInPlace` im
   Bundle.** `UIFileSharingEnabled` steht in `AppInfo.plist` und **nicht**
   als `INFOPLIST_KEY_UIFileSharingEnabled` im Projekt: diesen Schlüssel
   kennt Xcode als Build-Setting nicht und verwirft ihn kommentarlos. Genau
   daran lag es – der Schlüssel stand im Projekt und kam nie im Binary an.
   `GENERATE_INFOPLIST_FILE` bleibt `YES`; Xcode nimmt `AppInfo.plist` als
   Basis und mergt die `INFOPLIST_KEY_*`-Werte hinein.
2. **Mindestens eine sichtbare Datei in `Documents/`.** iOS blendet den
   Ordner sonst aus. `AppOrdner` hält dafür beim Start eine `README.txt`
   vor und legt sie an, sobald sie fehlt – bewusst ohne Leer-Prüfung:
   `contentsOfDirectory` zählt auch unsichtbare Punkt-Dateien mit, für iOS
   gilt der Ordner damit trotzdem als leer.

Der Build-Check liest beide Schlüssel mit `PlistBuddy` aus dem gebauten
Bundle und schlägt fehl, wenn einer nicht `true` ist. Dass beide ankommen –
einer aus der Datei, einer aus den Build-Settings – belegt zugleich, dass
der Merge greift; `CFBundleShortVersionString` wird als zweiter Beleg
mitgeprüft.

Alternativ lässt sich unter *Einstellungen → Server (mTLS-API)* ein
beliebiger anderer Ordner auswählen. Er wird als security-scoped Bookmark
gespeichert. Nach einer Wiederherstellung auf einem neuen Gerät zeigt das
Bookmark ins Leere; die App meldet das und bittet darum, den Ordner erneut
auszuwählen.

Unabhängig davon gibt es das manuelle Backup unter *Einstellungen → Backup*.

## Design-System „Minze & Honig“ (v2.0)

Quelle der Wahrheit im Code: `wickel/MhTheme.swift` (Rollen aus
`DesignGuide/tokens/design-tokens.json`, hell/dunkel nach System) und
`WickelWatch/MhUhr.swift` (Uhr, nur dunkle Rollen). Komponenten benutzen nur
Rollen, nie Skalenwerte. Farbe ist Signal, keine Fläche; höchstens eine
Hauptaktion je Ansicht; Haarlinien statt Karten mit Schatten. Schrift
Figtree 400/500/600 (`wickel/Fonts`, `WickelWatch/Fonts`, Lizenz in
`licenses/Figtree-OFL.txt`), eigene Liniensymbole `Mh*` in
`Assets.xcassets` statt Emojis und SF Symbols.

**Wickel-Typen (wie auf der Webseite):** Urin = data2 (Honig),
Urin + Stuhlgang = halber Punkt data2/data1, Nur Stuhlgang = data3
(Flieder) – nur als 10-pt-Punkt oder 4-pt-Balken, immer mit Text.

**Bildschirmfotos:** Workflow `screenshots.yml` (Push auf `claude/**` oder
von Hand) startet den UI-Test `ScreenshotTests` im Simulator, hell/dunkel
mit normaler und großer Schrift, und legt die Bilder als Artefakt
„bildschirmfotos“ ab. Die App läuft dabei im Debug-Build im Modus „Lokal
(SQLite)“ mit erfundenen Einträgen. Für die Ansicht „Verlauf“ reicht der
Test zusätzlich erfundene Antworten herein (Leerzustand, anderes Format,
Stand ohne Verbindung, Fehler) – siehe `wickel/Bildschirmfotos.swift`.
Vor den Fotos laufen im selben Workflow die Unit-Tests.

## Sicherheit / was nie ins Repo darf

API-Keys, Server-URLs von Nutzern, Zertifikate/private Schlüssel,
Provisioning-Profile. Die App liest Client-Zertifikate ausschließlich zur
Laufzeit aus ihrem Documents-Ordner.
