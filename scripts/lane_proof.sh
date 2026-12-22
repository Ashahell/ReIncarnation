#!/bin/bash
# lane_proof.sh -- ONE COMMAND for the combined M4 + R5 + R6 + lamp proof on
# the Dell, so the owner's listening session is as short as possible.
#
# WHAT IT DOES, IN ORDER, AND WHY THAT ORDER:
#
#   1. BUILD every binary the proof needs, from the current tree, for ABIv1.
#      Both lanes are ABIv1: the Dell has run ABIv1 since early December 2026,
#      and ABIv11 is no longer a target for any AROS project (owner decision
#      2026-12-22, Vulkan4AROS decisions/2026-12-22-abiv11-no-longer-a-target.md).
#      The two ABIs are NOT interchangeable, which is why the wrong-binary guard
#      below refuses anything that is not a clean v1 build: a binary built for
#      the other ABI has been the wrong-binary trap on this lane three times.
#   2. HASH everything, and PRINT THE HASHES. Not to verify a golden: to
#      record exactly what was deployed, because "it behaved differently
#      yesterday" is unanswerable without knowing which bytes ran.
#   3. PUT to RAM:. Never `avail flush` -- it can unlink the very files
#      being read -- and never `quit` to a monitor, which kills the machine
#      the proof is running on.
#   4. RUN the proof script, which plays the M4 and R5 MIDISEND scripts in
#      sequence and leaves RAM:R6LISTEN.LOG and RAM:RIAPP-EV.LOG behind.
#   5. GET the logs back and print THE COUNTERS FIRST.
#
# WHY THE COUNTERS COME FIRST, AND BEFORE THE LISTENING IS EVEN SET UP:
# `NOTEIN played=` and `refused=` separate three faults that all present as
# "it is quiet":
#
#   played > 0, refused = 0  -> binding is right, fault is downstream
#   refused > 0              -> messages ARE arriving and the MAP is wrong
#   played = 0, refused = 0  -> nothing is arriving: a cluster or receiver
#                               fault, not a mapping fault
#
# None of those can be told apart by ear, and two of them mean no sound is
# coming regardless of how long anyone listens.
#
# USAGE
#   scripts/lane_proof.sh                 # deploy + run + report
#   scripts/lane_proof.sh --no-build      # reuse the binaries already in /tmp
#   scripts/lane_proof.sh --stage-only    # build, hash and PUT, then stop
#   scripts/lane_proof.sh --riqemu1       # the private QEMU lane instead
#
# NO USB-MIDI DEVICE IS INVOLVED. MIDISEND plays a script into the CAMD
# cluster on the SAME MACHINE, so this is CAMD into CAMD. An earlier claim
# that R5 was unhearable for want of a device was wrong and is corrected in
# the ledger.
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SPIKE=/home/miller/Work/projects/Vulkan4Aros/scripts/spike_server.py
AROS_LINT="${AROS_LINT:-$HOME/.agents/skills/aros-architecture/aros_lint.py}"
V1SDK="/home/miller/Work/projects/Vulkan4Aros/src/abi/v1/sdk/Developer/include"
# ONE build root, shared with the other scripts (see scripts/ri_build_host.sh).
RI_TMP="${RI_TMP:-/tmp/ri}"
export RI_TMP
OUT="$RI_TMP/laneproof"
RUN=300

BUILD=1
STAGE_ONLY=0
LANE=dell

for a in "$@"; do
    case "$a" in
        --no-build)   BUILD=0 ;;
        --stage-only) STAGE_ONLY=1 ;;
        --riqemu1)    LANE=riqemu1 ;;
        -h|--help)    sed -n '2,40p' "$0"; exit 0 ;;
        *) echo "lane_proof: unknown option $a (try --help)"; exit 2 ;;
    esac
done

