# XML sources

XML files (`.xml`, format `xml`) are supported from V3. Normative behavior:
the `xml-source` spec (until the change is archived, the delta spec of
[`add-xml-source-adapter`](../../openspec/changes/add-xml-source-adapter/)).
How adapters fit in: [`docs/architecture/source-adapters.md`](../architecture/source-adapters.md).

XML is a tree, and a SharePoint list item is flat. The importer follows the
same policy as for [JSON](json.md): one set of elements are the records,
their simple content becomes fields, and anything nested deeper is skipped
and reported.

## Which elements are records

By default each child element of the root element is one record:

```xml
<projects>
  <project>
    <title>Alpha</title>
    <budget>12.50</budget>
    <due>2024-03-01T00:00:00Z</due>
  </project>
  <project>
    <title>Beta</title>
    <budget>250.75</budget>
  </project>
</projects>
```

If the records sit deeper, name the way to them with `-RecordPath` (or
`source.recordPath` in a profile): element names separated by slashes,
**starting with the root element**.

```xml
<export>
  <meta>
    <generated>2026-12-11T08:00:00Z</generated>
  </meta>
  <projects>
    <project><title>Alpha</title></project>
    <project><title>Beta</title></project>
  </projects>
</export>
```

```powershell
Import-SPListData -Path ./export.xml -RecordPath export/projects/project -SiteUrl $site -List Projects -ClientId $app
```

Every element at that path is a record, in document order; everything else
(here `<meta>`) is ignored. Names are local names (without a namespace
prefix) and compare case-sensitively, as in XML. There are no predicates,
wildcards or `//`: preprocess the file (for example with XSLT) if you need
them. A path that matches no element stops the read and names the path.

The other source options (`-Worksheet`, `-HeaderRow`, `-Delimiter`,
`-Encoding`) do not apply. The encoding comes from the file's XML declaration
or byte-order mark, as the XML standard defines.

## Fields

| In the record element | Field |
|---|---|
| a child element with only text, `<title>Alpha</title>` | `title` = `Alpha` |
| an attribute, `<project id="P-7">` | `@id` = `P-7` (the `@` keeps it apart from a `<id>` element) |
| repeated child elements, `<tag>Red</tag><tag>Blue</tag>` | `tag` = the list `Red`, `Blue`; empty ones are left out |
| an empty element, `<note/>`, or `<budget xsi:nil="true"/>` | empty |
| a child element with child elements of its own | not imported (see below) |

- All values are text, exactly as written: `<budget>12.50</budget>` is the
  text `12.50` and `<code>007</code>` keeps its zeros. The target field's
  converter interprets them with `-Culture`, as for CSV. `xsi:type` and XML
  schemas are not used.
- CDATA sections are part of the text. Inner whitespace is kept; a value of
  only whitespace is empty.
- A repeated element is a list only in the records where it repeats. A
  multi-value field takes a single value as a one-item list, so this
  converts correctly either way. Repeated elements fill multi-value fields
  (choices, people, lookups, terms) the same way as `Red;Blue` in a CSV
  cell.
- Namespace declarations (`xmlns:...`) and attributes in the XML Schema
  instance namespace (`xsi:nil`, `xsi:type`, ...) are not fields.
  Attributes of child elements (`<amount currency="EUR">`) are not
  imported either.
- The fields are the names from all records, in order of first occurrence.
  A record without one gets an empty value for it.
- Two names that differ only in case (`Title`, `title`) stop the read with
  `SPListImport.DuplicateFieldName`, and so do two child elements of one
  record with the same local name in different namespaces.

## Nested content

A child element that contains elements (`<owner><mail>...</mail></owner>`),
including mixed content like `<note>Text <b>bold</b></note>`, is not a
field. Each such element name is reported once, with the number of records
it occurs in:

```text
WARNING: source-nested-skipped: 'owner' was skipped in 2 record(s): it holds nested content, and only values and lists of values are imported.
```

The report lists them under `source.skippedNested` and adds a note. If an
element holds text in some records and child elements in others, it is a
field, and each record with child elements gets the read issue
`read-value-nested`, so no value is lost silently.

## Where records are reported

Records are located by file, their 1-based position among the selected
records, and the line of their start tag: `projects.xml, record 5, line 88`.
In a file written on one line, all records are on line 1 and the record
number tells them apart.

## Security

The importer reads XML from files you may not control, so it does not
process document type definitions at all: a file with a `<!DOCTYPE ...>`
declaration is refused with `SPListImport.DtdNotSupported`. This rules out
external entities (XXE, which could read other files or URLs) and entity
expansion attacks ("billion laughs"). No external resource is ever fetched.
Remove the DOCTYPE line if the file is trusted.

## Errors that stop the read

| ErrorId | Cause |
|---|---|
| `SPListImport.SourceUnreadable` | the file is not well-formed XML; the message gives line and position |
| `SPListImport.DtdNotSupported` | the file has a DOCTYPE declaration |
| `SPListImport.RecordPathInvalid` | the record path is malformed, does not start with the root element, or matches no element |
| `SPListImport.DuplicateFieldName` | two names differ only in case, or one record has two child elements with the same local name in different namespaces |

## Limits

- The file is streamed one record at a time (once for the field list, once
  for the records), so large files work as long as single records are
  small.
- Not supported: nested field paths such as `owner/mail`, XPath predicates,
  XSD validation and transformations.

The source file is opened read-only and is never changed.
