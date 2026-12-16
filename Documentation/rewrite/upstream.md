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

## NSBrowser: item-based delegate receives the cell value, not the item

- Found by: T-013 spike (`Documentation/rewrite/spikes.md`).
- Where: libs-gui `NSBrowser.m`, `-_itemForColumn:` for columns above 0
  without bindings returns `[cell objectValue]`.
- Effect: a delegate that returns the name from `objectValueForItem:` gets
  that string back in `numberOfChildrenOfItem:` and `child:ofItem:`, and
  selecting a folder raises.
- Expected: the item the delegate returned from `child:ofItem:`, as the
  bound code path keeps per column.
- Workaround in the rewrite: the item is the cell's object value and its
  description is the shown name.


## NSMenu: key equivalents walk past a list the delegate shortened

- Found by: Q-B-0096 contract test (`Tests/Contract/Misc/t_Navigation.m`).
- Where: libs-gui `NSMenu.m`, `-performKeyEquivalent:` reads
  `[_items count]` before `[self update]` lets the delegate's
  `menuNeedsUpdate:` change the menu.
- Effect: a delegate that removes items there makes the loop index past
  the end; the range exception escapes the key event.  Both apps hit it
  with Go > Recent Folders after a listed folder was deleted.
- Expected: the count read after the update, as the delegate may change
  the menu (Open With, Recent Folders).
- Workaround in both apps: the parent Go menu is the delegate, so the list
  is rebuilt before the walk reads its count.
