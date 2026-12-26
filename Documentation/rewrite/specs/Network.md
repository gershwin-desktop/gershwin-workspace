<!-- SPDX-License-Identifier: BSD-2-Clause -->
<!-- Copyright (c) 2026 Simon Peter -->

# Behaviour spec: network browsing and writing disk images

Status: draft 1 for review by the planner, 2026-12-16 (task T-030).  Written
clean room (PLAN section 3) from the quirk cards of the areas Network,
ISOWrite and Volumes and from public documentation: DNS-SD and the Avahi
client, RFC 1001/1002 (NetBIOS name service), WS-Discovery 2005/04 and the
Devices Profile, gio(1), sshfs(1), ssh_config(5), sudo(8), the block device
pages of the Linux, FreeBSD and OpenBSD manuals.  Prose only.

Scope:

1. Network: the services found on the local network and how sources are
   merged, the Network window, Go > Network and Go > Connect to Server,
   mounting and unmounting shares, credentials, failures.
2. Image writing: which images and devices qualify, the erase
   confirmation, the privileged write, progress and Stop, verification;
   and Format Disk, which uses the same helper.

Volumes in general (the mount table, unmount routes, the removal record)
are S-PLAT-601 to S-PLAT-612 in Operations.md; the rules here only add to
them.

Conventions.  Rule ids are S-NET-NNN and S-ISO-NNN; the hundreds digit
names the sub-area.  Each rule ends with its cards and its test.  Tests are
paths below `Tests/Contract/`, or white-box paths below `rewrite/Tests/`
where named; "Test: missing" means neither exists.  "Decision" marks a
choice taken here that departs from the old application.  "Gap" marks a
rule that the rewrite does not implement yet, with the reason.

---

# Part 1. Network

Purpose.  The Network window lists the servers found on the local network.
Opening one connects to it and shows its share as a folder.  Connect to
Server does the same for a server typed by address.  The user never waits
for discovery: the window opens at once and fills as servers are found.

## 1.1 Discovery (0xx)

- **S-NET-001** Discovery runs on a thread of its own with its own run loop.
  The run loop is kept alive by a port source of its own, so it does not
  return at once when no timer is scheduled.  Browser callbacks arrive on
  that thread; what the user sees is handed to the main thread, also while
  a modal panel runs.  No call made for discovery ever runs on the main
  thread.  Cards: Q-C-0217, Q-C-0235.  Test: unit
  `rewrite/Tests/Platform/t_NetworkBrowserThread.m` (the thread, its port, the
  hand-over in modal mode, Stop; that no discovery call runs on the main
  thread is not asserted beyond that) and white-box `rewrite/Tests/Platform/t_Network.m`
  for the merge it feeds.
