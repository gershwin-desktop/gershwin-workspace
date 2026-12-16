# Rewrite coverage

Where the safety net stands (PLAN.md section 4.4).  Generated from
`quirks/triage-*.tsv` on 2026-12-16; regenerate after each batch of tests.

## Quirk cards

853 cards in three files (`quirks/A-fsnode-operation.md`,
`quirks/B-app-desktop-dock.md`, `quirks/C-viewers-panels.md`).

| Decision | Cards |
|---|---:|
| carry (our own rule, kept as is) | 365 |
| keep-spec (Finder, file formats, EWMH, OS behaviour) | 179 |
| design-away (the new architecture removes the cause) | 149 |
| isolate-external (named workaround, bug report draft) | 110 |
| duplicate | 32 |
| drop | 18 |

| Test status | Cards |
|---|---:|
| pinned by a test that checks the behaviour | 213 |
| partly pinned | 227 |
| no test | 413 |

The test status comes from reading test assertions, not all of them in
full, so "partly" and "no test" are upper bounds.

## Tests still to write

602 kept cards (not dropped, not duplicates) are not fully pinned yet:

| How they can be checked | Cards |
|---|---:|
| unit test of a reusable pure function | 291 |
| contract test through WTP | 123 |
| file effect (bytes on disk) | 56 |
| manual or pixel golden only | 132 |

## Areas at parity

None yet.  An area is listed here once its gate in PLAN.md section 4.4
is met.
