<!-- SPDX-License-Identifier: BSD-2-Clause -->
<!-- Copyright (c) 2026 Simon Peter -->

# Behaviour spec: search, Look Inside and previews, preferences

Status: draft 1 for review by the lead, 2026-12-16.  Written clean room
(PLAN section 3): prose only, no code, no identifiers of the inherited
implementation.  Public AppKit and GNUstep names, documented 10.4-10.6 API
names, the freedesktop thumbnail names, defaults keys, on-disk format keys and
DO or notification names are used where they are the contract.

Scope (PLAN section 7.1 rows "Search", "Look Inside", "Preferences + View
options + Dialogs", "Thumbnailer + History"; section 7.2 rows "Search" and
"Previews and thumbnails"): three areas, one section each.

1. Search: the find bar and search field of a viewer window, criteria rows,
   scopes, the result list, saved searches (smart folders), and the client
   side of the metadata index.  The index itself (GWMetadata) stays outside
   the rewrite (PLAN decision 1) and is reached through the interface it has
   today.
2. Look Inside and previews: the preview panel, the preview pane and column,
   preview generators per type, thumbnails and their on-disk store.
3. Preferences: the preferences window and its panes, the View Options panel
   and how both are generated from setting descriptions, history, default
   applications and editor.

The typed Settings object, its change notices and the table of keys with
their defaults belong to the Core spec (S-CORE-101 to 110, section 3.3); this
spec says what each setting does for these areas and refers to those rules.
The folder store records behind View Options (`icvp`, `lsvp`, `vstl`) belong
to the Metadata and Views specs (S-VIEW-308).  The Info window, its "Open
with" choice and its comments belong to the Inspector spec.  The progress
window and confirmation dialogs belong to the Operations spec.

Conventions.  Rule ids are S-SRCH-NNN, S-LOOK-NNN and S-PREF-NNN.  The
hundreds digit names the sub-area inside each section (listed at its head).
Each rule ends with its source cards and its test.  Tests are paths below
`Tests/Contract/`; "missing" means no contract test exists yet.  "Finder"
means Finder 10.6.8, the oracle of `Documentation/FEATURES.md`; "E<n>" cites
`Documentation/interop/evidence.md`.  "Old app" means the inherited
application.  Lengths are points unless stated.  "Decided" marks a choice
taken on 2026-12-16.

---

## 1. Search

Purpose.  Let the user find items by name, contents or attributes below one
folder or on the whole computer, see them as a list in an ordinary folder
window, act on them like on any items, and keep a search as a smart folder
that other file managers can read.  A search is a view of a query, never a
folder: nothing is created on disk until the user saves it.

Sub-areas: 00x entering and leaving, 01x the bar and its rows, 1xx
criteria, 2xx running, 4xx results, 5xx saved searches, 6xx the client
interface.

### 1.1 Entering and leaving a search

- **S-SRCH-001** Three things start a search in a folder window: File > Find
  (Command-F), typing in the toolbar's search field, and choosing one of the
  searches the sidebar lists under "Search For" or a saved search.  Find
  turns the window into a search of the folder it shows, shows the bar of
  S-SRCH-010 and puts the focus in the toolbar search field.  The window
  title becomes "Searching" followed by the folder's name in curly quotes,
  or "Searching This Computer".  Cards: none (behaviour read from the old
  app).  Test: Items/t_Search.m (title prefix "Searching").
- **S-SRCH-002** The window keeps its place, size and toolbar while it
  searches.  The folder it showed before is remembered with its view type.
  Leaving the search returns to that folder and that view type, with the
  selection cleared and the search field emptied.  Leaving happens when the
  user empties the search field of a plain text search, uses Back, goes to
  another folder, or closes the bar by choosing a place in the sidebar.  A
  search with criteria rows or one opened from a saved search keeps
  searching when the field is emptied; Back leaves it.  Cards: none.  Test:
  missing.
