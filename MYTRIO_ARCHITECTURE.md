# myTrio-Architektur

## Referenz und Branches

Die Entwicklungsbasis ist `ferschi000/Trio` auf `myTrio-dev` bei `d5f08ab83f8fb5ed26887f39c74aa2865f29b205`. Der gemeinsame Vorfahr mit dem offiziellen Haupt- und Entwicklungszweig ist `0b29cd53415e7f0e668677749cad8daf81c68c2f`. Dieser SHA ist der dereferenzierte Tag `nightscout/Trio:v1.0.2` und war beim Vergleich auch der offizielle `main`-Stand. Der offizielle Release-Endpunkt meldete `v1.0.2` als neuesten regulären Release.

| Branch | Zweck |
| --- | --- |
| `myTrio-upstream` | Unveränderter offizieller Release-Commit. Nur nach Tag- und SHA-Prüfung per Fast-Forward aktualisieren. |
| `myTrio-dev-architecture` | Vorbereitung dieses Umbaus auf Basis von `myTrio-dev`. |
| `myTrio-dev` | Integration geprüfter Upstream- und myTrio-Änderungen. |
| `myTrio` | Separat freizugebender produktiver Stand. |
| `myTrio-dev-mirror-backup` | Historische Sicherung. Kein Input für den Architekturbranch. |

## Bestandsaufnahme

Der kumulative Vergleich von `v1.0.2` mit dem ursprünglichen `myTrio-dev` umfasst 15 Pfade in 22 Fork-Commits.

| Pfad oder Gruppe | Kategorie und Befund |
| --- | --- |
| `Trio/Resources/Assets.xcassets/AccentColor.colorset/Contents.json`, `Colors/{Background_DarkBlue,Background_DarkerDarkBlue,TabBar}.colorset/Contents.json` | Darstellung. Vier bronzefarbene Palettenänderungen. Der ursprünglich globale Akzent kann sich auch auf Warn-UI auswirken. |
| `Trio/Sources/Modules/Home/View/Header/LoopStatusView.swift` | Information. Sechs zusätzliche Metrik-Chips aus einer vorhandenen CoreData-Determination und längere Begründung. Der Loop wird dort nur gelesen und dargestellt. |
| `Trio/Sources/Views/TagCloudView.swift` | Bedienkomfort und Information. Info-Buttons, ausführliche Erläuterungen und Parameter als Dialogtitel. |
| `Trio/Sources/Services/Network/Nightscout/MirrorCompatibility.swift` | Potenziell therapienaher Pfad. Ausschließlich ein isolierter Decoder, ohne Referenz außerhalb seiner Datei und ohne Eintrag im App-Target. Entfernt, da Mirror nicht Teil dieses Auftrags ist. |
| `Config.xcconfig`, `Trio/Resources/InfoPlist.xcstrings`, `Trio/Resources/Assets.xcassets/app_icons/trioBlack.appiconset/trioBlack.png` | Build und Branding. Eigener Bundle-Identifier, eigene App Group und URL-Scheme sowie lokalisierter App-Name und Icon. Die getrennte Identität beeinflusst Container und kann eine Side-by-Side-Installation ermöglichen. |
| `.github/workflows/{add_identifiers,build_trio,create_certs,validate_secrets}.yml`, `fastlane/Fastfile` | Build und Branding. Intel-Runner, Ruby und Bundler, Icon-Normalisierung, getrennte Apple-Anzeigenamen, deaktivierter automatischer Sync und Zertifikatswiderruf. |
| Benachrichtigungslogik | Keine Abweichung. |
| Therapie-Engine und Abhängigkeiten | Kein abweichender Quell-, Ressourcen-, Datenmodell-, Lockfile- oder Gitlink-Eintrag für den Therapie-Core entdeckt. |

## Modus und Integrationspunkte

`AppState` ist der vorhandene SwiftUI-Zustand. `MyTrioModeStore` liest und schreibt nur `myTrio.presentationMode` in den Standard-Defaults der installierten App. Bei fehlendem, beschädigtem oder unbekanntem Eintrag wird `original` gewählt. `App-Verhalten` steht in den normalen Einstellungen. Ein direkter Umschalter oben rechts auf der Startseite zeigt den aktiven Modus. Er und der Picker schreiben im selben bestehenden Zustand, ohne View-Identitäten auszutauschen oder den UIKit-Appearance-Proxy bei jedem Wechsel zu verändern.

| Flag | Original Trio | myTrio |
| --- | --- | --- |
| `customTheme` | Upstream-Assets und Systemakzent | Bronze-Gradient für Ansichten mit `AppState`, Home-Tab-Bar, Diagramm-Akzente und SwiftUI-Tint der Hauptansicht |
| `extendedAlgorithmDetails` | Unveränderte Grundansicht mit berechneten Standard-Tags und letztem Teil der Begründung | Zusätzliche Tags Eventual BG, InsulinReq, IOB, Expected Delta, Min Delta und Threshold, längere Originalbegründung, Info-Buttons mit Parametertiteln |

