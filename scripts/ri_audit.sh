#!/bin/bash
set -e
# ROOT is ABSOLUTE, and the sibling Vulkan4AROS tree is named through $VK.
# Both used to be resolved against the CURRENT DIRECTORY, so the audit only
# worked when it was run from the repo root -- and a git worktree, which has
# no ../Vulkan4Aros next to it at all, failed at the AROS build step for a
# reason that had nothing to do with the code. That happened once already.
# VK_ROOT names the sibling explicitly for a checkout that lives elsewhere.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VK="${VK_ROOT:-$ROOT/../Vulkan4Aros}"
if [ ! -f "$VK/scripts/aros_build_env.sh" ]; then
  echo "FAIL: Vulkan4AROS tree (toolchain source) not found at $VK" >&2
  echo "      set VK_ROOT to the Vulkan4AROS checkout" >&2
  exit 1
fi
# Phase 0d greps this file for gate names, so it needs its own real path —
# `$0` is wrong under `bash < ri_audit.sh` or a symlinked entry point.
SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
# The render tool resolves some defaults (--909pack inventory) CWD-relative;
# pin the whole audit to the repo root so invocation CWD cannot silently
# kill a gate (observed: S909 died with `|| exit 1` from another CWD).
cd "$ROOT" || { echo "FAIL: cannot cd $ROOT"; exit 1; }
echo "== Phase 0a: render-path hygiene =="
if grep -rn "malloc\|calloc\|realloc\|free(\|Forbid\|Disable(" "$ROOT/engine/" 2>/dev/null; then echo "FAIL: banned construct in engine/"; exit 1; fi
echo "== Phase 0b: no platform transcendentals/FMA in engine/ =="
if grep -rn "tanhf\|sinf\|cosf\|expf\|powf\|fmodf\|mul_add\|ffast-math" "$ROOT/engine/" 2>/dev/null | grep -v "ri_tanh\|ri_exp\|ri_sin\|ri_pow2"; then echo "FAIL"; exit 1; fi
echo "== Phase 0c: evidence dirs =="
for d in 303 808 909 pcf sequencer gui formats; do test -d "$ROOT/docs/evidence/$d" || { echo "FAIL: missing $d"; exit 1; }; done
echo "== Phase 0d: no test ships ungated =="
# An ungated test is not coverage. It passes in the author's terminal, then the
# code under it changes, and nothing says so — which is not hypothetical: 26
# tests sat ungated for 9 days, and two of them had already gone stale against
# their own headers (t51 hardcoded an owner bound that Levi's arrival moved,
# t107 asserts an encoder slot is dead after RIBBON took it).
# Exemptions belong in the list below with a reason, so "not gated" is always a
# recorded decision rather than an absence nobody notices.
# t107 was KNOWN-RED (RIBBON took encoder slot 5); W1 (2026-10-08) updated
# it to the P9b/P9c design and gated it below, so it no longer belongs here.
#
# levi_bench is a BENCHMARK, not a test, and is deliberately ungated (owner
# 2026-10-04). It prints a cost table; it asserts no bound, because a
# nanosecond figure depends on the host CPU, its governor, and what else is
# running. Gating it would either freeze today's machine into the suite or
# invite someone to weaken the threshold until it went green -- both worse than
# leaving it as the measurement tool it is. It DOES assert one thing that is
# machine-independent: that the bench patch produces signal, since a bench that
# measures an early-out reports zero work and looks like a result.
#
# Run it deliberately, not as part of the gate:
#   ./scripts/ri_build_host.sh all
#   gcc -std=gnu99 -O2 -I. -o /tmp/levi_bench tests/unit/levi_bench.c \
#       "$RI_TMP"/build/*.o -lm -lpng && /tmp/levi_bench
#   (RI_TMP defaults to /tmp/ri; a lane that shares the machine with
#   another one must set it to its own folder, or the two lanes build into
#   one directory and link each other's objects.)
#
# bench_build is the display-list build, same shape: it prints, per section, how
# many commands the whole section emits against how many a 64x16 damage box
# keeps, and where the time goes with and without the clip. It exists because
# the build is the largest remaining term in a box repaint (233 us = 112 build +
# 33 replay + 69 blit + 18 unattributed, 2026-10-05) and this is the only place
# that split is visible per section.
#   ./scripts/ri_build_host.sh gui && ./scripts/ri_build_host.sh draw
#   ./scripts/ri_build_host.sh test bench_build
#
# bench_trbar is narrower and, for this lane, more relevant: `bsec` reads
# RI_SEC_TRANSPORT in 16 of 16 windows on target, so it measures that one section
# against the box the app really asks for -- ri_geo_bbox(RI_STR_BAR) at
# RI_GEO_ZOOM_COMPACT -- rather than the synthetic centre box bench_build uses.
#   ./scripts/ri_build_host.sh test bench_trbar
#
# drum_bench is the drum-section timing harness (drum-tail A0): held voices
# k=0..all, per-voice solos, flam on/off, median-of-7 with the vc_voice_active
# counter as the positive control on every row. Same shape as levi_bench:
# it prints, it asserts no bound, and its only assert is the non-silence
# signal check (an unbound 909 renders exact silence through an early return,
# so a bench without layers would measure nothing and look confident).
#   gcc -std=gnu99 -O2 -I. -o /tmp/drum_bench tests/unit/drum_bench.c \
#       "$RI_TMP"/build/*.o -lm -lpng && /tmp/drum_bench
UNGATED_ALLOW=" levi_bench bench_build bench_trbar drum_bench "
for f in "$ROOT"/tests/unit/*.c; do
  t="$(basename "$f" .c)"
  grep -qE "(test[[:space:]]+|\b)$t\b" "$SELF" && continue
  case "$UNGATED_ALLOW" in *" $t "*) continue ;; esac
  echo "FAIL: $t is not gated by this audit — add a gate, or an exemption with a reason"
  exit 1
done
echo "-- every test reachable from a gate; exemptions: levi_bench (benchmark, asserts no machine-dependent bound), bench_build (benchmark, prints the build/clip split; the same property is pinned by t169, which IS gated), bench_trbar (benchmark, prints the transport clipped build against the REAL RI_STR_BAR damage box) --"
echo "== Phase 1: first-light goldens (Task 4, gate G4) =="
bash "$ROOT/scripts/ri_build_host.sh" all >/dev/null || { echo "FAIL: host build"; exit 1; }
G="$ROOT/tests/golden/303"
for f in math-dc math-sine first-light dc-24 dc-441 first-light-441 dc-aiff first-light-aiff; do
  test -f "$G/$f.wav" || { echo "FAIL: missing golden $f.wav (missing-is-broken)"; exit 1; }
  test -f "$G/$f.wav.sha256" || { echo "FAIL: missing sidecar $f.wav.sha256"; exit 1; }
done
test -f "$G/first-light.events" || { echo "FAIL: missing event golden"; exit 1; }
test -f "$G/first-light.rbng" || { echo "FAIL: missing song scaffold"; exit 1; }
(cd "$ROOT" && sha256sum -c tests/golden/303/math-dc.wav.sha256 tests/golden/303/math-sine.wav.sha256 tests/golden/303/first-light.wav.sha256 tests/golden/303/dc-24.wav.sha256 tests/golden/303/dc-441.wav.sha256 tests/golden/303/first-light-441.wav.sha256 tests/golden/303/dc-aiff.wav.sha256 tests/golden/303/first-light-aiff.wav.sha256) || { echo "FAIL: golden sha256 mismatch"; exit 1; }
echo "-- math unit goldens re-verified --"
bash "$ROOT/scripts/ri_build_host.sh" test t1_303math >/dev/null || { echo "FAIL: t1_303math"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t1_303walk >/dev/null || { echo "FAIL: t1_303walk"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t22_303indep >/dev/null || { echo "FAIL: t22_303indep"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t22_303slide >/dev/null || { echo "FAIL: t22_303slide"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t22_303accent >/dev/null || { echo "FAIL: t22_303accent"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t22_303click >/dev/null || { echo "FAIL: t22_303click"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t22_303filter >/dev/null || { echo "FAIL: t22_303filter"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t36_303_ctls >/dev/null || { echo "FAIL: t36_303_ctls (0x0305 is wave, not level; 303B shares the implementation)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t38_gate_fraction >/dev/null || { echo "FAIL: t38_gate_fraction (gate ends at step_start + 1/2 step; ties hold)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t39_meg_veg >/dev/null || { echo "FAIL: t39_meg_veg (MEG follows Decay, VEG fixed, accent forces minimum MEG)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t40_logslide >/dev/null || { echo "FAIL: t40_logslide (slide slews log2(f): octave rate constant)"; exit 1; }
echo "-- re-render-compare --"
bash "$ROOT/scripts/ri_build_host.sh" all >/dev/null || { echo "FAIL: host build"; exit 1; }
# ONE root for every build artefact. RI_TMP is exported, so
# ri_audit.sh, ri_build_aros.sh and build/portable.mk all resolve it the
# same way, and two lanes on one machine can point it at their own
# folder and share NOTHING: the objects, the run scaffolds, the probe
# artifacts and the portable build all follow it. (2026-10-20: the n36a
# lane's first audit failed LINKING objects this lane was rebuilding.)
RI_TMP="${RI_TMP:-/tmp/ri}"
export RI_TMP
OUT="$RI_TMP/build"
CFLAGS="-std=c99 -O2 -Wall -Wextra -Werror -pedantic -ffp-contract=off -fno-unsafe-math-optimizations -ftrapv -I$ROOT -DRI_TMP_ROOT=\"$RI_TMP\""
gcc $CFLAGS -o "$OUT/render" "$ROOT/tools/render.c" "$OUT"/*.o -lpng || { echo "FAIL: render build"; exit 1; }
A="$RI_TMP/run/audit"
mkdir -p "$A"
"$OUT/render" --math dc --out "$A/math-dc.wav" || exit 1
"$OUT/render" --math sine --out "$A/math-sine.wav" || exit 1
"$OUT/render" --song "$G/first-light.rbng" --out "$A/first-light.wav" --dump-events "$A/first-light.events" || exit 1
for f in math-dc math-sine first-light; do cmp -s "$G/$f.wav" "$A/$f.wav" || { echo "FAIL: re-render $f differs"; exit 1; }; done
"$OUT/render" --math dc --depth 24 --out "$A/dc-24.wav" || exit 1
cmp -s "$G/dc-24.wav" "$A/dc-24.wav" || { echo "FAIL: re-render dc-24 differs"; exit 1; }
"$OUT/render" --math dc --rate 44100 --out "$A/dc-441.wav" || exit 1
cmp -s "$G/dc-441.wav" "$A/dc-441.wav" || { echo "FAIL: re-render dc-441 differs"; exit 1; }
"$OUT/render" --song "$G/first-light.rbng" --rate 44100 --out "$A/first-light-441.wav" || exit 1
cmp -s "$G/first-light-441.wav" "$A/first-light-441.wav" || { echo "FAIL: re-render first-light-441 differs"; exit 1; }
"$OUT/render" --math dc --format aiff --out "$A/dc-aiff.wav" || exit 1
cmp -s "$G/dc-aiff.wav" "$A/dc-aiff.wav" || { echo "FAIL: re-render dc-aiff differs"; exit 1; }
"$OUT/render" --song "$G/first-light.rbng" --format aiff --out "$A/first-light-aiff.wav" || exit 1
cmp -s "$G/first-light-aiff.wav" "$A/first-light-aiff.wav" || { echo "FAIL: re-render first-light-aiff differs"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t32_aiff >/dev/null || { echo "FAIL: t32_aiff (TC-2.13/WBS-2.13)"; exit 1; }
# P3's last option: 32-bit IEEE float, through the CLI. The audit already
# rendered the tool at --depth 24 and --rate 44100 and never at 32, so the
# float path was ungated: four mutations of the CLI were unkillable because
# no gate ever passed --depth. Checked here on the FILE, because the thing
# that matters is the bytes and not the exit code -- a render that "succeeds"
# with a format-1 tag is the failure this exists to catch.
"$OUT/render" --math dc --depth 32 --out "$A/dc-f32.wav" || { echo "FAIL: --depth 32 render"; exit 1; }
python3 - "$A/dc-f32.wav" "$A/math-dc.wav" 96000 <<'PYF32' || exit 1
import struct, sys
p, p16, want_frames = sys.argv[1], sys.argv[2], int(sys.argv[3])
raw = open(p, 'rb').read()
tag, ch, rate, brate, align, bits = struct.unpack('<HHIIHH', raw[20:36])
data = struct.unpack('<I', raw[40:44])[0]
bad = []
if raw[:4] != b'RIFF' or raw[8:12] != b'WAVE': bad.append('not a RIFF/WAVE')
if tag != 3:   bad.append('format code is %d, must be 3 (IEEE float)' % tag)
if bits != 32: bad.append('bits is %d, must be 32' % bits)
if align != 4: bad.append('block align is %d, must be 4' % align)
if brate != rate * 4: bad.append('byte rate %d, must be rate*4' % brate)
if data != want_frames * 4: bad.append('data size %d, must be %d' % (data, want_frames*4))
if struct.unpack('<I', raw[4:8])[0] != len(raw) - 8: bad.append('riff size')
# THE SAMPLES, COMPARED RATHER THAN ASSUMED. An absolute band was my first
# check and it failed immediately, because --math dc renders at 0.5 and not
# at full scale -- so the band was a statement about the generator, not about
# the writer. The law worth asserting is that the float export carries THE
# SAME SIGNAL as the 16-bit one, so the two are read and compared.
import array
a = array.array('f'); a.frombytes(raw[44:44+data])
fpeak = max(abs(x) for x in a)
r16 = open(p16, 'rb').read()
b = array.array('h'); b.frombytes(r16[44:44+len(r16)-44])
ipeak = max(abs(x) for x in b) / 32768.0
if not (ipeak * 0.99 < fpeak < ipeak * 1.01):
    bad.append('float peak %r does not match the 16-bit peak %r' % (fpeak, ipeak))
if fpeak <= 0.0 or fpeak > 1.0001:
    bad.append('float peak %r is outside full scale' % fpeak)
if bad:
    print('FAIL: --depth 32: ' + '; '.join(bad)); sys.exit(1)
print('   --depth 32 ok: format 3, 32 bits, align 4, peak %.6f (16-bit %.6f)'
      % (fpeak, ipeak))
PYF32
# AND THE UNSUPPORTED DEPTHS ARE STILL TURNED AWAY. A gate that only ever
# accepts would pass a tool that ignored --depth entirely.
if "$OUT/render" --math dc --depth 8 --out "$A/dc-8.wav" >/dev/null 2>&1; then
    echo "FAIL: --depth 8 was accepted"; exit 1
fi
if "$OUT/render" --math dc --depth 20 --out "$A/dc-20.wav" >/dev/null 2>&1; then
    echo "FAIL: --depth 20 was accepted (a quiet round to 24 is a lie)"; exit 1
fi
# AIFF has no float here, and SAYS SO rather than saying "bad depth". The
# message is checked, not just the exit code, because --depth 32 is now
# legal everywhere else: a bare "bad depth 32" reads as a contradiction and
# sends the user looking for a bug that is not there.
# `|| :` IS LOAD-BEARING. This render is EXPECTED to exit 2, and under
# `set -e` a command substitution in an assignment inherits the command's
# status -- so `msg=$(failing_cmd)` kills the whole audit at that line,
# before anything checks anything. The audit ended with AUDIT=2 and no
# message at all, which is the shape of this mistake.
aiffmsg=$("$OUT/render" --math dc --format aiff --depth 32 --out "$A/dc-aiff32.wav" 2>&1 || :)
[ -s "$A/dc-aiff32.wav" ] && { echo "FAIL: AIFF wrote a file for --depth 32"; exit 1; }
case "$aiffmsg" in
    *"bad depth"*) echo "FAIL: AIFF --depth 32 says only 'bad depth': $aiffmsg"; exit 1 ;;
    *float*|*WAV*) : ;;
    *) echo "FAIL: AIFF --depth 32 does not explain itself: $aiffmsg"; exit 1 ;;
esac
# THE STEM SET AT EVERY DEPTH, IN ONE LOOP.
#
# This was three separate one-sided gates and each of the three left a
# mutation alive, in the same way each time: a gate that only ever asks for
# 32 cannot see a mapping that breaks 16, and one that only asks for the
# default cannot see a mapping that breaks 24. ND ("any non-24 depth falls
# through to F32") and NF ("always float") both survived a float-only gate;
# NG ("--depth 24 quietly becomes 16") survived a default-only one.
#
# THREE MUTATIONS, ONE SHAPE: A GATE THAT ONLY EVER EXERCISES ONE ARM OF A
# SELECT CANNOT PROVE ANY OTHER ARM. So all three depths go through the same
# check, and the expectation is a parameter rather than a constant -- which is
# also what killed the mono-constant block-align bug below.
for spec in "pcm16:16:1:16" "pcm24:24:1:24" "f32:32:3:32"; do
    sd=${spec%%:*}; rest=${spec#*:}; sdep=${rest%%:*}; rest=${rest#*:}
    stag=${rest%%:*}; sbits=${rest##*:}
    rm -rf "$A/stems-$sd"
    "$OUT/render" --song "$ROOT/tests/golden/songs/sched-check.rbng" \
        --stems "$A/stems-$sd" --depth "$sdep" >/dev/null \
        || { echo "FAIL: --stems --depth $sdep"; exit 1; }
    sn=$(find "$A/stems-$sd" -name '*.wav' | wc -l)
    [ "$sn" -ge 1 ] || { echo "FAIL: --stems --depth $sdep wrote no files"; exit 1; }
    for sf in "$A"/stems-$sd/*.wav; do
        python3 - "$sf" "$stag" "$sbits" "$sd" <<'PYST' || exit 1
import struct, sys
raw = open(sys.argv[1], 'rb').read()
want_tag, want_bits, sd = int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
tag  = struct.unpack('<H', raw[20:22])[0]
ch   = struct.unpack('<H', raw[22:24])[0]
rate = struct.unpack('<I', raw[24:28])[0]
brate = struct.unpack('<I', raw[28:32])[0]
bits = struct.unpack('<H', raw[34:36])[0]
align = raw[32]
data = struct.unpack('<I', raw[40:44])[0]
bad = []
if tag != want_tag:
    bad.append('format code %d, must be %d' % (tag, want_tag))
if bits != want_bits:
    bad.append('bits %d, must be %d' % (bits, want_bits))
# ALIGN IS PER FRAME, NOT PER SAMPLE. The first version of this gate asserted
# 4 and failed on 8, because the stems are STEREO and 8 is 4 bytes x 2
# channels -- which is correct. Asserting the mono constant on a stereo file
# is how a right answer gets reported as a defect, so the law is the relation.
if align != (bits // 8) * ch:
    bad.append('align %d, must be %d for %d ch' % (align, (bits // 8) * ch, ch))
if brate != rate * align:
    bad.append('byte rate %d, must be %d' % (brate, rate * align))
if data != len(raw) - 44:
    bad.append('data %d does not account for the file' % data)
if struct.unpack('<I', raw[4:8])[0] != len(raw) - 8:
    bad.append('riff size')
if bad:
    print('FAIL: the %s stem %s: %s' % (sd, sys.argv[1], '; '.join(bad)))
    sys.exit(1)
PYST
    done
    echo "   --stems --depth $sdep ok: $sn file(s), format $stag, $sbits-bit"
    rm -rf "$A/stems-$sd"
done
# AND OMITTING --depth IS --depth 16. The loop above passes 16 explicitly
# because 0 is refused by the tool, so on its own it proves nothing about
# what the DEFAULT is -- it would pass just as happily against a default of
# 24. This is the check that says so, by comparing the two renders byte for
# byte rather than by reading a header.
rm -rf "$A/stems-default" "$A/stems-at16"
"$OUT/render" --song "$ROOT/tests/golden/songs/sched-check.rbng" \
    --stems "$A/stems-default" >/dev/null || { echo "FAIL: default --stems"; exit 1; }
"$OUT/render" --song "$ROOT/tests/golden/songs/sched-check.rbng" \
    --stems "$A/stems-at16" --depth 16 >/dev/null || { echo "FAIL: --stems --depth 16"; exit 1; }
for sf in "$A"/stems-default/*.wav; do
    cmp -s "$sf" "$A/stems-at16/$(basename "$sf")" \
        || { echo "FAIL: the default stem $(basename "$sf") is not --depth 16"; exit 1; }
done
echo "   default --stems ok: identical to --depth 16"
rm -rf "$A/stems-default" "$A/stems-at16"
# THE RENDER LOG REPORTS THE COUNT, ON EVERY RUN (owner ruling 2026-10-12).
# Grepped, not eyeballed: the two mutants that deleted this line and that
# made it conditional on a non-zero count both SURVIVED every unit test,
# because the count is zero on any render a test can drive and a zero prints
# the same either way. A report that exists and is never checked is not a
# report.
out=$("$OUT/render" --math sine --out "$A/nf-report.wav" --depth 32 2>&1)
case "$out" in
    *"non-finite samples written as silence: "*) : ;;
    *) echo "FAIL: the render does not report the non-finite count"; echo "$out" | tail -n 3; exit 1 ;;
esac
# ... AND IT REPORTS ZERO, not only when there is something to report. A
# report that appears only on failure is a report nobody learns to read.
case "$out" in
    *"written as silence: 0"*) : ;;
    *) echo "FAIL: the non-finite report is silent on a clean render: $out"; exit 1 ;;
esac
bash "$ROOT/scripts/ri_build_host.sh" test t197_stem_wav >/dev/null || { echo "FAIL: t197_stem_wav (the clamp law and the guard, in the samples)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t217_wavfloat >/dev/null || { echo "FAIL: t217_wavfloat (P3 32-bit IEEE float, format code 3)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t28_wavdepth >/dev/null || { echo "FAIL: t28_wavdepth (TC-2.13.4)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t31_rate441 >/dev/null || { echo "FAIL: t31_rate441 (TC-2.13.4)"; exit 1; }
# The CAMD teardown order, pinned (2026-10-12, the Dell Software Failure).
#
# THIS CANNOT BE HOST-TESTED -- it needs camd.library, two tasks and a real
# link -- and that is precisely why it regressed for years: a bug that only
# appears on the one machine nobody is watching, with no local way to see it.
# So the invariant is pinned as source structure instead, because the failure
# was never "the code is wrong in a subtle way" but "the right call is simply
# missing from this function", which a reader can check and a test cannot.
python3 - <<'PYCAMD' || exit 1
import re, sys
src = open("platform/aros/midi_camd.c").read()

# STRIP COMMENTS FIRST, AND THAT IS NOT COSMETIC.
#
# My first version of this gate searched the raw text, and the fix's own
# explanatory comment -- inside `ri_pal_midi_close`, saying "the header has
# said since M5e2 that `ri_pal_midi_send_stop()` joins the task" -- contains
# the very call the gate was looking for. So DELETING the call left the gate
# passing, on the strength of my own prose. It reported "close joins the
# sender before freeing the link" with the join removed.
#
# A structural check that can be satisfied by a comment is not a structural
# check. Every search below runs on code with comments blanked out, so the
# only thing it can find is code.
def strip_comments(text):
    out = []
    i = 0
    while i < len(text):
        if text.startswith("/*", i):
            j = text.find("*/", i + 2)
            j = len(text) if j < 0 else j + 2
            out.append(" " * (j - i))   # keep offsets, lose the words
            i = j
        elif text.startswith("//", i):
            j = text.find("\n", i)
            j = len(text) if j < 0 else j
            out.append(" " * (j - i))
            i = j
        else:
            out.append(text[i])
            i += 1
    return "".join(out)

