import Combine
import Foundation
import SwiftUI

struct HomeView: View {
  @StateObject private var model = HomeViewModel()
  @StateObject private var verlauf = VerlaufModell()
  @Environment(\.scenePhase) private var szenenPhase
  @Environment(\.accessibilityReduceMotion) private var wenigerBewegung

  @State private var zeigeEinstellungen = false
  @State private var zeigeUndoNachfrage = false
  /// 0 = Eintragen, 1 = Verlauf (Diagramme).
  @State private var ansicht = 0

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        // Kopf in jedem Zustand, damit die Einstellungen auch bei einem
        // Ladefehler erreichbar bleiben.
        MhKopf("Wickel-Tracker") {
          MhSymbolButton("MhRefresh", beschreibung: "Aktualisieren") {
            aktualisieren()
          }
          MhSymbolButton("MhSliders", beschreibung: "Einstellungen") {
            zeigeEinstellungen = true
          }
          .accessibilityIdentifier("einstellungen")
        }
        // Wie im Web: unter dem Titel zwischen Eintragen und Verlauf wechseln.
        MhSegmente(optionen: ["Eintragen", "Verlauf"], gewaehlt: $ansicht)
          .frame(maxWidth: 360)
          .padding(.bottom, Mh.abstand6)
        if ansicht == 0 {
          // Offline-Hinweis über dem Inhalt: man kann weiterarbeiten, der
          // Stand ist aber noch nicht beim Server.
          if model.offlineGrund != nil || model.ausstehend > 0 {
            OfflineHinweis(grund: model.offlineGrund, ausstehend: model.ausstehend)
              .padding(.bottom, Mh.abstand4)
          }
          inhalt
        } else {
          // Das Laden hängt an der offenen Ansicht, nicht am Tipp auf den
          // Schalter: Sie lädt beim Erscheinen frisch und verwirft ihren
          // Stand beim Schließen – ein neuer Eintrag zählt danach sicher mit.
          MhVerlaufAnsicht(
            zustand: verlauf.zustand, zeitraeume: VerlaufModell.zeitraeume,
            zeitraum: $verlauf.zeitraum, onErneut: verlauf.laden
          )
          .task { verlauf.laden() }
          .onDisappear { verlauf.verwerfen() }
        }
      }
      .padding(.horizontal, Mh.rand)
      .padding(.top, Mh.abstand2)
      .padding(.bottom, Mh.abstand12)
      .frame(maxWidth: 640)
      .frame(maxWidth: .infinity)
    }
    .refreshable { aktualisieren() }
    .background(Mh.bg.ignoresSafeArea())
    // Grund unter der Statusleiste: gescrollter Inhalt verschwindet darunter.
    .safeAreaInset(edge: .top, spacing: 0) {
      Color.clear.frame(height: 0).background(Mh.bg, ignoresSafeAreaEdges: .top)
    }
    .overlay(alignment: .bottom) {
      if let rueckmeldung = model.rueckmeldung {
        MhToast(text: rueckmeldung.text)
          .id(rueckmeldung.id)
          .transition(
            wenigerBewegung
              ? AnyTransition.opacity
              : AnyTransition.move(edge: .bottom).combined(with: .opacity))
          .onTapGesture { model.rueckmeldung = nil }
      }
    }
    .animation(.easeOut(duration: 0.2), value: model.rueckmeldung)
    .task(id: model.rueckmeldung) {
      guard model.rueckmeldung != nil else { return }
      try? await Task.sleep(nanoseconds: 2_500_000_000)
      if !Task.isCancelled { model.rueckmeldung = nil }
    }
    .sheet(isPresented: $zeigeEinstellungen, onDismiss: datenquelleNeuAufbauen) {
      SettingsView()
    }
    .alert("Letzten Eintrag löschen?", isPresented: $zeigeUndoNachfrage) {
      Button("Abbrechen", role: .cancel) {}
      Button("Löschen", role: .destructive) { model.letztenRueckgaengig() }
    } message: {
      Text("Der zuletzt angelegte Wickel-Eintrag wird entfernt.")
    }
    .alert(
      "Hinweis",
      isPresented: .init(get: { model.meldung != nil }, set: { if !$0 { model.meldung = nil } })
    ) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(model.meldung ?? "")
    }
    .task { model.aktualisieren() }
    // Rückkehr aus dem Hintergrund: nachladen und dabei die Warteschlange
    // abarbeiten – zwischendurch kann die Verbindung wiedergekommen sein,
    // ohne dass die Wache lief.
    .onChange(of: szenenPhase) { neu in
      if neu == .active {
        model.aktualisieren()
        if ansicht == 1 { verlauf.laden() }
      }
    }
    // Einträge von der Apple Watch ändern die Zahlen auch, während der
    // Verlauf offen ist.
    .onReceive(
      NotificationCenter.default.publisher(for: .wickelWatchAenderung)
        .receive(on: DispatchQueue.main)
    ) { _ in
      if ansicht == 1 { verlauf.laden() }
    }
  }

  /// Lädt die sichtbare Ansicht neu.
  private func aktualisieren() {
    if ansicht == 1 {
      verlauf.laden()
    } else {
      model.aktualisieren()
    }
  }

  /// Nach dem Schließen der Einstellungen gilt womöglich ein anderer Zugang.
  private func datenquelleNeuAufbauen() {
    model.datenquelleNeuAufbauen()
    verlauf.datenquelleNeuAufbauen()
    if ansicht == 1 { verlauf.laden() }
  }

  // MARK: - Inhalt

  @ViewBuilder
  private var inhalt: some View {
    if model.laedt && model.stats == nil && model.fehler == nil {
      MhLaden()
    } else if let fehler = model.fehler {
      FehlerAnsicht(meldung: fehler) { model.aktualisieren() }
    } else {
      // Sind beide Funktionen an, stehen beide Flächen untereinander; „Ja“
      // bei der einen stellt die andere auf „Nein“ (HomeViewModel.merkmal).
      if model.stoffwindelEnabled || model.toepfchenEnabled {
        VStack(spacing: 0) {
          if model.stoffwindelEnabled {
            merkmalSchalter(
              "Stoffwindel", symbol: "MhDiaper", kennung: "schalter-stoffwindel",
              an: $model.stoffwindelActive)
          }
          if model.toepfchenEnabled {
            merkmalSchalter(
              "Töpfchen", symbol: "MhPotty", kennung: "schalter-toepfchen",
              an: $model.toepfchenActive)
          }
        }
        .padding(.bottom, Mh.abstand3)
      }
      VStack(spacing: Mh.abstand2) {
        ForEach(WickelType.anzeigeReihenfolge) { typ in
          WickelEintragZeile(typ: typ) { model.anlegen(typ) }
        }
      }
      rueckgaengig
      if let stats = model.stats {
        LetzterEintrag(
          last: stats.last, stoffwindelEnabled: model.stoffwindelEnabled,
          toepfchenEnabled: model.toepfchenEnabled)
        statistik(stats)
      }
    }
  }

  /// Umschaltfläche einer eingeschalteten Funktion (Stoffwindel, Töpfchen):
  /// gilt für die folgenden Einträge, bis man sie zurückstellt.
  private func merkmalSchalter(
    _ titel: String, symbol: String, kennung: String, an: Binding<Bool>
  ) -> some View {
    Toggle(isOn: an) {
      HStack(spacing: Mh.abstand3) {
        MhSymbol(symbol).foregroundStyle(Mh.textSecondary)
        Text(titel).mhText(.label).foregroundStyle(Mh.textStrong)
      }
    }
    .tint(Mh.primary)
    .frame(minHeight: Mh.touch)
    .accessibilityIdentifier(kennung)
  }

  private var rueckgaengig: some View {
    HStack(spacing: Mh.abstand3) {
      Text("Letzten Eintrag zurücknehmen")
        .mhText(.small)
        .foregroundStyle(Mh.textSecondary)
      Spacer(minLength: 0)
      Button {
        zeigeUndoNachfrage = true
      } label: {
        MhButtonInhalt("Rückgängig", symbol: "MhUndo", symbolGroesse: Mh.symbolKlein)
      }
      .buttonStyle(.mhLoeschen)
    }
    .padding(.top, Mh.abstand2)
    .padding(.leading, 2)
  }

  private func statistik(_ stats: WickelStats) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      periodenBlock("Heute", stats.today)
      periodenBlock("Letzte 7 Tage", stats.week)
      periodenBlock("Letzte 21 Tage", stats.threeWeeks)
      periodenBlock("Letzte 30 Tage", stats.month)
    }
  }

  private func periodenBlock(_ titel: String, _ periode: PeriodStats) -> some View {
    PeriodenBlock(
      titel: titel, periode: periode, stoffwindelEnabled: model.stoffwindelEnabled,
      toepfchenEnabled: model.toepfchenEnabled)
  }
}