Es gibt keine zweite Navigation und keinen zweiten Loop. `Home.StateModel` bleibt an `OrefDetermination`, CoreData und die ursprünglichen Dienste gebunden. Die Erweiterung liest für zusätzliche Labels ausschließlich vorhandene Werte. `AppState.setMyTrioMode` importiert weder CoreData noch Gerätedienste und löst keine Auflösung im Swinject-Container aus. `TrioApp` behält seinen vorhandenen AppDelegate, seine Store-Initialisierung, seine Assemblies und den Service-Startpfad.

| Geänderte Upstream-Datei im Architekturumbau | Zweck |
| --- | --- |
| `Trio/Sources/Application/AppState.swift` | Eine beobachtete Präsentationseinstellung und Auswahl des Gradienten. |
| `Trio/Sources/Application/TrioApp.swift` | Zwei Tint-Anbindungen an die vorhandenen Hauptansichten für regulären Start und Onboarding-Abschluss. |
| `Trio/Sources/Modules/Settings/View/SettingsRootView.swift` | Picker in der existierenden Liste. |
| `Trio/Sources/Modules/Home/View/HomeRootView.swift` | Bestehende Tab-Bar liest die aktuelle Palette. |
| `Trio/Sources/Modules/Home/View/Chart/MainChartView.swift` | Zwei dekorative Farben der Auswahl- und Scrollanzeige. |
| `Trio/Sources/Modules/Home/View/Header/LoopStatusView.swift` | Vorhandene Ergebnisdarstellung wählt zwischen Original- und erweiterter Anzeige. |
| `Trio/Sources/Views/TagCloudView.swift` | Optionale Komponente für Info-Buttons innerhalb der bestehenden Chips. |
| `Trio.xcodeproj/project.pbxproj` | Drei neue Dateien im Sources-Build-Schritt der iPhone-App. Projekt- und Target-Einstellungen bleiben unverändert. |

Neue Erweiterungen gehören unter `Trio/MyTrio/`. Feature Flags werden dort definiert und an der Darstellung ausgewertet. Für Erweiterungen mit fachlichen Daten werden Props oder lesende Zugriffe auf bereits vorhandene View-Daten verwendet. Ein neues Flag muss mit sicherem Original-Default und einem isolierten Test ergänzt werden.

## Warnungen und Installationen

`APSManager`, `DeviceDataManager`, Plugin-CGM-Quellen, `GlucoseAlertCoordinator` und `NotLoopingMonitor` liefern Ereignisse an `TrioAlertManager`. Dort werden unter anderem Katalogzuordnung, Deduplikation, Throttling, Stummschaltung, Wiederherstellung und Verteilung an modale, iOS- und Watch-Empfänger koordiniert. `AlertCatalogRegistry` ordnet Geräteereignisse zu und die Scheduler übernehmen Darstellung und Zustellung nach bestehenden Regeln. Diese Pfade, Kriterien, Tests und die registrierten Empfänger bleiben bytegleich. Die [Erweiterungsgrenze für Komfortbenachrichtigungen](Trio/MyTrio/NOTIFICATIONS.md) ist dokumentiert.

Bundle-IDs, URL-Schema, App Groups, Keychain-Zugriffsgruppen, Entitlements, Watch-, Widget- und Live-Activity-Zielkonfiguration, TestFlight-Lanes und Secrets bleiben gegenüber `myTrio-dev` unverändert. Es gibt keine Datenbankmigration durch dieses Feature. Gleiches App-Update und Fortbestand der Verbindung hängen bei der Installation von den tatsächlich verwendeten Identitäten, Provisioning Profiles und Daten ab. Bestehende Simulator- oder Testdaten sind keine freigegebene Konfiguration für einen Wechsel zur tatsächlichen Therapie.

Der Original-Modus ist kein unabhängiges Backup und kein vollständiger Sicherheitsmechanismus. Beide Modi teilen einen App-Build und dieselben Dienste, Geräteverbindungen und Daten.

## Integrität

`scripts/mytrio/check-integrity.py` vergleicht den vollständigen getrackten Git-Baum gegen den gepinnten Release-SHA. Die Prüfung umfasst Dateien, Dateimodi, Symlinks und Gitlinks. Eine Ausnahme nennt einen exakten Pfad, beide Git-Objekt-IDs mit Modi und einen Zweck. Dadurch wird auch eine weitere Änderung an einer bereits geprüften Ausnahmedatei gemeldet. Die Prüfrichtlinie ist wegen Selbstreferenz separat zu reviewen. Änderungen an Pin, Workflow, Prüfskript und Ausnahmeliste erfordern Prüfung im Pull Request. Die Integritätsprüfung umfasst committe Daten. Die Swift-Persistenztests lesen die Dateien des auszuprüfenden Checkouts, daher vor lokalen Freigabeprüfungen den Status und die Submodule kontrollieren.

