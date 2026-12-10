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
| `conform` | 34 pass, 7 fail | 34 pass, 7 fail |

The conform verdicts are line-for-line identical; only lock addresses differ. So the failures
are not regressions in the beta. One of the 7 is the engine self-test (expected). The other
six are not yet triaged as handler behaviour vs harness expectation, and FFS V40/V47 pass all
of them: `ACTION_NIL` (res2=209), exclusive lock on root not refused, `ACTION_SAME_LOCK` on a
dir lock and its duplicate returns 1, `ACTION_SET_FILE_SIZE` grow and truncate (res1 is the
new size, 20 and 5; the check may expect something else), and `ACTION_RENAME_OBJECT` returns
not-found (205), possibly knock-on from the earlier steps.

The `pfs3-aio-identity-unexpressible` quirks entry is still unmatchable (`handler-dostype`
key not evaluable); both runs identify the handler as `PFS` with the `$VER` string.