src = strip_comments(src)

def body(name):
    m = re.search(r'\n[A-Za-z_][\w \*]*?\b%s\s*\([^)]*\)\s*\{' % re.escape(name), src)
    if not m:
        print("FAIL: cannot find %s in platform/aros/midi_camd.c" % name); sys.exit(1)
    i = src.index('{', m.start()); depth = 0
    for k in range(i, len(src)):
        if src[k] == '{': depth += 1
        elif src[k] == '}':
            depth -= 1
            if depth == 0: return src[i:k]
    print("FAIL: unterminated body for %s" % name); sys.exit(1)

close = body("ri_pal_midi_close")
stop  = body("ri_pal_midi_send_stop")
bad = []

# 1. CLOSE MUST JOIN THE SENDER BEFORE IT FREES THE LINK. This is the crash:
#    the app deleted the camd link while the "RIAPP midi-out" task was still
#    running its 1 ms loop, and the report was `exec_777_sendio` in that task.
cs, sd = close.find("ri_pal_midi_send_stop"), close.find("DeleteMidi(s_tx)")
if cs < 0:
    bad.append("ri_pal_midi_close does not call ri_pal_midi_send_stop at all "
               "-- it frees the camd link with the sender task still running "
               "(the Dell Software Failure, 2026-10-12)")
elif sd < 0:
    bad.append("ri_pal_midi_close no longer deletes the link; check the "
               "teardown order changed shape")
elif cs > sd:
    bad.append("ri_pal_midi_close deletes the link BEFORE joining the sender")

# 2. AND THE FREE MUST STILL BE GUARDED BY THE JOIN HAVING SUCCEEDED.
if not re.search(r'DeleteMidi\(s_tx\)', close) or '!s_stask' not in close:
    bad.append("ri_pal_midi_close deletes the link without checking the task "
               "is actually gone")

# 3. SEND_STOP MUST NOT CLAIM A JOIN IT DID NOT PERFORM. Clearing s_stask
#    after a bounded wait that gave up lets a second sender start and lets a
#    caller free the link under the first.
if stop.find("s_stask = 0") >= 0 and stop.find("s_stask_done") >= 0:
    guard = stop[:stop.find("s_stask = 0")]
    if "if (!ri_atomic_load_acq(&s_stask_done))" not in guard and \
       "if (!ri_atomic_load_acq(&s_stask_done))" not in guard.replace(" ", " "):
        bad.append("ri_pal_midi_send_stop clears s_stask without first "
                   "confirming s_stask_done")

# 4. THE LINK TURNTILE MUST BE RELEASED ON EVERY PATH IT IS CLAIMED. A claim
#    with no release is a deadlock; a claim released twice is a silent hole.
send = body("ri_pal_midi_send")
if send.count("tx_claim()") != send.count("tx_release()"):
    bad.append("ri_pal_midi_send claims the link %d time(s) and releases it %d "
               "time(s)" % (send.count("tx_claim()"), send.count("tx_release()")))

# 5. THE SEND PATH MUST NEVER FREE THE LINK AT ALL (2026-10-12).
#
# THIS IS THE HALF OF THE CRASH THE TURNSTILE DID NOT CLOSE. Gate 1 above
# pinned the teardown: close now joins the sender before DeleteMidi. But
# `ri_pal_midi_send` ALSO deleted the link -- inside a branch that fired
# whenever a caller passed a port different from the open cluster -- and it
# did so OUTSIDE tx_claim(), which it reached only afterwards. So the lock
# guarded `PutMidi` and nothing else, while the thing that frees the request
# `PutMidi` is about to touch ran unlocked and unguarded in the same function.
#
# `app/riapp.c:769` is that caller: sync_transport() sends MMC from the MAIN
# task passing `s_mset.cluster` explicitly. Against a sender task pumping the
# same link every 1 ms, that is DeleteMidi under a live PutMidi -- the very
# `exec_777_sendio` report, reached from a second route.
#
# Lifetime belongs to open/close, which already join before they free. A send
# is not allowed to free anything, so the check is simply: there is no
# DeleteMidi anywhere in this function's comment-stripped body.
if "DeleteMidi" in send:
    bad.append("ri_pal_midi_send frees the camd link from inside a SEND. A "
               "main-task send passing a different port deletes the link the "
               "sender task is inside (exec_777_sendio); link lifetime belongs "
               "to ri_pal_midi_close, which joins the sender first")

# 6. AND THE LAZY CREATE MUST BE INSIDE THE CLAIM, NOT BEFORE IT.
#    Creating unlocked is the same race wearing a different hat: two tasks can
#    both find `!s_tx` and both build a link, with the loser orphaning the
#    winner's Midi. The claim has to come first so the create is exclusive.
ci, cl = send.find("CreateMidi("), send.find("tx_claim()")
if ci < 0:
    bad.append("ri_pal_midi_send no longer creates the link; check the "
               "teardown shape changed again")
elif cl < 0 or ci < cl:
    bad.append("ri_pal_midi_send creates the camd link BEFORE taking the "
               "turnstile, so two tasks can build it at once")

# 7. A SEND MUST CHECK THE LINK'S OWN CLUSTER BEFORE IT USES THE LINK.
#
# KILLED MUTANT, AND THE ONE THAT MATTERS MOST TO GET WRONG. Removing the
# refusal survived every gate above: with it gone, a mismatched port frees
# nothing and creates nothing -- it falls straight through to `PutMidi` on the
# EXISTING link, so a message intended for cluster B is quietly transmitted on
# cluster A. Nothing crashes, nothing leaks, no counter moves, and the caller
# is told the send succeeded. That is strictly worse than the crash it came
# from: a crash is loud and a misroute is not.
#
# So the check is pinned three ways, because any one alone is weak: the
# comparison must EXIST, it must come BEFORE PutMidi, and there must be a
# `return` between them -- a comparison with no way out refuses nothing and is
# a comment with extra steps.
ci2, pi = send.find("strcmp(dst, s_txcluster)"), send.find("PutMidi(")
if ci2 < 0:
    bad.append("ri_pal_midi_send no longer compares the requested cluster "
               "against the one the live link was built for: a send meant for "
               "another cluster is silently transmitted on this one instead "
               "of being refused")
elif pi < 0 or ci2 > pi:
    bad.append("ri_pal_midi_send compares clusters AFTER PutMidi, so the "
               "comparison cannot refuse anything")
elif not re.search(r'strcmp\(dst, s_txcluster\)[^;]{0,60}?return', send, re.S):
    # The comparison's OWN statement must return, not merely some return
    # somewhere before PutMidi. `tx_claim()`'s refusal sits between them, so a
    # looser check is satisfied by an unrelated early-out and dies on a
    # mutation that turns the comparison into a no-op -- which is exactly the
    # misroute this gate exists to catch.
    bad.append("ri_pal_midi_send compares clusters but the comparison does "
               "not itself return, so a mismatched cluster is not refused")

# 8. THE SENDER'S TIMER REQUEST MUST BE THE ONE THAT WAS OPENED.
#
# THIS IS THE CRASH, AND IT IS NOT THE ONE I FIXED. The alert from the lane:
#
#     Task:   RIAPP midi-out
#     Error:  0x80000003 - Illegal address access
#     Function: Exec_777_SendIO
#     Stack:  __inline_Exec_SendIO / sender_task + 0x2DD
#
# `sender_task` built a FRESH `CreateIORequest` every 1 ms and called `SendIO`
# on it. `CreateIORequest` allocates the request and leaves `io_Device` NULL;
# only `OpenDevice` fills it in. The task DID open one request at startup --
# `s_streq`, via `OpenDevice("timer.device", UNIT_MICROHZ, ...)` -- and then
# never used it for a tick, sending instead on requests whose device pointer
# was never set. That is an illegal address access inside SendIO, in this task,
# which is exactly what the Dell reported and what I misattributed to the
# link teardown.
#
# The gate names the opened request specifically, because "reuse one request"
# is not the invariant -- "send on a request whose device is open" is, and
# `s_streq` is the only request in this file that is.
st = body("sender_task")
if "SendIO((struct IORequest *)tr)" in st:
    bad.append("sender_task calls SendIO on a per-iteration `tr` built by "
               "CreateIORequest, which never has io_Device set -- only "
               "OpenDevice does that, and the opened request is s_streq")
elif "SendIO((struct IORequest *)s_streq)" not in st:
    bad.append("sender_task no longer sends on the opened timer request "
               "s_streq; check how the tick is scheduled before trusting it")
# Allocating and freeing a request every 1 ms is the same defect's shadow:
# it is what forced a new (unopened) request onto the send path at all.
#
# A COUNT AND A PATTERN, NOT A SPELLING. The first version of this check
# looked for the literal `DeleteIORequest(tr)`, and m8 -- which writes
# `DeleteIORequest((struct IORequest *)tr)` -- SURVIVED it. That is the same
# churn behind a cast. A check keyed to one spelling is a check on how I typed
# the fix, and it passes on every mutant that types it differently.
if st.count("CreateIORequest") != 1:
    bad.append("sender_task allocates a timer request %d times; there must "
               "be exactly ONE, allocated at task start and opened by "
               "OpenDevice (a fresh request per tick is the crash)"
               % st.count("CreateIORequest"))
if re.search(r'DeleteIORequest\s*\([^)]*\btr\b', st):
    bad.append("sender_task frees a per-iteration timer request, which is "
               "what puts an unopened request on the send path")

if bad:
    for b in bad: print("FAIL: " + b)
    sys.exit(1)
print("   camd teardown: close joins the sender before freeing the link, "
      "stop never claims a join it did not perform, link turnstile balanced, "
      "send path never frees the link, creates only under the claim, and "
      "refuses a cluster the live link was not built for, and the sender "
      "ticks on the timer request that was actually opened")
PYCAMD

echo "-- cluster name: one spelling across the evidence tree, and it is the code default --"
# WHY THIS GATE EXISTS (2026-10-13).
#
# `m4-levi-r6-proof.md` told the owner to start RIAPP on cluster `RIAPP` and,
# in the next block, played notes into `riapp`. The two sides meet at a
# `strcmp` (platform/aros/midi_camd.c:348) and the value is copied out of
# RIAPP_MIDI_IN byte for byte (app/riapp.c:2882-86) with no case folding, so
# those are TWO CLUSTERS. A note sent to the wrong one is silently skipped as
# unclaimed -- `played=0 refused=0` -- which that proof's own verdict table
# reads as "nothing is arriving at all: a cluster or a receiver problem". The
# script would have diagnosed its own bug as a dead wire, and the owner would
# have listened to a proof that was proving nothing.
#
# NOT A SPELLING CHECK. It does not assert the word "riapp". The expected
# value is RE-DERIVED from the one place the code decides it -- midi_bridge.c
# `dflt[]` -- and then the evidence tree is required to agree with itself and
# with that. A gate that grepped for a favourite spelling would prove only
# that nobody had retyped the favourite; this proves the tree is coherent
# whether the default reads "riapp" today or something else tomorrow.
python3 - <<'PYCLUSTER' || exit 1
import re, sys, glob

mb = open("midi_io/midi_bridge.c", errors="replace").read()
m = re.search(r'static const char dflt\[\]\s*=\s*"([^"]+)"', mb)
if not m:
    print("FAIL: cannot re-derive the default cluster from midi_io/midi_bridge.c")
    sys.exit(1)
DEFAULT = m.group(1)

# Only RUNNABLE commands are gated. `.run` comments are ';' (measured on the
# lane: '#' and 'REM' are executed as commands and print "object not found"),
# and markdown contributes only what sits inside a fence. Prose quoting a
# command is documentation, not an instruction to the shell, and gating it
# would make this a spelling check on prose -- brittle, and it would still
# not tell us the proof works.
refs = []
for path in sorted(glob.glob("docs/evidence/midi/*.run") +
                   glob.glob("docs/evidence/midi/*.md")):
    infence = False
    for n, ln in enumerate(open(path, errors="replace").read().splitlines(), 1):
        if path.endswith(".run"):
            code = ln.split(";")[0]
        else:
            if ln.strip().startswith("```"):
                infence = not infence
                continue
            code = ln if infence else ""
        mm = re.search(r'\bRIAPP_MIDI_IN[= ]+([A-Za-z0-9_.]+)', code)
        if mm:
            refs.append((path, n, "RIAPP_MIDI_IN", mm.group(1)))
        # `MIDISEND.V11` and `MIDISEND.EXE` were both in this pattern and
        # `.V1` was not — so EVERY genuine riqemu1 invocation parsed as
        # cluster `.V1` (the v1 lane's binary is MIDISEND.V1, lane_proof.sh
        # L73). Accept any version suffix rather than a known list: a list is
        # a spelling-keyed check, and this one had already fallen behind one
        # real spelling before anyone noticed.
        mm = re.search(r'(?<![\w])(?:RAM:)?MIDISEND(?:\.[A-Za-z0-9]+)*', code)
        if mm:
            rest = code[mm.end():].split()
            # Argument position, and it must LOOK like an argument. A fenced
            # `ls`-style line (`MIDISEND.V1   67808 B   sha256 ...`) is not
            # an invocation, and taking `67808` as a cluster would report a
            # mismatch against a number. Requiring an identifier shape is a
            # rule about FORM — it names no cluster, so it cannot be
            # satisfied by remembering the favourite word.
            if rest and re.match(r'[A-Za-z_]', rest[0]):
                refs.append((path, n, "MIDISEND cluster", rest[0]))

# FINDING NOTHING IS A FAILURE, NOT A PASS. An extractor that matched nothing
# would report "uniform" forever -- vacuous truth, and indistinguishable from
# a gate that was never written.
if not refs:
    print("FAIL: no cluster references extracted from docs/evidence/midi -- "
          "the extraction is broken, not the tree")
    sys.exit(1)

# AND THE TREE MUST ACTUALLY USE THE CLUSTER IT NAMES. Settings with no
# invocation left would still report "uniform" -- a gate content to describe
# a tree in which nothing is ever sent. `lane_proof.run` exists to send.
if "MIDISEND cluster" not in {k for _, _, k, _ in refs}:
    print("FAIL: docs/evidence/midi sets RIAPP_MIDI_IN but contains no MIDISEND "
          "invocation with a cluster argument -- nothing would be sent, and the "
          "gate would still call the tree uniform")
    sys.exit(1)

bad = []
vals = sorted({v for _, _, _, v in refs})
if len(vals) > 1:
    for v in vals:
        where = ["%s:%d" % (p, n) for p, n, k, vv in refs if vv == v]
        bad.append("cluster %r appears %d time(s): %s" % (v, len(where), ", ".join(where)))
    bad.append("the evidence tree names %d DIFFERENT clusters. The join that "
               "carries them is a strcmp with no case folding, so a proof "
               "that sets RIAPP_MIDI_IN one way and sends the other is "
               "talking to an empty cluster" % len(vals))
elif vals[0] != DEFAULT:
    # Uniform, but not what the code joins when RIAPP_MIDI_IN is absent --
    # which is the state of every proof that does not set it itself, and the
    # state of a freshly wiped RAM:/ENVARC: after a reboot.
    bad.append("the evidence tree uses cluster %r but midi_bridge.c defaults "
               "to %r. Proofs that never set RIAPP_MIDI_IN (m4-levi-r6.run, "
               "m5-clockout-cloop.run, m5-clockout-cloop-dell.run) would join "
               "%r and hear nothing" % (vals[0], DEFAULT, DEFAULT))

if bad:
    for b in bad:
        print("FAIL: " + b)
    sys.exit(1)
print("   cluster %r: uniform across %d references in %d file(s), and equal "
      "to midi_bridge.c's default"
      % (DEFAULT, len(refs), len({p for p, _, _, _ in refs})))
PYCLUSTER

echo "-- export golden headers (external sox check when present) --"
if command -v sox >/dev/null 2>&1; then
  for spec in "math-dc.wav:48000:16:96000" "dc-24.wav:48000:24:96000" "dc-441.wav:44100:16:96000" "first-light.wav:48000:16:122571" "first-light-441.wav:44100:16:112612" "dc-aiff.wav:48000:16:96000" "first-light-aiff.wav:48000:16:122571"; do
    f="${spec%%:*}"; rest="${spec#*:}"; r="${rest%%:*}"; rest="${rest#*:}"; b="${rest%%:*}"; n="${rest##*:}";
    [ "$(soxi -c "$G/$f")" = "1" ] || { echo "FAIL: sox ch $f"; exit 1; }
    [ "$(soxi -r "$G/$f")" = "$r" ] || { echo "FAIL: sox rate $f"; exit 1; }
    [ "$(soxi -b "$G/$f")" = "$b" ] || { echo "FAIL: sox bits $f"; exit 1; }
    [ "$(soxi -s "$G/$f")" = "$n" ] || { echo "FAIL: sox samples $f"; exit 1; }
  done
else
  warn "sox missing — export headers covered by t28/t31 in-test parse only"
