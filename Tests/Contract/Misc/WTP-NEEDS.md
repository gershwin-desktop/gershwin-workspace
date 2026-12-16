# WTP needs of the Misc batch

| Card | What is missing | Extends |
|---|---|---|
| Q-A-0263 | drop a URL/text from outside the app onto a folder window | `-dragItems:...` (add a pasteboard payload variant, e.g. `-dropText:onPath:`) |
| Q-A-0264 | same | same |
| Q-C-0035, Q-C-0046 | set a folder's background picture | new `-setBackgroundPicture:ofWindow:` |
| Q-B-0018 | which icon an item shows (generic or preview) | new item key `WTPItemIconKind` in `-itemsInWindow:` |
| Q-B-0189 (stack half) | open a Dock stack and list its items | new `-stackItems...` |
| Q-B-0190 | stack scroller state | same, plus a scroller key |
| Q-B-0211 | per-window redraw counter; hide the desktop | new `-redrawCountOfWindow:`, `-setDesktopVisible:` |
| Q-A-0153 (view below its window folder) | navigate a browsing window into a subfolder, then remove a folder between | `-openFolder:inWindow:` |

Not testable black-box, no WTP change helps: Q-A-0006 (needs a cloud mount),
Q-B-0015 (needs a squashfs writer for a fixture; none in the chroot),
Q-B-0228 (needs a second app instance started without -d; belongs in
Tools/ab, not in a WTP test), Q-C-0058 and Q-C-0060 (need a snapshot
file system and the external snapshot job).
