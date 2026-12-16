# Resource audit summary (T-002)

Generated from `git ls-files` at HEAD (commit 49a5003a) and the upstream GWorkspace bare clone. Full per-item detail is in `Documentation/rewrite/resources.tsv` (one row per item; a `.gorm`, `.nib` or `.rtfd` directory is one item). Source files (`.m .h .c .sh .py .md`), build templates and configure scripts (`GNUmakefile*`, `Makefile*`, `*.make`, `*.mk`, `*.in`, `*.ac`, `configure`, `aclocal.m4`) are excluded.

## Method

- **gpl**: blob identical to any blob in upstream history; or same path (else same file name in a same-named parent directory) as an upstream file, added in a root commit, text similarity >= 90 percent (SequenceMatcher). For `.strings`: more than half of the key/value lines (exact line match) appear in the upstream file of the same name and language.
- **ours**: first added after the three root commits by probonopd or Joe Maloney, with no upstream match.
- **check**: root-commit file with no upstream match or only partial similarity; or added later by a listed contributor (mrtonik, wainohito, pkgdemon/pkdemon, Nick Ermakov); or added later by someone outside the ours list.
- Bundles: class is `gpl` if any child file is gpl (taint rule, conservative); otherwise the worst child class. The bundle row lists children by class in its reason column.
- Caveat: a tiny file (under 64 bytes) that is byte-identical to upstream is not evidence of copying; these are listed in the section below.

## Counts per class

Total items: 710 (files and bundles).

| class | items |
|---|---|
| gpl | 399 |
| check | 56 |
| ours | 255 |

## Counts per kind and class

| kind | gpl | check | ours | total |
|---|---|---|---|---|
| image-tiff | 198 | 0 | 15 | 213 |
| other | 55 | 3 | 58 | 116 |
| plist | 50 | 2 | 7 | 59 |
| strings | 6 | 26 | 24 | 56 |
| image-png | 10 | 1 | 31 | 42 |
| test-metadata | 33 | 0 | 0 | 33 |
| appledouble-fixture | 0 | 0 | 30 | 30 |
| text | 6 | 0 | 23 | 29 |
| ds_store-fixture | 0 | 4 | 24 | 28 |
| gorm | 22 | 0 | 0 | 22 |
| uitest-script | 0 | 7 | 13 | 20 |
| image-svg | 0 | 0 | 14 | 14 |
| rtfd | 9 | 0 | 0 | 9 |
| vcs-ignore | 1 | 1 | 5 | 7 |
| version-file | 4 | 0 | 0 | 4 |
| tooling-config | 0 | 3 | 0 | 3 |
| config | 0 | 2 | 1 | 3 |
| marker | 3 | 0 | 0 | 3 |
| alias-fixture | 0 | 0 | 3 | 3 |
| recipe | 0 | 0 | 3 | 3 |
| image-icns | 0 | 3 | 0 | 3 |
| data-tsv | 0 | 0 | 2 | 2 |
| hex-fixture | 0 | 0 | 2 | 2 |
| manpage | 0 | 2 | 0 | 2 |
| image-xpm | 1 | 0 | 0 | 1 |
| pdf | 1 | 0 | 0 | 1 |
| steptalk-script | 0 | 1 | 0 | 1 |
| nib | 0 | 1 | 0 | 1 |

## Images

Image items (tiff, png, icns, svg, jpeg, gif, xpm, pdf): 274. gpl: 210. check: 4. ours: 60.

Images that need redrawing for a clean BSD-2-Clause tree: all `gpl` images (identical to upstream) and the `check` images that cannot be shown to be ours. The gpl images by tree:

| tree | gpl images | check images |
|---|---|---|
| Apps_wrappers | 173 | 0 |
| Workspace | 22 | 4 |
| GWMetadata | 10 | 0 |
| FSNode | 3 | 0 |
| Documentation | 1 | 0 |
| Operation | 1 | 0 |

`Apps_wrappers/` (269 items, all gpl) is a collection of per-application wrapper bundles whose icons come from the third-party applications and from upstream. None of it is needed in the rewrite; the icons are dropped or redrawn.

Gpl images under `Workspace/` and `FSNode/` (the ones the rewrite actually ships):