fi
cmp -s "$G/first-light.events" "$A/first-light.events" || { echo "FAIL: re-render events differ"; exit 1; }
echo "-- ledger-before-code --"
t_led=$(git -C "$ROOT" log --diff-filter=A --format=%at -- docs/evidence/303/filter-candidate.md | tail -1)
t_code=$(git -C "$ROOT" log --diff-filter=A --format=%at -- engine/dsp/rb303.c | tail -1)
test -n "$t_led" && test -n "$t_code" || { echo "FAIL: add-timestamps missing"; exit 1; }
test "$t_led" -lt "$t_code" || { echo "FAIL: ledger $t_led not before code $t_code"; exit 1; }
c_led=$(git -C "$ROOT" log --diff-filter=A --format=%H -- docs/evidence/303/filter-candidate.md | tail -1)
c_code=$(git -C "$ROOT" log --diff-filter=A --format=%H -- engine/dsp/rb303.c | tail -1)
test "$c_led" != "$c_code" || { echo "FAIL: ledger and code added in one commit"; exit 1; }
git -C "$ROOT" merge-base --is-ancestor "$c_led" "$c_code" || { echo "FAIL: ledger commit not ancestor of code commit"; exit 1; }
echo "== Phase 5: M1.1 probe hygiene (Task 5, gate G5) =="
test -f "$ROOT/audio_io/probe_ahi.c" || { echo "FAIL: missing audio_io/probe_ahi.c"; exit 1; }
grep -q "#ifndef __AROS__" "$ROOT/audio_io/probe_ahi.c" || { echo "FAIL: probe lacks __AROS__ guard"; exit 1; }
grep -q '#error "probe_ahi.c is AROS-only' "$ROOT/audio_io/probe_ahi.c" || { echo "FAIL: probe lacks AROS-only #error"; exit 1; }
if grep -rn "probe_ahi" "$ROOT/scripts/ri_build_host.sh" 2>/dev/null; then echo "FAIL: probe leaks into host build"; exit 1; fi
bash "$ROOT/scripts/ri_build_aros.sh" >/dev/null || { echo "FAIL: AROS build (stub+probe)"; exit 1; }
test -f "$RI_TMP/aros/probe_ahi" || { echo "FAIL: probe_ahi artifact missing"; exit 1; }
# Same hygiene contract for probe_rate (2026-10-03, the rate probe). It is a
# second AHI-only executable and the host-build leak is the same hazard: a
# file including <devices/ahi.h> cannot compile natively, so the guard has to be
# a gate rather than a hope.
test -f "$ROOT/audio_io/probe_rate.c" || { echo "FAIL: missing audio_io/probe_rate.c"; exit 1; }
grep -q "#ifndef __AROS__" "$ROOT/audio_io/probe_rate.c" || { echo "FAIL: probe_rate lacks __AROS__ guard"; exit 1; }
grep -q '#error "probe_rate.c is AROS-only' "$ROOT/audio_io/probe_rate.c" || { echo "FAIL: probe_rate lacks AROS-only #error"; exit 1; }
if grep -rn "probe_rate" "$ROOT/scripts/ri_build_host.sh" 2>/dev/null; then echo "FAIL: probe_rate leaks into host build"; exit 1; fi
test -f "$RI_TMP/aros/probe_rate" || { echo "FAIL: probe_rate artifact missing"; exit 1; }
# The rate probe must read the negotiated rate back and never trust the request.
# CORRECTION 2026-10-07: AHIDB_Frequency without AHIDB_FrequencyArg is entry 0
# of the codec's list, not the running rate (Device/modeinfo.c ~297-305); the
# running rate is AHIC_MixFreq_Query (Device/audioctrl.c ~888). A probe that
# only reported the request -- or the list entry -- would report "the card
# does 48 kHz" or "44100 for every rate", both false claims it was written
# to correct.
grep -q "AHIC_MixFreq_Query" "$ROOT/audio_io/probe_rate.c" || { echo "FAIL: probe_rate does not read the running rate (AHIC_MixFreq_Query)"; exit 1; }
grep -q "mixq=" "$ROOT/audio_io/probe_rate.c" || { echo "FAIL: probe_rate lacks the req/mixq/listidx0 line"; exit 1; }
grep -q "CONVERTED_TO" "$ROOT/audio_io/probe_rate.c" || { echo "FAIL: probe_rate lacks the resampling tell"; exit 1; }
# Same hygiene contract for probe_rate_hw (2026-10-07, the mixer-vs-hardware
# probe). It is a third AHI-only executable and the host-build leak is the
# same hazard.
test -f "$ROOT/audio_io/probe_rate_hw.c" || { echo "FAIL: missing audio_io/probe_rate_hw.c"; exit 1; }
grep -q "#ifndef __AROS__" "$ROOT/audio_io/probe_rate_hw.c" || { echo "FAIL: probe_rate_hw lacks __AROS__ guard"; exit 1; }
grep -q '#error "probe_rate_hw.c is AROS-only' "$ROOT/audio_io/probe_rate_hw.c" || { echo "FAIL: probe_rate_hw lacks AROS-only #error"; exit 1; }
if grep -rn "probe_rate_hw" "$ROOT/scripts/ri_build_host.sh" 2>/dev/null; then echo "FAIL: probe_rate_hw leaks into host build"; exit 1; fi
test -f "$RI_TMP/aros/probe_rate_hw" || { echo "FAIL: probe_rate_hw artifact missing"; exit 1; }
# The hardware-rate probe must timestamp SoundFunc callbacks with ReadEClock
# and report the mixer rate from AHIC_MixFreq_Query beside the measured rate.
grep -q "AHIC_MixFreq_Query" "$ROOT/audio_io/probe_rate_hw.c" || { echo "FAIL: probe_rate_hw does not read the mixer rate"; exit 1; }
grep -q "ReadEClock" "$ROOT/audio_io/probe_rate_hw.c" || { echo "FAIL: probe_rate_hw lacks the EClock timing"; exit 1; }
grep -q "RI_RATEHW" "$ROOT/audio_io/probe_rate_hw.c" || { echo "FAIL: probe_rate_hw lacks its log prefix"; exit 1; }
echo "-- ABIv1 gate (2026-09-21 probe_ahi guest page-fault: a v11 binary faults on"
echo "-- the v1 guest's first library call). Exact since 2026-12-22, via"
echo "-- scripts/ri_abi_check.sh: the SDK has no v11 aros/x86_64/libcall.h (library"
echo "-- base in r12), and every artifact is ELF REL / AROS / ABI 1. It replaced the"
echo "-- 'mov %rax,%r12' count, which the canonical v1 SDK's own libraries trip with"
echo "-- ordinary register use (record:"
echo "-- llm-wiki/raw/articles/2026-12-22-exact-abiv1-check-replaces-r12-count.md). --"
_ABI_SDK="$(cd "$VK/src/abi/v1/sdk/Developer/include" 2>/dev/null && pwd -P)" || { echo "FAIL: canonical v1 SDK missing under $VK"; exit 1; }
# Guest binaries only. reincarnation_stub.library is a toolchain smoke test: a
# bare `x86_64-aros-ld -r` of one object, no ROMTag, never staged to a guest.
# Plain `ld -r` does not apply the AROS ELF stamp (OS/ABI 0, ABI version 0,
# measured 2026-12-22); the gcc driver link that every guest binary goes
# through does. The old r12 count passed it only because it counted nothing.
bash "$ROOT/scripts/ri_abi_check.sh" "$_ABI_SDK" "$RI_TMP/aros/probe_ahi" \
  || { echo "FAIL: AROS guest binaries are not ABIv1 (scripts/ri_abi_check.sh)"; exit 1; }
echo "== Phase 6: W1 one-renderer proof (Task 6, gate G6) =="
test -f "$ROOT/audio_io/audio.h" || { echo "FAIL: missing audio_io/audio.h"; exit 1; }
test -f "$ROOT/audio_io/audio.c" || { echo "FAIL: missing audio_io/audio.c"; exit 1; }
test -f "$ROOT/audio_io/backend_null.c" || { echo "FAIL: missing audio_io/backend_null.c"; exit 1; }
for decl in "AuCreateObject(struct Library \*AudioBase, struct TagItem \*tags)" \
  "AuAddSource(struct AudioObject \*ao, struct TagItem \*tags)" \
  "AuAddBus(struct AudioObject \*ao, const char \*name, struct TagItem \*tags)" \
  "AuConnect(struct AudioObject \*ao, uint32_t src, uint32_t bus)" \
  "AuStart(struct AudioObject \*ao)" \
  "AuStop(struct AudioObject \*ao)" \
  "AuQueryAttr(struct AudioObject \*ao, uint32_t attr)" \
  "AuRenderToFile(struct AudioObject \*ao, const char \*path, uint32_t ms)"; do
  grep -q "$decl" "$ROOT/audio_io/audio.h" || { echo "FAIL: audio.h lacks: $decl"; exit 1; }
