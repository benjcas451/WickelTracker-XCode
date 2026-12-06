import Foundation

// ============================================================================
// Minze & Honig 2.2 – Ansicht „Verlauf“: Daten und Maße (ohne SwiftUI).
//
// Liest das JSON des Verlauf-Vertrags (DesignGuide/docs/verlauf-vertrag.md,
// Version 1) und liefert alles, was die Zeichnung in MhDiagramm.swift braucht:
// Achsenskala, Zahlformat, Lage der Balken, Abschnitte der Kurve, Winkel des
// Rings, Zeilen der Tabelle. Der Server rechnet die Werte aus; hier entstehen
// nur Prozentanteile im Ring, Summen im Hinweis und die Achsenskala – so wie
// in der Web-Umsetzung (DesignGuide/web/diagramm.js).
//
// Aufbau: 1. Modell, 2. Leser, 3. Maße, 4. Speicher, 5. Zustand und Lader.
// Ab iOS 16, ohne Abhängigkeiten außer Foundation – dadurch in Unit-Tests
// ohne Oberfläche prüfbar.
// ============================================================================

// MARK: - 1. Modell

/// Eine Antwort nach Vertrag. Unbekannte Felder werden ignoriert, fehlende
/// optionale Felder bekommen neutrale Werte (leerer Text, leere Liste).
struct VerlaufAntwort: Codable, Equatable, Sendable {
  /// Die Vertragsversion, die dieser Baustein zeichnen kann.
  static let vertragsVersion = 1

  var version: Int
  var app: String
  var zeitraum: String
  var von: String
  var bis: String
  var buendel: String
  var achse: [VerlaufBuendel]
  var zusammenfassung: [VerlaufKennzahl]
  var diagramme: [VerlaufDiagramm]

  enum CodingKeys: String, CodingKey {
    case version, app, zeitraum, von, bis, buendel, achse, zusammenfassung, diagramme
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    version = try c.decode(Int.self, forKey: .version)
    app = c.text(.app)
    zeitraum = c.text(.zeitraum)
    von = c.text(.von)
    bis = c.text(.bis)
    buendel = c.text(.buendel)
    // Eine andere Version darf Felder anders meinen: nichts davon auslegen.
    guard version == VerlaufAntwort.vertragsVersion else {
      achse = []
      zusammenfassung = []
      diagramme = []
      return
    }
    achse = c.liste(.achse)
    zusammenfassung = c.liste(.zusammenfassung)
    diagramme = c.liste(.diagramme)
  }

  /// Kann dieser Baustein die Antwort zeichnen? Sonst: Hinweis auf ein Update.
  var unterstuetzt: Bool { version == VerlaufAntwort.vertragsVersion }

  /// Die Diagramme in der Reihenfolge des Servers, ohne unbekannte Arten.
  var sichtbareDiagramme: [VerlaufDiagramm] { diagramme.filter(\.bekannt) }
}

/// Ein Bündel der x-Achse: ein Tag, eine Woche oder ein Monat.
struct VerlaufBuendel: Codable, Equatable, Sendable {
  var von: String
  var bis: String
  /// Kurze Achsenbeschriftung („Mo“, „7.11.“, „KW 48“, „Nov“).
  var label: String
  /// Ausgeschrieben für Hinweis und Tabelle.
  var lang: String
  /// Laufende Woche bzw. laufender Monat.
  var teilweise: Bool

  enum CodingKeys: String, CodingKey { case von, bis, label, lang, teilweise }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    von = c.text(.von)
    bis = c.text(.bis)
    label = c.text(.label)
    lang = c.text(.lang)
    teilweise = c.wahr(.teilweise)
    if lang.isEmpty { lang = label }
  }
}

/// Wert einer Kennzahl: Zahl („6,3“) oder fertiger Text („18 von 30“).
enum VerlaufWert: Codable, Equatable, Sendable {
  case zahl(Double)
  case text(String)
  case leer

  init(from decoder: Decoder) throws {
    let c = try decoder.singleValueContainer()
    if c.decodeNil() {
      self = .leer
    } else if let zahl = try? c.decode(Double.self) {
      self = .zahl(zahl)
    } else if let text = try? c.decode(String.self) {
      self = .text(text)
    } else {
      self = .leer
    }
  }

  func encode(to encoder: Encoder) throws {
    var c = encoder.singleValueContainer()
    switch self {
    case .zahl(let zahl): try c.encode(zahl)
    case .text(let text): try c.encode(text)
    case .leer: try c.encodeNil()
    }
  }

