# stressfs

stressfs is a test harness for Amiga file system handlers. It is one Amiga program that
you point at a mounted volume. It talks to the volume's handler, checks the answers, and
writes a report. It does not care what the on-disk format is, so the same binary tests
FFS, PFS3, SFS or a handler you are writing yourself.

Three ideas run through it:

- **Every result has a verdict and an oracle.** A line says `pass`, `fail`, `deviation`,
  `unsupported` or `inconclusive`, and whether the expectation came from the AmigaDOS
  documentation (`independent`) or from stressfs's own model (`model`).
- **Every run is reproducible.** Random runs take a seed, and a report can be replayed.
- **Known handler oddities are declared, not hidden.** They live in
  [data/stressfs.quirks](data/stressfs.quirks), each with a reason and a confidence
  level. [docs/quirks.md](docs/quirks.md) is the readable version.

## What it can do today

| Command | What it does |
| --- | --- |
| `CONFORM` | Runs about 35 checks, as packets and dos.library calls (locks, examine, open, read, write, seek, set size, delete, rename, create dir, info) and checks each result against the documented behaviour. |
| `RANDOM` | Runs a seeded stream of random file operations and compares every result with an in-memory model. |
| `REPLAY` | Re-runs the operations recorded in an earlier random report. |

Still planned, not built: long-running churn tests, crash and fault-injection tests, and a
host-side driver (`host/` is an empty stub). The design is in
[docs/proposal.md](docs/proposal.md) and the milestones in
[docs/implementation-plan.md](docs/implementation-plan.md).

## Results so far

[docs/verdict-matrix.md](docs/verdict-matrix.md) has the full tables. In short, under the
Copperline emulator:

| Handler | `CONFORM` | `RANDOM` (seeds 1-3) |
| --- | --- | --- |
| FFS V40 (Kickstart 3.1) | clean with its quirks applied | diverges on every seed (see below) |
| FFS V47 (Kickstart 3.2.2) | clean with its quirks applied | diverges on every seed (see below) |
| PFS3-AIO 19.2 (public release) | clean with its quirks applied | 2000 ops each, all pass |
| PFS3-AIO 26.0 beta | clean with its quirks applied | 2000 ops each, all pass |

The two PFS3 versions give identical verdicts. How the PFS3 test volume is built is
described in [ci/m5/pfs3-aio-status.md](ci/m5/pfs3-aio-status.md).

The FFS random runs stop early because FFS moves the file position to the end of the file
after a truncating `SetFileSize()`, which the autodoc says it should not, and stressfs
cannot yet declare that as a quirk for random runs. One FFS V40 divergence is unexplained.

stressfs has also been run against Phoenix, a new file system in development in a
separate repository, and its confirmed deviations are in the quirks file too.

## Quick start

### 1. Build

The Amiga binary is cross-compiled in a pinned Docker image:

```sh
ci/cross-build.sh          # writes build-m68k/stressfs
```

The library code also builds and runs its unit tests on the host, with no Amiga tooling:

```sh
cmake -S amiga -B build-host -DSTRESSFS_SANITIZERS=ON
cmake --build build-host
ctest --test-dir build-host --output-on-failure
```

### 2. Try it without a Kickstart ROM

