> **Disclaimer:** Z98 is an independent project and is not affiliated with the official Zig project.

# Plan Status and Operator Closeout — 2026-12-20

Operator ruling 2026-12-20: all finished, partially complete, and bookkeeping-stale
plans below are closed as complete under operator authority. Unchecked task boxes
are SDD bookkeeping, not authorized pending work; future work requires a new plan.
Remaining operator-hardware/verification items noted below are accepted as
pending/deferred and do not keep these plans open.

## Closed plans

| Plan | Closeout note |
|---|---|
| `2026-11-17-example-performance-program.md` | Tasks 0-19 and follow-on P2/P3 work landed through P5 plans; manual/TLS refinement folded into the program accepted complete; remaining appended/unchecked items closed/deferred. |
| `2026-12-15-compiler-defects-ri-plan.md` | R phase and STOP-R landed; follow-up root-cause/F work completed through the F plan; remaining R/I placeholder bookkeeping closed. |
| `2026-11-12-undersanded-m16-win98-ship-plan.md` | Tasks 0-3a implementation landed; Tasks 4-7 accepted as deferred/closed under operator ruling (supersedes earlier partial closeout). |
| `2026-12-04-z98-p5-m2-bytes-in-out-plan.md` | Implementation and Task 16 review clean; Win98 hardware, MSVC6, throughput/cursor operator closeout items accepted pending/deferred. |
| `2026-11-04-phase3-missing-libraries-plan.md` | Tasks through 11 closed (modpow declined); final whole-branch review accepted/waived. |
| `2026-11-04-syntax-emission-defects-plan.md` | Defect fixes and seed v135 landed; final whole-branch review and deferred O2/O3 warning-clean items accepted closed/deferred. |
| `2026-11-12-z9gb-compat-fixes-plan.md` | Task 8.1 complete; Task 9 tilt/rumble remains documented deferred debt; operator verification accepted pending. |
| `2026-12-16-compiler-defects-f-plan.md` | All F fixes landed and listed defects closed; residual D21 documentation ledger discrepancy accepted as documented debt. |
| `2026-12-17-hardware-owc-irc-gemini-fixes-plan.md` | Investigation/fix tasks and seed v181/kit handoff landed; real OWC/Win98 hardware retest remains operator-side/unclaimed and accepted pending. |
| `2026-12-17-p5m5-wireup-plan.md` | All P5M5 wire-up/UI and PE1/FPE/A-series follow-up tasks completed and reviewed; seed v183 frozen. |
| `2026-12-20-bootstrap-archive-0.30-release-plan.md` | Tasks 1-14 completed and verified; Z98 0.30.0 EDTA release processed; Win9x binaries formally waived in release staging; operator hardware/live checks accepted pending. |
| `2026-12-04-z98-p5-tool-suite-umbrella-plan.md` | P5 milestone work executed through separate plans (seed through v183); missing program-record bookkeeping accepted; companion baselines/evidence accepted closed. |

## Superseded / closed plans

| Plan | Superseded by | Closeout note |
|---|---|---|
| `2026-12-02-z98-ddraw-unification-app-paint-plan.md` | `2026-12-20-ddraw-shared-presentation-plan.md` | No work performed under this plan; do not execute separately. Shared presentation substrate/direct migration plan covers intended outcomes. |

## Remaining active plans

Only these two plans remain active:

- `2026-12-20-ddraw-shared-presentation-plan.md`
- `2026-12-20-y2038-time-plan.md`

Specs without standalone active plans remain historical/spec records and are not
counted as active implementation plans.
