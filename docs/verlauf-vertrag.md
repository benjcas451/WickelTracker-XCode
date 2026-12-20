# Verlauf-Vertrag (Version 1)

Datenformat für die Ansicht „Verlauf“ (Diagramme) der Familien-Apps. Der Server rechnet alle Zahlen aus;
Webseite und native Apps holen dasselbe JSON und zeichnen es nur. **Apps rechnen nichts selbst.**

## Grundsätze

- Kalendertage gelten in `Europe/Berlin`. Die Datenbank speichert UTC.
- Zeiträume: `7t` (7 Kalendertage inkl. heute), `30t`, `6m` (26 Kalenderwochen Mo–So inkl. laufender),
  `1j` (12 Kalendermonate inkl. laufendem). HelloBaby: `6m`, `1j`, `alles`. Unbekannter Zeitraum → HTTP 400.
- Bei Woche und Monat stehen Zähl- und Summenwerte als **Durchschnitt pro Tag** (eine Nachkommastelle).
  Im laufenden Bündel wird über die vergangenen Tage inklusive heute gemittelt (`teilweise: true`).
- `null` bedeutet Lücke: Das Bündel liegt vor dem ersten Eintrag der App, oder es gibt keinen Mittelwert.
  `0` bedeutet: Es gab an diesem Tag nichts.
- Farben sind Token-Namen (`data-1` … `data-6`), keine Farbwerte. Jede Plattform setzt ihre Tokens ein.
- Titel und Namen kommen fertig auf Deutsch vom Server.
- Änderungen am Vertrag sind nur additiv (neue optionale Felder, neue Diagramme). Ändert sich die Bedeutung
  eines Feldes, steigt `version`.

## Antwort

```json
{
  "version": 1,
  "app": "wickel",
  "zeitraum": "30t",
  "zeitzone": "Europe/Berlin",
  "von": "2026-11-07",
  "bis": "2026-12-06",
  "buendel": "tag",
  "achse": [
    { "von": "2026-11-07", "bis": "2026-11-07", "label": "7.11.", "lang": "Samstag, 07.11.2026", "teilweise": false }
  ],
  "zusammenfassung": [
    { "name": "Ø pro Tag", "wert": 7.1, "einheit": "" }
  ],
  "diagramme": [ … ]
}
```

| Feld | Typ | Bedeutung |
|---|---|---|
| `version` | Zahl | immer `1` |
| `app` | Text | `wickel`, `stillzeit`, `trinken`, `temperatur`, `medikamente`, `schreie`, `hellobaby` |
| `zeitraum` | Text | der angefragte Schlüssel |
| `von`, `bis` | `JJJJ-MM-TT` | erster und letzter Kalendertag (Berlin) |
| `buendel` | Text | `tag`, `woche`, `monat` oder `kein` (nur zeitgetreue Kurven, `achse` leer) |
| `achse[]` | Liste | ein Eintrag je Bündel, von alt nach neu |
| `achse[].label` | Text | kurze Achsenbeschriftung („Mo“, „7.11.“, „KW 48“, „Nov“) |
| `achse[].lang` | Text | ausgeschrieben für Hinweis und Tabelle („KW 48 · 23.11.–29.11.2026“) |
| `achse[].teilweise` | Wahrheitswert | laufende Woche bzw. laufender Monat |
| `zusammenfassung[]` | Liste | Kennzahlen über dem Diagramm; `wert` ist Zahl oder Text, `einheit` darf leer sein |

## Diagramme

Jedes Diagramm hat `id`, `art`, `titel`, `einheit`.

### `art: "balken"`

```json
{ "id": "wechsel", "art": "balken", "titel": "Wechsel pro Tag", "einheit": "", "gestapelt": true,
  "reihen": [
    { "id": "urin", "name": "Urin", "farbe": "data-2", "werte": [3, 4, null] }
  ],
  "linie": null }
```

- `reihen[].werte` hat genau so viele Einträge wie `achse`.
- `gestapelt: true`: Reihen übereinander; sonst nebeneinander bzw. eine Reihe.
- Optional `reihen[].hervorheben`: gleich lange Liste aus `true`/`false` (z. B. Tagesziel erreicht).
- Optional `linie`: `{ "wert": 2000, "name": "Tagesziel" }` als waagerechte Hilfslinie.

### `art: "kurve"`