- `FSNode/Resources/Images/FolderOpen.tiff`
- `FSNode/Resources/Images/HardDisk.tiff`
- `FSNode/Resources/Images/HardDiskOpen.tiff`
- `GWMetadata/Preferences/MDIndexing.tiff`
- `GWMetadata/Preferences/Resources/Images/applications.tiff`
- `GWMetadata/Preferences/Resources/Images/documents.tiff`
- `GWMetadata/Preferences/Resources/Images/folders.tiff`
- `GWMetadata/Preferences/Resources/Images/images.tiff`
- `GWMetadata/Preferences/Resources/Images/movies.tiff`
- `GWMetadata/Preferences/Resources/Images/music.tiff`
- `GWMetadata/Preferences/Resources/Images/pdfdocs.tiff`
- `GWMetadata/Preferences/Resources/Images/plainfiles.tiff`
- `GWMetadata/Preferences/Resources/Images/sources.tiff`
- `Operation/Resources/Images/Operation.tiff`
- `Workspace/Resources/Icons/FileIcon_WebLink.tiff`
- `Workspace/Resources/Icons/FileManager.tiff`
- `Workspace/Resources/Icons/RightArr.tiff`
- `Workspace/Resources/Icons/add.tiff`
- `Workspace/Resources/Icons/anim-logo-0.tiff`
- `Workspace/Resources/Icons/anim-logo-1.tiff`
- `Workspace/Resources/Icons/anim-logo-2.tiff`
- `Workspace/Resources/Icons/anim-logo-3.tiff`
- `Workspace/Resources/Icons/anim-logo-4.tiff`
- `Workspace/Resources/Icons/anim-logo-5.tiff`
- `Workspace/Resources/Icons/anim-logo-6.tiff`
- `Workspace/Resources/Icons/anim-logo-7.tiff`
- `Workspace/Resources/Icons/common_ArrowLeftH.tiff`
- `Workspace/Resources/Icons/common_ArrowRightH.tiff`
- `Workspace/Resources/Icons/page.tiff`
- `Workspace/Resources/Icons/pause.tiff`
- `Workspace/Resources/Icons/play.tiff`
- `Workspace/Resources/Icons/remove.tiff`
- `Workspace/Resources/Icons/stop.tiff`
- `Workspace/Resources/Icons/switchOff.tiff`
- `Workspace/Resources/Icons/switchOn.tiff`
- `Workspace/Resources/Icons/watch.tiff`

Check-class images (need a decision):

- `Workspace/Resources/Icons/CD.icns` - root import (2113dea3) with no upstream file of the same name or content
- `Workspace/Resources/Icons/Eject.icns` - root import (2113dea3) with no upstream file of the same name or content
- `Workspace/Resources/Icons/Network.icns` - root import (2113dea3) with no upstream file of the same name or content
- `Workspace/Resources/Icons/Workspace.png` - root import (2113dea3) with no upstream file of the same name or content

## Gorm, nib and rtfd bundles

