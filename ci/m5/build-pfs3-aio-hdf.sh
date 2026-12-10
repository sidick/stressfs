#!/usr/bin/env bash
# ci/m5/build-pfs3-aio-hdf.sh
#
# M5: builds a formatted PFS3-AIO test HDF. Recipe adopted from sqlite's
# research/phase0/fs-matrix.sh, which is known to mount PFS3 under Copperline:
#   - an RDB with room for the handler (rdb_cyls=12), the handler embedded via fsadd
#   - a NON-bootable partition, DosType 0x50465303
#   - run under the Kickstart 3.1 (40.68) A1200 ROM, not 3.2.2 (see pfs3-aio-status.md)
#   - formatted on the Amiga (amitools cannot write a PFS3 root block), by pfs-format.c, which
#     answers pfsformat's "Press enter" prompt from yes.txt
#
# Usage:
#   ci/m5/build-pfs3-aio-hdf.sh OUT.hdf PFS3AIO_DIR ROM [volume-name]
#     PFS3AIO_DIR  the extracted pfs3aio distribution (holds pfs3aio and pfsformat)
#     ROM          the Kickstart 3.1 A1200 ROM
# Env: TOOLCHAIN (default /opt/m68k-amigaos-gcc-16.2), SIZE (default 32Mi),
#      HANDLER (default $PFS3AIO_DIR/pfs3aio) and HANDLER_VERSION (default 26.0) to embed another
#      pfs3aio build; PFSFORMAT (default $PFS3AIO_DIR/pfsformat)
set -eu

OUT="${1:?usage: build-pfs3-aio-hdf.sh OUT.hdf PFS3AIO_DIR ROM [volume-name]}"
DIST="${2:?PFS3AIO_DIR}"
ROM="${3:?ROM}"
NAME="${4:-Work}"
SIZE="${SIZE:-32Mi}"
HANDLER="${HANDLER:-$DIST/pfs3aio}"
HANDLER_VERSION="${HANDLER_VERSION:-26.0}"
PFSFORMAT="${PFSFORMAT:-$DIST/pfsformat}"
TOOLCHAIN="${TOOLCHAIN:-/opt/m68k-amigaos-gcc-16.2}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

WORK="$(mktemp -d -t pfs3-hdf-XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
mkdir "$WORK/run"

"$TOOLCHAIN/bin/m68k-amigaos-gcc" -Os -noixemul -Wall -o "$WORK/run/pfs-format" "$HERE/pfs-format.c"
cp "$PFSFORMAT" "$WORK/run/pfsformat"
printf '\n\n\n' > "$WORK/run/yes.txt"

rm -f "$OUT"
rdbtool "$OUT" create "size=$SIZE" + init rdb_cyls=12 \
  + add size=100% name=PFS0 dostype=0x50465303 \
  + fsadd "$HANDLER" dostype=0x50465303 version="$HANDLER_VERSION" > /dev/null

cat > "$WORK/fs.toml" <<EOT
rom = "$ROM"
[machine]
model = "A1200"
[memory]
fast = "8M"
[ide]
master = "$(cd "$(dirname "$OUT")" && pwd)/$(basename "$OUT")"
EOT

# Exit status 4 would mean pfs-format never returned (e.g. an error requester).
rc=0
timeout 120 copperline --config "$WORK/fs.toml" --noaudio --run "$WORK/run/pfs-format" \
  --run-args "PFS0: $NAME" --exit-on-return > "$WORK/cl.log" 2>&1 || rc=$?
[ "$rc" -eq 0 ] || { echo "error: format run exited $rc" >&2; tail -5 "$WORK/cl.log" >&2; exit 1; }
echo "== built $OUT (PFS3-AIO, volume $NAME:) =="
