# XML sources

XML files (`.xml`, format `xml`) are supported from V3. Normative behavior:
the [`xml-source` spec](../../openspec/specs/xml-source/spec.md).
How adapters fit in: [`docs/architecture/source-adapters.md`](../architecture/source-adapters.md).

XML is a tree, and a SharePoint list item is flat. The importer follows the
same policy as for [JSON](json.md): one set of elements are the records,
their content becomes fields, and nested elements become fields named by
their path, such as `owner.mail`. Only repeated nested elements and mixed
content are skipped and reported.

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
| an attribute of a child element, `<amount currency="EUR">12.50</amount>` | `amount.@currency` = `EUR`, next to `amount` = `12.50` |
| a child element with child elements of its own | path fields such as `owner.mail` (see below) |
| repeated child elements with child elements, or mixed content | not imported (see below) |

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
  instance namespace (`xsi:nil`, `xsi:type`, ...) are not fields, at any
  level.
- The attributes of repeated elements form lists, like the elements:
  `<tag id="1">Red</tag><tag id="2">Blue</tag>` gives `tag` = `Red`, `Blue`
  and `tag.@id` = `1`, `2`. Missing and empty values are left out, so the two
  lists do not line up item by item when some are missing.
- The fields are the names from all records, in order of first occurrence.
  Within a record they follow the document, an element's attributes before
  its content. A record without one gets an empty value for it.
- Two names that differ only in case (`Title`, `title`) stop the read with
  `SPListImport.DuplicateFieldName`, and so do two child elements of one
  element with the same local name in different namespaces.

## Nested elements: path fields

The content of a child element that contains elements becomes fields named
by their path from the record, at any depth: the local names joined by dots,
with `@` before attribute names.

```xml
<project id="P-1">
  <title>Alpha</title>
  <owner id="U-1">
    <mail>adele@contoso.example.com</mail>
    <address><city>Seattle</city></address>
    <tag>Red</tag>
    <tag>Blue</tag>
  </owner>
</project>
```

gives the fields `@id`, `title`, `owner.@id`, `owner.mail`,
`owner.address.city` and `owner.tag` (a list). The element itself (`owner`)
is not a field. These are the same names as for the equivalent
[JSON](json.md#nested-objects-path-fields), so one mapping or profile works for
both formats; automatic matching and manual mappings use the path like any
other source field name (see [mapping](../mapping.md#field-paths)).

The path uses dots, while `-RecordPath` uses slashes. The record path
selects the records; a field path names a value inside one record.

If `owner` holds text in one record and child elements in another, both
`owner` and `owner.mail` are fields; each record fills the one it has.

An element name may itself contain a dot (`<owner.mail>`). If the same file
also has `<owner><mail>`, both would form the field `owner.mail`, so the
read stops with `SPListImport.DuplicateFieldName` and names both.

**Behavior change (path fields):** before path fields, nested elements were
skipped, and attributes of child elements were ignored. A file with them now
has more source fields. A new field can match a list field automatically.
The dry-run mapping table shows this before any real import. To keep such a
value out, map it to `$null`.

## Repeated nested elements and mixed content: not imported

These are not imported, and neither is anything inside them:

- several elements with the same name that contain elements, such as
  `<phase><name>Plan</name></phase><phase><name>Build</name></phase>`;
- an element with both text and elements (mixed content), such as
  `<note>Text <b>bold</b></note>`.

Each such path is reported once, with the number of records it occurs in:

```text
WARNING: source-nested-skipped: 'phase' was skipped in 2 record(s): it holds nested content, and only values and lists of values are imported.
```

The report lists them under `source.skippedNested` and adds a note. If other
records deliver a field at that path or below it (for example one `<phase>`
in one record gives `phase.name`, and two `<phase>` elements in another are
skipped), each record with the skipped content gets the read issue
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
| `SPListImport.DuplicateFieldName` | two names differ only in case, an element name with a dot equals a path, or one element has two child elements or attributes with the same local name in different namespaces |

## Limits

- The file is streamed one record at a time (once for the field list, once
  for the records), so large files work as long as single records are
  small.
- Not supported: paths into repeated nested elements (such as
  `phase[1]/name`), XPath predicates, XSD validation and transformations.

The source file is opened read-only and is never changed.
