import Foundation
import SQLite3
import XCTest

@testable import wickel

/// Nachgestellter Server für die Tests: beantwortet Anfragen der Reihe nach
/// mit vorbereiteten Antworten und merkt sich, was ankam. Alle Adressen und
/// Werte sind erfunden.
final class NachgestellterServer: URLProtocol {

  struct Anfrage {
    let methode: String
    let adresse: String
    let koerper: Data
  }

  nonisolated(unsafe) static var antworten: [(status: Int, json: String)] = []
  nonisolated(unsafe) static var anfragen: [Anfrage] = []

  static func zuruecksetzen() {
    antworten = []
    anfragen = []
  }

  static func konfiguration() -> URLSessionConfiguration {
    let konfiguration = URLSessionConfiguration.ephemeral
    konfiguration.protocolClasses = [NachgestellterServer.self]
    return konfiguration
  }

  override class func canInit(with request: URLRequest) -> Bool { true }

  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    Self.anfragen.append(
      Anfrage(
        methode: request.httpMethod ?? "",
        adresse: request.url?.absoluteString ?? "",
        koerper: Self.koerper(request)))
    let naechste = Self.antworten.isEmpty ? nil : Self.antworten.removeFirst()
    let status = naechste?.status ?? 500
    let json = naechste?.json ?? "{}"
    let antwort = HTTPURLResponse(
      url: request.url ?? URL(fileURLWithPath: "/"), statusCode: status, httpVersion: "HTTP/1.1",
      headerFields: ["Content-Type": "application/json"])!
    client?.urlProtocol(self, didReceive: antwort, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data(json.utf8))
    client?.urlProtocolDidFinishLoading(self)
  }

  override func stopLoading() {}

  /// Im URLProtocol liegt der Körper als Datenstrom vor, nicht als `httpBody`.
  private static func koerper(_ request: URLRequest) -> Data {
    if let daten = request.httpBody { return daten }
    guard let strom = request.httpBodyStream else { return Data() }
    strom.open()
    defer { strom.close() }
    var daten = Data()
    var puffer = [UInt8](repeating: 0, count: 4096)
    while strom.hasBytesAvailable {
      let gelesen = strom.read(&puffer, maxLength: puffer.count)
      if gelesen <= 0 { break }
      daten.append(puffer, count: gelesen)
    }
    return daten
  }
}

/// Datenquelle für die Tests der Offline-Warteschlange: merkt sich, was
/// angelegt werden sollte, und tut auf Wunsch so, als gäbe es kein Netz.
final class AufzeichnenderDienst: WickelService, @unchecked Sendable {

  struct Aufruf: Equatable {
    let type: WickelType
    let stoffwindel: Bool
    let toepfchen: Bool
  }

  var ohneNetz = false
  private(set) var aufrufe: [Aufruf] = []

  func getStats() async throws -> WickelStats { WickelStats() }

  func addEntry(type: WickelType, stoffwindel: Bool, toepfchen: Bool, time: Date?) async throws {
    if ohneNetz {
      throw ServiceError(message: "Keine Verbindung (Test)", netzfehler: .nieGesendet)
    }
    aufrufe.append(Aufruf(type: type, stoffwindel: stoffwindel, toepfchen: toepfchen))
  }

  func undoLast() async throws -> Bool { false }
}

/// „Töpfchen“ neben „Stoffwindel“: ein Eintrag ist das eine oder das andere,
/// nie beides. Geprüft werden die Regel der beiden Umschaltflächen, das
/// Lesen und Senden gegen einen nachgestellten Server, ältere gespeicherte
/// Stände, die Offline-Warteschlange, der lokale Modus samt Sicherung und
/// der Austausch mit der Uhr. Alle Daten sind erfunden.
final class ToepfchenTests: XCTestCase {

  private let basis = "https://beispiel.example/wickel-tracker/"
  private let beides = "Ein Eintrag ist entweder Stoffwindel oder Töpfchen, nicht beides"

