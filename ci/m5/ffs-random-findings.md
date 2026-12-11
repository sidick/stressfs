# FFS random-run divergences

Hand-written analysis of the FFS rows in the "Random campaigns" table of
[docs/verdict-matrix.md](../../docs/verdict-matrix.md). It describes the reports stored in
`ci/m5/reports/ffs-v40/` and `ci/m5/reports/ffs-v47/` on 2026-12-11 (seeds 1-3, 2000
operations requested, under Copperline). If those reports are replaced, check this page
against them.

| Tier | Seed | Diverged at step | Cause |
| --- | --- | --- | --- |
| ffs-v47 | 1 | 235 | position moved by truncate |
| ffs-v47 | 2 | 721 | position moved by truncate |
| ffs-v47 | 3 | 333 | position moved by truncate |
| ffs-v40 | 1 | 64 | content mismatch, unexplained |
| ffs-v40 | 2 | 721 | position moved by truncate |
| ffs-v40 | 3 | 333 | position moved by truncate |

Both PFS3-AIO handlers (19.2 and 26.0 beta) agree with the model for all 2000 operations on
the same three seeds.

## FFS moves the file position after a truncating SetFileSize()

After `SetFileSize()` makes a file smaller, FFS leaves the file position at the new end of
file, even when the position was already below the new size.

- Seed 2 shows it directly. At step 718 the position is 1667. Step 720 truncates the file
  from 12465 to 11440 bytes. At step 721 `Seek()` reports the old position as 11440, where
  the model expects 1667.
- Seed 1 (V47): the file is opened, so the position is 0, and truncated to 890 bytes. The
  next read of 271 bytes returns 0.
- Seed 3: the position is 207, the file is truncated to 3442 bytes, and the next read of
  133 bytes returns 0.

The `SetFileSize()` autodoc says: "The seek position should not be changed unless the file
is made smaller than the current seek position." The model follows that, and so does PFS3.
FFS V40 and V47 behave the same way as each other, at the same steps.

This cannot be declared as a quirk yet. The quirks file can only excuse conform results;
handler-specific expectations for the random model are planned for phase 2. Until then
every FFS random run stops at its first truncate of this kind.

## FFS V40, seed 1, step 64: content mismatch

Not explained. The steps before it, all on one file:

- step 57: write 150 bytes at position 0
- steps 58 and 59: `SetFileSize()` grows the file to 3620, then 3798 bytes
- step 60: write 7497 bytes at position 150
- step 61: write 178 bytes at position 7647
- step 64: read 85 bytes at position 1704. The count is right, but the first byte is 0xe2
  where the model expects 0x16.

FFS V47 passes the same step with the same operations. It could be an FFS V40 bug, or
something in this tier's emulated A3000 SCSI setup. Replaying the report is the next step.

## Earlier reports

Before the random-model fix (`pos_trusted` in `amiga/include/stressfs/random_model.h`), FFS
V47 diverged at steps 161, 100 and 82. That was a model bug: it asserted a byte count for
reads from a region that `SetFileSize()` had grown but nothing had written.
