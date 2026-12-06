import Charts
import Foundation
import SwiftUI

// ============================================================================
// Minze & Honig 2.2 – Ansicht „Verlauf“: Zeichnung (SwiftUI + Swift Charts).
//
// Zeichnet, was im JSON des Verlauf-Vertrags steht (Modell und Maße in
// MhVerlauf.swift), in der Reihenfolge des Servers und mit dessen Titeln,
// Namen und Einheiten: Kennzahlen, Balken, Kurve (gebündelt oder zeitgetreu),
// Ring, Legende, Hinweis beim Antippen, Werte als Tabelle. Regeln im Guide,
// Abschnitt „Diagramme (Ansicht ‚Verlauf‘)“; Web-Gegenstück: web/diagramm.js.
//
// Einbinden:
//   MhVerlaufAnsicht(
//     zustand: modell.zustand, zeitraeume: ["7t", "30t", "6m", "1j"],
//     zeitraum: $modell.zeitraum, onErneut: modell.laden)
//
// Farben nur über Rollen (`Mh.datenfarbe`), Gitter in `Mh.border`, Achsentext
// 11 pt in `Mh.textSecondary`. Keine Animation außer kurzem Überblenden.
// Ab iOS 16; der Ring ist selbst gezeichnet, weil `SectorMark` erst ab
// iOS 17 existiert. Braucht die Symbole MhCloudOff und MhChevronRight.
// ============================================================================

// MARK: - Ansicht mit Zeitraum-Schalter

/// Zeitraum-Schalter und darunter – je nach Zustand – Laden, Fehler mit
/// „Erneut versuchen“ oder die Diagramme (mit Hinweis auf Beispieldaten bzw.
/// auf den Stand ohne Verbindung).
struct MhVerlaufAnsicht: View {
  let zustand: VerlaufZustand
  /// Schlüssel der Zeiträume in Anzeige-Reihenfolge, z. B. `7t, 30t, 6m, 1j`.
  let zeitraeume: [String]
  @Binding var zeitraum: String
  let onErneut: () -> Void

  init(
    zustand: VerlaufZustand, zeitraeume: [String], zeitraum: Binding<String>,
    onErneut: @escaping () -> Void
  ) {
    self.zustand = zustand
    self.zeitraeume = zeitraeume
    self._zeitraum = zeitraum
    self.onErneut = onErneut
  }

  private var gewaehlt: Binding<Int> {
    Binding(
      get: { zeitraeume.firstIndex(of: zeitraum) ?? 0 },
      set: { index in
        if zeitraeume.indices.contains(index) { zeitraum = zeitraeume[index] }
      })
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      MhSegmente(
        optionen: zeitraeume.map { VerlaufMass.zeitraumName($0).kurz },
        gewaehlt: gewaehlt,
        beschreibungen: zeitraeume.map { VerlaufMass.zeitraumName($0).lang }
      )
      .frame(maxWidth: 360)
      .padding(.bottom, Mh.abstand6)
      inhalt
        .transition(.opacity)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    // Kurzes Überblenden beim Wechsel; die Diagramme selbst bewegen sich nicht.
    .animation(.easeOut(duration: 0.15), value: zustand)
  }

  @ViewBuilder
  private var inhalt: some View {
    switch zustand {
    case .laedt:
      MhLaden()
    case .fehler(let text):
      MhLeer(text) {
        Button(action: onErneut) {
          MhButtonInhalt("Erneut versuchen", symbol: "MhRefresh")
        }
        .buttonStyle(.mhZweit)
      }
    case .daten(let antwort, let stand, let beispiel):
      VStack(alignment: .leading, spacing: 0) {
        if beispiel {
          MhHinweis(
            "Der Verlauf wird auf dem Server berechnet. Ohne Server zeigt die App erfundene Werte.",
            titel: "Beispieldaten"
          )
          .padding(.bottom, Mh.abstand6)
        } else if let stand {
          MhHinweis(
            "Stand: \(VerlaufMass.standText(stand)) · ohne Verbindung",
            art: .warnung, symbol: "MhCloudOff"
          )
          .padding(.bottom, Mh.abstand6)
        }
        MhVerlauf(antwort: antwort)
      }
    }
  }
}

// MARK: - Inhalt einer Antwort

/// Höchstens drei Kennzahlen, dann je Diagramm Titel, Zeichnung, Legende und
/// „Werte als Tabelle“. Unbekannte Diagrammarten fehlen; bei einer anderen
/// Vertragsversion steht nur ein Hinweis.
struct MhVerlauf: View {
  let antwort: VerlaufAntwort

  @Environment(\.dynamicTypeSize) private var typoGroesse

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if antwort.unterstuetzt {
        kennzahlen
        diagramme
      } else {
        MhHinweis("Für diese Ansicht braucht die App ein Update.")
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    // Neue Werte erscheinen ohne Bewegung (kein Wachsen der Balken).
    .animation(nil, value: antwort)
  }

  @ViewBuilder
  private var kennzahlen: some View {
    let liste = Array(antwort.zusammenfassung.prefix(3))
    // Nebeneinander nur, solange jeder Wert in seine Spalte passt
    // („18 von 30 Tagen“ bräche sonst mitten in der Zahl um).
    let zuLang = liste.contains { $0.wert.anzeige.count + $0.einheit.count > 8 }
    if !liste.isEmpty {
      if typoGroesse.isAccessibilitySize || zuLang {
        VStack(alignment: .leading, spacing: Mh.abstand3) {
          ForEach(Array(liste.enumerated()), id: \.offset) { _, kennzahl in
            stat(kennzahl)
          }
        }
      } else {
        HStack(alignment: .top, spacing: Mh.abstand3) {
          ForEach(Array(liste.enumerated()), id: \.offset) { _, kennzahl in
            stat(kennzahl).frame(maxWidth: .infinity, alignment: .leading)
          }
        }
      }
    }
  }

