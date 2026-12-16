# WTP needs of the Items batch

Card, what is missing, which WTP method it would extend.

- Q-A-0032: to set a folder's background picture. Missing: setBackgroundPicture:ofWindow: (view option), then read the icvp record.
- Q-A-0033: to show, hide and reorder list columns. Missing: setListColumns:ofWindow: (names, visibility, order).
- Q-A-0066: to set a comment on an item. Missing: setComment:forItem: (the Get Info comment field).
- Q-A-0067: to comment a locked file and see it locked again. Missing: setComment:forItem: plus a lock flag on the fixture.
- Q-A-0108: to answer the merge confirmation panel and check the clash prompts. Missing: answerPanel:inWindow: (press a named button of a modal panel).
- Q-A-0158: to observe the drag picture window while a drop confirmation is shown. Missing: windows of kind drag-image plus a drag that can be held (dragItems:...hold:).
- Q-A-0174: to search by file content, with and without an index. Missing: setSearchScope:criteria:inWindow: (content, indexed or not).
- Q-A-0178: to drop at a point and see where the new icons land. Missing: dragItems:inWindow:toPoint: (a screen point in the target window).
- Q-A-0183: to scroll away from a selection, then change the folder. Missing: scrollWindow:to: and a visible-rect query (WTPItemVisible exists, scrolling does not).
- Q-A-0194: to click the background and rubber-band select. Missing: mouseEvent:atPoint:inWindow: (down, drag, up, with modifiers).
- Q-A-0195: to right-click or Control-click an icon. Missing: mouseEvent:atPoint:inWindow: with button and modifiers, and the context menu items.
- Q-A-0197: to double click, and drag on the second press. Missing: mouseEvent:atPoint:inWindow: with click counts and timing.
- Q-A-0212: to show a folder again in a column view and watch the scroll. Missing: column scroll offsets in windows (a columns query).
- Q-A-0213: to select a file and a folder in a column view and count columns. Missing: columnsInWindow: (each column's folder or preview).
- Q-A-0215: to option-drag a column resize grip. Missing: mouseEvent:atPoint:inWindow: and column widths from columnsInWindow:.
- Q-A-0216: to fly an item to the Trash from a column view. Missing: operation animation hooks; the contract is the same ColumnLayout lookup by path.
- Q-A-0257: to click or drag a list header. Missing: mouseEvent:atPoint:inWindow: and the sort column of a list window.
- Q-A-0306: to hover a file drag over a folder. Missing: dragItems:inWindow:hoverOver:forSeconds: and the windows it opens.
- Q-C-0207: to select on the Desktop and arrow through it in Look Inside. Missing: selectItems:inWindow: for the Desktop window (the viewer half is tested in t_LookInside).

## Untestable black-box (no test written)

- Q-A-0098 (race half): that a set-user-ID bit never exists under another owner is a window of microseconds; the end state (owner, permissions) is tested.
- Q-A-0113: needs a device whose flush can be delayed and a stop issued during it.
- Q-A-0124: the placement of a not yet shown panel by the window manager cannot be told apart from explicit placement after the fact, and a copy long enough to observe the panel is timing dependent.
- Q-A-0127: the bookmark header layout is read, not written, by the application; only a background-picture alias made by the Finder exercises it, and WTP cannot show the picture.
- Q-A-0129: the alias record the application writes carries no CNID path tag on Linux, so there is nothing to compare.
- Q-A-0145: the offer fixed on entry needs a drag held over a view; the copy-instead-of-move half needs a read-only volume (a read-only folder instead raises a modal question the protocol cannot answer).
