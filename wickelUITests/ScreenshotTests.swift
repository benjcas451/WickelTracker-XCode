import XCTest

/// Bildschirmfotos für Pull Requests (Minze & Honig 2.0).
///
/// Läuft im Workflow „Bildschirmfotos“; hell/dunkel und Schriftgröße stellt
/// der Workflow am Simulator ein und reicht den Namen der Variante als
/// MH_VARIANTE durch (TEST_RUNNER_MH_VARIANTE). Die App startet im Modus
/// „Lokal (SQLite)“ mit erfundenen Einträgen (`-MhBildschirmfotos`, nur im
/// Debug-Build), es geht nichts an einen Server.
final class ScreenshotTests: XCTestCase {

  override func setUp() {
    continueAfterFailure = true
  }

  @MainActor
  func testAnsichten() throws {
    let app = starte(stoffwindel: false)
    foto(app, "01-start")
    app.swipeUp()
    foto(app, "02-start-statistik")

    let einstellungen = app.buttons["einstellungen"]
    if einstellungen.waitForExistence(timeout: 5) {
      einstellungen.tap()
      foto(app, "03-einstellungen")
      app.swipeUp()
      foto(app, "04-einstellungen-unten")
    }
    app.terminate()

    // Mit eingeschalteter Stoffwindel-Funktion, dann ein Eintrag mit
    // Rückmeldung.
    let mitStoffwindel = starte(stoffwindel: true)
    foto(mitStoffwindel, "05-stoffwindel")
    let urin = mitStoffwindel.buttons["eintrag-urin"]
    if urin.waitForExistence(timeout: 5) {
      urin.tap()
      foto(mitStoffwindel, "06-eintrag-gespeichert", warte: 1)
    }
    mitStoffwindel.terminate()
  }

  /// „Töpfchen“ neben „Stoffwindel“: beide Funktionen an, die Flächen
  /// stellen sich gegenseitig zurück, ein Eintrag mit Töpfchen, die
  /// Statistikzeile und der Schalter in den Einstellungen.
  @MainActor
  func testToepfchen() throws {
    let app = starte(stoffwindel: true, toepfchen: true)
    let stoffwindel = app.switches["schalter-stoffwindel"]
    let toepfchen = app.switches["schalter-toepfchen"]
    guard toepfchen.waitForExistence(timeout: 10), stoffwindel.exists else {
      XCTFail("Umschaltflächen „Stoffwindel“ und „Töpfchen“ nicht gefunden")
      app.terminate()
      return
    }
    foto(app, "50-toepfchen-start")
    XCTAssertEqual(stoffwindel.value as? String, "0")
    XCTAssertEqual(toepfchen.value as? String, "0")

    schalte(stoffwindel)
    XCTAssertEqual(stoffwindel.value as? String, "1")
    schalte(toepfchen)
    XCTAssertEqual(toepfchen.value as? String, "1")
    XCTAssertEqual(stoffwindel.value as? String, "0", "Töpfchen „Ja“ stellt Stoffwindel auf „Nein“")
    foto(app, "51-toepfchen-ja", warte: 1)

    let urin = app.buttons["eintrag-urin"]
    if urin.waitForExistence(timeout: 5) {
      urin.tap()
      foto(app, "52-toepfchen-eingetragen", warte: 1)
      XCTAssertEqual(toepfchen.value as? String, "1", "„Ja“ bleibt nach dem Eintragen stehen")
    }
    app.swipeUp()
    foto(app, "53-toepfchen-statistik")

    app.swipeDown()
    schalte(stoffwindel)
    XCTAssertEqual(stoffwindel.value as? String, "1")
    XCTAssertEqual(toepfchen.value as? String, "0", "Stoffwindel „Ja“ stellt Töpfchen auf „Nein“")
    schalte(stoffwindel)
    XCTAssertEqual(stoffwindel.value as? String, "0", "beide dürfen auf „Nein“ stehen")
    XCTAssertEqual(toepfchen.value as? String, "0")
    app.terminate()

    let mitEinstellungen = starte(stoffwindel: true, toepfchen: true)
    let einstellungen = mitEinstellungen.buttons["einstellungen"]
    if einstellungen.waitForExistence(timeout: 10) {
      einstellungen.tap()
      let funktion = mitEinstellungen.switches["toepfchen-funktion"]
      if funktion.waitForExistence(timeout: 5) {
        holeInsBild(funktion, in: mitEinstellungen)
        XCTAssertEqual(funktion.value as? String, "1")
        foto(mitEinstellungen, "54-toepfchen-einstellungen", warte: 1)
      } else {
        XCTFail("Schalter „Töpfchen-Funktion“ nicht gefunden")
      }
    }
    mitEinstellungen.terminate()

    // Nur Töpfchen: Die Stoffwindel-Fläche fehlt.
    let nurToepfchen = starte(stoffwindel: false, toepfchen: true)
    XCTAssertTrue(nurToepfchen.switches["schalter-toepfchen"].waitForExistence(timeout: 10))
    XCTAssertFalse(nurToepfchen.switches["schalter-stoffwindel"].exists)
    foto(nurToepfchen, "55-nur-toepfchen", warte: 1)
    nurToepfchen.terminate()
  }

