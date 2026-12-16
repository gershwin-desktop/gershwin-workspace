# WTP needs of the Viewers batch

Card, what is missing, the WTP method it would extend.  `t_NeedsWTP.m` has a
skipping set for each of them (Q-C-0108 skips inside `t_Keyboard.m`).

| Card | Missing | Would extend |
|---|---|---|
| Q-B-0244 | create and open a saved search (smart folder) | `-openFolder:newBrowser:` accepting a saved search, or `-createSavedSearch:` |
| Q-C-0077, Q-C-0090 | frame of the preview/inspector pane | window description key `previewFrame` |
| Q-C-0092, Q-C-0122, Q-C-0125 | toolbar items with enabled state, typing into the search field | `-toolbarItemsInWindow:`, `-typeIntoSearchField:inWindow:` |
| Q-C-0094 | scroll offset of a viewer | window description key `scrollOffset`, `-setScrollOffset:ofWindow:` |
| Q-C-0107, Q-C-0109 | right click at a point, resulting menu | `-contextMenuAtPoint:inWindow:` |
| Q-C-0108 | the flow view as a view type | `-setViewType:ofWindow:` accepting `WTPViewTypeFlow` (answers "unsupported: view type" today; the test already runs when it works) |
| Q-C-0115, Q-C-0117, Q-C-0118, Q-C-0119, Q-C-0120 | sidebar rows, highlight, activation with modifiers, mount events | `-sidebarItemsInWindow:`, `-activateSidebarItem:inWindow:modifiers:`, a mount simulation |
| Q-C-0126 | path menu contents and identity | `-pathMenuItemsInWindow:` |
| Q-C-0128 | toolbar customisation and its stored configuration | `-customizeToolbar`; the defaults key is readable from the file |
| Q-C-0130 | hover (dwell) during a drag and the drop confirmation panel | `-dragItems:...` with a dwell parameter |
| Q-C-0142 | running open animations and their source icon | `-animations` |
| Q-C-0145 | a network service entry in a listing | a way to inject a service into the browser |
