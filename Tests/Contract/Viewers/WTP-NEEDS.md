# WTP needs of the Viewers batch

Covered now (t_Pointer.m, t_Keyboard.m): Q-C-0092, Q-C-0094, Q-C-0107,
Q-C-0108, Q-C-0109, Q-C-0122, Q-C-0125, through `-toolbarItemsInWindow:`,
`-typeIntoSearchField:inWindow:`, `-contextMenuItemsAtPoint:inWindow:`,
`-scrollWindow:toOffset:` and the `scrollOffset` window key.
Q-C-0108 in Item Flow (t_ItemFlow.m) through the `flowFrame` and
`flowFront` window keys and real pointer events.

Still open.  `t_NeedsWTP.m` has a skipping set for each; none is worth a
method of its own.

| Card | Missing | Why it stays open |
|---|---|---|
| Q-B-0244 | create and open a saved search | needs a fixture for the stored search, not a query |
| Q-C-0077, Q-C-0090 | frame of the preview pane | layout detail of one implementation |
| Q-C-0115, Q-C-0117, Q-C-0118, Q-C-0119, Q-C-0120 | sidebar rows, highlight, activation, mount events | would need a sidebar query plus a mount simulation |
| Q-C-0126 | path menu contents | single use |
| Q-C-0128 | toolbar customisation | single use |
| Q-C-0130 | hover during a held drag | needs a live drag session with a pointer grab |
| Q-C-0142 | running open animations | internal hook |
| Q-C-0145 | a network service entry in a listing | needs a service fixture |