Gebündelt wie Balken (`reihen[].werte`), `null` unterbricht die Linie:

```json
{ "id": "abstand", "art": "kurve", "titel": "Ø Abstand zwischen Wechseln", "einheit": "Std.",
  "reihen": [{ "id": "abstand", "name": "Abstand", "farbe": "data-1", "werte": [2.8, 3.1, null] }], "linie": null }
```

Zeitgetreu für Messwerte (`"achse": "zeit"`), die x-Achse entspricht der echten Zeit zwischen `von` und `bis`:

```json
{ "id": "gewicht", "art": "kurve", "achse": "zeit", "titel": "Gewicht", "einheit": "kg",
  "reihen": [{ "id": "gewicht", "name": "Gewicht", "farbe": "data-1",
               "punkte": [{ "t": "2026-06-24", "w": 6.71 }, { "t": "2026-07-12", "w": 7.05 }] }],
  "linie": null }
```

- `punkte[].t`: Datum `JJJJ-MM-TT` oder Zeitpunkt `JJJJ-MM-TTThh:mm` in Berliner Zeit, aufsteigend.

### `art: "kreis"`

```json
{ "id": "anteile", "art": "kreis", "titel": "Anteile", "einheit": "",
  "segmente": [{ "id": "urin", "name": "Urin", "farbe": "data-2", "wert": 120 }] }
```

- Höchstens 6 Segmente, Segmente mit Wert 0 fehlen. Leere Liste bedeutet: keine Daten im Zeitraum.
- Darstellung als Ring mit der Summe in der Mitte; Prozente rechnet die Oberfläche aus `wert`.

## Endpunkte

Web (hinter Cloudflare Access, ohne Key): die Verlauf-Seite selbst mit `?format=json&zeitraum=…`.
Apps (Key bzw. Client-Zertifikat wie bei den übrigen Aufrufen):

| App | Aufruf |
|---|---|
| Wickel | `GET /wickel-tracker/api.php?action=verlauf&zeitraum=30t` |
| Stillzeit | `GET /stillzeit-tracker/api/?action=verlauf&zeitraum=30t` |
| Medikamente | `GET /medikamenten-tracker/api.php?action=verlauf&zeitraum=30t` |
| Trinken | `GET /trink-tracker/api.php?action=verlauf&zeitraum=30t&user_id=N` |
| Temperatur | `GET /temperatur-tracker/api.php?action=verlauf&zeitraum=30t` |
| HelloBaby | `GET /hellobaby/api/stats.php?verlauf=1j&diary=entwicklung` (`6m`, `1j`, `alles`) |

Fehler: `400` unbekannter Zeitraum oder ungültige `user_id`, `401` ohne gültigen Key, `404` unbekannte Person.

## Inhalte je App

| App | Balken | Kurve | Kreis |
|---|---|---|---|
| Wickel | Wechsel pro Tag, gestapelt Urin / Urin + Stuhl / Nur Stuhl; dazu „Töpfchen pro Tag“ (`toepfchen`), nur wenn es im Zeitraum Töpfchen-Einträge gibt | Ø Abstand zwischen Wechseln (Std., Abstände über 12 h zählen nicht) | Anteile der drei Arten |
| Stillzeit | Mahlzeiten pro Tag, gestapelt Brust / Flasche / Brei (Wasser ist keine Mahlzeit; Brei und Wasser erscheinen in allen Diagrammen nur, wenn die Familie die Option „Brei & Wasser“ eingeschaltet hat) | Stillminuten pro Tag; Flasche (ml) pro Tag | Links / Rechts / Beidseitig / Flasche / Brei / Wasser |
| Trinken | ml pro Tag der Person, Tagesziel-Linie, erreichte Tage hervorgehoben | ml pro Tag je Person | Anteile nach Getränk (ml) |
| Temperatur | Messungen pro Tag | Messwerte zeitgetreu, Linie 38 °C | unter 37,5 / 37,5 bis 37,9 / ab 38,0 °C |
| Medikamente | Gaben pro Tag, gestapelt je Medikament (5 häufigste + „Weitere“) | – | Anteile je Medikament |
| Baby-Schreie | Schreie pro Tag | Ø Intensität | – |
| HelloBaby | – | je Messfeld eine zeitgetreue Kurve (Gewicht, Größe, Kopfumfang bzw. Gewicht, Bauchumfang) | – |