# ---- the two lanes --------------------------------------------------------
# Dell = agent e6320, spool /tmp/spike_spool_laptop, ABI **v1** (since early
# December 2026; it was v11 before, and its older results are v11 history).
# riqemu1 = spool /tmp/spike_spool_priv, ABI **v1**, and after ANY reset its
# screen MUST come back at 1280x1024 (GRUB is pinned there) -- verify with a
# monitor screendump, or every UI capture is the wrong size and silently so.
# Both lanes run the SAME binaries under the SAME names, which is what
# docs/evidence/midi/lane_proof.run invokes; only the spool differs.
ABI=v1
RIAPP=RIAPP.V1
MSEND=MIDISEND.V1
if [ "$LANE" = riqemu1 ]; then
    SPOOL=/tmp/spike_spool_priv
else
    SPOOL=/tmp/spike_spool_laptop
fi

if [ ! -f "$SPIKE" ]; then
    echo "lane_proof: $SPIKE not found -- the lane tools live in Vulkan4Aros"
    exit 2
fi
if [ ! -d "$SPOOL" ]; then
    # A missing spool is what an unresponsive lane looks like from here. Say so
    # in the lane's own terms rather than failing on a later put.
    echo "lane_proof: spool $SPOOL does not exist."
    echo "            The $LANE agent is not running. It needs an owner"
    echo "            reboot, and this script cannot do that."
    exit 3
fi

mkdir -p "$OUT"

# ---- 1. build -----------------------------------------------------------
# The bare-argument trap: `ri_build_aros.sh . out riapp` prints "STUB BUILD OK"
# and builds NOTHING; the correct invocation is the bare target name.
if [ "$BUILD" = 1 ]; then
    echo "== building for $ABI =="
    # ONE BUILD for both lanes: ri_build_aros.sh, the ABIv1 build. (The old
    # Dell path, ri_build_v11.sh, is no longer used here: ABIv11 is not a
    # target.) Two traps in this script's shape, both measured rather than
    # assumed:
    #
    #   * `ri_build_aros.sh . out riapp` prints "STUB BUILD OK" and BUILDS
    #     NOTHING. The correct invocation is the BARE target name, and it
    #     writes to its own OUT ($RI_TMP/aros) rather than to a path you
    #     name -- so the copy below is not tidiness, it is the only way to
    #     get the file.
    #   * THERE IS NO `midisend` TARGET. MIDISEND is built as a side effect
    #     of the `sections` branch, next to RISECT. Asking for a `midisend`
    #     target gets the RIAPP build and writes nothing at the expected
    #     name -- a wrong-binary-under-the-right-name trap.
    bash "$ROOT/scripts/ri_build_aros.sh" riapp    || exit 1
    bash "$ROOT/scripts/ri_build_aros.sh" sections || exit 1
    cp "$RI_TMP"/aros/RIAPP    "$OUT/$RIAPP" || exit 1
    cp "$RI_TMP"/aros/MIDISEND "$OUT/$MSEND" || exit 1
fi

# ---- 2. hash ------------------------------------------------------------
# Printed, not merely checked: the point is to record what ran.
echo "== what is being deployed ($ABI) =="
for f in "$RIAPP" "$MSEND"; do
    [ -f "$OUT/$f" ] || { echo "lane_proof: $OUT/$f missing -- did the build run?"; exit 1; }
    printf '  %-14s %8s bytes  sha256 %s\n' \
        "$f" "$(stat -c %s "$OUT/$f")" "$(sha256sum "$OUT/$f" | cut -c1-20)"
