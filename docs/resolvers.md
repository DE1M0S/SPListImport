# People, lookup and managed metadata fields

SharePoint stores identifiers for these fields, not the text a source
contains: a user ID, a lookup item ID, a term GUID. The field resolvers look
these up in SharePoint during [value conversion](conversion.md), **before
anything is written, in a dry run as well**. A value that cannot be resolved
makes its record invalid, so the dry run already shows every unknown user,
missing lookup item and wrong term. Normative behavior: the
`field-resolvers` spec (`openspec/changes/add-field-resolvers/specs/` until
the change is archived, then `openspec/specs/field-resolvers/`).

Resolvers only **read** users, groups, lookup items and terms. They never
create a term, a lookup item or a group. The one exception is described in
[Users not yet in the site](#users-not-yet-in-the-site).

Each distinct value is looked up once per field and run, misses included:
500 rows with the same project or the same owner cost one lookup. The
results are not kept between runs, because users, lookup items and terms
change.

`Export-SPListData` writes people as e-mail addresses (login names, group
titles), lookups as their shown value and terms as full paths, the forms
these resolvers read back: see [Value forms](export.md#value-forms).

Multi-value fields (UserMulti, LookupMulti, TaxonomyFieldTypeMulti) take a
list or text split at the `multiValueDelimiter` (default `;`), like every
multi-value field. Each item is resolved on its own, and each unresolved
item gets its own issue. A single-value field rejects several items with
`multiple-values-not-allowed`.

## People (User, UserMulti)

| Value | Example | Accepted |
|---|---|---|
| E-mail address | `adele.vance@contoso.example.com` | yes |
| User principal name | `adele@contoso.example.com` | yes |
| Claims login name | `i:0#.f\|membership\|adele.vance@contoso.example.com` | yes |
| Name of a SharePoint group of the site | `Project Owners` | only if the field allows people **and groups** |
| Display name | `Adele Vance` | only with `options.resolveUserDisplayNames` (`-ResolveUserDisplayNames`); otherwise `user-identifier-invalid` |

Matching ignores case and surrounding spaces. By default display names are
rejected, because two people can have the same name.

How a user is found:

1. Among the site's users (loaded once per run), by e-mail address, login
   name and user principal name.
2. Otherwise through SharePoint's people picker, the read-only service the
   SharePoint UI uses. Only exact matches count, never the picker's
   suggestions of similar names.

If the field restricts selection to the members of a SharePoint group, a
user (or group) outside that group is the error
`user-not-in-selection-group`.

### Display names (opt-in)

A SharePoint export (for example an Excel export of a list) shows people by
display name. With `options.resolveUserDisplayNames: true` in the profile,
or `-ResolveUserDisplayNames` on the command line, such values are resolved
too. The rules are strict, so that a name never picks a guess:

1. A value that looks like an e-mail address or login name is always
   resolved as an identifier, never as a name.
2. A site group name still wins where the field allows groups.
3. Otherwise the value is looked up as a display name in **both** sources:
   the site's users (persons only, not groups or system accounts) and the
   tenant directory through the people picker (users only). Only an exact
   name counts, ignoring case and surrounding spaces; the picker's
   suggestions of similar names never do.
4. The persons from both sources are merged by account:
   - none → `user-not-found`;
   - more than one → `user-ambiguous` (two site users with the name, or a
     site user and a different person in the directory);
   - exactly one → that person. A site user who has left the directory
     still resolves from the site. A person who is only in the directory
     gets the warning `user-will-be-added`, as above.

The directory is asked once per distinct name and run, even when the site
has a match, because a namesake there makes the name ambiguous. The report
notes how many person values were matched by display name
([`displayNameMatches`](reports.md#json-report)); check them in the dry run
before a real import.

Names in the form `Vance, Adele` contain a comma: keep the default
`multiValueDelimiter` (`;`) with this option, never `,`.

### Users not yet in the site

A user the people picker finds, but who has never been added to the site,
is **valid with the warning `user-will-be-added`**. This is the documented
exception to "the importer only adds list items":

- In a **dry run**, nothing happens; the site's users stay unchanged.
- In a **real import**, after the confirmation and before the first item is
  written, each such user is added to the site once ("ensure user", what
  SharePoint does when you pick such a user in the UI). The import report
  lists every addition. If a user cannot be added, the records that need
  them fail with `user-ensure-failed`.

### Personal data in issues

Issue messages never contain the user value. The value is kept apart in the
issue, and reports show it only with `-IncludeValuesInReport`.

## Lookups (Lookup, LookupMulti)

A lookup value is matched against one field of the lookup list, the **key
field**:

- the field named in `options.lookupKeyFields` for the target field
  (parameter `-LookupKeyFields`), or
- the lookup field's own display field (usually `Title`).

```json
"options": {
  "lookupKeyFields": { "Project": "ProjectCode" }
}
```

With this profile, the value `P-0042` in a column mapped to `Project` finds
the item of the lookup list whose `ProjectCode` is `P-0042`, and the item's
ID is written.

| Key field type | Matching |
|---|---|
| Text, Choice | trimmed, ignoring case: ` beta ` finds `Beta` |
| Number, Integer | numerically, in the `culture` notation: `1.500,00` (de-DE), `1500` and the number 1500 find 1500 |
| ID (`ID`) | numerically |

Any other key field type (for example a Note or a Person field), or a key
field that does not exist, **stops the run before validation** with
`SPListImport.LookupKeyFieldInvalid`, naming the field. A lookup list that is
not in the site stops the run with `SPListImport.LookupListNotFound`.

No matching item is the error `lookup-not-found`; several matching items are
`lookup-ambiguous`, which states the number of matches (for example two
items titled `Alpha` and `alpha`). Choose a key field with unique values,
such as a project code, to avoid this.

### SharePoint export notation (opt-in)

A SharePoint list export (Export to Excel) writes a lookup value as
`Label;#ID`, and several values as `Alpha;#17;#Beta;#23`. With
`options.sharePointExportValues` (`-SharePointExportValues`), such a value is
read as its labels, `Alpha` and `Beta`. The IDs belong to the source list and
are ignored: each label is matched against the key field of the target's
lookup list as above, so a label the list does not have is still
`lookup-not-found`. Several pairs for a single-value Lookup field are
`multiple-values-not-allowed`.

A value is read this way only if it splits at `;#` into pairs whose second
part is a whole number; a leading or trailing `;#` is ignored. Any other
value is matched as it is. Without the option, `Alpha;#17` is matched as
written and gives `lookup-not-found`.

## Managed metadata (TaxonomyFieldType, TaxonomyFieldTypeMulti)

| Value | Example |
|---|---|
| Default label | `Germany` |
| Any other label of the term (synonym, other language) | `Deutschland` |
| Path of labels, separated by `>` | `Germany > Berlin`, `Europe > Germany > Berlin` |
| Term GUID | `0f8f5a2c-6c3e-4f63-9a51-3d1c2b4a5e6f` |

Labels match ignoring case. A path may start at any level: it must match the
end of the term's path, so `Germany > Berlin` finds `Europe > Germany >
Berlin`. `>` cannot occur in a term label, so a path is never mistaken for a
label. Only terms of the field's term set count, and only those below the
field's anchor term, if it has one.

| Problem | Code |
|---|---|
| No term matches (also in a term set that is open for new terms: no term is created) | `term-not-found` |
| The label is used at several positions, e.g. `Berlin` under `Germany` and under `USA > New Hampshire`; the message lists the paths | `term-ambiguous` |
| The term is deprecated | `term-deprecated` |
| The term is not available for tagging | `term-not-available` |

Use a path (`Germany > Berlin`) or the GUID to resolve an ambiguous label.
The terms are read by the term set's ID, one level of the term tree at a
time (the terms of a level with their labels, then their child terms). This
needs no term group. If it fails, the tool finds the term group (directly,
or by searching the groups one at a time and skipping groups whose term
sets cannot be read) and reads the terms with `Get-PnPTerm`. Terms are only
read, never created.

A term set that cannot be read (missing, or no term store permission) stops
the run with `SPListImport.TermSetUnavailable`. A missing term set is
reported as not found. Otherwise the message names the term store and term
set IDs and every step that failed, with the exception type and message,
for example:

```text
The terms of the managed metadata field 'SiteAffected' cannot be read
(term store 2f6b..., term set 9c1d...): reading the term tree by ID failed:
ArgumentOutOfRangeException: ...; loading the terms with Get-PnPTerm (term
group 41aa...) failed: ... Run with -Verbose for the full exceptions.
```

`-Verbose` shows each step and the full exceptions, stack traces included.

## Issue codes

| Code | Severity | Field types |
|---|---|---|
| `user-identifier-invalid` | Error | User, UserMulti |
| `user-not-found` | Error | User, UserMulti |
| `user-ambiguous` | Error | User, UserMulti |
| `user-not-in-selection-group` | Error | User, UserMulti |
| `user-will-be-added` | Warning | User, UserMulti |
| `user-ensure-failed` | Error | User, UserMulti (real import only) |
| `lookup-not-found` | Error | Lookup, LookupMulti |
| `lookup-ambiguous` | Error | Lookup, LookupMulti |
| `term-not-found` | Error | TaxonomyFieldType, TaxonomyFieldTypeMulti |
| `term-ambiguous` | Error | TaxonomyFieldType, TaxonomyFieldTypeMulti |
| `term-deprecated` | Error | TaxonomyFieldType, TaxonomyFieldTypeMulti |
| `term-not-available` | Error | TaxonomyFieldType, TaxonomyFieldTypeMulti |

## Known limitations

- **Nested groups:** the selection-group check sees the direct members of
  the SharePoint group only. A user who is a member through a Microsoft
  Entra ID security group inside it gets `user-not-in-selection-group`,
  although SharePoint might accept them. False errors are safer than false
  successes.
- **Large lookup lists:** lookup lists with up to 5,000 items are loaded
  once (ID and key field only). Larger lists are queried in batches for the
  distinct values only; their key field should be indexed, or SharePoint may
  refuse the queries. The import warns when it is not.
- **Lookups into other sites** are not supported (SharePoint does not
  support them across site collections; lists in other subsites are not
  supported in V1).
- **Lookup values for items created by the same import** cannot be resolved:
  all values are resolved before the first item is written.
- Users are resolved only as far as the site's people picker sees them
  (sharing and guest settings of the tenant apply).
- A user the people picker resolves can still fail at write time (for
  example a blocked account); that record then fails in the write stage.