  /// Für die Anzeige: Zahl im deutschen Format, Text unverändert, sonst „–“.
  var anzeige: String {
    switch self {
    case .zahl(let zahl): return VerlaufMass.zahl(zahl)
    case .text(let text): return text
    case .leer: return "–"
    }
  }
}

/// Eine Kennzahl über den Diagrammen.
struct VerlaufKennzahl: Codable, Equatable, Sendable {
  var name: String
  var wert: VerlaufWert
  var einheit: String

  enum CodingKeys: String, CodingKey { case name, wert, einheit }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    name = c.text(.name)
    wert = (try? c.decodeIfPresent(VerlaufWert.self, forKey: .wert)) ?? .leer
    einheit = c.text(.einheit)
  }
}

/// Ein Diagramm: Balken, Kurve (gebündelt oder zeitgetreu) oder Ring.
struct VerlaufDiagramm: Codable, Equatable, Sendable {
  static let bekannteArten: Set<String> = ["balken", "kurve", "kreis"]

  var id: String
  /// `balken`, `kurve` oder `kreis`; alles andere wird übersprungen.
  var art: String
  var titel: String
  var einheit: String
  /// Balken: Reihen übereinander statt nebeneinander.
  var gestapelt: Bool
  /// Kurve mit `"achse": "zeit"`: Messwerte auf einer zeitgetreuen x-Achse.
  var zeitachse: Bool
  var reihen: [VerlaufReihe]
  /// Waagerechte Hilfslinie (Tagesziel, 38 °C).
  var linie: VerlaufLinie?
  var segmente: [VerlaufSegment]

  enum CodingKeys: String, CodingKey {
    case id, art, titel, einheit, gestapelt, achse, reihen, linie, segmente
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = c.text(.id)
    art = c.text(.art)
    titel = c.text(.titel)
    einheit = c.text(.einheit)
    gestapelt = c.wahr(.gestapelt)
    zeitachse = c.text(.achse) == "zeit"
    reihen = c.liste(.reihen)
    linie = try? c.decodeIfPresent(VerlaufLinie.self, forKey: .linie)
    segmente = c.liste(.segmente)
  }

  func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(id, forKey: .id)
    try c.encode(art, forKey: .art)
    try c.encode(titel, forKey: .titel)
    try c.encode(einheit, forKey: .einheit)
    if art == "kreis" {
      try c.encode(segmente, forKey: .segmente)
      return
    }
    if art == "balken" { try c.encode(gestapelt, forKey: .gestapelt) }
    if zeitachse { try c.encode("zeit", forKey: .achse) }
    try c.encode(reihen, forKey: .reihen)
    try c.encode(linie, forKey: .linie)
  }

  var bekannt: Bool { VerlaufDiagramm.bekannteArten.contains(art) }
}

/// Eine Reihe eines Balken- oder Kurvendiagramms.
struct VerlaufReihe: Codable, Equatable, Sendable {
  var id: String
  var name: String
  /// Token-Name `data-1` … `data-6`, kein Farbwert.
  var farbe: String
  /// Ein Wert je Bündel; `nil` ist eine Lücke, kein Nullwert.
  var werte: [Double?]
  /// Optional je Bündel: kräftig (`true`) oder zurückgenommen (`false`).
  var hervorheben: [Bool]?
  /// Name der hervorgehobenen Balken in der Legende („Ziel erreicht“).
  var hervorhebenName: String?
  /// Nur zeitgetreue Kurve: Messpunkte, aufsteigend nach Zeit.
  var punkte: [VerlaufPunkt]

  enum CodingKeys: String, CodingKey {
    case id, name, farbe, werte, hervorheben
    case hervorhebenName = "hervorheben_name"
    case punkte
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = c.text(.id)
    name = c.text(.name)
    farbe = c.text(.farbe)
    // Elementweise lesen: `null` und Unlesbares werden zur Lücke, die Stelle
    // in der Liste bleibt erhalten.
    let roh = (try? c.decodeIfPresent([Nachsichtig<Double>].self, forKey: .werte)) ?? []
    werte = roh.map(\.wert)
    let marken = try? c.decodeIfPresent([Nachsichtig<Bool>].self, forKey: .hervorheben)
    hervorheben = marken.map { $0.map { $0.wert ?? false } }
    let marke = c.text(.hervorhebenName)
    hervorhebenName = marke.isEmpty ? nil : marke
    punkte = c.liste(.punkte)
  }
}

