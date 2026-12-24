# Z98 P5 tool-suite umbrella Implementation Plan

**Status:** CLOSED — operator ruling 2026-12-20

Operator ruled this plan finished and closed. Completed work and noted residuals/operator-pending items are accepted; unchecked boxes are SDD bookkeeping, not authorized pending work. Future work requires a new plan. Accepted completion: P5 milestone work executed through separate plans (seed through v183); missing program-record bookkeeping is accepted; companion baselines/evidence accepted as closed; no remaining umbrella work.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Control the four-milestone Z98 P5 tool suite without letting later milestone detail leak into M1.

**Architecture:** This is a control plan. It fixes milestone order, ownership, gates, seed policy, hardware signoff, and the requirement that each milestone gets its own task-granular plan. M1 is the only milestone with an executable plan now.

**Tech Stack:** Z98 stdlib, C89 emission, no-CRT Win9x PE32, existing seed/test/archive scripts.

**Spec:** `docs/superpowers/specs/2026-12-04-z98-p5-tool-suite-design.md`

## Global Constraints

- **M1-M4 control only.** Do not write task-level P2-P8 implementation here.
- **Separate milestone plans.** Each milestone gets its own plan before execution; M1's plan is `docs/superpowers/plans/2026-12-04-z98-p5-m1-trusted-base-plan.md`.
- **Stdlib first.** Land all stdlib changes for a milestone before its apps. Focused tests during module work; one full stdlib gate when no further stdlib change is planned; then rotate the seed; then build apps.
- **No app work changes stdlib.** If app work finds a stdlib defect, reopen the stdlib phase, rerun focused plus full gate, and rotate a new seed.
- **Hardware signoff is after implementation and seed rotation, before merge.** The operator tests on real Win98; no merge or push until signoff.
- **No external runtime dependencies.** External tools may generate/verify test oracles only; no scripts, Python code, or downloaded data are committed.
- **Existing surfaces win.** Reuse `std_net`, `std_x509.TrustStore`, `std_crypto.crc32`, `std_file`, and `std_gfx` instead of duplicating them.
- **No CRT / import gate.** Shipped PE32 tools are no-CRT and pass `scripts/win32_cross/check_win9x_imports.sh ... 9x`.
- **No push.** Never push this branch.
- **No destructive git.** Do not reset, checkout, restore, clean, or stash unrelated work.

## Review Focus

- **Milestone leakage:** an M2-M4 plan must not be treated as executable before its predecessor closes.
- **Stdlib ordering:** full stdlib gate must not run repeatedly during stdlib work, and apps must not start before the stdlib freeze/seed rotation.
- **Seed integrity:** seed rotation must happen after the last stdlib change, and every record must match the archive.
- **Hardware truth:** no Win98/tray/network/wallpaper claim may be made from Wine.
- **External-tool leakage:** no oracle tooling or downloaded data may enter the repo.

---

### Task 0: Program preflight

**Files:**
- Create: `docs/superpowers/plans/2026-12-04-z98-p5-program-record.md`
- Read: `docs/superpowers/specs/2026-12-04-z98-p5-tool-suite-design.md`
- Read: `docs/superpowers/plans/2026-12-04-z98-p5-m1-trusted-base-plan.md`
- Modify: none

**Interfaces:**
- Consumes: current `zig1_start` seed and repository state.
- Produces: a short program record (branch, seed, compiler md5, known hardware state) that later milestone plans cite.

- [ ] **Step 1: Record repository state.** Create `docs/superpowers/plans/2026-12-04-z98-p5-program-record.md` with `zig1_start` HEAD, current seed version, fixed point, archive/zip md5s, and clean/dirty status.
- [ ] **Step 2: Verify scope.** Confirm this control plan covers M1-M4 only and that M1 is the only executable milestone plan.
- [ ] **Step 3: Record operator gates.** Record that Win98 hardware signoff is required after implementation/seed rotation and before merge.
- [ ] **Step 4: Commit the program record and docs.**

```bash
git status --short
git add docs/superpowers/specs/2026-12-04-z98-p5-tool-suite-design.md \
  docs/superpowers/specs/2026-12-04-z98-p5-m1-trusted-base-design.md \
  docs/superpowers/plans/2026-12-04-z98-p5-tool-suite-umbrella-plan.md \
  docs/superpowers/plans/2026-12-04-z98-p5-m1-trusted-base-plan.md \
  docs/superpowers/plans/2026-12-04-z98-p5-program-record.md
git commit -m "docs(p5): add tool-suite control design and plans"
```

---

### Task 1: M1 Trusted Base gate

**Files:**
- Execute: `docs/superpowers/plans/2026-12-04-z98-p5-m1-trusted-base-plan.md`
- Modify: only files listed by the M1 plan