- **S-SRCH-003** The window's history treats a search as one step: Back from
  a search shows the folder the window showed before, and Forward is not
  offered into the search.  Cards: none.  Test: unit
  `rewrite/Tests/Core/t_SearchWindowRules.m` (GWNavigationHistory
  canStep:searchActive:, used by the window's Back and Forward).
- **S-SRCH-004** The text of the search field is read from the field itself
  on every change, never from a value the field's cell passes along, which
  can lag behind what is being typed.  Cards: Q-C-0125.  Test: unit `rewrite/Tests/Workspace/t_SearchBar.m`.
- **S-SRCH-005** A search never makes the folder it started from the shown
  folder of the window for sidebar purposes: no place is highlighted while
  results show, and saved searches never highlight a place.  Cards:
  Q-C-0117.  Test: unit `rewrite/Tests/Workspace/t_SidebarHighlight.m` (the
  sidebar side; the window controller passing no path while results show is
  not covered).
- **S-SRCH-006** While a search is shown the window accepts no drops into the
  list; the status line shows the result count, not the folder's item count.
  Selection, Get Info, Look Inside, Open and Move to Trash work on results as
  on any items.  Cards: none.  Test: Items/t_Search.m (a drop is refused,
  `WTP_PASS_FIXED`).
- **S-SRCH-007** A saved search (smart folder) is opened by double-click or
  from the sidebar.  If its window is already open it comes to the front;
  otherwise it opens a window over the folder it searches, showing the
  results of its stored query (S-SRCH-507).  The window title is the file's
  name without its extension.  Cards: Q-B-0244.  Test: unit
  `rewrite/Tests/Core/t_SearchWindowRules.m` (GWSavedSearch
  openFolderForSpec: and titleOfFile:; the window coming to the front is
  window code).

### 1.2 The bar, scope and rows

- **S-SRCH-010** The bar sits above the result list and holds: the label
  "Search:", the scope control, the match control, a row for each criterion,
  a progress indicator, the result count, Stop, Save and the add button.  The
  bar is as tall as its rows and the window re-lays itself out when rows are
  added or removed.  The bar lays its controls out again on every size the
  window gives it, whichever way the frame is set, so they follow the
  window's edge while it is resized.  Cards: none.  Test: unit
  `rewrite/Tests/Workspace/t_SearchBar.m` (the parts of the bar; the add
  button follows the right edge when the window sets the bar's frame).
- **S-SRCH-011** The scope control has two segments: "This Computer" and the
  folder the search started in, shown by its display name in curly quotes.
  Changing it restarts the search at once and updates the window title.  The
  folder is kept while the computer scope is chosen, so switching back finds
  it again.  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_SearchBar.m`.
- **S-SRCH-012** The match control has two segments, shown in this order:
  "Contents" and "File Name".  The text typed in the search field is matched
  against the chosen one.  Decided: the default is File Name, because a
  contents search needs the index of GWMetadata, which is optional; Finder
  defaults to Contents.  Note: the visible order of the segments and the
  stored match values differ and the mapping between them must be one named
  table with a test; the old app got it right only by a comment.  Cards:
  Q-C-0170.  Test: unit `rewrite/Tests/Core/t_SearchCriteria.m`.
- **S-SRCH-013** The criteria rows come from the table of S-SRCH-100.  Each
  row has a pop-up to choose the criterion, the controls of that criterion,
  and a remove button; the first row shows the add button as well.  A new row
  uses the first criterion not yet used, in the order of S-SRCH-101.  Each
  criterion can be used by one row only.  The add button is disabled when all
  criteria are in use.  Removing the last row leaves the scope row alone.
  Cards: Q-C-0169.  Test: unit `rewrite/Tests/Workspace/t_SearchBar.m`.
- **S-SRCH-014** A row whose criterion has nothing to search for yet (an
  empty text) is left out of the query, so a freshly added row does not
  change the results.  Changing any control of a row restarts the search
  after the pause of S-SRCH-201.  Cards: Q-C-0171.  Test: unit `rewrite/Tests/Core/t_SearchCriteria.m`.
- **S-SRCH-015** The bar shows a spinning indicator and enables Stop while the
  search runs; Stop ends the search and keeps the results found so far.  The
  count reads "1 item" or "N items" and is updated as results arrive.  Save
  is enabled only when a saved search can hold the query (S-SRCH-503).  Cards:
  none.  Test: unit `rewrite/Tests/Workspace/t_SearchBar.m` (count and buttons at rest; the running spinner is not covered).
- **S-SRCH-016** The criteria of a row are shown in the language of the user;
  stored values are never labels.  The permission choices are stored under
  stable numbers (S-SRCH-115) and the kind choices under stable kind ids
  (S-SRCH-110), so a saved search written in one language or on one system
  reads right on another.  Cards: Q-C-0182.  Test: unit `rewrite/Tests/Core/t_SearchCriteria.m`.
- **S-SRCH-017** The bar is laid out by one routine, once per size and in
  one pass, on whole device pixels at any scale.  Each line (the scope line,
  the field of a window without a toolbar, each criteria row) is 30 points
  tall; every control on it is 20 points tall (the push button of the
  classic dialogs, a text field 22) and centred on the line, and the labels
  ("Search:", the count, a unit) are as tall as the controls and centre
  their text the way a button centres its title, so all text shares one
  centre line.  The scope line runs, left to right: the label "Search:" in
  bold, the scope control, the match control, a flexible space, then the
  spinner (only while the search runs), the count, Stop, Save and the add
  button at the right edge.  Margins and the gap between widgets of a group
  are 8 points; at least 16 points separate the left group from the right
  one.  A criteria row has its pop-ups and value from the left and its
  remove button at the right edge.  Nothing ever overlaps: when the line is
  too narrow the count gives way first, then the spinner; after that the
  right group stays 16 points after the match control and the window's
  edge clips it.  Each widget is hidden at the width it is shown again at,
  so resizing never toggles one back and forth, and a resize moves each
  widget one way only; widgets already in place are not touched, so
  nothing redraws or flickers (S-SRCH-010).  The list and its column
  header start under the bar.  Decided: the old app shows no count in the
  bar and lets Stop, Save and its plus sign overlap the scope control in a
  narrow window.  Cards: none.  Test: unit
  `rewrite/Tests/Workspace/t_SearchBarLayout.m` (the routine at scales 1,
  1.5 and 2 and widths 0 to 1400, the bar resized point by point, text tops
  measured in a drawing within a pixel, the rows); contract
  `Tests/Contract/Viewers/t_SearchBarLayout.m` and
  `Tests/Contract/Scale/t_ScaledSearchBarLayout.m` (frames at four window
  widths and in 16 steps; dashed on the old app, which does not report its
  controls).

### 1.3 Criteria

A criterion is a row of data: a name, the attribute it reads, the operators
it offers, the shape of its value (text, number with unit, date, choice from
a list) and the value it is stored as.  The bar, the matcher in the search
helper, the index query and the saved-search conversion are all driven by
this one table; there is no per-criterion code for building rows, which is
how the old 5.8k lines shrink (PLAN 7.1).  A criterion that exists for one
back end only is marked in the table.

- **S-SRCH-100** The criteria are: Kind, Date modified, Date created, Name,
  Size, Contents, Label, Tags, Owner, Permissions, Annotations (Finder
  comment) and Attribute (any attribute the index offers).  Cards: Q-C-0169.
  Test: unit `rewrite/Tests/Core/t_SearchRules.m`.
- **S-SRCH-101** Rows are offered in this order: the kinds of criterion the
  search field cannot express first (Kind, then the two dates), then the rest
  in the order above.  Cards: Q-C-0169.  Test: unit `rewrite/Tests/Core/t_SearchRules.m`.
- **S-SRCH-102** Name offers: contains, does not contain, starts with, ends
  with, is.  Matching is case insensitive.  The search field's File Name text
  is the same criterion, "contains".  A name row replaces the field's own text
  criterion, because one criterion can be asked only once.  Cards: none.
  Test: Items/t_Search.m (contains).
- **S-SRCH-103** Contents offers "includes" with a text.  It reads the file;
  see S-SRCH-210 for when the index answers instead.  The search field's
  Contents text is the same criterion.  Cards: Q-C-0174.  Test: unit `rewrite/Tests/Core/t_SearchRules.m`.
- **S-SRCH-110** Kind offers "is" and "is not" with: plain file, folder, tool
  (any executable regular file), symbolic link, application, image, movie,
  music, document.  The groups of file name extensions behind image, movie,
  music and document are data, compared without case; an extension in no
  group is a plain file.  The stored value is the position-independent kind
  id, not the pop-up index.  Cards: Q-C-0169.  Test: unit `rewrite/Tests/Core/t_SearchRules.m`.
- **S-SRCH-111** Date modified and Date created offer: is today, is within
  (the last day, 2 days, 3 days, week, 2 weeks, 3 weeks, month, 2 months, 3
  months, 6 months), is before, is after, is exactly, each with a date field
  for the last three.  Dates are calendar days in the local time zone.  A
  stored relative date ("today", "yesterday", "N days ago") is kept relative
  and resolved when the search runs (S-SRCH-230).  Cards: Q-C-0176.  Test: unit `rewrite/Tests/Core/t_SearchRules.m`.
- **S-SRCH-112** Size offers: greater than, less than, with a number and a
  unit.  Comparison is in whole kilobytes (1024 bytes), as the smart folder
  format needs.  Decided: the unit pop-up also offers MB and GB; the stored
  value is bytes.  Cards: none.  Test: unit `rewrite/Tests/Core/t_SearchRules.m`.
- **S-SRCH-113** Label offers "is" and "is not" with None, Red, Orange,
  Yellow, Green, Blue, Purple, Grey.  Tags offers "is" and "contains" with a
  text, and no "is not": a file with several tags would match "is not" through
  another tag.  Labels and tags are read from the file's metadata afresh for
  each file in every search; no cache is shared between searches, because a
  cached label would hide a change made since the last search.  Tags are
  the extended attribute `com.apple.metadata:_kMDItemUserTags`, a property
  list array of strings, each a tag name optionally followed by a line break
  and a colour number; "is" matches a whole name, "contains" a part, both
  without case.  The Tags row follows Label in the table.  Cards:
  Q-C-0181, Q-C-0184.  Test: none under Contract (the old tests pin both).
- **S-SRCH-114** Owner offers "is" and "is not" with an account name;
  matching compares the file's owner account name.  It is a criterion of the
  walker only (S-SRCH-210).  Cards: none.  Test: unit `rewrite/Tests/Core/t_SearchRules.m`.
- **S-SRCH-115** Permissions offers: is world-writable, is setuid or setgid,
  is executable by everyone, has file flags set, has an extended ACL.  The
  choices offered depend on the system (a system without file flags or ACLs
  does not list them), so each is stored under a stable number and a saved
  search that uses a choice the system lacks never matches.  The mode is read
  from the item itself, never from its target: a link's own mode is always
  rwx for all and following it would report the target's permissions under
  the link's name.  Cards: Q-C-0182, Q-C-0183.  Test: unit `rewrite/Tests/Core/t_SearchRules.m`.
- **S-SRCH-116** Annotations offers: contains one of, contains all of, with
  exactly, without one of, each with a list of words separated by spaces, and
  searches the Finder comment of the item.  It is a criterion of the walker
  only, since the comment is read from the metadata store of the item.  Cards:
  none.  Test: unit `rewrite/Tests/Core/t_SearchRules.m`.
- **S-SRCH-117** Attribute lists the attributes the index offers (sorted by
  their display names), with operators matching their type: numbers offer is,
  less than, greater than; text offers contains, is, starts with, ends with.
  It is a criterion of the index only (S-SRCH-210).  Without an index the
  Attribute criterion is not offered.  Cards: Q-C-0174.  Test: unit `rewrite/Tests/Core/t_SearchRules.m` (only that it is not offered without an index; the criterion itself is absent).
- **S-SRCH-118** Criteria are plain data records in the saved form: a module
  name, and a dictionary of "how", "what" and criterion-specific keys.  The
  names are stable user data (they appear in the old `lsfolders_paths` and
  live-search files) and the Settings spec lists them as literals.  Cards:
  Q-C-0180 (design-away: one data table replaces one loadable module per
  criterion; the creation and modification dates are one row definition with
  two attributes).  Test: unit `rewrite/Tests/Core/t_SearchRules.m`.

### 1.4 Running a search

- **S-SRCH-200** The search starts when the query has something to look for:
  a non-empty field text or at least one non-empty row.  A query with nothing
  to look for shows an empty list, never every file.  Cards: none.  Test: unit `rewrite/Tests/Core/t_SearchRules.m`.
- **S-SRCH-201** Typing in the search field, and editing a text in a row,
  waits for a pause of 0.4 seconds before a search starts; each new key
  restarts the wait, and one search runs for the final text.  Choosing a scope,
  a match or a criterion starts the search at once (after any pending
  typing).  Starting a search stops one that runs, drops its results and
  clears the list first.  Cards: Q-C-0171.  Test: Items/t_Search.m
  (150 ms after a key nothing is searched; each key restarts the pause; one
  search for the final text finds its matches).
- **S-SRCH-202** The search runs in a separate helper process named
  `searchtool`, so a long search never stalls a window or the Dock.  The
  helper reports found paths in batches, which the application adds to the
  list on the main thread (S-SRCH-400).  The application answers events
  within a second while a walk of a large tree runs.  The helper exits when
  the application that asked for the search is gone, when it is told to stop,
  and when its search ends; stopping does not wait for the walk to reach the
  next directory.  The process name is part of the contract because the test
  looks for it.  Cards: Q-C-0173, Q-A-0318.  Test: Items/t_Search.m (a search
  of /usr shows a `searchtool` process and the application answers while it
  runs).
- **S-SRCH-203** If the helper does not announce itself within a few seconds
  the search ends and the bar stops spinning; the user can search again.
  Cards: none.  Test: unit `rewrite/Tests/Core/t_SearchRules.m`.
- **S-SRCH-210** Which back end runs.  The user's metadata index answers a
  search of the whole computer, which finds what the index holds, and a
  search of a folder the index covers: one at or inside an indexed folder,
  not excluded and not hidden.  Only a folder the index does not cover is
  walked.  The helper asks the index through `mdfind`.  The index alone
  judges a contents row, word by word, since it also knows the words of
  documents that only an extractor can read; every other criterion is tested
  on the file of each path the index names, so it means the same as in a
  walk.  An index that cannot answer (nothing indexed, no tool, no daemon, a
  text without a word) ends the search with no result and the reason in the
  log; the disk is never walked in its place.  Hidden files, files with an
  excluded suffix and files not indexed yet are not found.  Cards: Q-C-0174.
  Test: unit `rewrite/Tests/Core/t_SearchIndex.m`, `rewrite/Tests/Core/t_SearchRules.m`
  (the criteria that both back ends can answer).
- **S-SRCH-211** Within the walker, the criteria run cheapest first: those
  that need only the directory listing (name, kind, size, dates, owner,
  permissions, from one lstat), then those that consult the metadata store
  (label, tags, annotations), then those that read the file (contents).  A
  file that fails a cheaper test is never opened.  A symbolic
  link counts as a symbolic link for Kind and its permissions are its own.  Cards: Q-A-0320.  Test: unit `rewrite/Tests/Core/t_SearchRules.m`.
- **S-SRCH-212** A walk of the whole computer does not enter the kernel's
  process, device, run-time and system views (on Linux `/proc`, `/dev`,
  `/run`, `/sys`); some of them never end and none holds user files.  The
  list is data in the query, not code in the walker.  A walk of a folder
  inside such a path does enter it, since the user asked for it.  Cards:
  Q-C-0175, Q-A-0319.  Test: unit `rewrite/Tests/Core/t_SearchCriteria.m`.
- **S-SRCH-213** A contents search reads each candidate file in chunks of
  64 KiB; it is case insensitive.  Cards: none.  Test: unit `rewrite/Tests/Core/t_SearchRules.m`.
- **S-SRCH-220** Names that are internal metadata (the Finder store
  `.DS_Store`, companion files beginning "._", and the other names of
  S-CORE-006) are never results, so the list and the count agree.  The
  folders that hold them are searched like any other.  Cards: Q-C-0172.  Test:
  Items/t_Search.m (a companion file and a store file are left out).
- **S-SRCH-221** While dot files are hidden (S-CORE-008, S-CORE-011) a search
  neither lists a name that starts with a dot nor walks into such a folder, so
  it finds what the windows show.  The setting is read when the search runs and
  sent to the walker with the query; results already listed stay a snapshot
  (S-SRCH-231).  Cards: none.  Test: unit `rewrite/Tests/Core/t_SearchRules.m`.
- **S-SRCH-230** Dates in the query are turned into calendar days when the
  search runs, so a saved "today" means the day it is run on; "is today"
  covers from the start of the day to now; a count of days before is
  calculated on the calendar, so a day with a daylight saving shift is still
  one day.  Cards: Q-C-0176.  Test: unit `rewrite/Tests/Core/t_SearchRules.m`.
- **S-SRCH-231** Results are a snapshot.  The search does not watch the
  disk for new matches.  Files that the user moves, renames or deletes
  afterwards leave the list on the next file system change notice
  (GWFileSystemDidChangeNotification, S-OPS-601), without a new search, and
  the count follows; nothing else changes the list.  Cards: Q-C-0064.  Test:
  `rewrite/Tests/Workspace/t_SearchSnapshot.m`.
- **S-SRCH-232** Files created or changed while the walk is still running are
  reported if the walker reaches them after the change; no promise is made
  for files already passed.  Cards: none.  Test: unit `rewrite/Tests/Core/t_SearchRules.m`.

### 1.5 Results

- **S-SRCH-400** Results appear as they arrive, in the order found, in the
  window's list layout.  Decided (Finder 10.6): the list has the columns of
  the list view and one more, "Where", the display path of the folder that
  holds the item, so two items with the same name can be told apart; the user
  can sort by any column and the sort applies to the results found so far and
  to those that follow.  Results are not shown as icons or columns in the
  first release (decided in section 5).  The results window keeps the sidebar
  at the top of the window, the search bar sits beside it, and the status line
  counts "N items" in digits (also "0 items") without the free space.  Cards:
  none.  Test: unit `rewrite/Tests/Workspace/t_SearchResults.m` (the Where column and its sort),
  `t_StatusBarText.m`, Viewers/t_FindParity.m.
- **S-SRCH-401** Paths already in the list are not added twice.  Adding is
  batched so that thousands of results do not redraw the list for each one.
  Cards: none.  Test: unit `rewrite/Tests/Core/t_SearchRules.m`.
- **S-SRCH-402** An item in the list is opened, selected, renamed, copied,
  dragged out and moved to the Trash like any other.  Dragging items into the
  list is refused; a list of results is not a folder.  Cards: none.  Test:
  Items/t_Search.m (`WTP_PASS_FIXED`).
- **S-SRCH-403** The sort order of a search window is its own: a search never
  changes the folder's stored sort or columns, which return when the folder is
  shown again.  Cards: none.  Test: unit
  `rewrite/Tests/Core/t_SearchWindowRules.m` (GWFolderViewState
  storeListSortColumn:columns:whileSearching:).

### 1.6 Saved searches (smart folders)

A saved search is an XML property list with the extension `.savedSearch`,
the format other file managers read and write (assertions in
`Documentation/interop/assertions-smart.md`).  The save format follows what
the old app writes and what the oracle accepts.

- **S-SRCH-500** Save asks for a name and a place.  The default place is the
  user's Library folder "Saved Searches"; the panel also offers "Add to
  sidebar".  The file is written as an XML property list with the keys the
  oracle needs: a format version of 1, the raw query, the raw query
  dictionary with its search scopes, and the search criteria dictionary,
  which Finder requires (a file without it crashes Finder 10.6.8; E36).  Cards:
  Q-C-0177.  Test: unit `rewrite/Tests/Core/t_SavedSearch.m`.
- **S-SRCH-501** A file whose format version is higher than the one this
  application writes is refused with a message and never guessed.  Cards:
  Q-C-0177.  Test: unit `rewrite/Tests/Core/t_SavedSearch.m`.
- **S-SRCH-502** The scope of a saved search is the computer (the search
  scope key for the whole computer or its indexed part), the home folder, or
  an absolute folder path.  A network scope and any other value are reported
  as not supported.  Cards: none.  Test: unit `rewrite/Tests/Core/t_SavedSearch.m`.
- **S-SRCH-503** Only a query whose every criterion has the same meaning in a
  search window and in the saved form can be saved or shown.  A criterion that
  cannot be written (owner, annotations, kinds other than folder,
  application, image, movie, music and document, a search of one folder level
  only, text with wildcards that would change its meaning) makes Save fail
  with a message that names the criterion; and a smart folder with a term the
  bar cannot show is reported with its reason when opened, never run with the
  term left out, because that would find other files than the file says.
  Cards: Q-C-0178, Q-C-0185.  Test: unit `rewrite/Tests/Core/t_SavedSearch.m`.
- **S-SRCH-504** The queries convert both ways.  The name criterion saves as
  a case-insensitive comparison on the file name, the size as a byte
  comparison, dates as relative or absolute times, tags and labels as their
  attributes, content as a text-content comparison and kind as a content type
  tree comparison.  A name or content row that the search field can show
  becomes the field's text again when the file is opened.  The comparisons
  are joined with `&&`, each in parentheses: text as `"*t*"cd` (contains;
  `!=` for does not contain), `"t*"cd`, `"*t"cd` or `"t"cd`, the quote and
  backslash escaped; size in bytes rounded down to whole kilobytes; label
  numbers; kinds as the content types folder `public.folder`, application
  `com.apple.application`, image `public.image`, movie `public.movie`,
  music `public.audio`, document `public.content`; is today as
  `>= $time.today`, within days and weeks as `>= $time.now(-seconds)`,
  within months as `>= $time.this_month(-N)`, and the absolute dates as
  `$time.iso(...)` bounds in UTC (exactly is two bounds).  The scopes are
  `kMDQueryScopeComputer`, `kMDQueryScopeHome` or the folder's path.  The
  file also keeps the search as the application's own query under the key
  `WorkspaceQuery`, which other programs ignore and which wins when the file
  is opened here; the search criteria dictionary is written with
  `CurrentFolderPath`, `FXScopeArrayOfPaths` and an empty
  `FXCriteriaSlices` (open: whether Finder 10.6.8 needs the slices filled
  is to be checked against the oracle).  Cards: Q-C-0185.
  Test: unit `rewrite/Tests/Core/t_SearchRules.m`.
- **S-SRCH-505** Smart folders can be listed in the sidebar.  The list is
  kept in the defaults key `SidebarSmartFolders` as paths, in order; a path
  whose file has gone is not listed; adding or removing one posts a change
  notice and the sidebar updates.  The sidebar also lists six built-in
  searches under "Search For": Today, Yesterday, Past Week, All Images, All
  Movies and All Documents; they look through the user's home folder, since a
  walk of the whole disk is slow and the files people mean by these are
  theirs.  Cards: Q-C-0117.  Test: unit `rewrite/Tests/Workspace/t_SidebarSearches.m`.
- **S-SRCH-506** Live search folders (`.lsf`) written by earlier versions are
  converted once to saved searches in the Saved Searches folder, and the
  sidebar lists the saved searches as it listed those (the old list is in the
  defaults key `lsfolders_paths`, an array of absolute paths of the `.lsf`
  folders).  A live search folder is a folder; its file `lsf.info` is a
  property list dictionary with `searchpaths` (an array of folder paths),
  `recursion` (a boolean, absent meaning yes) and `criteria` (a dictionary
  from a module name to that module's dictionary).  It converts when it has
  exactly one search path, recursion is not off, and every module is one of
  these two:
  - `FModuleName` with `what` (the text), `how` (0 contains, 1 is, 2 does
    not contain, 3 starts with, 4 ends with) and `caseInsensitive` yes: a
    Name row with that operator and text (a search here never tells case
    apart, so a case-sensitive one does not convert);
  - `FModuleContents` with `what`: a Contents row "contains" that text.

  The saved search is named after the `.lsf` folder without its extension,
  with " 2", " 3" and so on added when the name is taken, and searches the
  one path.  Once the list was read, the key is removed, so the conversion
  happens once; the converted searches are added to the sidebar list in the
  old order.  A live search folder that does not convert, or whose
  `lsf.info` cannot be read, is left as it is on disk and logged.
  Cards: Q-C-0179.  Test: rewrite/Tests/Core/t_SavedSearch.m (conversion).
- **S-SRCH-507** Opening a saved search, and restarting after a file was saved,
  runs the stored query again, resolving relative dates at that moment.
  Cards: Q-C-0176.  Test: unit `rewrite/Tests/Core/t_SearchRules.m`.

### 1.7 The client interface (Quick shape: NSMetadataQuery)

PLAN 7.2: the search UI and saved searches are independent of the index.

- **S-SRCH-600** The search code talks to a query object with the documented
  shape of `NSMetadataQuery` (10.4-10.6): a predicate, search scopes
  (`NSMetadataQueryUserHomeScope`, `NSMetadataQueryLocalComputerScope`,
  `NSMetadataQueryNetworkScope`, or an array of folder paths), sort
  descriptors, `startQuery`, `stopQuery`, `isStarted`, `isGathering`,
  `isStopped`, `resultCount`, `resultAtIndex:`, `results`,
  `disableUpdates` and `enableUpdates`, the notifications
  `NSMetadataQueryDidStartGatheringNotification`,
  `NSMetadataQueryGatheringProgressNotification`,
  `NSMetadataQueryDidFinishGatheringNotification` and
  `NSMetadataQueryDidUpdateNotification`, and result items with the documented
  attribute keys (`NSMetadataItemPathKey`, `NSMetadataItemFSNameKey`,
  `NSMetadataItemDisplayNameKey`, `NSMetadataItemFSSizeKey`,
  `NSMetadataItemFSContentChangeDateKey`, `NSMetadataItemFSCreationDateKey`,
  `NSMetadataItemContentTypeTreeKey`, and the `kMDItem` names of the Finder
  comment, text content and label).  The real class is used when GNUstep base
  provides one that gathers, updates and sorts as documented; otherwise the
  shape is implemented in the rewrite's own framework with the same names.
  Which one is used is decided by a spike (open question 1).  Cards: none.
  Test: unit `rewrite/Tests/Core/t_SearchRules.m`.
- **S-SRCH-601** The criteria table of S-SRCH-100 converts into an
  `NSPredicate` with the documented metadata query comparison forms, and a
  query is both the thing the bar edits and the thing a smart folder stores.
  A back end (the walker, the index) is a source behind the query object; the
  window knows nothing of which answers (S-SRCH-210).  A Kind compares its
  content type (`GWSearchKindContentTypes`, shared with the saved form).
  Cards: Q-C-0174.  Test: unit `rewrite/Tests/Core/t_SearchRules.m`.
- **S-SRCH-602** The query object delivers results in batches on the main
  thread and posts the gathering notifications; the window listens to them
  and nothing else.  A query that is stopped posts no further result notices.
  Cards: Q-C-0173.  Test: Items/t_Search.m (the window stays responsive).

### 1.8 Design notes (Search)

- One query model (scope, text, match, rows) is shared by the bar, the run
  controller and the saved-search writer.  Old code kept three views of it.
- One criteria table replaces 12 loadable bundles; their size, name and kind
  logic becomes table entries and a few matcher functions.  Budget: 2.5k
  lines in PLAN 7.1.
- The helper process stays: a separate process is the only way to stop a
  walk that blocks inside the kernel (a hung network mount) without hanging
  Workspace.  Its protocol (find paths in, found paths out in batches, stop)
  is small and is not the old protocol; no connection name of the old app is
  kept.
- The sidebar, toolbar and window chrome around the bar belong to the Views
  spec (S-VIEW-309, 311, 312).

---

## 2. Look Inside and previews

Purpose.  Show what an item contains without opening it: a panel the Space
bar opens over the selection, a preview pane and a preview column inside the
viewer, picture thumbnails in icons, and the store that keeps the expensive
ones.  The shape follows Quick Look (10.5, 10.6): a panel with a data source
and delegate, and generators per type; the visuals follow what Finder's
space bar preview does.  Wording and artwork not found in Finder are our own
(tag [G] in `Documentation/interop/assertions-lookinside.md`).

Sub-areas: 0xx the panel (open, close, keys), 1xx preview content per type,
2xx the preview pane and the preview column, 3xx the generator model, 4xx
thumbnails and their store.

### 2.1 The panel

- **S-LOOK-001** Space, File > Look Inside (Command-Y) and the toolbar button
  toggle the panel.  One rule decides: closing always wins, from the panel or
  from any folder window or the Desktop, whatever is selected now; an empty
  selection with nothing open does nothing.  The same rule serves folder
  windows and the Desktop.  Cards: Q-C-0199.  Test: unit
  `rewrite/Tests/Core/t_LookInsideModel.m`.
- **S-LOOK-002** Option-Space opens the panel straight into full screen; with
  the panel open it switches full screen on and off.  Any other modifier with
  Space is not ours.  Command-Space is not ours either.  On a desktop where
  the menu process grabs Option-Space, the Full Screen button and the menu
  command are the way to it.  From a folder window or the Desktop the
  key opens the panel on the selection and goes full screen at once.  Cards:
  Q-C-0206.  Test: Items/t_LookInside.m (`WTP_PASS_FIXED`).
- **S-LOOK-003** Full screen asks the window manager (the standard full
  screen state), so title bar, menu bar and Dock step aside; it never moves
  the window above them by raising its level.  There is no animation into
  full screen.  Cards: Q-C-0206.  Test: unit `rewrite/Tests/Workspace/t_LookInsidePanel.m`
  (the level and the frame; the window manager's state and the missing
  animation need a window manager).
- **S-LOOK-004** The panel is an ordinary titled, closable and resizable
  window, not a borderless one, titled with the shown item's name, so the
  window manager plays its birth and close animations from and to the item's
  icon exactly as for a folder window, requested through the same window
  property.  It shows its items on the window's own light background, as
  the old application does, so a dark picture or the transparent parts of
  one stay visible.  Cards: Q-C-0205 (isolate-external, WindowManager draft
  W4).  Test: unit `rewrite/Tests/Workspace/t_LookInsidePanel.m` (the
  background); the animations are S-LOOK-012.
- **S-LOOK-005** An open panel follows the selection of the window it was
  opened from, and also a selection made in another folder window or on the
  Desktop: a click on another item, an arrow key or a rubber-band changes
  what the panel shows.  A selection that becomes empty keeps the last
  preview; a closed panel stays closed.  A folder window whose own folder is
  its selection (a click on empty space) is "nothing selected", not a request
  to look inside the folder.  Cards: Q-C-0200, Q-C-0202.  Test:
  Items/t_LookInside.m (the panel opens titled with the item; follows moves).
- **S-LOOK-006** Arrow keys typed in the panel with one item shown go to the
  source window's view, which moves its own selection; the panel then follows
  it.  The new selection is read from whichever accessor the source window
  answers, because the Desktop does not report its selection the way folder
  windows do.  With several items shown the arrow keys step through them
  instead.  Cards: Q-C-0207.  Test: Items/t_LookInside.m (folder window and
  Desktop).
- **S-LOOK-007** With several items the control strip shows Previous and Next,
  "n of m" (in the user's language, "3 von 7" in German), and "All Items".  Stepping wraps around at both ends.  Up and Left
  go back, Down and Right forward.  Command-Return, and Return while the
  overview is up, toggles the overview of all items: a grid in reading order,
  square cells no larger than 256, centered, where a click on a cell picks
  that item and a click on a gap picks nothing.  The right of the strip
  always shows "Full Screen" (or "Exit Full Screen") and "Open with" followed
  by the application's name.  Cards: none.  Test: unit
  `rewrite/Tests/Core/t_SearchSpecPins.m` (stepping and grid; the key map needs
  a window).
- **S-LOOK-008** Escape closes the panel, also from the overview.  Command-O
  and Command-Down open the item with its application and close the panel;
  Command-Down is the chord a folder window uses to open an item, so the
  panel never swallows it.  Cards: Q-C-0204.  Test: unit `rewrite/Tests/Workspace/t_LookInsidePanel.m`
  (the keys are taken and the panel closes; that the item opens with its
  application is not asserted).
- **S-LOOK-009** The panel opens at 80 percent of the usable screen area
  (the screen less the menu bar and the Dock), its content centered in
  that area, whatever it shows: a tiny picture does not make it smaller.
  It comes back at the size it had when it was last closed (the stored
  content size is in the defaults key `GWLookInsideFrameSize`, in points),
  so a size the user gave it by resizing is kept; that size is cut to the
  usable area, never below 420 by 300 points, and centered again; a
  full-screen size is not remembered.  The usable area and the frame are
  device pixels at any scale factor and the stored size is points, so
  opening the panel again never shrinks it by the factor.  At a scale
  factor other than 1.0 the window is created with its content size
  divided by the scale factor while the origin is left alone.  As measured
  on the old application on 800 by 600 with a Dock of 64 and a menu bar of
  22: content 640 by 411 at 80, 115, the same for a picture of 8 by 8
  pixels; at 1.5 a frame 640 device pixels wide; a resized window comes
  back at its size, centered.  Cards: Q-C-0203 (isolate-external, libs-gui
  draft G1).  Test: unit `rewrite/Tests/Core/t_LookInsideModel.m` (the
  frame rule, also at 1.5 and 2.0) and `rewrite/Tests/Workspace/t_WindowPlace.m`
  (`GWWindowPlaceScaled`, at 2.0); contract Viewers/t_LookInsideFrame.m and
  Scale/t_ScaledLookInsideFrame.m.
- **S-LOOK-010** Closing the panel stops all its background work (a folder
  size sum, page rendering, a playing sound) and releases its views.  Cards:
  Q-C-0208.  Test: unit `rewrite/Tests/Workspace/t_LookInsideFacts.m` (the folder size sum is dropped when the view leaves; stopping a playing sound is not covered).

- **S-LOOK-011** File > Look Inside (Command-Y) is always on offer, in a
  browsing window, a spatial window and on the Desktop.  With nothing
  selected, and the panel closed, it opens the panel on the folder itself
  (the Desktop folder on the Desktop), with the Full Screen and Open
  buttons; choosing it again closes the panel.  Space with nothing selected
  still does nothing, and the toolbar's button stays dimmed without a
  selection (S-VIEW-311, Q-C-0122); the Action menu's item is the menu's.
  As measured on the old application: its menu item is enabled in all three
  places and the panel is titled with the folder's name; Space did nothing
  and the button was dimmed.  The old application reuses the title of the
  last panel when the Desktop opens it after a folder window did
  (`WTP_PASS_FIXED`).  Cards: none.  Test: unit
  `rewrite/Tests/Core/t_LookInsideModel.m` (the rule),
  `rewrite/Tests/Workspace/t_LookInsideSelection.m` (the panel);
  Viewers/t_LookInsideMenu.m, Shell/t_DesktopMenus.m.
- **S-LOOK-012** Opening and closing animations.  Opening the panel (Space,
  the menu, the toolbar, Option-Space) grows the window out of the icon of
  the item it opens on, in the window it was opened from: an icon in a
  folder window, on the Desktop, or the small icon of a list or column row.
  Closing it (Space, Escape, Command-Y, Command-W, the close button, Open)
  shrinks it back into the icon of the item it shows at that moment, in the
  window it follows, which after a selection in another window is that
  window.  A selection that moves while the panel is open only swaps its
  content; nothing animates.  The icon counts only while its window is
  shown and not minimized and the icon is in sight in it: an item scrolled
  away, deleted, or whose window has closed gives no icon, and the panel
  then opens without a birth animation and closes with the plain fade.  The
  folder itself shown by the menu command with nothing selected is not in
  its own window, so it opens and closes the same plain way.  The requests
  are the folder windows' own (S-VIEW-338, S-VIEW-339, S-PLAT-309,
  S-PLAT-310), made by the same code: the birth request is written before
  the window maps (the panel's window is therefore created at once, not
  deferred; it maps once its first preview is read, S-LOOK-013), the window
  is drawn at once once mapped, and the close request
  is sent while it is still mapped and unchanged in size.  The window
  manager draws both in its compositor, so no frame or shadow of its own
  shows around the zoom.  Rectangles are root pixels: icon frames and the
  window's frame are device pixels already at any scale factor (S-PLAT-206).
  As measured on the old application: it zooms the same way from and to
  icon views, list and column rows and the Desktop, fades when the source
  window has gone, and does not animate a selection change.  Cards: none.
  Test: unit `rewrite/Tests/Workspace/t_LookInsideZoom.m` (which icon, and
  the cases without one); contract Viewers/t_LookInsideZoom.m and
  Scale/t_ScaledLookInsideZoom.m (the requests seen with the RECORD
  extension against the icon frames reported; the old application reports
  no icon frames for list and column rows, so those dash there).

- **S-LOOK-013** The panel shows the preview of an item whose type has one
  (a picture, a text, a rich text, a PDF, an outside previewer's type) at
  once: the first frame the window draws shows the picture, the text or
  the first page, never the item's icon and facts first, and asks for no
  further step.  What a preview needs from the file (the picture decoded,
  the text read, the first page rendered, the outside previewer's picture)
  is read by a worker thread, so the main thread never waits for the file
  system; the view is then built at once from what was read, and built
  again from it on a size change without reading again.  Opening, the
  window is shown when the item's preview is read, or after half a second,
  whichever comes first; a preview not read by then shows a progress state
  (a spinner) under the item's name until it is.  A window already shown
  keeps the item it shows, name and content together, until the next item
  is read or the half second is over, so it never shows one item's
  content under another item's name; a result for an item no longer asked
  for is dropped.  A PDF shows its first page as soon as that is rendered
  and its further pages (S-LOOK-103) when they are, where it was scrolled
  to.  Folders, audio, video and the other types keep the icon and facts
  view, which fills in a folder size, cover art or a poster frame when
  ready (S-LOOK-105, S-LOOK-104, S-LOOK-106).  The preview pane and the
  preview column (2.3) build their previews as before.  As measured on the
  old application: a picture and a text show in its first frame; a PDF
  shows as icon and facts first, its page some time later
  (`WTP_PASS_FIXED`).  Cards: none.  Test: unit
  `rewrite/Tests/Workspace/t_LookInsideOpening.m` (what a worker reads per
  type, the first view shown, the progress state, name and content
  agreeing); contract Viewers/t_LookInsideFirstFrame.m and
  Scale/t_ScaledLookInsideFirstFrame.m (the first drawn frame read back
  from the X server).
### 2.2 Preview content per type

The type of an item is decided in this order: nothing at that path; rich text
by extension (rtf, rtfd; an rtfd is a directory but one document); folder (a
package or application bundle counts as one item and gets the generic
treatment); PDF by extension; image by an extension the system can decode;
audio and video by extension lists; any other file by its first bytes: text if
the sample has no zero byte and is valid UTF-8 allowing for a character cut
off at the end; everything else generic.

- **S-LOOK-100** Image: shown at its own size, scaled down only to fit, so a
  small picture stays sharp.  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_LookInsidePreviews.m`.
- **S-LOOK-101** Plain text: the first 512 KiB, read-only, in a scrolling text
  view.  A file that is not valid UTF-8 is shown as Latin-1 text when it
  decodes as such; a read that ends inside a multi-byte character drops up to
  three trailing bytes.  An empty text file is not a text: it takes the icon
  and facts layout of S-LOOK-107.  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_LookInsidePreviews.m`.
- **S-LOOK-102** Rich text (rtf and rtfd): shown as rich text, read-only.
  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_LookInsidePreviews.m`.
- **S-LOOK-103** PDF: the first 20 pages shown one below the other, centered,
  scaled down only when wider than the view, rendered by poppler's `pdftoppm`
  when it is installed, in the background; in the panel the first page is
  rendered first and shows at once (S-LOOK-013), in the preview pane and
  column the icon and facts layout shows until the pages are there; it
  remains when the tool is absent or fails.
  The toolkit's image class reads no PDF, so the tool is an optional external
  helper, never required.  Cards: Q-C-0210 (isolate-external, libs-gui draft
  G6).  Test: unit `rewrite/Tests/Workspace/t_LookInsidePreviews.m` (pages and the swap from facts; skipped where poppler is absent).
- **S-LOOK-104** Video: icon, facts and a poster frame (a representative
  frame of the first ones, not the often black first frame) made by `ffmpeg`
  when it is installed.  Play hands the file to the application that opens
  it.  Without `ffmpeg` the preview is icon and facts.  The toolkit's movie
  view is a stub and Workspace links no media library.  Cards: Q-C-0211
  (isolate-external, libs-gui draft G6).  Test: unit `rewrite/Tests/Workspace/t_LookInsidePreviews.m` (the poster is the red part of a black then red clip).
- **S-LOOK-105** Audio: icon, facts and, when the system can play the
  format, a Play button; embedded cover art is used as the picture when the
  file has some (S-LOOK-303).  Cover art is read from the first 4 MiB of the
  file: an ID3v2 tag (versions 2.2 to 2.4, `APIC` or `PIC` frames, the front
  cover preferred over any other picture) or a FLAC `PICTURE` block; it is
  decoded on a worker thread.  Play is offered when the toolkit's sound class
  lists the extension.  Cards: none.  Test: white-box
  `rewrite/Tests/Core/t_LookInsideModel.m`.
- **S-LOOK-106** Folder: icon, name, kind, item count ("3 items" with the
  singular for one) and modified date; the size is added up on a worker
  thread and appears when ready.  The count is of the items a folder window
  shows, so dot files are not counted.  A result that arrives after the view
  has moved on to another item is dropped.  Cards: Q-C-0208, Q-C-0214.  Test:
  unit `rewrite/Tests/Workspace/t_LookInsideFacts.m`.
- **S-LOOK-107** Everything else, empty files included: a large icon (at most
  256 points and never larger than its own largest picture, because drawn
  larger it only blurs) with name, kind, size and modified date.  The name is
  the whole file name, its extension included, whether or not the windows
  hide extensions (the title bar shows it so too).  The panel
  names the facts in a column of grey titles beside the values (Kind, Contents
  for a folder, Size, Modified); the narrow preview pane shows the values
  only.  A missing item has no preview.  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_LookInsidePreviews.m`,
  `rewrite/Tests/Workspace/t_LookInsideFacts.m` (the whole name).
- **S-LOOK-108** The facts are: name, kind (the application's own kind
  string), size as shown everywhere in the application (the size text rules of the Views spec),
  and modified date.  They are localized and formatted; the size of a folder
  is filled in later.  Cards: Q-A-0226.  Test: unit `rewrite/Tests/Workspace/t_LookInsidePreviews.m` (the size text).
- **S-LOOK-109** A preview text view has a minimum height equal to the
  height of its scroll area, because at its defaults it grows to its container
  and paints outside the clip view.  This is a toolkit workaround kept in one
  place with its card id.  Cards: Q-C-0212 (isolate-external, libs-gui draft
  G5).  Test: unit `rewrite/Tests/Workspace/t_LookInsidePreviews.m`.
- **S-LOOK-110** A preview is laid out again on every size change of its
  view (window resize, full screen, pane width).  Cards: Q-C-0213.  Test:
  unit `rewrite/Tests/Workspace/t_LookInsideSelection.m`.
- **S-LOOK-111** Showing a preview can never break selection or opening: an
  error while building one is logged and shows the generic preview.  Cards:
  Q-C-0081.  Test: unit `rewrite/Tests/Workspace/t_LookInsidePreviews.m`.

### 2.3 The preview pane and the preview column

- **S-LOOK-200** View > Show Preview shows a pane of fixed width (288) on the
  right of the content of a folder window in any view type, with the preview of
  the selected item (the same preview as the panel, with its facts and a "More
  Info..." button that opens the Info window).  The window's content gives
  up exactly that width and takes it back when the pane is hidden; the layout
  is computed by the window's own layout, not by tiling views by hand.  The
  pane shows nothing for a selection of several items and shows a count
  ("3 items").  Nothing is built while the pane is hidden; a changed frame
  builds a new preview view (S-LOOK-202).  Cards: Q-C-0077 (design-away).  Test: Viewers WTP needs (frame of the pane
  is layout detail).
- **S-LOOK-201** Whether the preview pane shows is remembered separately for
  icon, list and column views and stored in the defaults; switching view type
  shows each type's own value.  Note: the old app shares one value between the
  list and icon views, which is wrong.  Cards: Q-C-0074.  Test:
  Viewers/t_ViewStateStore.m (`WTP_PASS_FIXED`).  See S-VIEW-215.
- **S-LOOK-202** The preview column of the column view is the last column
  after a single selected file (a selected folder gets its own column instead);
  it shows the compact preview: the content picture for images, text, rich
  text and PDF pages, and for every other item, including folders, audio and
  video, the file's large icon.  Under the picture it lists name, kind, size,
  created and modified dates.  A preview view is built for one frame and
  never resized: a new frame asks the provider for a new view.  Cards:
  Q-A-0213, Q-A-0214.  Test: unit `rewrite/Tests/Workspace/t_ListColumnLayout.m` (the provider is asked for the compact style in the picture area; a new width asks again).
- **S-LOOK-203** In the compact style a text is drawn as the first page of a
  document: upright, in the shape of a letter page, framed and shadowed, set
  at a small size (9 points) and rendered at twice the size and shown at
  half, because a text view drawn scaled down piles its glyphs.  The page fills
  the picture area as far as the room allows, centered.  The page shows the
  start of the text only (what fits on one page).  Cards: none.  Test:
  missing (drawing detail).
- **S-LOOK-204** Whatever takes long in a preview (page rendering, a poster
  frame, a folder size) runs in the background; in the preview pane and
  column the icon and facts show until the picture arrives (the panel shows
  the preview or a progress state instead, S-LOOK-013), and a result for an
  item that is no longer shown is dropped.  The
  info contents of the Info window preview is rebuilt only when the item or
  its contents changed.  Cards: Q-A-0084.  Test: unit `rewrite/Tests/Workspace/t_LookInsideFacts.m` (a late folder size is dropped; the rest is not covered).

### 2.4 The generator model (Quick Look shape)

PLAN 7.2: Look Inside and the thumbnailer share one plug-in model keyed by
type.

- **S-LOOK-300** The panel has the shape of `QLPreviewPanel` (10.6): a shared
  panel, a data source answering the number of items and the item at an
  index, a delegate that may veto, and `reloadData` after the selection
  changes.  The data source is the folder window or the Desktop; the panel
  itself knows no folder.  Preview items answer a path and a title.  Cards:
  none.  Test: unit `rewrite/Tests/Workspace/t_LookInsidePanel.m` (shared
  panel, data source, reloadData; there is no delegate veto yet).
- **S-LOOK-301** A generator is a small object registered for one or more
  uniform type identifiers (the type system of the Core Services spec; image,
  text, rich text, PDF, audio, video, folder, and the generic fallback).  A
  generator makes a view for a preview in a given style (full or compact) and
  a thumbnail image for a path and a pixel size.  The most specific type that
  has a generator wins; conformance to a parent type is the fallback.  The
  decision "what kind of preview does this path get" (the order in 2.2) is one
  pure function shared by the panel, the pane and the column.  Cards: none.
  Test: unit `rewrite/Tests/Workspace/t_LookInsidePreviews.m` (registry by kind and its fallback; the type identifier keying is absent).
- **S-LOOK-302** Built-in generators serve the types of 2.2.  Outside
  generators (a bundle in `Library/Previewers` of any domain) may add
  types and are called off the main thread with a fixed 2 second limit; a
  generator that fails or runs past the limit is ignored for that file and
  the generic preview is shown.  A generator bundle lists the extensions it
  serves under `GWPreviewExtensions` in its Info.plist, and its principal
  class answers `-previewImageForPath:maximumSize:` with an image or nil;
  the user's domain is searched first, and the first bundle that lists an
  extension serves it.  Cards: none.  Test: unit
  `rewrite/Tests/Workspace/t_LookInsidePlugIn.m` (the picture, a failure and
  the limit; the bundle lookup needs a compiled bundle in a real Library).
- **S-LOOK-303** The same registry serves thumbnails: the thumbnail of a path
  is the image a generator makes for it at the stored size (S-LOOK-401).  The
  built-in generators for thumbnails are: images (the decoded picture) and
  audio (embedded cover art); a plug-in may add more.  A document preview
  (text, PDF) is a preview, not a thumbnail, and is made by the icon view's
  own drawing when "Show icon preview" is on (S-VIEW-009).  Cards: none.
  Test: unit `rewrite/Tests/Workspace/t_ThumbnailAudio.m` (cover art becomes a thumbnail; a song without it keeps its icon) and `rewrite/Tests/Workspace/t_ThumbnailPlugIn.m` (an outside previewer's picture becomes a thumbnail; a failing or slow one leaves the icon).  Built: the kind
  of an extension comes from the one decision of 2.2 (`GWPreviewKindOfExtension`), audio
  cover art is reduced like a picture, and a type that an outside previewer lists
  (S-LOOK-302) gets its picture, asked on the thumbnail worker with the same two
  second limit and reduced like a picture; the previews and the thumbnails ask one
  registry of previewers (`GWPreviewPlugIns`).  Not built: the built-in image and
  audio makers are still called directly and not through a registered generator
  object, so a plug-in cannot replace the thumbnail of a type the built-ins serve.

### 2.5 Thumbnails and the store

A thumbnail is a small picture of a file's content used in place of its type
icon when the user's "use thumbnails" setting is on (default on).  The
thumbnail pipeline must never make the application slow: a burst of 120
pictures settles in well under a second of CPU (measured on the old app at
about 0.35 s for 35 ticks; Misc/t_Thumbnails.m uses a generous bound).

- **S-LOOK-400** Thumbnails are used for picture files (and audio with cover
  art) in the icon and list layouts when the setting `use_thumbnails` is on
  and "Show icon preview" is on for the folder.  With either off the type icon
  shows (S-VIEW-009).  Turning the setting on or off changes all open windows
  at once.  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_ThumbnailSetting.m` (the setting; the folder option and the windows refresh are not covered).
- **S-LOOK-401** The store is one folder, `Thumbnails` in the user's Library
  folder, with PNG files of one pixel size (512 points at the desktop's scale
  factor, the largest an icon is ever drawn) and an index property list named
  `thumbnails.plist`, keyed by source path.  An entry holds the PNG's file
  name, the kind ("thumbnail", "icon", "failure"), and the source's
  modification time and size, and its change time only where content can
  change without touching the modification time (an icon kept in extended
  attributes).  The store is the one place for every expensive image the
  application keeps: thumbnails, application icons, AppImage icons, custom
  icons.  Cards: Q-A-0291, Q-B-0016.  Test: Misc/t_Thumbnails.m (a
  thumbnail of a fixture picture appears).
- **S-LOOK-402** Each PNG carries the same facts in text chunks written ahead
  of the image data: the source path, the kind, modification time, size, change
  time, the source file where it differs from the path, and the software name
  "Gershwin Workspace".  The keyword names are `GW::Path`, `GW::Kind`,
  `GW::MTime`, `GW::Size`, `GW::CTime`, `GW::Source` and `Software`.  They
  precede the first image data chunk so the head of a file is enough to read
  them, and so the index can be rebuilt from the files after it is lost.  No
  text chunk follows the image data.  Cards: Q-A-0300, Q-A-0302.  Test:
  Misc/t_Thumbnails.m (names the source ahead of the image data; nothing
  after it).
- **S-LOOK-403** An entry is used only while it describes its source: the
  modification time and size are equal, and the change time too where one is
  recorded.  A source that changed gets a new thumbnail; a source that cannot
  be stamped is never looked up or stored.  A file the user cannot read is not
  looked up, stored, or recorded as failed.  Cards: Q-A-0302, Q-A-0293.  Test:
  unit `rewrite/Tests/Core/t_SearchSpecPins.m` (modification time and size;
  the change time is not recorded by the rewrite).
- **S-LOOK-404** A thumbnail fits a square box keeping its aspect ratio and
  never scales up: a picture smaller than the box is stored at its own size.
  The picture is decoded and reduced in pieces with an area average that
  weights colour by alpha, so transparent pixels do not darken the edges.  A
  PNG that is not interlaced is read row by row and reduced as it comes, so
  a picture of any size needs memory for one row; a JPEG is read row by row
  too, at a reduced size (S-LOOK-406), within the size bound; other formats
  are expanded whole and only within a size bound.  The thumbnail's size is
  always that of the whole picture's reduction.  A picture that cannot be read (a
  60000 by 60000 header with no data in the contract fixture) is not stored
  and does not hurt the application.  Cards: Q-A-0300,
  Q-A-0301, Q-A-0303.  Test: Misc/t_Thumbnails.m (the oversized picture is
  not stored and the application stays idle and alive); unit
  `rewrite/Tests/Workspace/t_ThumbnailPieces.m`.
- **S-LOOK-405** A source that could not be turned into a thumbnail is
  recorded as a failure for that exact source stamp, so a broken file is not
  retried on every folder open; changing the file clears the record.  An
  unreadable file is not recorded (S-LOOK-403).  Cards: Q-A-0293, Q-B-0016.
  Test: unit `rewrite/Tests/Core/t_ThumbnailStore.m`.
- **S-LOOK-406** Costs.  Every request is non-blocking for the view: a
  picture in a visible cell appears when ready and the cell keeps its
  current image meanwhile.  A picture is asked for by drawing its item, so
  pictures are made only for what is shown.  A few workers run per folder at
  a time (all processors but one, three at most); a request for a folder
  that is busy is kept, and the request asked for last is served first:
  asking again for one that waits (its item was drawn again) puts it ahead,
  since what is on screen now counts.  A view may give up the requests of
  items that left it (`+[GWThumbnails cancelRequestsForItems:]`), and beyond
  4096 waiting requests the ones asked for longest ago are given up; a
  given-up request is made again by drawing the item.  A worker always
  reports that it finished, so a folder is never left marked busy.  The
  workers are plain threads of the platform, never libdispatch.
  A picture is shown before its file is written to the store: a worker
  writes the files when no request waits, or when eight of its pictures
  wait to be written.  The file is a PNG whose pixels are stored as they
  are, not deflated, and without an alpha channel for an opaque picture
  (about 590 KB for 512 by 384): deflating took four fifths of the cost of
  a thumbnail, and such a file is read back five times as fast.  A JPEG
  is decoded by libjpeg, where that is installed with its headers, at the
  smallest of a half, a quarter or an eighth of its size that is no smaller
  than the box, row by row.  A picture that was shown is kept as the square
  it is drawn as, on offscreen pages shared by many squares
  (`GWImageAtlas`: one X window for 256 squares of 64 points), and is drawn
  from there, whether or not its full picture is still kept: GNUstep copies
  a picture held as pixels into a new offscreen window each time it is
  drawn.  Scrolling over pictures already made asks for nothing and writes
  nothing.  When pictures have come, `GWThumbnailsDidArriveNotification`
  names their paths, once per burst, the first burst after 20 ms, later
  ones every 100 ms, and the last picture asked for without that wait; every visible window is drawn again, but for the
  windows of views that said they draw the arrived pictures themselves
  (`+viewDrawsArrivedPicturesItself:`).
  A burst of finished loads (a folder of 120 pictures) refreshes the windows
  once, not once per picture: the shared folder model publishes one batch and
  views draw once.  Cards: Q-C-0242, Q-B-0017 (design-away), Q-A-0297.  Test:
  Misc/t_Thumbnails.m (120 pictures settle within a bound of CPU and time
  that is well above the old app and well under what a per-picture refresh
  would cost: about 0.35 s of CPU was measured on the old app; the new
  application should settle in well under a second); unit
  `rewrite/Tests/Workspace/t_ThumbnailCosts.m` (the store's file, the
  reduced decoding counted in rows, the square drawn with the full picture
  gone, newest first, giving up, one announcement per burst, who draws).
  Measured (Tools/ab deep suite, thumbnails_500, 1600 by 1200 JPEG): 3940 ms
  of CPU to open and 5440 ms to scroll before, 600 ms and 910 ms after.
- **S-LOOK-407** Writing.  Only Workspace writes the store; every other
  process that uses the framework (tools, tests) opens it read-only and its
  store, remove and cleanup calls do nothing.  The store is opened lazily
  when the first icon needs it, so a process that never draws an icon never
  opens it.  Index changes are collected for one second and written in one
  go; any still waiting are written when the application quits.  Two
  processes sharing the folder merge each other's index changes under a file
  lock, never undoing changes made while the file was written; the write is
  atomic (a temporary name claimed exclusively, then renamed over).  Windows
  differences (binary file mode, directory modes from the profile ACL,
  exclusive lock, a different rename-over route, a link judged by its own
  age) live in the Platform layer.  Cards: Q-A-0281, Q-A-0291, Q-A-0292,
  Q-A-0294, Q-A-0295, Q-A-0298, Q-B-0262.  Test: unit
  `rewrite/Tests/Core/t_ThumbnailStore.m`, `t_ThumbnailQuirks.m` and
  `t_ThumbnailTempFile.m`.
- **S-LOOK-408** Cleanup.  A background job, started a minute after launch
  and then daily, on a low-priority thread, drops entries whose source is gone
  or changed and files no entry names; a file no entry names but whose text
  chunks still describe a live source (after an index update lost in a crash)
  is adopted instead.  A source whose whole directory is missing only counts
  as gone after 30 days, because it may be on unmounted removable media.  When
  the application itself moves, renames, trashes or deletes files, the
  entries of those files and of everything inside a moved folder are dropped
  at once; a copy costs only a stat.  The files of the store itself are never
  stored, and a directory of the store is never removed while entries
  remain in it.  The cleanup does file I/O and never runs on the main
  thread.  Cards: Q-C-0241, Q-C-0252, Q-A-0296, Q-A-0299, Q-A-0304.  Built:
  `GWThumbnailStore` cleanupAtTime: (injectable clock, `clock` block and
  short delays for tests), startCleanupAfter:interval: (a plain NSThread at
  low priority, started by the application with 60 s and 24 h) and
  removeEntriesUnderPaths:.  A files-only orphan younger than a minute is
  left, as its entry may be coming.  Wired: at its end `GWOperation` calls
  removeEntriesUnderPaths: once with the old paths of the items it moved,
  renamed, trashed, put back or deleted; a copy keeps its entries.
  Test: unit `rewrite/Tests/Core/t_ThumbnailCleanup.m`,
  `rewrite/Tests/Core/t_OpsThumbnails.m`.
- **S-LOOK-409** When entries appear or go, the application posts the
  distributed notification `GWThumbnailsDidChangeNotification`, with the
  source paths created and deleted, and the windows redraw those items.  The
  first post of a distributed notification is made from the main thread: the
  first post connects to the notification server, which takes a file lock and
  may start it; a worker doing that while the process exits leaves the lock
  behind and the user's processes then fail to register names for 15 seconds.
  This is a library workaround kept in one place.  Cards: Q-C-0240
  (isolate-external, libs-base draft L2).  Test: unit
  `rewrite/Tests/Core/t_SearchSpecPins.m` (the local notice with its two
  lists; the distributed post is not made by the store).
- **S-LOOK-410** The entries an earlier build kept in the freedesktop thumbnail
  layout (`~/.cache/thumbnails` with its `normal`, `large`, `x-large`,
  `xx-large` and `fail` folders) are moved once into the store at start, in
  the background, those whose `Software` text names this application; entries
  of other programs are left alone, and entries the store already has win.  A
  bare file name in an old index is kept as an entry without a stamp and
  adopted.  The store does not write the freedesktop layout (decided in
  section 5).  An entry's source is its `Thumb::URI` (or the earlier
  build's own path key); one whose file changed since (its `Thumb::MTime`)
  is dropped, and every moved file is removed from the old layout.  A
  marker file in the store records that the move was made.  Cards:
  Q-A-0296.  Test: white-box `rewrite/Tests/Core/t_ThumbnailStore.m`.
- **S-LOOK-411** Application and AppImage icons use the same store.  A
  recorded AppImage verdict (is it an AppImage) is kept per path and
  re-checked only when its modification time or size changes; a stored icon
  paints immediately after a restart, a path with no entry costs one lookup
  and shows the generic icon with no later swap, and a broken AppImage is
  recorded as failed so it is not opened again on every start.  An AppImage
  is a file ending in `.AppImage` (any case) whose head is ELF with the
  AppImage magic; its kind is "AppImage Application".  The icon is its
  `.DirIcon` (or the file that link names, links followed inside the image
  only), or when that is no PNG the PNG the desktop entry's `Icon=` names
  (at the top of the image, under `usr/share/icons/hicolor/<size>/apps` or
  `usr/share/pixmaps`).  It is read in process from the squashfs image at
  the offset where the ELF file ends, on a worker thread: nothing is run or
  mounted and no outside tool is needed.  Every read is bounded (2 MiB of
  icon, at most 1024 pixels a side, 32 MiB of work per file, 8 link hops),
  so a damaged or hostile image is recorded as failed after a bounded cost.
  gzip blocks are always read, xz and zstd where the build found their
  libraries; any other compression, and the ISO image of a type 1
  AppImage, give the generic icon and record nothing.  The first sighting
  shows the generic icon, and the windows redraw once when the icon is
  read.  On a share that stopped answering the store lookup goes through
  the stall guard and the generic icon shows.  Cards: Q-B-0010, Q-B-0016,
  Q-A-0287.  Test: white-box `rewrite/Tests/Core/t_ThumbnailStore.m`
  (verdicts and the payload offset; old tests pin the cache),
  `rewrite/Tests/Core/t_AppImageReader.m` (the reader, against images of
  its own writer and of the squashfs tools, hostile images and the kind),
  `rewrite/Tests/Workspace/t_AppImageIcons.m`; contract
  `Shell/t_AppImage.m` (the icon on the screen in every view and on the
  desktop, the kind, double clicks with and without the executable bit).

### 2.6 Design notes (Look Inside)

- One preview view (full and compact styles) serves the panel, the preview
  pane and the preview column; there is one pure decision function for the
  kind of preview.  Old code had a separate path for each.
- The panel is a client of the preview model and not of a folder view: its
  data source answers the selection and a path; the toggle rule is a tiny
  pure function and needs no panel to test.
- Preview extractors that the toolkit lacks (PDF, video poster) are optional
  external tools in the Platform layer, with their card ids; a missing tool
  degrades to icon and facts.
- Thumbnails never block the draw: the cell paints with what it has.  A burst
  is one folder-model batch, not a per-picture refresh.
- Budget (PLAN 7.1): Look Inside 2.5k lines, Thumbnailer and History 0.8k.

---

## 3. Preferences

Purpose.  One window of panes for the settings that have no other home, and
the View Options panel, both generated from setting descriptions so the
window, the menu items that mirror a setting and the defaults agree.  Each
pane edits settings of the Settings object (S-CORE-101 to 110); a pane
writes the setting when the user changes it, not when the window closes or
the application quits.

Sub-areas: 0xx the window, 1xx the panes, 2xx generation, 3xx the View
Options panel, 4xx history and default applications.

### 3.1 The window

- **S-PREF-001** "Workspace Preferences" (menu Workspace > Preferences, a
  standard Preferences item) opens one window.  A second request brings it
  to the front and makes it key, every time: over a folder window that
  covers it, with the desktop key, while another program has the keyboard,
  and at any scale.  Over a folder window in full screen, which the window
  manager keeps above every other window, the Preferences window is marked
  as made for that window (`WM_TRANSIENT_FOR`) until it stops being key, so
  it shows in front; a click on the folder window brings that back in
  front.  A folder window that has just opened does not take the keyboard
  back with the window manager's late focus offer (the handover of
  S-VIEW-337).  Decided: the old application leaves the window hidden
  behind a full screen folder window; that is a bug.  Its place is
  remembered in the defaults as the window system's frame name
  `preferencesWin`.  It is placed when it comes on screen, from whichever
  command shows it: the first time at the place kept under that name (the
  system's defaults may give one), centered on the screen when none is
  kept, as Mail's preferences window, with the size of the pane it shows,
  keeping the top edge; each time it is moved up where it would reach
  under the Dock at the bottom of the screen.  Each pane makes the window
  as tall as its rows and a margin of 20 under the lowest, as Mail's panes
  do: only the height changes between panes, the top edge stays, and while
  the window is on screen it gets there in an animation.  A pane taller
  than the screen allows between the top edge and the Dock keeps the top
  edge too: the window ends above the Dock and the pane, held at the top,
  is cut at the bottom (contract Scale/t_ScaledPreferencesWindow.m).
  Decided: the old
  application's fixed height of 303 for short panes is not kept.  Cards: none.  Test: unit
  `rewrite/Tests/Workspace/t_PreferencesWindow.m`,
  `rewrite/Tests/Workspace/t_WindowPlace.m` (clear of the Dock); contract
  `Tests/Contract/Shell/t_PreferencesFront.m` and
  `Tests/Contract/Scale/t_ScaledPreferencesFront.m` (in front and key,
  judged from the X stacking order).
- **S-PREF-002** The window chooses its pane by a toolbar of pictured items
  with their labels, one per pane, in this order: Editor, Terminal, Sorting
  Order, Icons, Spring-loading, Hidden Files, Desktop, File Operations,
  History.  The item of the pane shown is drawn selected, and the toolbar
  cannot be customized.  The window is as wide as every item needs, as the
  theme lays the items out, so none is moved to the toolbar's overflow menu, as far as the screen allows: on
  a screen narrower than that (800 pixels at a scale of 1.5) the window is
  as wide as the screen and the last items are in the overflow menu.  The selection and the shown pane
  stay in step whether the user clicks an item or another part of the
  application asks for a pane (the Dock menu's "Dock Preferences..." shows
  the Desktop pane).  The pane shown last is kept in the defaults
  (`WorkspacePreferencesPane`) and the window opens on it, later in the
  same launch and in the next one, as Mail's does; a kept pane that no
  longer exists (Sharing) opens the first.  The window keeps the title "Workspace Preferences"
  whatever pane it shows: a folder window may be titled "Desktop" or
  "History" too.  Decided: the preferences window of Mail is the model; its
  pictures are line icons in the same style.  Cards: Q-C-0238.  Test: unit
  `rewrite/Tests/Core/t_PreferencesDescriptions.m` (pane order) and
  `rewrite/Tests/Workspace/t_PreferencesWindow.m` (the items, their
  labels, the selection, a click on an item and the pane kept); contract
  `Tests/Contract/Shell/t_PreferencesWindow.m` and
  `Tests/Contract/Scale/t_ScaledPreferencesWindow.m` (real clicks on the
  items, Command-W and opening again).
- **S-PREF-003** Items inside a pane are found by what they are, not by their
  position; reordering or translating a pane's items cannot send a setting to
  another.  Controls that depend on a switch sit in the rows under it, in
  the control column of the form (S-PREF-201), are disabled with it, and their labels are sized to their text, so no label is
  cut off in any language.  Cards: Q-C-0238, Q-C-0239 (design-away; the
  generator in section 3.2 is the cause removed).  Test: unit `rewrite/Tests/Workspace/t_PreferencesWindow.m`.
- **S-PREF-004** Every control writes its setting when the user changes it,
  through the Settings object, which posts the change notice of its group
  (S-CORE-104, 110).  A pane that shows a setting that can change elsewhere
  (the `defaults` tool, a menu, another pane, the Dock's own menu) updates
  while open (S-CORE-105).  No control waits for a button: a text is written
  once it is entered (Return, or the field losing the focus), and a list is
  written as soon as an entry is added or removed.  Decided: the old app's
  Set and "Activate changes" buttons are not built.  Every write is announced at
  once, with the settings notice and with the toolkit's defaults notice,
  which the toolkit itself posts only when it next saves the defaults, so a
  reader that follows the defaults (the desktop picture) is not left behind.  Cards: Q-C-0237,
  Q-B-0208.  Test: Misc/t_Settings.m (an external value survives the
  application's own writes); unit `rewrite/Tests/Workspace/t_PrefsImmediate.m`
  (no Set or "Activate changes", texts and lists written at once) and
  `rewrite/Tests/Core/t_PrefsDesktopBackground.m` (the defaults notice).
- **S-PREF-005** Nothing is written at quit that the user did not change.
  Note: the old app writes a block of settings (editor, terminal, thumbnails,
  history size, sort order, hidden paths) at quit, which overwrites values
  that other tools set meanwhile (S-CORE-102).  Cards: Q-B-0208.  Test:
  Misc/t_Settings.m.
- **S-PREF-006** Tab walks the controls of the pane shown from the top
  down, and Shift-Tab back; a pane shown after another never keeps the
  key view loop of the controls that are gone.  After a pane is shown the
  window itself holds the focus, so the first Tab goes to the pane's first
  control, as in Mail.  Cards: none.  Test: unit
  `rewrite/Tests/Workspace/t_PreferencesWindow.m` (every pane, from its
  first control).

### 3.2 The panes

For each pane: what it shows, what each control does and its key.  Defaults
and types are those in Core 3.3 unless stated.

- **S-PREF-100** Editor.  The row "Default Editor:" shows the default
  editor application's icon and name (or "No Default Editor"), with a
  Choose... button below the icon, as Mail shows an application in its
  form (S-PREF-201).  Choose opens a file
  panel on the system applications folder that accepts application bundles
  (`app`, `debug`, `profile`) and refuses anything that is not a valid
  application with a message "is not a valid application!".  The choice is
  stored under `defaulteditor` as the editor's name, and the local
  notification `GWDefaultEditorChangedNotification` is posted so everything
  that offers "Open in editor" updates.  A stored editor that is no longer an
  application shows the "seems not a valid application!" message and the
  placeholder.  Cards: none.  Test: unit
  `rewrite/Tests/Core/t_SearchSpecPins.m` (key, notice; the file panel needs
  a window), `rewrite/Tests/Workspace/t_PreferencesWindow.m` (the layout).
- **S-PREF-101** Terminal.  A checkbox "Use Terminal service" and two text
  fields: the program and its arguments, each written once it is entered
  (S-PREF-004); with no program stored the program field shows "xterm", the
  one used.  While the service is used the fields are not selectable.  A
  program name with a space is refused with a message and the field shows the
  stored value again; the arguments may be empty but may not be only
  spaces.  Keys: `terminal_services`, `defxterm`, `defaultxtermargs`.  A
  change applies to the next Open in Terminal.  Cards: none.  Test: unit
  `rewrite/Tests/Core/t_SearchSpecPins.m` and `t_PreferencesDescriptions.m`,
  `rewrite/Tests/Workspace/t_PrefsImmediate.m`; contract
  Shell/t_PreferencesPanes.m.
- **S-PREF-102** No Browser pane and no column width setting.  The old
  application offers "Column width" (`browserColsWidth`, 120 to 362) in a
  Browser pane, but its column views stay 205 wide whatever the value says:
  given at start (`-browserColsWidth 300`) or written by another tool while
  a column view is open, observed by running it.  The theme also registers a
  value for the key, meant for a browser this application does not have.
  Decided: the setting has no meaning here, so the pane is gone; column
  views keep their own width (S-VIEW-202, S-VIEW-209).  Cards: none.  Test:
  unit `rewrite/Tests/Core/t_PreferencesDescriptions.m` and
  `t_SearchSpecPins.m` (no pane, no setting).
- **S-PREF-103** Sorting Order.  A group of five: Name, Type, Date, Size,
  Owner, with the text "The method will apply to all the folders that have no
  order specified", and a Set button.  Here the row "Sort by:" has a pop-up
  of the five, with that text in small grey type under it, as Mail notes
  what a setting does.  Choosing enables Set; Set stores
  `default_sortorder` (0 name, 1 kind, 2 date, 3 size, 4 owner) and posts the
  distributed notice `GWSortTypeDidChangeNotification` with no object; every
  open window shows its new order at once.  A folder's stored sort wins
  over this one (S-CORE-013 ff.).  Decided (generator): the Set button is
  dropped and the choice applies at once, like every other setting.  Cards:
  none.  Test: unit `rewrite/Tests/Core/t_SearchSpecPins.m`.
- **S-PREF-104** Icons.  "use thumbnails" (`use_thumbnails`, default on),
  "Show long names on two lines" (`FSNWrapsIconLabels`, default on; the
  second line applies only when the label is below the icon; off, a long
  name keeps to one line and loses its middle to an ellipsis, and the rows
  of icons are a line lower, as in the old application; every shown view,
  the desktop's included, follows at once), "Inspector follows the
  selection" (`LiveInspector`, default off; it offers the live Inspector of
  S-INSP-501), and a slider
  "Icon size:" from "Small" to "Large" (`iconsize`, default 48) that offers
  exactly the standard icon sizes 16, 22, 32, 48, 64, 96 and 128, one evenly
  spaced tick mark each that it snaps to, so every size is one icon themes
  draw sharply; each mark writes its size exactly.  It is the size of every
  folder that has no size of its own (S-VIEW-349) and of the desktop unless
  the Desktop folder has a size of its own (S-DESK-024).  Open windows and
  the desktop follow at once, also while the slider is dragged (only a new
  mark is written), and also when another tool writes the default.  A
  stored size that is not one of them (52, from an earlier slider in steps
  of 4) shows at the nearest mark and is snapped to it only when it is next
  written, never rewritten by reading; one above 128 shows as 128.  All
  apply to all open windows at once.  Decided (user): the standard sizes,
  128 at most; a folder's own size, set in View Options, may still be up to
  512.  Cards: none.  Test: unit
  `rewrite/Tests/Core/t_SearchSpecPins.m` (defaults),
  `t_PreferencesDescriptions.m` (the sizes and the snapping),
  `rewrite/Tests/Workspace/t_PrefsImmediate.m` (the slider),
  Shell/t_DesktopIconSize.m and Scale/t_ScaledDesktopIconSize.m (desktop and
  folder window at 22 to 128) and
  `rewrite/Tests/Workspace/t_IconLayout.m` (names on one line, at once).
- **S-PREF-105** Spring-loading.  A checkbox "Spring-loaded folders and
  windows" (`SpringLoadedFolders`, default on) and under it a slider "Delay:"
  from "Short" to "Long" (`SpringLoadedFoldersDelay`, 0.1 to 2.0 seconds,
  default 0.5), disabled while the checkbox is off.  Changes apply to the
  next drag.  The delay is stored in dot-decimal.  Cards: Q-C-0239, Q-A-0306.
  Test: unit `rewrite/Tests/Core/t_SearchSpecPins.m`.
- **S-PREF-106** Hidden Files.  Two tabs, Files and Folders; the pane opens
  on the tab shown last.  Files edits one folder's `.hidden` file
  (S-CORE-009): the folder last selected alone in any window (the home
  folder at first), shown by its icon and name.  Load lists its items in
  two lists, Hidden (the file's names, in its order) and Shown (the other
  items in name order, dot files left out, as the dot-file switch governs
  them); arrow buttons between the lists move the selected names across, and
  "Activate changes", enabled once a name moved, writes the hidden names,
  one per line, into the folder's `.hidden` file (an empty file for none);
  the windows showing the folder follow the file as any change in it.
  Choosing another folder drops names moved but not activated.  The folder
  is listed and the file written off the main thread; a file that cannot be
  written is told in an alert.  Folders lists the hidden paths
  (`hiddendirs`), with Add and Remove; each applies at once (S-PREF-004),
  with no "Activate changes" button.  Dot files themselves are switched by
  the View menu and Command-Shift-period (S-CORE-011), not here.  Cards:
  none.  Test: unit `rewrite/Tests/Core/t_SearchSpecPins.m` (the
  `hiddendirs` record), `rewrite/Tests/Core/t_Hidden.m` (reading and
  writing the file), `rewrite/Tests/Workspace/t_PrefsImmediate.m` (the
  tabs and lists); contract Shell/t_PreferencesPanes.m.
- **S-PREF-107** Desktop.  Two tabs.  Background: a color well, "Use image"
  with a Choose button, the placement center, fit, tile, scale, and below
  them a small desktop, 90 points high (at most as wide as the placement
  pop-up, so the pane fits an 800 by 600 screen) and shaped as the screen, showing the background as set: the color, and the picture in use
  placed as the desktop places it (S-DESK-028) at its size relative to the
  screen.  It follows each change at once, reads the picture off the main
  thread (the color alone shows until it is read), and is the drop target
  for a picture file, which reads "Drop a picture file here" while no
  picture is in use.  General: "Omnipresent" (the desktop window shows
  on all workspaces) and a group "Dock" with Show Dock, Position (Left, Right, Bottom), Style (Classic,
  Modern) and the size and magnification settings.  The settings are owned by
  the Desktop and Dock spec (S-DESK-..., Dock section); this pane is a client
  and writes through the same settings path as the Dock's separator menu, so
  the menu, the pane and the Dock cannot disagree; it updates while open when
  the Dock settings change elsewhere.  Decided: the old "Single Click
  Launch" switch is not built: an item in a window or on the desktop never
  opens on a single click, and a Dock tile always does (S-DOCK-031).  Cards: Q-C-0237, Q-B-0179, Q-B-0204,
  Q-B-0208.  Test: unit `rewrite/Tests/Core/t_PrefsDesktopPane.m` (no Single
  Click Launch, and the Dock group: Show Dock as the opposite of `hidedock`, Position,
  Style (`dockstyle`, Classic, Modern, 3D), the size (`docklargesize`, a slider
  of the standard icon sizes in the Dock's range, 32, 48, 64, 96 and 128,
  one evenly spaced tick mark each that it snaps to, never a continuous
  value; a stored value between them shows at the nearest) and Magnification; the live update is `Tests/Workspace/t_PrefsLive.m`;
  the preview is `rewrite/Tests/Workspace/t_PrefsBackground.m`); contract
  Shell/t_PreferencesPanes.m (the preview).
  The Background tab is a "Background" group above them with a color well,
  "Use image" with a Choose button (which also switches the picture on) and
  the placement pop-up; each control writes its keys into `desktopinfo` at
  once (S-DESK-029), keeping the other keys, and the desktop follows at
  once: switching "Use image" on or off, or another placement, shows on the
  desktop without delay.  A
  color never stored shows the desktop's own.  Test: unit
  `rewrite/Tests/Core/t_PrefsDesktopBackground.m` (the record) and
  `rewrite/Tests/Workspace/t_PrefsBackground.m` (the controls and the picture
  drop).  Under the placement pop-up is a drop target: a single picture file
  dropped on it (one the toolkit reads, by extension) becomes the desktop
  picture and switches it on, as Choose does; any other drag is refused.  Not
  built, on purpose: Omnipresent.  The desktop window is always on all
  workspaces (sticky, S-DESK-001) and a switch to turn that off would leave
  the desktop and its disks on one workspace only; the spec of the window wins
  over the old pane.
- **S-PREF-108** File Operations.  A group "Confirmation" of six checkboxes:
  Move, Copy, Link, Move to Trash, Duplicate, Delete Immediately; a ticked box
  means the question is asked; unticked skips it, stored as true under the
  operation name followed by "Confirm" (`moveConfirm`, `copyConfirm`,
  `linkConfirm`, `recycleConfirm`, `duplicateConfirm`, `destroyConfirm`).
  Decided: the old "Show status window" checkbox is not built; the status
  window of file operations is always shown (S-OPS-201).
  Out of the box only Delete Immediately is ticked (S-OPS-008); the
  operations read the boxes the way the pane shows them.
   Cards: none.  Test: unit `rewrite/Tests/Core/t_SearchSpecPins.m`.  See
  Operations spec for what each question asks.
- **S-PREF-109** History.  A stepper and field "Number of saved paths" from 4
  to 10000, default 20 (`history_cache`).  A stored value under 4 reads as 20
  (S-CORE-107).  A change applies to the navigation history of every window at
  once: a shorter limit drops the oldest steps.  Note: the old app keeps the
  value in memory and writes it at quit; the new one writes on change.  The
  limit counts the whole list; the current folder and those Forward still
  reaches are never dropped.  Cards: Q-C-0054, Q-C-0055.  Test: unit
  `rewrite/Tests/Core/t_SearchSpecPins.m` (the limit and notice;
  `t_NavigationHistory.m` pins the history rules and the lowered limit,
  `t_Settings.m` the limit read from `history_cache`; see Views S-VIEW
  4.3).
- **S-PREF-110** Panes that exist as a menu or toolbar setting only are not
  duplicated here: the view type default (`defaultViewerType`, set in the Go
  or View menu: Set Browsing as Default, Set Spatial as Default), the path bar
  and status bar (View menu, global to all windows), hidden-file display (View
  menu).  Cards: Q-B-0095.  Test: unit
  `rewrite/Tests/Core/t_SearchSpecPins.m`.
- **S-PREF-111** There is no Sharing pane.  Cloud Storage is turned on and
  off in the system's Sharing preferences, which write and remove the
  settings file of S-EXT-201; Workspace follows that file as it changes,
  without a restart (S-EXT-209).  Cards: none.  Test: white-box
  `rewrite/Tests/Core/t_PreferencesDescriptions.m` (the pane list).

### 3.3 Generation from setting descriptions

- **S-PREF-200** A setting is described once, as data: its key, type
  (boolean, integer in a range, real in a range, choice from a list, text,
  path, application), default, label, help text, the group it belongs to, the
  pane or panel that shows it, the change notice it posts and the controls it
  needs (checkbox, pop-up, slider, stepper, text field with Apply, file
  chooser, application chooser).  The preferences panes and the View Options
  panel are built from the descriptions of their groups, with the control
  chosen by the type, in the order of the descriptions.  A pane with a custom
  control (the Browser column ruler, the Hidden Files lists, the Desktop
  background picture) is built from the same descriptions for everything but
  that control.  Budget: this is how Preferences, View Options and Dialogs
  fit in 3.5k lines (PLAN 7.1).  Cards: Q-C-0238 (design-away), Q-C-0243
  (design-away).  Test: unit
  `rewrite/Tests/Core/t_SearchSpecPins.m` and `t_PreferencesDescriptions.m`.
- **S-PREF-201** The labels are looked up by key in the localizable strings
  of the pane, never concatenated from parts; a control sized to its text
  and laid out by the toolkit's rules (the appearance metrics of the
  Views spec), so a long German or
  Finnish label widens the pane and the window follows.  Each pane is a
  form as in Mail: labels end with a colon and stand right-aligned in a
  left column ending at 200, their controls start 8 later in one column,
  pop-ups and sliders 220 wide; a pane starts 15 under the toolbar, keeps
  24 from the sides and 20 under its lowest row; rows are 12 apart,
  switches of one group 8 and a new group 16.  A switch has its title
  beside it; the first switch of a group has the group's name in the label
  column.  A label longer than the column widens the column for its pane.
  The text is 13 points, notes 11 points in grey (the metrics in
  `rewrite/Workspace/GWPanelMetrics.h`).  Cards: Q-C-0239.
  Test: unit `rewrite/Tests/Workspace/t_PreferencesWindow.m` (labels, group titles and
  button titles are looked up in the table "Preferences" of the strings bundle by their English
  text; the entries of pop-ups and the labels of the toolbar items are looked up the same way).
- **S-PREF-202** The generator reads and writes only through the Settings
  object; the object clamps and defaults (S-CORE-101, 107).  A control shows a
  value corrected on read; it never writes the correction back.  Cards:
  Q-A-0208, Q-A-0209.  Test: unit
  `rewrite/Tests/Core/t_PreferencesDescriptions.m`.
- **S-PREF-203** A setting shown in more than one place (the Dock position in
  the Desktop pane, the Dock menu and the Dock's own settings; "Show Preview" in
  the menu and the Info pane) is one description, with one change notice;
  every place observes it.  Done for the Dock position and magnification:
  the descriptions `dockposition` and `dockmagnification` (Desktop pane)
  are written by the Dock menu through the same description, and the Dock
  observes the settings notice.  "Show Preview" already goes through the
  one Settings object.  Cards: Q-B-0179, Q-C-0243.  Test: unit
  `rewrite/Tests/Core/t_SettingsGroups.m`.
- **S-PREF-204** Settings of the other specs are described by those specs
  with the same record, so a new setting needs one description and no pane
  code.  The preferences window lists the panes by the groups that ask to be
  shown in it.  Cards: none.  Test: unit
  `rewrite/Tests/Core/t_PreferencesDescriptions.m`.

### 3.4 The View Options panel

The panel is the generated editor of one folder's view settings.  Its
behaviour as a window is S-VIEW-308; its content is here.

- **S-PREF-300** View > Show View Options (Command-J) opens one panel for the
  front viewer window; the title is the folder's name and "View Options" ("Pictures View Options"); it
  has one pane for the kind of view the window shows (icons, list, columns),
  and it follows the front window, showing "nothing to edit" when no viewer
  is front.  The panel is not hidden when the application is deactivated and
  keeps the window it acts on across the use of a menu in the menu process
  (which deactivates it): the window it acts on is the one that was main last.
  Command-J again closes it; while it is shown the item, in the View menu
  and in the empty-space context menu, reads Hide View Options
  (Viewers/t_ViewToggles.m).  It takes the keyboard when shown, so that Close
  Window closes it (S-DESK-051).
  Cards: Q-C-0247, Q-C-0250 (isolate-external, Menu draft M1).  Test:
  Keys/t_KeyCommands.m (second Command-J),
  Viewers/t_FrontWindow.m (follows the front window), Misc/t_ViewOptionsPanel.m
  (the title).
- **S-PREF-301** Icon view pane: Icon size slider 16 to 512 (the size the
  window draws, 48 by default, shown in its label: "Icon size: 48 x 48"),
  Grid spacing slider 54 to 100, Text size pop-up 10 to 16, Label position
  pop-up (Bottom or Right), Show item info, Show icon preview, Arrange By
  (None, Snap to Grid, Name, Kind, Date Modified, Date Created, Size, Label),
  Background pop-up (White, Color, Picture; the color well, or the picture
  well and its chooser, appear below it once the background is not white).  Ranges are clamped to
  the nearest value; an
  arrangement the pop-up does not offer shows as None.  The stored record
  keeps the alias of a background picture that is not on this system, so
  saving the folder does not lose a picture another system set.  The
  arrangement pop-up and View > Sort By set the same stored arrangement
  (S-VIEW-016).  Cards: Q-C-0245, Q-A-0169.  Test: Misc/t_ViewOptionsPanel.m
  (label position, item info, icon preview, background), unit
  `rewrite/Tests/Workspace/t_ViewOptionsPanel.m` (icon size, pop-ups,
  background controls); ranges missing.
- **S-PREF-302** List view pane: Text size pop-up 10 to 16, Icon size (Small
  16, Large 32), the columns that can be ticked in Finder's order (Date
  Modified, Date Created, Date Last Opened, Size, Kind, Label, Version,
  Comments; the Name column is always shown), Use relative dates, Calculate
  all sizes.  Cards: none.  Test: Misc/t_ViewOptionsPanel.m,
  Viewers/t_ListView.m (Calculate all sizes).
- **S-PREF-303** Column view pane: Text size 10 to 16 (default 12), Show icons,
  Show icon preview (no effect while icons are off), Show preview column,
  Arrange By (None, Name, Kind, Date Modified, Date Created, Size, Label).
  These are one set for every folder, kept once in the application's defaults
  and shared by every column view, which follow a change at once; they are not
  part of a folder's record, as in Finder (E30).  Each option writes only its
  own key, so options never set stay unwritten and their defaults can still
  change in a later release.  Note: two of Finder's own key names for these are
  swapped (its show-preview key means show icons); the defaults keys here are
  named by what they mean: `GWColumnViewTextSize`, `GWColumnViewShowIcons`,
  `GWColumnViewShowIconPreview`, `GWColumnViewShowPreviewColumn` and
  `GWColumnViewArrangeBy` (the icvp `arrangeBy` values).  Show preview
  column off gives a selected file no preview column.  Cards: Q-C-0243,
  Q-A-0207, Q-A-0208, Q-A-0209.  Test: Misc/t_ViewOptionsPanel.m (the pane
  only).
- **S-PREF-304** A check box at the top, "Always open in icon view" (or list
  view, column view), stores the view style for the folder.  Choosing a view
  for the folder in its window writes the style too and ticks the box
  (S-VIEW-373, as the old application does); unticked, the style is dropped
  from the folder's record, since Finder stops counting the view as chosen
  without it.
  Only the options of the kind of view shown are written to the folder's
  record; a view the user has not set up is never written.  Cards: Q-C-0244.
  Test: Misc/t_ViewOptionsPanel.m, unit `rewrite/Tests/Core/t_FolderViewState.m`;
  Misc/t_DSStoreState.m (Q-C-0044, related).
- **S-PREF-305** Changes apply to the window at once and are written to the
  folder's record 0.4 seconds after the last change, so a slider drag writes
  once.  The panel shows no saved state.  Moving to another window first writes a pending change to
  the window it was made in; before this, moving on only cancelled the pending
  write and a change made just before was lost.  Closing the panel writes a
  pending change too.  Cards: Q-C-0248, Q-C-0249.  Test:
  Misc/t_ViewOptionsPanel.m (written while the window stays open).
- **S-PREF-306** The panel's place is stored in the defaults key
  `GWViewOptionsPanelPlacement` as its upper-left corner in screen pixels and
  its width in points (520 to 800), a dictionary with the keys `left`, `top`
  and `width`; only the width is adjustable and the
  height follows the options of the view shown; the minimum width is given in
  pixels like the frame and scaled by the user-space scale factor.  The window
  system's frame autosave is not used because it loses the theme border (8
  pixels of width, 4 of position) each time the panel opens.  Cards:
  Q-C-0246, Q-C-0251 (isolate-external, libs-gui drafts G7 and G1).  Test:
  Viewers/t_FrontWindow.m (Q-C-0251), Misc/t_ViewOptionsPanel.m (the place
  survives closing).