/// Ein Messpunkt: `t` als `JJJJ-MM-TT` oder `JJJJ-MM-TTThh:mm` (Berliner Zeit).
struct VerlaufPunkt: Codable, Equatable, Sendable {
  var t: String
  var w: Double
}

/// Ein Segment des Rings.
struct VerlaufSegment: Codable, Equatable, Sendable {
  var id: String
  var name: String
  var farbe: String
  var wert: Double

  enum CodingKeys: String, CodingKey { case id, name, farbe, wert }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = c.text(.id)
    name = c.text(.name)
    farbe = c.text(.farbe)
    wert = try c.decode(Double.self, forKey: .wert)
  }
}

/// Waagerechte Hilfslinie mit Namen.
struct VerlaufLinie: Codable, Equatable, Sendable {
  var wert: Double
  var name: String

  enum CodingKeys: String, CodingKey { case wert, name }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    wert = try c.decode(Double.self, forKey: .wert)
    name = c.text(.name)
  }
}

/// Liest ein Listenelement, ohne dass ein unlesbares die ganze Liste kippt.
private struct Nachsichtig<Wert: Decodable>: Decodable {
  let wert: Wert?

  init(from decoder: Decoder) throws {
    wert = try? Wert(from: decoder)
  }
}

extension KeyedDecodingContainer {
  fileprivate func text(_ schluessel: Key) -> String {
    (try? decodeIfPresent(String.self, forKey: schluessel)) ?? ""
  }

  fileprivate func wahr(_ schluessel: Key) -> Bool {
    (try? decodeIfPresent(Bool.self, forKey: schluessel)) ?? false
  }

  /// Liste, in der unlesbare Elemente fehlen (Reihen, Punkte, Diagramme).
  fileprivate func liste<Wert: Decodable>(_ schluessel: Key) -> [Wert] {
    let roh = (try? decodeIfPresent([Nachsichtig<Wert>].self, forKey: schluessel)) ?? []
    return roh.compactMap(\.wert)
  }
}

// MARK: - 2. Leser

enum VerlaufLeser {
  /// Liest eine Antwort. Wirft, wenn die Daten kein JSON-Objekt mit `version`
  /// sind (z. B. eine HTML-Fehlerseite).
  static func lesen(_ data: Data) throws -> VerlaufAntwort {
    try JSONDecoder().decode(VerlaufAntwort.self, from: data)
  }
}

// MARK: - 3. Maße

/// Achsenskala ab 0 mit vier gleichen Schritten.
struct VerlaufSkala: Equatable, Sendable {
  let max: Double
  let schritte: [Double]
}

/// Wertebereich einer Messkurve, die nicht bei 0 beginnt.
struct VerlaufBereich: Equatable, Sendable {
  let min: Double
  let max: Double

  /// Fünf Gitterlinien von unten nach oben.
  var schritte: [Double] {
    (0...4).map { VerlaufMass.rund(min + (max - min) * Double($0) / 4) }
  }
}

/// Ein Balken (bzw. Balkenabschnitt) in Werten der Achsen.
struct VerlaufBalken: Equatable, Sendable {
  let reihe: Int
  /// Stelle auf der x-Achse (Index in `achse`).
  let index: Int
  let von: Double
  let bis: Double
  /// Platz nebeneinander: Spalte `spalte` von `spalten` (gestapelt: 0 von 1).
  let spalte: Int
  let spalten: Int
  /// Laufendes Bündel: leicht zurückgenommen.
  let teilweise: Bool
  /// Nicht hervorgehoben: zurückgenommen.
  let gedimmt: Bool

  /// Deckkraft wie im Web (`.ist-teilweise` 0,7 · `.ist-gedimmt` 0,45).
  var deckkraft: Double { teilweise ? 0.7 : (gedimmt ? 0.45 : 1) }
}

/// Ein Punkt einer gebündelten Kurve. Punkte mit gleichem `abschnitt` hängen
/// zusammen; eine Lücke (`null`) beginnt einen neuen Abschnitt.
struct VerlaufKurvenpunkt: Equatable, Sendable {
  let reihe: Int
  let index: Int
  let wert: Double
  let abschnitt: Int
}

/// Ein Bogen des Rings als Anteil am Vollkreis (0 … 1, Start oben).
struct VerlaufBogen: Equatable, Sendable {
  let start: Double
  let ende: Double
}