done
# ---- 2a. WRONG-BINARY GUARD, BEFORE ANY PUT ----------------------------
# "Printing sha256s does not catch a correctly built wrong program", and that
# is exactly right: a sha256 says which bytes ran, not what they are. Two
# checks, both of which have caught a real mistake on this lane:
#
#   * THE ABIv1 CHECK. The v1 guest faults on the first LVO call if the v11
#     r12 base convention is used. scripts/ri_abi_check.sh checks it exactly
#     (no v11 libcall header in the SDK; ELF REL / AROS / ABI 1), applied here
#     to everything about to be staged rather than trusting the build script
#     to have applied it. (Until 2026-12-22 this counted `mov %rax,%r12`; the
#     canonical v1 SDK's own libraries trip that count.)
#   * THE AROS BUILD LINE. `ri_build_aros.sh . out riapp` prints "STUB BUILD
#     OK" and BUILDS NOTHING, and the v1 script has no `midisend` target at
#     all -- MIDISEND rides the `sections` branch. So a missing or wrong-name
#     binary is a thing this script must refuse rather than deploy.
bad=0
for f in "$RIAPP" "$MSEND"; do
    p="$OUT/$f"
    if ! bash "$ROOT/scripts/ri_abi_check.sh" "$V1SDK" "$p" > "$OUT/$f.abi" 2>&1; then
        echo "  REFUSING $f: not ABIv1 (the v1 guest faults on the first LVO call)"
        grep 'ABI FAIL' "$OUT/$f.abi" | sed 's/^/    /'
        bad=1
    fi
    # AROS executables are ELF; a host object or a shell script under an AROS
    # name is the other shape this mistake takes.
    if ! head -c 4 "$p" | grep -q $'\x7fELF'; then
        echo "  REFUSING $f: not an ELF executable"
        bad=1
    fi
    # The shared AROS structural lint (ET_REL, AROS stamp, ABI 1, relocation
    # types the loader handles, 0 unresolved GLOBAL), deployed with the
    # aros-architecture skill. Every AROS binary goes through it before it
    # reaches a guest (~/.agents/AGENTS.md). Missing lint = refuse, not skip.
    if [ ! -f "$AROS_LINT" ]; then
        echo "  REFUSING $f: no aros_lint.py at $AROS_LINT"
        echo "    (deploy it: Vulkan4AROS tools/archguard/install.sh)"
        bad=1
    elif ! python3 -I "$AROS_LINT" --kind exe "$p" > "$OUT/$f.lint" 2>&1; then
        echo "  REFUSING $f: aros_lint reports ERR (full report: $OUT/$f.lint)"
        grep -E '^\[ERR' "$OUT/$f.lint" | head -n 5 | sed 's/^/    /'
        bad=1
    fi
done
if [ "$bad" = 1 ]; then
    echo "lane_proof: refusing to PUT. A correctly BUILT WRONG PROGRAM is not"
    echo "            caught by a sha256 -- it has one, and it is correct."
    exit 4
fi
echo "  wrong-binary guard: both binaries are ABIv1 (ri_abi_check) and aros_lint-clean"

cp "$ROOT/docs/evidence/midi/m4-levi.mid.txt"  "$OUT/M4-LEVI.MID.TXT"
cp "$ROOT/docs/evidence/midi/r5-notein.mid.txt" "$OUT/R5-NOTEIN.MID.TXT"
cp "$ROOT/docs/evidence/midi/lane_proof.run"   "$OUT/LANE-PROOF.RUN"

# ---- 3. put -------------------------------------------------------------
# --run-script, NOT --exec: the lane's --exec is not a shell (a redirect
# inside it returns rc=0 and writes nothing) and a blocked command there
# wedges the agent's command path until an owner reboot.
echo "== putting to RAM: =="
python3 "$SPIKE" submit --spool "$SPOOL" --wait "$RUN" \
    --put "$OUT/$RIAPP:RAM:$RIAPP" \
    --put "$OUT/$MSEND:RAM:$MSEND" \
    --put "$OUT/M4-LEVI.MID.TXT:RAM:M4-LEVI.MID.TXT" \
    --put "$OUT/R5-NOTEIN.MID.TXT:RAM:R5-NOTEIN.MID.TXT" \
    --put "$OUT/LANE-PROOF.RUN:RAM:LANE-PROOF.RUN"
rc=$?
if [ $rc -ne 0 ]; then
    echo "lane_proof: the PUT did not complete (rc=$rc)."
    echo "            An empty spool with jobs left in it is what an"
    echo "            unresponsive agent looks like. This needs the owner."
    exit $rc
fi

if [ "$STAGE_ONLY" = 1 ]; then
    echo "== staged only; --stage-only was given, so nothing was run =="
    exit 0
fi

# ---- 4. run -------------------------------------------------------------
# The env vars the proof needs, set INSIDE the run script's shell, because
# RIAPP_NOTECH is deliberately UNSET -- that is what makes the melodic output
# follow the Leviasynth channel, and setting it would test the other branch.
echo "== running the proof (this is the owner's listening window) =="
python3 "$SPIKE" submit --spool "$SPOOL" --wait "$RUN" \
    --run-script RAM:LANE-PROOF.RUN

