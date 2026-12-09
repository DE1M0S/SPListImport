\# SPListImport



\*\*Projekt-Requirements und Implementierungskonzept\*\*



Version 0.1  

Technologie: PowerShell 7 / PnP.PowerShell  

Lizenzvorschlag: MIT  

Status: Konzept



\---



\## 1. Zielsetzung



Entwicklung eines generischen Open-Source-Tools zum Importieren von Datensätzen aus Excel-Dateien in bestehende SharePoint-Listen.



Das Tool soll Excel-Dateien (`.xlsx`, optional `.csv`) einlesen, das Schema der SharePoint-Zielliste dynamisch analysieren und die Excel-Inhalte entsprechend den SharePoint-Feldtypen konvertieren.



Der Import soll ohne manuelle Programmierung oder fest codierte Feldzuordnungen funktionieren.



\*\*Kernprinzip: Schema-driven Import\*\*



Die SharePoint-Liste definiert die Datentypen und Validierungsregeln. Der Importer erkennt diese automatisch und entscheidet anhand des SharePoint-Schemas, wie die jeweiligen Excel-Werte interpretiert und geschrieben werden.



\### 1.1 Ziele



\- Generischer Importer für beliebige SharePoint-Listen.

\- Keine Abhängigkeit von einer bestimmten Listenstruktur.

\- Automatische Erkennung von SharePoint-Feldtypen.

\- Automatisches Spaltenmapping.

\- Konvertierung und Validierung der Excel-Inhalte.

\- Unterstützung komplexer SharePoint-Feldtypen.

\- Vorschau und Dry-Run-Modus.

\- Detailliertes Logging und Fehlerreporting.

\- Wiederverwendbare Importprofile.

\- Open Source und modular erweiterbar.



\### 1.2 Nicht-Ziele für Version 1



\- Migration von Dokumentbibliotheken.

\- Migration von Dokumenten und Anhängen.

\- Synchronisation bestehender Datensätze.

\- Update- und Delete-Operationen.

\- Migration von Versionshistorien.

\- Vollständiger Ersatz von ShareGate.



Der Fokus liegt zunächst ausschließlich auf dem Erstellen neuer List Items.



\---



\## 2. Technologieentscheidungen



\### 2.1 Primäre Technologie



\*\*PowerShell 7\*\*



Begründung:



\- Native Integration mit PnP.PowerShell.

\- Direkter Zugriff auf SharePoint-Listen und deren Schema.

\- Umfangreiche Cmdlets für Listen, Felder, Benutzer und Items.

\- Gute Unterstützung für Batch-Operationen.

\- Einfache Automatisierung und Integration in bestehende Administrationsprozesse.



\### 2.2 Abhängigkeiten



| Komponente | Zweck |

|---|---|

| PowerShell 7 | Runtime |

| PnP.PowerShell | SharePoint-Integration |

| ImportExcel | Einlesen von XLSX-Dateien |

| Pester | Unit- und Integrationstests |

| PSFramework (optional) | Logging |



\### 2.3 Alternative für zukünftige Versionen



Eine spätere Implementierung in C#/.NET wäre denkbar, insbesondere wenn eine eigenständige Desktop-GUI entstehen soll.



Mögliche Technologien:



\- .NET 10

\- PnP Core SDK oder Microsoft Graph

\- ClosedXML für Excel

\- Avalonia oder WPF für GUI



Die Datenmodelle und Importprofile sollten deshalb unabhängig von der konkreten Implementierung definiert werden.



PnP PowerShell sollte nicht aus C# heraus gehostet werden. Eine spätere C#-Implementierung sollte direkt mit den entsprechenden APIs arbeiten.



\---



\## 3. Funktionale Requirements



\### FR-01: Excel-Datei einlesen



Unterstützte Formate:



\- XLSX

\- CSV



Anforderungen:



\- Auswahl eines Worksheets.

\- Erkennung der Header-Zeile.

