# ReIncarnation llm-wiki

Project knowledge for ReIncarnation: AROS audio and the Rebirth 2.0 re-creation. Search first; this page is a map with a few
starting points for each subject. A record states what was true on its date: later corrections are in newer records.
The long index that this page replaced has a summary of each record: [raw/index-until-2026-12-24.md](raw/index-until-2026-12-24.md).
Raw lane measurements are in `raw/evidence/`.

## Specification and plans

- [the engineering specification (normative)](../docs/superpowers/specs/2026-09-20-reincarnation-spec.md)
- [implementation plan](../docs/superpowers/plans/2026-09-20-reincarnation-implementation.md)
- [prior art register](../reference/prior-art.md)
- [improvement opportunities](../docs/2026-09-24-improvement-opportunities.md)
- [review against the original Rebirth](raw/articles/2026-09-24-codebase-review-rebirth-fidelity.md)
- [the device rack must be extensible](raw/articles/2026-09-24-extensible-device-rack-requirement.md)
- [a sampler and slicer replaces the planned Korg ESX-1](raw/articles/2026-10-07-sampler-slicer-replaces-esx1.md)

## Sound engine

- [303 controls](raw/articles/2026-09-24-imp-12-2-303-control-contract.md)
- [808 and 909 hosting](raw/articles/2026-09-25-engine-808-909-hosting.md)
- [transport](raw/articles/2026-09-25-transport.md)
- [song track](raw/articles/2026-09-25-songtrack.md)
- [automation lanes](raw/articles/2026-09-26-automation-lanes-tasks-2-to-4.md)
- [Leviasynth, first version](raw/articles/2026-09-28-leviasynth-v1-implementation.md)
- [the instrument was the problem](raw/articles/2026-10-10-the-instrument-was-the-problem.md)
- [offline export](raw/articles/2026-10-11-offline-export-stems-mid-and-loop-exact-renders.md)
- [the delay is a send, not an insert](raw/articles/2026-10-15-the-delay-is-a-send-not-an-insert.md)

## Panels and live app

- [GUI parity](raw/articles/2026-09-25-gui-parity-sections-g1-g4.md)
- [tabs and rail](raw/articles/2026-09-27-tabbed-riapp-rail-activation.md)
- [the live app](raw/articles/2026-09-26-g9-live-app-opencode.md)
- [skin format](raw/articles/2026-09-26-dell-owner-pass-and-skin-format-1.md)
- [songs choose skins](raw/articles/2026-10-18-s7-song-skin-completion.md)
- [controls that looked live but were not](raw/articles/2026-10-15-four-controls-that-looked-live-and-the-repaint-coupling.md)
- [the keybed](raw/articles/2026-10-24-the-keybed-draws-a-keyboard-it-does-not-own.md)
- [review of the wiring census and the ARexx port](raw/articles/2026-11-21-review-of-wiring-census-and-arexx-port.md)

## MIDI

- [clock follower and wire parser](raw/articles/2026-10-02-midi-interop-r1-follower-core-wire-parser-sync-source.md)
- [clock out, MMC in](raw/articles/2026-10-10-midi-clock-out-and-mmc-in.md)
- [remote control map](raw/articles/2026-09-26-gui-remote-midi-g7.md)
- [all mapped CCs report](raw/articles/2026-11-19-midi-push-fix-t232-mapped-cc-report.md)

## Performance

- [the optimisation level alone removes every xrun on the Dell](raw/articles/2026-10-02-optimisation-level-alone-removes-every-xrun-on-the-dell.md)
- [render stage close-out](raw/articles/2026-10-05-render-stage-close-out-three-floors-and-my-own-clock.md)
- [Levi: exact cuts and options](raw/articles/2026-10-06-levi-perf-exact-cuts-review-and-options.md)
- [latency in three numbers](raw/articles/2026-10-05-latency-the-three-numbers-the-owner-feels.md)
- [the framebuffer is uncached](raw/articles/2026-10-07-framebuffer-is-uncached-and-the-wc-trial-stops-at-four-cpus.md)
- [measure ratios: this PC has two speeds](raw/articles/2026-10-05-a-ratio-not-microseconds-this-host-is-bimodal.md)

## AROS audio (AHI)

- [survey of ahi.library upstream](raw/articles/2026-09-21-ahi-library-upstream-deadwood-survey.md)
- [the honest sample rate](raw/articles/2026-10-07-ahi-honest-rate.md)
- [rate proof on the Dell; `Avail FLUSH` crashes](raw/articles/2026-10-08-ahi-rate-dell-proof-avail-flush-crash-and-ahi-v7-verdict.md)
- [AHI lifecycle crash](raw/articles/2026-09-28-ahi-lifecycle-guru.md)
- [a lost audio path must not be silent](raw/articles/2026-10-02-a-lost-audio-path-must-not-be-silent.md)

## Building, machines and tests