  private func stat(_ kennzahl: VerlaufKennzahl) -> MhStat {
    MhStat(
      kennzahl.wert.anzeige, label: kennzahl.name,
      einheit: kennzahl.einheit.isEmpty ? nil : kennzahl.einheit)
  }

  @ViewBuilder
  private var diagramme: some View {
    let liste = antwort.sichtbareDiagramme
    if liste.isEmpty {
      MhLeer(VerlaufMass.leerText)
    } else {
      ForEach(Array(liste.enumerated()), id: \.offset) { _, diagramm in
        MhDiagrammAbschnitt(diagramm: diagramm, antwort: antwort)
          .padding(.top, Mh.abstand8)
      }
    }
  }
}

/// Ein Diagramm mit Titel, Legende und aufklappbarer Tabelle.
struct MhDiagrammAbschnitt: View {
  let diagramm: VerlaufDiagramm
  let antwort: VerlaufAntwort

  @State private var tabelleOffen = false

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      kopf
        .padding(.bottom, Mh.abstand3)
      if VerlaufMass.istLeer(diagramm) {
        MhLeer(VerlaufMass.leerText)
      } else {
        zeichnung
        if diagramm.art != "kreis", MhDiagrammLegende.noetig(diagramm) {
          MhDiagrammLegende(diagramm: diagramm)
            .padding(.top, Mh.abstand3)
        }
        tabellenSchalter
        if tabelleOffen {
          MhWertetabelle(tabelle: VerlaufMass.tabelle(diagramm, achse: antwort.achse))
        }
      }
    }
  }

  private var kopf: some View {
    HStack(alignment: .firstTextBaseline, spacing: Mh.abstand3) {
      Text(diagramm.titel)
        .mhText(.h3)
        .foregroundStyle(Mh.textStrong)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityAddTraits(.isHeader)
      if !diagramm.einheit.isEmpty, diagramm.art != "kreis" {
        Text(diagramm.einheit)
          .mhText(.small)
          .foregroundStyle(Mh.textSecondary)
      }
    }
  }

  @ViewBuilder
  private var zeichnung: some View {
    if diagramm.art == "kreis" {
      MhRingDiagramm(diagramm: diagramm)
    } else if diagramm.zeitachse {
      MhZeitDiagramm(diagramm: diagramm, von: antwort.von, bis: antwort.bis)
    } else {
      MhBuendelDiagramm(diagramm: diagramm, achse: antwort.achse)
    }
  }

  private var tabellenSchalter: some View {
    Button {
      tabelleOffen.toggle()
    } label: {
      HStack(spacing: 6) {
        Text("Werte als Tabelle")
          .font(.custom(MhSchrift.regular, size: 13, relativeTo: .footnote))
        MhSymbol("MhChevronRight", groesse: 14)
          .rotationEffect(.degrees(tabelleOffen ? 90 : 0))
      }
      .foregroundStyle(Mh.link)
      .frame(minHeight: Mh.touch)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityValue(tabelleOffen ? "aufgeklappt" : "zugeklappt")
    .accessibilityIdentifier("tabelle-\(diagramm.id)")
  }
}

// MARK: - Gemeinsame Teile der Zeichnungen

private enum MhDiagrammStil {
  /// Achsentext: 11 pt, wächst mit Dynamic Type.
  static let achse = Font.custom(MhSchrift.regular, size: 11, relativeTo: .caption2)
  static let klein = Font.custom(MhSchrift.regular, size: 13, relativeTo: .footnote)
  static let kleinBetont = Font.custom(MhSchrift.medium, size: 13, relativeTo: .footnote)
  static let kurve = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
  static let hilfslinie = StrokeStyle(lineWidth: 1, dash: [4, 4])
  static let gitter = StrokeStyle(lineWidth: 1)
}

/// Punkt einer Kurve: Flächenfüllung mit 2-pt-Rand in der Reihenfarbe.
private struct MhDiagrammPunkt: View {
  let farbe: Color
  var durchmesser: CGFloat = 8

  var body: some View {
    Circle()
      .fill(Mh.surface)
      .overlay(Circle().strokeBorder(farbe, lineWidth: 2))
      .frame(width: durchmesser, height: durchmesser)
  }
}

/// Name einer Hilfslinie am rechten Ende, mit etwas Grund dahinter, damit
/// er auch über Balken lesbar bleibt.
private struct MhLinienName: View {
  let name: String

  var body: some View {
    Text(name)
      .font(MhDiagrammStil.achse)
      .foregroundStyle(Mh.textTertiary)
      .padding(.horizontal, 3)
      .background(Mh.bg.opacity(0.8), in: RoundedRectangle(cornerRadius: 2))
  }
}

private struct MhTippZeile {
  let name: String
  let farbe: Color
  let wert: String
}

/// Schwebender Hinweis zur angetippten Stelle (`.diagramm-hinweis`).
private struct MhDiagrammTipp: View {
  let titel: String
  let zeilen: [MhTippZeile]
  var gesamt: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(titel)
        .font(MhDiagrammStil.kleinBetont)
        .foregroundStyle(Mh.textStrong)
      Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 2) {
        ForEach(Array(zeilen.enumerated()), id: \.offset) { _, zeile in
          GridRow {
            MhPunkt(farbe: zeile.farbe, groesse: 8)
            Text(zeile.name)
              .foregroundStyle(Mh.text)
            Text(zeile.wert)
              .monospacedDigit()
              .foregroundStyle(Mh.textStrong)
              .gridColumnAlignment(.trailing)
          }
        }
        if let gesamt {
          Rectangle()
            .fill(Mh.border)
            .frame(height: 1)
            .gridCellUnsizedAxes(.horizontal)
          GridRow {
            Color.clear.frame(width: 8, height: 8)
            Text("Gesamt")
              .foregroundStyle(Mh.text)
            Text(gesamt)
              .monospacedDigit()
              .foregroundStyle(Mh.textStrong)
          }
        }
      }
      .font(MhDiagrammStil.klein)
    }
    .padding(.horizontal, Mh.abstand3)
    .padding(.vertical, Mh.abstand2)
    .frame(minWidth: 140, alignment: .leading)
    .background(
      RoundedRectangle(cornerRadius: Mh.radiusMd, style: .continuous).fill(Mh.surfaceRaised)
    )
    .overlay(
      RoundedRectangle(cornerRadius: Mh.radiusMd, style: .continuous).stroke(Mh.border, lineWidth: 1)
    )
    .shadow(color: Color.black.opacity(0.12), radius: 8, y: 3)
  }
}