# ---- 5. get the logs and lead with the counters -------------------------
# ---- 4b. IS THE AGENT STILL ALIVE, AND DID SOMETHING CRASH? -------------
# THIS CHECK EXISTS BECAUSE IT ALREADY WEDGED ONCE (2026-10-12).
#
# A modal `Software Failure!` requester blocks the agent's command path
# completely: jobs queue and never complete, `--exec` and `--get` all time
# out, and the screen capture times out too (Intuition waits for a screen the
# requester is holding). That cost two ten-minute timeouts before the shape of
# it was obvious. So: a SHORT wait, and if the agent does not answer, say so
# and name the remedy rather than trying again.
echo "== is the agent still answering? =="
if python3 "$SPIKE" submit --spool "$SPOOL" --wait 20 \
        --ui-windows > "$OUT/windows.txt" 2>&1; then
    if grep -qi "software failure" "$OUT/windows.txt"; then
        echo "  *** A 'Software Failure!' REQUESTER IS UP ON THE LANE."
        echo "  *** CAPTURING IT NOW, at scale 0."
        echo
        grep -iE "software failure|RIAPP" "$OUT/windows.txt" | sed 's/^/    /'
        echo
        # SCALE 0, and not 1 or 2. The guest picks the smallest factor that
        # fits its frame cap, which is what a 1366x768 screen needs -- scale 1
        # was refused as too large and scale 2 timed out. This capture is the
        # whole reason this branch exists: on 2026-12 the alert text was lost
        # because the wedge was discovered too late to photograph, and the
        # diagnosis stalled on the one piece of evidence nobody had.
        # Best effort: a wedged agent may not answer it either, and that is
        # itself the answer -- it confirms the requester is what is blocking.
        python3 "$SPIKE" submit --spool "$SPOOL" --wait 45 \
            --ui-capture "$OUT/failure.png",0 > "$OUT/capture.txt" 2>&1
        if [ -s "$OUT/failure.png" ]; then
            echo "  captured: $OUT/failure.png"
        else
            echo "  capture failed (expected if the agent is wedged):"
            tail -n 2 "$OUT/capture.txt" | sed 's/^/    /'
        fi
        echo "  The next step after a reboot is to capture at scale 0 BEFORE"
        echo "  anything else runs, because the requester does not survive it."
        echo
    fi
else
    echo "  *** THE AGENT DID NOT ANSWER IN 20s."
    echo "  *** Almost always a modal requester wedging its command path."
    echo "  *** Move the queued jobs out of the spool so a later agent does not"
    echo "  *** replay them, then reboot:"
    echo "      mkdir -p $RI_TMP/moved_jobs"
    echo "      mv $SPOOL/jobs/*.json $RI_TMP/moved_jobs/"
    echo "  *** Nothing below can be concluded from this run. Stopping."
    exit 6
fi

echo "== bringing the logs back =="
# RIAPP.LOG as well as the ev-log: the binding lines and the counters are
# `evlog` (RIAPP-EV.LOG) and the audio/transport lines are `rlog`
# (RIAPP.LOG), and a proof that fetched only one of them would be unable to
# tell "the app never started" from "the app started but is silent".
python3 "$SPIKE" submit --spool "$SPOOL" --wait 120 \
    --get "RAM:RIAPP-EV.LOG:$OUT/RIAPP-EV.LOG" \
    --get "RAM:RIAPP.LOG:$OUT/RIAPP.LOG" \
    --get "RAM:R6LISTEN.LOG:$OUT/R6LISTEN.LOG"

echo
echo "==================== READ THIS FIRST ===================="
EV="$OUT/RIAPP-EV.LOG"
if [ ! -f "$EV" ]; then
    echo "--- RIAPP-EV.LOG: NOT RETRIEVED -- the app did not log, or the get"
    echo "    failed. Nothing below can be concluded from this run."