- **S-NET-002** Discovery starts a few seconds (3) after launch, so the
  windows of the session are restored first.  Hosts remembered from the last
  session are shown first, but only those that still answer at their
  address (a connection to the service's port within one second); then the
  first probe round runs.  Cards: Q-C-0220, Q-C-0234.  Test:
  Shell/t_NeedsWTP.m (observing the start needs WTP).
- **S-NET-003** Three sources are used: DNS-SD (mDNS) for the service types
  `_smb._tcp`, `_sftp-ssh._tcp`, `_webdav._tcp` and `_webdavs._tcp`;
  WS-Discovery (a Probe for `wsdp:Device` sent to 239.255.255.250 port 3702
  from that port when free, ProbeMatches of type Computer kept, the host
  name taken from the metadata exchange); and the NetBIOS name service (a
  broadcast name query for the wildcard name, then a node status query to
  each answering host).  The last two find SMB servers that never announce
  over mDNS, which many do not.  Cards: Q-C-0215, Q-C-0219, Q-C-0236.  Test: unit `rewrite/Tests/Platform/t_Network.m`.
- **S-NET-004** DNS-SD is used only when the base library was built with a
  browser backend, and only once its daemon listens on its socket (for
  Avahi `/run/avahi-daemon/socket` or `/var/run/avahi-daemon/socket`), since
  the Avahi backend aborts the whole process when it browses without its
  daemon.  The check is repeated before every round, so a daemon started
  later is used.  The WS-Discovery and NetBIOS rounds need neither and run
  regardless.  Cards: Q-C-0218, Q-C-0219, Q-C-0116.  Test:
  Viewers/t_Browsing.m (Go > Network works with no daemon in the session).
- **S-NET-005** SMB probe rounds: the first a few seconds after start, then
  every five minutes, so hosts that went away disappear on a network where
  nothing else would trigger a round.  A service announced over mDNS asks for
  an extra round, because hosts that never announce show up only then.
  Requests for a round are coalesced (one pending at most) and rounds start
  at least 45 seconds apart; a request never blocks its caller.  Cards:
  Q-C-0222, Q-C-0234.  Test: unit `rewrite/Tests/Platform/t_Network.m`.
- **S-NET-006** A multicast datagram leaves through one interface only, so
  the WS-Discovery probe is sent once for each local IPv4 address; a probe
  is repeated four times 0.3 s apart (UDP loses datagrams and answers come
  after a random delay).  Connections of the metadata exchange are
  non-blocking with a hard timeout, so a host that does not answer cannot
  stall a round.  Cards: Q-C-0216, Q-C-0235.  Test: missing (manual, needs
  two interfaces; the probe sends real multicast datagrams).
- **S-NET-007** Merging.  The sources describe one server in different
  words, so a server is one host: two findings are the same host when they
  share an IPv4 address, or when their names match ignoring case, a
  trailing dot and a `.local` suffix (NetBIOS names are case-insensitive and
  the same machine has an mDNS name in another spelling).  The name shown is
  the mDNS instance name when there is one, else the WS-Discovery name, else
  the NetBIOS name, else the address.  A host lists each kind of service it
  offers once.  Cards: Q-C-0221.  Test: unit `rewrite/Tests/Platform/t_Network.m`.
- **S-NET-008** The local machine is never listed: a finding whose address is
  one of this machine's IPv4 addresses, or whose name is this machine's name,
  is dropped as soon as it is resolved.  Cards: Q-C-0216, Q-C-0223.  Test: unit `rewrite/Tests/Platform/t_Network.m`.
- **S-NET-009** A host found only by the SMB rounds leaves the list when a
  round no longer finds it; a host announced over mDNS leaves when its
  announcement is withdrawn.  A host found by both stays while either finds
  it.  Cards: Q-C-0234.  Test: unit `rewrite/Tests/Platform/t_Network.m`.

## 1.2 The Network window (1xx)

- **S-NET-101** Go > Network (Shift-Command-K) opens a folder window titled
  "Network" on a folder that holds one entry per server, never per service,
  and, when the servers belong to two or more workgroups, a folder per
  workgroup (its name in capitals) that holds that workgroup's servers too.  The folder is the
  application's own (in its per-user temporary folder), so it is an ordinary
  folder to every view: icons, list and columns all show it, and entries
  appear and go through the folder model as hosts come and go.  With no
  discovery running it is simply empty, and it never blocks.  The sidebar's
  Network row (the `/Network` domain) is highlighted while a window shows
  this folder, as the old application highlights it for its `/Network`.
  Cards: Q-C-0116.  Test: Viewers/t_Browsing.m (Q-C-0116), unit
  `rewrite/Tests/Workspace/t_SidebarHighlight.m` (the highlight).
- **S-NET-102** An entry is named after the host (a slash in the name becomes
  a hyphen; not a colon, which GNUstep takes for a drive letter at the start
  of a name).  It is a folder, so every view opens it as one; what discovery
  knows of the server (its services, address, model) the application keeps
  in memory.  An entry is made again only when its kind or its device
  changed, so the window does not flicker on every round.  A host that
  offers neither file sharing nor printing is not listed.  Cards: none.
  Test: unit `rewrite/Tests/Platform/t_Network.m`.
- **S-NET-103** Opening a server or a workgroup opens it as the folder it is,
  in the same browsing window; opening a share connects to it (S-NET-112).
  Only the Network folder's own entries are such; anything else (a folder
  inside a mounted share, a file there that looks like an entry) is handled
  as an ordinary item.  Cards: Q-B-0242, Q-C-0145.  Test: Viewers/t_NeedsWTP.m
  (Q-C-0145), Shell/t_NetworkDevices.m.
- **S-NET-104** A host with several services connects with the first of SMB,
  SFTP, WebDAV over TLS, WebDAV.  Decision: Finder asks nothing here either;
  the other services stay reachable through Connect to Server.  Cards: none.
  Test: unit `rewrite/Tests/Platform/t_Network.m`.