/// Setzt den Hinweis oben neben die angetippte Stelle – rechts davon, wenn
/// sie in der linken Hälfte liegt, sonst links –, damit er sie nicht verdeckt.
/// Reicht der Platz daneben nicht (große Schrift), bleibt er innerhalb der
/// Zeichenfläche und lässt die Zahlen der Wertachse frei.
private struct MhTippLage: Layout {
  /// x der angetippten Stelle in der Fläche des Diagramms.
  let mitte: CGFloat
  /// Linke Kante der Zeichenfläche: Links davon stehen die Zahlen der
  /// Wertachse, die der Hinweis nicht verdecken darf.
  let linkeKante: CGFloat
  let hoechstBreite: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    proposal.replacingUnspecifiedDimensions()
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    guard let tipp = subviews.first else { return }
    let breite = bounds.width
    let kleinstes = linkeKante + 4
    let groesse = tipp.sizeThatFits(
      ProposedViewSize(width: max(60, min(hoechstBreite, breite - kleinstes - 4)), height: nil))
    var links = mitte < breite / 2 ? mitte + 14 : mitte - groesse.width - 14
    links = min(max(kleinstes, links), max(kleinstes, breite - groesse.width - 4))
    tipp.place(
      at: CGPoint(x: bounds.minX + links, y: bounds.minY),
      anchor: .topLeading,
      proposal: ProposedViewSize(groesse))
  }
}

// MARK: - Balken und gebündelte Kurve

private struct MhBalkenMarke: Identifiable {
  let id: Int
  let x: Double
  let von: Double
  let bis: Double
  let breite: CGFloat
  let farbe: Color
  let deckkraft: Double
}

private struct MhKurvenMarke: Identifiable {
  let id: Int
  let x: Double
  let y: Double
  let serie: String
  let farbe: Color
}

/// Balken (gestapelt oder nebeneinander) bzw. Kurve über den Bündeln der
/// x-Achse. Antippen eines Bündels zeigt dessen Werte.
struct MhBuendelDiagramm: View {
  let diagramm: VerlaufDiagramm
  let achse: [VerlaufBuendel]

  @State private var auswahl: Int?
  @ScaledMetric(relativeTo: .caption2) private var schrift: CGFloat = 11
  @ScaledMetric(relativeTo: .caption2) private var hoehe: CGFloat = 200
  @ScaledMetric(relativeTo: .footnote) private var tippBreite: CGFloat = 260

  private var istBalken: Bool { diagramm.art == "balken" }

  /// Die Auswahl, solange sie zur Achse passt.
  private var gewaehlt: Int? {
    guard let auswahl, achse.indices.contains(auswahl) else { return nil }
    return auswahl
  }

  var body: some View {
    GeometryReader { geo in
      zeichnung(breite: geo.size.width)
    }
    .frame(height: min(hoehe, 300))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(beschreibung)
    .accessibilityValue(ansage)
    .accessibilityAdjustableAction { richtung in
      guard !achse.isEmpty else { return }
      switch richtung {
      case .increment: auswahl = min((gewaehlt ?? -1) + 1, achse.count - 1)
      case .decrement: auswahl = max((gewaehlt ?? achse.count) - 1, 0)
      @unknown default: break
      }
    }
    .accessibilityIdentifier("diagramm-\(diagramm.id)")
  }

  private func zeichnung(breite: CGFloat) -> some View {
    let anzahl = achse.count
    let skala = VerlaufMass.skala(VerlaufMass.hoechstwert(diagramm, anzahl: anzahl))
    let plotBreite = max(40, breite - achsenBreite(skala.schritte))
    let platz = plotBreite / CGFloat(max(1, anzahl))
    let balken = istBalken ? balkenMarken(platz: platz) : []
    let punkte = istBalken ? [] : kurvenMarken()
    let labels = achsenLabels(platz: platz, plotBreite: plotBreite)
    let stellen = labels.stellen
    let labelOrte = labels.orte
    let markiert = gewaehlt

    return Chart {
      auswahlMarke(markiert)
      balkenInhalt(balken)
      kurvenInhalt(punkte, mitPunkten: anzahl <= 31)
      hilfslinie(bis: skala.max)
    }
    .chartXScale(domain: -0.5...(Double(max(1, anzahl)) - 0.5))
    .chartYScale(domain: 0...skala.max)
    .chartXAxis {
      AxisMarks(values: labelOrte) { wert in
        AxisValueLabel(anchor: .top, collisionResolution: .disabled) {
          Text(achsenLabel(stellen, wert.index))
            .font(MhDiagrammStil.achse)
            .foregroundStyle(Mh.textSecondary)
        }
      }
    }
    .chartYAxis {
      AxisMarks(position: .leading, values: skala.schritte) { wert in
        AxisGridLine(stroke: MhDiagrammStil.gitter)
          .foregroundStyle(Mh.border)
        AxisValueLabel {
          Text(VerlaufMass.zahl(wert.as(Double.self)))
            .font(MhDiagrammStil.achse)
            .monospacedDigit()
            .foregroundStyle(Mh.textSecondary)
        }
      }
    }
    .chartLegend(.hidden)
    .chartOverlay { proxy in
      GeometryReader { geo in
        let plot = geo[proxy.plotAreaFrame]
        ZStack(alignment: .topLeading) {
          Rectangle()
            .fill(Color.clear)
            .contentShape(Rectangle())
            .gesture(
              SpatialTapGesture().onEnded { tipp in
                waehle(x: tipp.location.x - plot.minX, proxy: proxy)
              })
          if let markiert, let x = proxy.position(forX: Double(markiert)) {
            MhTippLage(mitte: plot.minX + x, linkeKante: plot.minX, hoechstBreite: tippBreite) {
              tipp(markiert)
            }
            .allowsHitTesting(false)
          }
        }
      }
    }
  }

