# Integration tests

Opt-in Pester tests against a real SharePoint Online test list. They never
run from `build/Invoke-Checks.ps1` and are skipped unless configured. Never
commit tenant URLs, client IDs or credentials. Configure them in your shell.

```powershell
$env:SPLISTIMPORT_IT_SITEURL  = 'https://<tenant>.sharepoint.com/sites/<test-site>'
$env:SPLISTIMPORT_IT_CLIENTID = '<app registration client ID>'
$env:SPLISTIMPORT_IT_LIST     = 'SPListImport Schema Test'   # optional, this is the default
# optional, for FieldResolvers.Tests.ps1 (fictional examples; use your test tenant's values):
$env:SPLISTIMPORT_IT_USER = 'adele.vance@<tenant domain>'      # a user who can be picked in the site
$env:SPLISTIMPORT_IT_TERM = 'Germany'                          # default label of a term in ItTaxonomy's term set
# optional, for app-only instead of interactive sign-in:
$env:SPLISTIMPORT_IT_TENANT     = '<tenant>.onmicrosoft.com'
$env:SPLISTIMPORT_IT_THUMBPRINT = '<certificate thumbprint>'

Invoke-Pester ./tests/Integration -Output Detailed
```

Use a **dedicated test site**: the tests only read, but later write tests
will add items.

## Setting up the test lists

`Initialize-TestList.ps1` builds everything described below in one go: the
lookup target list `SPListImport Lookup Target` (items `Alpha` and `Beta`),
the test list with all fields, and one item with an `ItCode` value. It
creates only what is missing and never changes or removes anything; a field
that exists with another type is reported as `Mismatch` and left for you to
fix. You need a term set for the two managed metadata fields; pass it as
`Group|Term set`.

```powershell
Connect-PnPOnline -Url 'https://<tenant>.sharepoint.com/sites/<test-site>' -Interactive -ClientId '<client ID>'
./tests/Integration/Initialize-TestList.ps1 -TermSetPath '<group>|<term set>' -WhatIf   # see what it would do
./tests/Integration/Initialize-TestList.ps1 -TermSetPath '<group>|<term set>'
```

The connected identity needs permission to create lists on the test site.
Then set `SPLISTIMPORT_IT_TERM` to a term of that term set and
`SPLISTIMPORT_IT_USER` to a user of the site. To build the lists by hand
instead, follow the sections below.

## Test list for `SchemaDiscovery.Tests.ps1`

A custom list (not a library) with these fields (internal names), besides
the defaults (`Title`, `ID`, `Created`, `Modified`, `Author`, `Editor`, ...):

| Internal name | Type | Settings |
|---|---|---|
| `ItText` | Single line of text | required, max. length 120 |
| `ItNote` | Multiple lines of text | rich text off |
| `ItNumber` | Number | min. 0, max. 100 |
| `ItCurrency` | Currency | |
| `ItBoolean` | Yes/No | |
| `ItDate` | Date and time | date only |
| `ItChoice` | Choice | `Open`, `Closed`; no fill-in |
| `ItMultiChoice` | Choice, multiple selections | `A`, `B`, `C` |
| `ItUser` | Person or group | people only |
| `ItUserMulti` | Person or group, multiple | people and groups |
| `ItLookup` | Lookup | to the `Title` of another list |
| `ItLookupMulti` | Lookup, multiple | same target |
| `ItUrl` | Hyperlink or picture | hyperlink |
| `ItTaxonomy` | Managed metadata | any term set |
| `ItTaxonomyMulti` | Managed metadata, multiple | any term set |
| `ItCalculated` | Calculated | e.g. `=[ItNumber]*2` |
| `ItCode` | Single line of text | enforce unique values (indexed); at least one item has a value |

Create the field with its internal name first, then change the display name
if you like.

The test checks the descriptors and that the list's fields, field XML and
content types are the same before and after schema discovery.

## `FieldResolvers.Tests.ps1`

Uses the same test list. It needs:

- `ItLookup`'s lookup list with at least one item whose title is unique
  (ignoring case);
- `SPLISTIMPORT_IT_USER`: the e-mail address of a user who can be picked in
  the site, and whose display name no other person in the tenant has (the
  user tests are skipped without it);
