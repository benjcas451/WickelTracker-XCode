import Combine
import Foundation

/// Zustand der Ansicht „Verlauf“ des Wickel-Trackers.
///
/// Der Server rechnet (`api.php?action=verlauf&zeitraum=…`), die App zeichnet
/// nur: gezeichnet wird über die Bausteine in MhVerlauf.swift und
/// MhDiagramm.swift, hier steht allein, woher die Antwort kommt.
///
///  - Server-Modi: Abruf mit demselben Schutz wie alle anderen Aufrufe. Die
///    Rohantwort wird je Zugang und Zeitraum zwischengespeichert; fehlt die
///    Verbindung, erscheint sie mit „Stand: …“.
///  - Lokaler Modus: Es gibt keinen Server, der rechnet. Die App zeigt die
///    mitgelieferte Beispielantwort (`wickel-<zeitraum>.json`), deutlich als
///    Beispiel gekennzeichnet – bewusst keine zweite Rechenlogik in der App.
@MainActor
final class VerlaufModell: ObservableObject {

  /// Zeiträume in der Reihenfolge des Schalters; Standard ist 30 Tage.
  nonisolated static let zeitraeume = ["7t", "30t", "6m", "1j"]

  @Published var zeitraum = "30t" {
    didSet { if zeitraum != oldValue { laden() } }
  }

  @Published private(set) var zustand: VerlaufZustand = .laedt

  private let speicher = VerlaufSpeicher()
  private var zugang: (dienst: ApiService, kennung: String)? = createVerlaufZugang()
  /// Zählt die Abrufe, damit eine überholte Antwort nichts überschreibt.
  private var lauf = 0
  /// Zeitraum der Antwort, die gerade zu sehen ist.
  private var gezeigt: String?
  private var beobachter: Set<AnyCancellable> = []

  init() {
    // Kommt die Verbindung zurück, während ein alter Stand oder ein Fehler
    // zu sehen ist, lädt die Ansicht von selbst nach.
    Verbindungswache.shared.wiederVerbunden
      .receive(on: DispatchQueue.main)
      .sink { [weak self] in self?.nachWiederverbindung() }
      .store(in: &beobachter)
  }

  /// Nach dem Verlassen der Einstellungen: Zugang neu bestimmen.
  func datenquelleNeuAufbauen() {
    zugang = createVerlaufZugang()
    gezeigt = nil
    lauf += 1
    zustand = .laedt
  }

  /// Verwirft die gezeigte Antwort. Die Ansicht ruft das beim Schließen auf:
  /// Ein Eintrag, der danach entsteht, ändert die Zahlen, also wird beim
  /// nächsten Öffnen frisch geladen statt ein alter Stand gezeigt.
  func verwerfen() {
    lauf += 1
    gezeigt = nil
    zustand = .laedt
  }

  /// Lädt den gewählten Zeitraum (neu).
  func laden() {
    lauf += 1
    let nummer = lauf
    let zeitraum = self.zeitraum

    #if DEBUG
      if let fest = Bildschirmfotos.verlaufZustand(zeitraum: zeitraum) {
        zeige(fest, zeitraum: zeitraum)
        return
      }
    #endif

    guard let zugang else {
      zeige(VerlaufModell.beispiel(zeitraum: zeitraum), zeitraum: zeitraum)
      return
    }

    // Beim Auffrischen desselben Zeitraums bleibt der Inhalt stehen, bis die
    // neue Antwort da ist; sonst die Ladeanzeige.
    if gezeigt != zeitraum { zustand = .laedt }
    let schluessel = "wickel/\(zugang.kennung)/\(zeitraum)"
    let speicher = self.speicher
    let dienst = zugang.dienst
    Task {
      let neu = await VerlaufLader.lade(
        schluessel: schluessel, speicher: speicher,
        istNetzfehler: { ($0 as? ServiceError)?.netzfehler != nil },
        abruf: { try await dienst.verlaufRoh(zeitraum: zeitraum) })
      if nummer == lauf { zeige(neu, zeitraum: zeitraum) }
    }
  }

  private func zeige(_ neu: VerlaufZustand, zeitraum: String) {
    zustand = neu
    if case .daten = neu { gezeigt = zeitraum } else { gezeigt = nil }
  }

  private func nachWiederverbindung() {
    switch zustand {
    case .fehler: laden()
    case .daten(_, let stand, _): if stand != nil { laden() }
    case .laedt: break
    }
  }

  /// Die fest mitgelieferte Beispielantwort für den lokalen Modus.
  nonisolated static func beispiel(zeitraum: String) -> VerlaufZustand {
    guard let url = Bundle.main.url(forResource: "wickel-\(zeitraum)", withExtension: "json"),
      let daten = try? Data(contentsOf: url),
      let antwort = try? VerlaufLeser.lesen(daten)
    else {
      return .fehler("Für diesen Zeitraum liegen keine Beispieldaten vor.")
    }
    return .daten(antwort, stand: nil, beispiel: true)
  }
}