### 3.5 History and default applications

- **S-PREF-400** History is the navigation history of Views (S-VIEW 4.3): Back
  and Forward, capped by `history_cache`.  This area states the limit and its
  pane only (S-PREF-109).  The history is a pure model with no window or
  node types, items compared by equality, and an item that is no longer valid
  (a deleted folder) is dropped before any step; when the current folder has
  vanished from the history the next item becomes current and the position is
  clamped; going back and forth between two folders collapses the repeated
  pair so Back does not walk through the same pair again and again.  Cards:
  Q-C-0054, Q-C-0055, Q-C-0056, Q-C-0057.  Test: unit
  `rewrite/Tests/Core/t_NavigationHistory.m` (no contract test yet, which
  needs WTP calls for history).
- **S-PREF-401** Default application per type.  The application that opens a
  type is chosen where Finder chooses it: in the Info window ("Open with",
  with "Change All...") and in the Open With menu's Other entry, never in the
  preferences window.  A choice for one file stores a per-file binding in its
  Finder metadata; "Change All..." binds the application to every file of the
  same extension (and its type) and posts the distributed notification
  `GWAppForExtensionDidChangeNotification` with the application and the
  extensions, which the running application turns into an update of the
  system workspace's role for each extension.  Opening an item uses first the
  item's own binding, then the application bound to its type or extension,
  then the application the registry knows for it, then asks.  The list the
  registry keeps of applications is rebuilt once when the file manager shows or
  launches an application it does not know or whose Info.plist is newer, and
  every running application is told to read it again; an application deleted
  since is left out of a menu that is about to open.  `GWOpenWith
  noteApplication:` (called when an application is opened, launched with a
  document or chosen by Other...) asks for that rebuild when the list does
  not know the application or its Info.plist is newer than the last rebuild;
  `GWRebuildGate` runs it on a thread one at a time, and requests during a
  run cause one more run.  Test: `rewrite/Tests/Workspace/t_AppListRebuild.m`
  (Q-B-0060, Q-B-0068).  The Inspector spec owns
  the Info window part; the registry and the Launch Services shape belong to
  the Core Services spec; this rule fixes the observable chain.  File >
  Open With (after Open) and the context menu of documents list the
  applications every selected item can open with: the default first, then
  the others by name ignoring case, each titled by its name alone, without
  ".app" and without a mark for the default (the old menu has none), then
  a separator and "Other...".  Other... runs an open panel in the
  Applications folder for an application, with an "Always Open With" check
  box when one item is chosen; the panel comes after the command has
  returned.  The per-file binding is Finder's: resource 'usro' id 0 in the
  item's resource fork, holding the application's path length as a
  big-endian 32-bit number and the path in UTF-8, zero padded to 1024 bytes.
  A fork that already holds other resources (a custom icon, an alias record)
  is not replaced: the binding is refused with a message.  The Info window
  has an "Open with" section after Name & Extension: a pop-up of the
  applications (choosing one binds this file), the note "Use this
  application to open all documents like this one." and "Change All...",
  which asks before it changes the kind.  Cards: Q-B-0149
  (Dock applications saved with name and path), Q-B-0085.  Test:
  Shell/t_OpenWith.m (menu, context menu, Other...); the binding and the
  notice are unit tested (rewrite Tests/Workspace/t_InteractionRules.m).
