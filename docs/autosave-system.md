# Autosave System

## File selection

- The built-in path is `~/Documents/SattoPad/SattoPad.md`. Only an uninitialized built-in memo may be created automatically. Once it has been read or written successfully, a missing file cannot be recreated by autosave after a restart. For pre-upgrade users with no prior local initialization marker, a missing built-in file cannot be distinguished from a first-ever launch.
- `MemoCatalog` owns the explicitly selected memo and reads v1 Space assignments or legacy single-file preferences only when migrating. Old preferences and source files are left untouched. Missing or unresolvable references remain listed; unknown or corrupt catalogs are not reset. The editor resolves the selected reference exclusively: a stored bookmark that cannot be resolved requires reselection, even when something exists at its old path. A reference without a bookmark uses its own recorded absolute path.
- During a load, the editor and preview show the loading state rather than another memo's contents. A missing, unreadable, or non-UTF-8 target cannot receive edits. Security scope spans each operation and stays acquired while a file observation descriptor is live. A stale but resolvable bookmark can be used; access that stops working requires explicit reselection rather than an automatic preference rewrite.

## Saving and conflicts

- The main actor owns the current memo, draft, select/load generation, and one-second debounce. Superseded loads and input from a different editor generation cannot change the active draft. A switch commits only after the outgoing draft is safely saved; otherwise the outgoing target and draft stay visible. This avoids keeping dirty drafts for several memo targets simultaneously.
- Each write captures the target, generation, last-observed file identity and bytes, and exact submitted text. Serial I/O compares the disk state under `NSFileCoordinator` before replacing the file. It compares original bytes rather than only normalized editor text or timestamps. Updates to existing files are atomic; first creation refuses to replace any existing file.
- File and parent-directory observers re-arm when an external editor atomically replaces an inode. A fresh read after re-arming closes the observation gap. Matching snapshots are ignored rather than suppressing every notification for a fixed period after our own write.
- If the file changed externally while a draft is pending, autosave stops; it does not write over the new contents or recreate an externally deleted memo. Retry, copy the draft, or explicitly discard and reload. Normal Quit waits for the pending save and is canceled if a save is blocked. Force Quit or process loss does not guarantee recovery of an unsaved in-memory draft.
- File coordination protects cooperating writers. Independent programs that write between verification and replacement without coordinating are not covered by a kernel-level compare-and-swap; this is not a guarantee against all possible simultaneous writes.

## Verification

From an isolated checkout, run `bash scripts/test-storage.sh`. The script compiles only production storage files and a non-hosted test driver. It uses temporary files and isolated test preferences, without launching Satto Pad. It covers target selection and editor generations, conflicting writes and deletion, failed bookmarks, atomic replacement, safe first creation, and the flush gate used by Quit. Tested on local APFS without exercising macOS UI permissions.

Use a separate test app identity and dummy notes for a future manual check of long-press preview, permission revocation, normal Quit, and explicit memo selection across Space changes. Do not use the installed app's default file for regression tests.