// MARK: - Letzter Eintrag

/// Zwischen zwei Haarlinien: oben Bezeichnung und Zeit, darunter der Typ
/// mit Punkt. Reicht die Breite nicht (große Schrift), stapelt sich alles.
private struct LetzterEintrag: View {
  let last: LastEntry
  let stoffwindelEnabled: Bool
  let toepfchenEnabled: Bool

  var body: some View {
    VStack(spacing: 0) {
      MhTrennlinie()
      VStack(alignment: .leading, spacing: Mh.abstand1) {
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .firstTextBaseline, spacing: Mh.abstand3) {
            bezeichnung
            Spacer(minLength: 0)
            zeit
          }
          VStack(alignment: .leading, spacing: 2) {
            bezeichnung
            zeit
          }
        }
        if let typ = last.type {
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
              typZeile(typ)
              marke
            }
            VStack(alignment: .leading, spacing: Mh.abstand1) {
              typZeile(typ)
              marke
            }
          }
        } else {
          Text("Noch kein Eintrag").mhText(.body).foregroundStyle(Mh.textSecondary)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.vertical, Mh.abstand4)
      .accessibilityElement(children: .combine)
      MhTrennlinie()
    }
    .padding(.top, Mh.abstand6)
  }

  private var bezeichnung: some View {
    Text("Letzter Eintrag").mhText(.label).foregroundStyle(Mh.textSecondary)
  }

  /// „vor 42 Min. · 11:58 Uhr“; läuft weiter, ohne neu zu laden.
  @ViewBuilder
  private var zeit: some View {
    if last.type != nil, let zeitpunkt = last.time {
      TimelineView(.periodic(from: .now, by: 30)) { kontext in
        Text("\(zeitpunkt.relativ(bis: kontext.date)) · \(zeitpunkt.zeitpunktLabel)")
          .mhText(.small)
          .monospacedDigit()
          .foregroundStyle(Mh.textSecondary)
      }
    }
  }

  private func typZeile(_ typ: WickelType) -> some View {
    HStack(spacing: 10) {
      WickelPunkt(typ: typ)
      Text(typ.label)
        .font(.custom(MhSchrift.medium, size: 16, relativeTo: .body))
        .foregroundStyle(Mh.textStrong)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  @ViewBuilder
  private var marke: some View {
    // Ein Eintrag trägt höchstens eines der beiden Merkmale.
    if toepfchenEnabled && last.toepfchen {
      MhMarke("Töpfchen").fixedSize()
    } else if stoffwindelEnabled && last.stoffwindel {
      MhMarke("Stoffwindel").fixedSize()
    }
  }
}

// MARK: - Statistik

private struct PeriodenBlock: View {
  let titel: String
  let periode: PeriodStats
  let stoffwindelEnabled: Bool
  let toepfchenEnabled: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      MhGruppenLabel(titel, rechts: periode.total == 1 ? "1 Eintrag" : "\(periode.total) Einträge")
        .padding(.top, Mh.abstand2)
      ForEach(WickelType.anzeigeReihenfolge) { typ in
        WickelStatZeile(
          typ: typ, label: typ.label, prozent: periode.pctOf(typ), farbe: typ.balkenFarbe)
      }
      if stoffwindelEnabled {
        WickelStatZeile(
          typ: nil, label: "Stoffwindel", prozent: periode.stoffwindelPct,
          farbe: Mh.textTertiary)
      }
      if toepfchenEnabled {
        WickelStatZeile(
          typ: nil, label: "Töpfchen", prozent: periode.toepfchenPct,
          farbe: Mh.textTertiary)
      }
    }
  }
}