- **S-PREF-402** The default editor and terminal are separate, because they
  are not tied to a type: Editor opens plain-text and "Open in editor"
  requests; Terminal opens Open in Terminal.  The folder (the one selected folder, else
  the window's) and the program (the preference, xterm when empty; an
  absolute path as it is, a name on the search path) are decided by plain
  functions in `GWTerminalChoice`.  Where the Terminal application is
  installed it opens Open in Terminal, as in the old application (observed:
  Terminal starts with `defxterm` xterm and `terminal_services` off): a new
  process of it starts in the folder, since Terminal takes no folder to
  open and runs its window's shell where it was started.  The program of
  the preferences runs instead where Terminal is missing, or when the user
  chose one other than xterm without asking for the terminal service.  The
  old application ignores such a choice and its shell runs in its own
  working folder, not the one selected (old-app bugs).  Cards: Q-B-0085.
  Test: unit `rewrite/Tests/Core/t_SearchSpecPins.m`,
  `rewrite/Tests/Workspace/t_TerminalChoice.m`, `t_Launcher.m`; contract
  Shell/t_OpenInTerminal.m.

### 3.6 Design notes (Preferences)

- One Settings object and one description table; the window, the View Options
  panel, the Dock menu and the status bar toggle read the same descriptions.
- The window is a toolbar of panes and one pane, as in Mail, not tabs.
- No setting is written at quit.  The old function that wrote 12 settings at
  quit is gone: each setting writes when changed (Core 3.1).
