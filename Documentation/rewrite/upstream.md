# Bug report drafts for causes outside Workspace

By decision 3 nothing outside this repository is changed: every external
cause stays an isolated workaround with its quirk ID, and these drafts
are for the maintainers of the components.  Reproductions are derived
from the quirk cards and must be confirmed on a current build before a
draft is sent.

| File | Drafts | Components |
|---|---:|---|
| `upstream-A.md` (FSNode, operations, frameworks, tools) | 22 | libs-base, libs-gui, libs-back, WindowManager |
| `upstream-B.md` (app shell, desktop, Dock) | 27 | libs-base, libs-gui, libs-back, WindowManager, Menu; OS notes |
| `upstream-C.md` (viewers and panels) | 18 | libs-gui, libs-back, WindowManager, Menu, libs-base; OS notes |

The three files were written separately, so the same defect can appear in
more than one (for example toolbar validation in libs-gui, or the
`findWindowAt` stub in libs-back).  Merging them into one list per
component is the next step before anything is sent.
