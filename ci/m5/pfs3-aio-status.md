# PFS3-AIO boot environment -- M5 status: achieved

PFS3-AIO mounts, formats and runs `stressfs conform` and `stressfs random` under Copperline,
for both the current public release and the 26.0 beta. Reports: `ci/m5/reports/pfs3-aio-19.2/`
(Aminet pfs3aio 3.1, handler 19.2, SHA-256 185fae78...f16047, 2018) and
`ci/m5/reports/pfs3-aio-26.0/` (26.0 beta, 10.12.2026, SHA-256 62919d5f...b021e2). The
verdict matrix (`docs/verdict-matrix.md`) does not include them yet.

## Working recipe

`ci/m5/build-pfs3-aio-hdf.sh`, adopted from sqlite's `research/phase0/fs-matrix.sh`:

- Kickstart **3.1 (40.68) A1200** ROM, 8M fast RAM, `[ide] master`.
- RDB with `rdb_cyls=12`, the handler embedded with `fsadd`, one **non-bootable**
  partition, DosType `0x50465303`.
- Formatted on the Amiga with `pfsformat ... QUICK NOICONS`. `pfsformat` always waits for
  Enter, so `ci/m5/pfs-format.c` runs it with stdin from `yes.txt`.
- Volume label `Work`, so `VOLUME Work:` identifies (see the README gotcha).

## What changed from the earlier failing attempt ("No disk present")

The earlier script used Kickstart 3.2.2, a `bootable` partition, `rdb_cyls=4` and the 19.2
handler, formatted interactively. Which of those mattered was **not isolated**; the working
recipe differs in all of them (the DosType string is not one of them: `rdbtool` parses
`PFS3` and `0x50465303` identically). The most likely cause is the ROM, since the failure
was in the handler's own disk-presence check. Flipping one variable at a time, starting
with the ROM, would settle it.

## Findings (Kickstart 3.1 ROM, same recipe and `pfsformat` 26.0 for both handlers)

| | 19.2 (public) | 26.0 beta |
| --- | --- | --- |
| `random` seeds 1-3, 2000 ops each | all pass | all pass |
| `conform`, with the PFS3 quirks applied | 36 pass, 4 declared deviations, 1 fail (engine self-test) | same |
| `conform` twice in a row on one volume | clean | clean (needs the end-of-run flush below) |

Without quirks, conform first showed 6 failures besides the self-test on both handlers,
identical line for line. Two of them were stressfs's mistake: `ACTION_SET_FILE_SIZE` (grow
and truncate) returns the new size in res1, which is what the `SetFileSize()` autodoc
documents. The checks now expect the size, on the advice of a pfs3aio developer. The other
four are triaged:

- **Shared with FFS (declared in `data/stressfs.quirks` for PFS3 too):** `ACTION_NIL` returns
  209; an exclusive lock on the root is granted.
- **PFS3-specific:** `ACTION_SAME_LOCK` returns 1 for the same lock and 0 for the same
  volume (`dd_SameLock` in the pfs3aio source, deliberately, with a comment). FFS returns
  DOSTRUE. Whether dos.library's `SameLock()` still answers correctly on PFS3 is untested.
- **Stale res2:** `ACTION_RENAME_OBJECT` succeeds but leaves dp_Res2 at 205 from the previous
  test. Same class as `ffs-is-filesystem-res2-garbage`.

Matching is by `name=Professional-File-System-III`, not `dostype=`: the volume's DosList
DiskType is the rootblock's `PFS\1` (observed), the partition DosType is `PFS\3`, and
`ACTION_INFO` reports `DOS\3` on purpose (the "disktype=0x444f5303" in the run identity
line). So the volume is a real PFS3 volume; the `DOS\3` is a compatibility answer.

### Harness bug found on the way: no commit before exit

On 26.0, a second conform run on the same volume failed intermittently
(`rename`/`create-dir` returned 203, object exists). Teardown's deletes succeeded in the
process, but the emulator exits as soon as the program returns, and 26.0 commits within about
a second rather than at once, so the last deletes never reached the disk. Fixed in the
harness: `stressfs_flush_volume()` (ACTION_FLUSH, then a 1.5 s wait) runs at the end of both
the conform and random teardown. 19.2 never showed it. Any tier whose handler caches writes
needs this, FFS included in principle.
