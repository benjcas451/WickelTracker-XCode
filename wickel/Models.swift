import Foundation

/// Art des Wickel-Eintrags. `apiValue` ist exakt der String, den die API
/// erwartet bzw. liefert (urin, stuhlgang, beides). Reihenfolge und
/// Datenfarben der Oberfläche liegen in WickelDarstellung.swift.
enum WickelType: String, CaseIterable, Identifiable, Codable {
  case urin
  case stuhlgang
  case beides

  var id: String { rawValue }
  var apiValue: String { rawValue }

  /// Anzeigename, gleich wie auf der Webseite.
  var label: String {
    switch self {
    case .urin: "Urin"
    case .stuhlgang: "Nur Stuhlgang"
    case .beides: "Urin + Stuhlgang"
    }
  }

  static func fromApi(_ value: String?) -> WickelType {
    value.flatMap { WickelType(rawValue: $0.lowercased()) } ?? .urin
  }
}

/// Statistik eines Zeitraums: Gesamtzahl + Prozentanteil je Typ
/// (so liefert es `GET api.php?action=stats`).
struct PeriodStats: Equatable, Codable {
  var total = 0
  var urinPct = 0
  var stuhlgangPct = 0
  var beidesPct = 0
  var stoffwindelPct = 0
  /// Anteil der Töpfchen-Einträge in ganzen Prozent (wie `stoffwindelPct`).
  var toepfchenPct = 0

  enum CodingKeys: String, CodingKey {
    case total, urinPct, stuhlgangPct, beidesPct, stoffwindelPct, toepfchenPct
  }

  func pctOf(_ type: WickelType) -> Int {
    switch type {
    case .urin: urinPct
    case .stuhlgang: stuhlgangPct
    case .beides: beidesPct
    }
  }

  static let leer = PeriodStats()
}

extension PeriodStats {
  /// Der für den Offline-Modus abgelegte Stand einer älteren App-Version kennt
  /// den Töpfchen-Anteil noch nicht – er bleibt lesbar und zählt als 0.
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      total: try c.decode(Int.self, forKey: .total),
      urinPct: try c.decode(Int.self, forKey: .urinPct),
      stuhlgangPct: try c.decode(Int.self, forKey: .stuhlgangPct),
      beidesPct: try c.decode(Int.self, forKey: .beidesPct),
      stoffwindelPct: try c.decode(Int.self, forKey: .stoffwindelPct),
      toepfchenPct: try c.decodeIfPresent(Int.self, forKey: .toepfchenPct) ?? 0)
  }
}

/// Letzter Eintrag (Typ + Zeitpunkt) oder „keiner“. Ein Eintrag ist entweder
/// Stoffwindel oder Töpfchen, nie beides.
struct LastEntry: Equatable, Codable {
  var type: WickelType?
  var time: Date?
  var stoffwindel = false
  var toepfchen = false

  enum CodingKeys: String, CodingKey {
    case type, time, stoffwindel, toepfchen
  }

  var isEmpty: Bool { type == nil }
}

extension LastEntry {
  /// Wie bei `PeriodStats`: ein älterer abgelegter Stand ohne `toepfchen`
  /// bleibt lesbar.
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      type: try c.decodeIfPresent(WickelType.self, forKey: .type),
      time: try c.decodeIfPresent(Date.self, forKey: .time),
      stoffwindel: try c.decodeIfPresent(Bool.self, forKey: .stoffwindel) ?? false,
      toepfchen: try c.decodeIfPresent(Bool.self, forKey: .toepfchen) ?? false)
  }
}

/// Vollständige Statistik-Antwort (`action=stats`): Zeiträume heute / Woche /
/// 3 Wochen / Monat plus letzter Eintrag.
struct WickelStats: Equatable, Codable {
  var today = PeriodStats.leer
  var week = PeriodStats.leer
  var threeWeeks = PeriodStats.leer
  var month = PeriodStats.leer
  var last = LastEntry()
}

// MARK: - Zeitformate

/// Liest ISO-8601-Zeitstempel tolerant: mit Offset (`+02:00`), mit `Z`,
/// mit 3 oder 6 Nachkommastellen (Dart schrieb Mikrosekunden in die lokale
/// Datenbank!) oder ganz ohne Zeitzone (dann lokale Zeit, wie in Dart).
enum IsoZeit {

  static func parse(_ text: String) -> Date? {
    if let date = fractional.date(from: text) { return date }
    if let date = plain.date(from: text) { return date }
    for formatter in posixFormatter {
      if let date = formatter.date(from: text) { return date }
    }
    return nil
  }

  /// Fürs Schreiben in die lokale Datenbank: UTC mit Millisekunden, damit die
  /// lexikalische Sortierung der Strings der zeitlichen entspricht (identisch
  /// zu Flutter/Android).
  static func dbString(from date: Date) -> String {
    fractional.string(from: date)
  }

  // (ISO8601-)DateFormatter sind laut Apple-Doku thread-sicher.
  nonisolated(unsafe) static let fractional: ISO8601DateFormatter = {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter
  }()

  nonisolated(unsafe) static let plain: ISO8601DateFormatter = {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter
  }()

  private static let posixFormatter: [DateFormatter] = [
    // Mikrosekunden (Dart), UTC
    make("yyyy-MM-dd'T'HH:mm:ss.SSSSSS'Z'", utc: true),
    make("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", utc: true),
    // Offset-Formen mit Bruchteilen
    make("yyyy-MM-dd'T'HH:mm:ss.SSSSSSXXXXX", utc: false),
    // Ohne Zeitzone: als lokale Zeit interpretieren
    make("yyyy-MM-dd'T'HH:mm:ss.SSSSSS", utc: false),
    make("yyyy-MM-dd'T'HH:mm:ss", utc: false),
  ]

  private static func make(_ format: String, utc: Bool) -> DateFormatter {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = format
    if utc { formatter.timeZone = TimeZone(identifier: "UTC") }
    return formatter
  }
}