\- Unterstützung leerer Zellen.

\- Unterstützung von Excel-Datumswerten.

\- Erkennung leerer und ungültiger Datensätze.

\- Ermittlung der Anzahl importierbarer Datensätze.



Technologie: ImportExcel.



\### FR-02: SharePoint-Verbindung



Unterstützung für SharePoint Online.



Authentifizierung über die von PnP.PowerShell unterstützten Verfahren, insbesondere Interactive Authentication und Entra ID App Registration.



Die Verbindung soll wiederverwendbar sein, sodass mehrere Imports innerhalb einer Sitzung möglich sind.



\### FR-03: Schema Discovery



Das Tool soll das Schema der Zielliste dynamisch auslesen.



Verwendete PnP-Cmdlets:



```powershell

Get-PnPList

Get-PnPField

```



Zu ermittelnde Eigenschaften:



\- DisplayName

\- InternalName

\- TypeAsString

\- Required

\- ReadOnlyField

\- Hidden

\- Choices

\- LookupList

\- LookupField

\- AllowMultipleValues

\- EnforceUniqueValues



Systemfelder und nicht beschreibbare Felder müssen automatisch ausgeschlossen werden.



\### FR-04: Automatisches Spaltenmapping



Das Mapping soll in folgender Reihenfolge erfolgen:



1\. Exakte Übereinstimmung mit InternalName.

2\. Exakte Übereinstimmung mit DisplayName.

3\. Normalisierte Namensübereinstimmung.

4\. Optional: Fuzzy Matching mit Vorschlag zur manuellen Bestätigung.



Nicht eindeutig zuordenbare Spalten dürfen nicht automatisch importiert werden.



Manuelles Mapping muss möglich sein.



\### FR-05: Datentyp-Erkennung und Konvertierung



Das SharePoint-Feldschema ist maßgeblich für die Konvertierung.



| SharePoint-Typ | Excel-Inhalt | Verarbeitung |

|---|---|---|

| Text | String | String |

| Note | String | String |

| Number | Zahl | Decimal |

| Currency | Zahl | Decimal |

| Boolean | Yes/No | Boolean |

| DateTime | Datum | DateTime |

| Choice | Einzelwert | Choice-Validierung |

| MultiChoice | Mehrere Werte | String-Array |

| User | E-Mail-Adresse | Benutzer auflösen |

| UserMulti | Mehrere E-Mail-Adressen | Benutzer auflösen |

| Lookup | Lookup-Wert | Lookup-ID auflösen |

| LookupMulti | Mehrere Lookup-Werte | Lookup-IDs auflösen |

| URL | URL | URL-Objekt bzw. passendes SharePoint-Feldformat |

| TaxonomyFieldType | Termname | Term-GUID auflösen |

| TaxonomyFieldTypeMulti | Mehrere Terme | Term-GUIDs auflösen |



Zusätzlich sollen unbekannte oder nicht unterstützte Feldtypen erkannt und im Validierungsreport ausgewiesen werden.



\### FR-06: Validierung



Vor dem Import müssen die Datensätze validiert werden.



Zu prüfen sind:



\- Pflichtfelder.

\- Datentypen.

\- Choice-Werte.

\- Benutzerexistenz.

\- Lookup-Zuordnungen.

\- Taxonomy-Terme.

\- Datumsformate.

\- Leere Werte.

\- Maximale Feldlängen.

\- Schreibbarkeit der Felder.



Fehler sollen möglichst vor Beginn des Imports erkannt werden.



\### FR-07: Dry Run



Der Importer muss einen Dry-Run-Modus unterstützen.



Dabei werden alle Schritte bis einschließlich der Konvertierung und Validierung durchgeführt, aber keine Items in SharePoint erstellt.



Ausgabe:



\- Anzahl der Excel-Datensätze.

\- Anzahl gültiger Datensätze.

\- Anzahl fehlerhafter Datensätze.