  override func setUp() {
    super.setUp()
    NachgestellterServer.zuruecksetzen()
  }

  private func dienst() -> ApiService {
    ApiService(
      baseURL: basis, apiKey: "test-schluessel",
      konfiguration: NachgestellterServer.konfiguration())
  }

  private func koerper(_ nummer: Int) throws -> [String: Any] {
    let daten = NachgestellterServer.anfragen[nummer].koerper
    return try XCTUnwrap(try JSONSerialization.jsonObject(with: daten) as? [String: Any])
  }

  // MARK: - Die beiden Umschaltflächen

  func testBeideStehenAnfangsAufNein() {
    let wahl = Merkmalwahl()
    XCTAssertFalse(wahl.stoffwindel)
    XCTAssertFalse(wahl.toepfchen)
  }

  func testToepfchenJaStelltStoffwindelAufNein() {
    let wahl = Merkmalwahl().mitStoffwindel(true).mitToepfchen(true)
    XCTAssertTrue(wahl.toepfchen)
    XCTAssertFalse(wahl.stoffwindel)
  }

  func testStoffwindelJaStelltToepfchenAufNein() {
    let wahl = Merkmalwahl().mitToepfchen(true).mitStoffwindel(true)
    XCTAssertTrue(wahl.stoffwindel)
    XCTAssertFalse(wahl.toepfchen)
  }

  func testNeinLaesstDasAndereStehen() {
    let wahl = Merkmalwahl().mitToepfchen(true).mitStoffwindel(false)
    XCTAssertTrue(wahl.toepfchen, "Stoffwindel auf Nein ändert Töpfchen nicht")
    let zurueck = wahl.mitToepfchen(false)
    XCTAssertFalse(zurueck.toepfchen)
    XCTAssertFalse(zurueck.stoffwindel, "beide dürfen auf Nein stehen")
  }

  func testEintragTraegtNurMerkmaleEingeschalteterFunktionen() {
    let toepfchen = Merkmalwahl().mitToepfchen(true)
    XCTAssertEqual(
      toepfchen.fuerEintrag(stoffwindelFunktion: true, toepfchenFunktion: true),
      Eintragsmerkmal(stoffwindel: false, toepfchen: true))
    // Funktion aus: Der Schalter ist nicht zu sehen und zählt nicht.
    XCTAssertEqual(
      toepfchen.fuerEintrag(stoffwindelFunktion: true, toepfchenFunktion: false),
      Eintragsmerkmal(stoffwindel: false, toepfchen: false))
    let stoffwindel = Merkmalwahl().mitStoffwindel(true)
    XCTAssertEqual(
      stoffwindel.fuerEintrag(stoffwindelFunktion: true, toepfchenFunktion: true),
      Eintragsmerkmal(stoffwindel: true, toepfchen: false))
    XCTAssertEqual(
      stoffwindel.fuerEintrag(stoffwindelFunktion: false, toepfchenFunktion: true),
      Eintragsmerkmal(stoffwindel: false, toepfchen: false))
  }

  func testEintragIstNieBeides() {
    // Alle Wege, die die Oberfläche gehen kann: jede Folge von vier Tipps.
    let schritte: [(Merkmalwahl) -> Merkmalwahl] = [
      { $0.mitStoffwindel(true) }, { $0.mitStoffwindel(false) },
      { $0.mitToepfchen(true) }, { $0.mitToepfchen(false) },
    ]
    var staende = [Merkmalwahl()]
    for _ in 0..<4 {
      staende = staende.flatMap { stand in schritte.map { $0(stand) } }
    }
    XCTAssertEqual(staende.count, 256)
    for stand in staende {
      let merkmal = stand.fuerEintrag(stoffwindelFunktion: true, toepfchenFunktion: true)
      XCTAssertFalse(merkmal.stoffwindel && merkmal.toepfchen)
    }
  }