  // MARK: Inhalt des Diagramms

  @ChartContentBuilder
  private func auswahlMarke(_ index: Int?) -> some ChartContent {
    if let index {
      RectangleMark(
        xStart: .value("von", Double(index) - 0.5),
        xEnd: .value("bis", Double(index) + 0.5)
      )
      .foregroundStyle(Mh.textStrong.opacity(0.06))
    }
  }

  @ChartContentBuilder
  private func balkenInhalt(_ marken: [MhBalkenMarke]) -> some ChartContent {
    ForEach(marken) { marke in
      BarMark(
        x: .value("Bündel", marke.x),
        yStart: .value("von", marke.von),
        yEnd: .value("bis", marke.bis),
        width: .fixed(marke.breite)
      )
      .cornerRadius(2)
      .foregroundStyle(marke.farbe)
      .opacity(marke.deckkraft)
    }
  }

  @ChartContentBuilder
  private func kurvenInhalt(_ marken: [MhKurvenMarke], mitPunkten: Bool) -> some ChartContent {
    ForEach(marken) { marke in
      LineMark(
        x: .value("Bündel", marke.x),
        y: .value("Wert", marke.y),
        series: .value("Abschnitt", marke.serie)
      )
      .lineStyle(MhDiagrammStil.kurve)
      .foregroundStyle(marke.farbe)
    }
    if mitPunkten {
      ForEach(marken) { marke in
        PointMark(x: .value("Bündel", marke.x), y: .value("Wert", marke.y))
          .symbol { MhDiagrammPunkt(farbe: marke.farbe) }
      }
    }
  }

  @ChartContentBuilder
  private func hilfslinie(bis obergrenze: Double) -> some ChartContent {
    if let linie = diagramm.linie, linie.wert >= 0, linie.wert <= obergrenze {
      RuleMark(y: .value("Hilfslinie", linie.wert))
        .lineStyle(MhDiagrammStil.hilfslinie)
        .foregroundStyle(Mh.textTertiary)
        .annotation(position: .top, alignment: .trailing, spacing: 2) {
          MhLinienName(name: linie.name)
        }
    }
  }

  // MARK: Maße

  /// Geschätzter Platz der Wertachse links (für die Breite der Balken).
  private func achsenBreite(_ schritte: [Double]) -> CGFloat {
    let laengste = schritte.map { VerlaufMass.zahl($0).count }.max() ?? 1
    return CGFloat(laengste) * schrift * 0.6 + 10
  }

  /// Schmale Balken: höchstens 22 pt, nebeneinander ohne Überdeckung.
  private func balkenMarken(platz: CGFloat) -> [MhBalkenMarke] {
    let gesamt = min(22, platz * 0.68)
    return VerlaufMass.balken(diagramm, achse: achse).enumerated().map { nummer, balken in
      let einzel = gesamt / CGFloat(balken.spalten)
      let versatz = (-gesamt / 2 + (CGFloat(balken.spalte) + 0.5) * einzel) / max(platz, 1)
      return MhBalkenMarke(
        id: nummer,
        x: Double(balken.index) + Double(versatz),
        von: balken.von,
        bis: balken.bis,
        breite: max(1, balken.spalten > 1 ? einzel - 1 : einzel),
        farbe: Mh.datenfarbe(diagramm.reihen[balken.reihe].farbe),
        deckkraft: balken.deckkraft)
    }
  }

  private func kurvenMarken() -> [MhKurvenMarke] {
    VerlaufMass.kurvenpunkte(diagramm, anzahl: achse.count).enumerated().map { nummer, punkt in
      MhKurvenMarke(
        id: nummer,
        x: Double(punkt.index),
        y: punkt.wert,
        serie: String(punkt.abschnitt),
        farbe: Mh.datenfarbe(diagramm.reihen[punkt.reihe].farbe))
    }
  }

  /// Achsenbeschriftungen ausdünnen, bis sie nebeneinander passen.
  private func labelStellen(plotBreite: CGFloat) -> [Int] {
    let laengstes = achse.map { $0.label.count }.max() ?? 0
    let platzJeLabel = max(28, Double(laengstes) * Double(schrift) * 0.6 + 12)
    let schritt = VerlaufMass.labelSchritt(
      anzahl: achse.count, breite: Double(plotBreite), platzJeLabel: platzJeLabel)
    return VerlaufMass.labelStellen(anzahl: achse.count, schritt: schritt)
  }

  /// Geschätzte Breite einer Achsenbeschriftung.
  private func labelBreite(_ index: Int) -> CGFloat {
    CGFloat(achse[index].label.count) * schrift * 0.6
  }

  /// Ort einer Beschriftung auf der x-Achse: mittig unter ihrem Bündel. Am
  /// rechten Rand rückt sie so weit nach links, dass sie höchstens in den
  /// Seitenrand ragt und nicht abgeschnitten wird (große Schrift, „KW 49“).
  private func labelOrt(_ index: Int, platz: CGFloat, plotBreite: CGFloat) -> Double {
    let breite = labelBreite(index)
    let mitte = (CGFloat(index) + 0.5) * platz
    let zuWeit = max(0, mitte + breite / 2 - (plotBreite + Mh.rand - 4))
    return Double((mitte - zuWeit) / max(platz, 1)) - 0.5
  }