/// Die Werte eines Diagramms als Tabelle (lesbare Alternative).
struct VerlaufTabelle: Equatable, Sendable {
  let spalten: [String]
  let zeilen: [[String]]
}

enum VerlaufMass {

  static let leerText = "Noch keine Werte in diesem Zeitraum"

  private static let schrittweiten: [Double] = [1, 1.5, 2, 2.5, 3, 4, 5, 6, 8]

  static func rund(_ x: Double) -> Double { (x * 1000).rounded() / 1000 }

  /// Schöne Obergrenze mit vier gleichen Schritten ab 0.
  static func skala(_ max: Double) -> VerlaufSkala {
    guard max.isFinite, max > 0 else {
      return VerlaufSkala(max: 1, schritte: [0, 0.25, 0.5, 0.75, 1])
    }
    var potenz = pow(10, (log10(max / 4)).rounded(.down))
    var schritt: Double?
    while schritt == nil {
      schritt = schrittweiten.map { $0 * potenz }.first { $0 * 4 >= max - 1e-9 }
      potenz *= 10
    }
    let liste = (0...4).map { rund((schritt ?? 1) * Double($0)) }
    return VerlaufSkala(max: liste[4], schritte: liste)
  }

  /// Wertebereich für Messkurven: ganze Zahlen unter- und oberhalb der Werte.
  static func bereich(_ werte: [Double?]) -> VerlaufBereich {
    let gueltig = werte.compactMap { $0 }.filter(\.isFinite)
    guard let kleinster = gueltig.min(), let groesster = gueltig.max() else {
      return VerlaufBereich(min: 0, max: 1)
    }
    let unten = kleinster.rounded(.down)
    var oben = groesster.rounded(.up)
    if oben <= unten { oben = unten + 1 }
    return VerlaufBereich(min: unten, max: oben)
  }

  /// Zahl im deutschen Format: Tausenderpunkt, höchstens zwei
  /// Nachkommastellen, `nil` → „–“.
  static func zahl(_ wert: Double?, einheit: String = "") -> String {
    guard let wert, wert.isFinite else { return "–" }
    // Kaufmännisch wie `Math.round` im Web (halbe Werte nach oben).
    let hundertstel = (wert * 100 + 0.5).rounded(.down)
    guard abs(hundertstel) < 9e17 else { return "–" }
    let betrag = Int64(abs(hundertstel))
    var text = tausender(betrag / 100)
    let rest = Int(betrag % 100)
    if rest != 0 {
      text += "," + (rest % 10 == 0 ? String(rest / 10) : (rest < 10 ? "0\(rest)" : String(rest)))
    }
    if hundertstel < 0 { text = "−" + text }
    return einheit.isEmpty ? text : text + " " + einheit
  }

  private static func tausender(_ zahl: Int64) -> String {
    let ziffern = Array(String(zahl))
    var text = ""
    for (stelle, ziffer) in ziffern.enumerated() {
      if stelle > 0, (ziffern.count - stelle) % 3 == 0 { text.append(".") }
      text.append(ziffer)
    }
    return text
  }

  /// Jede wievielte Achsenbeschriftung gezeigt wird, damit sie sich nicht
  /// überdecken (Standard: mindestens 28 pt je Beschriftung).
  static func labelSchritt(anzahl: Int, breite: Double, platzJeLabel: Double = 28) -> Int {
    guard anzahl > 0, breite > 0 else { return 1 }
    return Swift.max(1, Int((platzJeLabel / (breite / Double(anzahl))).rounded(.up)))
  }

  /// Die Stellen, die eine Beschriftung bekommen – die letzte immer.
  static func labelStellen(anzahl: Int, schritt: Int) -> [Int] {
    guard anzahl > 0 else { return [] }
    let weite = Swift.max(1, schritt)
    return (0..<anzahl).filter { (anzahl - 1 - $0) % weite == 0 }
  }

  /// Hat das Diagramm nichts zu zeigen?
  static func istLeer(_ diagramm: VerlaufDiagramm) -> Bool {
    if diagramm.art == "kreis" { return diagramm.segmente.isEmpty }
    return !diagramm.reihen.contains { reihe in
      if diagramm.zeitachse { return !reihe.punkte.isEmpty }
      return reihe.werte.contains { wert in
        guard let wert else { return false }
        return wert != 0
      }
    }
  }

