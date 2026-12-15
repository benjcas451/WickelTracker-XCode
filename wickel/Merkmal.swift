import Foundation

/// Stand der beiden Umschaltflächen „Stoffwindel“ und „Töpfchen“ auf der
/// Startseite.
///
/// Ein Eintrag ist entweder Stoffwindel oder Töpfchen, nie beides: Wer die
/// eine Fläche auf „Ja“ stellt, stellt die andere auf „Nein“. Beide dürfen
/// auf „Nein“ stehen. Ein „Ja“ bleibt stehen, bis man es zurückstellt – es
/// gilt also für alle folgenden Einträge, nicht nur für den nächsten.
struct Merkmalwahl: Equatable {

  private(set) var stoffwindel = false
  private(set) var toepfchen = false

  /// Beide Flächen auf „Nein“.
  init() {}

  func mitStoffwindel(_ ja: Bool) -> Merkmalwahl {
    var neu = self
    neu.stoffwindel = ja
    if ja { neu.toepfchen = false }
    return neu
  }

  func mitToepfchen(_ ja: Bool) -> Merkmalwahl {
    var neu = self
    neu.toepfchen = ja
    if ja { neu.stoffwindel = false }
    return neu
  }

  /// Was ein Eintrag jetzt trägt. Eine ausgeschaltete Funktion zählt nicht,
  /// auch wenn ihre (dann unsichtbare) Fläche noch auf „Ja“ steht.
  func fuerEintrag(stoffwindelFunktion: Bool, toepfchenFunktion: Bool) -> Eintragsmerkmal {
    Eintragsmerkmal(
      stoffwindel: stoffwindelFunktion && stoffwindel,
      toepfchen: toepfchenFunktion && toepfchen)
  }
}

/// Die Merkmale eines einzelnen Eintrags, wie sie an die Datenquelle gehen.
struct Eintragsmerkmal: Equatable {
  let stoffwindel: Bool
  let toepfchen: Bool

  /// Anhang der Rückmeldung nach dem Eintragen („Urin eingetragen · Töpfchen“).
  var zusatz: String {
    if toepfchen { return " · Töpfchen" }
    return stoffwindel ? " · Stoffwindel" : ""
  }

  /// Meldung, wenn doch einmal beides gesetzt ankommt – derselbe Text, mit
  /// dem der Server einen solchen Eintrag ablehnt.
  static let fehlerBeides = "Ein Eintrag ist entweder Stoffwindel oder Töpfchen, nicht beides"
}