elif ! grep -q 'NOTEIN' "$EV"; then
    echo "--- FAIL: NO NOTEIN LINE IN THE EV-LOG."
    echo "    This is NOT silence. The app emits a zero baseline at startup"
    echo "    (R5f), so a missing NOTEIN line means one of two things and"
    echo "    neither is a quiet wire:"
    echo "      * the binary predates the counters  -> WRONG BINARY; check the"
    echo "        staged sha256 against what this run built"
    echo "      * MIDI in was never enabled, so the binding block that emits"
    echo "        the baseline never ran -> check RIAPP_MIDI_IN"
    exit 5
else
    echo "--- NOTEIN (the last line is the final state)"
    grep 'NOTEIN' "$EV" | tail -n 6
    echo
    LAST=$(grep 'NOTEIN played=' "$EV" | tail -n 1)
    get() { echo "$LAST" | tr ' ' '\n' | grep "^$1=" | cut -d= -f2; }
    SEEN=$(get seen); UNCL=$(get unclaimed); REFU=$(get refused)
    DROP=$(get dropped); PLAY=$(get played)
    : "${SEEN:=?}" "${UNCL:=?}" "${REFU:=?}" "${DROP:=?}" "${PLAY:=?}"
    echo "--- DIAGNOSIS (first matching row wins)"
    if   [ "$PLAY" != "?" ] && [ "$PLAY" -gt 0 ] 2>/dev/null; then
        echo "    played>0            notes are queued -- the fault is DOWNSTREAM"
    elif [ "$DROP" != "?" ] && [ "$DROP" -gt 0 ] 2>/dev/null; then
        echo "    dropped>0           QUEUE FULL -- P-19 territory, not a mapping fault"
    elif [ "$REFU" != "?" ] && [ "$REFU" -gt 0 ] 2>/dev/null; then
        echo "    refused>0           the MAP is wrong (bound channel, unknown note)"
    elif [ "$UNCL" != "?" ] && [ "$UNCL" -gt 0 ] 2>/dev/null; then
        echo "    unclaimed>0         the CHANNEL BINDING is wrong -- notes are"
        echo "                        arriving on a channel no machine claims"
    elif [ "$SEEN" = "0" ]; then
        echo "    seen=0              nothing arrived at all: CLUSTER or RECEIVER"
        echo "                        fault. Not a mapping fault."
    else
        echo "    no counter moved    messages arrived but none were notes"
    fi
fi
if [ -f "$OUT/R6LISTEN.LOG" ]; then
    echo
    echo "--- R6LISTEN.LOG (R6's outbound side)"
    tail -n 6 "$OUT/R6LISTEN.LOG"
fi
cat <<'EOF'

  A MISSING NOTEIN LINE IS A FAIL, NOT SILENCE (R5f). The app emits a zero
  baseline at startup precisely so that absence means one thing: a binary that
  predates the counters -- the wrong-binary trap, which has happened here
  three times -- or a run where MIDI in was never enabled.

  THE FIVE COUNTERS, AND WHAT EACH ONE RULES OUT. First row that matches wins:

    played>0     notes are queued; the fault is downstream
    dropped>0    the ring was full -- P-19, not a mapping fault
    refused>0    bound channel, unknown note: the MAP is wrong
    unclaimed>0  notes are arriving on a channel no machine claims: BINDING
    seen=0       nothing arrived at all: cluster or receiver fault

  `unclaimed` is the one that was missing and it is what separates a dead wire
  from a wrong rack. With only played/refused, `played=0 refused=0` meant
  BOTH "nothing arrived" and "plenty arrived, on the wrong channel".

  DEV out=1 ch=1 prog=38   one program change, on the Leviasynth channel
  R6LISTEN.LOG             channel-2 notes, channel-10 drums, ONE prog change

Then the owner's ears, in the order the script played them:
  A  M4 inbound   channel 2 -- notes, CC 55 / CC 74, bend, and the two
                 "must NOT" lines that must stay silent
  B  R5 note-in   channel 10 808 drums, channel 2 the 303, and the
                 unmapped-note refusal and unbound-channel silences
  C  R6 outbound  melodic notes following the Leviasynth channel, and the
                 clock-out lamp -- lit while bytes flow, dark after
EOF