\- Erkannte Feldzuordnungen.

\- Konvertierte Werte.

\- Fehler und Warnungen.



\### FR-08: Import Execution



Erstellen neuer List Items über:



```powershell

Add-PnPListItem

```



Für größere Datenmengen soll die Batch-Funktion verwendet werden:



```powershell

Add-PnPListItem -Batch

```



Anforderungen:



\- Batch-Größe konfigurierbar.

\- Fehler pro Datensatz nachvollziehbar.

\- Erfolgreiche Imports protokollieren.

\- Fehlgeschlagene Datensätze separat speichern.

\- Kein automatisches Update bestehender Items.



\### FR-09: Logging und Reporting



Für jeden Import soll ein Report erzeugt werden.



Mindestens folgende Informationen:



\- Importdatum.

\- Quell-Datei.

\- Ziel-Site.

\- Ziel-Liste.

\- Anzahl Datensätze.

\- Anzahl erfolgreicher Imports.

\- Anzahl fehlgeschlagener Imports.

\- Excel-Zeilennummer.

\- SharePoint-Item-ID bei Erfolg.

\- Fehlerbeschreibung.



Exportformate:



\- CSV

\- XLSX

\- JSON (optional)



\---



\## 4. Technische Architektur



Die Anwendung soll in unabhängige Module aufgeteilt werden.



```text

PnP-ListImporter/

│

├── src/

│   ├── Core/

│   │   ├── ImportEngine.psm1

│   │   ├── SchemaDiscovery.psm1

│   │   ├── MappingEngine.psm1

│   │   └── ImportProfile.psm1

│   │

│   ├── Readers/

│   │   ├── ExcelReader.psm1

│   │   └── CsvReader.psm1

│   │

│   ├── Converters/

│   │   ├── TextConverter.psm1

│   │   ├── NumberConverter.psm1

│   │   ├── DateConverter.psm1

│   │   ├── BooleanConverter.psm1

│   │   ├── ChoiceConverter.psm1

│   │   ├── UserConverter.psm1

│   │   ├── LookupConverter.psm1

│   │   └── TaxonomyConverter.psm1

│   │

│   ├── SharePoint/

│   │   ├── ListReader.psm1

│   │   ├── FieldResolver.psm1

│   │   └── ListWriter.psm1

│   │

│   └── Reporting/

│       └── ImportReport.psm1

│

├── profiles/

│   └── example.json

│

├── tests/

│   ├── Unit/

│   └── Integration/

│

├── examples/

│   └── import.xlsx

│

├── Import-List.ps1

├── README.md

├── LICENSE

└── CHANGELOG.md

```



\---



\## 5. Converter-Architektur



Die Import Engine soll keine feldtypspezifische Konvertierungslogik enthalten.



Stattdessen soll anhand von `TypeAsString` ein passender Converter aufgerufen werden.



Beispiel:



```powershell

function Convert-SharePointValue {

&#x20;   param(

&#x20;       $Field,

&#x20;       $Value

&#x20;   )



&#x20;   if ($null -eq $Value -or $Value -eq "") {

&#x20;       return $null

&#x20;   }



&#x20;   switch ($Field.TypeAsString) {

&#x20;       "Text" {

&#x20;           return ConvertTo-TextValue $Value

&#x20;       }



&#x20;       "Note" {

&#x20;           return ConvertTo-TextValue $Value

&#x20;       }



&#x20;       "Number" {

&#x20;           return ConvertTo-NumberValue $Value

&#x20;       }



&#x20;       "Currency" {

&#x20;           return ConvertTo-NumberValue $Value

&#x20;       }



&#x20;       "Boolean" {

&#x20;           return ConvertTo-BooleanValue $Value

&#x20;       }



&#x20;       "DateTime" {

&#x20;           return ConvertTo-DateValue $Value

&#x20;       }



&#x20;       "Choice" {

&#x20;           return ConvertTo-ChoiceValue $Field $Value

&#x20;       }



&#x20;       default {

&#x20;           throw "Unsupported field type: $($Field.TypeAsString)"

&#x20;       }

&#x20;   }

}

```



