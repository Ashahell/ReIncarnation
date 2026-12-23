#!/bin/bash
# AROS cross-build. Proves the path works (stub library) and builds the
# M1.1 AHI measurement probe (Task 5, gate G5).
set -e
# ROOT is ABSOLUTE and the script pins itself to the repo root, so every
# path below is resolved the same way whatever the current directory is.
# The sibling Vulkan4AROS tree is named through $VK (VK_ROOT overrides it):
# it used to be named "../Vulkan4Aros" against the CURRENT DIRECTORY, so the
# build only worked when it was run from the repo root, and a git worktree
# -- which has no sibling at all -- failed with a message about a missing
# toolchain when the toolchain was there all along.
#
# The optional argument is a TARGET NAME (sections | riapp), never a path,
# so pinning the CWD cannot break anything a caller passes.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || { echo "FAIL: cannot cd $ROOT"; exit 1; }
VK="${VK_ROOT:-$ROOT/../Vulkan4Aros}"
if [ ! -f "$VK/scripts/aros_build_env.sh" ]; then
  echo "FAIL: Vulkan4AROS tree (toolchain source) not found at $VK" >&2
  echo "      set VK_ROOT to the Vulkan4AROS checkout" >&2
  exit 1
fi
# ABIv1 is the only target (owner decision 2026-12-22): pin it rather than
# inherit whatever AROS_ABI the caller's shell happens to carry.
AROS_ABI=v1
. "$VK/scripts/aros_build_env.sh"
# Task 1 ledger fact: toolchain binaries live DIRECTLY in $AROS_TOOLCHAIN
# (no bin/ subdir); callers export PATH themselves.
export PATH="$AROS_TOOLCHAIN:$PATH"
# ABIv1 RULE (2026-09-21, probe_ahi guest page-fault): the v1 guest runs a
# build-pc lineage system (library base in rdx). The v11 sdk trees emit the
# stale r12 convention (verified: 15 mov %rax,%r12 in hello_ri) and fault
# on first LVO call. ALWAYS build guest binaries against the v1 tree below;
# verify with scripts/ri_abi_check.sh <sdk> <binary> (exact: no v11 libcall
# header in the SDK, ELF REL/AROS/ABI 1). It replaced the `mov %rax,%r12`
# count on 2026-12-22: the canonical v1 SDK's own libraries use r12 as an
# ordinary register, so the count no longer separates v1 from v11.
# THE SDK (2026-12-22): the canonical v1 SDK, src/abi/v1/sdk/Developer, which
# aros_build_env.sh exports for AROS_ABI=v1 and which Kitty's build also
# requires. It is the full AROS tree build (core + workbench, AHI included).
# The earlier choice, src/abi/v1/core-pc-x86_64/.../Developer, is a CORE-only
# build with no devices/ahi.h, so probe_ahi (and everything after it) failed
# to compile on any box provisioned that way. A missing SDK is a hard FAIL,
# not a fallback: the old fallback to the env SDK dated from when the env
# defaulted to v11 and silently produced r12-convention binaries.
V1SDK="$VK/src/abi/v1/sdk/Developer/include"
if [ ! -f "$V1SDK/devices/ahi.h" ]; then
    echo "FAIL: v1 SDK not provisioned (no $V1SDK/devices/ahi.h)" >&2
    echo "      provision it: $VK/scripts/aros_abi_provision.sh v1 sdk" >&2
    exit 1
