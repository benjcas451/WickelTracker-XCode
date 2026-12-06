import Foundation
import XCTest

@testable import wickel

/// Tests für den Baustein der Ansicht „Verlauf“ (MhVerlauf.swift): Einlesen
/// des Vertrags, Maße für die Zeichnung, Zwischenspeicher und Lader.
///
/// Die Antworten unter `Beispiele/` sind erfunden (DesignGuide,
/// `native/beispiele`); es geht nichts an einen Server.
final class MhVerlaufTests: XCTestCase {

  // MARK: - Hilfen

  private func daten(_ name: String) throws -> Data {
    let url = try XCTUnwrap(
      Bundle(for: MhVerlaufTests.self).url(forResource: name, withExtension: "json"),
      "Beispiel \(name).json fehlt im Test-Bundle")
    return try Data(contentsOf: url)
  }

  private func beispiel(_ name: String) throws -> VerlaufAntwort {
    try VerlaufLeser.lesen(try daten(name))
  }

  private func lies(_ json: String) throws -> VerlaufAntwort {
    try VerlaufLeser.lesen(Data(json.utf8))
  }

  /// Sekunden seit dem 1.1.1970 für einen Tag (gezählt ab dort) mit Uhrzeit.
  private func sekunden(tag: Double, stunde: Double = 0, minute: Double = 0) -> Double {
    let ausTagen: Double = tag * 86_400
    let ausStunden: Double = stunde * 3_600
    let ausMinuten: Double = minute * 60
    return ausTagen + ausStunden + ausMinuten
  }

  private func neuerSpeicher() -> VerlaufSpeicher {
    VerlaufSpeicher(
      ordner: FileManager.default.temporaryDirectory
        .appendingPathComponent("verlauf-test-\(UUID().uuidString)", isDirectory: true))
  }

  // MARK: - Leser: die drei Arten