- `SPLISTIMPORT_IT_TERM`: the default label (or a path such as
  `Europe > Germany`) of a term of `ItTaxonomy`'s term set that is available
  for tagging and unique (the term test is skipped without it).

It resolves an existing and an unknown user, the existing user by display
name (`resolveUserDisplayNames`; it also checks that the people picker's
display text equals the site user's title), one lookup value and one term in
dry-run mode, and checks that the site's users are unchanged afterwards.

## `RecordValidation.Tests.ps1`

Uses the same test list; `ItCode` must enforce unique values, and at least
one item must have an `ItCode` value. The test validates two records in
dry-run mode, one with that existing value, and checks that it gets
`unique-exists-in-list` and that the list items and their `Modified` values
are unchanged afterwards.

## `ImportExecution.Tests.ps1`

**Writes to the test list.** Uses the same test list (`ItText` required with
max. length 120, `ItNumber` with max. 100, `ItChoice` with `Open`/`Closed`).
It imports three records with `-Execute -BatchSize 2`; one has `ItNumber`
500 and must stay `Invalid`. It checks that the two created item IDs exist
with the imported values and that every item present before the run (ID,
`Modified`, `Title`, `ItText`, `ItNumber`, `ItChoice`) is unchanged.
The created items stay in the list (insert only); their `ItText` starts with
`it-exec-<run id>-`, so you can delete them by hand.

## `ImportSafety.Tests.ps1`

**Writes to the test list.** The import-safety proof: it takes a snapshot of
every item of the test list (ID, `Modified` and every field value), imports
20 records with `-Execute`, and checks that every earlier item is identical
and that exactly the 20 new item IDs were added. The list needs at least one
item before the run. The new items stay in the list; their `ItText` starts
with `it-safety-<run id>-`.

To see the test fail as intended, change one existing item (for example its
title) in the list between the snapshot and the comparison, e.g. with a
breakpoint after the import.

## `ImportResume.Tests.ps1`

**Writes to the test list.** Interrupts an import and resumes it. Right
before the first write, the test creates its own item with a unique `ItCode`
value. SharePoint then rejects the second of three records (`ItCode` must
enforce unique values), and with `-ContinueOnError $false` the third is not
attempted. The test deletes **only that item it created**, resumes from the
first run's report, and checks three things:

- the two remaining records are created;
- each of the three records exists exactly once;
- every item that existed before is unchanged.

It also checks that a resume with an edited source is refused. The new items
stay in the list; their `ItText` starts with `it-resume-<run id>-`.

## `ItemUpdate.Tests.ps1`

**Writes to the test list and changes items, but only items it created.**
This is the upsert proof (item-update; import-safety "Snapshot comparison
for an upsert"). It runs these steps:

1. It creates 5 items of its own (`ItCode` `IT-UPSERT-<run id>-1` to `-5`).
2. It takes a snapshot of every item of the test list.
3. It upserts 3 records with `-WriteMode upsert -KeyFields ItCode`. Two of
   them match items 1 and 2 and carry a new `ItNumber`; one is new.

It then checks four things:

- every unmatched item, including all items from before the test, is
  identical;
- the two matched items differ only in `ItNumber` among their content
  fields;
- exactly one new item ID exists;
- a second identical upsert reports all 3 records `Unchanged` and writes
  nothing.

The items stay in the list; their `ItText` starts with `it-upsert-<run id>-`.

## `ListExport.Tests.ps1`

**Read-only.** This is the round-trip proof of the export (list-export
"Round-trip value forms"). It runs these steps:

1. It takes a snapshot of every item of the test list.
2. It exports the list to a CSV file with `Export-SPListData` (the default
   fields: every field the importer can write).
3. It imports that file into the same list as an upsert dry run with
   `-WriteMode upsert -KeyFields ItCode -IncludeDetails`.
4. It takes a second snapshot.

It then checks four things:

- the export has every item of the list and the `ItCode` column, and no
  calculated field;
- every column maps to its own field;
- every record that has an `ItCode` is `Unchanged`, so each exported value
  reads back to the item's value;
- no item of the list changed.

Records without an `ItCode` are not checked: an upsert cannot match them.