- [the ABIv1 check](raw/articles/2026-12-22-exact-abiv1-check-replaces-r12-count.md)
- [the stack check](raw/articles/2026-12-23-riapp-stack-gate.md)
- [portability layers](raw/articles/2026-09-26-portability-t1-t8-implementation.md)
- [deploying to the Dell](raw/articles/2026-11-20-dell-deployment-abiv1-binaries-atcpbin-riapp-midisend-midiclock.md)
- [starting a GUI program at boot](raw/articles/2026-10-18-aros-gui-app-autostart-wbstartup.md)
- [a dead ATCP lane](raw/articles/2026-10-18-atcp-bounded-exec-dead-lane.md)
- [scripted comparison on the Dell](raw/articles/2026-10-02-dell-lane-scripted-ab-procedure-and-click-map.md)
- [limits of the QEMU lane](raw/articles/2026-10-03-riqemu1-cannot-be-driven-by-injection.md)
- [what can only be tested on AROS](raw/articles/2026-10-02-testability-boundary-aros-only-code-and-mirrored-tests.md)
- [three ways a planted-bug test lies](raw/articles/2026-10-03-a-mutation-kill-you-never-ran-three-ways-the-harness-lies.md)
- [tests that no gate ran](raw/articles/2026-10-03-26-tests-were-never-gated-and-two-had-already-gone-stale.md)

<!-- generated by scripts/wiki_index.py: do not edit below -->

## Newest records

- [The wiki index is a short map now, and the record lists are generated](raw/articles/2026-12-24-short-wiki-index.md)
- [RIAPP stack gate (2026-12-23)](raw/articles/2026-12-23-riapp-stack-gate.md)
- [An exact ABIv1 check replaces the mov %rax,%r12 count; the build moves to the canonical v1 SDK (2026-12-22)](raw/articles/2026-12-22-exact-abiv1-check-replaces-r12-count.md)
- [Review of the wiring census (W0–W3) and the ARexx port (X1–X2)](raw/articles/2026-11-21-review-of-wiring-census-and-arexx-port.md)
- [Wiring census W0-W3 complete — full audit passes (AUDIT 0/0 PASS)](raw/articles/2026-11-20-wiring-census-w0-w3-complete-full-audit-pass.md)
- [Dell E6320 deployment: ABIv1 binaries (ATCPBIN, RIAPP, MIDISEND, MIDICLOCK)](raw/articles/2026-11-20-dell-deployment-abiv1-binaries-atcpbin-riapp-midisend-midiclock.md)
- [MIDI push fix: t232_midi_push — all 99 mapped CCs now report](raw/articles/2026-11-19-midi-push-fix-t232-mapped-cc-report.md)
- [A held space key strobed the transport 1 493 800 times in 21 hours (2026-10-26)](raw/articles/2026-10-26-a-held-space-key-strobed-the-transport.md)
- [The keybed was not quiet, it was one voice against four (2026-10-24)](raw/articles/2026-10-24-the-keybed-was-one-voice-against-four.md)
- [The keybed draws a keyboard it does not own: 19 of 32 visible keys had nothing behind them (2026-10-24)](raw/articles/2026-10-24-the-keybed-draws-a-keyboard-it-does-not-own.md)
- [The keybed painted the slots it does not own: five of thirteen keys had nothing behind them (2026-10-23)](raw/articles/2026-10-23-the-keybed-painted-slots-it-does-not-own.md)
- [S7 completed: a song chooses the skins, and a uniform song must not unchoose them](raw/articles/2026-10-18-s7-song-skin-completion.md)
- [S7 closed: one Ctrl+M = one skin, and why two skins look identical](raw/articles/2026-10-18-s7-skin-cycle-closed.md)
- [ATCP dead lane: the bounded-exec switch is the discriminator (Dell, 2026-10-18)](raw/articles/2026-10-18-atcp-bounded-exec-dead-lane.md)
- [Autostarting an AROS GUI app when Wanderer's hook does nothing](raw/articles/2026-10-18-aros-gui-autostart-helper.md)
- [Autostarting an AROS GUI app: WBStartup, not User-Startup](raw/articles/2026-10-18-aros-gui-app-autostart-wbstartup.md)
- [AROS file semantics that a single-instance lock has to respect](raw/articles/2026-10-18-aros-file-semantics-single-instance-lock.md)
- [The delay is a send, not an insert: two sessions conflated, and the diagnostic that stops it happening again ...](raw/articles/2026-10-15-the-delay-is-a-send-not-an-insert.md)
- [Keybed plays notes, and STEP RECORD gates the step write (2026-10-15)](raw/articles/2026-10-15-keybed-plays-and-step-record-gates-the-step-write.md)
- [FX meter closeout: the COMP GR bar gets its wire, and displaced meters go dark (2026-10-15)](raw/articles/2026-10-15-fx-meter-closeout-comp-gr-bar-and-frozen-displaced-meters.md)
- [Four controls that looked live and were not, and the repaint coupling that finally closed the class (2026-10-15)](raw/articles/2026-10-15-four-controls-that-looked-live-and-the-repaint-coupling.md)
- [The offline export door: stems, SMF, and a loop a DAW can warp (2026-10-11)](raw/articles/2026-10-11-offline-export-stems-mid-and-loop-exact-renders.md)
- [Note input for the ReBirth voices, and a note that would not stop (2026-10-11)](raw/articles/2026-10-11-note-input-for-the-rebirth-voices.md)
- [The instrument was the problem: retiring MIDIRX, and a spread that cannot be measured (2026-10-10)](raw/articles/2026-10-10-the-instrument-was-the-problem.md)
- [MIDI clock out and MMC in: a schedule that cannot drift, and a proof tool that would not start (2026-10-09 – 2026-10-10)](raw/articles/2026-10-10-midi-clock-out-and-mmc-in.md)

All 278 records by month: [articles.md](articles.md)