  func testBalkenGestapelt() throws {
    let antwort = try beispiel("wickel-7t")
    XCTAssertEqual(antwort.version, 1)
    XCTAssertTrue(antwort.unterstuetzt)
    XCTAssertEqual(antwort.app, "wickel")
    XCTAssertEqual(antwort.zeitraum, "7t")
    XCTAssertEqual(antwort.von, "2026-11-30")
    XCTAssertEqual(antwort.bis, "2026-12-06")
    XCTAssertEqual(antwort.buendel, "tag")
    XCTAssertEqual(antwort.achse.map(\.label), ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"])
    XCTAssertEqual(antwort.achse[0].lang, "Montag, 30.11.2026")

    XCTAssertEqual(antwort.zusammenfassung.count, 3)
    XCTAssertEqual(antwort.zusammenfassung[0].name, "Ø Wechsel pro Tag")
    XCTAssertEqual(antwort.zusammenfassung[0].wert, .zahl(6.3))
    XCTAssertEqual(antwort.zusammenfassung[0].wert.anzeige, "6,3")
    XCTAssertEqual(antwort.zusammenfassung[1].einheit, "Std.")

    XCTAssertEqual(antwort.diagramme.map(\.id), ["wechsel", "abstand", "anteile"])
    let balken = antwort.diagramme[0]
    XCTAssertEqual(balken.art, "balken")
    XCTAssertEqual(balken.titel, "Wechsel pro Tag")
    XCTAssertTrue(balken.gestapelt)
    XCTAssertFalse(balken.zeitachse)
    XCTAssertNil(balken.linie)
    XCTAssertEqual(balken.reihen.map(\.name), ["Urin", "Urin + Stuhl", "Nur Stuhl"])
    XCTAssertEqual(balken.reihen.map(\.farbe), ["data-2", "data-1", "data-3"])
    XCTAssertEqual(balken.reihen[0].werte, [3, 7, 4, 5, 2, 4, 5])
    XCTAssertNil(balken.reihen[0].hervorheben)
    XCTAssertFalse(VerlaufMass.istLeer(balken))
  }

  func testKurveGebuendelt() throws {
    let kurve = try beispiel("wickel-7t").diagramme[1]
    XCTAssertEqual(kurve.art, "kurve")
    XCTAssertEqual(kurve.einheit, "Std.")
    XCTAssertFalse(kurve.zeitachse)
    XCTAssertEqual(kurve.reihen.count, 1)
    XCTAssertEqual(kurve.reihen[0].werte, [3, 1, 3, 2, 3, 2, 2])
    let punkte = VerlaufMass.kurvenpunkte(kurve, anzahl: 7)
    XCTAssertEqual(punkte.count, 7)
    XCTAssertEqual(Set(punkte.map(\.abschnitt)).count, 1, "ohne Lücke eine durchgehende Linie")
  }

  func testKreis() throws {
    let kreis = try beispiel("wickel-7t").diagramme[2]
    XCTAssertEqual(kreis.art, "kreis")
    XCTAssertEqual(kreis.segmente.map(\.name), ["Urin", "Urin + Stuhl", "Nur Stuhl"])
    XCTAssertEqual(kreis.segmente.map(\.wert), [30, 10, 4])
    XCTAssertEqual(VerlaufMass.ringSumme(kreis.segmente), 44)
    XCTAssertEqual(kreis.segmente.map { VerlaufMass.prozent($0.wert, von: 44) }, [68, 23, 9])
    XCTAssertFalse(VerlaufMass.istLeer(kreis))
  }

  // MARK: - Leser: null, teilweise, zeitgetreue Kurve

  func testNullIstLueckeUndKeinNullwert() throws {
    let antwort = try beispiel("wickel-6m")
    XCTAssertEqual(antwort.buendel, "woche")
    XCTAssertEqual(antwort.achse.count, 26)
    let urin = antwort.diagramme[0].reihen[0]
    XCTAssertEqual(urin.werte.count, 26)
    XCTAssertNil(urin.werte[0])
    XCTAssertNil(urin.werte[1])
    XCTAssertEqual(urin.werte[2], 4.8)
    XCTAssertNil(VerlaufMass.wertAn(urin, 0))
    XCTAssertNil(VerlaufMass.wertAn(urin, 99), "außerhalb der Liste ist eine Lücke")

    // Kein Balken und kein Kurvenpunkt für die beiden Wochen vor dem ersten Eintrag.
    let balken = VerlaufMass.balken(antwort.diagramme[0], achse: antwort.achse)
    XCTAssertFalse(balken.contains { $0.index < 2 })
    let punkte = VerlaufMass.kurvenpunkte(antwort.diagramme[1], anzahl: 26)
    XCTAssertEqual(punkte.count, 24)
    XCTAssertEqual(punkte.first?.index, 2)

    // In Hinweis und Tabelle steht für die Lücke ein Strich, keine 0.
    let tabelle = VerlaufMass.tabelle(antwort.diagramme[0], achse: antwort.achse)
    XCTAssertEqual(tabelle.zeilen.first, ["KW 49 · 30.11.–06.12.2026", "4,3", "1,4", "0,6"])
    XCTAssertEqual(tabelle.zeilen.last, ["KW 24 · 08.06.–14.06.2026", "–", "–", "–"])
    XCTAssertNil(VerlaufMass.summe(antwort.diagramme[0], index: 0))
  }

  func testTeilweiseNimmtDasLaufendeBuendelZurueck() throws {
    let antwort = try beispiel("wickel-6m")
    XCTAssertEqual(antwort.achse.map(\.teilweise).filter { $0 }.count, 1)
    XCTAssertTrue(try XCTUnwrap(antwort.achse.last).teilweise)
    let balken = VerlaufMass.balken(antwort.diagramme[0], achse: antwort.achse)
    for teil in balken {
      XCTAssertEqual(teil.teilweise, teil.index == 25)
      XCTAssertEqual(teil.deckkraft, teil.index == 25 ? 0.7 : 1)
    }
  }

  func testZeitgetreueKurve() throws {
    let antwort = try beispiel("hellobaby-entwicklung-1j")
    XCTAssertEqual(antwort.buendel, "kein")
    XCTAssertTrue(antwort.achse.isEmpty)
    XCTAssertEqual(antwort.diagramme.count, 3)
    XCTAssertEqual(antwort.zusammenfassung[0].wert.anzeige, "7,71")

    let gewicht = antwort.diagramme[0]
    XCTAssertEqual(gewicht.art, "kurve")
    XCTAssertTrue(gewicht.zeitachse)
    XCTAssertEqual(gewicht.einheit, "kg")
    XCTAssertTrue(gewicht.reihen[0].werte.isEmpty)
    XCTAssertEqual(gewicht.reihen[0].punkte.count, 9)
    XCTAssertEqual(gewicht.reihen[0].punkte[0], VerlaufPunkt(t: "2026-06-29", w: 3.79))
    XCTAssertFalse(VerlaufMass.istLeer(gewicht))

    // Wertebereich umschließt die Messwerte, statt bei 0 zu beginnen.
    let bereich = VerlaufMass.bereich(gewicht.reihen[0].punkte.map(\.w))
    XCTAssertEqual(bereich, VerlaufBereich(min: 3, max: 8))
    XCTAssertEqual(bereich.schritte, [3, 4.25, 5.5, 6.75, 8])

    // x-Achse: der ganze Zeitraum, nicht nur die Spanne der Messpunkte.
    let zeiten = gewicht.reihen[0].punkte.compactMap { VerlaufMass.zeitwert($0.t) }
    XCTAssertEqual(zeiten.count, 9)
    XCTAssertEqual(zeiten, zeiten.sorted())
    let zeit = VerlaufMass.zeitbereich(von: antwort.von, bis: antwort.bis, zeiten: zeiten)
    XCTAssertEqual(zeit.min, sekunden(tag: 20_454))
    XCTAssertEqual(zeit.max, sekunden(tag: 20_793, stunde: 23, minute: 59))
    XCTAssertTrue(zeiten.allSatisfy { $0 > zeit.min && $0 < zeit.max })

    let tabelle = VerlaufMass.tabelle(gewicht, achse: antwort.achse)
    XCTAssertEqual(tabelle.spalten, ["Datum", "Gewicht (kg)"])
    XCTAssertEqual(tabelle.zeilen.count, 9)
    XCTAssertEqual(tabelle.zeilen.first, ["18.11.2026", "7,71"])
    XCTAssertEqual(tabelle.zeilen.last, ["29.06.2026", "3,79"])
  }

  // MARK: - Leser: leer, unbekannt, andere Version

  func testLeereSegmenteUndLeereReihen() throws {
    let antwort = try beispiel("test-leer")
    XCTAssertTrue(antwort.unterstuetzt)
    XCTAssertEqual(antwort.diagramme.count, 3)
    XCTAssertTrue(antwort.diagramme[2].segmente.isEmpty)
    for diagramm in antwort.diagramme {
      XCTAssertTrue(VerlaufMass.istLeer(diagramm), "\(diagramm.id) hat nichts zu zeigen")
    }
    XCTAssertTrue(VerlaufMass.balken(antwort.diagramme[0], achse: antwort.achse).isEmpty)
    XCTAssertTrue(VerlaufMass.kurvenpunkte(antwort.diagramme[1], anzahl: 7).isEmpty)
    XCTAssertTrue(VerlaufMass.ringBoegen(antwort.diagramme[2].segmente.map(\.wert)).isEmpty)
  }

  func testNurNullenSindAuchLeer() throws {
    let antwort = try lies(
      #"{"version":1,"diagramme":[{"art":"balken","reihen":[{"werte":[0,0,null]}]},{"art":"kurve","reihen":[{"werte":[0,1]}]}]}"#
    )
    XCTAssertTrue(VerlaufMass.istLeer(antwort.diagramme[0]))
    XCTAssertFalse(VerlaufMass.istLeer(antwort.diagramme[1]))
  }

  func testUnbekannteArtWirdUebersprungen() throws {
    let antwort = try beispiel("test-unbekannte-art")
    XCTAssertEqual(antwort.diagramme.map(\.art), ["balken", "heatmap", "kurve", "kreis"])
    XCTAssertFalse(antwort.diagramme[1].bekannt)
    // Reihenfolge des Servers bleibt, die unbekannte Art fehlt.
    XCTAssertEqual(antwort.sichtbareDiagramme.map(\.id), ["wechsel", "abstand", "anteile"])
  }

  func testVersion2ZeichnetNichts() throws {
    let antwort = try beispiel("test-version-2")
    XCTAssertEqual(antwort.version, 2)
    XCTAssertFalse(antwort.unterstuetzt)
    XCTAssertTrue(antwort.diagramme.isEmpty)
    XCTAssertTrue(antwort.sichtbareDiagramme.isEmpty)
    XCTAssertTrue(antwort.zusammenfassung.isEmpty)
    XCTAssertTrue(antwort.achse.isEmpty)
  }

  func testKeinVertragWirft() {
    XCTAssertThrowsError(try lies("<html><body>Anmelden</body></html>"))
    XCTAssertThrowsError(try lies("[]"))
    XCTAssertThrowsError(try lies(#"{"error":"Unbekannter Zeitraum"}"#))
    XCTAssertThrowsError(try lies(""))
  }

  // MARK: - Leser: Toleranz

  func testHervorhebenHilfslinieUndTextKennzahl() throws {
    let antwort = try beispiel("trinken-30t")
    XCTAssertEqual(antwort.zusammenfassung[2].wert, .text("18 von 30"))
    XCTAssertEqual(antwort.zusammenfassung[2].wert.anzeige, "18 von 30")
    XCTAssertEqual(antwort.zusammenfassung[2].einheit, "Tagen")
    XCTAssertEqual(antwort.zusammenfassung[1].wert.anzeige, "2.080")

    let menge = antwort.diagramme[0]
    XCTAssertFalse(menge.gestapelt)
    XCTAssertEqual(menge.linie?.wert, 2000)
    XCTAssertEqual(menge.linie?.name, "Tagesziel")
    XCTAssertEqual(VerlaufMass.linienName(try XCTUnwrap(menge.linie), einheit: "ml"), "Tagesziel 2.000 ml")
    let reihe = menge.reihen[0]
    XCTAssertEqual(reihe.hervorhebenName, "Ziel erreicht")
    XCTAssertEqual(reihe.hervorheben?.count, 30)
    XCTAssertEqual(reihe.hervorheben?.prefix(4).map { $0 }, [false, true, true, false])

    // Kräftig, wenn hervorgehoben; sonst zurückgenommen; laufender Tag 0,7.
    let balken = VerlaufMass.balken(menge, achse: antwort.achse)
    XCTAssertEqual(balken.count, 30)
    XCTAssertEqual(balken[0].deckkraft, 0.45)
    XCTAssertEqual(balken[1].deckkraft, 1)
    XCTAssertEqual(balken[29].deckkraft, 0.7)
    XCTAssertTrue(balken.allSatisfy { $0.von == 0 }, "Balken beginnen bei 0")

    // Die Hilfslinie zählt für die Achse mit; hier bestimmt der höchste Tag.
    XCTAssertEqual(VerlaufMass.hoechstwert(menge, anzahl: 30), 3200)
    XCTAssertEqual(VerlaufMass.skala(3200).max, 3200)

    // Zwei Reihen einer Kurve: Vergleich zweier Personen.
    let vergleich = antwort.diagramme[1]
    XCTAssertEqual(vergleich.reihen.map(\.name), ["Anna", "Ben"])
    XCTAssertEqual(Set(VerlaufMass.kurvenpunkte(vergleich, anzahl: 30).map(\.abschnitt)).count, 2)
  }

  func testSechsSegmenteMitAllenDatenrollen() throws {
    let anteile = try beispiel("stillzeit-30t").diagramme[3]
    XCTAssertEqual(
      anteile.segmente.map(\.farbe), ["data-1", "data-4", "data-6", "data-2", "data-3", "data-5"])
    let boegen = VerlaufMass.ringBoegen(anteile.segmente.map(\.wert))
    XCTAssertEqual(boegen.count, 6)
    XCTAssertEqual(boegen[0].start, 0)
    XCTAssertEqual(try XCTUnwrap(boegen.last).ende, 1, accuracy: 1e-9)
  }

  func testLangeNamenLegendeUnterDemRing() throws {
    let antwort = try beispiel("medikamente-30t")
    let gaben = antwort.diagramme[0]
    XCTAssertTrue(gaben.gestapelt)
    XCTAssertEqual(gaben.reihen.count, 6)
    XCTAssertTrue(gaben.reihen.map(\.name).contains("Fenchel-Kümmel-Zäpfchen"))
    let anteile = antwort.diagramme[1]
    XCTAssertEqual(anteile.segmente.count, 6)
    XCTAssertTrue(VerlaufMass.ringLegendeDarunter(anteile.segmente), "Name mit mehr als 14 Zeichen")
    // Kurze Namen bleiben neben dem Ring („Urin + Stuhl“ hat 12 Zeichen).
    XCTAssertFalse(VerlaufMass.ringLegendeDarunter(try beispiel("wickel-7t").diagramme[2].segmente))
    XCTAssertFalse(VerlaufMass.ringLegendeDarunter([]))
  }

  func testFehlendeFelderLangeNamenUndUnlesbareElemente() throws {
    let lang = String(repeating: "Donaudampfschifffahrtsgesellschaftskapitän ", count: 6)
    let antwort = try lies(
      """
      {"version": 1, "neu": {"egal": [1, 2]},
       "zusammenfassung": [
         {"name": "\(lang)", "wert": "18 von 30"},
         {"name": "Zahl", "wert": 3, "einheit": "Std."},
         {"name": "Nichts", "wert": null},
         {"name": "Vierte", "wert": 4}],
       "diagramme": [
         {"id": "a", "art": "balken", "titel": "\(lang)",
          "reihen": [{"name": "\(lang)", "werte": [1, null, "x", 2.5], "mehr": true}]},
         {"art": "kreis", "segmente": [{"name": "A", "wert": 1}, {"name": "ohne Wert"}]},
         "kein Objekt",
         {"id": "k", "art": "kurve", "achse": "zeit",
          "reihen": [{"punkte": [{"t": "2026-01-01", "w": 1}, {"t": "2026-01-02"}]}],
          "linie": {"wert": 38, "name": "38 °C"}}]}
      """)
    XCTAssertEqual(antwort.app, "")
    XCTAssertTrue(antwort.achse.isEmpty)
    XCTAssertEqual(antwort.zusammenfassung.map(\.wert), [.text("18 von 30"), .zahl(3), .leer, .zahl(4)])
    XCTAssertEqual(antwort.zusammenfassung.map(\.wert.anzeige), ["18 von 30", "3", "–", "4"])
    XCTAssertEqual(antwort.zusammenfassung[0].name, lang)

    XCTAssertEqual(antwort.diagramme.count, 3, "das unlesbare Element fehlt, der Rest bleibt")
    let balken = antwort.diagramme[0]
    XCTAssertEqual(balken.titel, lang)
    XCTAssertEqual(balken.einheit, "")
    XCTAssertFalse(balken.gestapelt)
    XCTAssertEqual(balken.reihen[0].name, lang)
    XCTAssertEqual(balken.reihen[0].farbe, "")
    XCTAssertEqual(balken.reihen[0].werte, [1, nil, nil, 2.5], "Stellen bleiben erhalten")
    XCTAssertEqual(antwort.diagramme[1].segmente.map(\.name), ["A"])
    let kurve = antwort.diagramme[2]
    XCTAssertTrue(kurve.zeitachse)
    XCTAssertEqual(kurve.reihen[0].punkte.count, 1)
    XCTAssertEqual(VerlaufMass.linienName(try XCTUnwrap(kurve.linie), einheit: "°C"), "38 °C")

    // Lange Namen kommen unverändert in der Tabelle an.
    let achse = try lies(
      #"{"version":1,"achse":[{"label":"Mo"},{"label":"Di","lang":"Dienstag"},{"label":"Mi"},{"label":"Do"}]}"#
    ).achse
    XCTAssertEqual(achse.map(\.lang), ["Mo", "Dienstag", "Mi", "Do"], "ohne lang gilt das Label")
    let tabelle = VerlaufMass.tabelle(balken, achse: achse)
    XCTAssertEqual(tabelle.spalten, ["Zeitraum", lang])
    XCTAssertEqual(tabelle.zeilen.map { $0[1] }, ["2,5", "–", "–", "1"])
  }

  func testRundreiseDurchCodable() throws {
    for name in ["wickel-7t", "wickel-6m", "trinken-30t", "hellobaby-entwicklung-1j", "test-leer"] {
      let antwort = try beispiel(name)
      let wieder = try VerlaufLeser.lesen(try JSONEncoder().encode(antwort))
      XCTAssertEqual(wieder, antwort, name)
    }
  }

  // MARK: - Maße

  func testSkalaMitVierSchritten() {
    XCTAssertEqual(VerlaufMass.skala(0), VerlaufSkala(max: 1, schritte: [0, 0.25, 0.5, 0.75, 1]))
    XCTAssertEqual(VerlaufMass.skala(-3).max, 1)
    XCTAssertEqual(VerlaufMass.skala(.nan).max, 1)
    XCTAssertEqual(VerlaufMass.skala(6).schritte, [0, 1.5, 3, 4.5, 6])
    XCTAssertEqual(VerlaufMass.skala(7).schritte, [0, 2, 4, 6, 8])
    XCTAssertEqual(VerlaufMass.skala(10).schritte, [0, 2.5, 5, 7.5, 10])
    XCTAssertEqual(VerlaufMass.skala(20).schritte, [0, 5, 10, 15, 20])
    XCTAssertEqual(VerlaufMass.skala(160).schritte, [0, 40, 80, 120, 160])
    XCTAssertEqual(VerlaufMass.skala(2500).schritte, [0, 800, 1600, 2400, 3200])
    XCTAssertEqual(VerlaufMass.skala(0.3).schritte, [0, 0.08, 0.16, 0.24, 0.32])
    for wert in [0.07, 1, 3, 9.9, 44, 129, 999, 1000, 38_700] {
      let skala = VerlaufMass.skala(wert)
      XCTAssertGreaterThanOrEqual(skala.max, wert - 1e-9)
      XCTAssertEqual(skala.schritte.count, 5)
      XCTAssertEqual(skala.schritte[0], 0)
    }
  }

  func testBereichFuerMesskurven() {
    XCTAssertEqual(VerlaufMass.bereich([3.79, 7.71]), VerlaufBereich(min: 3, max: 8))
    XCTAssertEqual(VerlaufMass.bereich([36.4, nil, 39.6, 38]), VerlaufBereich(min: 36, max: 40))
    XCTAssertEqual(VerlaufMass.bereich([5, 5]), VerlaufBereich(min: 5, max: 6))
    XCTAssertEqual(VerlaufMass.bereich([]), VerlaufBereich(min: 0, max: 1))
    XCTAssertEqual(VerlaufMass.bereich([nil, .nan]), VerlaufBereich(min: 0, max: 1))
  }

  func testZahlDeutsch() {
    XCTAssertEqual(VerlaufMass.zahl(nil), "–")
    XCTAssertEqual(VerlaufMass.zahl(.nan), "–")
    XCTAssertEqual(VerlaufMass.zahl(0), "0")
    XCTAssertEqual(VerlaufMass.zahl(10), "10")
    XCTAssertEqual(VerlaufMass.zahl(6.3), "6,3")
    XCTAssertEqual(VerlaufMass.zahl(7.71), "7,71")
    XCTAssertEqual(VerlaufMass.zahl(0.05), "0,05")
    XCTAssertEqual(VerlaufMass.zahl(3.456), "3,46", "höchstens zwei Nachkommastellen")
    XCTAssertEqual(VerlaufMass.zahl(999.999), "1.000")
    XCTAssertEqual(VerlaufMass.zahl(1075), "1.075")
    XCTAssertEqual(VerlaufMass.zahl(38_700), "38.700")
    XCTAssertEqual(VerlaufMass.zahl(1_234_567.891), "1.234.567,89")
    XCTAssertEqual(VerlaufMass.zahl(-2.5), "−2,5")
    XCTAssertEqual(VerlaufMass.zahl(-0.001), "0")
    XCTAssertEqual(VerlaufMass.zahl(2000, einheit: "ml"), "2.000 ml")
    XCTAssertEqual(VerlaufMass.zahl(68, einheit: "%"), "68 %")
    XCTAssertEqual(VerlaufMass.zahl(nil, einheit: "ml"), "–")
  }

  func testLabelsWerdenAusgeduennt() {
    XCTAssertEqual(VerlaufMass.labelSchritt(anzahl: 7, breite: 300), 1)
    XCTAssertEqual(VerlaufMass.labelSchritt(anzahl: 30, breite: 300), 3)
    XCTAssertEqual(VerlaufMass.labelSchritt(anzahl: 26, breite: 300, platzJeLabel: 45), 4)
    XCTAssertEqual(VerlaufMass.labelSchritt(anzahl: 0, breite: 300), 1)
    XCTAssertEqual(VerlaufMass.labelSchritt(anzahl: 5, breite: 0), 1)
    XCTAssertEqual(VerlaufMass.labelStellen(anzahl: 7, schritt: 1), [0, 1, 2, 3, 4, 5, 6])
    // Das neueste Bündel behält seine Beschriftung.
    XCTAssertEqual(VerlaufMass.labelStellen(anzahl: 30, schritt: 3), [2, 5, 8, 11, 14, 17, 20, 23, 26, 29])
    XCTAssertEqual(VerlaufMass.labelStellen(anzahl: 0, schritt: 3), [])
  }

  func testBalkenGestapeltOhneLueckeAbNull() throws {
    let antwort = try beispiel("wickel-7t")
    let balken = VerlaufMass.balken(antwort.diagramme[0], achse: antwort.achse)
    XCTAssertEqual(balken.count, 17, "Werte 0 ergeben keinen Balken")
    let dienstag = balken.filter { $0.index == 1 }
    XCTAssertEqual(dienstag.map(\.reihe), [0, 1, 2])
    XCTAssertEqual(dienstag.map(\.von), [0, 7, 9])
    XCTAssertEqual(dienstag.map(\.bis), [7, 9, 10])
    XCTAssertTrue(balken.allSatisfy { $0.spalte == 0 && $0.spalten == 1 })
    XCTAssertEqual(VerlaufMass.hoechstwert(antwort.diagramme[0], anzahl: 7), 10)
    XCTAssertEqual(VerlaufMass.summe(antwort.diagramme[0], index: 1), 10)
    XCTAssertEqual(VerlaufMass.skala(10).max, 10)
  }

  func testBalkenNebeneinander() throws {
    let antwort = try lies(
      #"{"version":1,"achse":[{"label":"Mo"},{"label":"Di"}],"diagramme":[{"art":"balken","gestapelt":false,"reihen":[{"werte":[2,3]},{"werte":[5,null]}]}]}"#
    )
    let balken = VerlaufMass.balken(antwort.diagramme[0], achse: antwort.achse)
    XCTAssertEqual(balken.count, 3)
    XCTAssertTrue(balken.allSatisfy { $0.von == 0 && $0.spalten == 2 })
    XCTAssertEqual(balken.map(\.spalte), [0, 1, 0])
    XCTAssertEqual(balken.map(\.bis), [2, 5, 3])
    XCTAssertEqual(
      VerlaufMass.hoechstwert(antwort.diagramme[0], anzahl: 2), 5, "nicht gestapelt: höchster Einzelwert")
  }

  func testNullUnterbrichtDieKurve() throws {
    let antwort = try lies(
      #"{"version":1,"diagramme":[{"art":"kurve","reihen":[{"werte":[1,null,2,3,null,null,4]},{"werte":[null,5,6,null,null,null,null]}]}]}"#
    )
    let punkte = VerlaufMass.kurvenpunkte(antwort.diagramme[0], anzahl: 7)
    XCTAssertEqual(punkte.map(\.index), [0, 2, 3, 6, 1, 2])
    XCTAssertEqual(punkte.map(\.wert), [1, 2, 3, 4, 5, 6])
    XCTAssertEqual(punkte.map(\.abschnitt), [1, 2, 2, 3, 4, 4], "jede Lücke beginnt eine neue Linie")
    XCTAssertEqual(punkte.map(\.reihe), [0, 0, 0, 0, 1, 1])
  }

  func testRingBoegenUndProzent() {
    let boegen = VerlaufMass.ringBoegen([30, 10, 4])
    XCTAssertEqual(boegen.count, 3)
    XCTAssertEqual(boegen[0].start, 0)
    XCTAssertEqual(boegen[0].ende, 30.0 / 44, accuracy: 1e-9)
    XCTAssertEqual(boegen[1].start, boegen[0].ende)
    XCTAssertEqual(boegen[2].ende, 1, accuracy: 1e-9)
    XCTAssertEqual(VerlaufMass.ringBoegen([5]), [VerlaufBogen(start: 0, ende: 1)])
    XCTAssertTrue(VerlaufMass.ringBoegen([]).isEmpty)
    XCTAssertTrue(VerlaufMass.ringBoegen([0, 0]).isEmpty)
    XCTAssertEqual(VerlaufMass.prozent(129, von: 190), 68)
    XCTAssertEqual(VerlaufMass.prozent(1, von: 3), 33)
    XCTAssertEqual(VerlaufMass.prozent(1, von: 8), 13, "12,5 wird aufgerundet")
    XCTAssertEqual(VerlaufMass.prozent(5, von: 0), 0)
  }

  func testZeitAlsWandzeitOhneUmrechnung() throws {
    XCTAssertEqual(VerlaufMass.zeitwert("1970-01-01T00:00"), 0)
    XCTAssertEqual(
      VerlaufMass.zeitwert("2026-06-24"), sekunden(tag: 20_628, stunde: 12), "Datum allein liegt auf 12 Uhr")
    XCTAssertEqual(
      VerlaufMass.zeitwert("2026-06-24T08:15"), sekunden(tag: 20_628, stunde: 8, minute: 15))
    XCTAssertEqual(
      VerlaufMass.zeitwert("2026-06-24T08:15:30"), sekunden(tag: 20_628, stunde: 8, minute: 15))
    XCTAssertEqual(VerlaufMass.zeitwert("2024-02-29"), sekunden(tag: 19_782, stunde: 12))
    // Nacht der Zeitumstellung: Die Achse kennt keine Sommerzeit.
    let vorher = try XCTUnwrap(VerlaufMass.zeitwert("2026-03-29T01:00"))
    let nachher = try XCTUnwrap(VerlaufMass.zeitwert("2026-03-29T03:00"))
    XCTAssertEqual(nachher - vorher, 7_200)
    for kaputt in ["", "gestern", "2026-13-01", "2026-06-32", "26-06-24", "2026-06-24T25:00", "2026-06-24T08"] {
      XCTAssertNil(VerlaufMass.zeitwert(kaputt), kaputt)
    }

    XCTAssertEqual(VerlaufMass.datumText("2026-06-24"), "24.06.2026")
    XCTAssertEqual(VerlaufMass.datumText("2026-06-24T08:05"), "24.06.2026, 08:05 Uhr")
    XCTAssertEqual(VerlaufMass.datumText("unsinn"), "")
    XCTAssertEqual(VerlaufMass.datumKurz(sekunden(tag: 20_454)), "01.01.26")
    XCTAssertEqual(VerlaufMass.datumKurz(sekunden(tag: 20_793, stunde: 23, minute: 59)), "06.12.26")
    XCTAssertEqual(VerlaufMass.datumKurz(sekunden(tag: 19_782, stunde: 12)), "29.02.24")

    // Ohne gültigen Zeitraum: ein halber Tag um die Messpunkte.
    let ersatz = VerlaufMass.zeitbereich(von: "", bis: "", zeiten: [100_000, 300_000])
    XCTAssertEqual(ersatz, VerlaufBereich(min: 56_800, max: 343_200))
  }

  func testTabelleNeuesteZeileZuerst() throws {
    let antwort = try beispiel("wickel-7t")
    let balken = VerlaufMass.tabelle(antwort.diagramme[0], achse: antwort.achse)
    XCTAssertEqual(balken.spalten, ["Zeitraum", "Urin", "Urin + Stuhl", "Nur Stuhl"])
    XCTAssertEqual(balken.zeilen.count, 7)
    XCTAssertEqual(balken.zeilen.first, ["Sonntag, 06.12.2026", "5", "1", "1"])
    XCTAssertEqual(balken.zeilen.last, ["Montag, 30.11.2026", "3", "2", "0"])

    let kurve = VerlaufMass.tabelle(antwort.diagramme[1], achse: antwort.achse)
    XCTAssertEqual(kurve.spalten, ["Zeitraum", "Abstand (Std.)"])
    XCTAssertEqual(kurve.zeilen.first, ["Sonntag, 06.12.2026", "2"])

    let kreis = VerlaufMass.tabelle(antwort.diagramme[2], achse: antwort.achse)
    XCTAssertEqual(kreis.spalten, ["", "Wert", "Anteil"])
    XCTAssertEqual(
      kreis.zeilen, [["Urin", "30", "68 %"], ["Urin + Stuhl", "10", "23 %"], ["Nur Stuhl", "4", "9 %"]])
  }

  func testTexte() {
    XCTAssertEqual(VerlaufMass.zeitraumName("7t").kurz, "7 T")
    XCTAssertEqual(VerlaufMass.zeitraumName("30t").lang, "30 Tage")
    XCTAssertEqual(VerlaufMass.zeitraumName("6m").kurz, "6 M")
    XCTAssertEqual(VerlaufMass.zeitraumName("1j").lang, "1 Jahr")
    XCTAssertEqual(VerlaufMass.zeitraumName("alles").kurz, "Alles")
    XCTAssertEqual(VerlaufMass.zeitraumName("neu").kurz, "neu")
    let berlin = try? XCTUnwrap(TimeZone(identifier: "Europe/Berlin"))
    let stand = Date(timeIntervalSince1970: sekunden(tag: 20_793, stunde: 20, minute: 44))
    XCTAssertEqual(VerlaufMass.standText(stand, zeitzone: berlin ?? .current), "06.12.2026, 21:44")
  }

  // MARK: - Speicher

  func testSpeicherHaeltLetzteAntwortJeSchluessel() throws {
    let speicher = neuerSpeicher()
    defer { speicher.leeren() }
    XCTAssertNil(speicher.laden(schluessel: "wickel/30t"))

    let dreissig = try daten("wickel-7t")
    let stand = Date(timeIntervalSince1970: 1_796_589_840)
    speicher.speichern(schluessel: "wickel/30t", daten: dreissig, stand: stand)
    let geladen = try XCTUnwrap(speicher.laden(schluessel: "wickel/30t"))
    XCTAssertEqual(geladen.0, dreissig, "Rohdaten unverändert")
    XCTAssertEqual(geladen.1, stand)
    XCTAssertNil(speicher.laden(schluessel: "wickel/6m"), "je Zeitraum getrennt")

    // Eine neuere Antwort ersetzt die alte.
    let neu = try daten("wickel-6m")
    speicher.speichern(schluessel: "wickel/30t", daten: neu, stand: stand.addingTimeInterval(60))
    XCTAssertEqual(speicher.laden(schluessel: "wickel/30t")?.0, neu)
    XCTAssertEqual(speicher.laden(schluessel: "wickel/30t")?.1, stand.addingTimeInterval(60))

    speicher.leeren()
    XCTAssertNil(speicher.laden(schluessel: "wickel/30t"))
  }

  func testDateinamenBleibenGetrenntUndKurz() {
    XCTAssertNotEqual(VerlaufSpeicher.dateiname("a/b"), VerlaufSpeicher.dateiname("a_b"))
    XCTAssertEqual(VerlaufSpeicher.dateiname("wickel/30t"), VerlaufSpeicher.dateiname("wickel/30t"))
    let lang = "app/" + String(repeating: "sehr-langer-zugang.example/", count: 40) + "30t"
    let name = VerlaufSpeicher.dateiname(lang)
    XCTAssertLessThan(name.utf8.count, 120)
    XCTAssertNotEqual(name, VerlaufSpeicher.dateiname(lang + "x"))
    XCTAssertFalse(name.contains("/"))
  }

  // MARK: - Lader (mit und ohne Verbindung)

  private struct Serverfehler: LocalizedError {
    var errorDescription: String? { "Fehler 401: Ungültiger Schlüssel" }
  }

  func testLaderMitVerbindungSpeichertDieRohantwort() async throws {
    let speicher = neuerSpeicher()
    defer { speicher.leeren() }
    let roh = try daten("wickel-7t")
    let zustand = await VerlaufLader.lade(
      schluessel: "test/7t", speicher: speicher, istNetzfehler: { $0 is URLError },
      abruf: { roh })
    XCTAssertEqual(zustand, .daten(try beispiel("wickel-7t"), stand: nil, beispiel: false))
    XCTAssertEqual(speicher.laden(schluessel: "test/7t")?.0, roh)
  }

  func testLaderOhneVerbindungZeigtDenGespeichertenStand() async throws {
    let speicher = neuerSpeicher()
    defer { speicher.leeren() }
    let stand = Date(timeIntervalSince1970: 1_796_589_840)
    speicher.speichern(schluessel: "test/7t", daten: try daten("wickel-7t"), stand: stand)

    let zustand = await VerlaufLader.lade(
      schluessel: "test/7t", speicher: speicher, istNetzfehler: { $0 is URLError },
      abruf: { throw URLError(.notConnectedToInternet) })
    XCTAssertEqual(zustand, .daten(try beispiel("wickel-7t"), stand: stand, beispiel: false))

    // Ein anderer Zeitraum wurde nie geladen: ein Satz statt leerer Diagramme.
    let ohne = await VerlaufLader.lade(
      schluessel: "test/6m", speicher: speicher, istNetzfehler: { $0 is URLError },
      abruf: { throw URLError(.notConnectedToInternet) })
    XCTAssertEqual(ohne, .fehler(VerlaufLader.ohneVerbindung))
  }

  func testLaderAbsageDesServersBleibtEinFehler() async throws {
    let speicher = neuerSpeicher()
    defer { speicher.leeren() }
    speicher.speichern(schluessel: "test/7t", daten: try daten("wickel-7t"))
    // 401 ist keine fehlende Verbindung: nicht den alten Stand zeigen.
    let zustand = await VerlaufLader.lade(
      schluessel: "test/7t", speicher: speicher, istNetzfehler: { $0 is URLError },
      abruf: { throw Serverfehler() })
    XCTAssertEqual(zustand, .fehler("Fehler 401: Ungültiger Schlüssel"))
  }

  func testLaderUnlesbareAntwortWirdNichtGespeichert() async throws {
    let speicher = neuerSpeicher()
    defer { speicher.leeren() }
    let zustand = await VerlaufLader.lade(
      schluessel: "test/7t", speicher: speicher, istNetzfehler: { $0 is URLError },
      abruf: { Data("<html>Anmelden</html>".utf8) })
    XCTAssertEqual(zustand, .fehler(VerlaufLader.unlesbar))
    XCTAssertNil(speicher.laden(schluessel: "test/7t"))
  }

  func testLaderAndereVersionWirdGezeigtAlsUpdateHinweis() async throws {
    let speicher = neuerSpeicher()
    defer { speicher.leeren() }
    let roh = try daten("test-version-2")
    let zustand = await VerlaufLader.lade(
      schluessel: "test/7t", speicher: speicher, istNetzfehler: { $0 is URLError },
      abruf: { roh })
    guard case .daten(let antwort, let stand, let beispiel) = zustand else {
      return XCTFail("erwartet: Daten mit Hinweis auf ein Update")
    }
    XCTAssertFalse(antwort.unterstuetzt)
    XCTAssertNil(stand)
    XCTAssertFalse(beispiel)
  }
}