- Budget (PLAN 7.1): Preferences, View Options and Dialogs 3.5k lines
  together.

---

## 4. Cards covered and left out

Covered (cited above): Q-A-0084, 0169, 0207 to 0209, 0213, 0214, 0226,
0281, 0287, 0291 to 0304, 0306, 0318 to 0320; Q-B-0010, 0016, 0017, 0085,
0095, 0149, 0179, 0204, 0208, 0244, 0262; Q-C-0054 to 0057, 0064, 0074,
0077, 0081, 0125, 0169 to 0185, 0199 to 0208, 0210 to 0214, 0237 to 0252.

Left out here because another spec owns them: Q-A-0075 (link
facts in the Info window, Inspector spec); Q-A-0133 (alias resolution, Metadata spec);
Q-C-0058 (Rewind schedule); Q-C-0209 (an autorelease pool detail of a
directory walk, dropped); Q-C-0201 (a testability seam, dropped: the new
panel factory is injected its own way); Q-C-0240 is covered by S-LOOK-409;
Q-A-0282 (saving the folder store atomically, Metadata spec); Q-A-0329
(icon code takes its settings from the Settings object, design-away, Core
spec); Q-B-0002 and 0005 (related user data in the data-trash dialog,
Operations spec); Q-B-0032 to 0037 (global shortcut settings, Shell spec);
Q-B-0055, 0059 (launch environment and tool path, Shell spec); Q-B-0131
and 0137, 0199, 0208's Dock parts (Dock spec).