  /// Stellen und Orte der Beschriftungen, von rechts her gesetzt: Die
  /// neueste bleibt immer; eine ältere entfällt, wenn sie die rechts von ihr
  /// stehende berühren würde.
  private func achsenLabels(platz: CGFloat, plotBreite: CGFloat) -> (stellen: [Int], orte: [Double]) {
    var stellen: [Int] = []
    var orte: [Double] = []
    var grenze = CGFloat.infinity
    for index in labelStellen(plotBreite: plotBreite).reversed() {
      let breite = labelBreite(index)
      let ort = labelOrt(index, platz: platz, plotBreite: plotBreite)
      let mitte = CGFloat(ort + 0.5) * platz
      guard mitte + breite / 2 + 6 <= grenze else { continue }
      stellen.insert(index, at: 0)
      orte.insert(ort, at: 0)
      grenze = mitte - breite / 2
    }
    return (stellen, orte)
  }

  private func achsenLabel(_ stellen: [Int], _ nummer: Int) -> String {
    guard stellen.indices.contains(nummer), achse.indices.contains(stellen[nummer]) else {
      return ""
    }
    return achse[stellen[nummer]].label
  }

  // MARK: Antippen

  private func waehle(x: CGFloat, proxy: ChartProxy) {
    guard !achse.isEmpty, let wert = proxy.value(atX: x, as: Double.self),
      wert >= -0.5, wert <= Double(achse.count) - 0.5
    else {
      auswahl = nil
      return
    }
    let index = min(max(Int(wert.rounded()), 0), achse.count - 1)
    auswahl = gewaehlt == index ? nil : index
  }

  private func tipp(_ index: Int) -> MhDiagrammTipp {
    let buendel = achse[index]
    let zeilen = diagramm.reihen.map { reihe in
      MhTippZeile(
        name: reihe.name,
        farbe: Mh.datenfarbe(reihe.farbe),
        wert: VerlaufMass.zahl(VerlaufMass.wertAn(reihe, index), einheit: diagramm.einheit))
    }
    var gesamt: String?
    if istBalken, diagramm.gestapelt, diagramm.reihen.count > 1 {
      gesamt = VerlaufMass.zahl(
        VerlaufMass.summe(diagramm, index: index), einheit: diagramm.einheit)
    }
    return MhDiagrammTipp(
      titel: buendel.lang + (buendel.teilweise ? " (läuft noch)" : ""),
      zeilen: zeilen, gesamt: gesamt)
  }

  // MARK: Sprachausgabe

  private var beschreibung: String {
    var text = "\(diagramm.titel), \(istBalken ? "Balkendiagramm" : "Kurve")"
    if let erstes = achse.first, let letztes = achse.last {
      text += " mit \(achse.count) Werten von \(erstes.lang) bis \(letztes.lang)"
    }
    let namen = diagramm.reihen.map(\.name).filter { !$0.isEmpty }
    if namen.count > 1 { text += ". Reihen: " + namen.joined(separator: ", ") }
    return text + ". Die Werte stehen in der Tabelle darunter."
  }

  /// Ansage zum gewählten Bündel („Montag, 30.11.2026: Urin 3, …“).
  private var ansage: String {
    guard let index = gewaehlt else { return "" }
    let werte = diagramm.reihen.map { reihe in
      reihe.name + " "
        + VerlaufMass.zahl(VerlaufMass.wertAn(reihe, index), einheit: diagramm.einheit)
    }
    return achse[index].lang + ": " + werte.joined(separator: ", ")
  }
}

// MARK: - Zeitgetreue Kurve

private struct MhZeitMarke: Identifiable {
  let id: Int
  let reihe: Int
  let x: Double
  let y: Double
  let t: String
  let farbe: Color
}

/// Messwerte auf einer x-Achse, die der echten Zeit zwischen `von` und `bis`
/// entspricht. Der Wertebereich beginnt nicht bei 0, sondern umschließt die
/// Messwerte. Antippen eines Punktes zeigt Datum und Wert.
struct MhZeitDiagramm: View {
  let diagramm: VerlaufDiagramm
  let von: String
  let bis: String

  @State private var auswahl: Int?
  @ScaledMetric(relativeTo: .caption2) private var schrift: CGFloat = 11
  @ScaledMetric(relativeTo: .caption2) private var hoehe: CGFloat = 200
  @ScaledMetric(relativeTo: .footnote) private var tippBreite: CGFloat = 260

  var body: some View {
    GeometryReader { geo in
      zeichnung(breite: geo.size.width)
    }
    .frame(height: min(hoehe, 300))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(beschreibung)
    .accessibilityIdentifier("diagramm-\(diagramm.id)")
  }

  /// Alle Messpunkte mit lesbarem Zeitpunkt.
  private var marken: [MhZeitMarke] {
    var liste: [MhZeitMarke] = []
    for (nummer, reihe) in diagramm.reihen.enumerated() {
      for punkt in reihe.punkte {
        guard let x = VerlaufMass.zeitwert(punkt.t), punkt.w.isFinite else { continue }
        liste.append(
          MhZeitMarke(
            id: liste.count, reihe: nummer, x: x, y: punkt.w, t: punkt.t,
            farbe: Mh.datenfarbe(reihe.farbe)))
      }
    }
    return liste
  }