**Interfaces:**
- Consumes: Task 0 program record.
- Produces: M1 stdlib modules, `z98time`, `qrtool`, seed v157, app tiers, operator Win98 signoff.

- [ ] **Step 1: Run the M1 plan under SDD.** The controller executes the M1 plan; this control plan does not duplicate its tasks.
- [ ] **Step 2: Enforce M1 ordering.** Stdlib focused tests -> full stdlib gate -> seed v157 -> apps -> Win9x/app gates -> final review.
- [ ] **Step 3: Enforce hardware stop.** Do not merge M1 before operator Win98 signoff.
- [ ] **Step 4: Record M1 completion.** Record the seed version, gate outputs, hardware result, and merge commit in the program record.

---

### Task 2: M2 plan gate

**Files:**
- Create: `docs/superpowers/plans/2026-12-04-z98-p5-m2-bytes-in-out-plan.md`
- Create or modify: `docs/superpowers/specs/2026-12-04-z98-p5-m2-bytes-in-out-design.md`

**Interfaces:**
- Consumes: M1 seed and clock/QR/BMP modules.
- Produces: a task-granular M2 plan for P2 resident hub, P3 file-drop, and P5 screenshot.

- [ ] **Step 1: Confirm M1 signed off.** M2 planning may start only after M1 hardware signoff and merge, or after the operator explicitly allows parallel planning.
- [ ] **Step 2: Write M2 design.** Cover resident/tray, single instance, registry startup, state, `WSAAsyncSelect`, HTTP/1.1, multipart, token/path safety, GDI capture, and Windows-only gates.
- [ ] **Step 3: Write M2 plan.** Use the same stdlib-first, focused-test, full-gate-once, seed-then-apps, hardware-signoff policy as M1.
- [ ] **Step 4: Review M2 design/plan.** Dispatch an SDD-style reviewer before execution.

---

### Task 3: M3 plan gate

**Files:**
- Create: `docs/superpowers/plans/2026-12-04-z98-p5-m3-codecs-pixels-plan.md`
- Create or modify: `docs/superpowers/specs/2026-12-04-z98-p5-m3-codecs-pixels-design.md`

**Interfaces:**
- Consumes: M2 seed if available; otherwise can be planned after M2.
- Produces: a task-granular M3 plan for P4 inflate/PNG and P6 wallpaper.

- [ ] **Step 1: Confirm predecessor state.** M3 execution waits for M2 closeout unless the operator explicitly allows parallel planning.
- [ ] **Step 2: Write M3 design.** Cover DEFLATE/zlib/gzip, ZIP central directory, Adler-32/CRC-32, PNG filters/interlace, baseline JPEG, integer resize/crop, BMP output, wallpaper cache, and watermark.
- [ ] **Step 3: Write M3 plan.** Preserve the same stdlib-first/test/seed/hardware policy.
- [ ] **Step 4: Review M3 design/plan.** Dispatch an SDD-style reviewer before execution.

---

### Task 4: M4 plan gate

**Files:**
- Create: `docs/superpowers/plans/2026-12-04-z98-p5-m4-pq-publish-plan.md`
- Create or modify: `docs/superpowers/specs/2026-12-04-z98-p5-m4-pq-publish-design.md`

**Interfaces:**
- Consumes: M1 clock/root-CA foundation; M3 if P8 depends on image/upload data.
- Produces: a task-granular M4 plan for P7 TLS-PQ and P8 uploader.

- [ ] **Step 1: Confirm predecessor state.** P8 waits for M1 clock/root-CA and the P7 TLS expansion; P7 may start during M3 in parallel, and M4 closeout follows M3.
- [ ] **Step 2: Write M4 design.** Cover ML-KEM, SHAKE/Keccak, hybrid combiner, ML-DSA verify, optional SLH-DSA, X.509 OIDs, TLS group/keyshare/signature negotiation, shared `std_json` (new or extracted from the example-local parser), OAuth device flow, resumable upload, and 64-bit offsets.
- [ ] **Step 3: Write M4 plan.** Preserve classical fallback, KAT gates, stdlib-first ordering, seed rotation, and hardware signoff.
- [ ] **Step 4: Review M4 design/plan.** Dispatch an SDD-style reviewer before execution.

---

### Task 5: Program closeout

**Files:**
- Modify: program docs/records only
- Verify: all milestone seeds, archives, hardware signoffs, and merge commits

- [ ] **Step 1: Verify every milestone has a signoff.** M1-M4 each have a recorded seed, archive md5, final gate, operator Win98 result, and merge commit.
- [ ] **Step 2: Verify current records.** README/QUICK_REF/CHANGELOG/current seed docs point to the latest completed milestone seed.
- [ ] **Step 3: Record residual risks.** Parked projects, hardware gaps, and open defects remain explicit.
- [ ] **Step 4: Commit final control docs only.** Do not modify product code in this task.