| bundle | kind | class | reason |
|---|---|---|---|
| `GWMetadata/Preferences/Resources/English.lproj/MDIndexing.gorm` | gorm | gpl | bundle of 3 files: gpl 3, ours 0, check 0; gpl children: data.classes, data.info, objects.gorm |
| `GWMetadata/Preferences/Resources/English.lproj/StartAppWin.gorm` | gorm | gpl | bundle of 2 files: gpl 2, ours 0, check 0; gpl children: data.classes, objects.gorm |
| `GWMetadata/README.rtfd` | rtfd | gpl | bundle of 3 files: gpl 2, ours 0, check 1; gpl children: pref1.tiff, pref2.tiff |
| `Workspace/Finder/Modules/FModuleAnnotations/Resources/FModuleAnnotations.gorm` | gorm | gpl | bundle of 3 files: gpl 3, ours 0, check 0; gpl children: data.classes, data.info, objects.gorm |
| `Workspace/Finder/Modules/FModuleContents/Resources/FModuleContents.gorm` | gorm | gpl | bundle of 3 files: gpl 3, ours 0, check 0; gpl children: data.classes, data.info, objects.gorm |
| `Workspace/Finder/Modules/FModuleCrDate/Resources/FModuleCrDate.gorm` | gorm | gpl | bundle of 3 files: gpl 3, ours 0, check 0; gpl children: data.classes, data.info, objects.gorm |
| `Workspace/Finder/Modules/FModuleKind/Resources/FModuleKind.gorm` | gorm | gpl | bundle of 3 files: gpl 3, ours 0, check 0; gpl children: data.classes, data.info, objects.gorm |
| `Workspace/Finder/Modules/FModuleModDate/Resources/FModuleModDate.gorm` | gorm | gpl | bundle of 3 files: gpl 3, ours 0, check 0; gpl children: data.classes, data.info, objects.gorm |
| `Workspace/Finder/Modules/FModuleName/Resources/FModuleName.gorm` | gorm | gpl | bundle of 3 files: gpl 3, ours 0, check 0; gpl children: data.classes, data.info, objects.gorm |
| `Workspace/Finder/Modules/FModuleOwner/Resources/FModuleOwner.gorm` | gorm | gpl | bundle of 3 files: gpl 3, ours 0, check 0; gpl children: data.classes, data.info, objects.gorm |
| `Workspace/Finder/Modules/FModuleSize/Resources/FModuleSize.gorm` | gorm | gpl | bundle of 3 files: gpl 3, ours 0, check 0; gpl children: data.classes, data.info, objects.gorm |
| `Workspace/Resources/English.lproj/BrowserViewerPref.gorm` | gorm | gpl | bundle of 3 files: gpl 3, ours 0, check 0; gpl children: data.classes, data.info, objects.gorm |
| `Workspace/Resources/English.lproj/DefEditorPref.gorm` | gorm | gpl | bundle of 3 files: gpl 3, ours 0, check 0; gpl children: data.classes, data.info, objects.gorm |
| `Workspace/Resources/English.lproj/DefSortOrderPref.gorm` | gorm | gpl | bundle of 2 files: gpl 2, ours 0, check 0; gpl children: data.classes, objects.gorm |
| `Workspace/Resources/English.lproj/DesktopPref.gorm` | gorm | gpl | bundle of 3 files: gpl 2, ours 0, check 1; gpl children: data.classes, data.info |
| `Workspace/Resources/English.lproj/DesktopPref.nib` | nib | check | bundle of 3 files: gpl 0, ours 0, check 3 |
| `Workspace/Resources/English.lproj/FindModuleView.gorm` | gorm | gpl | bundle of 3 files: gpl 3, ours 0, check 0; gpl children: data.classes, data.info, objects.gorm |
| `Workspace/Resources/English.lproj/Help/BViewer.rtfd` | rtfd | gpl | bundle of 4 files: gpl 4, ours 0, check 0; gpl children: TXT.rtf, browsing.tiff, dummy.tiff, views.tiff |
| `Workspace/Resources/English.lproj/Help/Desktop.rtfd` | rtfd | gpl | bundle of 2 files: gpl 2, ours 0, check 0; gpl children: FileManager.tiff, TXT.rtf |
| `Workspace/Resources/English.lproj/Help/Dock.rtfd` | rtfd | gpl | bundle of 3 files: gpl 3, ours 0, check 0; gpl children: TXT.rtf, dock.tiff, dummy.tiff |
| `Workspace/Resources/English.lproj/Help/History.rtfd` | rtfd | gpl | bundle of 2 files: gpl 2, ours 0, check 0; gpl children: FileManager.tiff, TXT.rtf |
| `Workspace/Resources/English.lproj/Help/Preferences.rtfd` | rtfd | gpl | bundle of 2 files: gpl 2, ours 0, check 0; gpl children: TXT.rtf, dummy.tiff |
| `Workspace/Resources/English.lproj/Help/Recycler.rtfd` | rtfd | gpl | bundle of 6 files: gpl 6, ours 0, check 0; gpl children: Recycler-content.tiff, Recycler-drag.tiff, Recycler.tiff, RecyclerFull.tiff, TXT.rtf, dummy.tiff |
| `Workspace/Resources/English.lproj/Help/RunExternal.rtfd` | rtfd | gpl | bundle of 3 files: gpl 3, ours 0, check 0; gpl children: Run-panel.tiff, TXT.rtf, dummy.tiff |
| `Workspace/Resources/English.lproj/Help/Workspace.rtfd` | rtfd | gpl | bundle of 2 files: gpl 2, ours 0, check 0; gpl children: FileManager.tiff, TXT.rtf |
| `Workspace/Resources/English.lproj/HiddenFilesPref.gorm` | gorm | gpl | bundle of 2 files: gpl 2, ours 0, check 0; gpl children: data.classes, objects.gorm |
| `Workspace/Resources/English.lproj/HistoryPref.gorm` | gorm | gpl | bundle of 3 files: gpl 3, ours 0, check 0; gpl children: data.classes, data.info, objects.gorm |
| `Workspace/Resources/English.lproj/IconsPref.gorm` | gorm | gpl | bundle of 3 files: gpl 3, ours 0, check 0; gpl children: data.classes, data.info, objects.gorm |
| `Workspace/Resources/English.lproj/OpenWith.gorm` | gorm | gpl | bundle of 3 files: gpl 3, ours 0, check 0; gpl children: data.classes, data.info, objects.gorm |
| `Workspace/Resources/English.lproj/OperationPrefs.gorm` | gorm | gpl | bundle of 2 files: gpl 2, ours 0, check 0; gpl children: data.classes, objects.gorm |
| `Workspace/Resources/English.lproj/PrefWindow.gorm` | gorm | gpl | bundle of 3 files: gpl 3, ours 0, check 0; gpl children: data.classes, data.info, objects.gorm |
| `Workspace/Resources/English.lproj/XTermPref.gorm` | gorm | gpl | bundle of 3 files: gpl 3, ours 0, check 0; gpl children: data.classes, data.info, objects.gorm |