  /// Wert einer Reihe an einer Stelle; außerhalb der Liste eine Lücke.
  static func wertAn(_ reihe: VerlaufReihe, _ index: Int) -> Double? {
    guard reihe.werte.indices.contains(index), let wert = reihe.werte[index], wert.isFinite
    else { return nil }
    return wert
  }

  /// Größter Wert für die Achse: bei gestapelten Balken die höchste Summe,
  /// sonst der höchste Einzelwert; die Hilfslinie zählt mit.
  static func hoechstwert(_ diagramm: VerlaufDiagramm, anzahl: Int) -> Double {
    let gestapelt = diagramm.art == "balken" && diagramm.gestapelt
    var hoechst = 0.0
    for index in 0..<Swift.max(0, anzahl) {
      var summe = 0.0
      for reihe in diagramm.reihen {
        guard let wert = wertAn(reihe, index) else { continue }
        summe = gestapelt ? summe + wert : Swift.max(summe, wert)
      }
      hoechst = Swift.max(hoechst, summe)
    }
    if let linie = diagramm.linie, linie.wert.isFinite { hoechst = Swift.max(hoechst, linie.wert) }
    return hoechst
  }

  /// Summe aller Reihen an einer Stelle (Hinweis bei gestapelten Balken);
  /// `nil`, wenn dort keine Reihe einen Wert hat.
  static func summe(_ diagramm: VerlaufDiagramm, index: Int) -> Double? {
    let werte = diagramm.reihen.compactMap { wertAn($0, index) }
    return werte.isEmpty ? nil : werte.reduce(0, +)
  }

  /// Balken in Achsenwerten: gestapelt übereinander ohne Lücke, sonst
  /// nebeneinander; immer ab 0. Werte ≤ 0 und Lücken ergeben keinen Balken.
  static func balken(_ diagramm: VerlaufDiagramm, achse: [VerlaufBuendel]) -> [VerlaufBalken] {
    let spalten = diagramm.gestapelt ? 1 : Swift.max(1, diagramm.reihen.count)
    var liste: [VerlaufBalken] = []
    for index in achse.indices {
      var basis = 0.0
      for (nummer, reihe) in diagramm.reihen.enumerated() {
        guard let wert = wertAn(reihe, index), wert > 0 else { continue }
        var gedimmt = false
        if let marken = reihe.hervorheben {
          gedimmt = !(marken.indices.contains(index) && marken[index])
        }
        liste.append(
          VerlaufBalken(
            reihe: nummer, index: index, von: basis, bis: basis + wert,
            spalte: diagramm.gestapelt ? 0 : nummer, spalten: spalten,
            teilweise: achse[index].teilweise, gedimmt: gedimmt))
        if diagramm.gestapelt { basis += wert }
      }
    }
    return liste
  }

  /// Punkte einer gebündelten Kurve; eine Lücke trennt die Linie.
  static func kurvenpunkte(_ diagramm: VerlaufDiagramm, anzahl: Int) -> [VerlaufKurvenpunkt] {
    var liste: [VerlaufKurvenpunkt] = []
    var abschnitt = 0
    for (nummer, reihe) in diagramm.reihen.enumerated() {
      var offen = false
      for index in 0..<Swift.max(0, anzahl) {
        guard let wert = wertAn(reihe, index) else {
          offen = false
          continue
        }
        if !offen {
          abschnitt += 1
          offen = true
        }
        liste.append(
          VerlaufKurvenpunkt(reihe: nummer, index: index, wert: wert, abschnitt: abschnitt))
      }
    }
    return liste
  }

  /// Bögen des Rings als Anteile am Vollkreis, Start oben.
  static func ringBoegen(_ werte: [Double]) -> [VerlaufBogen] {
    let positiv = werte.map { $0.isFinite && $0 > 0 ? $0 : 0 }
    let summe = positiv.reduce(0, +)
    guard summe > 0 else { return [] }
    var start = 0.0
    return positiv.map { wert in
      let ende = start + wert / summe
      defer { start = ende }
      return VerlaufBogen(start: start, ende: Swift.min(1, ende))
    }
  }

  /// Summe der Segmente (steht in der Mitte des Rings).
  static func ringSumme(_ segmente: [VerlaufSegment]) -> Double {
    segmente.reduce(0) { $0 + $1.wert }
  }

  /// Steht die Legende unter dem Ring statt daneben? Ja, sobald ein Name
  /// länger als 14 Zeichen ist – neben dem Ring bräche er mehrfach um.
  static func ringLegendeDarunter(_ segmente: [VerlaufSegment]) -> Bool {
    segmente.contains { $0.name.count > 14 }
  }