fi
# Absolute and resolved: derived paths (shim symlinks, -L dirs) must survive
# CWD changes, and sdk/Developer is a link into the AROS build tree.
SDK="$(cd "$V1SDK" && pwd -P)"
# ONE root for every build artefact. RI_TMP is exported, so
# ri_audit.sh, ri_build_aros.sh and build/portable.mk all resolve it the
# same way, and two lanes on one machine can point it at their own
# folder and share NOTHING: the objects, the run scaffolds, the probe
# artifacts and the portable build all follow it. (2026-10-20: the n36a
# lane's first audit failed LINKING objects this lane was rebuilding.)
RI_TMP="${RI_TMP:-/tmp/ri}"
export RI_TMP
OUT="$RI_TMP/aros"
mkdir -p "$OUT"
x86_64-aros-gcc -c -mcmodel=large -mno-red-zone -ffixed-r12 -Wall "$ROOT/audio_io/aros_stub.c" -o "$OUT/aros_stub.o"
x86_64-aros-ld -r "$OUT/aros_stub.o" -o "$OUT/reincarnation_stub.library"
x86_64-aros-readelf -s "$OUT/reincarnation_stub.library" | awk '$7=="UND" && $1!="0:" { found=1 } END { exit !found }' && { echo "FAIL: unresolved symbols"; exit 1; } || true
echo "AROS STUB BUILD OK"
# M1.1 probe (AROS-only executable; never in the host build).
CFLAGS_AROS="-std=gnu99 -O2 -Wall -Wextra -Wno-pointer-sign -mcmodel=large -mno-red-zone -mno-ms-bitfields -fno-strict-aliasing -ffixed-r12 -fno-builtin -I$SDK -I$SDK/aros/posixc -I$SDK/aros/stdc"
x86_64-aros-gcc $CFLAGS_AROS -c "$ROOT/audio_io/probe_ahi.c" -o "$OUT/probe_ahi.o"
# Rate probe (2026-10-03): asks the card what rate it actually runs at, rather
# than assuming 48000 is native. riqemu1 plays 8.1 % slow because QEMU's AC97 is
# fixed at 44100 and resamples 48000 down; the fix (run AHI at 44100) is only
# safe if 44100 is really available, so the Dell's native rate has to be asked
# rather than inferred. Same link shape and same gates as probe_ahi.
x86_64-aros-gcc $CFLAGS_AROS -c "$ROOT/audio_io/probe_rate.c" -o "$OUT/probe_rate.o"
# Hardware-rate probe (2026-10-07, AHI honest-rate H1): mixer rate M (from
# AHIC_MixFreq_Query) vs TRUE hardware rate H, measured by looping one sound
# and timestamping SoundFunc callbacks with ReadEClock. Same link shape and
# same gates as the other probes.
x86_64-aros-gcc $CFLAGS_AROS -c "$ROOT/audio_io/probe_rate_hw.c" -o "$OUT/probe_rate_hw.o"
# Executable link mirrors build_cap_probes.sh: -nostartfiles + explicit
# startup.o (guarded) + stub libs; -no-pie is mandatory (gotcha: GCC 16
# defaults to PIE, AROS LoadSeg rejects R_X86_64_RELATIVE).
# Build-pc CRT rename shim (2026-09-21): the v1 SDK ships libstdc/libstdcio/
# libposixc where the cross-gcc LIB_SPEC expects libcrt/libstdlib/libcrtcrtprog.
# Symlink-shim the old names + link stdio/POSIX explicitly, else
# `cannot find -lstdlib -lcrt` at link time.
SHIM="$RI_TMP/libshim_v1"
mkdir -p "$SHIM"
for _n in libcrt libstdlib libcrtprog; do ln -sf "$SDK/../lib/libstdc.a" "$SHIM/$_n.a"; done
STARTUP=()
[ -f "$SDK/../lib/startup.o" ] && STARTUP=("$SDK/../lib/startup.o")
x86_64-aros-gcc $CFLAGS_AROS -nostartfiles -no-pie -Wa,-W -o "$OUT/probe_ahi" "$OUT/probe_ahi.o" "${STARTUP[@]}" -L "$SHIM" -L "$SDK/../lib" -lstdcio -lposixc -ldos -lexec
test -f "$OUT/probe_ahi" || { echo "FAIL: probe_ahi not linked"; exit 1; }
x86_64-aros-readelf -h "$OUT/probe_ahi" | grep -q "Advanced Micro Devices X86-64" || { echo "FAIL: probe_ahi not X86-64 ELF"; exit 1; }
x86_64-aros-gcc $CFLAGS_AROS -nostartfiles -no-pie -Wa,-W -o "$OUT/probe_rate" "$OUT/probe_rate.o" "${STARTUP[@]}" -L "$SHIM" -L "$SDK/../lib" -lstdcio -lposixc -ldos -lexec
test -f "$OUT/probe_rate" || { echo "FAIL: probe_rate not linked"; exit 1; }
x86_64-aros-readelf -h "$OUT/probe_rate" | grep -q "Advanced Micro Devices X86-64" || { echo "FAIL: probe_rate not X86-64 ELF"; exit 1; }
x86_64-aros-gcc $CFLAGS_AROS -nostartfiles -no-pie -Wa,-W -o "$OUT/probe_rate_hw" "$OUT/probe_rate_hw.o" "${STARTUP[@]}" -L "$SHIM" -L "$SDK/../lib" -lstdcio -lposixc -ldos -lexec
test -f "$OUT/probe_rate_hw" || { echo "FAIL: probe_rate_hw not linked"; exit 1; }
x86_64-aros-readelf -h "$OUT/probe_rate_hw" | grep -q "Advanced Micro Devices X86-64" || { echo "FAIL: probe_rate_hw not X86-64 ELF"; exit 1; }
echo "AROS PROBE BUILD OK"
# Optional target (2026-09-25, §12.10 G4): `ri_build_aros.sh sections` also links
# RISECT, the RSection canvas proof (303 / 808) for the ABIv1 lane (riqemu1).
# Evidence: docs/evidence/gui/sect303-canvas-proof.md. Gates: 0 unresolved, 0 r12 moves.
if [ "${1:-}" = sections ]; then
  O3="$OUT/sections"; mkdir -p "$O3"
  CF3="$CFLAGS_AROS -Werror -fno-stack-protector -I$ROOT"
  OBJS3=""
  for f in app/sectproof.c app/core/canvas_events.c gui/draw/canvas.c gui/draw/font_legend.c gui/draw/art_shared.c gui/draw/art_303.c gui/draw/art_808.c gui/draw/art_909.c gui/draw/art_levi.c gui/draw/art_mix.c gui/draw/art_fx.c gui/draw/art_pat.c gui/draw/art_tr.c gui/draw/art_section.c gui/panels.c platform/aros/fs_aros.c platform/aros/log_aros.c platform/aros/image_dt.c platform/aros/midi_camd.c gui/widgets/rsection.mcc.c gui/ctlreg.c midi_io/midi.c midi_io/midi_bridge.c midi_io/midi_follow.c midi_io/midi_chan.c midi_io/midi_levi.c midi_io/midi_clockout.c midi_io/midi_out.c midi_io/midi_mmc.c midi_io/note_in.c midi_io/note_in_app.c gui/panelgeo.c gui/zoomfit.c gui/skinsect.c gui/visdev.c gui/tabpages.c gui/sect303.c gui/sect808.c gui/sect909.c gui/sectlevi.c gui/sectmix.c gui/sectfx.c gui/sectpat.c gui/secttr.c gui/sectui.c gui/keymap.c gui/panelui.c gui/livestate.c gui/midimap.c gui/knob_logic.c gui/skin.c gui/skin_aros.c project/sha256.c engine/dsp/kernels.c engine/dsp/levi.c engine/dsp/levi_arp.c engine/dsp/levi_matrix.c engine/dsp/levi_fx.c engine/fx/reverb.c engine/seq/pattern.c engine/fx/route.c engine/seq/transport.c; do
    x86_64-aros-gcc $CF3 -c "$ROOT/$f" -o "$O3/$(basename "$f" .c).o"
    OBJS3="$OBJS3 $O3/$(basename "$f" .c).o"
  done
  x86_64-aros-gcc -mcmodel=large -mno-red-zone -ffixed-r12 -nostartfiles -no-pie -o "$OUT/RISECT" $OBJS3 "${STARTUP[@]}" \
    -L "$SHIM" -L "$SDK/../lib" -lmui -lamiga -lstdcio -lposixc -lintuition -lgraphics -lutility -ldos -lexec -lautoinit
  test "$(x86_64-aros-readelf -s "$OUT/RISECT" | awk '$7=="UND" && $8!=""' | wc -l)" = 0 || { echo "FAIL: RISECT unresolved"; exit 1; }
  bash "$ROOT/scripts/ri_abi_check.sh" "$SDK" "$OUT/RISECT" || { echo "FAIL: RISECT is not ABIv1 (scripts/ri_abi_check.sh)"; exit 1; }
  echo "AROS RISECT BUILD OK ($(stat -c%s "$OUT/RISECT") bytes)"
  # MIDISEND: CAMD message-script sender for the G7 remote-MIDI proof
  x86_64-aros-gcc $CF3 -c "$ROOT/app/midisend.c" -o "$O3/midisend.o"
  x86_64-aros-gcc $CF3 -c "$ROOT/platform/aros/midi_camd.c" -o "$O3/midi_camd.o"
  x86_64-aros-gcc $CF3 -c "$ROOT/midi_io/midi_clockout.c" -o "$O3/midi_clockout.o"
  x86_64-aros-gcc $CF3 -c "$ROOT/midi_io/midi_out.c" -o "$O3/midi_out.o"
  # midi_interval: the LISTEN mode's arrival statistics (M5 clock-out proof).
  x86_64-aros-gcc $CF3 -c "$ROOT/midi_io/midi_interval.c" -o "$O3/midi_interval.o"
  x86_64-aros-gcc -mcmodel=large -mno-red-zone -ffixed-r12 -nostartfiles -no-pie -o "$OUT/MIDISEND" "$O3/midisend.o" "$O3/midi_camd.o" "$O3/midi_bridge.o" "$O3/midi_follow.o" "$O3/midi_clockout.o" "$O3/midi_out.o" "$O3/midi_interval.o" \
    "${STARTUP[@]}" -L "$SHIM" -L "$SDK/../lib" -lamiga -lstdcio -lposixc -ldos -lexec -lautoinit
  test "$(x86_64-aros-readelf -s "$OUT/MIDISEND" | awk '$7=="UND" && $8!=""' | wc -l)" = 0 || { echo "FAIL: MIDISEND unresolved"; exit 1; }
  bash "$ROOT/scripts/ri_abi_check.sh" "$SDK" "$OUT/MIDISEND" || { echo "FAIL: MIDISEND is not ABIv1 (scripts/ri_abi_check.sh)"; exit 1; }
  echo "AROS MIDISEND BUILD OK ($(stat -c%s "$OUT/MIDISEND") bytes)"
  # MIDIRX is GONE (2026-10-10). The clock-out proof receiver is now
  # `MIDISEND <cluster> LISTEN <secs> <logfile>`, on the M2 receiver task
  # that already stamps arrivals with EClock. MIDIRX hand-rolled its own
  # timer poll and so measured how often it LOOKED rather than how often
  # bytes CAME, and it crashed four times: two unresolved inline library
  # bases, a v11 binary on this ABIv1 lane, and an unresolved OpenLibrary
  # base. The proof rides on a proven path instead of a new tool.