done
grep -q '#define RI_DEVICE_FRAMES 64u' "$ROOT/audio_io/audio.h" || { echo "FAIL: device-frames not M1.1-measured 64"; exit 1; }
grep -q 'audio: AHI unavailable - null backend active (offline render only)' "$ROOT/audio_io/audio.h" || { echo "FAIL: fallback string drifted"; exit 1; }
if grep -rn "malloc\|calloc\|realloc\|Forbid\|Disable(" "$ROOT/audio_io/audio.c" "$ROOT/audio_io/backend_null.c" 2>/dev/null; then echo "FAIL: banned construct in W1 backend"; exit 1; fi
echo "-- shared engine core wired (I1 retired §12.3: live == file by construction) --"
grep -q "ri_engine_render_mono" "$ROOT/audio_io/audio.c" || { echo "FAIL: audio.c not on the shared engine core"; exit 1; }
if grep -q "RI_LIVE_FULL_GRAPH_UNIMPLEMENTED" "$ROOT/audio_io/audio.c"; then echo "FAIL: retired live-scope marker still present"; exit 1; fi
mkdir -p "$RI_TMP/run/t6" # t6 test writes its scaffold here; clean wipes "$RI_TMP"
bash "$ROOT/scripts/ri_build_host.sh" test t6_w1backend >/dev/null || { echo "FAIL: t6_w1backend"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t37_engine_single >/dev/null || { echo "FAIL: t37_engine_single (shared core: per-device routing, centre-unity stereo, mono fold == legacy)"; exit 1; }
gcc $CFLAGS -o "$OUT/compare" "$ROOT/tools/compare.c" || { echo "FAIL: compare build"; exit 1; }
T6="$RI_TMP/run/t6"
"$OUT/compare" --events-a "$T6/file.events" --events-b "$T6/live.events" --wav-a "$T6/file.wav" --wav-b "$T6/live.wav" | grep -q "COMPARE: IDENTICAL" || { echo "FAIL: file-vs-live differ (not one renderer)"; exit 1; }
echo "-- AROS compile of backend TUs (compile-only, no link) --"
if [ ! -f "$VK/scripts/aros_build_env.sh" ]; then echo "FAIL: Vulkan4AROS tree (toolchain source) not found at $VK"; exit 1; fi
. "$VK/scripts/aros_build_env.sh"
export PATH="$AROS_TOOLCHAIN:$PATH"
# ABIv1 SDK: the canonical v1 SDK (src/abi/v1/sdk/Developer, the full AROS
# tree build with AHI; 2026-12-22, was the core-only build-pc tree that has no
# devices/ahi.h). Same SDK as ri_build_aros.sh.
V1SDK_ABS="$(cd "$VK/src/abi/v1/sdk/Developer/include" && pwd -P)"
if [ -d "$V1SDK_ABS" ]; then SDK="$V1SDK_ABS"; else echo "FAIL: v1 build-pc SDK absent under $VK"; exit 1; fi
CFLAGS_AU="-std=c99 -O2 -Wall -Wextra -Werror -mcmodel=large -mno-red-zone -ffixed-r12 -I$ROOT -I$SDK -I$SDK/aros/posixc -I$SDK/aros/stdc"
mkdir -p "$OUT/aros" # AROS objects stay out of $OUT: `test` links $OUT/*.o (host)
x86_64-aros-gcc $CFLAGS_AU -c "$ROOT/audio_io/audio.c" -o "$OUT/aros/audio_aros.o" || { echo "FAIL: audio.c AROS compile"; exit 1; }
x86_64-aros-gcc $CFLAGS_AU -c "$ROOT/audio_io/backend_null.c" -o "$OUT/aros/backend_null_aros.o" || { echo "FAIL: backend_null.c AROS compile"; exit 1; }
x86_64-aros-gcc $CFLAGS_AU -fasm -c "$ROOT/audio_io/audio_ahi.c" -o "$OUT/aros/audio_ahi_aros.o" || { echo "FAIL: audio_ahi.c AROS compile"; exit 1; }
x86_64-aros-gcc $CFLAGS_AU -fasm -c "$ROOT/audio_io/audio_ahi_play.c" -o "$OUT/aros/audio_ahi_play_aros.o" || { echo "FAIL: audio_ahi_play.c AROS compile"; exit 1; }
x86_64-aros-gcc $CFLAGS_AU -fasm -c "$ROOT/audio_io/audio_ahi_live.c" -o "$OUT/aros/audio_ahi_live_aros.o" || { echo "FAIL: audio_ahi_live.c AROS compile"; exit 1; }
x86_64-aros-gcc $CFLAGS_AU -fasm -c "$ROOT/app/riapp.c" -o "$OUT/aros/riapp_aros.o" || { echo "FAIL: app/riapp.c AROS compile"; exit 1; }
for adecl in "int AuPlay(struct AudioObject \*ao);" \
  "int AuPlayEx(struct AudioObject \*ao, const volatile int \*stop);"; do
  grep -q "$adecl" "$ROOT/audio_io/audio_ahi.h" || { echo "FAIL: audio_ahi.h lacks: $adecl"; exit 1; }
done
echo "== Phase 6b: seq master clock 10-min accumulation (WBS 2.1, TC-2.1.1) =="
test -f "$ROOT/engine/seq/riseq.h" || { echo "FAIL: missing engine/seq/riseq.h"; exit 1; }
test -f "$ROOT/engine/seq/riseq.c" || { echo "FAIL: missing engine/seq/riseq.c"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" sched >/dev/null || { echo "FAIL: sched build (riseq)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t21_seq >/dev/null || { echo "FAIL: t21_seq"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t21_seqloop >/dev/null || { echo "FAIL: t21_seqloop"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t21_songsteps >/dev/null || { echo "FAIL: t21_songsteps"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t27_copypaste >/dev/null || { echo "FAIL: t27_copypaste (TC-2.10.3)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t21_schedfeed >/dev/null || { echo "FAIL: t21_schedfeed"; exit 1; }
mkdir -p "$RI_TMP/run/t21" # t21_songfile writes its scaffold here (t6 pattern)
bash "$ROOT/scripts/ri_build_host.sh" test t21_songfile >/dev/null || { echo "FAIL: t21_songfile"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t21_looppcm >/dev/null || { echo "FAIL: t21_looppcm"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t21_snapbuild >/dev/null || { echo "FAIL: t21_snapbuild"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t21_evwin >/dev/null || { echo "FAIL: t21_evwin"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t21_seqswap >/dev/null || { echo "FAIL: t21_seqswap"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t21_storm >/dev/null || { echo "FAIL: t21_storm"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t21_swaprender >/dev/null || { echo "FAIL: t21_swaprender"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t58_transport >/dev/null || { echo "FAIL: t58_transport"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t59_songtrack >/dev/null || { echo "FAIL: t59_songtrack"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t74_player >/dev/null || { echo "FAIL: t74_player"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t77_autolane >/dev/null || { echo "FAIL: t77_autolane"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t78_engine_taps >/dev/null || { echo "FAIL: t78_engine_taps"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t79_auto_delivery >/dev/null || { echo "FAIL: t79_auto_delivery"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t80_ctlplane >/dev/null || { echo "FAIL: t80_ctlplane"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t81_live >/dev/null || { echo "FAIL: t81_live"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t82_live_record >/dev/null || { echo "FAIL: t82_live_record"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t83_panelctl >/dev/null || { echo "FAIL: t83_panelctl"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t84_pal_thread >/dev/null || { echo "FAIL: t84_pal_thread (portability T1)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t85_pal_keys >/dev/null || { echo "FAIL: t85_pal_keys (portability T3)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t86_pal_fslog >/dev/null || { echo "FAIL: t86_pal_fslog (portability T6)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t87_pal_image >/dev/null || { echo "FAIL: t87_pal_image (portability T7)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t88_live_driver >/dev/null || { echo "FAIL: t88_live_driver (portability T4)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t156_render_stages >/dev/null || { echo "FAIL: t156_render_stages (per-stage render accounting; STOPPED never averaged with playing, and the stage read counts t88's governor laws depend on)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t90_pal_audio_null >/dev/null || { echo "FAIL: t90_pal_audio_null (portability T4)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t89_pal_midi >/dev/null || { echo "FAIL: t89_pal_midi (portability T5)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t91_canvas_events >/dev/null || { echo "FAIL: t91_canvas_events (portability T3)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t92_draw_hash >/dev/null || { echo "FAIL: t92_draw_hash (portability T2)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t93_raster_goldens >/dev/null || { echo "FAIL: t93_raster_goldens (portability T2)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t166_bbox_zoom >/dev/null || { echo "FAIL: t166_bbox_zoom (gui: damage boxes must use the canvas zoom)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t167_chase_box_union >/dev/null || { echo "FAIL: t167_chase_box_union (gui: the chase box union must be lossless)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t168_gap_accounting >/dev/null || { echo "FAIL: t168_gap_accounting (gui: the GAP must subtract the SUM of the phases)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t169_item_cull_parity >/dev/null || { echo "FAIL: t169_item_cull_parity (gui: the build item cull must not change a pixel)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t170_ctlreg_index >/dev/null || { echo "FAIL: t170_ctlreg_index (gui: ri_ctlreg_find must match a linear scan on all 65536 ids)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t171_tr_layout >/dev/null || { echo "FAIL: t171_tr_layout (gui: TAP must clear the slot, controls and legends; the plate draws no song name)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t172_levi_bitexact >/dev/null || { echo "FAIL: t172_levi_bitexact (levi output must be bit-identical to the pinned corpus)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t173_levi_ctrlrate >/dev/null || { echo "FAIL: t173_levi_ctrlrate (levi control rate N=8: fresh targets per note, interpolated gains)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t174_levi_bankskip >/dev/null || { echo "FAIL: t174_levi_bankskip (levi static-morph bank skip: gated, resynced, mono-safe)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t175_drum_counters >/dev/null || { echo "FAIL: t175_drum_counters (drum-tail A0: per-block 909/808 active voice-sample counters with positive controls; Dell (us, active) ring mechanics)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t176_tab_split >/dev/null || { echo "FAIL: t176_tab_split (tab-switch B0: full-draw build/replay/blit partition the switch; mui never negative)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t177_memtype_decode >/dev/null || { echo "FAIL: t177_memtype_decode (framebuffer F1: MTRR/PAT/effective-type decoders, every §0.3 row)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t111_legend_face >/dev/null || { echo "FAIL: t111_legend_face (S2 legend face)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t112_partial_redraw >/dev/null || { echo "FAIL: t112_partial_redraw (S3 dirty rect)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t115_master_live >/dev/null || { echo "FAIL: t115_master_live (S4 master live)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t116_panel_wiring >/dev/null || { echo "FAIL: t116_panel_wiring (panel wiring audit)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t243_wiring_census >/dev/null || { echo "FAIL: t243_wiring_census (wiring census: D1/D3/D5/D6/D7 measured, ratchet vs 2026-11-21 baseline)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t244_levi_encoders >/dev/null || { echo "FAIL: t244_levi_encoders (every Levi page encoder reaches the engine; census door D2)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t121_zoomfit >/dev/null || { echo "FAIL: t121_zoomfit (S5 auto-fit zoom)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t124_skinsect >/dev/null || { echo "FAIL: t124_skinsect (S7 section assignment)"; exit 1; }
mkdir -p "$RI_TMP/run/t128" # t128_skinchunk writes its songs here (t6 pattern)
bash "$ROOT/scripts/ri_build_host.sh" test t128_skinchunk >/dev/null || { echo "FAIL: t128_skinchunk (S7 skin song chunk)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t94_pal_fpu >/dev/null || { echo "FAIL: t94_pal_fpu (portability T9)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t95_riapp_core >/dev/null || { echo "FAIL: t95_riapp_core (portability T8)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t96_pattern_change >/dev/null || { echo "FAIL: t96_pattern_change (pattern changeover)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t97_visdev >/dev/null || { echo "FAIL: t97_visdev (tabbed panels visibility)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t98_tabpages >/dev/null || { echo "FAIL: t98_tabpages (tabbed panels pages)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t99_pack_bind_lifetime >/dev/null || { echo "FAIL: t99_pack_bind_lifetime (909 bind lifetime)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t100_activation >/dev/null || { echo "FAIL: t100_activation (activation sections)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t101_levi_pattern >/dev/null || { echo "FAIL: t101_levi_pattern (levi chord steps)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t102_levi_emit >/dev/null || { echo "FAIL: t102_levi_emit (levi emission)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t103_levi_dsp >/dev/null || { echo "FAIL: t103_levi_dsp (levi voices)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t110_levi_layout >/dev/null || { echo "FAIL: t110_levi_layout (levi hardware panel)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t129_levi_osc >/dev/null || { echo "FAIL: t129_levi_osc (levi oscillators + envelopes)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t108_levi_algo >/dev/null || { echo "FAIL: t108_levi_algo (levi algorithms)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t109_levi_morph >/dev/null || { echo "FAIL: t109_levi_morph (levi morph)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t179_levi_mpos >/dev/null || { echo "FAIL: t179_levi_mpos (levi morph position survives slot and mode changes)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t180_levi_laws >/dev/null || { echo "FAIL: t180_levi_laws (levi delivery law + silent triage)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t130_levi_algo_modes >/dev/null || { echo "FAIL: t130_levi_algo_modes (levi algorithm modes)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t131_levi_filters >/dev/null || { echo "FAIL: t131_levi_filters (levi filters + VCA)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t132_levi_mod >/dev/null || { echo "FAIL: t132_levi_mod (levi ENV 1-5 + LFOs)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t133_levi_matrix2 >/dev/null || { echo "FAIL: t133_levi_matrix2 (levi matrix + macros)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t140_songs >/dev/null || { echo "FAIL: t140_songs (song scripts, Levi banks, playlists, song playback)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t157_playlist_canon >/dev/null || { echo "FAIL: t157_playlist_canon (RBPL entry paths are canonicalised)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t158_audio_failure_loud >/dev/null || { echo "FAIL: t158_audio_failure_loud (a lost audio path is reported, not silent)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t159_tr_song_name >/dev/null || { echo "FAIL: t159_tr_song_name (the transport plate names the song that is playing)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t151_wake_latency >/dev/null || { echo "FAIL: t151_wake_latency (wake latency separates 'late' from 'slow')"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t152_repaint_reason >/dev/null || { echo "FAIL: t152_repaint_reason (repaint cost attributed to its caller)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t154_reason_and_build_split >/dev/null || { echo "FAIL: t154_reason_and_build_split (reason read before the damage box)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t155_damage_clip_build >/dev/null || { echo "FAIL: t155_damage_clip_build (display-list build bounded to the damage box)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t153_sticky_log >/dev/null || { echo "FAIL: t153_sticky_log (durable log volume, T: not RAM:)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t134_levi_voice >/dev/null || { echo "FAIL: t134_levi_voice (levi voice allocator P6a)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t135_levi_voice2 >/dev/null || { echo "FAIL: t135_levi_voice2 (levi voice params P6b)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t136_levi_stereo >/dev/null || { echo "FAIL: t136_levi_stereo (levi stereo+scales P6c)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t137_levi_voices8 >/dev/null || { echo "FAIL: t137_levi_voices8 (levi 8 voices P6d)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t138_levi_delay >/dev/null || { echo "FAIL: t138_levi_delay (levi delay P7a)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t139_levi_reverb >/dev/null || { echo "FAIL: t139_levi_reverb (levi reverb P7b)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t140_levi_modfx >/dev/null || { echo "FAIL: t140_levi_modfx (levi modfx P7c)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t141_levi_tempo >/dev/null || { echo "FAIL: t141_levi_tempo (levi tempo P8a)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t142_levi_arp2 >/dev/null || { echo "FAIL: t142_levi_arp2 (levi arp P8b)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t143_levi_seq2 >/dev/null || { echo "FAIL: t143_levi_seq2 (levi seq P8c)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t144_levi_ribbon >/dev/null || { echo "FAIL: t144_levi_ribbon (levi ribbon P8d)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t145_levi_lfostp >/dev/null || { echo "FAIL: t145_levi_lfostp (levi lfo step editor P8e)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t150_tap_tempo >/dev/null || { echo "FAIL: t150_tap_tempo (transport tap tempo P9e)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t149_levi_perfglide >/dev/null || { echo "FAIL: t149_levi_perfglide (levi glide button + chord mode P9d)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t148_levi_perfzone >/dev/null || { echo "FAIL: t148_levi_perfzone (levi keyboard zones P9c)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t147_levi_perfamt >/dev/null || { echo "FAIL: t147_levi_perfamt (levi performance amounts P9b)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t146_levi_perfsig >/dev/null || { echo "FAIL: t146_levi_perfsig (levi performance signals P9a)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t104_levi_engine >/dev/null || { echo "FAIL: t104_levi_engine (levi instance)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t105_rbng_levi >/dev/null || { echo "FAIL: t105_rbng_levi (levi song compat)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t106_levi_ctl >/dev/null || { echo "FAIL: t106_levi_ctl (levi controls)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t107_levi_sect >/dev/null || { echo "FAIL: t107_levi_sect (levi section front-panel: DVEL live since P9b, module clamps at PERF)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t178_levi_adopt >/dev/null || { echo "FAIL: t178_levi_adopt (levi startup adoption: the engine adopts the panel)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t113_levi_arp >/dev/null || { echo "FAIL: t113_levi_arp (levi arp stepper)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t114_levi_arp_emit >/dev/null || { echo "FAIL: t114_levi_arp_emit (levi arp emit)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t115_levi_arp_player >/dev/null || { echo "FAIL: t115_levi_arp_player (levi arp player)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t117_levi_seq_phrase >/dev/null || { echo "FAIL: t117_levi_seq_phrase (levi seq phrase)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t118_levi_seq_player >/dev/null || { echo "FAIL: t118_levi_seq_player (levi seq player)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t119_levi_matrix >/dev/null || { echo "FAIL: t119_levi_matrix (levi matrix core)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t120_levi_matrix_render >/dev/null || { echo "FAIL: t120_levi_matrix_render (levi matrix render)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t122_levi_lfo >/dev/null || { echo "FAIL: t122_levi_lfo (levi LFO)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t123_reverb >/dev/null || { echo "FAIL: t123_reverb (reverb core)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t125_midi_follow >/dev/null || { echo "FAIL: t125_midi_follow (midi clock follower)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t126_midi_rt >/dev/null || { echo "FAIL: t126_midi_rt (midi realtime parser)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t127_midi_sync >/dev/null || { echo "FAIL: t127_midi_sync (midi sync source)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t181_midi_bridge >/dev/null || { echo "FAIL: t181_midi_bridge (midi bridge router)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t182_midi_transport >/dev/null || { echo "FAIL: t182_midi_transport (midi clock to transport)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t183_midi_chan >/dev/null || { echo "FAIL: t183_midi_chan (device channels + the Leviasynth map)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t184_midi_levi_note >/dev/null || { echo "FAIL: t184_midi_levi_note (Leviasynth notes + performance into the engine)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t185_midi_clockout >/dev/null || { echo "FAIL: t185_midi_clockout (the 24 ppqn clock-out schedule)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t186_midi_out >/dev/null || { echo "FAIL: t186_midi_out (outbound MIDI bytes, off by default)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t187_midi_mmc >/dev/null || { echo "FAIL: t187_midi_mmc (MMC in on the follower intent path)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t188_midi_out_pump >/dev/null || { echo "FAIL: t188_midi_out_pump (framing the outbound byte stream)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t189_live_driver_clkout >/dev/null || { echo "FAIL: t189_live_driver_clkout (the render feeds the clock-out producer)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t190_midi_interval >/dev/null || { echo "FAIL: t190_midi_interval (clock-out arrival-interval statistics)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t191_mmc_out >/dev/null || { echo "FAIL: t191_mmc_out (MMC out, R3 sending)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t192_clkout_led >/dev/null || { echo "FAIL: t192_clkout_led (R4 clock-out lamp)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t193_smf_export >/dev/null || { echo "FAIL: t193_smf_export (R7 SMF type 1 writer)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t194_smf_import >/dev/null || { echo "FAIL: t194_smf_import (R7 SMF type 1 reader)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t195_devout >/dev/null || { echo "FAIL: t195_devout (R6 note/CC output per device)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t196_devout_map >/dev/null || { echo "FAIL: t196_devout_map (R6b 808/909 drum note maps)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t197_stem_wav >/dev/null || { echo "FAIL: t197_stem_wav (R8 stem WAV writer)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t198_devout_wire >/dev/null || { echo "FAIL: t198_devout_wire (R6c event-to-bytes translation)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t199_engine_notetap >/dev/null || { echo "FAIL: t199_engine_notetap (R6d engine note tap)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t200_live_driver_devout >/dev/null || { echo "FAIL: t200_live_driver_devout (R6d render drain onto the wire)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t201_devout_conventions >/dev/null || { echo "FAIL: t201_devout_conventions (R6e the five owner conventions)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t202_devout_switch >/dev/null || { echo "FAIL: t202_devout_switch (R6f the second E0 switch and note channel)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t203_mixer_strips >/dev/null || { echo "FAIL: t203_mixer_strips (R8b the per-strip tap that makes stems possible)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t205_engine_unsorted >/dev/null || { echo "FAIL: t205_engine_unsorted (out-of-order events refused, not overrun)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t206_engine_scratchr >/dev/null || { echo "FAIL: t206_engine_scratchr (the mono path never reads scratchR)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t204_engine_stems >/dev/null || { echo "FAIL: t204_engine_stems (R8c the stem tap on the mix the app uses)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t207_stem_render >/dev/null || { echo "FAIL: t207_stem_render (R8d the tap-to-stem-set bridge)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t208_smf_bridge >/dev/null || { echo "FAIL: t208_smf_bridge (R8f engine events to SMF, and the slide that cannot cross)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t209_loop_render >/dev/null || { echo "FAIL: t209_loop_render (R9 a loop the tempo map can cut whole bars from)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t210_song_sections >/dev/null || { echo "FAIL: t210_song_sections (R8g a song addressing more than one section)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t211_notein >/dev/null || { echo "FAIL: t211_notein (R5 an external sequencer plays the ReBirth voices)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t212_notein_app >/dev/null || { echo "FAIL: t212_notein_app (R5b the resolved note becomes an engine event)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t213_notein_ring >/dev/null || { echo "FAIL: t213_notein_ring (R5c the 303 release, and the P-19 flood cap)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t214_notein_live >/dev/null || { echo "FAIL: t214_notein_live (R5d the pump meets the live window)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t215_notein_settings >/dev/null || { echo "FAIL: t215_notein_settings (R5e which channel each machine answers on)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t216_stem_fx >/dev/null || { echo "FAIL: t216_stem_fx (R8f the FX buses, and the aliasing that hid them)"; exit 1; }
# MIXED BUILD GATE (owner 2026-10-04, enforced in-repo 2026-10-05).
# This replaces a gate that required a BLANKET -O0, which is the wrong rule: the
# approved configuration is engine/ at -O2 with app+GUI at -O0, and the in-repo
# script built -O0 throughout, so it disagreed with every number measured since.
#
# It checks the SPLIT, not the presence of a flag. A gate that only looked for
# "-O0 somewhere" would pass a script that had lost the engine half, which is
# precisely the regression worth catching.
RIAPP_CF9_LINES="$(grep -E '^  CF9(_O[02])?=' "$ROOT/scripts/ri_build_aros.sh" || true)"
echo "$RIAPP_CF9_LINES" | grep -q '^  CF9_O2="${CFLAGS_AROS} ' || { echo "FAIL: RIAPP needs a CF9_O2 line holding engine/'s -O2 flags (owner 2026-10-04 mixed build)"; exit 1; }
echo "$RIAPP_CF9_LINES" | grep -q '^  CF9_O0="${CFLAGS_AROS/-O2/-O0} ' || { echo "FAIL: RIAPP needs a CF9_O0 line holding app+GUI's -O0 flags"; exit 1; }
grep -q '^      engine/\*) CF="$CF9_O2" ;;' "$ROOT/scripts/ri_build_aros.sh" || { echo "FAIL: ri_build_aros.sh must route engine/ to -O2; a single flag for every file is the regression this gate exists for"; exit 1; }
grep -q '^      \*)        CF="$CF9_O0" ;;' "$ROOT/scripts/ri_build_aros.sh" || { echo "FAIL: ri_build_aros.sh must route everything else to -O0"; exit 1; }
# The v11 lane builds the SAME approved configuration, from the repo now, so the
# two scripts cannot drift into disagreeing about what a logged number means.
grep -q 'RI_V11_MIX_OPT' "$ROOT/scripts/ri_build_v11.sh" || { echo "FAIL: ri_build_v11.sh lost its mixed-build option (RI_V11_MIX_OPT)"; exit 1; }
echo "-- mixed build: RIAPP is engine/ -O2 + app+GUI -O0 in BOTH the v1 and v11 lane scripts --"
echo "-- portability T8: headless core runs without AROS (WAV; PNG after T2) --"
gcc -std=c99 -O2 -Wall -Werror -pedantic -ffp-contract=off -fno-unsafe-math-optimizations -ftrapv -I"$ROOT" -DRI_TMP_ROOT=\"$RI_TMP\" -o "$OUT/headless" "$ROOT/platform/host/main_headless.c" "$OUT"/*.o -lm -lpng || { echo "FAIL: headless build"; exit 1; }
rm -f "$RI_TMP/null.wav"
"$OUT/headless" >"$RI_TMP/headless1.log" 2>&1 || { echo "FAIL: headless run"; exit 1; }
grep -q "xruns=0" "$RI_TMP/headless1.log" || { echo "FAIL: headless xruns"; exit 1; }
test -f "$RI_TMP/panel.png" || { echo "FAIL: headless panel PNG"; exit 1; }
cp "$RI_TMP/null.wav" "$RI_TMP/null-a.wav"
cp "$RI_TMP/panel.png" "$RI_TMP/panel-a.png"
"$OUT/headless" >"$RI_TMP/headless2.log" 2>&1 || { echo "FAIL: headless rerun"; exit 1; }
cmp -s "$RI_TMP/null-a.wav" "$RI_TMP/null.wav" || { echo "FAIL: headless not deterministic"; exit 1; }
cmp -s "$RI_TMP/panel-a.png" "$RI_TMP/panel.png" || { echo "FAIL: headless PNG not deterministic"; exit 1; }
# portability T1: PAL atomics header is include-clean (stdint/stddef only;
# ri_pal_log.h additionally allows stdarg.h for the varargs decl)
if grep -n "#include" "$ROOT/platform/pal/"*.h | grep -v "stdint.h\|stddef.h\|stdarg.h"; then echo "FAIL: pal header include leak"; exit 1; fi
# portability T6: no hard-coded SYS:/RAM:/ENV: literals outside platform/aros/
if grep -rn '"SYS:\|"RAM:\|"ENV:' "$ROOT/app" "$ROOT/audio_io" "$ROOT/gui" "$ROOT/project" "$ROOT/midi_io" "$ROOT/engine" "$ROOT/tools" --include="*.c" --include="*.h" | grep -v "platform/aros/"; then echo "FAIL: hard-coded Amiga path outside platform/aros/"; exit 1; fi
echo "-- portability T6: AROS compile of fs/log backends (compile-only) --"
if [ ! -f "$VK/scripts/aros_build_env.sh" ]; then echo "FAIL: Vulkan4AROS tree (toolchain source) not found at $VK (T6)"; exit 1; fi
. "$VK/scripts/aros_build_env.sh"
export PATH="$AROS_TOOLCHAIN:$PATH"
V1SDK_T6="$(cd "$VK/src/abi/v1/sdk/Developer/include" && pwd -P)"
if [ -d "$V1SDK_T6" ]; then SDK_T6="$V1SDK_T6"; else echo "FAIL: v1 build-pc SDK absent under $VK (T6)"; exit 1; fi
CFLAGS_T6="-std=gnu99 -O2 -Wall -Wextra -Werror -Wno-pointer-sign -mcmodel=large -mno-red-zone -mno-ms-bitfields -fno-strict-aliasing -ffixed-r12 -fno-builtin -I$ROOT -I$SDK_T6 -I$SDK_T6/aros/posixc -I$SDK_T6/aros/stdc"
mkdir -p "$OUT/aros"
for tu in platform/aros/fs_aros.c platform/aros/log_aros.c; do
  bn=$(echo "$tu" | tr '/' '_');
  x86_64-aros-gcc $CFLAGS_T6 -c "$ROOT/$tu" -o "$OUT/aros/${bn}.o" || { echo "FAIL: $tu AROS compile (T6)"; exit 1; }
done
# portability T1: no volatile cross-thread words left in engine/ (atomics own them)
if grep -rn "volatile" "$ROOT/engine/" 2>/dev/null | grep -v "platform/pal"; then echo "FAIL: volatile left in engine/"; exit 1; fi
# law: no mutable static state in the player (spec §Ownership) — one enforcement point
if grep -nE "^static [^()]*[;=]" engine/seq/player.c | grep -v ":static const"; then echo "FAIL: mutable static state in player.c"; exit 1; fi
# law: no mutable static state in the song track (spec §Ownership) — one enforcement point
if grep -nE "^static [^()]*[;=]" engine/seq/songtrack.c | grep -v ":static const"; then echo "FAIL: mutable static state in songtrack.c"; exit 1; fi
# law: no mutable static state in the automation lane (spec §1) — one enforcement point
if grep -nE "^static [^()]*[;=]" engine/seq/autolane.c | grep -v ":static const"; then echo "FAIL: mutable static state in autolane.c"; exit 1; fi
# law: no mutable static state in the control plane (G9.1) — one enforcement point
if grep -nE "^static [^()]*[;=]" engine/seq/ctlplane.c | grep -v ":static const"; then echo "FAIL: mutable static state in ctlplane.c"; exit 1; fi
# law: ctlplane.h names sched.h only (no transport/autolane/project/gui headers)
if grep -nE "autolane\.h|transport\.h|clock\.h|project/|gui/" engine/seq/ctlplane.h; then echo "FAIL: ctlplane.h layer leak"; exit 1; fi
# law: no mutable static state in the live session (G9.2) — one enforcement point
if grep -nE "^static [^()]*[;=]" engine/live.c | grep -v ":static const"; then echo "FAIL: mutable static state in live.c"; exit 1; fi
# law: live.h stays in engine/ (no project/gui headers)
if grep -nE "project/|gui/" engine/live.h; then echo "FAIL: live.h layer leak"; exit 1; fi
# law: autolane.h names transport.h only (no scheduler/clock/project/gui headers)
if grep -nE "sched\.h|clock\.h|project/|gui/" engine/seq/autolane.h; then echo "FAIL: autolane.h layer leak"; exit 1; fi
echo "== Phase 7: sched shuffle/legato/flam (Task 7, gate G7) =="
bash "$ROOT/scripts/ri_build_host.sh" test t1_sched >/dev/null || { echo "FAIL: t1_sched"; exit 1; }
test -f "$ROOT/docs/evidence/sequencer/flam-default.md" || { echo "FAIL: missing P-05 ledger row"; exit 1; }
grep -q "P-05" "$ROOT/docs/evidence/sequencer/flam-default.md" || { echo "FAIL: ledger row lacks P-05"; exit 1; }
grep -q "35.0" "$ROOT/docs/evidence/sequencer/flam-default.md" || { echo "FAIL: ledger row lacks measured default"; exit 1; }
SG="$ROOT/tests/golden/songs"
test -f "$SG/sched-check.rbng" || { echo "FAIL: missing sched-check song"; exit 1; }
test -f "$SG/sched-check.events" || { echo "FAIL: missing sched-check event golden"; exit 1; }
test -f "$SG/sched-check.wav" || { echo "FAIL: missing sched-check wav golden"; exit 1; }
test -f "$SG/sched-check.wav.sha256" || { echo "FAIL: missing sched-check sidecar"; exit 1; }
(cd "$ROOT" && sha256sum -c tests/golden/songs/sched-check.wav.sha256) || { echo "FAIL: sched-check sha256 mismatch"; exit 1; }
T7="$RI_TMP/run/audit7"
mkdir -p "$T7"
"$OUT/render" --song "$SG/sched-check.rbng" --out "$T7/sched-check.wav" --dump-events "$T7/sched-check.events" || exit 1
"$OUT/compare" --events-a "$SG/sched-check.events" --events-b "$T7/sched-check.events" --wav-a "$SG/sched-check.wav" --wav-b "$T7/sched-check.wav" | grep -q "COMPARE: IDENTICAL" || { echo "FAIL: sched-check re-render differs (not deterministic)"; exit 1; }
echo "== Phase 7b: pattern model (§12.7a) =="
for t in t53_pattern_model t54_pattern_edit t55_pattern_emit t56_rbng_bank t57_engine_drums; do
  bash "$ROOT/scripts/ri_build_host.sh" test $t >/dev/null || { echo "FAIL: $t"; exit 1; }
done
# no RNG/time/global state in the model
if grep -nE "\brand\(|srand|time\(|clock\(|static uint32_t [a-z_]*seed" engine/seq/pattern*.c; then echo "FAIL: nondeterminism in pattern model"; exit 1; fi
# the 909 accent==2 overload must not come back through the emitter
if grep -n "accent *== *2\|accent = 2" engine/seq/pattern_emit.c; then echo "FAIL: accent/flam overload"; exit 1; fi
# ledger rows exist for every E0/OPEN constant
for f in sequencer/303-base-note sequencer/slide-direction sequencer/shuffle-scope 909/flam-level sequencer/transpose-encoding sequencer/random-alter sequencer/random-pattern-rhythm; do
  test -f "docs/evidence/$f.md" || { echo "FAIL: missing ledger $f"; exit 1; }; done
grep -q "RI_303_BASE_NOTE" docs/evidence/sequencer/303-base-note.md || { echo "FAIL: base-note ledger unlinked"; exit 1; }
# RISong never on the stack outside project/
if grep -rnE "^\s+struct RISong [a-z_]+;" tools/ engine/ audio_io/ tests/ | grep -v static; then echo "FAIL: stack RISong"; exit 1; fi
echo "== Phase 8: 808 fifteen voices (Task 8, gate G8) =="
bash "$ROOT/scripts/ri_build_host.sh" test t1_808 >/dev/null || { echo "FAIL: t1_808"; exit 1; }
# Module 2.3 acceptance pins (TC-2.3.1..2.3.5)
bash "$ROOT/scripts/ri_build_host.sh" test t23_808hat >/dev/null || { echo "FAIL: t23_808hat (TC-2.3.1 hat)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t23_808bd >/dev/null || { echo "FAIL: t23_808bd (TC-2.3.1/2 BD)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t23_808clap >/dev/null || { echo "FAIL: t23_808clap (TC-2.3.3 clap)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t23_808accent >/dev/null || { echo "FAIL: t23_808accent (TC-2.3.4)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t23_808storm >/dev/null || { echo "FAIL: t23_808storm (TC-2.3.5)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t33_808_silence >/dev/null || { echo "FAIL: t33_808_silence (long-silence regression: per-100ms RMS decays below -120 dBFS)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t34_808_storm_linear >/dev/null || { echo "FAIL: t34_808_storm_linear (storm linearity)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t35_808_deactivate >/dev/null || { echo "FAIL: t35_808_deactivate (voice deactivate silences cleanly)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t41_808_slots >/dev/null || { echo "FAIL: t41_808_slots (slot switches + MA)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t42_808_metal_choke >/dev/null || { echo "FAIL: t42_808_metal_choke (metal choke)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t43_808_bdboom >/dev/null || { echo "FAIL: t43_808_bdboom (BD boom)"; exit 1; }
for v in bd sd lt mt ht lc mc hc rs cl cp ch oh cy cb ma; do
  test -f "$ROOT/docs/evidence/808/$v.md" || { echo "FAIL: missing ledger 808/$v.md"; exit 1; }
  grep -q "EXCITE" "$ROOT/docs/evidence/808/$v.md" || { echo "FAIL: ledger $v lacks accent mapping"; exit 1; }
done
grep -q "P-12" "$ROOT/docs/evidence/808/bd.md" || { echo "FAIL: P-12 open state unrecorded"; exit 1; }
SG8="$ROOT/tests/golden/808"
for v in bd sd lt mt ht lc mc hc rs cl cp ch oh cy cb ma storm; do
  test -f "$SG8/$v.wav" || { echo "FAIL: missing golden 808/$v.wav"; exit 1; }
  test -f "$SG8/$v.wav.sha256" || { echo "FAIL: missing sidecar 808/$v.wav.sha256"; exit 1; }
done
(cd "$ROOT" && sha256sum -c tests/golden/808/bd.wav.sha256 tests/golden/808/sd.wav.sha256 tests/golden/808/lt.wav.sha256 tests/golden/808/mt.wav.sha256 tests/golden/808/ht.wav.sha256 tests/golden/808/lc.wav.sha256 tests/golden/808/mc.wav.sha256 tests/golden/808/hc.wav.sha256 tests/golden/808/rs.wav.sha256 tests/golden/808/cl.wav.sha256 tests/golden/808/cp.wav.sha256 tests/golden/808/ch.wav.sha256 tests/golden/808/oh.wav.sha256 tests/golden/808/cy.wav.sha256 tests/golden/808/cb.wav.sha256 tests/golden/808/ma.wav.sha256 tests/golden/808/storm.wav.sha256) || { echo "FAIL: 808 golden sha256 mismatch"; exit 1; }
T8="$RI_TMP/run/audit8"
mkdir -p "$T8"
for v in bd sd lt mt ht lc mc hc rs cl cp ch oh cy cb ma storm; do
  "$OUT/render" --808 "$v" --out "$T8/$v.wav" >/dev/null || exit 1
  cmp -s "$SG8/$v.wav" "$T8/$v.wav" || { echo "FAIL: 808/$v re-render differs (not deterministic)"; exit 1; }
done
echo "== Phase 9: 909 sampler + clean pack + provenance gate (Task 9, gate G9) =="
bash "$ROOT/scripts/ri_build_host.sh" test t1_909 >/dev/null || { echo "FAIL: t1_909"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t24_909xfade >/dev/null || { echo "FAIL: t24_909xfade (TC-2.4.1)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t24_909accent >/dev/null || { echo "FAIL: t24_909accent (TC-2.4.2)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t24_909quirk >/dev/null || { echo "FAIL: t24_909quirk (TC-2.4.3)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t24_909retrig >/dev/null || { echo "FAIL: t24_909retrig (TC-2.4.4)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t24_909swap >/dev/null || { echo "FAIL: t24_909swap (TC-2.4.5)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t44_909_newvoices >/dev/null || { echo "FAIL: t44_909_newvoices (new voice allocation)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t45_909_decouple >/dev/null || { echo "FAIL: t45_909_decouple (sample read decoupled from voice state)"; exit 1; }
for v in bd sd ch oh cr rd lt mt ht rs cp; do
  test -f "$ROOT/docs/evidence/909/$v.md" || { echo "FAIL: missing ledger 909/$v.md"; exit 1; }
  grep -q "Provenance manifest" "$ROOT/docs/evidence/909/$v.md" || { echo "FAIL: ledger $v lacks manifest"; exit 1; }
  grep -q "CC0/RI" "$ROOT/docs/evidence/909/$v.md" || { echo "FAIL: ledger $v lacks license row"; exit 1; }
done
grep -q "P-13" "$ROOT/docs/evidence/909/bd.md" || { echo "FAIL: P-13 unrecorded"; exit 1; }
grep -q "NO-OP" "$ROOT/docs/evidence/909/cr.md" || { echo "FAIL: crash quirk unrecorded"; exit 1; }
grep -q "steal" "$ROOT/docs/evidence/909/ch.md" || { echo "FAIL: hat steal unrecorded"; exit 1; }
gcc $CFLAGS -o "$OUT/inspect" "$ROOT/tools/inspect.c" "$OUT"/*.o -lpng || { echo "FAIL: inspect build"; exit 1; }
PK="$ROOT/reference/packs/classic-01"
test -f "$PK/pack.rbnm" || { echo "FAIL: missing clean pack"; exit 1; }
test -f "$PK/MANIFEST.txt" || { echo "FAIL: missing pack manifest"; exit 1; }
"$OUT/inspect" --rbnm "$PK/pack.rbnm" | grep -q "RBNM OK" || { echo "FAIL: pack.rbnm rejected"; exit 1; }
"$OUT/inspect" --manifest "$PK/MANIFEST.txt" | grep -q "MANIFEST OK" || { echo "FAIL: MANIFEST rejected"; exit 1; }
echo "-- manifest-gap negative gates (audit fails on any gap) --"
T9="$RI_TMP/run/audit9"
mkdir -p "$T9"
head -1 "$PK/MANIFEST.txt" | sed 's/;map=[^;]*//' > "$T9/gap.manf"
tail -n +2 "$PK/MANIFEST.txt" >> "$T9/gap.manf"
if "$OUT/inspect" --manifest "$T9/gap.manf" >/dev/null 2>&1; then echo "FAIL: gap manifest accepted"; exit 1; fi
head -c 120 "$PK/pack.rbnm" > "$T9/trunc.rbnm"
if "$OUT/inspect" --rbnm "$T9/trunc.rbnm" >/dev/null 2>&1; then echo "FAIL: truncated pack accepted"; exit 1; fi
echo "-- 909 goldens re-verified --"
SG9="$ROOT/tests/golden/909"
for v in bd sd ch oh cr rd lt mt ht rs cp; do
  test -f "$SG9/$v.wav" || { echo "FAIL: missing golden 909/$v.wav"; exit 1; }
  test -f "$SG9/$v.wav.sha256" || { echo "FAIL: missing sidecar 909/$v.wav.sha256"; exit 1; }
done
(cd "$ROOT" && sha256sum -c tests/golden/909/bd.wav.sha256 tests/golden/909/sd.wav.sha256 tests/golden/909/ch.wav.sha256 tests/golden/909/oh.wav.sha256 tests/golden/909/cr.wav.sha256 tests/golden/909/rd.wav.sha256 tests/golden/909/lt.wav.sha256 tests/golden/909/mt.wav.sha256 tests/golden/909/ht.wav.sha256 tests/golden/909/rs.wav.sha256 tests/golden/909/cp.wav.sha256) || { echo "FAIL: 909 golden sha256 mismatch"; exit 1; }
for v in bd sd ch oh cr rd lt mt ht rs cp; do
  "$OUT/render" --909 "$v" --out "$T9/$v.wav" >/dev/null || exit 1
  cmp -s "$SG9/$v.wav" "$T9/$v.wav" || { echo "FAIL: 909/$v re-render differs (not deterministic)"; exit 1; }
done
echo "-- audibility floor (silent goldens never pin: peak>=1000, rms>=100) --"
for v in bd sd ch oh cr rd lt mt ht rs cp; do
  od -An -t d2 -v -j44 "$T9/$v.wav" | awk 'BEGIN { m=0; s=0; n=0 }
    { for (i=1;i<=NF;i++) { a=$i; if (a<0) a=-a; if (a>m) m=a; s+=$i*$i; n++ } }
    END { r=sqrt(s/n); printf "909/%s peak=%d rms=%.0f\n", VN, m, r;
      if (m<1000 || r<100) exit 1 }' VN="$v" || { echo "FAIL: 909/$v silent (audibility floor)"; exit 1; }
done
echo "-- S909 render-diff (pack differs from default) --"
"$OUT/render" --909 bd --out "$T9/dflt.wav" >/dev/null || exit 1
"$OUT/render" --909pack bd --out "$T9/pack.wav" >/dev/null || exit 1
if "$OUT/compare" --events-a "$SG/sched-check.events" --events-b "$SG/sched-check.events" --wav-a "$T9/dflt.wav" --wav-b "$T9/pack.wav" | grep -q "COMPARE: IDENTICAL"; then echo "FAIL: pack renders identical to default (S909 dead)"; exit 1; fi
echo "== Phase 10: PCF black-box route + FX trio (Task 10, gate G10) =="
T10="$RI_TMP/run/audit10"
mkdir -p "$T10" "$RI_TMP/run/t10"
bash "$ROOT/scripts/ri_build_host.sh" test t1_fx >/dev/null || { echo "FAIL: t1_fx"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t25_pcfcutoff >/dev/null || { echo "FAIL: t25_pcfcutoff (TC-2.5.2)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t25_delay >/dev/null || { echo "FAIL: t25_delay (TC-2.5.3)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t25_dist >/dev/null || { echo "FAIL: t25_dist (TC-2.5.4)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t25_swap >/dev/null || { echo "FAIL: t25_swap (TC-2.5.5)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t25_pcfopen >/dev/null || { echo "FAIL: t25_pcfopen (TC-2.5.1-OPEN)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t27_fxlatency >/dev/null || { echo "FAIL: t27_fxlatency (TC-2.11.1)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t46_fx_delay_pool >/dev/null || { echo "FAIL: t46_fx_delay_pool (BEATS honored at 140 BPM/48 kHz; pool retired to caller-owned buffers)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t47_fx_delay_parity >/dev/null || { echo "FAIL: t47_fx_delay_parity (delay parity across paths)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t50_fx_dist_comp >/dev/null || { echo "FAIL: t50_fx_dist_comp (dist/comp complementarity)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t48_pcf_envelope >/dev/null || { echo "FAIL: t48_pcf_envelope (PCF envelope)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t49_pcf_patterns >/dev/null || { echo "FAIL: t49_pcf_patterns (PCF patterns)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t51_route >/dev/null || { echo "FAIL: t51_route (insert radio exclusivity; master is RI_ROUTE_MASTER, section 4 is Levi)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t52_engine_fx >/dev/null || { echo "FAIL: t52_engine_fx (inserts + pan + send/stereo-return; a section's FX leaves the other bit-identical)"; exit 1; }
# The FX canvases' On/Off was bind=NONE with no engine enable id, so the
# switch could never leave the panel (owner 2026-10-13). t218 pins both
# halves: the id resolves AND the rack gate actually bypasses, on the mono
# and the stereo render path.
bash "$ROOT/scripts/ri_build_host.sh" test t218_fx_enable >/dev/null || { echo "FAIL: t218_fx_enable (FX rack enable: deliverable + OFF renders neutral, mono and stereo)"; exit 1; }
# The FX module meters had no wire: the engine measured them and RILiveMeters
# carried fx_peak[4] to the shell every frame, but nothing read it. t219 pins
# the portable half -- notably the canvas->engine-unit transpose, which is a
# real permutation [1,2,0,3] and would light each module's neighbour's meter.
bash "$ROOT/scripts/ri_build_host.sh" test t219_fx_meters >/dev/null || { echo "FAIL: t219_fx_meters (FX meter levels + canvas->unit transpose)"; exit 1; }
# The COMP level-reduction meter's shell half (owner 2026-10-15: the horizontal
# LED bar sat dark). riapp.c is an AROS shell and cannot link on the host, so
# no host test can push the value; this asserts the wire itself exists -- the
# GR value converted AND pushed AND the GR box repainted. Greps the statement,
# not the comment: a comment saying "COMP_GR" without the call must fail.
grep -q "ri_sfx_meter_set(&u->u.fx, RI_SFX_COMP_GR, grlvl)" "$ROOT/app/riapp.c" || { echo "FAIL: COMP GR meter not pushed to the canvas (riapp.c)"; exit 1; }
grep -q "ri_live_gr_level(fgr)" "$ROOT/app/riapp.c" || { echo "FAIL: COMP GR value not converted from dB (riapp.c)"; exit 1; }
grep -q "RI_SFX_COMP_GR," "$ROOT/app/riapp.c" || { echo "FAIL: COMP GR box never repainted (riapp.c)"; exit 1; }

# Owner ear proof 2026-10-14: "PCF and COMP don't work ... the meter there
# doesn't work ... turning the knobs makes no audible difference". One cause:
# the panel enable set fx_on[] but assigned no insert route, so the render
# guard -- and ri_meter_feed inside it -- never ran. Owner ruling: FX panels
# are mutually exclusive, last-on-wins, and engaging one makes it run.
bash "$ROOT/scripts/ri_build_host.sh" test t222_fx_exclusive >/dev/null || { echo "FAIL: t222_fx_exclusive (FX rack single-active + engage routes an unowned insert)"; exit 1; }
# A canvas displaced by ANOTHER canvas's press gets no event of its own,
# so its bypass lamp kept stale pixels (owner 2026-10-14: "the green square on
# Delay remains lit"). t223 pins the portable half -- the rack records who it
# displaced -- so the shell repaints exactly that canvas.
bash "$ROOT/scripts/ri_build_host.sh" test t223_fx_lamp_repaint >/dev/null || { echo "FAIL: t223_fx_lamp_repaint (FX rack records the displaced canvas for repaint)"; exit 1; }
# Sweep for controls that LOOK interactive but cannot leave the panel: the
# fourth instance this session of one shape (FX switches, FX lamp, insert
# rockers, strip mute). It REPORTS rather than asserts, on purpose -- see the
# test header for why the obvious invariant is unsound (135 flagged, 5 real).
# Gated because it must keep running and keep printing its census.
bash "$ROOT/scripts/ri_build_host.sh" test t224_decorative_sweep >/dev/null || { echo "FAIL: t224_decorative_sweep (decorative-control sweep must still run)"; exit 1; }
# The strip green squares. Owner 2026-10-14: "add it" -- they had no engine
# target at all, so they lit and did nothing. t225 also pins that a muted strip
# stops feeding the SHARED delay line, not just the mixer output.
bash "$ROOT/scripts/ri_build_host.sh" test t225_strip_mute >/dev/null || { echo "FAIL: t225_strip_mute (mixer strip mute silences the section AND its delay send)"; exit 1; }
# Delay FX panel knobs, hop by hop, plus the lane diagnostic line. Owner
# 2026-10-14: "Delay in the Mixer works audibly, in FX it doesn't" -- which was
# two sessions conflated, not a defect. t226 proves every hop and formats the
# one line that makes the next such report answerable from the log.
bash "$ROOT/scripts/ri_build_host.sh" test t226_delay_fx_diag >/dev/null || { echo "FAIL: t226_delay_fx_diag (Delay FX knob path, hop by hop + lane delay-state line)"; exit 1; }
# Mixer insert rockers. The model was always right -- the lane log shows the
# value falling to zero -- but nothing ever repainted the box, so the lamp
# froze lit (owner 2026-10-14). t227 pins the portable half: the board
# records which strip a radio steal displaced.
bash "$ROOT/scripts/ri_build_host.sh" test t227_mix_insert_lamp >/dev/null || { echo "FAIL: t227_mix_insert_lamp (mixer board records the displaced strip for repaint)"; exit 1; }
# The COUPLING. P-FX4 and P-MIX2 were both "correct model, no repaint",
# each fixed at one more call site. sync_values now repaints the box of
# whatever changed; t228 pins the one decision that is not plumbing -- which
# controls get one. METER rows are excluded because the meter loops own them.
bash "$ROOT/scripts/ri_build_host.sh" test t228_press_repaint >/dev/null || { echo "FAIL: t228_press_repaint (which controls need a repaint when their value changes)"; exit 1; }
# The JOIN between the strip On/Off switch and the engine flag. Owner
# 2026-10-14: "turn off all 5 green squares ... we still hear all sounds.
# when we turn them all on again, it's all quiet." Exactly inverted, and
# t225 + t116 both stayed green through it. t229 drives the panel value
# through the real bridge and asserts on the RENDER, which neither did.
bash "$ROOT/scripts/ri_build_host.sh" test t229_mute_join >/dev/null || { echo "FAIL: t229_mute_join (strip On/Off sign: lamp-on must be audible)"; exit 1; }
# The mixer mute vs manual p. 56, SETTLED 2026-10-15: keep it
# Song-automatable. t230 is a PIN over an already-implemented decision, so it
# was never RED; tests/mutate_mute_automatable.py is what gives it teeth (3/3).
# Its tripwire census fails the day a shipped song automates a mixer control,
# because that is the moment the deviation stops being free.
bash "$ROOT/scripts/ri_build_host.sh" test t230_mute_automatable >/dev/null || { echo "FAIL: t230_mute_automatable (mute automatable decision + inertness tripwire)"; exit 1; }
# The last known member of the "looks live but isn't" class: song automation
# and MIDI reached 25+ switch rows through ri_sui_set, and BOTH section setters
# refuse switches outright, so those lamps never moved. t231 drives each row
# to the opposite of its current value and asserts the LAMP MOVES.
bash "$ROOT/scripts/ri_build_host.sh" test t231_automation_readback >/dev/null || { echo "FAIL: t231_automation_readback (automation/MIDI readback moves FX and mixer switch lamps)"; exit 1; }
# The other side of the same missing mechanism: a G7 CC changed the PANEL
# and nothing pushed it, because sync_values gates on per-CANVAS counters a
# MIDI message never bumps. t232 pins that the map REPORTS the control it
# touched, which is the portable half the shell push consumes.
bash "$ROOT/scripts/ri_build_host.sh" test t232_midi_push >/dev/null || { echo "FAIL: t232_midi_push (G7 CC/Note reports the control it changed so the shell can push it)"; exit 1; }
# The lane-log analyser. Six "looks live but isn't" faults this session were
# each found by ear; two of those rounds were lost to a symptom assembled from
# evidence that never overlapped. t233 replays the CAPTURED logs and requires
# the known findings -- plus a synthetic CLEAN session that must produce none,
# because a finding tool that reports everything is worse than no tool.
bash "$ROOT/scripts/ri_build_host.sh" test t233_lane_evlog >/dev/null || { echo "FAIL: t233_lane_evlog (lane-log analyser names known defects, stays quiet on a clean session)"; exit 1; }
# O2 read "the channel-2 pair is unclaimed" as the Leviasynth going silent.
# The rack's word is not the Levi map's: midi_drain() runs midi_levi_message()
# BEFORE the NOTEIN funnel, so notech=1 (which refuses the 303 on the G7's
# channel) leaves the Levi note untouched. t234 pins both settings shapes.
bash "$ROOT/scripts/ri_build_host.sh" test t234_levi_independent >/dev/null || { echo "FAIL: t234_levi_independent (the Leviasynth map is independent of the R5 note-in rack)"; exit 1; }
# t235 pins the INIT ORDER of the MIDI outputs (R12 O1 review, 2026-10-20).
# The outbound ring is single-producer (the render) and the live driver's
# fields are read without ordering, so the main task must not write them or
# produce into the ring while the render runs. R12 O1 (272cf20) moved the
# wiring into midi_setup(), which runs AFTER au_live_run(): a second producer
# on an SPSC ring and an unsynchronised read of the render's configuration.
# The check is structural -- the wiring must live in a function whose CALL
# SITE precedes the render's -- so renaming the function does not hide it.
bash "$ROOT/scripts/ri_build_host.sh" test t235_midi_wiring_order >/dev/null || { echo "FAIL: t235_midi_wiring_order (the MIDI outputs are wired before the render starts)"; exit 1; }
# t236 pins the OTHER half of the same review: every exit path of
# riapp_main() must tear the MIDI tasks down. On AROS a task still running
# when its process exits is a task executing UNLOADED CODE, and the bridge
# task and the clock/device sender task (started by midi_prepare()) used to
# survive every early return. The check is structural and the comments are
# blanked first, so a comment cannot satisfy it.
bash "$ROOT/scripts/ri_build_host.sh" test t236_midi_teardown_order >/dev/null || { echo "FAIL: t236_midi_teardown_order (every exit path of riapp_main tears the MIDI tasks down)"; exit 1; }
# t237 pins the OWNERSHIP of the canvases. Zune's group creation FAILS when
# a Child tag is NULL, and a failing group DISPOSES the children it already
# took (the family's dispose walks the child list): a device row built with
# a lookup that can be NULL frees the canvas next to it behind the app's
# back, while s_canvas[] still points at it, and the teardown then disposes
# it a second time. The other half is the same rule from the teardown's
# side: a canvas that is in no page (a device the rack hides, the Levi's
# pattern canvas) has no owner to dispose it, so the teardown must count
# the parentless ones -- before any dispose, or the ask is a use-after-free
# -- and dispose them before the classes are dropped. t236 pins the order,
# t237 the ownership.
bash "$ROOT/scripts/ri_build_host.sh" test t237_canvas_ownership >/dev/null || { echo "FAIL: t237_canvas_ownership (the page build never hands Zune a canvas it does not own)"; exit 1; }
# t238 is the owner's keybed round 2026-10-23: of 13 keys only a few were
# audible, those low, and the 6th black key from the left rendered half. The
# map, the registry and the latch were all correct -- the PAINT was not: a
# white key painted the whole band over the blacks beside it, so a 36 Q black
# showed about 4 Q and the full-width black keys the owner aimed at were art
# decoration with nothing behind them. t238 drives the map and the drawing's
# own rule (ri_levi_key_paint_q), pins paint == hit and no paint over another
# key's centre, and pins the keybed's fixed velocity at the note path's full
# value (owner ruled the raise, 100 -> 127).
bash "$ROOT/scripts/ri_build_host.sh" test t238_levi_key_paint >/dev/null || { echo "FAIL: t238_levi_key_paint (a key paints its own hit box; no live key paints another; keybed sends full velocity)"; exit 1; }
# t239 is the owner's 2026-10-24 ear round: the panel DRAWS a three-octave
# keyboard but only the middle octave had controls, so the first seven and
# the last seven whites and the outer blacks were silent. The owner chose to
# make the whole drawn bed play: 37 keys (22 white + 15 black, C4..C7), the
# first octave keeping ids 24..36 and keys 13..36 taking 228..251. t239 drives
# the art's own band constants against the registry and the geometry, so a
# key drawn without a control fails as "has a control (0)" -- and it pins the
# chromatic left-to-right run, the id map and the note map.
bash "$ROOT/scripts/ri_build_host.sh" test t239_keybed_drawn_is_playable >/dev/null || { echo "FAIL: t239_keybed_drawn_is_playable (every drawn key is a control, on its slot, playing C4..C7 in order)"; exit 1; }
# t240 is the owner's 2026-10-24 volume round, after every key played: "their
# volume is lower than the song being played." The keybed was NOT attenuated
# per note -- live 127 and a song lane are the same fire to the bit. The song's
# Levi bank is chordal (four notes on a step), so one key sat 6 dB below the
# part it played over (measured RMS 0.0733 vs 0.1474 with the song's own patch
# and mix). t240 pins the hand gain (RI_LEVI_LIVE_GAIN 2.0) on the player's
# entry points, both render paths, the mono re-fire, and pins the sequenced
# paths (song lanes, the device sequencer) at unity with no leak.
bash "$ROOT/scripts/ri_build_host.sh" test t240_keybed_level >/dev/null || { echo "FAIL: t240_keybed_level (a hand's note is the live gain; a sequenced note is unity; no leak)"; exit 1; }
# t241 is the Dell's 2026-10-26 strobe: 746 900 PLAY/STOP pairs (1 493 800 TR
# lines) in 21.3 h from ONE space key-down that was never released
# (docs/evidence/midi/transport-storm/). Space is a TOGGLE (it reads the PLAY
# LED) and input.device repeats a held key's DOWN at ~9.7/s, so every repeat
# acted as a press. The guard is the press-count keys only -- holding + or -
# must still ramp the tempo -- and t71 used to pin the defect by pressing space
# twice with no release between. t241 pins the press edge, the release that
# re-arms it, another key's release that must not, and the tempo keys' kept
# auto-repeat.
bash "$ROOT/scripts/ri_build_host.sh" test t241_transport_toggle_edge >/dev/null || { echo "FAIL: t241_transport_toggle_edge (a repeat does not toggle; the release re-arms; tempo keys still repeat)"; exit 1; }
# t242 is the other half of that storm, found while unblocking the P-KEY4 ear
# round: after the song ended, Play was stopped ~43 ms later and the transport
# could not be rewound, so the song played once per launch. sync_transport()
# early-returned on an unchanged STATE, and the documented rewind (ri_tr_stop's
# clicks law: stop holds the cursor, stop again goes to the loop start, a third
# to the song start) changes no state when already stopped -- the panel's cursor
# moved, the engine's stayed at the song's end where song_poll_end stops every
# Play. t242 pins the propagation decision (state AND stop-click count) in
# app/core, the STOP press edge (a held STOP rewinds once, its own release
# re-arms it, another key's release must not), and the shell's door: ri_cev_key
# must pass key-ups to the panel, because a key-up is not an action but it IS
# the release -- decoding first made every press-count key one-shot per launch
# on the real app (the lane found it; the host tests called ri_panel_key one
# level below the door).
bash "$ROOT/scripts/ri_build_host.sh" test t242_transport_rewind >/dev/null || { echo "FAIL: t242_transport_rewind (a rewind press reaches the engine; a held STOP rewinds once; a key-up still reaches the panel)"; exit 1; }
# Five Levi knobs (BALANCE, arp MODE/OCTAVE/GATE/ENTROPY) were drawn dim at a
# hardcoded 0.0f with no geometry row: neither animated nor clickable. Their
# engine ids were always there. t220 pins the hit box, the round-trip at every
# zoom, the panel value actually moving, and that MASTER stays unlaid-out
# because it has no engine target at all.
bash "$ROOT/scripts/ri_build_host.sh" test t220_levi_knobs >/dev/null || { echo "FAIL: t220_levi_knobs (promoted Levi knobs: geometry + live value; MASTER stays inert)"; exit 1; }
# The keybed needs BOTH edges or a voice hangs: RICevState gains key_id (the
# held key), set on SELECTDOWN and cleared on SELECTUP. Last-hit is a level
# and cannot express "let go". t221 pins both edges and that momentary
# buttons and knobs hold no key.
bash "$ROOT/scripts/ri_build_host.sh" test t221_keybed >/dev/null || { echo "FAIL: t221_keybed (keybed press/release edge; only the pitch keys latch)"; exit 1; }
test -f "$ROOT/docs/evidence/pcf/engine.md" || { echo "FAIL: missing pcf engine ledger"; exit 1; }
grep -q "P-15" "$ROOT/docs/evidence/pcf/engine.md" || { echo "FAIL: ledger lacks P-15"; exit 1; }
grep -q "OPEN-04" "$ROOT/docs/evidence/pcf/engine.md" || { echo "FAIL: ledger lacks OPEN-04"; exit 1; }
test -f "$ROOT/docs/evidence/pcf/red-t1_fx.txt" || { echo "FAIL: missing RED evidence"; exit 1; }
test -f "$ROOT/reference/pcf-table.bin" || { echo "FAIL: missing pcf-table.bin (missing-is-broken)"; exit 1; }
test -f "$ROOT/reference/pcf-patterns.bin" || { echo "FAIL: missing pcf-patterns.bin (missing-is-broken)"; exit 1; }
echo "-- negative gate (no table -> pcf build fails with the #error) --"
# The table's ABSENCE is what the build script branches on, so the negative
# case is produced by POINTING IT AT A PATH THAT IS NOT THERE -- not by
# moving the repo's table away. It used to `mv` the real file aside and back,
# which MUTATES the checkout: two lanes working in one repo raced for that
# file and one of them died on "mv: cannot stat .../pcf-table.bin" (measured
# 2026-10-20, with the two audits running concurrently). Nothing in the
# checkout is touched now, so the lanes share nothing.
PCF_TABLE="$T10/absent.bin" bash "$ROOT/scripts/ri_build_host.sh" pcf >"$T10/neg.log" 2>&1 && {
  echo "FAIL: pcf build accepted a missing table"
  exit 1
}
grep -q "PCF table unverified" "$T10/neg.log" || { echo "FAIL: pcf failure is not the #error gate"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" pcf >/dev/null || { echo "FAIL: pcf rebuild after restore"; exit 1; }
echo "-- pcf goldens re-verified --"
SG10="$ROOT/tests/golden/pcf"
for v in pcf-sweep fx-delay fx-chain; do
  test -f "$SG10/$v.wav" || { echo "FAIL: missing golden pcf/$v.wav"; exit 1; }
  test -f "$SG10/$v.wav.sha256" || { echo "FAIL: missing sidecar pcf/$v.wav.sha256"; exit 1; }
done
(cd "$ROOT" && sha256sum -c tests/golden/pcf/pcf-sweep.wav.sha256 tests/golden/pcf/fx-delay.wav.sha256 tests/golden/pcf/fx-chain.wav.sha256) || { echo "FAIL: pcf golden sha256 mismatch"; exit 1; }
"$OUT/render" --pcf sweep --out "$T10/pcf-sweep.wav" >/dev/null || exit 1
"$OUT/render" --fx delay --out "$T10/fx-delay.wav" >/dev/null || exit 1
"$OUT/render" --fx chain --out "$T10/fx-chain.wav" >/dev/null || exit 1
cmp -s "$SG10/pcf-sweep.wav" "$T10/pcf-sweep.wav" || { echo "FAIL: pcf/pcf-sweep re-render differs (not deterministic)"; exit 1; }
cmp -s "$SG10/fx-delay.wav" "$T10/fx-delay.wav" || { echo "FAIL: pcf/fx-delay re-render differs (not deterministic)"; exit 1; }
cmp -s "$SG10/fx-chain.wav" "$T10/fx-chain.wav" || { echo "FAIL: pcf/fx-chain re-render differs (not deterministic)"; exit 1; }
echo "-- audibility floor (silent goldens never pin: peak>=1000, rms>=100) --"
for v in pcf-sweep fx-delay fx-chain; do
  od -An -t d2 -v -j44 "$T10/$v.wav" | awk 'BEGIN { m=0; s=0; n=0 }
    { for (i=1;i<=NF;i++) { a=$i; if (a<0) a=-a; if (a>m) m=a; s+=$i*$i; n++ } }
    END { r=sqrt(s/n); printf "pcf/%s peak=%d rms=%.0f\n", VN, m, r;
      if (m<1000 || r<100) exit 1 }' VN="$v" || { echo "FAIL: pcf/$v silent (audibility floor)"; exit 1; }
done
echo "-- FX render-diff (chain differs from dry: path live, not a rename) --"
"$OUT/render" --fx dry --out "$T10/dry.wav" >/dev/null || exit 1
if "$OUT/compare" --events-a "$SG/sched-check.events" --events-b "$SG/sched-check.events" --wav-a "$T10/dry.wav" --wav-b "$T10/fx-chain.wav" | grep -q "COMPARE: IDENTICAL"; then echo "FAIL: fx chain renders identical to dry (FX dead)"; exit 1; fi
echo "== Phase 11: mixer + RIDevice registry (Task 11, gate G11) =="
T11="$RI_TMP/run/audit11"
mkdir -p "$T11"
bash "$ROOT/scripts/ri_build_host.sh" test t1_mixer >/dev/null || { echo "FAIL: t1_mixer"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t26_gainstage >/dev/null || { echo "FAIL: t26_gainstage (TC-2.6.1)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t26_matrix >/dev/null || { echo "FAIL: t26_matrix (TC-2.6.2)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t26_meter >/dev/null || { echo "FAIL: t26_meter (TC-2.6.3)"; exit 1; }
test -f "$ROOT/docs/evidence/sequencer/fader-law.md" || { echo "FAIL: missing fader-law ledger"; exit 1; }
grep -q "P-17" "$ROOT/docs/evidence/sequencer/fader-law.md" || { echo "FAIL: ledger lacks P-17"; exit 1; }
grep -q "(v/127)" "$ROOT/docs/evidence/sequencer/fader-law.md" || { echo "FAIL: ledger lacks fader law"; exit 1; }
grep -q "P-16" "$ROOT/docs/evidence/sequencer/fader-law.md" || { echo "FAIL: ledger lacks P-16"; exit 1; }
grep -q "E0 fader law" "$ROOT/engine/dsp/params.c" || { echo "FAIL: params.c header lacks E0 fader record"; exit 1; }
test -f "$ROOT/docs/evidence/mixer/red-t1_mixer.txt" || { echo "FAIL: missing RED evidence"; exit 1; }
grep -q "FAIL" "$ROOT/docs/evidence/mixer/red-t1_mixer.txt" || { echo "FAIL: RED evidence has no FAIL lines"; exit 1; }
test -f "$ROOT/docs/evidence/mixer/engine.md" || { echo "FAIL: missing mixer engine ledger"; exit 1; }
echo "-- mixer goldens re-verified --"
SG11="$ROOT/tests/golden/mixer"
for v in mix-four mix-solo; do
  test -f "$SG11/$v.wav" || { echo "FAIL: missing golden mixer/$v.wav"; exit 1; }
  test -f "$SG11/$v.wav.sha256" || { echo "FAIL: missing sidecar mixer/$v.wav.sha256"; exit 1; }
done
(cd "$ROOT" && sha256sum -c tests/golden/mixer/mix-four.wav.sha256 tests/golden/mixer/mix-solo.wav.sha256) || { echo "FAIL: mixer golden sha256 mismatch"; exit 1; }
"$OUT/render" --mix four --out "$T11/mix-four.wav" >/dev/null || exit 1
"$OUT/render" --mix solo --out "$T11/mix-solo.wav" >/dev/null || exit 1
cmp -s "$SG11/mix-four.wav" "$T11/mix-four.wav" || { echo "FAIL: mixer/mix-four re-render differs (not deterministic)"; exit 1; }
cmp -s "$SG11/mix-solo.wav" "$T11/mix-solo.wav" || { echo "FAIL: mixer/mix-solo re-render differs (not deterministic)"; exit 1; }
echo "-- audibility floor (silent goldens never pin: peak>=1000, rms>=100) --"
for v in mix-four mix-solo; do
  od -An -t d2 -v -j44 "$T11/$v.wav" | awk 'BEGIN { m=0; s=0; n=0 }
    { for (i=1;i<=NF;i++) { a=$i; if (a<0) a=-a; if (a>m) m=a; s+=$i*$i; n++ } }
    END { r=sqrt(s/n); printf "mixer/%s peak=%d rms=%.0f\n", VN, m, r;
      if (m<1000 || r<100) exit 1 }' VN="$v" || { echo "FAIL: mixer/$v silent (audibility floor)"; exit 1; }
done
echo "-- mixer render-diff (solo differs from four: solo path live, not a rename) --"
if "$OUT/compare" --events-a "$SG/sched-check.events" --events-b "$SG/sched-check.events" --wav-a "$T11/mix-four.wav" --wav-b "$T11/mix-solo.wav" | grep -q "COMPARE: IDENTICAL"; then echo "FAIL: mixer solo renders identical to four (solo dead)"; exit 1; fi
echo "== Phase 12: GUI logic + MCC shells + panels (Task 12, gate G12) =="
bash "$ROOT/scripts/ri_build_host.sh" test t1_knob >/dev/null || { echo "FAIL: t1_knob"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t29_paneldefault >/dev/null || { echo "FAIL: t29_paneldefault (TC-2.9.2/2.9.1)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t29_chase >/dev/null || { echo "FAIL: t29_chase (TC-2.9.3)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t29_layout >/dev/null || { echo "FAIL: t29_layout (TC-2.9.1)"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t29_knobart >/dev/null || { echo "FAIL: t29_knobart (TC-2.9.2)"; exit 1; }
echo "-- GUI phases G1-G8 host tests (C1 audit wiring: t60-t73 + t75-t76) --"
for t in t60_ctlreg t61_panelgeo t62_sect303 t63_sect808 t64_sectui t65_sect909 t66_sectmix t67_sectfx t68_sectpat t69_secttr t70_keymap t71_panelui t72_livestate t73_midimap t75_skin t76_zoom; do
  bash "$ROOT/scripts/ri_build_host.sh" test $t >/dev/null || { echo "FAIL: $t (GUI phase)"; exit 1; }
done
echo "-- GUI registry single-source: legends live in ctlreg.c only (C1) --"
if grep -rn "struct RICtlDef [A-Za-z_][A-Za-z0-9_]*\[" "$ROOT/gui" "$ROOT/app" 2>/dev/null | grep -v "gui/ctlreg.c"; then echo "FAIL: RICtlDef table outside ctlreg.c"; exit 1; fi
if grep -rln "RI_SEC_NAMES" "$ROOT/gui" "$ROOT/app" "$ROOT/tests" 2>/dev/null | grep -v "gui/ctlreg.c"; then echo "FAIL: section names outside ctlreg.c"; exit 1; fi
test -f "$ROOT/docs/evidence/gui/acceptance.md" || { echo "FAIL: missing gui acceptance"; exit 1; }
grep -q -- "- \[ \]" "$ROOT/docs/evidence/gui/acceptance.md" || { echo "FAIL: acceptance has no checkable boxes"; exit 1; }
grep -q "P-18" "$ROOT/docs/evidence/gui/acceptance.md" || { echo "FAIL: acceptance lacks P-18"; exit 1; }
grep -q "TC-2.9" "$ROOT/docs/evidence/gui/acceptance.md" || { echo "FAIL: acceptance lacks TC-2.9"; exit 1; }
grep -q "TC-2.10\|TC-2.11" "$ROOT/docs/evidence/gui/acceptance.md" || { echo "FAIL: acceptance lacks TC-2.10/2.11"; exit 1; }
grep -q "ReIncarnation-101" "$ROOT/docs/evidence/gui/acceptance.md" || { echo "FAIL: acceptance lacks tutorial workflow"; exit 1; }
grep -q "Tester:" "$ROOT/docs/evidence/gui/acceptance.md" || { echo "FAIL: acceptance lacks sign-off lines"; exit 1; }
test -f "$ROOT/docs/evidence/gui/red-t1_knob.txt" || { echo "FAIL: missing RED evidence"; exit 1; }
grep -q "FAIL" "$ROOT/docs/evidence/gui/red-t1_knob.txt" || { echo "FAIL: RED evidence has no FAIL lines"; exit 1; }
echo "-- AROS-only shells guarded + out of host build --"
for f in gui/widgets/rknb.mcc.c gui/widgets/rknb.h gui/widgets/rlbl.mcc.c gui/widgets/rlbl.h gui/widgets/rstp.mcc.c gui/widgets/rstp.h gui/widgets/rfdr.mcc.c gui/widgets/rlvl.mcc.c gui/knob_blit.c app/main.c app/panel909.c app/knobproof.c app/stepproof.c gui/widgets/rsection.mcc.c gui/skin_aros.c gui/skin_aros.h app/sectproof.c app/midisend.c app/netmidi_status.c audio_io/audio_ahi_live.c audio_io/audio_ahi_live.h app/riapp.c; do
  test -f "$ROOT/$f" || { echo "FAIL: missing $f"; exit 1; }
  grep -q "#ifndef __AROS__" "$ROOT/$f" || { echo "FAIL: $f lacks __AROS__ guard"; exit 1; }
  grep -q '#error ".*AROS-only' "$ROOT/$f" || { echo "FAIL: $f lacks AROS-only #error"; exit 1; }
done
if grep -rn "widgets\|app/main\|app/panel909\|knob_blit\|app/knobproof\|app/riapp\|audio_ahi_live" "$ROOT/scripts/ri_build_host.sh" 2>/dev/null; then echo "FAIL: AROS shells leak into host build"; exit 1; fi
grep -q "Numeric → Knob" "$ROOT/gui/widgets/rknb.mcc.c" || { echo "FAIL: rknb lacks reuse note"; exit 1; }
echo "-- AROS compile of GUI TUs (compile-only, no link) --"
if [ ! -f "$VK/scripts/aros_build_env.sh" ]; then echo "FAIL: Vulkan4AROS tree (toolchain source) not found at $VK"; exit 1; fi
. "$VK/scripts/aros_build_env.sh"
export PATH="$AROS_TOOLCHAIN:$PATH"
# ABIv1 SDK: the canonical v1 SDK (src/abi/v1/sdk/Developer, the full AROS
# tree build with AHI; 2026-12-22, was the core-only build-pc tree that has no
# devices/ahi.h). Same SDK as ri_build_aros.sh.
V1SDK_ABS="$(cd "$VK/src/abi/v1/sdk/Developer/include" && pwd -P)"
if [ -d "$V1SDK_ABS" ]; then SDK="$V1SDK_ABS"; else echo "FAIL: v1 build-pc SDK absent under $VK"; exit 1; fi
CFLAGS_GUI="-std=gnu99 -O2 -Wall -Wextra -Werror -Wno-pointer-sign -mcmodel=large -mno-red-zone -mno-ms-bitfields -fno-strict-aliasing -ffixed-r12 -fno-builtin -I$ROOT -I$SDK -I$SDK/aros/posixc -I$SDK/aros/stdc"
mkdir -p "$OUT/aros"
x86_64-aros-gcc $CFLAGS_GUI -c "$ROOT/gui/knob_logic.c" -o "$OUT/aros/knob_logic_aros.o" || { echo "FAIL: knob_logic.c AROS compile"; exit 1; }
x86_64-aros-gcc $CFLAGS_GUI -c "$ROOT/gui/panels.c" -o "$OUT/aros/panels_aros.o" || { echo "FAIL: panels.c AROS compile"; exit 1; }
x86_64-aros-gcc $CFLAGS_GUI -c "$ROOT/gui/knob_art.c" -o "$OUT/aros/knob_art_aros.o" || { echo "FAIL: knob_art.c AROS compile"; exit 1; }
for w in rknb rfdr rstp rlvl; do
  x86_64-aros-gcc $CFLAGS_GUI -c "$ROOT/gui/widgets/$w.mcc.c" -o "$OUT/aros/$w.o" || { echo "FAIL: $w.mcc.c AROS compile"; exit 1; }
done
x86_64-aros-gcc $CFLAGS_GUI -c "$ROOT/app/main.c" -o "$OUT/aros/app_main_aros.o" || { echo "FAIL: app/main.c AROS compile"; exit 1; }
x86_64-aros-gcc $CFLAGS_GUI -c "$ROOT/app/panel909.c" -o "$OUT/aros/app_panel909_aros.o" || { echo "FAIL: app/panel909.c AROS compile"; exit 1; }
x86_64-aros-gcc $CFLAGS_GUI -c "$ROOT/gui/knob_blit.c" -o "$OUT/aros/knob_blit_aros.o" || { echo "FAIL: gui/knob_blit.c AROS compile"; exit 1; }
x86_64-aros-gcc $CFLAGS_GUI -c "$ROOT/app/knobproof.c" -o "$OUT/aros/app_knobproof_aros.o" || { echo "FAIL: app/knobproof.c AROS compile"; exit 1; }
echo "-- AROS RISECT/MIDISEND link (all GUI TUs incl. G8 skins, C1) --"
bash "$ROOT/scripts/ri_build_aros.sh" sections >/dev/null || { echo "FAIL: AROS sections link (GUI TUs)"; exit 1; }
echo "-- AROS RIAPP link (G9 live shell: session + control + AHI task) --"
RIAPP_BUILD_LOG="$(bash "$ROOT/scripts/ri_build_aros.sh" riapp)" || { echo "$RIAPP_BUILD_LOG" | grep FAIL; echo "FAIL: AROS RIAPP link"; exit 1; }
# Object-level mixed-build gate (review 2026-10-05): the build reads each
# object's recorded flags back (-frecord-gcc-switches); the text gates above
# only prove what the script says.
echo "$RIAPP_BUILD_LOG" | grep -q '^AROS RIAPP MIXED VERIFIED: [1-9][0-9]* engine objects at -O2, [1-9][0-9]* app/GUI objects at -O0' || { echo "FAIL: RIAPP objects not verified as the mixed build"; exit 1; }
echo "$RIAPP_BUILD_LOG" | grep '^AROS RIAPP MIXED VERIFIED'
# Stack gate (2026-12-23): the deepest call chain of each RIAPP task must fit its
# fixed stack, read from the objects just built. 40960 is what AROS gives a program
# started from a Shell. The task sizes are read from the source; a task this list
# does not know fails the count. rbng_cprg_line is called only by tools and tests.
RI_STACK="$HOME/.agents/skills/aros-architecture/aros_stack.py"
test -f "$RI_STACK" || { echo "FAIL: $RI_STACK missing (run Vulkan4AROS tools/archguard/install.sh)"; exit 1; }
test "$(grep -rh --include=*.c 'NP_StackSize' "$ROOT/app" "$ROOT/audio_io" "$ROOT/platform" "$ROOT/midi_io" | wc -l)" = 3 || { echo "FAIL: the number of tasks with their own stack changed; update the stack gate's --root list"; exit 1; }
S_LIVE="$(sed -n 's/.*NP_StackSize, *\([0-9]*\).*/\1/p' "$ROOT/audio_io/audio_ahi_live.c")"
S_BRIDGE="$(sed -n 's/^#define BRIDGE_STACK \([0-9]*\)u*.*/\1/p' "$ROOT/platform/aros/midi_camd.c")"
grep -rq 'rbng_cprg_line(' "$ROOT/app" "$ROOT/gui" "$ROOT/engine" "$ROOT/platform" && { echo "FAIL: RIAPP now calls rbng_cprg_line (53 KB of stack); drop it from --unused"; exit 1; }
STACK_LOG="$(python3 -I "$RI_STACK" "$RI_TMP/aros/riapp" --limit 40960 --root "live_task=$S_LIVE" --root "bridge_task=$S_BRIDGE" --root "sender_task=$S_BRIDGE" --unused rbng_cprg_line)" || { echo "$STACK_LOG" | grep -v '^\[OK\]'; echo "FAIL: a RIAPP task does not fit its stack"; exit 1; }
echo "$STACK_LOG" | sed -n 's/^\[OK\] STACK-CHAIN \([^>]*bytes\).*/-- stack: \1 --/p'
# Every RIAPP log format ends in \n (2026-10-05): five rlog calls without
# one ran the stg/dstg/vcount tables together into a single unreadable line.
RLOG_NONL="$(python3 - "$ROOT/app/riapp.c" <<'PYEOF'
import re, sys
s = open(sys.argv[1]).read()
for m in re.finditer(r'\brlog\(\s*((?:"(?:[^"\\]|\\.)*"\s*)+)', s):
    lit = ''.join(re.findall(r'"((?:[^"\\]|\\.)*)"', m.group(1)))
    if not lit.endswith('\\n'):
        print(s[:m.start()].count('\n') + 1)
PYEOF
)"
test -z "$RLOG_NONL" || { echo "FAIL: rlog format without trailing \\n at app/riapp.c line(s): $RLOG_NONL"; exit 1; }
echo "-- RIAPP log lines: every rlog format ends in a newline --"
echo "== Phase 13: formats full + MIDI + automation + ARexx + datatypes + fuzz (Task 13, gate G13) =="
T13="$RI_TMP/run/audit13"
mkdir -p "$T13/c1" "$T13/c2" "$T13/rs" "$T13/regen"
bash "$ROOT/scripts/ri_build_host.sh" test t1_formats >/dev/null || { echo "FAIL: t1_formats"; exit 1; }
bash "$ROOT/scripts/ri_build_host.sh" test t30_modpack >/dev/null || { echo "FAIL: t30_modpack (TC-2.12.1/2.12.5)"; exit 1; }
for f in rbng rbnm-full midi arexx automation datatypes fuzz green-defects; do
  test -f "$ROOT/docs/evidence/formats/$f.md" || { echo "FAIL: missing formats ledger $f.md"; exit 1; }
done
test -f "$ROOT/docs/evidence/formats/red-t1_formats.txt" || { echo "FAIL: missing RED evidence"; exit 1; }
grep -q "FAIL\|fatal error" "$ROOT/docs/evidence/formats/red-t1_formats.txt" || { echo "FAIL: RED evidence shows no failure"; exit 1; }
grep -q "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" "$ROOT/tests/unit/t1_formats.c" || { echo "FAIL: abc vector ungated"; exit 1; }
echo "-- v1.1 bank golden + fuzz seeds --"
test -f "$ROOT/tests/golden/formats/bank-v11.rbng" || { echo "FAIL: missing bank-v11 golden"; exit 1; }
test -f "$ROOT/tests/golden/formats/bank-v11.rbng.sha256" || { echo "FAIL: missing bank-v11 sidecar"; exit 1; }
(cd "$ROOT" && sha256sum -c tests/golden/formats/bank-v11.rbng.sha256) || { echo "FAIL: bank-v11 sha256 mismatch"; exit 1; }
echo "-- corpus determinism (regenerate + cmp) --"
gcc $CFLAGS -o "$OUT/mksong" "$ROOT/tools/mksong.c" "$OUT"/*.o -lpng || { echo "FAIL: mksong build"; exit 1; }
"$OUT/mksong" "$T13/regen" >/dev/null || exit 1
for k in 01 02 03 04 05 06 07 08 09 10; do
  test -f "$ROOT/tests/golden/songs/corpus/s$k.rbng" || { echo "FAIL: missing corpus s$k.rbng"; exit 1; }
  cmp -s "$ROOT/tests/golden/songs/corpus/s$k.rbng" "$T13/regen/s$k.rbng" || { echo "FAIL: corpus s$k not deterministically generated"; exit 1; }
  "$OUT/inspect" --rbng "$ROOT/tests/golden/songs/corpus/s$k.rbng" | grep -q "RBNG OK" || { echo "FAIL: corpus s$k rejected"; exit 1; }
done
for k in 11 12; do
  test -f "$ROOT/tests/golden/songs/corpus/s$k-bank.rbng" || { echo "FAIL: missing bank seed s$k"; exit 1; }
  "$OUT/inspect" --rbng "$ROOT/tests/golden/songs/corpus/s$k-bank.rbng" | grep -q "RBNG OK" || { echo "FAIL: bank seed s$k rejected"; exit 1; }
done
echo "-- corpus double-render md5-identical --"
for k in 01 02 03 04 05 06 07 08 09 10; do
  "$OUT/render" --rbngsong "$ROOT/tests/golden/songs/corpus/s$k.rbng" --out "$T13/c1/s$k.wav" --dump-events "$T13/c1/s$k.events" >/dev/null || exit 1
  "$OUT/render" --rbngsong "$ROOT/tests/golden/songs/corpus/s$k.rbng" --out "$T13/c2/s$k.wav" --dump-events "$T13/c2/s$k.events" >/dev/null || exit 1
  cmp -s "$T13/c1/s$k.wav" "$T13/c2/s$k.wav" || { echo "FAIL: corpus s$k render not deterministic"; exit 1; }
  cmp -s "$T13/c1/s$k.events" "$T13/c2/s$k.events" || { echo "FAIL: corpus s$k events not deterministic"; exit 1; }
  "$OUT/mksong" --resave "$ROOT/tests/golden/songs/corpus/s$k.rbng" "$T13/rs/s$k.rbng" >/dev/null || exit 1
  cmp -s "$ROOT/tests/golden/songs/corpus/s$k.rbng" "$T13/rs/s$k.rbng" || { echo "FAIL: corpus s$k serialize-parse-serialize differs"; exit 1; }
done
echo "-- songs & playlists: demo songs compile byte-identically and play clean --"
gcc $CFLAGS -o "$OUT/rbsc" "$ROOT/tools/rbsc.c" "$OUT"/*.o -lm -lpng -pthread || { echo "FAIL: rbsc build"; exit 1; }
gcc $CFLAGS -o "$OUT/songplay" "$ROOT/tools/songplay.c" "$OUT"/*.o -lm -lpng -pthread || { echo "FAIL: songplay build"; exit 1; }
mkdir -p "$T13/songs"
for f in "$ROOT"/songs/demo/*.rbs; do
  b=$(basename "$f" .rbs)
  "$OUT/rbsc" "$f" "$T13/songs/$b.rbng" >/dev/null || { echo "FAIL: song $b does not compile"; exit 1; }
  cmp -s "$T13/songs/$b.rbng" "$ROOT/songs/demo/$b.rbng" || { echo "FAIL: songs/demo/$b.rbng is not what $b.rbs compiles to"; exit 1; }
  (cd "$ROOT" && "$OUT/songplay" "songs/demo/$b.rbng" "$T13/songs/$b.wav") | grep -q "clipped 0, xruns 0" || { echo "FAIL: song $b clips or xruns"; exit 1; }
done
"$OUT/songplay" --playlist "$ROOT/songs/demo/demos.rbpl" >/dev/null || { echo "FAIL: demo playlist entry missing or invalid"; exit 1; }
echo "-- audibility floor on corpus renders (peak>=1000, rms>=100) --"
for k in 01 02 03 04 05 06 07 08 09 10; do
  od -An -t d2 -v -j44 "$T13/c1/s$k.wav" | awk 'BEGIN { m=0; s=0; n=0 }
    { for (i=1;i<=NF;i++) { a=$i; if (a<0) a=-a; if (a>m) m=a; s+=$i*$i; n++ } }
    END { r=sqrt(s/n); printf "corpus/s%s peak=%d rms=%.0f\n", VN, m, r;
      if (m<1000 || r<100) exit 1 }' VN="$k" || { echo "FAIL: corpus s$k silent (audibility floor)"; exit 1; }
done
echo "-- MODR warn prompt + CPRG hook live --"
"$OUT/render" --rbngsong "$ROOT/tests/golden/songs/corpus/s10.rbng" --out "$T13/modr.wav" >"$T13/modr.log" 2>&1 || exit 1
grep -q "MODR: mod 'acid-01'" "$T13/modr.log" || { echo "FAIL: MODR warn prompt missing"; exit 1; }
grep -q "CPRG:" "$T13/modr.log" || { echo "FAIL: CPRG hook silent"; exit 1; }
echo "-- WAV headers (sox --i when present, else inspect --wav) --"
if command -v sox >/dev/null 2>&1; then
  sox --i "$T13/c1/s01.wav" | grep -q "48000" || { echo "FAIL: sox rate check"; exit 1; }
else
  for k in 01 02 03 04 05 06 07 08 09 10; do
    "$OUT/inspect" --wav "$T13/c1/s$k.wav" | grep -q "WAV OK" || { echo "FAIL: corpus s$k WAV header"; exit 1; }
  done
fi
echo "-- RBNM-full: reserialize byte-identical + CPRG fallback --"
"$OUT/inspect" --rbnm "$ROOT/reference/packs/classic-01/pack.rbnm" | grep -q "RBNM OK" || { echo "FAIL: pack rejected after full"; exit 1; }
"$OUT/inspect" --rbnm-reserialize "$ROOT/reference/packs/classic-01/pack.rbnm" "$T13/pack2.rbnm" | grep -q "RESERIALIZED" || exit 1
cmp -s "$ROOT/reference/packs/classic-01/pack.rbnm" "$T13/pack2.rbnm" || { echo "FAIL: pack reserialize differs (unknown/CPRG bytes lost)"; exit 1; }
echo "-- fuzz 500/500 no-crash --"
bash "$ROOT/scripts/ri_fuzz.sh" 500 | tail -2
echo "-- AROS-only backends guarded + out of host build --"
for f in midi_io/camd_backend.c project/datatypes/rbng.datatype.c project/datatypes/rbnm.datatype.c; do
  test -f "$ROOT/$f" || { echo "FAIL: missing $f"; exit 1; }
  grep -q "#ifndef __AROS__" "$ROOT/$f" || { echo "FAIL: $f lacks __AROS__ guard"; exit 1; }
  grep -q '#error ".*AROS-only' "$ROOT/$f" || { echo "FAIL: $f lacks AROS-only #error"; exit 1; }
done
if grep -rn "camd_backend\|datatypes" "$ROOT/scripts/ri_build_host.sh" 2>/dev/null; then echo "FAIL: AROS backends leak into host build"; exit 1; fi
echo "-- AROS compile of format/MIDI TUs (compile-only, no link) --"
if [ ! -f "$VK/scripts/aros_build_env.sh" ]; then echo "FAIL: Vulkan4AROS tree (toolchain source) not found at $VK"; exit 1; fi
. "$VK/scripts/aros_build_env.sh"
export PATH="$AROS_TOOLCHAIN:$PATH"
SDK="$AROS_SDK_INCLUDE"
CFLAGS_FMT="-std=gnu99 -O2 -Wall -Wextra -Werror -Wno-pointer-sign -mcmodel=large -mno-red-zone -mno-ms-bitfields -fno-strict-aliasing -ffixed-r12 -fno-builtin -I$ROOT -I$SDK -I$SDK/aros/posixc -I$SDK/aros/stdc"
for tu in project/sha256.c project/rbng.c project/arexx.c project/undo.c midi_io/midi.c midi_io/camd_backend.c project/datatypes/rbng.datatype.c project/datatypes/rbnm.datatype.c; do
  bn=$(basename "$tu" .c)
  x86_64-aros-gcc $CFLAGS_FMT -c "$ROOT/$tu" -o "$OUT/aros/${bn}_aros.o" || { echo "FAIL: $tu AROS compile"; exit 1; }
done
echo "== Phase 14: REL soak/docs/installer/beta-exit (Task 14, gate G14) =="
T14="$RI_TMP/run/audit14"
mkdir -p "$T14"
bash "$ROOT/scripts/ri_build_host.sh" test t1_rel >"$T14/rel.log" 2>&1 || { echo "FAIL: t1_rel"; exit 1; }
grep -q "PASS rel" "$T14/rel.log" || { echo "FAIL: t1_rel no PASS"; exit 1; }
grep -q "RENDERED-DE: Abspielen" "$T14/rel.log" || { echo "FAIL: DE proof string not rendered"; exit 1; }
echo "-- bench worst-case (short: 4500 blocks = 6 s audio) --"
gcc $CFLAGS -o "$OUT/bench" "$ROOT/tools/bench.c" "$OUT"/*.o -lm -lpng || { echo "FAIL: bench build"; exit 1; }
"$OUT/bench" 4500 >"$T14/bench.log" 2>&1 || { echo "FAIL: bench run"; exit 1; }
grep -q "DETERMINISTIC" "$T14/bench.log" || { echo "FAIL: bench nondeterministic"; exit 1; }
grep -q "BENCH OK" "$T14/bench.log" || { echo "FAIL: bench no OK"; exit 1; }
echo "-- short soak (30 s, switching under load) --"
RI_SOAK_BENCH_BLOCKS=4500 bash "$ROOT/scripts/ri_soak.sh" 30 "$T14/soak" >"$T14/soak-tail.log" 2>&1 || { echo "FAIL: soak 30s"; exit 1; }
grep -q "SOAK PASS" "$T14/soak/SOAK.log" || { echo "FAIL: soak no PASS"; exit 1; }
grep -q "underruns=0" "$T14/soak/SOAK.log" || { echo "FAIL: soak underruns"; exit 1; }
echo "-- AmigaGuide: every control row present --"
test -f "$ROOT/docs/ReIncarnation.guide" || { echo "FAIL: missing manual"; exit 1; }
for row in "303A cutoff" "303A reso" "303A envmod" "303A decay" "303A accent" "303A volume" \
  "303B cutoff" "303B reso" "303B envmod" "303B decay" "303B accent" "303B volume" \
  "808 level" "808 tune" "808 decay" "808 snappy" "808 tone" "808 accent" \
  "909 tune" "909 level" "909 decay" "909 flamres" \
  "Levi cutoff" "Levi reso" "Levi mode" "Levi ratio" \
  "mixer bus1" "mixer bus2" "mixer bus3" "mixer bus4" "mixer master" "mixer send1" \
  "transport play" "transport stop" "transport tempo" "transport pattern" "transport shuffle"; do
  grep -q "$row" "$ROOT/docs/ReIncarnation.guide" || { echo "FAIL: guide lacks: $row"; exit 1; }
done
for cmd in OPENSONG PLAY STOP EXPORTWAV SETRPPARAM; do
  grep -q "$cmd" "$ROOT/docs/ReIncarnation.guide" || { echo "FAIL: guide lacks ARexx $cmd"; exit 1; }
done
echo "-- autodocs: exact signatures shipped --"
for d in audio mixer midi arexx formats dsp seq fx gui; do
  test -f "$ROOT/docs/autodoc/$d.doc" || { echo "FAIL: missing autodoc $d.doc"; exit 1; }
done
check_sig() { # $1=header-rel $2=doc-rel $3=signature-literal
  grep -qF "$3" "$ROOT/$1" || { echo "FAIL: $1 lacks: $3"; exit 1; }
  grep -qF "$3" "$ROOT/$2" || { echo "FAIL: $2 lacks: $3"; exit 1; }
}
check_sig audio_io/audio.h docs/autodoc/audio.doc "struct AudioObject *AuCreateObject(struct Library *AudioBase, struct TagItem *tags)"
check_sig audio_io/audio.h docs/autodoc/audio.doc "uint32_t AuAddSource(struct AudioObject *ao, struct TagItem *tags)"
check_sig audio_io/audio.h docs/autodoc/audio.doc "uint32_t AuAddBus(struct AudioObject *ao, const char *name, struct TagItem *tags)"
check_sig audio_io/audio.h docs/autodoc/audio.doc "int AuConnect(struct AudioObject *ao, uint32_t src, uint32_t bus)"
check_sig audio_io/audio.h docs/autodoc/audio.doc "int AuStart(struct AudioObject *ao)"
check_sig audio_io/audio.h docs/autodoc/audio.doc "void AuStop(struct AudioObject *ao)"
check_sig audio_io/audio.h docs/autodoc/audio.doc "uint32_t AuQueryAttr(struct AudioObject *ao, uint32_t attr)"
check_sig audio_io/audio.h docs/autodoc/audio.doc "int AuRenderToFile(struct AudioObject *ao, const char *path, uint32_t ms)"
check_sig engine/mixer/mixer.h docs/autodoc/mixer.doc "void ri_mix_init(struct RiMixer *m, float sr)"
check_sig engine/mixer/mixer.h docs/autodoc/mixer.doc "int ri_mix_set_fader(struct RiMixer *m, uint32_t bus, uint8_t v)"
check_sig engine/mixer/mixer.h docs/autodoc/mixer.doc "void ri_mix_render(struct RiMixer *m, const float *bus_in[RI_MIX_NBUS],"
check_sig engine/mixer/mixer.h docs/autodoc/mixer.doc "float *out, float *send_out, uint32_t n)"
check_sig engine/framework/ridevice.h docs/autodoc/mixer.doc "void ri_devices_init(void)"
check_sig engine/framework/ridevice.h docs/autodoc/mixer.doc "struct RIDevice *ri_device_get(uint32_t index)"
check_sig engine/framework/ridevice.h docs/autodoc/mixer.doc "uint32_t ri_device_count(void)"
check_sig midi_io/midi.h docs/autodoc/midi.doc "int32_t midi_cc_lookup(const struct RIMidiLearn *m, uint32_t cc)"
check_sig midi_io/midi.h docs/autodoc/midi.doc "int midi_mmc_cmd(const void *buf, uint32_t n)"
check_sig project/arexx.h docs/autodoc/arexx.doc "int arexx_parse(const char *line, struct RIArexxCmd *cmd)"
check_sig project/arexx_dispatch.h docs/autodoc/arexx.doc "void arexx_dispatch(const struct RIArexxCmd *cmd, struct RIArexxReply *rep, const struct RIArexxEffects *fx)"
check_sig project/rbng.h docs/autodoc/formats.doc "int rbng_read_song(const char *path, struct RISong *s, char *err,"
check_sig project/rbnm.h docs/autodoc/formats.doc "int rbnm_reserialize(const char *src, const char *dst, char *err,"
check_sig project/undo.h docs/autodoc/formats.doc "int ri_undo_commit(struct RIUndo *u, uint32_t ctl, uint8_t val)"
check_sig gui/panels.h docs/autodoc/gui.doc "unsigned int ri_panel_count(void)"
check_sig gui/catalog.h docs/autodoc/gui.doc 'const char *ri_catalog_get(const char *locale, const char *msgid)'
check_sig engine/dsp/rb303.h docs/autodoc/dsp.doc "void rb303_render(struct RB303Voice *v, float *out, uint32_t n, float sr)"
check_sig engine/dsp/rb808.h docs/autodoc/dsp.doc "void rb808_render_mix(struct RB808Set *s, float *out, uint32_t n, float sr)"
check_sig engine/dsp/rb909.h docs/autodoc/dsp.doc "void rb909_trigger(struct RB909Set *s, uint32_t voice, uint32_t accent,"
check_sig engine/dsp/rb909.h docs/autodoc/dsp.doc "uint8_t tune, int32_t flam_delay_smp)"
check_sig engine/fx/pcf.h docs/autodoc/fx.doc "void pcf_render(struct PCF *p, const float *in, float *out, uint32_t n"
check_sig engine/fx/fx.h docs/autodoc/fx.doc "void RiFXRender(struct RIFX *x, float *in, float *out, uint32_t frames,"
check_sig engine/fx/fx.h docs/autodoc/fx.doc "float sr, float bpm)"
check_sig gui/knob_logic.h docs/autodoc/gui.doc "double ri_knob_drag_to_value(double start, double dx_px, double dy_px,"
check_sig gui/knob_logic.h docs/autodoc/gui.doc "void ri_knob_clamp_acc(double start, double *adx, double *ady, int fine)"
echo "-- catalogs: EN + DE proof in source AND table --"
test -f "$ROOT/locale/ReIncarnation.cd" || { echo "FAIL: missing .cd"; exit 1; }
test -f "$ROOT/locale/en.ct" || { echo "FAIL: missing en.ct"; exit 1; }
test -f "$ROOT/locale/de.ct" || { echo "FAIL: missing de.ct"; exit 1; }
grep -q "Abspielen" "$ROOT/locale/de.ct" || { echo "FAIL: de.ct lacks proof string"; exit 1; }
grep -q "Abspielen" "$ROOT/gui/catalog.c" || { echo "FAIL: catalog.c lacks proof string"; exit 1; }
echo "-- installer + icons as files --"
test -f "$ROOT/Install/ReIncarnation-Install" || { echo "FAIL: missing installer"; exit 1; }
grep -q "PROGDIR:ReIncarnation" "$ROOT/Install/ReIncarnation-Install" || { echo "FAIL: installer lacks program stanza"; exit 1; }
test -f "$ROOT/Install/icons/tool.png" || { echo "FAIL: missing tool icon"; exit 1; }
test -f "$ROOT/Install/icons/drawer.png" || { echo "FAIL: missing drawer icon"; exit 1; }
echo "-- Task-13 deferred wiring now owned --"
test -f "$ROOT/project/arexx_aros.c" || { echo "FAIL: missing arexx_aros.c"; exit 1; }
grep -q "#ifndef __AROS__" "$ROOT/project/arexx_aros.c" || { echo "FAIL: arexx_aros lacks guard"; exit 1; }
grep -q "ri_camd_open" "$ROOT/midi_io/camd_backend.c" || { echo "FAIL: CAMD open unwired"; exit 1; }
grep -q "ri_camd_close" "$ROOT/midi_io/camd_backend.c" || { echo "FAIL: CAMD close unwired"; exit 1; }
grep -q "ri_rbng_datatype_reg" "$ROOT/project/datatypes/rbng.datatype.c" || { echo "FAIL: RBNG reg missing"; exit 1; }
grep -q "ri_rbnm_datatype_reg" "$ROOT/project/datatypes/rbnm.datatype.c" || { echo "FAIL: RBNM reg missing"; exit 1; }
if grep -rn "arexx_aros\|camd_backend\|datatypes" "$ROOT/scripts/ri_build_host.sh" 2>/dev/null; then echo "FAIL: AROS shells leak into host build"; exit 1; fi
echo "-- AROS compile of new AROS-side code (compile-only, no link) --"
if [ ! -f "$VK/scripts/aros_build_env.sh" ]; then echo "FAIL: Vulkan4AROS tree (toolchain source) not found at $VK"; exit 1; fi
. "$VK/scripts/aros_build_env.sh"
export PATH="$AROS_TOOLCHAIN:$PATH"
SDK="$AROS_SDK_INCLUDE"
CFLAGS_REL="-std=gnu99 -O2 -Wall -Wextra -Werror -Wno-pointer-sign -mcmodel=large -mno-red-zone -mno-ms-bitfields -fno-strict-aliasing -ffixed-r12 -fno-builtin -I$ROOT -I$SDK -I$SDK/aros/posixc -I$SDK/aros/stdc"
for tu in project/arexx_aros.c midi_io/camd_backend.c project/datatypes/rbng.datatype.c project/datatypes/rbnm.datatype.c gui/catalog.c project/arexx_dispatch.c engine/seq/songtrack.c engine/seq/player.c engine/seq/autolane.c app/netmidi_status.c; do
  bn=$(basename "$tu" .c)
  x86_64-aros-gcc $CFLAGS_REL -c "$ROOT/$tu" -o "$OUT/aros/${bn}_rel_aros.o" || { echo "FAIL: $tu AROS compile"; exit 1; }
done
echo "-- beta-exit record + repo hygiene --"
test -f "$ROOT/docs/evidence/formats/beta-exit.md" || { echo "FAIL: missing beta-exit.md"; exit 1; }
grep -q "DEFERRED" "$ROOT/docs/evidence/formats/beta-exit.md" || { echo "FAIL: beta-exit has no DEFERRED rows"; exit 1; }
grep -q "No beta ran" "$ROOT/docs/evidence/formats/beta-exit.md" || { echo "FAIL: beta-exit claims a beta"; exit 1; }
for f in ri_audit.sh ri_build_aros.sh ri_build_host.sh ri_fuzz.sh ri_soak.sh lane_proof.sh ri_abi_check.sh; do
  test -f "$ROOT/scripts/$f" || { echo "FAIL: missing scripts/$f"; exit 1; }
done
# An ALLOWLIST, not a bare count (2026-10-05). The count was "exactly 5", which
# made adding the v11 lane script -- the owner's explicit direction, and the fix
# for a build script living outside the repo -- look like a hygiene violation. A
# count cannot say WHICH files belong; an allowlist can, and adding one is then a
# deliberate act rather than an arithmetic accident.
# lane_proof.sh (2026-10-12) is on this list for the same reason ri_build_v11.sh
# is: a script that runs the proof from OUTSIDE the repo is how the wrong
# binary or the wrong ABI gets deployed, and that has happened three times. It
# lives here so its argument shapes are reviewable next to the build scripts
# whose shapes it depends on -- which it got wrong twice before getting right.
# lane_evlog.py (2026-10-15) joins for the same reason: it reads the lane event
# log and names what the log cannot explain. Six "looks live but isn't" faults
# this session were each found by ear and each cost an ear-proof cycle; two of
# them were lost to a symptom assembled from evidence that never overlapped.
# A tool that can find that class of mistake belongs where its argument shapes
# are reviewable, next to lane_proof.sh which produces the log it reads.
# dos.library Seek() constants gate (2026-10-18, review 5). The SDK has TWO
# vocabularies: dos/dos.h defines OFFSET_BEGINNING/CURRENT/END as -1/0/1,
# while SEEK_SET/CUR/END (aros/types/seek.h) are the *stdio* names and
# values 0/1/2. They are not interchangeable, and not even in the same
# direction: SEEK_CUR (1) means end-of-file to dos.library and SEEK_END (2)
# is not a valid mode at all. A `Seek(fh, 0, SEEK_SET)` is therefore
# "zero bytes from the current position" -- it appends, silently. That cost a
# real bug here (a lock file growing 8 bytes per refresh while its timestamp
# stood still), and it was first written up as "AROS does not reposition a
# buffered handle", which was wrong: the caller mixed up constants.
#
# The rule this enforces: in a file that calls dos.library Seek(), the mode
# argument is spelled OFFSET_BEGINNING/OFFSET_CURRENT/OFFSET_END.
# Comments are stripped first: the comment in fs_aros.c that explains this
# very bug has to be able to NAME the constants it is warning about.
_seekfiles=$(grep -rln "Seek(" "$ROOT/platform/aros" "$ROOT/app" 2>/dev/null || true)
for _f in $_seekfiles; do
  _hits=$(awk '
    /\/\*/ { inc = 1 }
    {
      line = $0
      sub(/\/\/.*$/, "", line)
      if (inc == 0 && line ~ /(^|[^A-Za-z_])SEEK_(SET|CUR|END)([^A-Za-z_]|$)/)
        print NR ": " line
      if (index($0, "*/") > 0) inc = 0
    }' "$_f")
  if [ -n "$_hits" ]; then
    echo "FAIL: ${_f#$ROOT/} uses SEEK_SET/SEEK_CUR/SEEK_END in dos.library Seek()."
    echo "      dos.library wants OFFSET_BEGINNING (-1), OFFSET_CURRENT (0), OFFSET_END (1);"
    echo "      the SEEK_* names are stdio's (0/1/2) and mean something else here."
    echo "$_hits" | head -n 3 | sed 's/^/      /'
    exit 1
  fi
done

# Instance-claim modal gate (2026-10-18, review 2). A requester or a file
# picker BLOCKS the main loop, so the claim's stamp stops refreshing while
# the instance is healthy -- and without the modal marker a second start
# would take over a live instance after RI_CLAIM_TAKEOVER_SEC, leaving two
# writers on ENVARC. The marker is only as good as its coverage, and this is
# the coverage: every blocking UI CALL in app/ must sit within a few lines
# after instance_claim_modal(1). It fails the moment a new requester is
# added without one, which is the point -- the alternative is a guard that
# rots silently the first time somebody adds a dialog.
#
# Ignores comments (which name these functions in prose) and the allocation
# call AllocAslRequestTags, which is not the blocking one.
_misses=0
_bushold=0
_n=0
while IFS= read -r _line; do
  _n=$((_n + 1))
  case "$_line" in
    *"claim: busy at"*) _bushold=1 ;;
    *"if (rack_classes_make"*) _bushold=0 ;;
  esac
  _code=$(printf '%s' "$_line" | sed -e 's,^[ \t]*,,' -e 's,//.*$,,' -e 's,/\*.*$,,')
  case "$_code" in
    ""|\**) : ;;                      # blank or still a comment
    *EasyRequestArgs*|*AslRequest*)
      # Free/Alloc variants are not the blocking call.
      case "$_code" in
        *FreeAslRequest*|*AllocAslRequest*) continue ;;
      esac
      if [ "$_bushold" = 1 ]; then continue; fi   # the refusal box: we hold nothing
      _marked=0
      _k=$((_n - 1))
      while [ "$_k" -gt 0 ] && [ $((_n - _k)) -le 4 ]; do
        case "$(sed -n "${_k}p" "$ROOT/app/riapp.c")" in
          *instance_claim_modal*) _marked=1; break ;;
        esac
        _k=$((_k - 1))
      done
      if [ "$_marked" = 0 ]; then
        echo "FAIL: blocking UI call in app/ without a claim modal marker (line $_n):"
        echo "      $_line"
        _misses=1
      fi ;;
  esac
done < "$ROOT/app/riapp.c"
if [ "$_misses" = 1 ]; then exit 1; fi

# ri_abi_check.sh (2026-12-22) joins as the exact ABIv1 check that replaced the
# `mov %rax,%r12` count; ri_build_aros.sh, lane_proof.sh and this audit all call
# it, so the rule lives in one place.
RI_SCRIPTS_OK="ri_audit.sh ri_build_aros.sh ri_build_host.sh ri_build_v11.sh ri_fuzz.sh ri_soak.sh lane_proof.sh lane_evlog.py ri_abi_check.sh"
for f in $(ls "$ROOT/scripts"); do
  case " $RI_SCRIPTS_OK " in *" $f "*) ;; *) echo "FAIL: scripts/$f is not on the shared-script allowlist (${RI_SCRIPTS_OK})"; exit 1 ;; esac
done
for f in $RI_SCRIPTS_OK; do
  test -f "$ROOT/scripts/$f" || { echo "FAIL: missing scripts/$f (on the allowlist)"; exit 1; }
done
test -x "$ROOT/scripts/ri_build_v11.sh" || { echo "FAIL: scripts/ri_build_v11.sh is not executable"; exit 1; }
if git -C "$ROOT" status --porcelain | grep -E "\.o$|\.library$"; then echo "FAIL: build artifacts in tree"; exit 1; fi
if grep -rnw "TODO\|TBD\|FIXME" "$ROOT/docs/ReIncarnation.guide" "$ROOT/docs/autodoc" "$ROOT/locale" "$ROOT/Install" 2>/dev/null; then echo "FAIL: placeholder in REL docs"; exit 1; fi
echo "-- clean-room: no maker or product marks in panel strings (Leviasynth fidelity P1) --"
# The Levi panel follows the hardware arrangement (owner 2026-09-30) but
# never its trade dress: no maker logo/name, product wordmark or keybed
# trade mark in any drawn or registered string (spec §1; plan
# docs/superpowers/plans/2026-09-30-leviasynth-fidelity-plan.md §2).
if grep -rnE '"[^"]*(LEVIASYNTH|Leviasynth|ASHUN|Ashun|POLYTOUCH|Polytouch|\bASM\b)[^"]*"' \
  "$ROOT/gui" "$ROOT/app" "$ROOT/skins" --include="*.c" --include="*.h" --include="*.manifest" 2>/dev/null; then
  echo "FAIL: maker/product mark in a panel string"; exit 1; fi
echo "-- portability T10: confinement gates (PAL draws the line) --"
# AROS system includes live only in AROS shells (explicit list) — never in
# the portable core, the PAL, the host backends, the draw layer, app/core,
# tools, or the shared formats (arexx_aros + datatypes are AROS-only by design).
if grep -rn "#include <exec/\|#include <dos/\|#include <proto/\|#include <intuition/\|#include <graphics/\|#include <libraries/\|#include <devices/\|#include <datatypes/\|#include <midi/\|#include <utility/\|#include <clib/" \
  "$ROOT/engine" "$ROOT/platform/pal" "$ROOT/platform/host" "$ROOT/gui/draw" "$ROOT/app/core" "$ROOT/tools" \
  --include="*.c" --include="*.h" --include="*.inc" 2>/dev/null; then echo "FAIL: AROS include in portable code"; exit 1; fi
if grep -rn "#include <exec/\|#include <dos/\|#include <proto/\|#include <intuition/\|#include <graphics/\|#include <libraries/\|#include <devices/\|#include <datatypes/\|#include <midi/\|#include <utility/\|#include <clib/" \
  "$ROOT/project" "$ROOT/midi_io" --include="*.c" --include="*.h" 2>/dev/null \
  | grep -v "project/arexx_aros.c\|project/datatypes/\|midi_io/camd_backend.c"; then echo "FAIL: AROS include outside AROS shells"; exit 1; fi
# Drawing calls live only in AROS shells (backend replay + legacy widgets) —
# never in portable code. (audio.h's dual-target ifdef + host TagItem shim
# is the documented pattern, not a violation: it carries no drawing calls.)
if grep -rn "RectFill\|BltBitMapRastPort\|WritePixelArrayAlpha\|ObtainBestPen\|AllocBitMap\|MUIM_Draw\|MUI_CreateCustomClass" \
  "$ROOT/engine" "$ROOT/platform" "$ROOT/gui/draw" "$ROOT/app/core" "$ROOT/tools" "$ROOT/project" "$ROOT/midi_io" \
  --include="*.c" --include="*.h" --include="*.inc" 2>/dev/null; then echo "FAIL: drawing call in portable code"; exit 1; fi
# Portable build (T10, owner build-system call §8.2 pending — Makefile keeps
# zero deps): core + host PAL + t84 + headless, all green.
make -f "$ROOT/build/portable.mk" RI_TMP="$RI_TMP" test headless >"$RI_TMP/portable.log" 2>&1 || { echo "FAIL: portable build"; exit 1; }
# mingw-w64 compile-only gate: SKIP — toolchain absent on this machine (say so).
if command -v x86_64-w64-mingw32-gcc >/dev/null 2>&1; then
  echo "FAIL: mingw gate not implemented (toolchain present but gate missing)";
else
  echo "-- mingw gate SKIP (no x86_64-w64-mingw32-gcc here; T11 lane owns it) --"
fi
echo "-- wiki index: short front page, generated lists current (2026-12-24) --"
# The index had grown to 337 KB. New record: write it, then run the same command without --check.
_WI="$HOME/.agents/skills/aros-architecture/wiki_index.py"
[ -f "$_WI" ] || { echo "FAIL: wiki_index.py not deployed (run Vulkan4AROS tools/archguard/install.sh)"; exit 1; }
python3 -I "$_WI" --wiki "$ROOT/llm-wiki" --check || { echo "FAIL: run python3 -I $_WI --wiki llm-wiki"; exit 1; }
echo "-- AROS project gate: hooks wired and current (2026-12-22) --"
# Every AROS repo carries .aros-project + .githooks/, wired with
# core.hooksPath, and the hooks run aros_gate.sh from the aros-architecture
# skill (Vulkan4AROS tools/archguard): archguard + aros_lint per commit, the
# wiki rule + this audit per push. An unwired checkout runs no gate at all.
_SK="$HOME/.agents/skills/aros-architecture"
[ -x "$_SK/aros_gate.sh" ] || { echo "FAIL: aros_gate.sh not deployed at $_SK (run Vulkan4AROS tools/archguard/install.sh)"; exit 1; }
for _h in pre-commit pre-push; do
  cmp -s "$_SK/githooks/$_h" "$ROOT/.githooks/$_h" || { echo "FAIL: .githooks/$_h missing or differs from $_SK/githooks/$_h"; exit 1; }
done
( cd "$ROOT" && "$_SK/aros_gate.sh" check ) || { echo "FAIL: checkout not wired to the AROS project gate (run $_SK/aros_gate.sh install)"; exit 1; }
echo "AUDIT 0/0 PASS"