  /// Anteil in ganzen Prozent.
  static func prozent(_ wert: Double, von summe: Double) -> Int {
    guard summe > 0, wert.isFinite else { return 0 }
    return Int((wert / summe * 100 + 0.5).rounded(.down))
  }

  // MARK: Zeit (Wandzeit ohne Umrechnung)

  /// Zeitpunkt als Sekunden auf einer gleichmäßigen Achse. Datum und Uhrzeit
  /// werden genommen, wie sie dastehen (Berliner Wandzeit) – keine Zeitzone,
  /// keine Sommerzeit. Ein Datum ohne Uhrzeit liegt auf 12 Uhr.
  static func zeitwert(_ t: String) -> Double? {
    guard let teile = zeitTeile(t) else { return nil }
    let tage = tageSeitEpoche(jahr: teile.jahr, monat: teile.monat, tag: teile.tag)
    return Double(tage) * 86_400 + Double(teile.stunde ?? 12) * 3_600
      + Double(teile.minute ?? 0) * 60
  }

  /// „24.06.2026“ bzw. „24.06.2026, 08:15 Uhr“ für Hinweis und Tabelle.
  static func datumText(_ t: String) -> String {
    guard let teile = zeitTeile(t) else { return "" }
    var text = "\(zwei(teile.tag)).\(zwei(teile.monat)).\(teile.jahr)"
    if let stunde = teile.stunde, let minute = teile.minute {
      text += ", \(zwei(stunde)):\(zwei(minute)) Uhr"
    }
    return text
  }

  /// „24.06.26“ für die Achse; Gegenstück zu `zeitwert`.
  static func datumKurz(_ zeitwert: Double) -> String {
    guard zeitwert.isFinite else { return "" }
    let datum = datumAusTagen(Int((zeitwert / 86_400).rounded(.down)))
    return "\(zwei(datum.tag)).\(zwei(datum.monat)).\(zwei(((datum.jahr % 100) + 100) % 100))"
  }

  /// Anfang und Ende der zeitgetreuen Achse: `von` 00:00 bis `bis` 23:59;
  /// fehlt der Zeitraum, einen halben Tag um die Messpunkte herum.
  static func zeitbereich(von: String, bis: String, zeiten: [Double]) -> VerlaufBereich {
    if let start = zeitwert(von + "T00:00"), let ende = zeitwert(bis + "T23:59"), ende > start {
      return VerlaufBereich(min: start, max: ende)
    }
    guard let frueh = zeiten.min(), let spaet = zeiten.max() else {
      return VerlaufBereich(min: 0, max: 86_400)
    }
    return VerlaufBereich(min: frueh - 43_200, max: spaet + 43_200)
  }

  private static func zeitTeile(_ t: String)
    -> (jahr: Int, monat: Int, tag: Int, stunde: Int?, minute: Int?)?
  {
    let stuecke = t.split(separator: "T", maxSplits: 1)
    guard let datum = stuecke.first else { return nil }
    let d = datum.split(separator: "-")
    guard d.count == 3, d[0].count == 4,
      let jahr = Int(d[0]), let monat = Int(d[1]), let tag = Int(d[2]),
      (1...12).contains(monat), (1...31).contains(tag)
    else { return nil }
    guard stuecke.count == 2 else { return (jahr, monat, tag, nil, nil) }
    let z = stuecke[1].split(separator: ":")
    guard z.count >= 2, let stunde = Int(z[0]), let minute = Int(z[1]),
      (0...23).contains(stunde), (0...59).contains(minute)
    else { return nil }
    return (jahr, monat, tag, stunde, minute)
  }

  /// Tage seit dem 1.1.1970 im gregorianischen Kalender (reine Arithmetik).
  private static func tageSeitEpoche(jahr: Int, monat: Int, tag: Int) -> Int {
    let j = monat <= 2 ? jahr - 1 : jahr
    let aera = (j >= 0 ? j : j - 399) / 400
    let jahrInAera = j - aera * 400
    let tagImJahr = (153 * (monat + (monat > 2 ? -3 : 9)) + 2) / 5 + tag - 1
    let tagInAera = jahrInAera * 365 + jahrInAera / 4 - jahrInAera / 100 + tagImJahr
    return aera * 146_097 + tagInAera - 719_468
  }