fi
# G9.3/G9.4 (2026-09-26, §12.11 G9): `ri_build_aros.sh riapp` links RIAPP,
# the live-application shell (live session + control plane + low-level AHI
# backend structure). Gates: 0 unresolved, 0 r12 moves (v1).
if [ "${1:-}" = riapp ]; then
  O9="$OUT/riapp"; mkdir -p "$O9"; rm -f "$O9"/*.ci
  HASH="$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo "?")"
  # MIXED BUILD (owner 2026-10-04, made the in-repo default 2026-10-05).
  #
  # engine/ at -O2, app+GUI at -O0. This SUPERSEDES the blanket -O0 that stood
  # here since 2026-10-04, and the supersession matters for the record rather
  # than for taste: every number taken since was measured on a mixed build, so a
  # script that built -O0 throughout DISAGREED WITH THE WHOLE DATASET.
  #
  # The two halves are independent, and the reason is measured. -O2 engine
  # removes every xrun (xruns 5420 -> 0, render_max 20.4 ms -> 4.1 ms) because
  # the render stage is the audio deadline. app+GUI stay -O0 for the owner's
  # debug-build rule (2026-09-28), not for speed: the "-O2 tabs are slower"
  # reading was the load governor yielding to the GUI at -O0.
  # The old claim that "-O2 makes tabs 2.4x slower" was the LOAD GOVERNOR giving
  # the GUI a hand at -O0 -- at -O0 a buffer overruns, the guard trips and drops
  # the render task to pri -1, BELOW the GUI. Proven by `prio` across four runs,
  # not inferred.
  CF9_O2="${CFLAGS_AROS} -frecord-gcc-switches -Werror -fno-stack-protector -I$ROOT -DPCF_TABLE_VERIFIED=1 -DRIAPP_BUILD_HASH=\"$HASH\""
  CF9_O0="${CFLAGS_AROS/-O2/-O0} -frecord-gcc-switches -Werror -fno-stack-protector -I$ROOT -DPCF_TABLE_VERIFIED=1 -DRIAPP_BUILD_HASH=\"$HASH\""
  # Owner 2026-09-28: RIAPP ships debug builds only (-O0); audit-gated below.
  OBJS9=""
  ENGINE_OBJS9=""
  # Split by directory prefix, so a file added to either list later is compiled
  # at the level its half of the program needs and the split cannot rot.
  for f in app/riapp.c app/core/live_driver.c app/core/canvas_events.c app/core/riapp_core.c project/rbnm.c project/rbng.c project/playlist.c project/arexx.c project/arexx_dispatch.c gui/draw/canvas.c gui/draw/font_legend.c gui/draw/art_shared.c gui/draw/art_303.c gui/draw/art_808.c gui/draw/art_909.c gui/draw/art_levi.c gui/draw/art_mix.c gui/draw/art_fx.c gui/draw/art_pat.c gui/draw/art_tr.c gui/draw/art_section.c platform/aros/fs_aros.c platform/aros/log_aros.c platform/aros/image_dt.c platform/aros/fpu_aros.c platform/aros/pack_909.c audio_io/audio_ahi_live.c engine/engine.c engine/live.c engine/seq/clock.c engine/seq/sched.c engine/seq/riseq.c engine/seq/songsteps.c engine/seq/snapbuild.c engine/seq/pattern.c engine/seq/pattern_emit.c engine/seq/transport.c engine/seq/songtrack.c engine/seq/player.c engine/seq/autolane.c engine/seq/ctlplane.c engine/dsp/kernels.c engine/dsp/rb303.c engine/dsp/params.c engine/dsp/rb808.c engine/dsp/rb909.c engine/dsp/levi.c engine/dsp/levi_arp.c engine/dsp/levi_matrix.c engine/dsp/levi_fx.c engine/fx/fx.c engine/fx/route.c engine/fx/reverb.c engine/fx/pcf.c engine/mixer/mixer.c engine/framework/ridevice.c project/sha256.c gui/panelctl.c gui/ctlreg.c gui/panelgeo.c gui/zoomfit.c gui/skinsect.c gui/sect303.c gui/sect808.c gui/sect909.c gui/sectlevi.c gui/sectmix.c gui/sectfx.c gui/sectpat.c gui/secttr.c gui/sectui.c gui/keymap.c gui/panelui.c gui/livestate.c gui/knob_logic.c gui/knob_art.c gui/panels.c gui/visdev.c gui/tabpages.c gui/catalog.c gui/skin.c gui/skin_aros.c gui/widgets/rsection.mcc.c gui/midimap.c gui/miditrans.c midi_io/midi.c midi_io/midi_bridge.c midi_io/midi_follow.c midi_io/midi_chan.c midi_io/midi_levi.c midi_io/midi_clockout.c midi_io/midi_out.c midi_io/midi_devout.c midi_io/midi_mmc.c midi_io/note_in.c midi_io/note_in_app.c platform/aros/midi_camd.c; do
    case "$f" in
      engine/*) CF="$CF9_O2" ;;
      *)        CF="$CF9_O0" ;;
    esac
    # -fcallgraph-info=su writes the call graph beside the object for the stack gate
    # in ri_audit.sh; it does not change the code.
    x86_64-aros-gcc $CF -fcallgraph-info=su -c "$ROOT/$f" -o "$O9/$(basename "$f" .c).o"
    OBJS9="$OBJS9 $O9/$(basename "$f" .c).o"
    case "$f" in engine/*) ENGINE_OBJS9="$ENGINE_OBJS9 $O9/$(basename "$f" .c).o" ;; esac
  done
  # Object-level gate: every object records its own flags
  # (-frecord-gcc-switches), so the split is checked on what was compiled,
  # not on this script's text. engine/ objects must say -O2, the rest -O0.
  N_O2=0; N_O0=0
  for o in $OBJS9; do
    REC=$(x86_64-aros-readelf -p .GCC.command.line "$o" 2>/dev/null)
    if echo " $ENGINE_OBJS9 " | grep -q " $o "; then
      echo "$REC" | grep -q -- '-O2' || { echo "FAIL: $o (engine) not built at -O2"; exit 1; }
      N_O2=$((N_O2 + 1))
    else
      echo "$REC" | grep -q -- '-O0' || { echo "FAIL: $o (app/GUI) not built at -O0"; exit 1; }
      N_O0=$((N_O0 + 1))
    fi
  done
  echo "AROS RIAPP MIXED VERIFIED: $N_O2 engine objects at -O2, $N_O0 app/GUI objects at -O0"
  x86_64-aros-gcc -mcmodel=large -mno-red-zone -ffixed-r12 -nostartfiles -no-pie -o "$OUT/RIAPP" $OBJS9 "${STARTUP[@]}" \
    -L "$SHIM" -L "$SDK/../lib" -lamiga -lposixc -lstdcio -lmui -lintuition -lgraphics -lutility -ldos -lexec -lautoinit
  test "$(x86_64-aros-readelf -s "$OUT/RIAPP" | awk '$7=="UND" && $8!=""' | wc -l)" = 0 || { echo "FAIL: RIAPP unresolved"; exit 1; }
  bash "$ROOT/scripts/ri_abi_check.sh" "$SDK" "$OUT/RIAPP" || { echo "FAIL: RIAPP is not ABIv1 (scripts/ri_abi_check.sh)"; exit 1; }
  echo "AROS RIAPP BUILD OK ($(stat -c%s "$OUT/RIAPP") bytes)"
fi