  /// Tippt auf den Schalter am rechten Rand der Zeile. Ein Tipp in die Mitte
  /// der Zeile träfe nur die Beschriftung und schaltete nicht um.
  @MainActor
  private func schalte(_ schalter: XCUIElement) {
    schalter.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
  }

  /// Ansicht „Verlauf“: alle vier Zeiträume mit den mitgelieferten
  /// Beispieldaten, dazu Hinweis beim Antippen, Tabelle und die Zustände
  /// leer, anderes Format, ohne Verbindung und Fehler.
  @MainActor
  func testVerlauf() throws {
    let grosseSchrift =
      (ProcessInfo.processInfo.environment["MH_VARIANTE"] ?? "").contains("accessibility")

    for (taste, name) in [("30 Tage", "30t"), ("7 Tage", "7t"), ("6 Monate", "6m"), ("1 Jahr", "1j")] {
      let app = starte(stoffwindel: false)
      guard oeffneVerlauf(app) else { continue }
      if name != "30t" { app.buttons[taste].tap() }
      foto(app, "10-verlauf-\(name)-1")
      // Große Schrift macht die Seite länger: beim Standard-Zeitraum ganz durchblättern.
      let seiten = grosseSchrift && name == "30t" ? 6 : (grosseSchrift ? 3 : 2)
      for seite in 2...(seiten + 1) {
        app.swipeUp()
        foto(app, "10-verlauf-\(name)-\(seite)", warte: 1)
      }
      app.terminate()
    }

    // Antippen zeigt den Hinweis neben der Stelle: links getippt steht er
    // rechts davon, rechts getippt links davon.
    let app = starte(stoffwindel: false)
    if oeffneVerlauf(app) {
      let balken = app.descendants(matching: .any)["diagramm-wechsel"]
      if balken.waitForExistence(timeout: 5) {
        holeInsBild(balken, in: app)
        balken.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6)).tap()
        foto(app, "20-verlauf-hinweis-links", warte: 1)
        balken.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.6)).tap()
        foto(app, "21-verlauf-hinweis-rechts", warte: 1)
      }
      let kurve = app.descendants(matching: .any)["diagramm-abstand"]
      if kurve.waitForExistence(timeout: 5) {
        holeInsBild(kurve, in: app)
        kurve.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        foto(app, "22-verlauf-hinweis-kurve", warte: 1)
      }
      let tabelle = app.buttons["tabelle-anteile"]
      if tabelle.waitForExistence(timeout: 5) {
        holeInsBild(tabelle, in: app)
        tabelle.tap()
        app.swipeUp()
        foto(app, "23-verlauf-tabelle-ring", warte: 1)
      }
    }
    app.terminate()

    let tabellenApp = starte(stoffwindel: false)
    if oeffneVerlauf(tabellenApp) {
      let tabelle = tabellenApp.buttons["tabelle-wechsel"]
      if tabelle.waitForExistence(timeout: 5) {
        holeInsBild(tabelle, in: tabellenApp)
        tabelle.tap()
        foto(tabellenApp, "24-verlauf-tabelle-balken", warte: 1)
      }
    }
    tabellenApp.terminate()

    // Zustände, die es im lokalen Modus sonst nicht gibt (nur Debug-Build,
    // siehe wickel/Bildschirmfotos.swift). Die Antworten sind erfunden.
    let leer = try beispiel("test-leer")
    let version2 = try beispiel("test-version-2")
    let zustaende: [(String, [String: String], Bool)] = [
      ("30-verlauf-leer", ["MH_VERLAUF_ANTWORT": leer], true),
      ("31-verlauf-anderes-format", ["MH_VERLAUF_ANTWORT": version2], false),
      ("32-verlauf-ohne-verbindung", ["MH_VERLAUF_OHNE_VERBINDUNG": "1"], false),
      ("33-verlauf-fehler", ["MH_VERLAUF_FEHLER": "1"], false),
    ]
    for (name, umgebung, zweiteSeite) in zustaende {
      let zustandsApp = starte(stoffwindel: false, umgebung: umgebung)
      if oeffneVerlauf(zustandsApp) {
        foto(zustandsApp, name)
        if zweiteSeite {
          zustandsApp.swipeUp()
          foto(zustandsApp, "\(name)-2", warte: 1)
        }
      }
      zustandsApp.terminate()
    }
  }

  /// Der Zeichen-Baustein mit erfundenen Antworten anderer Apps: Dinge, die
  /// der Wickel-Tracker selbst nicht zeigt – zeitgetreue Messkurven,
  /// Hilfslinie mit hervorgehobenen Balken, Kurve mit zwei Reihen, Ring mit
  /// sechs Segmenten. Titel und Schalter gehören dabei weiter zur Wickel-App.
  @MainActor
  func testVerlaufBaustein() throws {
    let faelle = [
      ("40-baustein-messwerte", "hellobaby-entwicklung-1j", 3),
      ("41-baustein-ziel", "trinken-30t", 3),
      ("42-baustein-anteile", "stillzeit-30t", 4),
      ("45-baustein-lange-namen", "medikamente-30t", 2),
    ]
    for (name, datei, seiten) in faelle {
      let antwort = try beispiel(datei)
      let app = starte(stoffwindel: false, umgebung: ["MH_VERLAUF_ANTWORT": antwort])
      if oeffneVerlauf(app) {
        foto(app, "\(name)-1")
        for seite in 2...seiten {
          app.swipeUp()
          foto(app, "\(name)-\(seite)", warte: 1)
        }
      }
      app.terminate()
    }

    // Antippen in der zeitgetreuen Kurve (letzter Messpunkt, oben rechts)
    // und in den nebeneinander stehenden Balken mit Hilfslinie.
    let messAntwort = try beispiel("hellobaby-entwicklung-1j")
    let messwerte = starte(stoffwindel: false, umgebung: ["MH_VERLAUF_ANTWORT": messAntwort])
    if oeffneVerlauf(messwerte) {
      let kurve = messwerte.descendants(matching: .any)["diagramm-gewicht"]
      if kurve.waitForExistence(timeout: 5) {
        holeInsBild(kurve, in: messwerte)
        kurve.coordinate(withNormalizedOffset: CGVector(dx: 0.933, dy: 0.07)).tap()
        foto(messwerte, "43-baustein-messwerte-hinweis", warte: 1)
      }
    }
    messwerte.terminate()

    let zielAntwort = try beispiel("trinken-30t")
    let ziel = starte(stoffwindel: false, umgebung: ["MH_VERLAUF_ANTWORT": zielAntwort])
    if oeffneVerlauf(ziel) {
      let balken = ziel.descendants(matching: .any)["diagramm-menge"]
      if balken.waitForExistence(timeout: 5) {
        holeInsBild(balken, in: ziel)
        balken.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.6)).tap()
        foto(ziel, "44-baustein-ziel-hinweis", warte: 1)
      }
    }
    ziel.terminate()
  }

  /// Wechselt über den Schalter unter dem Titel in die Ansicht „Verlauf“.
  @MainActor
  private func oeffneVerlauf(_ app: XCUIApplication) -> Bool {
    let schalter = app.buttons["Verlauf"]
    guard schalter.waitForExistence(timeout: 10) else {
      XCTFail("Schalter „Verlauf“ nicht gefunden")
      return false
    }
    schalter.tap()
    XCTAssertTrue(app.buttons["30 Tage"].waitForExistence(timeout: 5), "Zeitraum-Schalter fehlt")
    return true
  }

  /// Schiebt die Seite in kleinen Zügen (ohne Schwung), bis das Element ganz
  /// zu sehen ist.
  @MainActor
  private func holeInsBild(_ element: XCUIElement, in app: XCUIApplication) {
    let fenster = app.windows.firstMatch.frame
    for _ in 0..<10 {
      let rahmen = element.frame
      let zuTief = rahmen.maxY > fenster.maxY - 60
      let zuHoch = rahmen.minY < fenster.minY + 110
      if !zuTief && !zuHoch { return }
      let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
      let ziel = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: zuTief ? 0.4 : 0.8))
      start.press(forDuration: 0.05, thenDragTo: ziel)
    }
  }

  /// Erfundene Antwort aus dem Test-Bundle (Ordner `Beispiele`).
  private func beispiel(_ name: String) throws -> String {
    let url = try XCTUnwrap(
      Bundle(for: ScreenshotTests.self).url(forResource: name, withExtension: "json"),
      "Beispiel \(name).json fehlt im Test-Bundle")
    return try String(contentsOf: url, encoding: .utf8)
  }

  @MainActor
  private func starte(
    stoffwindel: Bool, toepfchen: Bool = false, umgebung: [String: String] = [:]
  ) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments += [
      "-MhBildschirmfotos", "1",
      // Systemtexte und Uhrzeiten auf Deutsch, wie auf Lucas' Geräten.
      "-AppleLanguages", "(de)",
      "-AppleLocale", "de_DE",
      "-data_source_mode", "demo",
      "-stoffwindel_enabled", stoffwindel ? "YES" : "NO",
      "-toepfchen_enabled", toepfchen ? "YES" : "NO",
    ]
    for (name, wert) in umgebung { app.launchEnvironment[name] = wert }
    app.launch()
    return app
  }

  @MainActor
  private func foto(_ app: XCUIApplication, _ name: String, warte: UInt32 = 2) {
    sleep(warte)
    let variante = ProcessInfo.processInfo.environment["MH_VARIANTE"] ?? "standard"
    let anhang = XCTAttachment(screenshot: app.screenshot())
    anhang.name = "\(variante)-\(name)"
    anhang.lifetime = .keepAlways
    add(anhang)
  }
}