- **S-NET-110** The Network window wears the globe `Network.icns` (S-DESK-050)
  wherever its place is drawn, and its path bar shows that one place, named
  Network, not the folders the application keeps it in.  It is the only
  place that wears the globe: a mounted share is a disk (S-DESK-050).  A
  server's window shows the path from Network on (Network, then the
  server).  Cards: none (old application's A/B shots).  Test: unit
  `rewrite/Tests/Workspace/t_VolumePictures.m`, `t_SidebarLook.m`.
- **S-NET-111** The servers of the network are devices, never documents, as
  the classic convention draws them: a server wears the picture of what it
  is, a file server (its name or the model it announces says NAS, server,
  storage and the like), a printer (it offers printing only) or else a
  computer; a workgroup wears the network globe, a share the share point
  folder.  Each entry folder holds its picture as its own icon
  (`.dir.tiff`, hidden as every dot file), so every view, the path bar and
  the sidebar draw it, and the icon cache keys these folders by path, not
  by the folder kind.  The old application lists one globe per service
  ("Storage NAS (smb)", "Storage NAS (sftp)").  Cards: none.  Test: unit
  `rewrite/Tests/Platform/t_Network.m`, `rewrite/Tests/Workspace/t_ServerStore.m`,
  Shell/t_NetworkDevices.m.
- **S-NET-112** A server's folder holds its shares, asked for on a worker
  thread each time its window shows it (again after 30 s): the shares SMB
  lists (`smbclient -L`, as the guest or as the user connected as) and, for
  SFTP, one share "Home" for the user's home folder, shown at once while SMB
  is still asked.  Opening a share mounts it (S-NET-3xx) and shows it in the
  same browsing window; a spatial window or one closed meanwhile opens a
  window of its own.  The attempt never holds the window: the main thread
  keeps which window asked, by number, and the worker only the request.
  Cards: none.  Test: Shell/t_NetworkDevices.m.
- **S-NET-113** A server's window shows a bar over its shares, as tall as the
  Trash's (S-VIEW-306): "Connected as: Guest" (or the name connected as) at
  the left, the Connect As... button at the right.  Connect As... asks in a
  sheet (S-NET-402's panel) for a name and a password, with Guest and
  Registered User for SMB; the shares are listed again as that user, and
  shares opened afterwards are mounted as that user.  Name and password are
  kept in memory for the session only (S-NET-402).  Cards: none.  Test:
  Shell/t_NetworkDevices.m.
- **S-NET-114** The sidebar's SHARED section lists the servers found, with
  their device pictures, by name; past eight an "All..." row leads to the
  Network window.  A server with a share mounted gets an eject button,
  which unmounts its shares on a worker thread.  A share mounted from a
  server that was not found (typed into Connect to Server) is listed after
  the servers, under its volume name, with its eject button.  The section
  follows discovery and mounts by notification, never by polling.  Cards:
  none.  Test: Shell/t_NetworkDevices.m, unit
  `rewrite/Tests/Workspace/t_SidebarLook.m`.

## 1.3 Connect to Server (2xx)

- **S-NET-201** Go > Connect to Server... (Command-K) opens the Connect to
  Server window (S-NET-207), not a modal panel, so the application goes on
  while it is open, with the server address (the newest recent server, or
  `sftp://` when there is none, as the old application suggests it) and,
  behind the clock button beside it, the recent servers (the last ten
  connected, newest first) and Clear Recent Servers.  Return connects,
  Escape and the close button close the window.  Cards: none.  Test: unit
  `rewrite/Tests/Workspace/t_NetworkConnect.m`, `t_ServerStore.m`,
  Shell/t_ConnectToServer.m, Shell/t_PanelPlace.m.
- **S-NET-202** Addresses: `smb://` (and `cifs://`), `sftp://` (and
  `ssh://`), `dav://`, `webdav://` or `http://` for WebDAV, `davs://`,
  `webdavs://` or `https://` for WebDAV over TLS (`webdav://` and
  `webdavs://` are the spellings the old application listed); every WebDAV
  spelling is kept with the recent servers as `dav://` or `davs://`.  An address without a scheme is SMB.  A user name may be
  given as `name@host`, a port after a colon, a share or folder after the
  host.  A password in the address is refused (it would be stored with the
  recent servers): the password is asked for.  Other schemes (`afp`, `ftp`,
  `nfs`, `vnc`) are refused with a message naming the scheme.  Cards: none.
  Test: unit `rewrite/Tests/Platform/t_Network.m`.
- **S-NET-203** A value that would break out of quoting in what is passed on
  (quotes, a backslash, a comma in an option list, control characters, a
  leading dash) is refused, never escaped: no mount tool's quoting is relied
  on.  Cards: Q-C-0229.  Test: unit `rewrite/Tests/Platform/t_Network.m`.
- **S-NET-204** An SMB address without a share lists the server's shares (with
  `smbclient -L` where installed, anonymously first) and asks which one to
  connect to; without the lister the share is asked for by name.  Cards:
  none.  Test: unit `rewrite/Tests/Platform/t_Network.m`.
- **S-NET-205** An address of the form `sftp://[user@]host[:port][/path]`
  from another program or a service browser is read with the same parser as
  a typed one: the scheme in any case, spaces and a trailing newline around
  it, a user name with escapes (`me%40corp` is `me@corp`, and is shown so), an IPv6 host in brackets (`[fe80::1]:2200`, handed to
  sshfs in brackets too), a port of digits from 1 to 65535 (a colon with no
  port names none), a bare slash is no path.  A password, no host, an empty
  host or a bad port are refused.  Cards: none.  Test: unit
  `rewrite/Tests/Platform/t_Network.m`.
- **S-NET-207** The Connect to Server window follows the classic convention
  and is laid out by the metrics of the classic dialogs (500 points wide;
  margins 15 at the top, 24 at the sides, 20 at the bottom; labels 17 high,
  8 above their control; fields 22 high; 16 between controls, 20 between
  groups; push buttons 20 high, at least 100 wide, 12 apart): "Server
  Address:" over the address field, with "+" (adds the address to the
  favorites) and the recent servers' clock button beside it; "Favorite
  Servers:" over the list of favorites (kept in the order added, written
  the one way S-NET-202 reads them, each once; a double-click connects);
  Remove at the bottom left (on while a favorite is chosen), Browse (Go >
  Network) and Connect, the default, at the bottom right.  An address that
  cannot be used is refused with its reason before anything is kept.  The
  same layout holds at any scale factor, the metrics being points.  Cards:
  none.  Test: Shell/t_ConnectToServer.m, Scale/t_ScaledConnectToServer.m,
  unit `rewrite/Tests/Workspace/t_NetworkConnect.m`, `t_ServerStore.m`.
- **S-NET-206** The application declares the `sftp` URL scheme in its bundle
  (`CFBundleURLTypes`).  An sftp link handed to it (the toolkit's
  `application:openURL:`, also at launch with `-GSOpenURL`, and
  `application:openURL:` sent to the `Workspace` service of S-PLAT-704) opens
  Go > Connect to Server with the link's host, port, user and path filled
  in, on a later turn so the caller does not wait on the modal dialog; the
  password is typed into that dialog.  The field shows the address as read
  (user decoded), a folder's trailing slash kept.  The call answers at once,
  not when the dialog closes (the old application holds the caller, which
  can then time out).  A string handed to the service's
  `openFile:` that is an sftp link does the same.  A link the parser refuses
  (S-NET-205, in particular one carrying a password) shows an alert with the
  reason and opens nothing (title "Connect to Server" and the reason itself,
  e.g. "Type the password when asked for it, not in the address.": it says
  what was wrong and what to do, where the old application's "Error" alert
  only said the link had no valid host or held a password).  The application's own URL opener
  (`GWLauncher openURL:`) takes sftp links the same way and never looks for an
  application for the scheme, so the application cannot hand its own link
  back to itself.  Other schemes are not the dialog's.  Cards: none.  Tests:
  unit `rewrite/Tests/Platform/t_Network.m` (the route),
  `rewrite/Tests/Workspace/t_NetworkConnect.m` (the field starts with the
  link), contract `Tests/Contract/Shell/t_SftpLink.m` (both applications, the field
  read back by copying it).