  func testRueckmeldungNenntDasMerkmal() {
    XCTAssertEqual(Eintragsmerkmal(stoffwindel: false, toepfchen: true).zusatz, " · Töpfchen")
    XCTAssertEqual(Eintragsmerkmal(stoffwindel: true, toepfchen: false).zusatz, " · Stoffwindel")
    XCTAssertEqual(Eintragsmerkmal(stoffwindel: false, toepfchen: false).zusatz, "")
  }

  // MARK: - Einstellung

  func testToepfchenFunktionIstAnfangsAus() {
    let defaults = UserDefaults.standard
    let vorher = defaults.object(forKey: "toepfchen_enabled")
    defer { defaults.set(vorher, forKey: "toepfchen_enabled") }

    defaults.removeObject(forKey: "toepfchen_enabled")
    XCTAssertFalse(AppSettings.toepfchenEnabled)
    AppSettings.toepfchenEnabled = true
    XCTAssertTrue(AppSettings.toepfchenEnabled)
    XCTAssertEqual(defaults.object(forKey: "toepfchen_enabled") as? Bool, true)
  }

  // MARK: - Server: lesen

  func testStatistikMitToepfchen() async throws {
    NachgestellterServer.antworten = [
      (
        200,
        """
        {"today": {"total": 4, "urin": 50, "stuhlgang": 25, "beides": 25,
                   "stoffwindelPct": 25, "toepfchenPct": 50},
         "week": {"total": 20, "urin": 60, "stuhlgang": 10, "beides": 30,
                  "stoffwindelPct": 40, "toepfchenPct": 15},
         "threeWeeks": {"total": 0}, "month": {"total": 0},
         "last": {"type": "urin", "time": "2026-12-15T09:30:00+01:00",
                  "stoffwindel": false, "toepfchen": true}}
        """
      )
    ]
    let stats = try await dienst().getStats()
    XCTAssertEqual(NachgestellterServer.anfragen.first?.adresse, basis + "api.php?action=stats")
    XCTAssertEqual(stats.today.toepfchenPct, 50)
    XCTAssertEqual(stats.today.stoffwindelPct, 25)
    XCTAssertEqual(stats.week.toepfchenPct, 15)
    XCTAssertEqual(stats.month.toepfchenPct, 0)
    XCTAssertTrue(stats.last.toepfchen)
    XCTAssertFalse(stats.last.stoffwindel)
  }

  func testStatistikOhneToepfchenFelder() async throws {
    // So antwortet ein Server, der Töpfchen noch nicht kennt.
    NachgestellterServer.antworten = [
      (
        200,
        """
        {"today": {"total": 2, "urin": 100, "stuhlgang": 0, "beides": 0, "stoffwindelPct": 50},
         "week": {"total": 2, "urin": 100, "stuhlgang": 0, "beides": 0, "stoffwindelPct": 50},
         "threeWeeks": {"total": 2}, "month": {"total": 2},
         "last": {"type": "beides", "time": "2026-12-15T09:30:00+01:00", "stoffwindel": true}}
        """
      )
    ]
    let stats = try await dienst().getStats()
    XCTAssertEqual(stats.today.toepfchenPct, 0)
    XCTAssertFalse(stats.last.toepfchen)
    XCTAssertTrue(stats.last.stoffwindel)
    XCTAssertEqual(stats.last.type, .beides)
  }

  // MARK: - Server: senden

