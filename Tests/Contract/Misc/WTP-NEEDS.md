# WTP needs of the Misc batch

Covered now (t_Drops.m): Q-A-0263, Q-A-0264, through
`-dropPayload:inWindow:atPoint:`.

Still open:

| Card | Missing | Why it stays open |
|---|---|---|
| Q-C-0035, Q-C-0046 | observe the background picture alias | `-setViewOption:toValue:ofWindow:` exists, but the old application builds the alias from the volume list, which does not resolve in the isolated session, so no record is written |
| Q-B-0018 | which icon an item shows | needs per-item icon identity; not worth a method |
| Q-B-0189, Q-B-0190 | open a Dock stack | needs a Dock fixture with a folder tile and a stack style, not a method |
| Q-B-0211 | per-window redraw counter | internal counter |
| Q-A-0153 | navigate a browsing window into a subfolder, then remove a folder between | needs a navigate-in-place call; single use |

Not testable black-box, no WTP change helps: Q-A-0006 (needs a cloud mount),
Q-B-0015 (needs a squashfs writer for a fixture; none in the chroot),
Q-B-0228 (needs a second app instance started without -d; belongs in
Tools/ab, not in a WTP test), Q-C-0058 and Q-C-0060 (need a snapshot
file system and the external snapshot job).