## 1.4 Mounting and unmounting (3xx)

- **S-NET-301** Tools per protocol, each run without a shell, its arguments
  as separate words: SFTP through `sshfs`, SMB through `smbnetfs`, WebDAV
  through AVFS (S-NET-309), as the old application did; all are FUSE file
  systems run as the user, so no root is needed.  No GNOME, GLib or GTK
  program or library is used (no gvfs, no `gio`).  The mount runs off
  the main thread; the window opens on the share only after a real mount.
  A missing tool fails the attempt with a message naming it ("smbnetfs is
  needed to connect to SMB servers, and it is not installed.", "AVFS is
  needed to connect to WebDAV servers, and it is not installed."), and the
  alert offers its package with PackageManager (S-SHELL-129).  Cards:
  Q-B-0062, Q-B-0223.  Test: unit `rewrite/Tests/Platform/t_Network.m`.
- **S-NET-309** A WebDAV server is a folder of the AVFS tree
  (`#dav:http:HOST[:PORT]/PATH`, `#dav:https:` over TLS), opened in a
  window once it lists.  The tree is the user's own AVFS when `AVFSBASE`
  names it (as mountavfs(1) reads it), else `AVFS` in the application's
  per-user temporary folder, not `~/.avfs` (which the old application
  used): a tree that mirrors the whole system does not belong in the home,
  where every program that walks the home would enter it.  `avfsd FOLDER`
  is started when no live AVFS serves the folder (a dead one, as after a
  crash of its daemon, is unmounted first, S-NET-304).  The first attempt
  sends no login; a server that refuses it ("Permission denied") gets the
  credentials panel of S-NET-402 (name and password, no guest), and the
  name and password are written, as davpass(1) does, to AVFS's control
  files `#dav_ctl:HOST@/username` and `password` (any realm): AVFS keeps
  them in its memory, so the password reaches no disk and no command line.
  They are written with `dd conv=notrunc`, since AVFS 1.2 ends on a
  control file that is truncated (the old application lost its AVFS that
  way).  A refused login says "The server did not accept the user name or
  password."; a closed port or an unknown name "No WebDAV server answers at
  this address."; a missing folder "The folder was not found on the
  server."; an address with a `#` (AVFS's own separator) is refused.
  Ejecting a WebDAV folder unmounts nothing: the AVFS tree is shared.
  Decision: where AVFS is not installed (it is not packaged on every
  system) the attempt fails naming it; davfs2 is no alternative, since
  only root or an fstab entry per server may mount it.  Cards: none.  Test:
  unit `rewrite/Tests/Platform/t_Network.m`; contract
  `Tests/Contract/Shell/t_ConnectWebDAV.m` (rclone serving WebDAV on
  127.0.0.1, with and without a login; dashes without rclone, avfsd or a
  usable FUSE device).
- **S-NET-308** An SMB mount: smbnetfs is started in the foreground
  (`smbnetfs -f MOUNTPOINT`), so its process is the mount and ending it is
  the unmount.  Its configuration is written to a private folder made for
  this mount only (mode 0700, the files 0600), which the tool is given as
  its home: an empty `.smb/smb.conf`, and `.smb/smbnetfs.conf` with no
  debug output, an 8 s SMB timeout, hidden `$` shares, the desktop
  keyring lookup off (`use_libsecret "false"`, whose default is on), one
  `auth` line
  (server, user, password, each in double quotes) and one `host` line for
  the server.  A user name written `DOMAIN\user` is passed as
  `DOMAIN/user`; an empty user name is the guest.  A server, user or
  password containing a double quote or a line break is refused with "The
  user name or password contains a character that cannot be passed to
  smbnetfs.", never escaped by guesswork.  The mount counts as up when the
  mount folder's device differs from its parent's (checked every 0.25 s
  within the deadline of S-NET-307); then the server's folder
  (`MOUNTPOINT/SERVER`) is listed once, and a listing that fails ends the
  attempt with "Could not connect to SERVER.  Check the user name and
  password."  The share the user chose opens as
  `MOUNTPOINT/SERVER/SHARE`.  On any failure the tool is ended and the
  private folder and the mount folder are removed; on unmount the private
  folder is removed as well.  Cards: Q-C-0228.  Test: unit `rewrite/Tests/Platform/t_Network.m`.
- **S-NET-302** sshfs mounts go to a folder named after the server and the
  path, under `Volumes` in the application's per-user temporary folder,
  created on demand.  A folder name in use gets a number.  Cards: none.
  Test: unit `rewrite/Tests/Platform/t_Network.m`.
- **S-NET-303** The SMB server is named by its IPv4 address when discovery
  knows it, since NetBIOS and `.local` names do not resolve on every
  network; likewise sshfs is given the address of a `.local` host on the
  BSDs (whose resolvers may not do mDNS), with the host name kept as the
  host key alias so the key check still uses the name.  Cards: Q-C-0228,
  Q-C-0232.  Test: unit `rewrite/Tests/Platform/t_Network.m`.
- **S-NET-304** A server already mounted (from an earlier session, or after
  a crash) is found in the mount table and reused rather than mounted twice;
  a mount found but not answering within three seconds is unmounted first.
  Cards: Q-C-0224, Q-B-0061.  Test: unit `rewrite/Tests/Platform/t_Network.m`.
- **S-NET-305** Unmounting a share follows S-PLAT-606 and S-PLAT-608: it is a
  user unmount (no removal alert), the viewers showing it close, a FUSE
  share is unmounted as the user (an smbnetfs share by ending its process,
  S-NET-308).  The
  mount folder the application made is removed afterwards with rmdir only,
  which refuses a folder that is not empty and never lists it (a listing of
  a mount that is still there could hang).  Cards: Q-C-0225, Q-C-0226,
  Q-B-0065, Q-B-0106, Q-B-0221, Q-B-0227.  Test: unit `rewrite/Tests/Platform/t_Network.m`.
- **S-NET-306** What a mount changes besides the mount itself (recent
  servers, windows, alerts) happens on the main thread; the worker hands the
  result over and does nothing else.  Cards: Q-C-0227, Q-B-0063, Q-B-0224.
  Test: unit `rewrite/Tests/Workspace/t_NetworkConnect.m`.
- **S-NET-307** Every tool run for the network has a deadline (60 s for a
  mount, 10 s for a listing, 3 s for a liveness check); a tool past its
  deadline is ended and the attempt fails with "The server did not answer".
  Decision: the old application had no deadline for mounts.  Cards:
  Q-C-0231.  Test: unit `rewrite/Tests/Platform/t_Network.m`.

## 1.5 Credentials (4xx)

- **S-NET-401** The SSH host key is remembered on first sight in the
  application's own known-hosts file, and must match afterwards: a changed
  key fails the connection with a message saying the server's identity
  changed.  A password is sent only to a server whose key was already
  known: the first attempt runs without a password (so public key login
  works, and the key gets recorded); only if it is refused is the password
  asked for, and the second attempt demands the recorded key.  Only
  the older algorithms the user allowed for a server (S-NET-404) are added
  after the client's defaults; nothing else changes what the SSH
  configuration offers.  Cards: Q-C-0230.  Test: unit `rewrite/Tests/Platform/t_Network.m`.
- **S-NET-402** SMB tries without credentials first (as guest); when
  refused, a panel asks for name and password with a "Guest" choice.  A
  password never appears on a command line, where other users could read
  it: sshfs reads it on its standard input, smbnetfs from its private
  configuration (S-NET-308).  The panel is laid out by the classic metrics
  (S-NET-207), the server's picture at its top left.  Decision: passwords
  are not stored: a name and password given for a server found on the
  network are kept in memory until the application quits (S-NET-113), and
  no desktop keyring service (GNOME Keyring, libsecret, KWallet) is used.  Cards: none.  Test: unit `rewrite/Tests/Platform/t_Network.m`.
- **S-NET-403** Cancel in the credentials panel ends the attempt quietly.
  Cards: none.  Test: unit `rewrite/Tests/Workspace/t_NetworkConnect.m`.
- **S-NET-404** An SFTP server that offers only older algorithms, as old
  embedded servers (Dropbear on routers, NAS boxes and printers) do, is
  reached after the user agreed; nothing is weakened silently.  When ssh
  finds no algorithm in common it says so with the server's offer ("no
  matching key exchange method / host key type / cipher / MAC found. Their
  offer: a,b", or "client x server a,b" before OpenSSH 7.0; its messages
  are read as S-NET-503 describes).  The offer is intersected with what the
  installed client lists (`ssh -Q kex`, `key`, `cipher`, `mac`, asked once
  per session; ssh refuses to run on a name it does not know).  If any
  remain, and `ssh -G` takes them, a dialog laid out by the classic metrics
  (S-NET-207), titled "Connect to Server" with the server's picture, asks:
  "The server "NAME" only supports the older key exchange method
  diffie-hellman-group14-sha1, which is less secure.  Do you want to
  connect using it?" (several algorithms and kinds are named together, in
  the order key exchange, host key type, cipher, message authentication
  method), with a checkbox "Remember for this server" (checked) and the
  buttons Cancel and Connect (the default).  Cancel ends the attempt
  quietly: nothing is mounted or remembered.  Connect tries again with
  exactly those algorithms appended to the client's defaults with the "+"
  form (so they rank last), for this connection only; a further kind found
  missing next is asked about together with what was allowed so far.  On
  success, with the checkbox on, the algorithms are kept for that server
  and port in the defaults key `GWSFTPApprovedAlgorithms` ("host:port" to
  ssh option to names) and used for later connections without asking; a
  changed host key (S-NET-401) forgets them, and deleting the key forgets
  every server (there is no other interface).  When nothing in the offer is
  supported, or what was allowed still does not do, there is no question:
  the alert says the server and this computer have no such method in
  common, with ssh's line (S-NET-503).  The options go into sshfs's
  `ssh_command` (the same client that was asked), since sshfs passes on only
  the ssh options it knows, with commas escaped for its option parser.
  Without an ssh client (Windows) nothing is asked or added.  Decision: the
  checkbox starts checked, as a host key is recorded on first sight: the
  question is about this server, and asking at every connection would only
  teach to click Connect.  Cards: none.  Test: unit
  `rewrite/Tests/Platform/t_Network.m`, `rewrite/Tests/Workspace/t_NetworkConnect.m`;
  contract `Tests/Contract/Shell/t_SftpLegacyServer.m` (runs its own sshd
  restricted to older algorithms; dashes without sshd, sshfs or a usable
  FUSE device).
