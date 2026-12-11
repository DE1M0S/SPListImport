# Design

## Context

See proposal.md (Why). Today `Import-SPListData` (`src/SPListImport.psm1`)
declares the five parameters and passes them into the options object
(`src/Core/Options.ps1` maps them to `run.interactiveMapping`,
`run.preview`, `run.saveProfile`, `run.resumeFrom`, `run.includeUnknown`).
No stage reads those options. The cmdlet body reads the profile first,
builds the options, checks the required inputs and then calls the engine.
Run-level errors are `ErrorRecord`s with a stable ID built by
`New-ImportError` (skeleton design D6).

## Goals / Non-Goals

**Goals:** one place that knows which parameters are reserved, checked
first, so that later changes un-reserve a parameter by deleting one entry.

**Non-Goals:** making the options builder or the report aware of reserved
parameters. They stay in the options object as they are, because the
changes that implement them will need those keys.

## Decisions

### D1: A reserved-parameter table, checked first in the cmdlet

A script-scoped table in `src/Core/` maps each reserved parameter name to
the feature it waits for (`mapping assistance`, `import resume`). An
`Assert-ImportParameterImplemented` function takes `$PSBoundParameters` and
throws `SPListImport.ParameterNotImplemented` for the first reserved
parameter that requests something. The cmdlet calls it as its first
statement, before `Read-ImportProfile`.

- Why first: the spec requires failing before the profile is read. An
  invalid profile must not hide the more basic problem, and a reserved
  parameter must never reach a stage.
- Rejected: checking in `Get-ImportOption` or the engine. Both run after
  the profile is read.
- Rejected: removing the parameters until the features land. The surface
  was declared on purpose (skeleton D3), and removing them would leave a
  bare "parameter not found" error that does not explain anything.
- Rejected: a warning instead of an error. `-ResumeFrom -Execute` would
  still create duplicates; only stopping prevents that.

### D2: What counts as "requested"

- A switch counts when it is bound and `$true`. `-Preview:$false` is a
  no-op, so callers that forward switches generically
  (`-Preview:$doPreview`) keep working.
- A string parameter (`-ResumeFrom`, `-SaveProfile`) counts when it is
  bound, even with an empty string. Passing it at all signals the intent.
- If several reserved parameters are given, the message names all of them,
  so the user does not fix them one by one.

### D3: Message

`The parameter -ResumeFrom is reserved for import resume, which is not
implemented yet. It has no effect, so the run was stopped before anything
was read. Run the import without it.` For several parameters, one sentence
lists them with their features. The message contains no parameter values,
because paths can contain user names (import-reporting D5).

### D4: Help text

Each reserved parameter's `.PARAMETER` help starts with `Not implemented
yet: using it stops the run.`, followed by the planned behavior and the
change that will implement it. A unit test reads the help through
`Get-Help` and checks the marker for every entry of the table, so the table
and the help cannot drift apart.

### D5: Hand-over to the implementing changes

`add-mapping-assistance` and `add-import-resume` each get a task: "Remove
your parameters from the reserved-parameter table and their help marker."
When the last entry is gone the table stays, empty, for future reserved
parameters.

## Risks / Trade-offs

- [A script that passes a reserved parameter breaks] → intended. Such a
  script relies on behavior that never existed. The error says how to fix
  it (drop the parameter).
- [A later change forgets to un-reserve its parameter] → its own tests fail,
  because the parameter is rejected. D5 puts the task in its task list.

## Migration Plan

None: no data or file format changes. Rollback is reverting the commit.
