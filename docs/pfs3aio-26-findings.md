# pfs3aio 26.0 beta: findings and ideas for Phoenix

Written 2026-12-10, updated 2026-12-11 after feedback from a pfs3aio developer (section 6).
Notes to revisit, not a finished document.

Sources:

- The archive `pfs3aio_26_beta.lha` (handler `$VER: Professional-File-System-III 26.0 beta
  PFS3AIO-VERSION (10.12.2026)`, SHA-256 `62919d5f...b021e2`), compared with the public
  Aminet pfs3aio 3.1 (handler 19.2, 2018, SHA-256 `185fae78...f16047`).
- stressfs runs of both under Copperline: `ci/m5/reports/pfs3-aio-19.2/` and
  `ci/m5/reports/pfs3-aio-26.0/`, summarised in `ci/m5/pfs3-aio-status.md` and
  `docs/verdict-matrix.md`.
- `~/src/sqlite/upstream/pfs3-flush.md` for the flush behaviour.

Each item says how well it is known: **measured** (seen in our own runs), **readme** (claimed
in the archive's readme, not checked by us), or **idea** (a suggestion).

## 1. What we measured: 19.2 against 26.0

- **Packet behaviour is the same.** `stressfs conform` gives line-for-line identical
  verdicts on both: 36 pass, 4 declared deviations, plus the engine self-test. (measured)
- **Random runs are clean on both.** Seeds 1-3, 2000 operations each. (measured)
- **26.0 commits later than 19.2.** With 26.0, deletes made just before the program ended
  were lost when the emulator exited at once, so a second conform run on the same volume
  sometimes failed with "object exists" (203). 19.2 never showed this. stressfs now sends
  `ACTION_FLUSH` and waits 1.5 s at the end of a run (`stressfs_flush_volume()`).
  (measured)
- **Free blocks differ slightly.** The same fresh 32 MiB partition, formatted with the same
  26.0 `pfsformat`, reported 59,218 blocks on 26.0 and 59,157 on 19.2. Cause not
  investigated. (measured)
- **`ACTION_FLUSH` still reports success after failed device writes** in 26.0, as in 19.2.
  (measured, in the sqlite repo)

What stressfs cannot see yet: power cuts, failed writes, damaged volumes and the commit
deadline. Those are where 26.0 claims its improvements, and they need the crash and
fault-injection layers that are planned but not built.

## 2. PFS3 deviations from the documented packet behaviour

Both versions, all declared in `data/stressfs.quirks`. (measured) `ACTION_SET_FILE_SIZE`
returning the new size was on this list by mistake: it is the documented behaviour (section 6).

| Packet | PFS3 does | Shared with FFS? |
| --- | --- | --- |
| `ACTION_NIL` | returns 0 / 209 (action not known) | yes |
| `ACTION_LOCATE_OBJECT`, exclusive, on the root | grants the lock | yes |
| `ACTION_SAME_LOCK` | returns 1 for the same object, 0 for the same volume (on purpose, `dd_SameLock` in `dd_funcs.c`) | no, FFS returns DOSTRUE |
| `ACTION_RENAME_OBJECT` | succeeds but leaves a stale res2 (205) | FFS has the same class of bug on `ACTION_IS_FILESYSTEM` |

Open question: does dos.library's `SameLock()` still answer correctly on PFS3? There is no
wrapper test for it yet.

PFS3 also shows three DosTypes, all normal: the partition is `PFS\3`, the volume's DosList
DiskType is `PFS\1` (from the rootblock), and `ACTION_INFO` answers `DOS\3` on purpose so
C:Info and Workbench accept the volume.

## 3. What the 26.0 readme says changed since 19.2

All **readme** unless marked.

**Durability**

- Changes reach the disk within about 1 second of the first change. Upstream master used
  5 seconds, and 19.2 had no deadline, so steady activity could delay a write
  indefinitely. (The later commit is consistent with what we measured.)
- A power cut during a commit no longer lets a later write overwrite live data: the
  rootblock extension is copied, not rewritten in place.
- A failed write keeps the cached data. The root block write is checked.
- After Ctrl-Amiga-Amiga the volume is flushed, then write protected.

**Damaged volumes**

- Chains, links, parents, geometry, the root block and directory blocks are validated, so
  damage gives an error instead of a crash or hang.
- An error requester during mount at boot no longer stops the whole machine booting.
- While a volume is write protected after an error, the same error is shown once, not per
  block (253 times on one test volume).

**DOS list and disk changes**

- The DOS list stays locked only while its entries change.
- A volume entry is freed only while the list is locked. Before, a program reading the
  list could walk freed memory.
- A disk changed while another program holds the list no longer receives the old volume's
  writes.
- The first access while the list is held waits up to about 4 seconds, then gives "No disk
  present". 19.2 waited for ever.

**Packets and API**

- `ACTION_EXAMINE_ALL_END` answers DOSTRUE.
- Close and EndNotify are carried out on an inhibited volume.
- Comments can be 79 characters, as on FFS. Examine and ExAll return at most 79.
- Overwriting a file without the W bit fails, as on FFS. Before, the file was emptied
  first.
- Info on Kickstart before 3.2 reports large volumes in bigger blocks so the Workbench
  percentage does not overflow.
- Hard links show the right size after the file is emptied or resized.

**Device access**

- Block sizes of 1024, 2048 and 4096 bytes for new volumes. 19.2 cannot read those.
- TD64/NSD detection and DirectSCSI fixes. A MaxTransfer under 4 KB no longer fails every
  transfer.
- Handler files have an even number of longs, because the Emu68 1.0 RDB loader hangs on an
  odd one.

**Tools**

- `pfsdoctor` repairs more and deletes less (many cases listed in the readme).
- `pfsupdate` (new) writes the handler into the RDB so a power cut leaves the old or the
  new one whole.
- `rdbrescue` (new, Windows) puts an earlier handler back when the Amiga no longer boots.
- `pfsformat` can set the size of the reserved area. It always waits for Enter, so scripts
  must feed it input (`ci/m5/pfs-format.c`).

## 4. Ideas for Phoenix

All **idea**. Phoenix (`~/src/unnamed-fs`) has code touching most of these areas already.
How it behaves in each case has not been checked, so read these as things to test, not as
known gaps.

1. **A commit deadline.** State how long acknowledged data may sit uncommitted, and hold to
   it under steady activity. PFS3's "1 second after the first change" is a clear promise
   that can be tested.
2. **Flush must report failure.** If a device write made during `ACTION_FLUSH` fails, the
   flush must fail. PFS3 and SFS both get this wrong. `~/src/sqlite/upstream/flushprobe.c`
   and `run-flushprobe.sh` are a ready-made test.
3. **DOS list discipline.** Hold the list only while changing entries. Free a volume entry
   only under the lock. Never wait on the list without a time limit.
4. **Fail safely at mount.** A damaged volume should give an error, go write protected,
   show a requester once, and never block the boot.
5. **Validate what is read from disk.** Bound every chain walk and length, so damage gives
   an error and not a crash.
6. **Small compatibility details.**
   - Info block-count overflow on large volumes under Kickstart before 3.2.
   - A handler file with an even number of longs, for the Emu68 RDB loader.
   - Comments of up to 79 characters.
   - Check the W bit before truncating a file on overwrite.
   - Answer `ACTION_EXAMINE_ALL_END`.
7. **Follow FFS on `ACTION_SAME_LOCK`.** FFS matches the documentation, and pfs3aio 26.0
   beta 2 is reported to do the same now.
8. **Clear res2 on success.** Both FFS and PFS3 leave stale values in places.
9. **Tooling.** A power-cut-safe RDB handler updater, a way back when a new handler does
   not boot, and a repair tool that prefers trimming to deleting.

## 5. Loose ends

- Why the earlier PFS3 setup failed with "No disk present" is not isolated. The working
  recipe differs in the ROM (3.1, not 3.2.2), the bootable flag, `rdb_cyls` and the
  handler version. Flip one at a time, starting with the ROM.
- The FFS V40 and V47 random runs were redone on 2026-12-11 and diverge on every seed
  (section 6).
- No `SameLock()` wrapper test (see section 2).
- The 61-block difference in section 1.
- Whether a newer public pfs3aio than Aminet 3.1 exists was not confirmed.

## 6. Feedback from a pfs3aio developer (2026-12-11)

They ran stressfs on pfs3aio 26 and on FFS under AmigaOS 3.2 in WinUAE.

**Their results, which match ours:** `RANDOM` passes 2000 of 2000 steps on seeds 1-3, and
`CONFORM` shows the same deviations we recorded.

**Fixed in beta 2, according to them (not tested here, we have no beta 2):**

- A successful rename left error code 205. This is our `pfs3-success-leaves-res2-stale`.
- `ACTION_SAME_LOCK` answered 1 and now answers -1. This is our `pfs3-same-lock-returns-1`.
- Just after boot the volume could be missing for 0.1 s (error 218). This is new to us. It
  may be related to the "No disk present" failure in section 5, but that is a different
  error.

Both `pfs3-*` quirks above will need a version limit once beta 2 can be told apart from
beta 1 by its version string.

**Two stressfs bugs they found, both confirmed and fixed:**

- `RANDOM` did not close the file its last step had opened, so teardown could not delete
  it. On the next run in the same boot session, `wipe_directory()` retried the failed
  delete for ever. Teardown now closes the file, and the wipe stops with an error message.
- The `ACTION_SET_FILE_SIZE` checks expected DOSTRUE, following the packet table in the
  AmigaDOS manual. The `SetFileSize()` autodoc documents the new size, and FFS, PFS3 and
  Phoenix all return it. The checks now expect the exact sizes, and the four quirks that
  excused them are removed.

**What the reruns showed (measured):**

- The hang on a reused FFS V40 volume is not explained by the open-file bug. With both
  fixes in, a second `RANDOM` or `CONFORM` pass on a used FFS V40 volume still times out
  with no output.
- FFS V40 and V47 diverge from the random model on every seed. Five of the six cases are
  one behaviour: after a truncating `SetFileSize()`, FFS moves the file position to the
  new end of file even when the position was below the new size. The autodoc says it
  should stay. PFS3 19.2 and 26.0 keep the position. Worth checking what Phoenix does.
- The sixth, FFS V40 seed 1 at step 64, is a content mismatch and is not explained.