Die eigentlichen Converter sollen unabhängig voneinander testbar sein.



\### 5.1 Komplexe Feldtypen



Besondere Aufmerksamkeit benötigen:



\*\*Person / User\*\*



\- Auflösung anhand der E-Mail-Adresse.

\- Prüfung, ob der Benutzer in SharePoint bekannt ist.

\- Unterstützung mehrerer Benutzer.

\- Verwendung der von PnP erwarteten Benutzer-IDs bzw. geeigneten Feldwerte.



\*\*Lookup\*\*



\- Auflösung anhand eines konfigurierbaren Lookup-Feldes.

\- Unterstützung mehrerer Lookup-Werte.

\- Prüfung auf nicht eindeutige Treffer.

\- Caching bereits aufgelöster Lookup-Werte.



\*\*Taxonomy / Managed Metadata\*\*



\- Auflösung anhand des Termnamens.

\- Verwendung von Term-GUID und Term Store.

\- Behandlung mehrerer Terme.

\- Berücksichtigung von Termsets.



Für diese Feldtypen soll es jeweils eigene Resolver geben.



\---



\## 6. Importprofile



Importprofile sollen wiederkehrende Imports vereinfachen.



Beispiel:



```json

{

&#x20; "siteUrl": "https://tenant.sharepoint.com/sites/Projects",

&#x20; "listName": "Projects",

&#x20; "worksheet": "Import",

&#x20; "mapping": {

&#x20;   "Project Name": "Title",

&#x20;   "Due Date": "DueDate",

&#x20;   "Responsible Person": "AssignedTo"

&#x20; },

&#x20; "options": {

&#x20;   "dryRun": true,

&#x20;   "batchSize": 100,

&#x20;   "continueOnError": true

&#x20; }

}

```



Das Mapping ist optional. Ohne Mapping versucht das Tool eine automatische Zuordnung.



Importprofile dürfen keine Authentifizierungsgeheimnisse enthalten.



\---



\## 7. Sicherheit und Datenintegrität



\- Standardmäßig nur Insert-Operationen.

\- Keine Änderungen an bestehenden Items.

\- Keine Löschoperationen.

\- Keine automatischen Änderungen am Listenschema.

\- Dry Run als Standardverhalten.

\- Explizite Bestätigung vor dem produktiven Import.

\- Keine Speicherung von Passwörtern oder Tokens in Profilen.

\- Protokollierung von Importfehlern ohne unnötige Offenlegung personenbezogener Daten.



Ein fehlgeschlagener Batch darf nicht automatisch als vollständig fehlgeschlagen interpretiert werden. Die tatsächlich erfolgreich angelegten Items müssen nachvollziehbar sein.



\---



\## 8. Implementierungsplan



\### Phase 1: MVP



\- \[ ] PowerShell-7-Projektstruktur.

\- \[ ] PnP-Verbindung.

\- \[ ] SharePoint-Schema auslesen.

\- \[ ] XLSX und CSV einlesen.

\- \[ ] Automatisches Spaltenmapping.

\- \[ ] Text-, Number-, Boolean- und DateTime-Converter.

\- \[ ] Choice-Converter.

\- \[ ] Validierung.

\- \[ ] Dry Run.

\- \[ ] Einfacher Import mit Add-PnPListItem.

\- \[ ] CSV-Fehlerreport.



\### Phase 2: Erweiterte Feldtypen



\- \[ ] User-Resolver.

\- \[ ] UserMulti-Resolver.

\- \[ ] Lookup-Resolver.

\- \[ ] LookupMulti-Resolver.

\- \[ ] MultiChoice.

\- \[ ] Managed Metadata.