## .strings files per language

`line` = key/value lines identical to a line in the upstream file of the same name and language (the gpl test). `key` = keys that exist in that upstream file (values may differ). `later` = keys not in upstream. Total is the key count of our file.

| file | class | total | line-matched | key-matched | later |
|---|---|---|---|---|---|
| `FSNode/ExtendedInfo/Role/Resources/English.lproj/Localizable.strings` | gpl | 0 | 0 | 0 | 0 |
| `FSNode/ExtendedInfo/Role/Resources/French.lproj/Localizable.strings` | gpl | 0 | 0 | 0 | 0 |
| `FSNode/ExtendedInfo/Role/Resources/German.lproj/Localizable.strings` | gpl | 0 | 0 | 0 | 0 |
| `FSNode/ExtendedInfo/Role/Resources/Italian.lproj/Localizable.strings` | gpl | 0 | 0 | 0 | 0 |
| `FSNode/Resources/English.lproj/Localizable.strings` | check | 119 | 23 | 32 | 87 |
| `FSNode/Resources/French.lproj/Localizable.strings` | check | 119 | 22 | 30 | 89 |
| `FSNode/Resources/German.lproj/Localizable.strings` | check | 118 | 12 | 29 | 89 |
| `FSNode/Resources/Italian.lproj/Localizable.strings` | check | 120 | 22 | 31 | 89 |
| `FSNode/Resources/Japanese.lproj/Localizable.strings` | check | 121 | 5 | 15 | 106 |
| `FSNode/Resources/Spanish.lproj/Localizable.strings` | check | 118 | 20 | 29 | 89 |
| `GWMetadata/Preferences/Resources/English.lproj/InfoPlist.strings` | check | 1 | 0 | 0 | 1 |
| `GWMetadata/Preferences/Resources/English.lproj/Localizable.strings` | check | 44 | 8 | 11 | 33 |
| `GWMetadata/Preferences/Resources/Japanese.lproj/InfoPlist.strings` | check | 1 | 0 | 0 | 1 |
| `GWMetadata/Preferences/Resources/Japanese.lproj/Localizable.strings` | check | 44 | 1 | 7 | 37 |
| `Inspector/Resources/English.lproj/FinderInfo.strings` | ours | 3 | 0 | 0 | 3 |
| `Inspector/Resources/French.lproj/FinderInfo.strings` | ours | 3 | 0 | 0 | 3 |
| `Inspector/Resources/German.lproj/FinderInfo.strings` | ours | 3 | 0 | 0 | 3 |
| `Inspector/Resources/Japanese.lproj/FinderInfo.strings` | check | 3 | 0 | 0 | 3 |
| `Operation/Resources/English.lproj/Localizable.strings` | gpl | 107 | 97 | 97 | 10 |
| `Operation/Resources/German.lproj/Localizable.strings` | check | 27 | 11 | 13 | 14 |
| `Workspace/Resources/BrasilPortuguese.lproj/Localizable.strings` | check | 231 | 77 | 78 | 153 |
| `Workspace/Resources/BrasilPortuguese.lproj/ViewOptions.strings` | ours | 37 | 0 | 0 | 37 |
| `Workspace/Resources/Dutch.lproj/Localizable.strings` | check | 501 | 74 | 82 | 419 |
| `Workspace/Resources/Dutch.lproj/LookInside.strings` | ours | 18 | 0 | 0 | 18 |
| `Workspace/Resources/Dutch.lproj/ViewOptions.strings` | ours | 37 | 0 | 0 | 37 |
| `Workspace/Resources/English.lproj/Localizable.strings` | check | 696 | 170 | 216 | 480 |
| `Workspace/Resources/English.lproj/LookInside.strings` | ours | 18 | 0 | 0 | 18 |
| `Workspace/Resources/English.lproj/ViewOptions.strings` | ours | 37 | 0 | 0 | 37 |
| `Workspace/Resources/Esperanto.lproj/Localizable.strings` | gpl | 317 | 164 | 164 | 153 |
| `Workspace/Resources/Esperanto.lproj/ViewOptions.strings` | ours | 37 | 0 | 0 | 37 |
| `Workspace/Resources/French.lproj/Localizable.strings` | check | 550 | 170 | 210 | 340 |
| `Workspace/Resources/French.lproj/LookInside.strings` | ours | 18 | 0 | 0 | 18 |
| `Workspace/Resources/French.lproj/ViewOptions.strings` | ours | 37 | 0 | 0 | 37 |
| `Workspace/Resources/German.lproj/Localizable.strings` | check | 715 | 177 | 208 | 507 |
| `Workspace/Resources/German.lproj/LookInside.strings` | ours | 18 | 0 | 0 | 18 |
| `Workspace/Resources/German.lproj/ViewOptions.strings` | ours | 37 | 0 | 0 | 37 |
| `Workspace/Resources/Hungarian.lproj/Localizable.strings` | check | 244 | 89 | 91 | 153 |
| `Workspace/Resources/Hungarian.lproj/ViewOptions.strings` | ours | 37 | 0 | 0 | 37 |
| `Workspace/Resources/Italian.lproj/Localizable.strings` | check | 539 | 166 | 211 | 328 |
| `Workspace/Resources/Italian.lproj/LookInside.strings` | ours | 18 | 0 | 0 | 18 |
| `Workspace/Resources/Italian.lproj/ViewOptions.strings` | ours | 37 | 0 | 0 | 37 |
| `Workspace/Resources/Japanese.lproj/Localizable.strings` | check | 1061 | 48 | 286 | 775 |
| `Workspace/Resources/Japanese.lproj/LookInside.strings` | check | 18 | 0 | 0 | 18 |
| `Workspace/Resources/Japanese.lproj/ViewOptions.strings` | ours | 37 | 0 | 0 | 37 |
| `Workspace/Resources/Norvegian.lproj/Localizable.strings` | check | 237 | 84 | 84 | 153 |
| `Workspace/Resources/Norvegian.lproj/ViewOptions.strings` | ours | 37 | 0 | 0 | 37 |
| `Workspace/Resources/Polish.lproj/Localizable.strings` | check | 313 | 122 | 163 | 150 |
| `Workspace/Resources/Polish.lproj/ViewOptions.strings` | ours | 37 | 0 | 0 | 37 |
| `Workspace/Resources/Portuguese.lproj/Localizable.strings` | check | 500 | 59 | 72 | 428 |
| `Workspace/Resources/Portuguese.lproj/LookInside.strings` | ours | 18 | 0 | 0 | 18 |
| `Workspace/Resources/Portuguese.lproj/ViewOptions.strings` | ours | 37 | 0 | 0 | 37 |
| `Workspace/Resources/Romanian.lproj/Localizable.strings` | check | 199 | 40 | 47 | 152 |
| `Workspace/Resources/Romanian.lproj/ViewOptions.strings` | ours | 37 | 0 | 0 | 37 |
| `Workspace/Resources/Spanish.lproj/Localizable.strings` | check | 479 | 148 | 170 | 309 |
| `Workspace/Resources/Spanish.lproj/LookInside.strings` | ours | 18 | 0 | 0 | 18 |
| `Workspace/Resources/Spanish.lproj/ViewOptions.strings` | ours | 37 | 0 | 0 | 37 |