// MARK: - Fehleransicht

private struct FehlerAnsicht: View {
  let meldung: String
  let onErneut: () -> Void

  var body: some View {
    VStack(spacing: Mh.abstand4) {
      MhSymbol("MhAlert", groesse: 32).foregroundStyle(Mh.danger)
      Text(meldung)
        .mhText(.body)
        .foregroundStyle(Mh.text)
        .multilineTextAlignment(.center)
      Button {
        onErneut()
      } label: {
        MhButtonInhalt("Erneut versuchen", symbol: "MhRefresh")
      }
      .buttonStyle(.mhHaupt)
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, Mh.abstand8)
  }
}

// MARK: - Offline-Hinweis

/// Hinweis über dem Inhalt: Verbindung weg, App weiter benutzbar.
private struct OfflineHinweis: View {
  /// Grund der abgebrochenen Verbindung; nil heisst „wieder online, aber es
  /// wartet noch etwas auf die Übertragung“.
  let grund: String?
  let ausstehend: Int

  var body: some View {
    MhHinweis(
      untertitel, titel: titel, art: .warnung,
      symbol: grund == nil ? "MhUpload" : "MhCloudOff")
  }

  private var titel: String {
    guard let grund else { return "Übertragung läuft" }
    return "Offline-Modus – \(grund)"
  }

  private var untertitel: String {
    guard ausstehend > 0 else {
      return "Angezeigt wird der zuletzt geladene Stand."
    }
    let was = ausstehend == 1 ? "Ein Eintrag wartet" : "\(ausstehend) Einträge warten"
    return "\(was) auf die Übertragung und geht raus, sobald die Verbindung steht."
  }
}