\- \[ ] URL-Felder.

\- \[ ] Batch-Import.



\### Phase 3: Komfortfunktionen



\- \[ ] JSON-Importprofile.

\- \[ ] Fuzzy Matching.

\- \[ ] Interaktive Mapping-Konfiguration.

\- \[ ] Importvorschau.

\- \[ ] Wiederaufnahme fehlgeschlagener Imports.

\- \[ ] Erweiterte Reports.

\- \[ ] Performance-Optimierung.



\### Phase 4: Optionales GUI



Eine spätere GUI könnte auf derselben Importarchitektur aufbauen.



Mögliche Funktionen:



\- Excel-Datei auswählen.

\- SharePoint-Site und Liste auswählen.

\- Automatisches Mapping anzeigen.

\- Mapping manuell ändern.

\- Vorschau der konvertierten Daten.

\- Fehler direkt in der Vorschau markieren.

\- Import starten und Fortschritt anzeigen.



\---



\## 9. Qualitätsanforderungen und Tests



Die Converter sollen mit Pester isoliert getestet werden.



Insbesondere:



\- Deutsche und englische Zahlenformate.

\- Unterschiedliche Datumsformate.

\- Leere Excel-Zellen.

\- Ungültige Choice-Werte.

\- Nicht existierende Benutzer.

\- Nicht eindeutige Lookup-Werte.

\- Mehrfachauswahl.

\- Ungültige Taxonomy-Terme.

\- Fehlende Pflichtfelder.



Integrationstests sollen mit einer dedizierten SharePoint-Testliste erfolgen.



Die Tests müssen sicherstellen, dass bestehende List Items durch einen Insert-Import nicht verändert werden.



\---



\## 10. Architekturprinzipien



Die folgenden Prinzipien sollen bei der Implementierung verbindlich sein:



1\. \*\*Schema-driven:\*\* SharePoint definiert den Datentyp.

2\. \*\*Modular:\*\* Jeder Converter und Resolver ist unabhängig.

3\. \*\*Separation of Concerns:\*\* Lesen, Mapping, Konvertierung, Validierung und Schreiben sind getrennt.

4\. \*\*Validation First:\*\* Keine Schreiboperation vor erfolgreicher Validierung des jeweiligen Datensatzes.

5\. \*\*Dry Run:\*\* Jeder Import muss ohne Schreiboperationen simuliert werden können.

6\. \*\*Idempotency Awareness:\*\* Ein erneuter Import darf nicht unbemerkt Duplikate erzeugen. In V1 bleibt die Duplikaterkennung optional.

7\. \*\*Extensibility:\*\* Neue SharePoint-Feldtypen können ohne Änderungen an der zentralen Import Engine ergänzt werden.

8\. \*\*Implementation Independence:\*\* Datenmodell und Importprofile sollen eine spätere C#-Implementierung ermöglichen.



\## 11. Ergebnisdefinition für Version 1



Version 1 gilt als erfolgreich, wenn ein Anwender:



1\. Eine beliebige XLSX-Datei auswählt.

2\. Eine bestehende SharePoint-Liste als Ziel angibt.

3\. Das Tool die verfügbaren SharePoint-Felder erkennt.

4\. Das Tool die Excel-Spalten automatisch zuordnet.

5\. Das Tool die Inhalte anhand der SharePoint-Feldtypen konvertiert.

6\. Einen vollständigen Validierungsreport erhält.

7\. Den Import zunächst simulieren kann.

8\. Die gültigen Datensätze anschließend in die SharePoint-Liste importieren kann.

9\. Einen Report über alle erfolgreich und fehlgeschlagen angelegten Items erhält.



\*\*Leitgedanke:\*\* Ein universeller, wiederverwendbarer Excel-to-SharePoint-List-Importer, der das SharePoint-Schema versteht und ohne individuelle Skriptanpassungen mit unterschiedlichen Listenstrukturen arbeiten kann.