  private static func datumAusTagen(_ tage: Int) -> (jahr: Int, monat: Int, tag: Int) {
    let z = tage + 719_468
    let aera = (z >= 0 ? z : z - 146_096) / 146_097
    let tagInAera = z - aera * 146_097
    let jahrInAera =
      (tagInAera - tagInAera / 1_460 + tagInAera / 36_524 - tagInAera / 146_096) / 365
    let tagImJahr = tagInAera - (365 * jahrInAera + jahrInAera / 4 - jahrInAera / 100)
    let mp = (5 * tagImJahr + 2) / 153
    let tag = tagImJahr - (153 * mp + 2) / 5 + 1
    let monat = mp < 10 ? mp + 3 : mp - 9
    let jahr = jahrInAera + aera * 400 + (monat <= 2 ? 1 : 0)
    return (jahr, monat, tag)
  }

  private static func zwei(_ zahl: Int) -> String { zahl < 10 ? "0\(zahl)" : String(zahl) }

  /// „06.12.2026, 21:44“ für den Hinweis „Stand: …“ (Ortszeit des Geräts).
  static func standText(_ stand: Date, zeitzone: TimeZone = .current) -> String {
    var kalender = Calendar(identifier: .gregorian)
    kalender.timeZone = zeitzone
    let teile = kalender.dateComponents([.day, .month, .year, .hour, .minute], from: stand)
    return "\(zwei(teile.day ?? 0)).\(zwei(teile.month ?? 0)).\(teile.year ?? 0), "
      + "\(zwei(teile.hour ?? 0)):\(zwei(teile.minute ?? 0))"
  }

  // MARK: Texte

  /// Beschriftung eines Zeitraums im Schalter: kurz („30 T“) und
  /// ausgeschrieben für die Sprachausgabe („30 Tage“).
  static func zeitraumName(_ schluessel: String) -> (kurz: String, lang: String) {
    switch schluessel {
    case "7t": return ("7 T", "7 Tage")
    case "30t": return ("30 T", "30 Tage")
    case "6m": return ("6 M", "6 Monate")
    case "1j": return ("1 J", "1 Jahr")
    case "alles": return ("Alles", "Gesamter Zeitraum")
    default: return (schluessel, schluessel)
    }
  }

  /// Name der Hilfslinie für die Legende; der Wert kommt dazu, wenn er nicht
  /// schon im Namen steht („Tagesziel 2.000 ml“, aber „38 °C“).
  static func linienName(_ linie: VerlaufLinie, einheit: String) -> String {
    linie.name.contains(zahl(linie.wert)) ? linie.name : linie.name + " " + zahl(linie.wert, einheit: einheit)
  }

  /// Kopf einer Wertespalte: Name, dahinter die Einheit in Klammern.
  private static func spaltenName(_ name: String, einheit: String) -> String {
    einheit.isEmpty ? name : "\(name) (\(einheit))"
  }

  /// Die Werte als Tabelle, neueste Zeile zuerst (wie im Web).
  static func tabelle(_ diagramm: VerlaufDiagramm, achse: [VerlaufBuendel]) -> VerlaufTabelle {
    if diagramm.art == "kreis" {
      let summe = ringSumme(diagramm.segmente)
      return VerlaufTabelle(
        spalten: ["", spaltenName("Wert", einheit: diagramm.einheit), "Anteil"],
        zeilen: diagramm.segmente.map {
          [$0.name, zahl($0.wert), zahl(Double(prozent($0.wert, von: summe)), einheit: "%")]
        })
    }
    let namen = diagramm.reihen.map { spaltenName($0.name, einheit: diagramm.einheit) }
    if diagramm.zeitachse {
      var nachZeit: [String: [Int: Double]] = [:]
      for (nummer, reihe) in diagramm.reihen.enumerated() {
        for punkt in reihe.punkte { nachZeit[punkt.t, default: [:]][nummer] = punkt.w }
      }
      return VerlaufTabelle(
        spalten: ["Datum"] + namen,
        zeilen: nachZeit.keys.sorted(by: >).map { t in
          [datumText(t)] + diagramm.reihen.indices.map { zahl(nachZeit[t]?[$0]) }
        })
    }
    return VerlaufTabelle(
      spalten: ["Zeitraum"] + namen,
      zeilen: achse.indices.reversed().map { index in
        [achse[index].lang] + diagramm.reihen.map { zahl(wertAn($0, index)) }
      })
  }
}

// MARK: - 4. Speicher