  private func zeichnung(breite: CGFloat) -> some View {
    let marken = self.marken
    var werte: [Double?] = marken.map { $0.y }
    if let linie = diagramm.linie { werte.append(linie.wert) }
    let bereich = VerlaufMass.bereich(werte)
    let zeit = VerlaufMass.zeitbereich(von: von, bis: bis, zeiten: marken.map(\.x))
    let markiert = marken.first { $0.id == auswahl }
    // Anfang, Mitte und Ende des Zeitraums; bei wenig Platz (große Schrift)
    // nur Anfang und Ende, damit sich die Daten nicht überdecken.
    let datumBreite: CGFloat = 8 * schrift * 0.6
    let dreiPassen: Bool = 3 * datumBreite + 24 <= breite - 30
    let zeitMitte: Double = (zeit.min + zeit.max) / 2
    let achsenWerte: [Double] =
      dreiPassen ? [zeit.min, zeitMitte, zeit.max] : [zeit.min, zeit.max]
    let letztes = achsenWerte.count - 1

    return Chart {
      auswahlMarke(markiert)
      kurvenInhalt(marken)
      hilfslinie(in: bereich)
    }
    .chartXScale(
      domain: zeit.min...zeit.max, range: .plotDimension(startPadding: 6, endPadding: 6)
    )
    .chartYScale(domain: bereich.min...bereich.max)
    .chartXAxis {
      AxisMarks(values: achsenWerte) { wert in
        AxisValueLabel(anchor: anker(wert.index, letztes: letztes), collisionResolution: .disabled) {
          Text(VerlaufMass.datumKurz(wert.as(Double.self) ?? zeit.min))
            .font(MhDiagrammStil.achse)
            .monospacedDigit()
            .foregroundStyle(Mh.textSecondary)
        }
      }
    }
    .chartYAxis {
      AxisMarks(position: .leading, values: bereich.schritte) { wert in
        AxisGridLine(stroke: MhDiagrammStil.gitter)
          .foregroundStyle(Mh.border)
        AxisValueLabel {
          Text(VerlaufMass.zahl(wert.as(Double.self)))
            .font(MhDiagrammStil.achse)
            .monospacedDigit()
            .foregroundStyle(Mh.textSecondary)
        }
      }
    }
    .chartLegend(.hidden)
    .chartOverlay { proxy in
      GeometryReader { geo in
        let plot = geo[proxy.plotAreaFrame]
        ZStack(alignment: .topLeading) {
          Rectangle()
            .fill(Color.clear)
            .contentShape(Rectangle())
            .gesture(
              SpatialTapGesture().onEnded { tipp in
                waehle(tipp.location, plot: plot, proxy: proxy, marken: marken)
              })
          if let markiert, let x = proxy.position(forX: markiert.x) {
            MhTippLage(mitte: plot.minX + x, linkeKante: plot.minX, hoechstBreite: tippBreite) {
              tipp(markiert)
            }
            .allowsHitTesting(false)
          }
        }
      }
    }
  }

  /// Anfang linksbündig, Mitte mittig, Ende rechtsbündig.
  private func anker(_ index: Int, letztes: Int) -> UnitPoint {
    if index <= 0 { return .topLeading }
    return index >= letztes ? .topTrailing : .top
  }

  @ChartContentBuilder
  private func auswahlMarke(_ marke: MhZeitMarke?) -> some ChartContent {
    if let marke {
      PointMark(x: .value("Zeit", marke.x), y: .value("Wert", marke.y))
        .symbol {
          Circle()
            .fill(Mh.textStrong.opacity(0.06))
            .frame(width: 28, height: 28)
        }
    }
  }

  @ChartContentBuilder
  private func kurvenInhalt(_ marken: [MhZeitMarke]) -> some ChartContent {
    ForEach(marken) { marke in
      LineMark(
        x: .value("Zeit", marke.x),
        y: .value("Wert", marke.y),
        series: .value("Reihe", String(marke.reihe))
      )
      .lineStyle(MhDiagrammStil.kurve)
      .foregroundStyle(marke.farbe)
    }
    ForEach(marken) { marke in
      PointMark(x: .value("Zeit", marke.x), y: .value("Wert", marke.y))
        .symbol { MhDiagrammPunkt(farbe: marke.farbe, durchmesser: 9) }
    }
  }

  @ChartContentBuilder
  private func hilfslinie(in bereich: VerlaufBereich) -> some ChartContent {
    if let linie = diagramm.linie, linie.wert >= bereich.min, linie.wert <= bereich.max {
      RuleMark(y: .value("Hilfslinie", linie.wert))
        .lineStyle(MhDiagrammStil.hilfslinie)
        .foregroundStyle(Mh.textTertiary)
        .annotation(position: .top, alignment: .trailing, spacing: 2) {
          MhLinienName(name: linie.name)
        }
    }
  }

  /// Wählt den Punkt, der dem Tipp am nächsten liegt (höchstens 24 pt weit).
  private func waehle(_ ort: CGPoint, plot: CGRect, proxy: ChartProxy, marken: [MhZeitMarke]) {
    var naechste: Int?
    var abstand: CGFloat = 24
    for marke in marken {
      guard let x = proxy.position(forX: marke.x), let y = proxy.position(forY: marke.y)
      else { continue }
      let weite = hypot(plot.minX + x - ort.x, plot.minY + y - ort.y)
      if weite <= abstand {
        abstand = weite
        naechste = marke.id
      }
    }
    auswahl = naechste == auswahl ? nil : naechste
  }

  private func tipp(_ marke: MhZeitMarke) -> MhDiagrammTipp {
    let reihe = diagramm.reihen[marke.reihe]
    return MhDiagrammTipp(
      titel: VerlaufMass.datumText(marke.t),
      zeilen: [
        MhTippZeile(
          name: reihe.name, farbe: marke.farbe,
          wert: VerlaufMass.zahl(marke.y, einheit: diagramm.einheit))
      ])
  }

  private var beschreibung: String {
    let anzahl = diagramm.reihen.reduce(0) { $0 + $1.punkte.count }
    return "\(diagramm.titel), Kurve mit \(anzahl) Messwerten. "
      + "Die Werte stehen in der Tabelle darunter."
  }
}

