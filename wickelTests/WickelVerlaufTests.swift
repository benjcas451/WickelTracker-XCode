import Foundation
import XCTest

@testable import wickel

/// Die Beispielantworten, die die App im lokalen Modus zeigt, liegen im
/// App-Bundle und lassen sich für alle vier Zeiträume zeichnen.
final class WickelVerlaufTests: XCTestCase {

  func testBeispielantwortenLiegenImAppBundle() throws {
    XCTAssertEqual(VerlaufModell.zeitraeume, ["7t", "30t", "6m", "1j"])
    for zeitraum in VerlaufModell.zeitraeume {
      guard case .daten(let antwort, let stand, let beispiel) = VerlaufModell.beispiel(zeitraum: zeitraum)
      else {
        XCTFail("Beispiel für \(zeitraum) fehlt oder ist unlesbar")
        continue
      }
      XCTAssertTrue(beispiel, "als Beispiel gekennzeichnet")
      XCTAssertNil(stand)
      XCTAssertTrue(antwort.unterstuetzt)
      XCTAssertEqual(antwort.app, "wickel")
      XCTAssertEqual(antwort.zeitraum, zeitraum)
      XCTAssertEqual(antwort.zusammenfassung.count, 3)
      XCTAssertEqual(antwort.sichtbareDiagramme.map(\.art), ["balken", "kurve", "kreis"])
      XCTAssertFalse(antwort.sichtbareDiagramme.contains { VerlaufMass.istLeer($0) })
      for diagramm in antwort.sichtbareDiagramme where diagramm.art != "kreis" {
        XCTAssertTrue(diagramm.reihen.allSatisfy { $0.werte.count == antwort.achse.count })
      }
    }
  }

  func testUnbekannterZeitraumOhneBeispiel() {
    guard case .fehler = VerlaufModell.beispiel(zeitraum: "alles") else {
      return XCTFail("für einen Zeitraum ohne Beispiel steht ein Satz, kein Diagramm")
    }
  }
}