## Trivial gpl items (under 64 bytes, identical to upstream)

These match upstream only because the content is a stub (version strings, empty markers). They are gpl by the rule but carry no expression; replacing them is trivial.

- `Apps_wrappers/sodipodi.app/sodipodi` (27 bytes, other)
- `Tests/Archive/TestInfo` (0 bytes, test-metadata)
- `Tests/CloudContextMenu/TestInfo` (0 bytes, test-metadata)
- `Tests/DBKit/TestInfo` (0 bytes, test-metadata)
- `Tests/DSStore/TestInfo` (0 bytes, test-metadata)
- `Tests/Desktop/TestInfo` (0 bytes, test-metadata)
- `Tests/Dock/TestInfo` (0 bytes, test-metadata)
- `Tests/FSNode/TestInfo` (0 bytes, test-metadata)
- `Tests/FSNodeBrowser/TestInfo` (0 bytes, test-metadata)
- `Tests/FSNodeDisplay/TestInfo` (0 bytes, test-metadata)
- `Tests/FSNodeIcons/TestInfo` (0 bytes, test-metadata)
- `Tests/FSNodeListView/TestInfo` (0 bytes, test-metadata)
- `Tests/FSNodeModel/TestInfo` (0 bytes, test-metadata)
- `Tests/FSNodeSelection/TestInfo` (0 bytes, test-metadata)
- `Tests/FileViewer/TestInfo` (0 bytes, test-metadata)
- `Tests/FindCriteria/TestInfo` (0 bytes, test-metadata)
- `Tests/Finder/TestInfo` (0 bytes, test-metadata)
- `Tests/FinderViewOptions/TestInfo` (0 bytes, test-metadata)
- `Tests/GMDSFinderAttributes/TestInfo` (0 bytes, test-metadata)
- `Tests/GWMetadata/TestInfo` (0 bytes, test-metadata)
- `Tests/GWMetadata/interop/fixtures/finder106/E19-links/ours/a alias.txt` (0 bytes, text)
- `Tests/GWMetadata/interop/fixtures/finder106/E19-links/ours/cw.webloc` (0 bytes, other)
- `Tests/GWMetadata/interop/fixtures/finder106/E19-links/ours/tdir alias` (0 bytes, other)
- `Tests/GWMetadata/interop/fixtures/finder106/E28-p-links2/as-written/a alias.txt` (0 bytes, text)
- `Tests/GWMetadata/interop/fixtures/finder106/E28-p-links2/as-written/tdir alias` (0 bytes, other)
- `Tests/GitContextMenu/TestInfo` (0 bytes, test-metadata)
- `Tests/IMetadata/TestInfo` (0 bytes, test-metadata)
- `Tests/Inspector/TestInfo` (0 bytes, test-metadata)
- `Tests/Links/TestInfo` (0 bytes, test-metadata)
- `Tests/Network/TestInfo` (0 bytes, test-metadata)
- `Tests/Operation/TestInfo` (0 bytes, test-metadata)
- `Tests/Preserve/TestInfo` (0 bytes, test-metadata)
- `Tests/SavedSearch/TestInfo` (0 bytes, test-metadata)
- `Tests/SavedSearchMDK/TestInfo` (0 bytes, test-metadata)
- `Tests/Search/TestInfo` (0 bytes, test-metadata)
- `Tests/Tools/TestInfo` (0 bytes, test-metadata)
- `Tests/Undo/TestInfo` (0 bytes, test-metadata)
- `Tests/ViewOptions/TestInfo` (0 bytes, test-metadata)
- `Tests/Workspace/TestInfo` (0 bytes, test-metadata)
- `install-sh` (0 bytes, other)

## Surprises

- Most `Workspace/Resources` and `FSNode/Resources` `.strings` files share only 15-35 percent of their key/value lines with upstream, so they are `check` under the 50 percent rule. Operation's English file and Workspace's Esperanto file cross the 50 percent line and are `gpl`. See the table for key-level counts.
- The 2189 tracked files include AppleDouble (`._*`), `.DS_Store` and `.alias` interop fixtures generated by the original Finder; they are `ours` by rule, but the originals came from a proprietary file manager. Their content is test data, not vendor code, but the test rule for the fixtures should be confirmed.
- All 22 `.gorm` bundles are gpl: 21 are byte-identical to upstream in every child file, and `DesktopPref.gorm` has two identical children and a changed `objects.gorm` (taint rule). The rewrite should build these UIs in code or write new gorm files.
- Root-commit `.strings` and images that exist in upstream with different bytes cannot be judged for binaries; they fall to `check`.