// MARK: - Ring

private struct MhRingBogen: Identifiable {
  let id: Int
  let start: CGFloat
  let ende: CGFloat
  let farbe: Color
}

/// Anteile als Ring mit der Summe in der Mitte; daneben die Legende mit Wert
/// und Prozent – bei großer Schrift oder langen Namen darunter.
struct MhRingDiagramm: View {
  let diagramm: VerlaufDiagramm

  @Environment(\.dynamicTypeSize) private var typoGroesse
  @ScaledMetric(relativeTo: .title3) private var groesse: CGFloat = 132

  private var durchmesser: CGFloat { min(groesse, 180) }
  /// Verhältnis wie im Web: außen 92, innen 60.
  private var dicke: CGFloat { durchmesser * 32 / 184 }
  private var summe: Double { VerlaufMass.ringSumme(diagramm.segmente) }

  var body: some View {
    if typoGroesse.isAccessibilitySize || VerlaufMass.ringLegendeDarunter(diagramm.segmente) {
      VStack(alignment: .leading, spacing: Mh.abstand4) {
        ring
        legende
      }
    } else {
      HStack(alignment: .center, spacing: Mh.abstand5) {
        ring
        legende
      }
    }
  }

  private var boegen: [MhRingBogen] {
    let anteile = VerlaufMass.ringBoegen(diagramm.segmente.map(\.wert))
    // 2 pt Fuge zwischen den Segmenten, als Anteil am Umfang der Ringmitte.
    let umfang = Double.pi * Double(durchmesser - dicke)
    let fuge = anteile.count > 1 && umfang > 0 ? 2 / umfang : 0
    return anteile.enumerated().map { nummer, bogen in
      let schmal = bogen.ende - bogen.start <= fuge
      return MhRingBogen(
        id: nummer,
        start: CGFloat(schmal ? bogen.start : bogen.start + fuge / 2),
        ende: CGFloat(schmal ? bogen.ende : bogen.ende - fuge / 2),
        farbe: Mh.datenfarbe(diagramm.segmente[nummer].farbe))
    }
  }

  private var ring: some View {
    let summeText = VerlaufMass.zahl(summe)
    return ZStack {
      ForEach(boegen) { bogen in
        Circle()
          .inset(by: dicke / 2)
          .trim(from: bogen.start, to: bogen.ende)
          .stroke(bogen.farbe, style: StrokeStyle(lineWidth: dicke, lineCap: .butt))
          .rotationEffect(.degrees(-90))
      }
      VStack(spacing: 0) {
        Text(summeText)
          .font(
            .custom(
              MhSchrift.regular, fixedSize: durchmesser * (summeText.count > 5 ? 0.11 : 0.165))
          )
          .monospacedDigit()
          .foregroundStyle(Mh.textStrong)
          .lineLimit(1)
          .minimumScaleFactor(0.6)
        Text(diagramm.einheit.isEmpty ? "gesamt" : diagramm.einheit)
          .font(.custom(MhSchrift.regular, fixedSize: max(10, durchmesser * 0.075)))
          .foregroundStyle(Mh.textSecondary)
          .lineLimit(1)
      }
      .frame(width: max(0, durchmesser - 2 * dicke - 8))
    }
    .frame(width: durchmesser, height: durchmesser)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(beschreibung)
    .accessibilityIdentifier("diagramm-\(diagramm.id)")
  }

  private var legende: some View {
    Grid(alignment: .leading, horizontalSpacing: Mh.abstand2, verticalSpacing: Mh.abstand2) {
      ForEach(Array(diagramm.segmente.enumerated()), id: \.offset) { _, segment in
        GridRow {
          MhPunkt(farbe: Mh.datenfarbe(segment.farbe))
          Text(segment.name)
            .foregroundStyle(Mh.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
          Text(anteilText(segment))
            .monospacedDigit()
            .foregroundStyle(Mh.textStrong)
            .lineLimit(1)
            .fixedSize()
            .gridColumnAlignment(.trailing)
        }
      }
    }
    .font(MhDiagrammStil.klein)
  }

  /// „129 · 68 %“ – der Prozentanteil entsteht hier aus den Werten.
  private func anteilText(_ segment: VerlaufSegment) -> String {
    VerlaufMass.zahl(segment.wert, einheit: diagramm.einheit) + " · "
      + VerlaufMass.zahl(Double(VerlaufMass.prozent(segment.wert, von: summe)), einheit: "%")
  }

  private var beschreibung: String {
    let teile = diagramm.segmente.map {
      $0.name + " " + VerlaufMass.zahl($0.wert, einheit: diagramm.einheit)
    }
    return diagramm.titel + ": " + teile.joined(separator: ", ")
  }
}

// MARK: - Legende

/// Legende unter Balken und Kurven: Punkt und Name je Reihe; bei
/// hervorgehobenen Balken zusätzlich „sonst“ (zurückgenommen); die Hilfslinie
/// mit Namen und Wert.
struct MhDiagrammLegende: View {
  let diagramm: VerlaufDiagramm

  /// Eine einzelne Reihe ohne Hilfslinie erklärt sich über den Titel.
  static func noetig(_ diagramm: VerlaufDiagramm) -> Bool {
    diagramm.reihen.count > 1 || diagramm.linie != nil
      || diagramm.reihen.first?.hervorhebenName != nil
  }