Triage note.  The old unit suites under `Tests/Search`, `Tests/FindCriteria`,
`Tests/FileViewer`, `Tests/Workspace` and `Tests/ViewOptions` pin most of the
cards above at the unit level; they are not contract tests, so this spec
marks "missing" where no `Tests/Contract` file exists.

## 5. Decided and open questions

Decided (2026-12-16):

- The search bar defaults to File Name matching, not Contents (S-SRCH-012),
  because the index is optional.  Finder defaults to Contents.
- Scope defaults to the folder the window shows (S-SRCH-011), not the whole
  computer.
- Search results show in a list with an added Where column, as Finder 10.6
  (S-SRCH-400).
- A search is one history step; Back returns to the folder (S-SRCH-003).
- Preview and thumbnail generators share one registry keyed by uniform type
  (S-LOOK-301).
- The thumbnail store keeps the old on-disk format (PNG with leading text
  chunks, one index) and imports the old freedesktop cache once; it does not
  write the freedesktop layout (S-LOOK-401, 410).
- Look Inside follows Finder 10.6 (Space, Command-Y, Option-Space, arrows);
  the overview key (Command-Return) and the strip layout are our own.
- Preferences write on change and never at quit (S-PREF-005); the Sorting
  Order pane applies at once (S-PREF-103).

Decided after review (2026-12-16):

- The freedesktop cache is read once on import and never written
  (S-LOOK-410).  Sharing would double disk use for little gain.
- The first release shows search results as a list only; icon and column
  results come later if asked for.
- No "When performing a search" preference.  A search always starts in the
  folder the window shows, as the old app does.
- The helper process keeps the name `searchtool`, so the contract test stays
  as it is.
- Outside preview generators are bundles in `Library/Previewers` of each
  domain; the time limit is a fixed 2 seconds.
- The Look Inside overview replaces an index sheet.
- The Attribute criterion needs the index in the first release; walker-side
  attributes wait for the GWMetadata rewrite.

Open:

1. NSMetadataQuery: does the GNUstep base class gather, update and sort as
   documented?  A spike is needed before choosing real class or own shape
   (S-SRCH-600).
