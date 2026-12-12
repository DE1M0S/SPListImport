# Tasks

## 1. Format selection

- [x] 1.1 Register `.txt` for the `tsv` adapter (D1); a test shows `export.txt` read as tab-delimited without `-Format`, including a UTF-16 LE file with byte-order mark (new fixture `tests/Fixtures/tabular/unicode-text.txt`)
- [x] 1.2 Add the `.txt` header-line guard (D2) with the error `TextFileNotTabDelimited`; tests cover a comma header failing before connecting (mocked PnP not called), `-Delimiter ','` reading it, `-Format tsv` skipping the guard, and a single-column `.txt`
- [x] 1.3 Update `docs/sources/tabular.md` (extension table, "Not supported" sentence, the example that passes `-Format tsv`, error table) and verify the examples match the tests

## 2. Wrap-up

- [x] 2.1 README "Changed" note; run `pwsh ./build/Invoke-Checks.ps1` and verify all checks pass; update `TODO.md` (remove the "Later" item, add a Done entry)

## Workflow follow-up

- Archive after the user merges the implementation PR (no tenant needed).