  var body: some View {
    MhFluss(spalt: Mh.abstand4, zeilenSpalt: 6) {
      ForEach(Array(diagramm.reihen.enumerated()), id: \.offset) { _, reihe in
        eintrag(reihe.hervorhebenName ?? reihe.name, farbe: Mh.datenfarbe(reihe.farbe))
        if reihe.hervorhebenName != nil {
          eintrag("sonst", farbe: Mh.datenfarbe(reihe.farbe), deckkraft: 0.45)
        }
      }
      if let linie = diagramm.linie {
        HStack(spacing: 6) {
          MhWaagerechte()
            .stroke(Mh.textTertiary, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            .frame(width: 14, height: 1)
            .accessibilityHidden(true)
          Text(VerlaufMass.linienName(linie, einheit: diagramm.einheit))
        }
      }
    }
    .font(MhDiagrammStil.klein)
    .foregroundStyle(Mh.textSecondary)
  }

  private func eintrag(_ name: String, farbe: Color, deckkraft: Double = 1) -> some View {
    HStack(spacing: 6) {
      MhPunkt(farbe: farbe).opacity(deckkraft)
      Text(name)
    }
  }
}

private struct MhWaagerechte: Shape {
  func path(in rect: CGRect) -> Path {
    var pfad = Path()
    pfad.move(to: CGPoint(x: rect.minX, y: rect.midY))
    pfad.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
    return pfad
  }
}

/// Reiht Einträge nebeneinander und bricht in die nächste Zeile um
/// (`flex-wrap`); ein zu langer Eintrag bricht in sich um.
struct MhFluss: Layout {
  var spalt: CGFloat = Mh.abstand4
  var zeilenSpalt: CGFloat = 6

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    anordnung(breite: proposal.width ?? .infinity, subviews: subviews).groesse
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    let rahmen = anordnung(breite: bounds.width, subviews: subviews).rahmen
    for (index, feld) in rahmen.enumerated() {
      subviews[index].place(
        at: CGPoint(x: bounds.minX + feld.minX, y: bounds.minY + feld.minY),
        anchor: .topLeading,
        proposal: ProposedViewSize(feld.size))
    }
  }

  private func anordnung(breite: CGFloat, subviews: Subviews) -> (rahmen: [CGRect], groesse: CGSize) {
    var rahmen: [CGRect] = []
    var x: CGFloat = 0
    var y: CGFloat = 0
    var zeilenHoehe: CGFloat = 0
    var gesamtBreite: CGFloat = 0
    for subview in subviews {
      let groesse = subview.sizeThatFits(
        ProposedViewSize(width: breite.isFinite ? breite : nil, height: nil))
      if x > 0, x + groesse.width > breite {
        x = 0
        y += zeilenHoehe + zeilenSpalt
        zeilenHoehe = 0
      }
      rahmen.append(CGRect(origin: CGPoint(x: x, y: y), size: groesse))
      gesamtBreite = max(gesamtBreite, x + groesse.width)
      x += groesse.width + spalt
      zeilenHoehe = max(zeilenHoehe, groesse.height)
    }
    return (rahmen, CGSize(width: gesamtBreite, height: y + zeilenHoehe))
  }
}

// MARK: - Werte als Tabelle

/// Die Werte eines Diagramms als lesbare Alternative. Bis zu drei
/// Wertespalten als Tabelle; bei mehr Spalten oder großer Schrift stehen die
/// Werte je Zeile untereinander.
struct MhWertetabelle: View {
  let tabelle: VerlaufTabelle

  @Environment(\.dynamicTypeSize) private var typoGroesse

  private static let kopf = Font.custom(MhSchrift.medium, size: 14, relativeTo: .subheadline)
  private static let zelle = Font.custom(MhSchrift.regular, size: 14, relativeTo: .subheadline)

  var body: some View {
    if tabelle.spalten.count > 4 || typoGroesse.isAccessibilitySize {
      gestapelt
    } else {
      raster
    }
  }

  private var raster: some View {
    Grid(alignment: .trailing, horizontalSpacing: Mh.abstand3, verticalSpacing: 0) {
      GridRow {
        ForEach(Array(tabelle.spalten.enumerated()), id: \.offset) { spalte, name in
          zellText(name, spalte: spalte)
            .font(MhWertetabelle.kopf)
            .foregroundStyle(Mh.textSecondary)
        }
      }
      MhTrennlinie()
      ForEach(Array(tabelle.zeilen.enumerated()), id: \.offset) { _, zeile in
        GridRow {
          ForEach(Array(zeile.enumerated()), id: \.offset) { spalte, text in
            zellText(text, spalte: spalte)
              .font(MhWertetabelle.zelle)
              .monospacedDigit()
              .foregroundStyle(spalte == 0 ? Mh.text : Mh.textStrong)
          }
        }
        MhTrennlinie()
      }
    }
  }

  /// Erste Spalte linksbündig und umbrechend, Wertespalten rechtsbündig.
  @ViewBuilder
  private func zellText(_ text: String, spalte: Int) -> some View {
    if spalte == 0 {
      Text(text)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
        .gridColumnAlignment(.leading)
    } else {
      Text(text)
        .lineLimit(1)
        .fixedSize()
        .padding(.vertical, 6)
    }
  }

  private var gestapelt: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(Array(tabelle.zeilen.enumerated()), id: \.offset) { _, zeile in
        VStack(alignment: .leading, spacing: 2) {
          if let titel = zeile.first {
            Text(titel)
              .font(MhWertetabelle.kopf)
              .foregroundStyle(Mh.textStrong)
          }
          ForEach(Array(zeile.enumerated().dropFirst()), id: \.offset) { spalte, text in
            HStack(alignment: .firstTextBaseline, spacing: Mh.abstand3) {
              Text(tabelle.spalten.indices.contains(spalte) ? tabelle.spalten[spalte] : "")
                .foregroundStyle(Mh.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
              Text(text)
                .monospacedDigit()
                .foregroundStyle(Mh.textStrong)
            }
            .font(MhWertetabelle.zelle)
          }
        }
        .padding(.vertical, Mh.abstand2)
        .accessibilityElement(children: .combine)
        MhTrennlinie()
      }
    }
  }
}
