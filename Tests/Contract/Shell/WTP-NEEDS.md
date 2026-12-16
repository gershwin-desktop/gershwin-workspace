# WTP needs of the Shell batch

| Card | What is missing | WTP method it would extend |
|---|---|---|
| Q-B-0098 | -itemsInWindow: answers an empty list for the desktop window although the desktop shows the root disk and the files of the Desktop folder; the order root and volumes first cannot be read | -itemsInWindow: for kind desktop |
| Q-B-0203 | same: desktop icon frames, selection and dimming are not reported | -itemsInWindow: for kind desktop |
| Q-B-0217 | a query of the mounted volumes as each of sidebar, desktop and Get Info show them, to check that they agree | new -volumes (name, path, mounted by whom) |
| Q-B-0089 | the items of the window context menu (the menu bar half is tested) | new -contextMenuItemsInWindow:selection: |
| Q-B-0079 | moving one icon inside an icon view, so the icon position write can be compared with the DS_Store oracle | new -moveItem:inWindow:toPoint: |
| Q-B-0107 | no Eject item exists in the menus for a selected root disk, and the desktop disk cannot be selected | -itemsInWindow: for desktop plus Eject in -menuItemsUnder: |
| Q-B-0111 | start the application with a scratch HOME missing the standard folders | fixture: restart with scratch HOME |
| Q-B-0239 | start the application while an X11 client is already running | fixture: start with prior clients |
| Q-C-0237 | read the controls of the Dock preference panel | new -panelControls: |
| Q-C-0220 | observe the time at which network discovery starts after launch | fixture: restart, -operations style query for discovery |