  func testToepfchenEintragSendetDasFeld() async throws {
    NachgestellterServer.antworten = [(200, #"{"ok": true, "id": 7, "toepfchen": true}"#)]
    try await dienst().addEntry(type: .urin, stoffwindel: false, toepfchen: true, time: nil)

    let anfrage = try XCTUnwrap(NachgestellterServer.anfragen.first)
    XCTAssertEqual(anfrage.methode, "POST")
    XCTAssertEqual(anfrage.adresse, basis + "api.php?action=wickeln")
    let gesendet = try koerper(0)
    XCTAssertEqual(gesendet["typ"] as? String, "urin")
    XCTAssertEqual(gesendet["toepfchen"] as? Bool, true)
    XCTAssertEqual(gesendet["stoffwindel"] as? Bool, false)
  }

  func testOhneToepfchenFehltDasFeld() async throws {
    // Funktion aus oder Schalter auf Nein: Der Körper sieht aus wie bisher.
    NachgestellterServer.antworten = [(200, #"{"ok": true}"#), (200, #"{"ok": true}"#)]
    try await dienst().addEntry(type: .beides, stoffwindel: true, toepfchen: false, time: nil)
    try await dienst().addEntry(type: .stuhlgang, stoffwindel: false, toepfchen: false, time: nil)

    let stoffwindel = try koerper(0)
    XCTAssertNil(stoffwindel["toepfchen"])
    XCTAssertEqual(stoffwindel["stoffwindel"] as? Bool, true)
    XCTAssertEqual(stoffwindel.count, 2, "nur typ und stoffwindel")
    let ohne = try koerper(1)
    XCTAssertNil(ohne["toepfchen"])
    XCTAssertEqual(ohne["stoffwindel"] as? Bool, false)
  }

  func testAblehnungDesServersWirdGemeldet() async throws {
    NachgestellterServer.antworten = [(400, #"{"error": "\#(beides)"}"#)]
    do {
      try await dienst().addEntry(type: .urin, stoffwindel: true, toepfchen: true, time: nil)
      XCTFail("Fehler erwartet")
    } catch let fehler as ServiceError {
      XCTAssertEqual(fehler.statusCode, 400)
      XCTAssertTrue(fehler.message.contains(beides))
    }
  }

  // MARK: - Ältere gespeicherte Stände

  func testAlterLesestandBleibtLesbar() throws {
    // So hat Version 2.2 die Statistik für den Offline-Modus abgelegt.
    let alt = """
      {"today": {"total": 3, "urinPct": 67, "stuhlgangPct": 0, "beidesPct": 33, "stoffwindelPct": 33},
       "week": {"total": 9, "urinPct": 56, "stuhlgangPct": 11, "beidesPct": 33, "stoffwindelPct": 22},
       "threeWeeks": {"total": 9, "urinPct": 56, "stuhlgangPct": 11, "beidesPct": 33, "stoffwindelPct": 22},
       "month": {"total": 9, "urinPct": 56, "stuhlgangPct": 11, "beidesPct": 33, "stoffwindelPct": 22},
       "last": {"type": "urin", "time": 787500000, "stoffwindel": true}}
      """
    let stats = try JSONDecoder().decode(WickelStats.self, from: Data(alt.utf8))
    XCTAssertEqual(stats.today.total, 3)
    XCTAssertEqual(stats.today.stoffwindelPct, 33)
    XCTAssertEqual(stats.today.toepfchenPct, 0)
    XCTAssertEqual(stats.last.type, .urin)
    XCTAssertTrue(stats.last.stoffwindel)
    XCTAssertFalse(stats.last.toepfchen)
  }

  func testLesestandMitToepfchenUeberlebtSpeichernUndLaden() throws {
    var stats = WickelStats()
    stats.today = PeriodStats(total: 2, urinPct: 100, toepfchenPct: 50)
    stats.last = LastEntry(type: .urin, time: Date(timeIntervalSince1970: 1_800_000_000), toepfchen: true)
    let gelesen = try JSONDecoder().decode(
      WickelStats.self, from: try JSONEncoder().encode(stats))
    XCTAssertEqual(gelesen, stats)
  }

  func testAlteWarteschlangeBleibtLesbar() throws {
    // Eine Warteschlange aus Version 2.2 darf beim Update nicht verloren gehen.
    let alt = #"{"eintraege": [{"type": "beides", "stoffwindel": true, "time": 787500000}]}"#
    let warteschlange = try JSONDecoder().decode(Warteschlange.self, from: Data(alt.utf8))
    XCTAssertEqual(warteschlange.anzahl, 1)
    XCTAssertEqual(warteschlange.eintraege[0].type, .beides)
    XCTAssertTrue(warteschlange.eintraege[0].stoffwindel)
    XCTAssertFalse(warteschlange.eintraege[0].toepfchen)
  }

  // MARK: - Offline-Warteschlange

  func testWartenderToepfchenEintragStehtAlsLetzter() {
    let jetzt = Date(timeIntervalSince1970: 1_800_000_000)
    var warteschlange = Warteschlange()
    warteschlange.lege(
      Warteeintrag(type: .urin, stoffwindel: false, toepfchen: true, time: jetzt))
    var stats = WickelStats()
    stats.last = LastEntry(
      type: .beides, time: jetzt.addingTimeInterval(-3_600), stoffwindel: true)

    let angezeigt = warteschlange.anwenden(auf: stats, jetzt: jetzt)
    XCTAssertEqual(angezeigt.last.type, .urin)
    XCTAssertTrue(angezeigt.last.toepfchen)
    XCTAssertFalse(angezeigt.last.stoffwindel)
    XCTAssertEqual(angezeigt.today.total, 1)
  }

  func testOfflineEintragMitToepfchenWirdNachgeholt() async throws {
    let zugang = "test|\(UUID().uuidString)"
    defer { raeumeOfflineAblage(zugang) }
    let innen = AufzeichnenderDienst()
    innen.ohneNetz = true
    let offline = OfflineService(innen: innen, zugang: zugang)

    try await offline.addEntry(type: .urin, stoffwindel: false, toepfchen: true, time: nil)
    try await offline.addEntry(type: .beides, stoffwindel: true, toepfchen: false, time: nil)
    XCTAssertTrue(innen.aufrufe.isEmpty)

    // Die Warteschlange liegt auf der Platte: Eine neu gestartete App findet
    // sie wieder, mit dem Merkmal.
    let gespeichert = OfflineSpeicher(zugang: zugang).ladeWarteschlange()
    XCTAssertEqual(gespeichert.eintraege.map(\.toepfchen), [true, false])
    XCTAssertEqual(gespeichert.eintraege.map(\.stoffwindel), [false, true])

    innen.ohneNetz = false
    let verworfen = await OfflineService(innen: innen, zugang: zugang).nachholen()
    XCTAssertTrue(verworfen.isEmpty)
    XCTAssertEqual(
      innen.aufrufe,
      [
        .init(type: .urin, stoffwindel: false, toepfchen: true),
        .init(type: .beides, stoffwindel: true, toepfchen: false),
      ])
    XCTAssertTrue(OfflineSpeicher(zugang: zugang).ladeWarteschlange().istLeer)
  }

  func testOfflineLaesstSichEinToepfchenEintragZuruecknehmen() async throws {
    let zugang = "test|\(UUID().uuidString)"
    defer { raeumeOfflineAblage(zugang) }
    let innen = AufzeichnenderDienst()
    innen.ohneNetz = true
    let offline = OfflineService(innen: innen, zugang: zugang)

    try await offline.addEntry(type: .urin, stoffwindel: false, toepfchen: true, time: nil)
    let entfernt = try await offline.undoLast()
    XCTAssertTrue(entfernt)

    innen.ohneNetz = false
    await offline.nachholen()
    XCTAssertTrue(innen.aufrufe.isEmpty, "der zurückgenommene Eintrag geht nicht mehr raus")
  }

  /// Entfernt die Dateien, die `OfflineSpeicher` für den Test-Zugang anlegt.
  private func raeumeOfflineAblage(_ zugang: String) {
    let kennung = zugang.map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined()
    let ordner = FileManager.default
      .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Offline", isDirectory: true)
    for name in (try? FileManager.default.contentsOfDirectory(atPath: ordner.path)) ?? []
    where name.contains(kennung) {
      try? FileManager.default.removeItem(at: ordner.appendingPathComponent(name))
    }
  }

  // MARK: - Lokaler Modus

  private func neueDatei() -> URL {
    FileManager.default.temporaryDirectory
      .appendingPathComponent("wickel-test-\(UUID().uuidString).db")
  }

  /// Legt eine Datenbank an, wie Version 2.2 sie hinterlassen hat: Schema 2,
  /// ohne die Spalte `toepfchen`, mit einem 40 Tage alten Stoffwindel-Eintrag.
  private func legeAlteDatenbankAn(_ datei: URL) throws {
    var db: OpaquePointer?
    XCTAssertEqual(sqlite3_open(datei.path, &db), SQLITE_OK)
    defer { sqlite3_close(db) }
    let zeit = IsoZeit.dbString(from: Date().addingTimeInterval(-40 * 86_400))
    let sql = """
      CREATE TABLE entries(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        type TEXT NOT NULL,
        time TEXT NOT NULL,
        stoffwindel INTEGER NOT NULL DEFAULT 0
      );
      INSERT INTO entries(type, time, stoffwindel) VALUES('beides', '\(zeit)', 1);
      PRAGMA user_version = 2;
      """
    XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
  }

  func testAlteLokaleDatenbankBekommtDieSpalte() async throws {
    let datei = neueDatei()
    defer { try? FileManager.default.removeItem(at: datei) }
    try legeAlteDatenbankAn(datei)
    let lokal = DemoService(datei: datei)

    // Der vorhandene Eintrag bleibt und ist kein Töpfchen-Eintrag.
    let vorher = try await lokal.exportRows()
    XCTAssertEqual(vorher.count, 1)
    XCTAssertEqual(vorher[0].type, "beides")
    XCTAssertEqual(vorher[0].stoffwindel, 1)
    XCTAssertEqual(vorher[0].toepfchen, 0)

    try await lokal.addEntry(type: .urin, stoffwindel: false, toepfchen: true, time: nil)
    let stats = try await lokal.getStats()
    XCTAssertEqual(stats.today.total, 1)
    XCTAssertEqual(stats.today.toepfchenPct, 100)
    XCTAssertEqual(stats.today.stoffwindelPct, 0)
    XCTAssertTrue(stats.last.toepfchen)
    XCTAssertFalse(stats.last.stoffwindel)
  }

  func testLokaleStatistikRechnetDenToepfchenAnteil() async throws {
    let datei = neueDatei()
    defer { try? FileManager.default.removeItem(at: datei) }
    let lokal = DemoService(datei: datei)

    try await lokal.addEntry(type: .urin, stoffwindel: false, toepfchen: true, time: nil)
    try await lokal.addEntry(type: .urin, stoffwindel: true, toepfchen: false, time: nil)
    try await lokal.addEntry(type: .beides, stoffwindel: false, toepfchen: false, time: nil)
    try await lokal.addEntry(type: .stuhlgang, stoffwindel: false, toepfchen: true, time: nil)

    let stats = try await lokal.getStats()
    XCTAssertEqual(stats.today.total, 4)
    XCTAssertEqual(stats.today.toepfchenPct, 50)
    XCTAssertEqual(stats.today.stoffwindelPct, 25)
    XCTAssertEqual(stats.month.toepfchenPct, 50)
    XCTAssertTrue(stats.last.toepfchen)

    // Zurücknehmen entfernt den Töpfchen-Eintrag; davor steht einer ohne.
    let entfernt = try await lokal.undoLast()
    XCTAssertTrue(entfernt)
    let danach = try await lokal.getStats()
    XCTAssertEqual(danach.today.total, 3)
    XCTAssertEqual(danach.today.toepfchenPct, 33)
    XCTAssertFalse(danach.last.toepfchen)
  }

  func testLokalWirdBeidesAbgelehnt() async throws {
    let datei = neueDatei()
    defer { try? FileManager.default.removeItem(at: datei) }
    let lokal = DemoService(datei: datei)

    do {
      try await lokal.addEntry(type: .urin, stoffwindel: true, toepfchen: true, time: nil)
      XCTFail("Fehler erwartet")
    } catch let fehler as ServiceError {
      XCTAssertEqual(fehler.message, beides)
    }
    let zeilen = try await lokal.exportRows()
    XCTAssertTrue(zeilen.isEmpty, "es wird nichts angelegt")
  }

  // MARK: - Lokale Sicherung

  func testSicherungEnthaeltDasMerkmal() throws {
    let zeilen = [
      EntryRow(id: 1, type: "urin", time: "2026-12-15T08:00:00.000Z", stoffwindel: 0, toepfchen: 1),
      EntryRow(id: 2, type: "beides", time: "2026-12-15T09:00:00.000Z", stoffwindel: 1, toepfchen: 0),
    ]
    let daten = try LocalBackupService.exportJson(zeilen)
    let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: daten) as? [String: Any])
    XCTAssertEqual(json["format"] as? Int, 1, "das Format bleibt 1")
    let eintraege = try XCTUnwrap(json["entries"] as? [[String: Any]])
    XCTAssertEqual(eintraege.map { $0["toepfchen"] as? Int }, [1, 0])
    XCTAssertEqual(eintraege.map { $0["stoffwindel"] as? Int }, [0, 1])

    let gelesen = try LocalBackupService.parseUndValidiere(daten)
    XCTAssertEqual(gelesen.map(\.toepfchen), [1, 0])
    XCTAssertEqual(gelesen.map(\.stoffwindel), [0, 1])
  }

  func testAeltereSicherungOhneDasFeldBleibtLesbar() throws {
    let alt = """
      {"format": 1, "app": "wickel", "exported_at": "2026-12-01T10:00:00Z",
       "entries": [{"id": 1, "type": "urin", "time": "2026-12-01T08:00:00.000Z", "stoffwindel": 1}]}
      """
    let gelesen = try LocalBackupService.parseUndValidiere(Data(alt.utf8))
    XCTAssertEqual(gelesen.count, 1)
    XCTAssertEqual(gelesen[0].stoffwindel, 1)
    XCTAssertEqual(gelesen[0].toepfchen, 0)
  }

  func testSicherungMitBeidemWirdAbgelehnt() {
    let beidesGesetzt = """
      {"format": 1, "app": "wickel",
       "entries": [{"id": 4, "type": "urin", "time": "2026-12-01T08:00:00.000Z",
                    "stoffwindel": 1, "toepfchen": 1}]}
      """
    XCTAssertThrowsError(try LocalBackupService.parseUndValidiere(Data(beidesGesetzt.utf8))) {
      XCTAssertEqual(
        ($0 as? ServiceError)?.message, "Eintrag 4 ist zugleich Stoffwindel und Töpfchen.")
    }
  }

  func testSicherungMitUngueltigemToepfchenWertWirdAbgelehnt() {
    let ungueltig = """
      {"format": 1, "app": "wickel",
       "entries": [{"id": 5, "type": "urin", "time": "2026-12-01T08:00:00.000Z",
                    "stoffwindel": 0, "toepfchen": 2}]}
      """
    XCTAssertThrowsError(try LocalBackupService.parseUndValidiere(Data(ungueltig.utf8))) {
      XCTAssertEqual(
        ($0 as? ServiceError)?.message, "Eintrag 5 hat einen ungültigen Töpfchen-Wert.")
    }
  }

  // MARK: - Uhr

  func testStandFuerDieUhrNenntFunktionUndLetztenEintrag() {
    var stats = WickelStats()
    stats.today.total = 5
    stats.last = LastEntry(
      type: .urin, time: Date(timeIntervalSince1970: 1_800_000_000), toepfchen: true)

    let stand = WatchBridge.kontext(stats: stats, stoffwindelEnabled: true, toepfchenEnabled: true)
    XCTAssertEqual(stand["toepfchenEnabled"] as? Bool, true)
    XCTAssertEqual(stand["lastToepfchen"] as? Bool, true)
    XCTAssertEqual(stand["stoffwindelEnabled"] as? Bool, true)
    XCTAssertEqual(stand["lastStoffwindel"] as? Bool, false)
    XCTAssertEqual(stand["lastType"] as? String, "urin")
    XCTAssertEqual(stand["todayTotal"] as? Int, 5)

    let aus = WatchBridge.kontext(stats: stats, stoffwindelEnabled: false, toepfchenEnabled: false)
    XCTAssertEqual(aus["toepfchenEnabled"] as? Bool, false)
  }

  func testEintragVonDerUhrMitToepfchen() throws {
    let eintrag = try XCTUnwrap(
      WatchBridge.eintrag(aus: [
        "v": 1, "action": "add", "id": "A1", "type": "urin",
        "time": "2026-12-15T08:00:00.000Z", "stoffwindel": false, "toepfchen": true,
      ]))
    XCTAssertEqual(eintrag["toepfchen"] as? Bool, true)
    XCTAssertEqual(eintrag["stoffwindel"] as? Bool, false)
    XCTAssertEqual(eintrag["id"] as? String, "A1")
  }

  func testEintragEinerAelterenUhrOhneDasFeld() throws {
    let eintrag = try XCTUnwrap(
      WatchBridge.eintrag(aus: [
        "v": 1, "action": "add", "id": "A2", "type": "beides",
        "time": "2026-12-15T08:00:00.000Z", "stoffwindel": true,
      ]))
    XCTAssertEqual(eintrag["toepfchen"] as? Bool, false)
    XCTAssertEqual(eintrag["stoffwindel"] as? Bool, true)
    XCTAssertNil(WatchBridge.eintrag(aus: ["action": "add", "id": "A3"]), "unvollständig")
  }

  // MARK: - Verlauf

  func testVerlaufMitToepfchenDiagrammWirdGelesen() throws {
    // Erfundene Antwort im Aufbau des Servers: Das zusätzliche Diagramm steht
    // nur da, wenn es im Zeitraum Töpfchen-Einträge gibt.
    let antwort = """
      {"version": 1, "app": "wickel", "zeitraum": "7t", "zeitzone": "Europe/Berlin",
       "von": "2026-12-09", "bis": "2026-12-10", "buendel": "tag",
       "achse": [
         {"von": "2026-12-09", "bis": "2026-12-09", "label": "Mi", "lang": "Mittwoch, 09.12.2026", "teilweise": false},
         {"von": "2026-12-10", "bis": "2026-12-10", "label": "Do", "lang": "Donnerstag, 10.12.2026", "teilweise": true}],
       "zusammenfassung": [],
       "diagramme": [
         {"id": "wechsel", "art": "balken", "titel": "Wechsel pro Tag", "einheit": "", "gestapelt": true,
          "reihen": [{"id": "urin", "name": "Urin", "farbe": "data-2", "werte": [5, 3]}], "linie": null},
         {"id": "toepfchen", "art": "balken", "titel": "Töpfchen pro Tag", "einheit": "", "gestapelt": false,
          "reihen": [{"id": "toepfchen", "name": "Töpfchen", "farbe": "data-4", "werte": [2, 1]}], "linie": null}]}
      """
    let gelesen = try VerlaufLeser.lesen(Data(antwort.utf8))
    XCTAssertTrue(gelesen.unterstuetzt)
    let diagramm = try XCTUnwrap(gelesen.sichtbareDiagramme.first { $0.id == "toepfchen" })
    XCTAssertEqual(diagramm.art, "balken")
    XCTAssertEqual(diagramm.titel, "Töpfchen pro Tag")
    XCTAssertEqual(diagramm.reihen.first?.farbe, "data-4")
    XCTAssertEqual(diagramm.reihen.first?.werte, [2, 1])
    XCTAssertFalse(VerlaufMass.istLeer(diagramm))
  }
}