## 1.6 Failures (5xx)

- **S-NET-501** One alert per failed connection, after every route tried,
  naming the server and the reason as the tool gave it (its first error
  line), or "The server did not answer" after the deadline, or which program
  is missing.  The server is named by its host (or the name discovery gave
  it), with the port when it is not the protocol's own (445, 22, 80, 443),
  never by the folder of the address: "sftp://host/some/folder" fails as
  "host", "dav://127.0.0.1:8099/dav" as "127.0.0.1:8099".  The credentials
  panel and the question of S-NET-404 name it the same way.  Cards:
  Q-B-0064, Q-B-0226.  Test: unit `rewrite/Tests/Platform/t_Network.m`,
  `rewrite/Tests/Workspace/t_NetworkConnect.m`; contract
  `Tests/Contract/Shell/t_ConnectWebDAV.m` (closed ports with a folder,
  sftp and webdav).
- **S-NET-502** A failed mount leaves nothing behind: the folder made for it
  is removed with rmdir.  Cards: Q-C-0226.  Test: unit `rewrite/Tests/Platform/t_Network.m`.
- **S-NET-503** A failed SFTP connection shows the reason ssh gave, not
  sshfs's "read: Connection reset by peer": sshfs does not pass ssh's
  messages on, so its ssh writes them (`-E`, in its `ssh_command`) to a
  private file in the application's folder, removed after the attempt.
  The line with a known reason is said in plain words with ssh's own line
  after them in parentheses: no key exchange method, host key type, cipher
  or message authentication method in common (the server's offer is in
  ssh's line), the user name or password not accepted, the connection
  refused, the name not found, the server not reached.  A changed host key
  gives S-NET-401's message, and a refused key login without a password
  asks for one (S-NET-401).  Another line is shown as ssh wrote it, notes
  such as a newly recorded host key skipped; when ssh wrote nothing, the
  first error line of sshfs is shown (S-NET-501).  Cards: none.  Test: unit
  `rewrite/Tests/Platform/t_Network.m`; contract
  `Tests/Contract/Shell/t_SftpLegacyServer.m` (a server offering only a key
  exchange no client has).

---

# Part 2. Writing a disk image to a device

Purpose.  File > Write Image to Disk... copies a disk image (a bootable
installer, for example) block for block onto a removable disk, erasing it.
It is one of the operations of Operations.md part 1: it has a row in the
progress window with Stop, and ends with one alert.

## 2.1 What qualifies (0xx)

- **S-ISO-001** Images: a regular, readable, non-empty file whose extension
  is `iso`, `img` or `raw` (any case).  The command is enabled only when
  exactly one such item is selected.  Cards: none.  Test: unit `rewrite/Tests/Platform/t_ImageWrite.m`.
- **S-ISO-002** Devices: whole disks only, never a partition.  On Linux the
  block devices of `/sys/block` except loop (Format Disk takes those too,
  S-ISO-502), RAM, zram, device-mapper, md, optical and floppy devices; on FreeBSD the disks of the GEOM configuration
  (`kern.geom.conftxt`); on OpenBSD those of `hw.disknames`, written through
  their raw whole-disk node.  On the BSDs partitions are found from the
  device names and the mount table, never by reading the raw device, which
  needs privileges.  Cards: Q-C-0186.  Test: unit `rewrite/Tests/Platform/t_ImageWrite.m`.
- **S-ISO-003** Never offered: the disk that holds the root, `/boot`,
  `/boot/efi`, `/efi`, `/usr` or `/var`, or swap; a disk whose partitions are
  held by the device mapper or RAID (on Linux, `holders`); a read-only disk;
  a disk that is not removable (on Linux the removable flag, a USB or MMC
  path; on FreeBSD `da` and `mmcsd`; on OpenBSD `sd` and `umass` disks that
  hold no system mount); a disk smaller than the image, where its size is
  known.  Each refusal has a sentence saying why.  Cards: Q-C-0187,
  Q-C-0193.  Test: unit `rewrite/Tests/Platform/t_ImageWrite.m`.
- **S-ISO-004** With nothing that qualifies, the command says so in one alert
  that lists the disks seen and why each was refused.  Cards: Q-C-0193.
  Test: missing (a modal alert over the real disks; the refusals it lists are
  `Tests/Platform/t_ImageWrite.m`).
- **S-ISO-005** Dropping one image (S-ISO-001) onto the icon of a volume,
  in a folder window or on the Desktop, writes it to the disk that volume is
  mounted from (S-ISO-002): there is no disk chooser, the erase question of
  S-ISO-101 is asked with "Verify after writing" on it, and the volumes are
  unmounted as in S-ISO-102.  A disk that is refused (S-ISO-003) is told
  in one alert saying why, and nothing is copied.  The drop is taken also
  where the volume takes no files (read-only): a volume with no disk an image
  can be written to then says so, while a writable one gets an ordinary copy.  With Option (or Command)
  held, or dropped on a folder that is no volume or on a window's
  background, the drop is an ordinary copy.  The questions are queued, not
  run inside the drop.  Cards: Q-C-0187, Q-C-0193.  Test: white-box
  `rewrite/Tests/Platform/t_ImageWrite.m` (finding the disk of a volume),
  `rewrite/Tests/Workspace/t_InteractionRules.m`, Shell/t_SystemVolumes.m.

## 2.2 The erase confirmation (1xx)

- **S-ISO-101** An alert picks the disk (name, size and device of each one
  that qualifies, the first preselected) and whether to verify (on by
  default): "Choose the disk to write "image" to.", the menu of the disks
  as its accessory view below the text, "Verify after writing" as its
  suppression checkbox at the bottom left, and Continue (the default) and
  Cancel.  Then a critical alert asks once more, naming the image, the
  disk, its size, its device and the volumes on it that will be erased;
  its default button is Cancel, the other "Erase and Write".  Both are
  NSAlerts (S-OPS-009).  Cards: none.  Test: unit
  `rewrite/Tests/Workspace/t_Alerts.m` (the disk choice).
- **S-ISO-102** After the confirmation every volume on the disk is unmounted,
  not ejected, so the disk stays there to be written.  A volume whose
  unmount failed but whose mount point is no longer in the table counts as
  unmounted (a race with a disk that went away).  A volume that stays
  mounted ends the request with an alert naming it, before anything is
  written.  Cards: Q-C-0188, Q-B-0106.  Test: unit `rewrite/Tests/Platform/t_ImageWrite.m`.

## 2.3 The privileged write (2xx)

- **S-ISO-201** The write is done by a small helper inside the application
  bundle, run as root through `sudo -A` (the askpass prompt).  The helper
  is plain C, linked to nothing but the C library, so sudo clearing the
  library path does not matter.  The image and the device reach it as
  separate arguments, so no shell ever reads a file name.  Decision: the
  old application wrapped a helper that needed the library path; this
  design removes the wrapper.  Cards: Q-C-0189.  Test: unit `rewrite/Tests/Platform/t_ImageWrite.m`.
- **S-ISO-202** The helper checks again, as root, what it is given: the
  image a regular file, the device under `/dev` and a disk device (a block
  device on Linux, a block or character device on the BSDs), the image not
  larger than the device.  On Linux it opens the device exclusively, so a
  disk with a mounted partition is refused by the kernel.  Cards: Q-C-0187.
  Test: unit `rewrite/Tests/Platform/t_ImageWrite.m`.
- **S-ISO-203** The helper reports on its standard output, one line each:
  `PROGRESS write <done> <total>`, `PROGRESS verify <done> <total>`, and
  `ERROR <sentence>` before a failing exit.  The write counts as done only
  when the helper exits with status 0; sudo refusing the password, or a
  helper that was killed, prints no error line.  The reason shown is the
  first error line, else the last line that is not a progress line, else
  the exit status.  Cards: Q-C-0191, Q-C-0194.  Test: unit `rewrite/Tests/Platform/t_ImageWrite.m`.
- **S-ISO-204** After writing, the helper flushes the device and, on Linux,
  asks the kernel to read the partition table again.  The system then mounts
  the new volumes by itself; a future disc burner must unmount, write,
  rescan, wait for the automount and only then eject.  Cards: Q-C-0195.
  Test: missing (manual, Linux only).

## 2.4 Progress and Stop (3xx)

- **S-ISO-301** The write is an operation with a row in the shared progress
  window (S-OPS-201 to S-OPS-209), titled as a copy of the image to the
  device, with the bytes written, the rate and the time left.  The row
  reads the operation's status dictionary only.  Cards: Q-C-0190.  Test: unit `rewrite/Tests/Workspace/t_ImageWriteOperation.m`.
- **S-ISO-302** The state of a write changes on the main thread only; the
  thread that reads the helper reports to it.  The transitions are fixed:
  idle, validating, confirming, unmounting, writing, verifying, then one of
  completed, failed, cancelled, which are final.  A Stop that arrives after
  the helper finished the image comes too late: the write is reported as
  done.  Cards: Q-C-0198.  Test: unit `rewrite/Tests/Platform/t_ImageWrite.m`.
- **S-ISO-303** Stop ends the helper (through sudo, which passes the signal
  on); a helper left running would go on writing as root.  A stopped write
  says the disk may be unusable until it is erased.  Cards: Q-C-0194.  Test: unit `rewrite/Tests/Workspace/t_ImageWriteOperation.m` (Stop is asked for only while writing; ending the helper needs a process).
- **S-ISO-304** Reading the helper's output is driven by the run loop of the
  reading thread, so Stop takes effect at once and does not wait for the
  next output line.  Cards: Q-C-0192.  Test: unit
  `rewrite/Tests/Workspace/t_ImageWriteStop.m`.

## 2.5 Verification (4xx)

- **S-ISO-401** With verification on, the helper, still as root, reads back
  three samples of 4 MiB (start, middle, end of the image) after dropping
  the device's cache and compares them with the image.  A failed or short
  read counts as a mismatch.  A mismatch fails the write with the place it
  was found.  Cards: Q-C-0196.  Test: unit `rewrite/Tests/Platform/t_ImageWrite.m`.
- **S-ISO-402** Verification cannot be stopped halfway (a partial check means
  nothing); Stop is ignored while it runs, and the row keeps its bar moving
  through the last part of the scale.
  Cards: Q-C-0197.  Test: unit `rewrite/Tests/Workspace/t_ImageWriteOperation.m`.

## 2.6 Format Disk (5xx)

Purpose.  "Format Disk..." erases a disk and leaves one FAT32 volume on it,
which every system reads (a USB stick or SD card made ready for use).  It
uses the helper, the progress window and the alerts of the image write.
Old application (run, not read): the item sits in the context menu of a
writable disk between Eject and Get Info; it erases the whole device behind
a critical confirmation whose default is Cancel; its helper clears the
first MiB and every signature, writes a PC partition table with one FAT32
partition from 1 MiB to the end and runs mkfs.vfat -F 32 -n NAME on it, the
name in capitals with every other character, spaces too, as underscores,
eleven at most, "UNTITLED" for none.  It offers no other file system and no name field.

- **S-ISO-501** Offered in the context menu of one selected disk icon on the
  Desktop, between Eject and Get Info, only for a volume mounted writable
  from a device under `/dev` (also a Linux loop device), not through FUSE,
  and none the system lives on (S-ISO-003's mount points).  A disc image or
  a share never gets it.  Decision: the old application offers it on the
  root too when the root is on a device, then refuses; here it is not
  offered there.  Cards: none.  Test: unit
  `rewrite/Tests/Platform/t_DiskFormat.m`, Shell/t_DiskImages.m (under
  `Tests/run-disk-images.sh`).
- **S-ISO-502** The whole disk of the volume is found as in S-ISO-002, loop
  devices included.  A disk that holds the system or swap, is held by a
  volume group or RAID, or is read-only is refused with one alert saying
  why; a disk that is not removable may be formatted.  Then an alert asks
  "Format "<disk>"?", naming the disk, its size and device, the FAT name it
  will get, whether it is removable and every volume on it with its device
  and folder, and that this cannot be undone; Cancel is the default (Return
  keeps the disk), the other button is Format.  After Format every volume
  of the disk is unmounted as in S-ISO-102, through the Desktop's own
  volume list, so no "removed without being ejected" alert follows
  (S-PLAT-608).  Decision: the old alert also names the partition map; that
  needs privileges to read and is left out.  Cards: none.  Test: unit
  `rewrite/Tests/Platform/t_DiskFormat.m`, Shell/t_DiskImages.m.
- **S-ISO-503** The volume's name becomes the FAT name by the FAT rules of
  disk renaming (S-PLAT-611, `GWFileSystemTools.h`): capitals, accents
  dropped, refused characters as underscores, at most eleven bytes,
  "UNTITLED" for none.  The helper checks the name again against the same
  table, as root.  Decision: the old helper also turned spaces into
  underscores; FAT takes spaces and other systems show them, so they stay,
  as a rename keeps them.  Cards: none.  Test: unit
  `rewrite/Tests/Platform/t_DiskFormat.m`.
- **S-ISO-504** The file system is made by the system's own program, listed
  in the file system table of S-PLAT-611 and found in the system folders
  only: Linux `mkfs.vfat -F 32 -n NAME`, FreeBSD and
  OpenBSD `newfs_msdos -F 32 -L NAME`, on the first partition: Linux
  `sdb1`, or `p1` after a name that ends in a digit (`mmcblk0p1`,
  `loop3p1`); FreeBSD slice `da0s1`; OpenBSD the raw node of the first
  foreign partition, `rsd1i`.  A missing program fails the request with its
  name.  Cards: none.  Test: unit `rewrite/Tests/Platform/t_DiskFormat.m`.
- **S-ISO-505** The helper of S-ISO-201 erases, run as `gwimagewrite --erase
  NAME -- DEVICE` through `sudo -A`.  It checks the device as in S-ISO-202
  (on Linux an exclusive open, refused while a volume is mounted), clears
  the first and the last MiB (old tables, signatures, a backup table at the
  end), writes a boot record with one FAT32 (LBA, type 0C) partition from
  1 MiB to the end, and has the system read it (Linux: re-read the table,
  and add the partition by hand where the kernel shows none; FreeBSD reads
  it when the disk is closed).  A disk that cannot hold partitions (a loop
  device without them) is cleared again and gets the file system on the
  whole device.  It waits up to ten seconds for the partition's node, runs
  the program of S-ISO-504 with a fixed environment and reports three
  steps as `PROGRESS write N 3`.  The request is an operation with a row in
  the progress window titled "Erasing "<disk>"", a bar moved by the steps
  and no Stop (a disk erased halfway holds no file system).  It ends with
  one alert: "Format Complete" naming the disk and the FAT name, or
  "Format Failed" with the helper's reason.  Cards: none.  Test: unit
  `rewrite/Tests/Platform/t_DiskFormat.m` (the table on a file),
  `rewrite/Tests/Workspace/t_ImageWriteOperation.m` (the row); the helper on
  a loop device by hand, as root.

---

# Part 3. Cards covered and left out

Covered: Q-C-0186 to Q-C-0198, Q-C-0215 to Q-C-0236, Q-C-0116 (network
part), Q-C-0145, Q-B-0242, and for what they add to S-PLAT-6xx: Q-B-0061 to
Q-B-0065, Q-B-0106, Q-B-0221 to Q-B-0227.

Left to other specs: Q-B-0001, Q-B-0012, Q-B-0071, Q-B-0107, Q-B-0108,
Q-B-0117 to Q-B-0121, Q-B-0213 to Q-B-0218 (Operations.md 3.7).  Q-C-0233
(verbose flags) does not apply: no tool is run verbose.  Q-C-0236 (scanner
versus parser) is an implementation choice; the parse results are pinned.

Open questions:

1. Decided on 2026-12-16: nothing GNOME, GLib or GTK is used.  SMB goes
   through smbnetfs (S-NET-308), WebDAV through AVFS (S-NET-309), passwords
   are not kept in a keyring (S-NET-402).