[volamos](https://github.com/sidick/volamos) runs Amiga command-line programs directly on
the host. It only emulates part of AmigaDOS, so this proves the harness works rather than
testing a real file system:

```sh
mkdir -p /tmp/stressfs-work
volamos --cpu 68020 -V WORK:/tmp/stressfs-work \
  build-m68k/stressfs VOLUME WORK: TIER volamos SEED 1 CONFORM
```

### 3. Run it against a real handler

On a real Amiga or any emulator, copy `stressfs` and `stressfs.quirks` to the same
directory and run it from a Shell:

```
stressfs VOLUME Work: CONFORM
stressfs VOLUME Work: SEED 1 RANDOM OPS 2000
stressfs VOLUME Work: REPLAY REPLAYLOG stressfs-random-report.json
```

**Use a volume you can afford to lose.** stressfs creates, changes and deletes files in
its own directory on the volume, and a handler bug it provokes could damage anything else
there.

With the [Copperline](https://github.com/CopperlineHQ/Copperline) emulator a run needs no
manual steps:

```sh
copperline --config my.toml --noaudio --exit-on-return \
  --run build-m68k/stressfs --run-args "VOLUME Work: TIER ffs-v47 CONFORM"
```

`ci/copperline-m5.sh` does this for every handler in the matrix. It needs Kickstart ROMs
and, for PFS3, an extracted pfs3aio archive (`COPPERLINE_PFS3_DIR`), none of which this
repository can ship. Its header comment lists the settings.

## Options

| Option | Meaning |
| --- | --- |
| `VOLUME name:` | The volume to test. Default `SYS:`. See the gotcha below. |
| `CONFORM`, `RANDOM`, `REPLAY` | What to run. |
| `SEED n` | Seed for `RANDOM`. The same seed gives the same operations. |
| `OPS n` | Number of operations for `RANDOM`. |
| `VERIFYN n` | How often `RANDOM` compares the whole tree with its model, in steps. |
| `REPLAYLOG file` | The JSON report for `REPLAY` to re-run. |
| `TIER name` | A label for the report saying where the run happened, such as `volamos` or `ffs-v47`. |
| `QUIRKS file` | Use another quirks file. By default `stressfs.quirks` is looked for in the current directory, then `PROGDIR:`, then `data/`. |
| `FORCEQUIRK id` | Apply a quirk that is not confirmed or does not match the handler. |
| `NOQUIRKS` | Apply no quirks, to see the raw results. |

## Reading a report

Each run writes a text report and a JSON-lines report (`stressfs-conform-report.txt` and
`.json`, or `stressfs-random-report.*`) to the current directory, with a second copy in
the root of the tested volume. The text
report starts with the run identity, which names the handler and its version, and then
has one line per test:

```
pass   oracle=independent section=packet-documentation.md#ACTION_FREE_LOCK  res1=-1 res2=0    ACTION_FREE_LOCK (the duplicate)
fail   oracle=independent section=packet-documentation.md#ACTION_SAME_LOCK  res1=1  res2=0    ACTION_SAME_LOCK (dir lock vs. its duplicate)
```

`res1` and `res2` are the packet's two results. Two lines are expected in every conform
report and are not handler problems: `ENGINE SELF-TEST: deliberately wrong expectation`
always says `fail`, and the version-gating demo always says `unsupported`. They show that
the engine can report both.

## Gotchas

**`VOLUME` is the volume's label, not the device name.** stressfs looks the name up among
mounted volumes. If device `DH1:` holds a volume labelled `Work`, pass `VOLUME Work:`.
Passing the device name fails with "no handler port for...", or brings up a "Please insert
volume" requester. Check the label first, for example with `rdbtool` or `xdftool`.

**A handler may not have written everything when the program ends.** stressfs flushes the
volume and waits briefly at the end of a run, because an emulator that exits the moment
the program returns can otherwise lose the last changes. pfs3aio 26.0 beta showed this.

**PFS3 reports three different DosTypes.** The partition is `PFS\3`, the volume's own
type is `PFS\1`, and `ACTION_INFO` answers `DOS\3` on purpose. All three are normal.

## Repository layout

| Path | Contents |
| --- | --- |
| `amiga/` | The Amiga program (`src/`), the portable library it is built on (`lib/`, `include/`) and host unit tests (`tests/`). |
| `data/stressfs.quirks` | The quirks file. |
| `docs/` | The proposal and plan, plus two generated pages: `quirks.md` and `verdict-matrix.md`. |
| `ci/` | Build, check and emulator scripts. `ci/m5/` holds the per-handler volume builders and the stored reports. |
| `host/` | Empty until the host-side driver is started. |

## Contributing

- `docs/quirks.md` and `docs/verdict-matrix.md` are generated. Do not edit them. Change
  `data/stressfs.quirks` or the reports, then run `ci/quirks-doc.sh --write` or
  `ci/m5/gen-matrix.sh --write`. CI fails if `docs/quirks.md` is out of date.
- `ci/quirks-check.sh` checks that every quirk refers to a real test.
- CI builds and unit-tests on the host, cross-builds, and runs the binary under volamos on
  every commit. Runs against real Kickstart ROMs are local only.
