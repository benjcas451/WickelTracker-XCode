#if DEBUG
  import Foundation

  /// Nur für die Bildschirmfotos der UI-Tests (Workflow „Bildschirmfotos“).
  ///
  /// Startet die App mit dem Argument `-MhBildschirmfotos 1`, ersetzt sie den
  /// Inhalt der lokalen Datenbank (Modus „Lokal (SQLite)“) durch erfundene
  /// Einträge der letzten 30 Tage. Ohne das Argument passiert nichts; in
  /// Release-Builds ist der Code gar nicht enthalten.
  enum Bildschirmfotos {

    static var aktiv: Bool {
      ProcessInfo.processInfo.arguments.contains("-MhBildschirmfotos")
    }

    /// Beim Start aufrufen, bevor die Oberfläche lädt. Wartet, bis die
    /// Testdaten geschrieben sind, damit das erste Bild sie schon zeigt.
    static func testdatenEinspielen() {
      guard aktiv else { return }
      let zeilen = erfundeneEintraege(jetzt: Date())
      let fertig = DispatchSemaphore(value: 0)
      Task.detached {
        try? await DemoService.shared.replaceAll(zeilen)
        fertig.signal()
      }
      _ = fertig.wait(timeout: .now() + 10)
    }

    /// Ansicht „Verlauf“: Zustände, die sich im lokalen Modus sonst nicht
    /// herstellen lassen. Der UI-Test reicht sie über die Umgebung herein:
    /// `MH_VERLAUF_ANTWORT` (erfundene JSON-Antwort nach Vertrag, z. B. der
    /// Leerzustand), `MH_VERLAUF_OHNE_VERBINDUNG` (Antwort als gespeicherter
    /// Stand) und `MH_VERLAUF_FEHLER` (keine Verbindung, nichts gespeichert).
    /// Ohne diese Variablen: nil – die App zeigt ihre Beispieldaten.
    static func verlaufZustand(zeitraum: String) -> VerlaufZustand? {
      guard aktiv else { return nil }
      let umgebung = ProcessInfo.processInfo.environment
      if umgebung["MH_VERLAUF_FEHLER"] != nil {
        return .fehler(VerlaufLader.ohneVerbindung)
      }
      let ohneVerbindung = umgebung["MH_VERLAUF_OHNE_VERBINDUNG"] != nil
      var antwort: VerlaufAntwort?
      if let text = umgebung["MH_VERLAUF_ANTWORT"] {
        antwort = try? VerlaufLeser.lesen(Data(text.utf8))
      } else if ohneVerbindung,
        case .daten(let beispiel, _, _) = VerlaufModell.beispiel(zeitraum: zeitraum)
      {
        antwort = beispiel
      }
      guard let antwort else { return nil }
      // Fester Zeitpunkt, damit die Bilder bei jedem Lauf gleich aussehen.
      let stand = Calendar.current.date(
        from: DateComponents(year: 2026, month: 12, day: 6, hour: 21, minute: 44))
      return .daten(antwort, stand: ohneVerbindung ? stand : nil, beispiel: false)
    }

    /// Etwa sieben Einträge am Tag, rückwärts ab „vor 42 Minuten“, nach
    /// festem Muster – jeder Lauf ergibt dieselbe Verteilung.
    static func erfundeneEintraege(jetzt: Date) -> [EntryRow] {
      let muster = [
        "beides", "urin", "urin", "urin", "beides", "urin",
        "urin", "stuhlgang", "urin", "urin", "beides", "urin",
      ]
      let grenze = jetzt.addingTimeInterval(-30 * 86_400)
      var zeit = jetzt.addingTimeInterval(-42 * 60)
      var zeilen: [EntryRow] = []
      var nummer = 0
      while zeit > grenze {
        zeilen.append(
          EntryRow(
            id: Int64(nummer + 1),
            type: muster[nummer % muster.count],
            time: IsoZeit.dbString(from: zeit),
            // Nie beides: Stoffwindel bei jedem dritten, Töpfchen bei jedem
            // sechsten Eintrag (versetzt).
            stoffwindel: nummer % 3 == 0 ? 1 : 0,
            toepfchen: nummer % 6 == 4 ? 1 : 0))
        zeit = zeit.addingTimeInterval(-(3 * 3_600 + 10 * 60 + Double(nummer % 5) * 600))
        nummer += 1
      }
      return zeilen
    }
  }
#endif