Geschützt sind insbesondere APS und OpenAPS/oref (Swift, JavaScript und Ressourcen), Safety/Bolus, Therapieprofile, Datenmodelle, Pumpen/CGM-Libs einschließlich ihrer exakten Gitlinks, Paket-Pins, HealthKit, Nightscout, Notification-Routing, App-Intents, Targets, Entitlements und Ressourcen. Die erlaubten UI- und Build-Ausnahmen sind im vollständigen Diff weiterhin manuell auf Wechselwirkungen zu prüfen. Übereinstimmung im Git-Baum ist ein zusätzlicher Nachweis auf Codeebene und keine medizinische Sicherheitsvalidierung.

## Offizielle Updates vorbereiten

1. Offiziellen Tag aus `nightscout/Trio` ermitteln. Tag und dereferenzierten SHA über die offizielle URL prüfen. Den Referenzbranch ausschließlich ohne Merge-Commit und per Fast-Forward aktualisieren.
2. Mit sauberem Checkout von `myTrio-dev` den separaten Prüfworkflow oder lokal `bash scripts/mytrio/prepare-upstream.sh <tag> <externes-report-verzeichnis>` ausführen. Der Workflow ist read-only und kann bei leerem Tag den neuesten regulären Release ermitteln. Der Vorbereitungslauf erzeugt einen Bericht mit Fork und Upstream-SHA, Upstream-Pfadliste, Merge-Ergebnis und ein inkrementelles Bundle für einen sauberen Merge-Tree. GitHub kann den manuellen Start erst anbieten, wenn die Workflow-Datei vom Standardbranch aus registriert ist. Bis dahin steht das identische lokale Skript zur Verfügung.
3. Bei Konflikten den Bericht prüfen und in einem separaten Integrationsbranch auflösen. Für Therapiepfade jede Konfliktentscheidung gegen den offiziellen Release prüfen. Keinen pauschalen „ours“/„theirs“-Merge verwenden. Das Bundle eines konfliktfreien Ergebnisses kann nach Fetch beider Basiscommits verifiziert und in einen neuen lokalen Branch geholt werden.
4. Abweichungen prüfen, den Pin aktualisieren und die exakten, weiterhin zulässigen Einträge der Ausnahmeliste manuell bestätigen. Geschützte Diffs bereinigen oder vor jeder Änderung eine ausdrückliche Entscheidung einholen. Die Vorschau bewertet die alte Ausnahmeliste absichtlich auch gegen den neuen Referenzbaum.
5. Tests in beiden Modi ausführen und einen Pull Request für `myTrio-dev` erstellen. Signierter Build, TestFlight und Merge oder Release nach `myTrio` sind eigenständige manuelle Freigaben. Der Prüfworkflow führt sie nicht aus.

## Tests und offene Prüfungen

Lokal ohne App-Start ausführen:

```sh
python3 scripts/mytrio/check-integrity.py
bash scripts/mytrio/test-mode.sh
```

Der Modustest verwendet einen isolierten Defaults-Domain, prüft beide Flag-Sätze, mehrfaches Wechseln, erneutes Lesen, fehlerhafte gespeicherte Werte und die Unverändertheit anderer Einträge. Unter Linux mit Swift 6.2.3 bestanden der Modustest, die Swift-Syntaxprüfung der geänderten Dateien und die statische Xcode-Projektprüfung. Die Projektdatei war nach Entfernung der drei neuen App-Quellzuordnungen strukturell identisch. Der Integritätsprüfer akzeptierte den Architekturbranch und lehnte eine gezielte Änderung an `APSManager.swift` in einem synthetischen Test-Commit ab. Workflow-Lint und der Vorbereitungslauf für den aktuellen Tag bestanden. Der Vorbereitungslauf erkannte, dass der Tag bereits enthalten ist. Ein neuer offizieller Release war beim Test nicht vorhanden. Auf macOS bleiben Xcode-Typecheck und Simulator-Build, Wechsel bei offener Ansicht, Kaltstart mit beiden Einstellungen, bestehende Datenbank nach Update, die vorhandenen Algorithmus-, Bolus- und Alert-Tests, identische Entscheidungen mit denselben synthetischen Eingaben und das Ausbleiben zusätzlicher Service-Initialisierungen und Loop-Aufrufe zu prüfen. Ausschließlich Simulatoren und isolierte Testdaten verwenden, keine tatsächliche Pumpe verbinden.

Das Theme ist absichtlich auf zentrale SwiftUI-Darstellungspunkte begrenzt. Explizite Asset-Farben in einzelnen Unterseiten, UIKit und den Extensions bleiben bei den Upstream-Farben. Watch-App, Widgets und Live Activities erhalten keinen eigenen Modusschlüssel und verwenden ihren bisherigen Upstream-Stand. Der globale SwiftUI-Tint kann auch Bedienelemente in modalen Ansichten färben, weshalb ein visueller Vergleich einschließlich Warnansichten vor einem Testrelease nötig ist. Die Warnlogik und semantischen Alarmfarben haben keine Modusabfrage. Ein kompilierter, installierter und signierter Simulator- oder Gerätebuild liegt aus diesem Durchlauf noch nicht vor.