/// Hält die zuletzt geladene Rohantwort je Schlüssel (z. B. „wickel/30t“) mit
/// Zeitpunkt, damit die Ansicht ohne Verbindung den letzten Stand zeigen kann.
/// Liegt im Caches-Ordner: Das System darf die Dateien jederzeit entfernen.
struct VerlaufSpeicher: Sendable {

  private let ordner: URL

  init(ordner: URL? = nil) {
    self.ordner =
      ordner
      ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Verlauf", isDirectory: true)
  }

  private struct Ablage: Codable {
    let stand: Date
    let daten: Data
  }

  func speichern(schluessel: String, daten: Data, stand: Date = Date()) {
    try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
    guard let roh = try? JSONEncoder().encode(Ablage(stand: stand, daten: daten)) else { return }
    try? roh.write(to: datei(schluessel), options: .atomic)
  }

  /// Rohdaten und Zeitpunkt des Abrufs; `nil`, wenn nichts abgelegt ist.
  func laden(schluessel: String) -> (Data, Date)? {
    guard let roh = try? Data(contentsOf: datei(schluessel)),
      let ablage = try? JSONDecoder().decode(Ablage.self, from: roh)
    else { return nil }
    return (ablage.daten, ablage.stand)
  }

  /// Entfernt alle abgelegten Antworten.
  func leeren() {
    try? FileManager.default.removeItem(at: ordner)
  }

  private func datei(_ schluessel: String) -> URL {
    ordner.appendingPathComponent(VerlaufSpeicher.dateiname(schluessel))
  }

  /// Dateiname zum Schlüssel: lesbarer Anfang plus Prüfsumme, damit auch
  /// lange oder ähnliche Schlüssel (Server-Adresse im Schlüssel) getrennt bleiben.
  static func dateiname(_ schluessel: String) -> String {
    let lesbar = schluessel.map { zeichen -> Character in
      zeichen.isASCII && (zeichen.isLetter || zeichen.isNumber) ? zeichen : "_"
    }
    var summe: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in schluessel.utf8 {
      summe ^= UInt64(byte)
      summe = summe &* 0x0000_0100_0000_01b3
    }
    return String(lesbar.prefix(80)) + "-" + String(summe, radix: 16) + ".json"
  }
}

// MARK: - 5. Zustand und Lader

/// Was die Ansicht gerade zeigt.
enum VerlaufZustand: Equatable, Sendable {
  case laedt
  /// Ein Satz statt leerer Diagramme, mit „Erneut versuchen“.
  case fehler(String)
  /// `stand` gesetzt: zuletzt geladene Antwort, weil die Verbindung fehlt.
  /// `beispiel`: fest mitgelieferte Beispieldaten (Betrieb ohne Server).
  case daten(VerlaufAntwort, stand: Date?, beispiel: Bool)
}

/// Holt eine Antwort und fällt bei fehlender Verbindung auf den Speicher zurück.
enum VerlaufLader {

  static let ohneVerbindung =
    "Keine Verbindung. Der Verlauf erscheint, sobald er einmal geladen wurde."
  static let unlesbar = "Der Verlauf konnte nicht gelesen werden. Bitte später noch einmal versuchen."

  /// - Parameters:
  ///   - schluessel: Ablage je Zugang und Zeitraum, z. B. „wickel/30t“.
  ///   - istNetzfehler: Entscheidet, ob ein Fehler „keine Verbindung“ heißt.
  ///     Nur dann wird die gespeicherte Antwort gezeigt; eine Absage des
  ///     Servers (400, 401 …) bleibt ein Fehler.
  ///   - abruf: Liefert die Rohantwort des Servers.
  static func lade(
    schluessel: String,
    speicher: VerlaufSpeicher,
    istNetzfehler: (Error) -> Bool,
    abruf: () async throws -> Data
  ) async -> VerlaufZustand {
    let daten: Data
    do {
      daten = try await abruf()
    } catch {
      guard istNetzfehler(error) else { return .fehler(error.localizedDescription) }
      if let (alt, stand) = speicher.laden(schluessel: schluessel),
        let antwort = try? VerlaufLeser.lesen(alt)
      {
        return .daten(antwort, stand: stand, beispiel: false)
      }
      return .fehler(ohneVerbindung)
    }
    guard let antwort = try? VerlaufLeser.lesen(daten) else { return .fehler(unlesbar) }
    speicher.speichern(schluessel: schluessel, daten: daten)
    return .daten(antwort, stand: nil, beispiel: false)
  }
}
