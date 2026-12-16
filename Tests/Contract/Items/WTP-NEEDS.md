# WTP needs of the Items batch

Covered now (t_Gestures.m, t_LookInside.m, t_Search.m): Q-A-0108, Q-A-0178,
Q-A-0183, Q-A-0194, Q-A-0195 (plain right click), Q-A-0197, Q-A-0213,
Q-C-0207, through `-mouse:inWindow:`, `-contextMenuItemsAtPoint:inWindow:`,
`-scrollWindow:toOffset:`, `-dropPayload:inWindow:atPoint:`,
`-columnsInWindow:` and desktop support in `-itemsInWindow:` and
`-selectItems:inWindow:`.  The merge question is answered with
`-pressButton:inWindow:` on the modal panel.

Still open:

- Q-A-0032, Q-A-0033: `-setViewOption:toValue:ofWindow:` exists (list columns, background picture); the tests that read the parent store back are not written yet. The background picture record cannot be observed in the isolated session, because the old application builds its alias from the volume list.
- Q-A-0066, Q-A-0067: comment and lock live in the Inspector, a separate application.
- Q-A-0158, Q-A-0306: need a drag that is held (pointer grab, dwell).
- Q-A-0174: search scope and index choice.
- Q-A-0212: showing a folder again without a scroll; not reachable.
- Q-A-0215: the column resize grip geometry is not exposed.
- Q-A-0216: operation animation hooks.
- Q-A-0257: list header frames and the sort column are not exposed.
- Control-click on an icon (part of Q-A-0195) is refused by `-mouse:`.

## Untestable black-box (no test written)

- Q-A-0098 (race half): that a set-user-ID bit never exists under another owner is a window of microseconds; the end state (owner, permissions) is tested.
- Q-A-0113: needs a device whose flush can be delayed and a stop issued during it.
- Q-A-0124: the placement of a not yet shown panel by the window manager cannot be told apart from explicit placement after the fact, and a copy long enough to observe the panel is timing dependent.
- Q-A-0127: the bookmark header layout is read, not written, by the application; only a background-picture alias made by the Finder exercises it, and WTP cannot show the picture.
- Q-A-0129: the alias record the application writes carries no CNID path tag on Linux, so there is nothing to compare.
- Q-A-0145: the offer fixed on entry needs a drag held over a view; the copy-instead-of-move half needs a read-only volume (a read-only folder instead raises a modal question the protocol cannot answer).
