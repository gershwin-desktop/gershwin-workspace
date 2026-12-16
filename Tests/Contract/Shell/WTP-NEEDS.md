# WTP needs of the Shell batch

Covered now (t_Desktop.m): Q-B-0089, Q-B-0098, Q-B-0107, Q-B-0203, through
desktop support in `-itemsInWindow:` and `-selectItems:inWindow:`,
`-contextMenuItemsAtPoint:inWindow:` and `-performContextMenuItem:atPoint:inWindow:`.

Still open:

| Card | Missing | Why it stays open |
|---|---|---|
| Q-B-0217 | volumes as each of sidebar, desktop and Get Info show them | needs a sidebar query and a mount fixture |
| Q-B-0079 | moving one icon, comparing the icon position record | `-mouse:` refuses a drag that starts on an item; the drop-at-point route is not tested yet |
| Q-B-0111 | start with a scratch HOME missing the standard folders | fixture: restart |
| Q-B-0239 | start while an X11 client is already running | fixture: restart |
| Q-C-0237 | controls of the Dock preference panel | single use |
| Q-C-0220 | time network discovery starts after launch | fixture: restart |
