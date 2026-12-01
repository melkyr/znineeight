# UNDERSANDED — Umbrella Design Specification

**Date:** 2026-11-12 · **Status:** approved design for agent-driven development
**Scope:** the FULL 4-tier game (not a demo-only deliverable), with a demo-complete gate at milestone M11.
**Consumers:** the 16 milestone plans in `docs/superpowers/plans/2026-11-12-undersanded-mNN-*-plan.md`.
**Self-containment:** this document embeds every mechanic, number, and table needed to build the game. It references no external design files. If a later milestone plan and this spec disagree, this spec wins and the plan is corrected.

---

## 0. Intent, Goals, Approaches

### 0.1 Why this project exists

Z98 is a self-hosted language targeting Win98-era PE32 binaries. The compiler has already shipped a Game Boy emulator (z9gb) and a cell-tier editor (z9edit). *Undersanded* is the **pre-endgame capstone**: a real, shippable, content-rich desktop game proving Z98 can carry a full production app — data-driven content, save system, pixel rendering, audio, asset pipeline, installer-grade error UX — before the final phase-5 3D (D3D6/7) project. It is an example project under the compiler repo, but it is the **largest** example and must be done to shippable quality. Its module boundaries and standards become the reference for the endgame project.

### 0.2 What the game is

*Undersanded* is a turn-based hunting / calendar adventure for Windows 98SE/ME. You are a scavenger pilot in a drowned world. You plan expeditions on a calendar, hunt leviathans in 8–15-action 1v1 fights with two coupled bars (HP and Resolve), and end every hunt three ways: Subdue, Kill, or Overkill. Subdued creatures can be Released (richer future hunts) or Sold (boat cosmetics). The only true cost is time.

**One sentence:** *You hunt leviathans on a calendar. Every hunt ends three ways. Releasing a creature makes the next hunt richer; selling it makes your boat prettier. The calendar does not wait.*

### 0.3 Goals

- A complete, playable, balanced 4-tier game: **52 creatures**, 8 hunting zones + 1 boss route, one boss with 5 adaptive variants, full economy, full save system, art + terminal presentation, ambient audio + cues.
- A **demo-complete gate at M11**: Tier-1 content (17 creatures + 2 flex), the full boss loop, score screen — shippable as a demo of the whole game, smaller.
- Every milestone self-contained and **testable in isolation** (fight core testable in text mode; audio testable alone; calendar testable alone; etc.).
- Schemas and module capacities sized for the **full game from milestone 1** — no retrofit of capacities (Z98 has no generics; retrofit is pain).
- Ship on real Win98SE hardware within budget: ≤8 MB working set, no-CRT PE32, imports limited to GDI32/USER32/KERNEL32/WINMM + dynamically loaded ddraw/dsound.

### 0.4 Non-goals

- No multiplayer, no networking, no DLC, no patches required for completion.
- No Direct3D; stay on DirectDraw7 windowed. The endgame project does 3D.
- No composed music score — one ambient loop + 4 one-shot cues is the entire soundtrack.
- No difficulty options, no permadeath, no fail state. No in-game tutorial popups beyond two safety tooltips.
- Not a modding platform; the data tables are dev-facing text, not a user API.

### 0.5 Anti-goals (failure even if it technically runs)

- The fight is a two-button treadmill (bars don't couple) — the fatal design risk; sim-gated at M3.
- Retrofits to already-delivered milestones (why capacities are full-size from M1).
- Presentation mode changes game behaviour (art/terminal/console must be behaviour-identical).
- Save corruption that loses the player's world (rollback path is mandatory).
- CPU busy-spin on Win98 (event-driven idle is mandatory).

### 0.6 Approaches considered

| Approach | Summary | Verdict |
| :--- | :--- | :--- |
| **A — Spec-spine expansion (chosen)** | Expand the proven phase order (std → fight core → data/save → pixel tier → assets → content → boss → audio → full-game content → balance → ship) into 16 self-contained milestones. Strong core early; full-size schemas from M1; demo gate mid-project. | **Chosen.** "Phased and consistent integration is the hardest part; a very strong core from the beginning means fewer re-edits to paths already proven." |
| B — Full-data-first | Author all 4 tiers of content before deepening the engine. | Rejected: delays the risky engine proof; content without a proven fight core is guesswork. |
| C — Thin vertical slice first | Minimal one-zone slice end-to-end, then widen. | Rejected: slice would be built on demo-sized capacities and reworked for the full game — exactly the retrofit pain Z98 punishes. |

Plans for all 16 milestones are written up front (not just-in-time), because JIT planning produced deviations and rabbit holes on earlier projects while up-front milestone plans delivered faster with fewer loops.

### 0.7 Where things live

| Artifact | Location |
| :--- | :--- |
| This spec | `docs/superpowers/specs/2026-11-12-undersanded-design.md` |
| Milestone plans (16) | `docs/superpowers/plans/2026-11-12-undersanded-m01-…-plan.md` … `m16-…` |
| Game source tree | `examples/z98/undersanded/` (alongside z9gb) |
| Stdlib patches (M1) | `sf/src/` std modules |

---

# PART I — THE GAME

## 1. Identity

| Field | Value |
| :--- | :--- |
| Title | *Undersanded* |
| Genre | Turn-based hunting / calendar adventure |
| Platform | Windows 98SE / ME |
| APIs | DirectDraw7 (windowed) + DirectSound |
| Language | Z98 (self-hosted), C89 output |
| Tone | Calm, deliberate, exploratory. Not punishing. |
| Session shape | Persistent save. Start and stop whenever. No death, no fail state. |
| Reference points | *Monster Hunter* hunt structure, *Rune Factory* calendar, *Slay the Spire* route choice, era shareware manual-as-tutorial |
| Full-game scope | 4 tiers, **52 creatures** (17 Tier-1 + 2 flex + 33 Tier-2–4), 8 hunting zones + boss route, 1 boss (5 Phase-2 variants), 1 equipment slot, 7 tools, 5 boat axes, 12 cosmetics |
| Demo gate (M11) | Tier-1 slice: 17 creatures + 2 flex, zones Z1–Z3 + boss route, full boss loop, score screen |

---

## 2. Player Promise and Lore

You are a **scavenger** — a solo submersible pilot working a drowned world from a surface dock. No name, no face. The journal speaks in your voice.

You choose what to hunt, when to hunt it, how to end it, and what to do afterward. You are never rushed, never killed, never sent back to zero. What you spend is **time**.

The player should feel: *"I planned this expedition well." / "I read that creature correctly." / "I released it, and it paid off three days later." / "This boat is mine."*

**Lore delivery:** the manual's first page, shown once on a fresh install. Nothing else is explained up front. The Derelict is referred to only as *"a signal, not a machine"* until you kill it.

### Manual page 1 — "The Drowned World" (draft)

> *You were hired to work the drowned world. Nobody told you what happened to the cities below. The company pays by the part, and the parts come from things that used to be alive. You have a submersible, a net, a hull that has seen better days, and a calendar that does not stop.*
>
> *There is a signal under the reef. Nobody knows what it is. You are going to find out, or you are going to get paid, and either is a good day.*

---

## 3. Design Pillars

1. **The hunt is the game.** Every system exists to make the 8–15 turn fight interesting. If it doesn't, it's cut.
2. **Three endings, one choice.** Strike, Restrain, Overkill. Skill is reading which ending is achievable. The machine boss strips Restrain as the final exam.
3. **Time is the only currency with weight.** No death reset. Cycles spent are cycles gone.
4. **Every creature is content.** Variants share skeletons; rares are unique; the boss is the exam.
5. **The manual is the tutorial.** The game teaches by doing; the journal explains after the fact.
6. **Cosmetics are a real reward.** The decorated boat is the achievement, not a power fantasy.

---

## 4. The Four Resources

| Resource | Earned by | Spent on | Motivation |
| :--- | :--- | :--- | :--- |
| Time (cycles) | metronome | every action | Planner |
| Materials | hunting → refining parts | boat upgrades | Achiever |
| Money | selling subdued creatures | cosmetics | Decorator |
| Rarity | releasing subdued creatures | rare availability | Explorer |

Materials and money are separate tracks. Optimizing one does not optimize the other. Both complete the game.

---

## 5. Time and Calendar

**1 cycle = 1 day = 2 phases (Day, Night). 1 action per phase.**

Dock actions: Refine, Upgrade, Craft, Buy Cosmetic, Rest, Depart.
Field actions: Hunt, Rest at node, Surface, Flee.

### Rest

| Kind | Effect |
| :--- | :--- |
| **Dock Rest** | +40 Hull, 1 phase, no penalty |
| **Node Rest** | +30 Hull, 1 phase, **rough-sleep condition** on the next fight |
| **Empty-pool Rest** | +30 Hull, 1 phase, **no penalty** (nothing available at this node) |

Rough-sleep condition (random, one of):

| Condition | Effect |
| :--- | :--- |
| Drowsy | Strike damage −20% |
| Shaky | overkill margin halved |
| Exposed | incoming damage +25% |

Node Rest is how you cross a phase boundary in the field. It is doable, but it costs.

### Renewal

A creature returns on the **Day phase** of its renewal cycle. Subdued Night of cycle 3 with 3-cycle renewal → available Day of cycle 6. **Formula:** `ready = cycle_at_take + respawn[outcome]` (subdue/kill/overkill index; creature-flee uses subdue index).

The calendar reads as a schedule, not a table: *"The Trench Leviathan renews on cycle 14. It is cycle 9."*

---

## 6. Expedition Loop

```
DOCK ── refine / upgrade / craft / buy / rest
  └─ DEPART ── travel out (1–5 phases)
       ▼
   HUNTING NODE ── fight 1 … fight N (optional)
       │            node Rest (optional, penalized)
       └─ surface early at any point
       ▼
   RETURN ── travel back (1–5 phases)
       ▼
DOCK ── process loot
```

| Rule | Value |
| :--- | :--- |
| Max fights | 3 + Oxygen tier (3→6). Boss route = 1. |
| Travel each way | zone ladder: 1–5 phases (see §11) |
| Heavy penalty | Hull T3 **or** Cargo T3 → +1 phase each way on zones with travel ≥ 3 |
| Hull | **Persists across fights and across expeditions.** Dock arrival heals nothing free. Current Hull lives in `World.hull` (base 100); `FightState.hull` is a per-fight copy. |
| Early return | Normal return travel, no extra penalty, secured loot kept |

### Hull 0 — Emergency Ascent

Fight ends immediately. Keep nothing **from the current fight**. Loot secured from earlier fights is kept. Pay +1 phase **and** normal return travel. Surface to dock.

### Player Flee

Same as Emergency Ascent: nothing from the current fight, +1 phase, normal return travel still paid. **Flee is not a shortcut.**

### Creature Flee

Nothing kept from the current fight. Counts as **seen**. Returns after normal subdue-length renewal. Pressure Hook prevents it.

---

## 7. Loot Flow

**Loot is awarded immediately when a fight ends in Subdue, Kill, or Overkill**, into the expedition hold, before any Release/Sell choice and before the next encounter.

The game shows a per-fight line:

```
Secured: Shell Chip ×3, Gland Sac ×1
```

| Outcome | Loot |
| :--- | :--- |
| Subdue | Full table. Then choose Release or Sell. **Both keep the parts.** |
| Kill | Corpse table. No choice. |
| Overkill | Ruined table. No choice. |
| Flee / Ascent | Nothing from this fight. Earlier secured loot is unaffected. |

**Cargo** adds +1/+2/+3 parts to the **drop total**, applied to the primary drop line — not to every line.

At dock, parts refine into materials. **Tools cost parts. Upgrades cost materials.** Named keystones are used as-is.

### 7.1 Settlement and field feedback UX (M10.1)

Every field action leaves a one-line result; no screen change is unexplained. The status line is identical in terminal and window: terminal prints it after the frame; window renders it on cell row 29. It lives for one action and is cleared at the start of the next key, including no-ops.

**Subdue flow.**
1. `NAV_SUBDUE_INTRO` — art: modal over the last fight frame; cell: full screen:
   `SUBDUED <name>` / `Secured: <parts>` / `[C]ontinue`.
   Only `C`/`c` advances. `1`/`2`/`R`/`S` and other keys do nothing.
2. `NAV_SETTLE` — header `UNDERSANDED  SETTLE`:
   `Subdued <name>` / `Secured: <parts>`
   `[1] Release - parts kept; rare chance +8 where rares exist (cap +40); returns +15 Resolve`
   `[2] Sell - parts kept; +<sale> coins`
   Keys are **1/2**, never `R`/`S`: node `R`=Rest and `S`=Surface must not collide with an irreversible choice. No stale Rest hint.
3. After the choice, one status line:
   `Released <name> - parts kept; +15 Resolve next time.`
   `Sold <name> for <sale> coins - parts kept.`

**Field status copy.** The line names the event and the resource change:

| Event | Copy |
| :--- | :--- |
| Depart | `Departed to <zone> - travel <t> out, <t> back (+1 depart action).` |
| Hunt kill | `Killed <name>.` (the node's `Secured:` line carries the parts) |
| Hunt overkill | `Overkilled <name> - the rarest line is ruined.` |
| Creature flee | `The creature fled - no loot; it renews.` |
| Player flee | `You fled - no loot; returned to dock.` |
| Hull 0 | `Emergency ascent - Hull 0; returned to dock.` |
| Node Rest | `Rested at the node: +<n> Hull.` |
| Rough sleep | `Rough sleep (<condition>): <effect>.` |
| Dock Rest | `Rested at dock: +<n> Hull.` |
| Surface | `Returned to dock - travel <t> phases.` |
| No fights | `No fights left - surface or rest.` |
| Empty pool | `Nothing answers the hook here.` |
| Boss locked | `The Derelict is silent - <seen>/6 species seen.` |
| EQUIP refused | `No tool selected.` / `Tool is broken.` / `No charge left.` / `Tool is rigged - always on.` |

**Fight-ending copy** must survive the screen change: kill/overkill/flee/ascent/creature-flee use the status line above; subdue uses the settlement intro. The fight log remains the in-fight record. Kill/overkill status never duplicates the parts list: the node's `Secured:` line is the parts surface, so the boss kill fits the one-line status.

**Silent state is forbidden.** Release/Sell effects, wariness, grudge, rare chance, lockout, Heavy travel, sale price, rough-sleep condition, respawn availability, and phase/cycle must have a visible surface (status line, node/map line, help copy, or fight log). Heavy is included in the map's displayed travel cost.

**Help and hints.** Every screen footer shows `[?] Help`; dock/field screens show `[J]ournal` when a save is active. `?` opens the manual page for the screen. Pages are 1–9 (page 9 is Journal & Speed). Page map: DOCK 1 · MAP 5 · NODE 5 · FIGHT/SUBDUE/SUBDUE_POST 2 · SUBDUE_INTRO/SETTLE 3 · REFINE/UPGRADE 4 · CRAFT/TOOLS 6 · JOURNAL 9 · BUY/SCORE/BOAT/CREDITS 8 · LORE/MENU/SAVE_ERR 1. `manual.3` covers Release/Sell; `manual.5` covers rough sleep and phases; `manual.6` describes each tool; `manual.7` covers the boss gate; `manual.9` covers the Journal and Speed reveal.

The Esc menu remains M12; M10.1 leaves dock Esc=Save / q=Quit unchanged.

---

## 8. Combat

### 8.1 Player stats

| Stat | Value |
| :--- | :--- |
| Base Hull | 100 |
| Base Speed | **10** |
| Strike | 15–25 HP |
| Restrain | 10–18 Resolve |
| Base overkill margin | 10% of target max HP |
| Equipment slots | 1 |

### 8.2 Creature stats

Every creature has HP, Resolve, Speed, **Attack**, behavior, three drop tables, sale price, respawn timers, counter tool, and **subdue chance**.

Attack ranges: commons **6–9**, rares **9–12**, boss phase-based. Hull is the fight clock: ~100 ÷ attack ≈ the round budget.

### 8.3 Actions

| Action | Effect | Cost |
| :--- | :--- | :--- |
| Strike | damage HP | 1 turn |
| Restrain | damage Resolve, no HP | 1 turn |
| Equipment | activate equipped tool | 1 turn |
| Flee | end fight | 1 turn + 1 phase + return travel |

### 8.4 Turn order

Compare player Speed vs creature Speed each round. Faster acts first. **Ties go to the player.** Speed modifiers apply immediately when their condition is met.

### 8.5 The Coupling Rule

Regen pressures the bar you are pushing, gated on the other bar being high.

| Gate | Condition | Effect |
| :--- | :--- | :--- |
| **Thrash** | Resolve < 50% **and** HP > 50% | Resolve +5/round (default) — a fresh body resists restraint |
| **Despair** | HP < 30% **and** Resolve > 50% | HP +5/round (default) — a fresh will resists death |

Applied at end of round. **Universal baseline**; creature rows override the number.

**Consequence:** to Subdue, Strike HP to ≤50% first (kills Thrash), then Restrain. To Kill, Restrain Resolve to ≤50% first (kills Despair), then Strike. Both paths touch both bars — this is what forces the mid-fight switch.

### 8.6 Overkill

Let `margin = max_hp × margin_pct / 100`, `overshoot = damage beyond 0`.

| Result | Condition |
| :--- | :--- |
| **Kill** | HP ≤ 0 and overshoot **<** margin |
| **Overkill** | HP ≤ 0 and overshoot **≥** margin |

| Precision tier | Margin |
| :--- | :--- |
| 0 | 10% |
| 1 | 15% |
| 2 | 20% |
| 3 | 25% |

The **red zone is a warning display only**, marking HP where a maximum Strike could overshoot: `danger_hp = 25 − margin`. It shrinks visibly as Precision rises. It is not a trigger.

### 8.7 Behavior timing

Threshold **damage** is one-shot on crossing. Threshold **stat changes** (armor, speed, attack) persist while below the threshold.

### 8.8 Information model

Always visible: both bars, Hull, phase, equipped tool and its charge/broken state, combat log.
Hidden until a journal entry exists: exact creature Speed.
Revealed by tools: Sonar shows Speed and next action; Lure shows phase pattern and real targets.

**Seen** = a fight with that creature began. Fleeing still counts.

---

## 9. Outcomes

| Outcome | Trigger | Loot | Creature state | Rare effect |
| :--- | :--- | :--- | :--- | :--- |
| **Subdue** | Resolve ≤ 0, HP > 0, **chance roll succeeds** | full table | Release or Sell | — |
| **Kill** | HP ≤ 0, overshoot < margin | corpse table | gone 3× renewal | normal |
| **Overkill** | HP ≤ 0, overshoot ≥ margin | ruined table | gone 5× renewal | node lockout + global echo |
| Creature flee | creature escapes | none this fight | subdue-length renewal | normal |
| Player flee / Ascent | player choice / Hull 0 | none this fight | unchanged | normal |

### 9.1 Subdue Chance

| Role | Chance | Prompt |
| :--- | :--- | :--- |
| Common | **95** | silent auto-roll |
| Named | **80** | modal |
| Rare | **60** | modal |
| Boss | **−1** (cannot subdue) | never |

Prompt threshold is one module constant: `SUBDUE_PROMPT_BELOW = 90`. At or above → silent. Below → modal.

**Gate (all four must hold):** HP > 0 · Resolve ≤ 0 · `subdue_declined == false` · `subdue_chance ≥ 0`.

### 9.2 Resolution order

```
player action
  ├─ apply damage / effects
  ├─ death check ......... HP ≤ 0 → KILL or OVERKILL, fight ends
  ├─ subdue gate ......... Resolve ≤ 0 and HP > 0
  │    ├─ prompt or auto-roll
  │    ├─ success ........ SUBDUE, fight ends, creature does NOT act
  │    └─ failure ........ LAST SURGE, fight continues
  ├─ creature action ..... if fight still live
  ├─ end-of-round coupling
  └─ round++
```

On success the creature gets no parting hit. On failure it acts **that same round**, already surged.

### 9.3 The modal (rare / named only)

```
──────────────────────────────────────
  SUBDUE ATTEMPT
  Neon Ghost-Ray — 60% chance

  Failure triggers a Last Surge: its will
  partly returns, it hits harder and moves
  faster. The fight goes on.

  [A] Attempt   [F] Fight on   [Esc] Cancel
──────────────────────────────────────
```

| Choice | Effect |
| :--- | :--- |
| **A — Attempt** | consume one RNG draw, roll. Success → Subdue. Failure → Last Surge. |
| **F — Fight on** | set `subdue_declined = true`, return to combat. **Consumes no RNG.** |
| **Esc — Cancel** | identical to F. Esc is the keyboard alias. |

The modal keeps HP/Resolve/Hull visible so the decision is informed. It labels the decline actions plainly: `[F] Fight on / decline` and `[Esc] Decline`. It states the Last Surge numbers: `+25% Resolve, +25% Attack, +2 Speed (cap +6)`. M10.1 owns this copy.

If Thrash is live when you decline, log: *"You hold off. Its will begins to recover."*

### 9.4 Silent path (commons)

| Result | Log |
| :--- | :--- |
| Success | `Subdued Mystic Eel (95%).` — normal |
| Failure | `Subdue failed — Mystic Eel surges! (95%)` — **warn class** + art-mode screen shake |

No audio cue for failure. The 5% is felt through a loud line, not an interruption.

### 9.5 Last Surge

| Effect | Rule |
| :--- | :--- |
| Resolve restore | every surge: `res = (max_res * 25 + 99) / 100` (integer ceil) — M3 lever 2 |
| Attack | **+25 percentage points, once.** Never stacks. |
| Speed | +2 per surge, **capped at +6** |
| `subdue_declined` | stays false — the gate can re-fire |
| Log | one flavor line per surge |

Percentages **accumulate then apply once**: `atk_pct = 100 + 50 (Angler below 50%) + 25 (surged)`. Never chain multipliers.

**`max_res` includes grudge and wariness.** Mileel's +30 and release wariness +15 raise both `res` and `max_res` for that fight, so the 25% restore uses the fight's real maximum.

At 65%: P(≥2 failures) = 12.25%, P(≥3) = 4.3%. At 80%: 4%. At 95%: 5% get one surge.

### 9.6 What the risk actually is

Restrain never touches HP, so **it cannot cause overkill**. The real chain:

1. Resolve partly restores → more Restrain turns.
2. Creature acts more often, at +25% attack.
3. Hull drains → **Emergency Ascent risk** → current-fight loot lost, +1 phase, return travel.
4. Overkill risk rises **only if you abandon Subdue and switch to Strike** near the red zone — which is live, because coupling already made you Strike HP to ≤50%.

### 9.7 Release vs Sell

| Choice | Effect |
| :--- | :--- |
| **Release** | node rare chance **+8 pp** per release, bonus cap **+40 pp**, resets when a rare is encountered in that node. Additive to rare entries, commons renormalized. Creature returns **warier: +15 Resolve, next rematch only, no stack** — applied at the next fight start (`res` and `max_res` +15), then the wary bit clears. Parts kept. |
| **Sell** | sale price in coins. Normal renewal. Parts kept. |

Zones with 0 rares (the tutorial zone) have no rare effect from releasing. Intentional.

The settlement screen names the creature, shows `Secured: <parts>`, and states both effects exactly as §7.1. The player chooses with `1` (Release) or `2` (Sell); `R`/`S` remain node Rest/Surface and never trigger settlement. A successful subdue first shows `NAV_SUBDUE_INTRO` (`[C]ontinue`) so the outcome is never a silent screen change.

### 9.8 Overkill lockout

Any overkill (including on a common) zeroes **that node's** rare chance for **5 cycles**.

**Global echo:** each currently locked-out node reduces rare encounter chance by **5 percentage points globally**, redistributed to commons. A locked node's own rare chance is 0 regardless of other modifiers.

### 9.9 Why Kill exists

Subdue gives full loot plus a choice. Kill gives a worse table and no choice. Kill's incentive is **speed and safety** — a shorter fight spends less Hull. No exclusive corpse drops.

---

## 10. Equipment — One Slot

Chosen before the expedition. Crafted at dock (1 phase). Owned forever. **Tools cost parts.** Selecting the equipped tool is free — it is part of Depart, persisted in `World.tool_selected` (P22); a broken tool clears at the next Depart.

| Kind | Rule |
| :--- | :--- |
| **Activated** | **1 charge per expedition**, used via Equipment action, effect lasts the fight |
| **Rigged** | passive, always on while equipped, no charge |

| Tool | Kind | Cost (parts) | Effect | Counters |
| :--- | :--- | :--- | :--- | :--- |
| Electric Gland | Activated | Gland Sac ×3 | Stun 1 turn | Electric Eel, Brine Jelly, Anemone, Lantern-Jelly |
| Steel Plate Tool | Rigged | Plate Scrap ×3 | Negates armor; halves boss Cannon Volley | Tuna family, Barnacle, Wrasse, Derelict |
| Bioluminescent Lure | Activated | Glow Polyp ×2, Glass Pane ×1 | Reveals phase/real target; prevents blind & decoy | Ghost-Ray, Lantern-Jelly, Angler |
| Pressure Hook | Rigged | Hooked Barbel ×1, Shell Chip ×2, Coral Bud ×1 | Prevents flee | Mileel, Rust Tuna |
| Sonar Ping | Activated | Glass Pane ×2, Gland Sac ×1 | Reveals Speed + next action; prevents ink; shows Ghost-Ray flip | Glass Squid, Ghost-Ray, Derelict |
| Brine Net | Rigged | Brine Vial ×2, Shell Chip ×1 | Restrain ignores Shell and Phasing reduction | Coral Crab, Ghost-Ray |
| Coral Shield | Rigged | Coral Bud ×2, Plate Scrap ×1 | Negates discharge-type Hull damage | Electric Eel, Spark Anemone |

**Fragile tools:** at **Precision T2+**, a single incoming hit ≥15 Hull disables the equipped tool for the rest of the expedition.

**Grudges** — Named-only, overkill-only, family-based:

| Named | Trigger | Effect |
| :--- | :--- | :--- |
| Mileel | any Eel-family overkill this run | +30 Resolve |
| Tunisteel | any Tuna-family overkill this run | armor 50% → **30%** (flat) |

Steel Plate Tool negates grudge armor. (T2–T4 named creatures get grudges by the same rule, authored at M13.)

**"This run" = since the last Derelict kill (or game start).** The family-overkill mask persists in the save; killing the Derelict clears it (the run ends; the next run starts clean).

---

## 11. The Boat — Five Axes

Sequential tiers, bought at dock with **materials**, 1 phase each. Maxing all five is a **soft** constraint (material/time pressure). Only **Heavy** is a hard tradeoff.

| Axis | Effect (values are **cumulative totals per tier**, T2 replaces T1's total) | Tradeoff |
| :--- | :--- | :--- |
| Hull | max Hull **125 / 150 / 200** (base 100 +25 / +50 / +100 total) | Heavy at T3 |
| Precision | margin 10→15→20→25% | fragile tools at T2+ |
| Cargo | +1 / +2 / +3 parts per drop total (current-tier value) | Heavy at T3 |
| Oxygen | 3→4→5→6 fights per expedition (current-tier value) | none |
| Speed | +2 / +5 / +9 Speed total (player Speed 12 / 15 / 19) | none |

**Storage:** `World.boat[5]` holds **tier counts 0–3** (0 = base; zero-initialized World is the base boat). The effect values above are derived through const tables: Hull `100/125/150/200` · Speed `10/12/15/19` · Cargo `0/1/2/3` · Oxygen fights per expedition `3/4/5/6` · Precision margin `10/15/20/25`. **Max fights = `3 + boat[OXYGEN]` (3–6).**

**Heavy:** boat[Hull] == 3 **or** boat[Cargo] == 3 → +1 phase each way on zones with travel cost ≥ 3.

**Expertise gates:** purchasing an axis **T2** upgrade requires Expertise ≥ 2 in **every material type spent** on that purchase; **T3** requires Expertise ≥ 4. (T1 purchases have no gate.)

### Upgrade costs

| Axis | T1 | T2 | T3 |
| :--- | :--- | :--- | :--- |
| Hull | Chitin 3 | Chitin 6, Plate 2 | Chitin 10, Plate 4 |
| Precision | Gland 2, Lum 1 | Gland 4, Lum 2 | Gland 8, Lum 2 |
| Cargo | Brine 3, Coral 1 | Brine 6, Coral 2 | Brine 10, Coral 4 |
| Oxygen | Coral 3, Brine 1 | Coral 6, Brine 2 | Coral 10, Brine 4 |
| Speed | Glass 2, Gland 1 | Glass 2, Gland 2 | Glass 4, Gland 4, **Steel Fins ×2** |

Steel Fins is a keystone **part**, not a material.

### Cosmetics — 12 items

No functional benefit, ever. Bought at dock, 1 phase. **Start with 0 coins.** All items grayed with *"This is for an experienced adventurer."* Each zone milestone de-grays 3.

| Category | Item | Price | Unlock |
| :--- | :--- | :--- | :--- |
| Paint | Foam White | 150 | Zone Z1 milestone |
| Paint | Abyss Teal | 175 | Zone Z2 milestone |
| Paint | Leviathan Black | 200 | Zone Z3 milestone |
| Figurehead | Gull Skull | 150 | Zone Z1 milestone |
| Figurehead | Lantern Jaw | 175 | Zone Z2 milestone |
| Figurehead | Derelict Cog | 200 | Kill Derelict |
| Flag | Patched Pennant | 150 | Zone Z1 milestone |
| Flag | Reef Signal | 175 | Zone Z3 milestone |
| Flag | Trench Mark | 200 | Kill Derelict |
| Decal | Barnacle Stamp | 150 | Zone Z2 milestone |
| Decal | Glass Squid | 175 | Zone Z3 milestone |
| Decal | Boss Sigil | 200 | Kill Derelict |

Total: **2,100 coins**. (Zone milestone = **first arrival at that zone** ("Reach Z1/Z2/Z3"); T2–T4 zones unlock nothing new — the 12 items are fixed.)

---

## 12. Map and Zones — the travel-cost ladder

One home dock. Distance is expressed as **travel phases each way**. The tier band of a zone is its travel cost. **8 hunting zones** (wider, not narrow), plus the **boss route** at the far reach.

| # | Zone | Travel each way | Tier band | Role |
| :--- | :--- | :--- | :--- | :--- |
| Z1 | The Shallows | 1 | T1 | Tutorial. Commons only, 0 rares. |
| Z2 | The Reef | 2 | T1 | Commons + Named + 1 rare. Rares and Named introduced. |
| Z3 | Trench-Edge | 3 | T1 | Rare-dominant. Day = materials, Night = rares. |
| Z4 | Kelp Basin | 3 | T2 | T2 commons + Named. |
| Z5 | The Shelf | 4 | T2 | T2 rare-dominant. |
| Z6 | Wreck Line | 4 | T3 | T3 commons + Named. |
| Z7 | The Hollow | 5 | T3 | T3 rare-dominant. |
| Z8 | The Trench | 5 | T4 | T4 commons + rares. Deepest hunting zone. |
| D | The Derelict | 5 | boss | Boss only. Locked until **6 distinct non-boss creatures seen**. Node telegraphs *"Hull 150+ recommended."* |

Notes:

- The T1 band (Z1–Z3 + D) is the **demo slice**, content-complete at M11. Z4–Z8 are present as empty tables from M1 (schemas full-size) and populated at M13.
- Boss route cost 5 = far reach; the boss sits at the **end of the tier ladder** (after T4). One boss for the whole game.
- Heavy penalty (+1 phase each way) applies to any zone with travel ≥ 3: Z3–Z8 and D.
- A travel-5 expedition is a commitment: 5 out + fights + 5 back. **Departing is the only dock action charged; the return leg is travel phases only — no arrival action.**

**Respawn is per-zone, per-species instance.** Subduing Steel Tuna in Z1 does not touch the Z2 instance. Encounter tables renormalize over available creatures. Empty pool → safe Rest.

### Rare chance pipeline

1. Build candidate list from zone/phase pool, filtered by availability.
2. Empty → no encounter; Rest is safe.
3. If node locked → rare chance = 0.
4. Else: base rare weight + release bonus (cap +40 pp) − 5 pp per locked node, floor 0. **If base rare weight is 0, releases accrue no bonus there** (tutorial zones). **Clamp the total to 100.**
5. Scale rare rows to that total; commons fill the remainder. **Apportionment: largest-remainder** over integer weights (no drift to 0 / off-sum). If no rare candidates are available, the rare weight is redistributed to commons; if no candidates at all → empty pool (step 2).

---

## 13. Encounter Tables

Weights are per-zone per-phase; tables renormalize over available (off-cooldown) creatures. Base rare weight is the sum of the rare rows below.

### Z1 — The Shallows (rare chance 0%)

| Day | % | Night | % |
| :--- | --: | :--- | --: |
| Mystic Eel | 30 | Mystic Electric Eel | 40 |
| Steel Tuna | 30 | Mystic Eel | 30 |
| Rust Tuna | 20 | Rust Tuna | 15 |
| Kelp Crab | 10 | Kelp Crab | 10 |
| Spark Anemone | 10 | Spark Anemone | 5 |

### Z2 — The Reef

| Day | % | Night | % |
| :--- | --: | :--- | --: |
| Tunisteel | 15 | Mystic Electric Eel | 20 |
| Mystic Eel | 15 | Brine Jelly | 15 |
| Steel Tuna | 10 | Mystic Eel | 15 |
| Rust Tuna | 10 | Rust Tuna | 10 |
| Mileel | 10 | Kelp Crab | 10 |
| Kelp Crab | 10 | Chitin Barnacle | 10 |
| Chitin Barnacle | 10 | Coral Crab *(rare)* | 10 |
| Spark Anemone | 5 | Anemoniacus *(rare)* | 10 |
| Coral Crab *(rare)* | 5 | | |
| Anemoniacus *(rare)* | 10 | | |

### Z3 — Trench-Edge

| Day | % | Night | % |
| :--- | --: | :--- | --: |
| Ironclad Wrasse *(rare)* | 20 | Coral Crab *(rare)* | 10 |
| Coral Crab *(rare)* | 15 | Abyssal Lantern-Jelly *(rare)* | 15 |
| Rust Tuna | 20 | Neon Ghost-Ray *(rare)* | 15 |
| Kelp Crab | 20 | Glass Squid *(rare)* | 10 |
| Chitin Barnacle | 15 | Brine Angler *(rare)* | 15 |
| Freezing Perch *(rare)* | 10 | Brine Jelly | 15 |
| | | Chitin Barnacle | 10 |
| | | Freezing Perch *(rare)* | 10 |

**Z4–Z8 tables:** authored at M13 (full-game content). Schema identical: per-zone per-phase weight rows, rare rows summed as base rare weight. Balance rules in §20.

**Zone D:** boss only.

---

## 14. Creature Roster — Tier 1 (17 + 2 flex)

Full-game roster target: **52 creatures** (T1 17 + 2 flex + T2–T4 33; see §21). Tier 1 is fully specified here; T2–T4 rows are authored at M13 within these rules. Rows 18–19 are the **flex slots** — unique-band rares that double as the M2/M3 sim creatures.

### 14.1 Parts and materials

| Part | Refines into |
| :--- | :--- |
| Shell Chip | Chitin |
| Plate Scrap | Steel Plate |
| Gland Sac | Gland |
| Brine Vial | Brine |
| Coral Bud | Coral |
| Glow Polyp | Luminescence *(deep)* |
| Glass Pane | Glass *(deep)* |
| Hooked Barbel | keystone — used as-is |
| Steel Fins | keystone — used as-is |

### 14.2 Master stats

| # | Creature | Family | Role | Zones | Phase | HP | Res | Spd | Atk | Subdue | Sale | Respawn |
| :-- | :--- | :--- | :--- | :--- | :--- | --: | --: | --: | --: | --: | --: | :--- |
| 1 | Mystic Eel | Eel | common | Z1,Z2 | both | 70 | 80 | 10 | 6 | 95 | 20 | 3/9/15 |
| 2 | Mystic Electric Eel | Eel | common | Z1,Z2 | night | 80 | 100 | 16 | 7 | 95 | 30 | 3/9/15 |
| 3 | **Mileel** | Eel | named | Z2 | day | 80 | 140 | 12 | 8 | 80 | 40 | 4/12/20 |
| 4 | Steel Tuna | Tuna | common | Z1,Z2 | both | 120 | 70 | 6 | 8 | 95 | 20 | 3/9/15 |
| 5 | Rust Tuna | Tuna | common | Z1,Z2,Z3 | both | 80 | 60 | 8 | 7 | 95 | 15 | 3/9/15 |
| 6 | **Tunisteel** | Tuna | named | Z2 | day | 140 | 100 | 5 | 9 | 80 | 40 | 4/12/20 |
| 7 | Kelp Crab | Crab | common | Z1,Z2,Z3 | both | 100 | 90 | 8 | 7 | 95 | 20 | 3/9/15 |
| 8 | Brine Jelly | Jelly | common | Z2,Z3 | night | 60 | 110 | 10 | 6 | 95 | 20 | 3/9/15 |
| 9 | Chitin Barnacle | Barnacle | common | Z2,Z3 | both | 130 | 50 | 3 | 6 | 95 | 15 | 3/9/15 |
| 10 | Spark Anemone | Anemone | common | Z1,Z2 | both | 90 | 70 | 4 | 6 | 95 | 20 | 3/9/15 |
| 11 | Coral Crab | Crab | rare | Z2,Z3 | both | 160 | 120 | 5 | 10 | 60 | 55 | 6/18/30 |
| 12 | Abyssal Lantern-Jelly | Jelly | rare | Z3 | night | 90 | 130 | 11 | 9 | 60 | 55 | 6/18/30 |
| 13 | Neon Ghost-Ray | Ray | rare | Z3 | night | 100 | 110 | 18 | 10 | 60 | 60 | 6/18/30 |
| 14 | Glass Squid | Squid | rare | Z3 | night | 100 | 130 | 14 | 9 | 60 | 65 | 6/18/30 |
| 15 | Brine Angler | Angler | rare | Z3 | night | 110 | 100 | 9 | 10 | 60 | 50 | 6/18/30 |
| 16 | Ironclad Wrasse | Wrasse | rare | Z3 | day | 150 | 140 | 7 | 11 | 60 | 70 | 6/18/30 |
| 17 | **The Derelict** | Boss | boss | D | both | 300 | — | 7→12 | 10→15 | −1 | — | 20/40 |
| 18 | **Anemoniacus** *(flex)* | Anemone | rare | Z2 | both | 95 | 80 | 7 | 9 | **65** | 50 | 6/18/30 |
| 19 | **Freezing Perch** *(flex)* | Perch | rare | Z3 | both | 105 | 95 | 13 | 10 | **65** | 55 | 6/18/30 |

Role subtotals (rows 1–17): **8 commons, 2 named, 6 rares, 1 boss** = 17. Rows 18–19 fill the 2 flex slots as unique-band rares (§21.1) and are the M2/M3 sim creatures.

### 14.3 Behaviors

| Creature | Behavior |
| :--- | :--- |
| Mystic Eel | Despair override **+8**. Tutorial creature, learnable bare. |
| Mystic Electric Eel | Thrash override **+8**. **Discharge:** one-shot 8 Hull when Resolve crosses below 50%. |
| Mileel | Despair override **+10**. **Flees next turn if a single hit deals >30% max HP (24).** Grudge +30 Resolve. |
| Steel Tuna | **Armor:** Strike 60% unless Plate. HP<30% → Speed +4. |
| Rust Tuna | **Armor:** Strike 80%. HP<30% → flees next turn. |
| Tunisteel | **Heavy Armor:** Strike 50% unless Plate (grudge → 30%). HP<30% → Speed +6. |
| Kelp Crab | Thrash override **+6**. |
| Brine Jelly | Despair override **+10**. |
| Chitin Barnacle | HP<50% → gains Armor (Strike 70%). **Stationary.** |
| Spark Anemone | **Discharge:** one-shot 10 Hull when HP crosses below 50%. **Stationary.** |
| Coral Crab | **Shell:** Restrain 50% unless Brine Net. Thrash override **+12**. |
| Abyssal Lantern-Jelly | Resolve<50% → blinds next Strike (50%) unless Lure. Despair override **+12**. |
| Neon Ghost-Ray | **Phasing:** Solid/Phase every 2 rounds. Solid: Strike works, Restrain 50%. Phase: Strike misses, Restrain full. HP<30% → stays Phase. |
| Glass Squid | **Ink:** every 3 rounds randomizes next combat action (never Flee) unless Sonar. Resolve<50% → Speed +6. |
| Brine Angler | Round 1: Strike hits decoy (miss) unless Lure. HP<50% → Attack +50%. |
| Ironclad Wrasse | HP<30% → gains Armor (Strike 50%) + Speed +4. Day-side Glass source. |
| Anemoniacus | Thrash override **+10**. **Discharge:** one-shot 10 Hull when HP crosses below 50%. |
| Freezing Perch | Despair override **+8**. **Flees next turn if a single hit deals >20% max HP (21).** |
| The Derelict | Machine. No Resolve. See §15. |

### 14.4 Drops (parts)

| Creature | Subdued | Killed | Overkilled |
| :--- | :--- | :--- | :--- |
| Mystic Eel | Shell Chip ×3, Gland Sac ×1 | Shell Chip ×2 | Shell Chip ×1 |
| Mystic Electric Eel | Gland Sac ×3, Shell Chip ×1 | Gland Sac ×1, Shell Chip ×1 | Gland Sac ×1 |
| Mileel | Gland Sac ×4, Shell Chip ×2, **Hooked Barbel ×1** | Gland Sac ×2, Shell Chip ×1 | Gland Sac ×1 |
| Steel Tuna | Plate Scrap ×3, Shell Chip ×1 | Plate Scrap ×2 | Plate Scrap ×1 |
| Rust Tuna | Plate Scrap ×2, Shell Chip ×2 | Shell Chip ×2 | Shell Chip ×1 |
| Tunisteel | Plate Scrap ×4, Shell Chip ×2, **Steel Fins ×2** | Plate Scrap ×2, Shell Chip ×1 | Plate Scrap ×1 |
| Kelp Crab | Coral Bud ×2, Shell Chip ×2 | Coral Bud ×1, Shell Chip ×1 | Shell Chip ×1 |
| Brine Jelly | Brine Vial ×3, Shell Chip ×1 | Brine Vial ×1, Shell Chip ×1 | Brine Vial ×1 |
| Chitin Barnacle | Shell Chip ×4, Coral Bud ×1 | Shell Chip ×2 | Shell Chip ×1 |
| Spark Anemone | Gland Sac ×2, Shell Chip ×1 | Gland Sac ×1, Shell Chip ×1 | Gland Sac ×1 |
| Coral Crab | Coral Bud ×3, Shell Chip ×2 | Coral Bud ×1, Shell Chip ×1 | Shell Chip ×1 |
| Abyssal Lantern-Jelly | Glow Polyp ×2, Brine Vial ×3 | Glow Polyp ×1, Brine Vial ×1 | Brine Vial ×1 |
| Neon Ghost-Ray | **Glow Polyp ×4**, Brine Vial ×2 | Glow Polyp ×1, Brine Vial ×1 | Brine Vial ×1 |
| Glass Squid | **Glass Pane ×4**, Brine Vial ×2 | Glass Pane ×1, Brine Vial ×1 | Brine Vial ×1 |
| Brine Angler | Glow Polyp ×2, Brine Vial ×2 | Glow Polyp ×1, Brine Vial ×1 | Brine Vial ×1 |
| Ironclad Wrasse | Plate Scrap ×3, Coral Bud ×2, **Glass Pane ×2** | Plate Scrap ×2, Coral Bud ×1 | Plate Scrap ×1 |
| Anemoniacus | Glow Polyp ×2, Coral Bud ×2 | Gland Sac ×1, Coral Bud ×1 | Coral Bud ×1 |
| Freezing Perch | Brine Vial ×3, Plate Scrap ×1 | Brine Vial ×1, Plate Scrap ×1 | Brine Vial ×1 |
| The Derelict | — | Plate Scrap ×5, Gland Sac ×3, Glow Polyp ×3, Glass Pane ×2, Coral Bud ×2 | Plate Scrap ×2, Gland Sac ×1 |

### 14.5 Counter tools

| Creature | Counter |
| :--- | :--- |
| Mystic Eel | none |
| Mystic Electric Eel | Electric Gland (stun) or Coral Shield (discharge) |
| Mileel | **Pressure Hook** |
| Steel Tuna / Tunisteel / Chitin Barnacle / Ironclad Wrasse | Steel Plate Tool |
| Rust Tuna | Pressure Hook or Steel Plate Tool |
| Kelp Crab / Coral Crab | Brine Net |
| Brine Jelly | Electric Gland |
| Spark Anemone | Coral Shield or Electric Gland |
| Abyssal Lantern-Jelly | Bioluminescent Lure |
| Neon Ghost-Ray | Sonar Ping, Lure, or Brine Net |
| Glass Squid | Sonar Ping |
| Brine Angler | Bioluminescent Lure |
| Anemoniacus | Coral Shield or Electric Gland |
| Freezing Perch | Pressure Hook |
| The Derelict | Steel Plate Tool or Sonar Ping |

---

## 15. The Derelict

Machine. **No Resolve.** Restrain disabled with the journal line: *"The machine has no will to break."*

| Phase | HP band | Speed | Attack |
| :--- | :--- | :--- | :--- |
| 1 | 300 → 200 | 7 | 10/round |
| 2 | 200 → 100 | 10 | **Cannon Volley 15 every 2 rounds** (replaces standard) + axis variant |
| 3 | 100 → 0 | 12 | 15/round |

Steel Plate Tool halves Cannon Volley. **Boss defeat** for credits, score, Field Record, `journal.19`, `runReset`, and `boss_kills` means **Kill or Overkill**; Overkill still uses the 40-cycle respawn, Kill 20.

**Phase 2 adapts to your dominant boat axis.** Tiebreak: Hull > Precision > Cargo > Oxygen > Speed. All-zero → The Armor.

| Axis | Identity | Behavior |
| :--- | :--- | :--- |
| Hull | **The Armor** | Strike 50% unless Steel Plate Tool |
| Precision | **The Sliver** | full damage odd rounds, 25% even rounds |
| Cargo | **The Hoard** | jettisons the first non-empty non-keystone hold slot every 3 rounds |
| Oxygen | **The Drown** | after round 10, flood damage +5 Hull per round beyond 10 |
| Speed | **The Blur** | acts first always; double-strike every 3rd round |

One silhouette; the Armor identity is the base ramp and the other four identities are palette-ramp recolors. **This is the replay incentive** — the 5 Phase-2 variants are the multi-boss experience of the whole game.

Boss gate: **6 distinct non-boss creatures seen**. Node telegraphs *"Hull 150+ recommended."*

**Feasibility arithmetic (binding, see §21.3):** ~15 Strike actions to clear 300 HP; incoming ≈155–170 (≈140–150 with Steel Plate), worst variant ~200. Minimalist-T4-proper (Hull 150 + Plate) must win **≥50%** of policy sims; max-Hull ≥90%.

---

## 16. The Dock

Every action costs 1 phase.

| Action | Effect |
| :--- | :--- |
| Refine | convert **all parts of one type** → materials; +1 expertise in that type |
| Upgrade | spend materials on one axis tier |
| Craft | build one tool from parts |
| Buy cosmetic | spend coins |
| Rest | +40 Hull |
| Depart | begin travel |

### Expertise 0–5, per material type

| Level | Effect |
| :--- | :--- |
| 0 | 1 part → 1 material |
| 1 | 1 part → 2 |
| 2 | **unlocks boat T2 upgrade purchases** in this material |
| 3 | 1 part → 3 |
| 4 | **unlocks boat T3 upgrade purchases** in this material |
| 5 | deep materials handled without loss |

**Deep materials** (Luminescence, Glass) lose 1 material per part below Expertise 5. Commons have no loss.

**A Refine always grants +1 expertise, even when the computed deep yield is 0** (P22). Refining deep parts below E5 at a loss is the intended expertise investment, never a refusal case; the yield formula is not clamped. Refusing an action (insufficient parts/materials/coins, unmet expertise gate) costs **no phase and no RNG**; a successful Refine/Upgrade/Craft/Buy costs exactly 1 phase.

---

## 17. Economy

### Upgrade completion — all five axes to T3

| Material | Total | Parts at E3 |
| :--- | --: | :--- |
| Chitin | 19 | Shell Chip ×7 |
| Steel Plate | 6 | Plate Scrap ×2 |
| Gland | 21 | Gland Sac ×7 |
| Luminescence | 5 | Glow Polyp ×3 |
| Brine | 26 | Brine Vial ×9 |
| Coral | 26 | Coral Bud ×9 |
| Glass | 8 | Glass Pane ×4 |
| **Total** | **111** | **41 parts** + Steel Fins ×2 |

Pre-M15 planning prior: typical hunt drops 3–6 parts → **~12–15 hunts to max the boat**, assuming Expertise investment. Dock phases (refining, upgrading, crafting) are additional; a focused run was estimated at ~3 in-game weeks. T2/T3 purchases are Expertise-gated (E2/E4 in each material spent, §16) — the refining phases that raise expertise were part of the estimate. **These fast-run figures are historical, not gates:** M15 measured S3 below (CASUAL median 562.5 days to boat T3).

**Pace is sacred.** Deep drops are enriched (Squid Glass Pane ×4, Ghost-Ray Glow Polyp ×4, Wrasse Glass Pane ×2) and deep costs reduced (Lum 5, Glass 8) so the deep axes need roughly one Squid and one Ghost-Ray, not a month of grinding.

### Cosmetic completion

12 × ~175 = **2,100 coins**. Common sale average **24**. The pre-M15 planning prior was ≈ 88 common sales ≈ 29 short expeditions ≈ **~73 in-game days**; full 100% was estimated at **≈3 in-game months**. These are historical estimates, not gates. Rare sales and Oxygen accelerate completion; M15 measured a 100% median of **1956 days** (CASUAL seeds 0–15).

### Material sources

| Material | Common sources | Rare sources |
| :--- | :--- | :--- |
| Chitin | all T1 commons | — |
| Steel Plate | Steel Tuna, Rust Tuna, Tunisteel | Wrasse, Derelict |
| Gland | Eel, Electric Eel, Mileel, Anemone | Derelict |
| Brine | Brine Jelly | Lantern-Jelly, Ghost-Ray, Squid, Angler |
| Coral | Kelp Crab, Barnacle | Coral Crab, Wrasse, Derelict |
| Luminescence | — | Lantern-Jelly, Ghost-Ray, Angler, Derelict |
| Glass | — | Squid, Wrasse, Derelict |

Only Luminescence and Glass are rare-gated. They gate Precision and Speed — the "deep hunter" axes — which puts the release loop on the critical path to the best builds.

The full game adds T2–T4 sources for every material (M13 re-derives this table); no material may become unobtainable, and deep materials keep at least one rare source per relevant tier band.

### M15 normal-route measurement with proven 100% (binding, P43)

M15 measures normal-route economy, pacing, S3, per-tier fights, and boss feasibility. **CASUAL seed sweep 0–15 completed all 16 runs at 100%**, so the full set (boat T3×5, 12 cosmetics, Derelict, 52 journal, 5 legends) is proven by simulation. Measured medians: boat T3 **562.5 days** (253–1387), 100% **1956 days** (1402–7155), dead days 0. These measured values replace the §17 fast-run priors as the S3 baseline; the old ~21-day boat, ~73-day cosmetics, and ~3-month 100% figures are historical planning estimates, **not gates**. AGGRESSIVE is report-only; it reaches 0/16 boat T3 at a 10,000-day cap and is documented as a policy limitation, not a data failure. The measured full-run close spends exactly 111 materials + Steel Fins ×2 per completed run.

**Subdue policy:** release rares; sell commons and Named. Both choices retain the parts; no recipe reservation changes the policy. Release is the rare-chance showcase loop.

**Measurement roles:** CASUAL is the completion/S3 policy; AGGRESSIVE is report-only. Journal/legend viewing costs no phase; the simulator marks them when it visits/reads them.

**Time:** 1 cycle = 1 day = 2 phases. Report both days/cycles and `field_phases`; pacing targets use days, dead-day telemetry uses phases.

**Dead day:** a phase where every reachable Z1–Z8 zone has no encounter opportunity. An opportunity exists only when `encounter.apportion` returns `n > 0` **and** the sum of returned weights is `> 0` (same predicate as `rollEncounter`); a rare-only pool with `rareChance == 0` or full rare lockout is empty. All Z1–Z8 stay in the denominator even if the policy avoids them; the boss route counts only while the gate is open and the boss is undefeated, and never masks a dead day. Travel and dock actions are not opportunities.

**Telemetry:** per zone (Z1–Z8; boss separately) and phase, record encounters, empty-pool phases, phases spent, common/named/rare counts, and `rare_reachable_locked` (rare row present but `world.available` false or `rareChance == 0`). Derive availability through `encounter.apportion` + `world.available`, never through a second approximation. Material income is ids 1–7; keystone parts 8–12 are report-only and are not indexed through `World.materials`.

**Tuning:** `data.z98` numbers only (encounter weights, sale prices within §21.3 bands, drop counts within §21.5), with `fallback_rows.zig` and `defs_golden.txt` regenerated. Spec-fixed values and the coupling rule are untouched. M15 re-runs `TIER_M14` (not `TIER_M13` alone) after every tuning batch.

---

## 18. Manual and Journal

**Manual:** HTML 4.0 on the CD. Numbered pages, one mechanic per page, worked examples. Pages: 1 The Drowned World · 2 The Hunt · 3 Drops & Loot · 4 Refinement · 5 Calendar · 6 Equipment · 7 The Signal · 8 Cosmetics & Score · 9 Journal & Speed · Legends. Page 3 covers Release/Sell, page 5 covers rough sleep and phase costs, page 6 describes each tool, page 7 covers the boss gate, and page 9 covers journal unlock, `*NEW*`, and the Speed reveal.

**Legends page:** Named creatures as *unconfirmed sightings — investigate if you can.* **2 entries in T1** (Mileel, Tunisteel); each T2–T4 Named adds one at M13, for **5 total** (`legend.1..5`). The Legends view is an in-game screen reachable from the Journal list with `[L]` (`NAV_LEGENDS=29`); `Esc` returns to the Journal. No locations, no stats, no tips.

**Journal:** reactive, never proactive. **19 entries in T1** (18 non-boss + 1 boss, incl. 2 flex), full game = one per creature (**52**). One paragraph each, first-person, past tense, observational. **Non-boss entry is written when the first fight with that creature ends (any outcome, including Hull-0 ascent, player flee and creature flee).** Boss entry unlocks after the first defeat (Kill or Overkill). Entries are keyed `journal.<def_index + 1>` in load order (boss = `journal.19` at index 18; M13 rows are `journal.20..52` at indices 19–51). Unlocks live in `World.journal_mask` (persisted); a separate **`journal_viewed`** mask (persisted, additive optional save key) drives the "New entry" indicator until the entry is opened. The list shows 19 entries per page; `[`/`]` change page, `Page n/N` is shown, and `1-9/a-j` select within the page. `[L]` opens the Legends view. `J` opens the Journal screen; no popups.

**Zone flavor:** one paragraph per zone, keyed `zone.<zone_index + 1>` (Z1..Z8 = 1..8, D = 9); rendered on the node screen for the current zone. T1 authors Z1–Z3 and D (4); Z4–Z8 at M13.

**Tooltips:** only two, first time each mechanic appears —
*"Restrain damages Resolve, not HP."* / *"Past the red zone is overkill. It costs you the rare."*

**Discoverability (M10.1):** every screen footer shows `[?] Help`; dock and field screens show `[J]ournal` when a save is active. The page map is in §7.1. `SPD ??` is explained on page 9 (journal) and page 2 (Sonar).

---

## 19. Scoring and the End

Boss defeated (Kill or Overkill) → credits → score screen → **the game continues**, returning to the dock with normal D-route travel.

Three panels:

| Panel | Behavior |
| :--- | :--- |
| **Field Record** | Written **once** on the first Derelict defeat (Kill or Overkill). Never overwritten. |
| **Variants Seen** | 5-bit mask. **Bit set when Phase 2 is entered** — survives a later ascent. Shown as `3 / 5`, unseen grayed. |
| **Last Run** | Overwritten each engagement: cycles, Phase 2 identity, outcome, actions (`FightState.actions`, combat actions), Hull spent. Plus lifetime boss kills. |

Field Record fields: cycles elapsed · time in the field · creatures seen /N · rares seen /N · bosses killed /1 · final boss Phase 2 · subdued/killed/overkilled · expertise per material · money earned · cosmetics /12 · **the boat, rendered in full, decorated**. (time in the field = `World.field_phases`, total phases played; excluded from byte-identity goldens) The decorated boat is frozen with the record: it uses the cosmetic ownership mask captured on the first defeat, so later purchases do not change it.

Closing line: *"Thank you for playing. The ocean is still there."*

---

## 20. First Run

```
1. Resolve exe directory; probe writability
2. Look for save0.dat
   ├─ valid    → load → main menu
   ├─ corrupt  → error screen → backup slot / fresh
   └─ absent   → FRESH INSTALL
3. FRESH INSTALL: full-screen text (terminal renderer regardless of art availability)
   → manual page 1 → [Enter] Begin
   → initialize world, dock, 0 coins, 0 journal entries
   → dock (art if available, else terminal)
4. First action is Depart → Z1
```

Initial save creation is **world initialization**, not an autosave. There is no autosave at any point.

Fresh install never shows the start menu: page 1 goes straight to world init, then the dock (P25/R3). The start menu (`Continue / New Game / Options / Quit`) appears only on a boot where a save exists; `Options` stays greyed until M12. `New Game` on an existing save asks *"Erase this save? [Y] [N]"*; confirming runs world initialization again without repeating page 1 (P25/R4).

---

## 21. Full-Game Content Model (T2–T4)

The 4-tier game is the deliverable; the demo gate is a mid-project checkpoint. T2–T4 content is authored at M13 under these rules (the T1 rows above are the worked example).

### 21.1 Variant taxonomy

Creatures come in **families**; a family shares a skeleton. Variants change behavior, color (ramp), and drop table.

| Tier of member | Naming | Example | Role |
| :--- | :--- | :--- | :--- |
| Base | `[Family]` | Mystic Eel | Teaches the tier's mechanic |
| Behavior variant | `[Adjective] [Family]` | Mystic Electric Eel | Same skeleton, different bar emphasis |
| Named | `[Compound]` | Mileel | Unique keystone drop, family grudge |
| Rare | `[Adjective] [NewFamily]` | Neon Ghost-Ray | Unique silhouette, rare-dominant zones |
| Boss | `The [Noun]` | The Derelict | **One per game** (see below) |

**Name generators:** adjectives = {Mystic, Steel, Neon, Glass, Coral, Rust, Abyssal, Brine, Trench, Sunken, Hollow, Chitin}; families = {Eel, Tuna, Crab, Jelly, Ray, Angler, Kelp, Squid, Barnacle, Wrasse}. **120 combinations.** Authoring will not run out. **Rares are unique per tier band** (never shared across bands): prefer invented species names in the style of *Anemoniacus* / *Freezing Perch*; the adjective×family generator is the fallback when inspiration fails. Sharing within one band's zones is allowed to fill tables.

**Family → base silhouette map (frozen; no new bases in T2–T4):**

| Family | Base | Family | Base |
| :--- | :--- | :--- | :--- |
| Eel | `eel00` | Angler | `angler00` |
| Tuna | `tuna00` | Kelp | `crab00` (kelp recolor) |
| Crab | `crab00` | Squid | `squid00` |
| Jelly | `jelly00` | Barnacle | `barn00` |
| Ray | `ray00` | Wrasse | `wrasse00` |
| Anemone (singletons) | `anem00` | Perch | `tuna00` (icy recolor) |
| Boss | `boss00` | | |

"Unique silhouette" for rares means a **recolor within the family base**; boat cosmetic overlays are separate. No per-creature overlay exists (P35 D1).

**One boss per game.** No tier bosses. The Derelict's 5 adaptive Phase-2 variants are the multi-boss experience. T2–T4 have **Named** members as their apex fights.

### 21.2 Per-tier roster shape

Each tier band authors: **5 base/variant commons + 1 Named + 5 rares** = 11 creatures. Full game = T1 17 + 2 flex + T2–T4 33 = **52 creatures**. Tier-1 has 17 (richer, it is the tutorial tier and the demo). M13 authors exactly **33 rows** for T2–T4: ids 20–52, load-order indices 19–51 appended after the boss at index 18.

### 21.3 Stat scaling rules

| Value | T1 | T2 | T3 | T4 |
| :--- | :--- | :--- | :--- | :--- |
| Creature HP | 60–160 | 100–180 | 140–200 | 180–220 |
| Creature Resolve | 50–140 | 70–150 | 90–150 | 100–150 |
| Speed | 3–18 | 3–18 | 3–18 | 3–18 |
| Attack | commons 6–9, rares 9–12 | same | same | same |
| Subdue chance | 95 common / 80 named / 60 rare | same | same | same |
| Sale price | 10–70 | 20–80 | 30–90 | 40–100 |
| Respawn (sub/kill/over) | common 3/9/15, named 4/12/20, rare 6/18/30 | same | same | same |

**Fight length gate: ≤12 player actions at T1/T2, ≤14 at T3, ≤15 at T4** (subdue path = Strike HP to ≤50%, then Restrain Resolve to 0; avg ≈20/round Strike, ≈14/round Restrain). Depth reads as *endurance* — the Hull/oxygen clock is the pressure at T3/T4, not damage numbers. Damage ranges (Strike 15–25, Restrain 10–18) are **global and never creep**; tier difficulty comes from stats and behaviors.

**M13.1 measurement (binding):** the action/ascent gate is measured with the
prepared-player policy in §25.9 (counter tool, kill/subdue choice), not the
naive Strike/Restrain loop. `bar-switch >0` applies only to subdue/flee
outcomes; pure kill/overkill is exempt. No row, behavior, or mechanic is cut
to meet the gate; if prepared play still fails, STOP and approve stat or
content changes before editing.

Worked arithmetic (mid-band, actions ≈ HP/40 + Res/14):

| Tier | HP / Res mid-band | Expected subdue actions | Gate |
| :--- | :--- | :--- | :--- |
| T1 | 70 / 95 | ~2 + 7 = 9 | ≤12 |
| T2 | 140 / 110 | ~4 + 8 = 12 | ≤12 |
| T3 | 170 / 120 | ~4 + 9 = 13 | ≤14 |
| T4 | 200 / 125 | ~5 + 9 = 14 | ≤15 |

**Boss carry-over (the T4 ceiling — this is the balance constraint).** The Derelict must be beatable right after a **minimalist T4-proper loadout**: Hull 150 (telegraph minimum), Speed 15, Precision 15, one rigged tool = Steel Plate. Boss = 300 HP ÷ ~20/action ≈ **15 Strike actions** (Restrain disabled). Incoming ≈ P1 50 + P2 volleys 30–45 + P3 75 ≈ **155–170**, or ≈140–150 with Steel Plate; variant penalties (Blur double-strikes, Sliver slows the kill, Drown +25) push the worst case to **~200**. So: Hull 150 survives only with plate + favorable variant + a full-Hull entry; Hull 200 clears with margin. **Gate:** after T4 authoring, a boss-feasibility sim (fixed policy + seed set, minimalist loadout) must show kill rate **≥50% at Hull 150 + Plate** and **≥90% at max Hull**; M15 re-runs it after tuning. If T4 rows push the boss out of reach, move T4 bands or boss numbers (spec amendment) — never player damage.

**M15 Task 3 re-run (P43, recorded).** Prepared M13_SIM worst-seed actions: T2 ≤12 (max 12), T3 ≤14 (max 14), T4 ≤15 (max 15); ascent ≤15% and bar-switch checks pass. Boss Armor rerun: Hull 150 + Steel Plate **2975/3200 = 92.9%** (≥50%); Hull 200 **3200/3200 = 100%** (≥90%). Variants 1–4 remain report-only. No §21.3 gate changed.

#### M13.1 approved exceptions (option A)

The M13.1 prepared-player gate exposed 9 of the 33 T2–T4 rows; the user
approved **option A**, which keeps every row, behavior, and mechanic and applies
exactly the following row/behavior/tool changes. These are the **only** approved
§21.3 band exceptions; no other row changes. (IDs 26, 40, and 51 also change
but stay inside §21.3 and are not exceptions.)

| Row | Tier | Field | New value | §21.3 band | Exception |
| :-- | :-- | :--- | --: | :--- | :--- |
| 30 | T2 | Creature HP | 90 | 100–180 | T2 HP below minimum |
| 30 | T2 | Creature Resolve | 60 | 70–150 | T2 Resolve below minimum |
| 30 | T2 | Attack (rare) | 8 | rares 9–12 | rare Attack below minimum |
| 37 | T3 | Creature HP | 120 | 140–200 | T3 HP below minimum |
| 37 | T3 | Creature Resolve | 70 | 90–150 | T3 Resolve below minimum |
| 37 | T3 | Attack (rare) | 8 | rares 9–12 | rare Attack below minimum |
| 41 | T3 | Creature HP | 120 | 140–200 | T3 HP below minimum |
| 41 | T3 | Creature Resolve | 70 | 90–150 | T3 Resolve below minimum |
| 41 | T3 | Attack (rare) | 6 | rares 9–12 | rare Attack below minimum |
| 48 | T4 | Creature HP | 160 | 180–220 | T4 HP below minimum |
| 48 | T4 | Creature Resolve | 80 | 100–150 | T4 Resolve below minimum |
| 52 | T4 | Creature HP | 140 | 180–220 | T4 HP below minimum |
| 52 | T4 | Creature Resolve | 70 | 100–150 | T4 Resolve below minimum |
| 45 | T4 | `despair_regen` | 6 (was 12) | n/a | behavior value change, not a stat band |

**Phasing Brine counter-tool change.** The three `F_PHASING` rows **30, 37, 48**
move `counter_tool` from 6 (Sonar Ping) to 2 (Brine Net). This is a content
change, not a stat band: §14.5 permits Brine Net for the Neon Ghost-Ray family
(alongside Sonar and Lure), and Brine Net removes the Shell/Phasing Restrain
reduction that Sonar does not. It does not cut Sonar or Phasing.

### 21.4 Behavior composition rules

- Every creature uses only the existing rule-VM effect vocabulary (§24.6): REGEN_RES, REGEN_HP, HULL_DMG, SET_ARMOR, SET_FLEE, SET_BLIND, SET_INK, ADD_SPEED, MULT_ATK, MISS_STRIKE.
- At least one **bar-switch pressure** per creature (Thrash/Despair override or threshold behavior).
- At most one "signature" trick per creature beyond the coupling pressure (decoy, phasing, ink, discharge, shell…).
- Named creatures: unique keystone drop (used as-is) + family grudge (overkill of any family member this run).
- Stationary flag allowed (cannot flee) as in T1.

### 21.5 Drop and economy rules (M13 re-derivation)

- Parts vocabulary: the 9 base parts (§14.1) plus up to 3 new keystone parts (one per T2–T4 Named; MAX_PARTS 14). Keystones are drop-only and never required by tools, so §17's 111+2 economy totals are unchanged.
- Deep sources spread: every material has ≥1 common source OR ≥2 rare sources in the tier band that needs it.
- The §17 arithmetic must close for the full run: total boat cost 111 materials + 2 Steel Fins stays fixed (boat is global, not per-tier). M15 verifies full-run pacing with sims.
- Sale prices rise with tier (§21.3) so cosmetic completion does not slow down in late tiers.

### 21.6 Zone assignment

Z4 (Kelp Basin, T2 commons+named) · Z5 (The Shelf, T2 rares) · Z6 (Wreck Line, T3 commons+named) · Z7 (The Hollow, T3 rares) · Z8 (The Trench, T4 commons + rares). Named creatures appear in their band's commons zone (day-weighted). Rares appear in the band's rare zone and bleed at low weight into the commons zone (≤10%).

---

---

# PART II — THE IMPLEMENTATION

## 22. Constraints and Architecture

| Constraint | Value |
| :--- | :--- |
| OS | Win98SE / ME, PE32, **no-CRT** |
| Graphics | DirectDraw7, **windowed** (`DDSCL_NORMAL`) |
| Logical resolution | 640×480 |
| Imports allowed | `GDI32`, `USER32`, `KERNEL32`, `WINMM` (static `waveOut*` fallback); `ddraw.dll`/`dsound.dll` loaded dynamically |
| Audio | DirectSound, loaded dynamically |
| RAM floor | 64 MB; target working set ≤ 8 MB |
| Concurrency | single-threaded, no event loop, no preemption |

**API generation lock: DirectX 7 only** — DirectDraw7 + DirectSound from the DX7 runtime, no mixing of DX generations anywhere (no D3D8, no DX8 surfaces, no DX8 headers/GUIDs). Stay on DirectDraw7. The game is 2D and turn-based; the DD7 windowed discipline is proven, needs no `dxguid` link and no `CoInitialize`. **Prerequisite:** the DX7 runtime (`ddraw7`); Win98SE ships DX6a — the CD/manual must state the DX7 runtime prerequisite, and startup falls back to terminal mode with a logged reason when DD7 cannot open.

```
main.z98
  ├─ std.os.initArgs / cwd / env       (startup, once)
  ├─ writability probe → data directory
  ├─ std.debug.setTrapHandler
  ├─ permanent arena / frame arena
  ├─ data.z98      text tables → defs
  ├─ game.z98      PURE state machine — no I/O, no rendering
  │    ├─ fight.z98 · expedition.z98 · behavior.z98
  ├─ input.z98     event → Action
  ├─ render_term.z98 / render_art.z98
  └─ persist.z98
```

**Hard rule: `game.z98` performs no I/O and calls no rendering function.** It takes `*GameState` + `Action`, mutates state, appends to a fixed-size log. This is what makes headless simulation, replay, and golden tests possible.

**Do not use `std.async` for game logic.** Coroutines are caller-driven with no executor; a suspending function's address cannot be taken; the frame pool needs 8-aligned storage and has a sticky OOM mode. A turn-based game has no concurrency problem to solve.

### Main loop

```
while (running) {
    pumpInput();
    while (pendingAction()) gameStep(&state, nextAction());
    updateTweens(nowTicks());   // visual only
    renderDirty(&state);
    gfxWaitEvent(g, idleTimeoutMs);
}
```

---

## 23. Stdlib Readiness

**M1 re-audits the real `sf/src/` surface first — do not assume.** The gap list below is the current best knowledge and is known to be partially stale; M1's first deliverable is a corrected gap table.

### Already present and sufficient (probed 2026-11-12)

`std.arena` · `std.pool` · `std.os` (initArgs/argc/argv/env/cwd/exit) · `std.time` (highRes/highResFreq/ticksMs) · `std.debug` (setTrapHandler/writeCoreDump/backtrace/logInt) · `std_gfx` cell tier · `std.buf` · **`std_file`** (open/read/write/seek/size/flush/exists/mtime/remove/rename/readAll/writeAll/openDir/readDir/closeDir) · **`std_str`** (eql/trim/indexOf/lastIndexOf/startsWith/endsWith/eqIgnoreCase/split/splitLines/join/replace/count/repeat) · **`std_dsound`** (dsoundOpen/Write/Queued/BackendKind/Close — a **streaming** API, not the buffer/WAV/play/stop API below).

### Gaps to close (to re-derive at M1)

| # | Pri | Item | Why |
| :-- | :-- | :--- | :--- |
| G1 | — | ~~file I/O~~ | **already present** (audit note; M1 confirms coverage incl. `readAll`/`writeAll`) |
| G2 | P0 | std_str: splitOnce only; int↔text via std_parse (G17 closed by reuse) | the text parser |
| G3 | P0 | `std.mem`: copy, set, eql (confirm surface) | struct copies, save assembly |
| G4 | P0 | `gfxWaitEvent(g, timeoutMs) bool` | the pump is polling; a turn-based game must not spin. `MsgWaitForMultipleObjectsEx`. |
| G5 | P0 | `Event.px`, `Event.py` (u32) | art-mode mouse hit-testing; cell coords are useless at 640×480 |
| G6 | P1 | **Pixel surface tier** `std_gfx_px` (§23.1) | the entire art renderer |
| G7 | P1 | **folded into `gfxPxOpen`** — the px window is fixed 640×480 client size at open (no resize, no scaling); no separate call | art layout is fixed; cell grid stays resizable |
| G8 | P1 | `gfxPxPresent(g,x,y,w,h)` (§23.1) | dirty-rect present |
| G9 | P5b/M12 | `std_audio` — DirectSound **buffers, WAV load, play/stop/volume** (static buffers; distinct from the existing streaming dsound) | ambient + cues |
| G10 | P0 | path join + 8.3 validation | Win98 MAX_PATH / short names |
| G11 | P0 | crc32 — **PARTIAL: incremental API already in `std_crypto` (`crc32Init/Update/Final`); add only the one-shot `crc32(data)` there** (no duplicate table) | save integrity |
| G12 | — | min/max/clamp/abs i32 | **CLOSED-ALREADY — reuse `std_math`** (`min`:1, `max`:6, `abs`:21, `clamp`:26; no game-side copies) |
| G13 | P0 | `EventKind.focus_lost` / `focus_gained` + `gfxTestFocus(g,bool)` | pause-on-focus is otherwise unimplementable; also automates the test |
| G14 | P0 | writability probe + fallback directory (game-side; **extend `std_os` with `modulePath`** via `GetModuleFileNameA`, POSIX null) | CD install |
| G15 | P1 | console-subsystem link config (`undtool.exe`) | Win98 has no `AttachConsole` |
| G16 | P2 | rename/remove verified + rollback-safe wrapper | save write path |
| G17 | — | int↔text — **CLOSED-ALREADY by reuse**: `std_parse` (`parseInt`/`parseUint`/`itoa`) is imported bare by applications (z9torr precedent); add no twins | save serialization + M6 parser |

### 23.1 The pixel tier — 16bpp, not 8bpp

In `DDSCL_NORMAL` you cannot realize a full 256-colour palette; the desktop owns it and you get the 20 static Windows colours. Fullscreen exclusive is out of scope. Therefore:

- **Sprites stay 8bpp indexed in RAM** — small, recolorable.
- **Offscreen surface is 16bpp (565)**, 640×480 = 614,400 bytes.
- Blit converts indexed → 565 through a per-sprite 256-entry `u16` LUT built at load.
- No `IDirectDrawPalette`, no desktop arbitration, works at any desktop depth ≥16bpp.

```zig
pub const PxError = error{ OpenFailed, SurfaceFailed, LockFailed, OutOfMemory };
pub const Surface = struct { pixels: [*]u8, pitch: i32, w: u32, h: u32 };
pub const Sprite  = struct { w: u32, h: u32, idx: [*]const u8,
                             lut: [*]const u16, key: u8 };

pub fn gfxPxOpen(title: []const u8, w: u32, h: u32) PxError!*Gfx;
pub fn gfxPxAttach(cell: *CellGfx) ?*Gfx;  // borrow an open std_gfx window (under.exe)
pub fn gfxPxLock(g: *Gfx) PxError!Surface;
pub fn gfxPxUnlock(g: *Gfx) void;
pub fn gfxPxBlit(g: *Gfx, dx: i32, dy: i32, s: *const Sprite) void;
pub fn gfxPxBlitPart(g: *Gfx, dx: i32, dy: i32, s: *const Sprite,
                     sx: i32, sy: i32, sw: i32, sh: i32) void;
pub fn gfxPxFill(g: *Gfx, x: i32, y: i32, w: i32, h: i32, rgb565: u16) void;
pub fn gfxPxPresent(g: *Gfx, x: i32, y: i32, w: i32, h: i32) void;

// Headless/test tier (native gate symbol): no window, no DirectDraw.
pub fn gfxPxOpenMemory(w: u32, h: u32) PxError!*Gfx;
pub fn gfxPxDump(g: *Gfx) []const u8;  // 565 rows, pitch-tight, pre-present
// Events come from the shared window/pump (std_gfx_pal), same Event shape.
pub fn gfxPxPollEvent(g: *Gfx, ev: *Event) bool;
pub fn gfxPxWaitEvent(g: *Gfx, timeout_ms: u32) bool;
```

`Gfx` here is the px module's own opaque type (same name as the cell tier's
type, module-scoped). `gfxPxOpen(title, 640, 480)` creates a window at a
**fixed 640×480 client size** and stores no scale (standalone probe/demo path).
`under.exe` instead opens `std_gfx` once at 80×30 cells and calls
`gfxPxAttach(cell)`: `std_gfx` exposes `gfxNativeState(g) *pal.State`
(a read-only handle; the cell contract is untouched) and px creates its 16bpp
565 surface on that same window/clipper/pump — one window total. Non-fight
screens present the cell grid, the fight presents the px surface, and mode
switching never changes game behaviour. `gfxPxOpenMemory` performs every draw
op on a plain in-RAM `Surface` with no Windows includes — it is what the
native art goldens run through. Module split is binding: the pixel math
(surface/fill/blit/LUT/clip/dirty merge/bar math/framebuffer dump) and the
memory-target API live in a pure `sf/src/std_gfx_px_core.zig`; the thin
Windows wrapper `sf/src/std_gfx_px.zig` re-exports those symbols and adds
`gfxPxOpen/Attach/Close` + the present path, and is Wine/hardware evidence
only. The 16bpp offscreen is created with an explicit
`DDSD_PIXELFORMAT` 565 descriptor plus `DDSCAPS_SYSTEMMEMORY`; `GetPixelFormat`
is typed and queried at open for the 565/555 skew. GDI present failure at
≥16bpp falls back to a 24-bit DIB + `StretchDIBits` (px-only path; the cell
tier's GDI backend is separate). `--perf` (under.exe only) appends
frame-timing percentiles to `errors.log`; it is evidence, never a gate.

PAL notes: vtable slot order is taken from the **typed ddraw vtable in `sf/src/std_ddraw_pal.zig`** (the z9gb-proven code) — `std_gfx_pal.zig`'s `Lock`/`Unlock`/`BltFast` placeholders must be typed first; unused slots preserved; a wrong order fails silently. Every COM call through `extern "stdcall"` fn-pointer types with the convention-qualified cast. **Windowed present contract:** `Blt` (never `BltFast` — it ignores clippers) to primary with a clipper attached, dest rect in **screen coords** (`ClientToScreen`), `DDBLT_WAIT`. Blit/Fill require a held lock; Present requires the surface **unlocked** (`DDERR_SURFACEBUSY` otherwise). `DDERR_SURFACELOST` → `Restore()` → re-lock → **full widget repaint** (VRAM content is gone). Offscreen surface is `DDSCAPS_SYSTEMMEMORY`. Clip in software before touching locked pixels. **Depth rule:** query `GetPixelFormat` masks at open (565 vs 555 skew is real on VxD-era cards); desktop depth **below 16bpp (including 256-colour 8bpp) refuses art mode → terminal mode**; GDI fallback (24-bit DIB + `StretchDIBits`) covers DD-present failure at ≥16bpp only.

**Sibling module, not a fork.** `std_gfx_px` shares the window/pump/COM PAL but does not touch the cell contract, themes, glyph atlas, or `gfxDumpGrid`. `z9edit` goldens must stay byte-identical — that is the acceptance test.

---

## 24. Z98 Design Rules

Each of these is a compile error or a runtime trap, not a style preference.

| # | Rule |
| :-- | :--- |
| R1 | **Never store to a tagged-union payload member.** `x.fight.hp = 5` is a hard reject. Keep mutable state in **flat structs**; unions only for coarse dispatch. |
| R2 | **No function-local `const` in `switch` case items.** All tuning constants and masks are **module-level**. |
| R3 | **`switch` requires `else`, always.** `unreachable` traps in both modes — use `else => {}` or a real fallback. |
| R4 | **Do not call through `?fn`** — call-through-unwrap is unproven. Plain `fn` fields with a no-op default. |
| R5 | **A suspending function's address cannot be taken.** No coroutine vtables. |
| R6 | **`-fsafe` traps on `+`, `-`, `*` overflow.** All combat math in **`i32`**, never `u8`/`u16`. |
| R7 | **RNG must not multiply** — an LCG overflows u32 and traps. Use **xorshift32**. |
| R8 | **`undefined` is `0xAA` under `-fsafe`, not zero.** Explicitly init every field. |
| R9 | **`print` rejects aggregates containing arrays, slices, optionals, error unions, or void.** Write explicit field-by-field dumps. |
| R10 | **Avoid `i64`/`u64`/`f64` in structs** — they force align-8. Keep `highRes()` results in locals. |
| R11 | **No floats.** Integer percent math, one rounding rule (§25.4). |
| R12 | **Prefer `u32` bitmasks over `packed struct` flags** — packed whole-value stores across byte-aligned containers reject. |
| R13 | **Integer width/signedness changes only warn.** Use `@intCast` explicitly; build with `-W`. |
| R14 | **No generics, `anytype`, `comptime`, or reflection.** Fixed-capacity arrays, runtime-parsed tables. |
| R15 | **`try` needs an enclosing error union whose names are a superset.** One named error set per subsystem. |

---

## 25. Core Game Logic

### 25.1 Capacities (module-level, FULL GAME from M1)

```zig
pub const MAX_CREATURES: usize = 56;   // 52 roster + spare
pub const MAX_ZONES: usize = 12;       // 8 hunting + boss + spare
pub const MAX_DROP_LINES: usize = 6;   // Derelict kill row needs 5 (§14.4)
pub const MAX_TOOLS: usize = 8;
pub const MAX_PARTS: usize = 14;
pub const MAX_MATERIALS: usize = 10;
pub const MAX_RULES: usize = 96;      // global rules table, ~2/creature
pub const MAX_ENCOUNTER: usize = 24;  // per zone per phase
pub const MAX_LOG: usize = 64;
pub const MAX_COSMETICS: usize = 12;
pub const SUBDUE_PROMPT_BELOW: i32 = 90;
pub const MAX_NAME_LEN: usize = 24;       // CreatureDef.name fixed ASCII buffer
pub const MAX_TEXT_KEYS: usize = 256;     // [text] entries in data.z98
pub const MAX_TEXT_BYTES: usize = 48 * 1024; // [text] prose bytes (arena-backed)
```

These are fixed at M1. T1 content uses a prefix of each table; M13 fills the rest. **Never resize later** (R14: no generics, arrays are baked).

### 25.2 Static definition

```zig
pub const DropLine = struct { part: i32, count: i32 };

pub const CreatureDef = struct {
    id: i32, name: [MAX_NAME_LEN]u8, name_len: i32,
    family: i32, role: i32,
    zone_mask: u32, phase_mask: u32,    // bit z = zone index z (0..11, D=8); bit 0 = Day, bit 1 = Night (both = 3)
    hp: i32, resolve: i32, speed: i32, attack: i32,
    thrash_regen: i32, despair_regen: i32,
    armor_pct: i32, flags: u32,
    resist_restrain_pct: i32,                 // Shell/Phasing: Restrain damage pct (100 = none)
    blind_chance: i32,                        // Lantern-Jelly: % chance next Strike is blinded (50)
    subdue_chance: i32,                       // 0..100, -1 = cannot subdue
    discharge_stat: i32, discharge_th: i32, discharge_dmg: i32,
    armor_below_th: i32, armor_below_pct: i32,
    speed_below_stat: i32, speed_below_th: i32, speed_below_add: i32,
    atk_below_th: i32, atk_below_pct: i32,
    flee_kind: i32, flee_th: i32,
    grudge_family: i32, grudge_kind: i32, grudge_value: i32,
    sub:  [MAX_DROP_LINES]DropLine,
    kill: [MAX_DROP_LINES]DropLine,
    over: [MAX_DROP_LINES]DropLine,
    sale: i32, respawn: [3]i32, counter_tool: i32,
    rule_start: i32, rule_count: i32,
};
```

≈324 bytes × 56 = **18.1 KB** (6 drop slots per table, §25.1). Loader asserts `subdue_chance == -1` iff `flags & F_BOSS`, and rejects any other value outside 0..100.

`name`/`name_len` are the display identity (journal headings, `--dump-defs`, asset manifest); names are ASCII, ≤ `MAX_NAME_LEN`, unique, and **append-only** with the row order (never rename or reorder an existing row). `rule_start/rule_count` are **computed by the loader** from `[rules] owner=` blocks (§25.10); compiled-in fallback rows carry the same values.

**Behavior drivers (M8, binding).** Named fields and `[rules]` rows both exist; exactly one is the *live* driver per behavior, the other is a documentation/test pin. Do not encode the same behavior twice in a way that can disagree.

| Behavior | Live driver | Field/flag role |
| :--- | :--- | :--- |
| Coupling regen (Thrash/Despair) | `thrash_regen`/`despair_regen` fields | live |
| Discharge | `[rules]` `HULL_DMG`, one-shot | `discharge_*` = pin (must equal the rule) |
| Armor / armor-below | `armor_pct` / `armor_below_*` fields (+ persistent `SET_ARMOR`) | live |
| Speed-below / attack-below | `speed_below_*` / `atk_below_*` fields | live (`*_pct` = pp added to 100) |
| Flee on a hit | `flee_kind` / `flee_th` fields (strict `>`) | live |
| Flee on a threshold | `[rules]` `SET_FLEE` (`HP_BELOW`) | `flee_*` = 0 |
| Grudge | `grudge_*` fields | live |
| Shell / resist-restrain | `resist_restrain_pct` field (+ `F_SHELL`) | live |
| Blind | `[rules]` `SET_BLIND` (`RES_BELOW`, `effect_b` = chance, persistent-while-true) | `blind_chance` = pin |
| Ink | `[rules]` `SET_INK` (`ROUND_MOD` every 3rd, persistent) | `F_INK` = pin |
| Decoy | `[rules]` `MISS_STRIKE` (`FIRST_ROUND`, one-shot) | `F_DECOY` = pin |
| Phasing | `F_PHASING` + round state machine — **the sole VM exception** (§25.8; no phase op) | flag is the driver |

Every §25.6 effect op executes; `ADD_SPEED`/`MULT_ATK` rules apply on top of the field-driven speed/attack baseline.

Lure suppresses blind/decoy; Sonar suppresses ink and reveals Speed/next action; Brine Net ignores Shell/Phasing reduction. Rule thresholds are **absolute integers** precomputed from the percentage (e.g. 50% of 130 HP = `cond_a=65`), matching the landed T1 rows.

### 25.3 Fight state — flat, never a union payload

```zig
pub const FightState = struct {
    def_index: i32,
    hp: i32, max_hp: i32, res: i32, max_res: i32,
    hull: i32, max_hull: i32,
    player_speed: i32, margin_pct: i32,
    round: i32, actions: i32, outcome: i32, flags: u32,
    prev_hp: i32, prev_res: i32,
    subdue_declined: i32, surge_count: i32, surge_atk_applied: i32,
    tool: i32, tool_charge: i32, tool_broken: i32, tool_active: i32,
    phase_state: i32, boss_phase: i32, boss_axis: i32,
    last_bar: i32, switches: i32, hull_spent: i32,
    rng_state: u32,
};
```

≈130 bytes. Copyable by value, trivially serializable, no R1 violations possible. Extended at M2 with flat effect state (no unions): `rule_consumed: [3]u32` (96 one-shot bits, word/bit-indexed by the global rule index; M13 widens from `u32`), `pending_blind: i32`, `pending_ink: i32`, `pending_flee: i32`, `pending_stun: i32` (Electric Gland, M5), `active_armor_pct: i32`, `active_resist_restrain: i32`. Field semantics: `*_below_pct` values are **percentage points added to 100** (Angler `atk_below_pct=50` → atk_pct 150; never chain multipliers). `flags` bit vocabulary (module consts): `F_BOSS=1`, `F_STATIONARY=2`, `F_SHELL=4`, `F_PHASING=8`, `F_DECOY=16`, `F_INK=32`, `F_GRUDGE_ARMOR=64`.

**GameState** (the `gameStep` carrier; also flat): `fight: FightState`, `world: World`, `log` (fixed array of `LogEntry`, `MAX_LOG=64`, drop-oldest), `expedition` flat fields (hold `[MAX_PARTS]i32`, fight_index, travel state), `screen: i32`, `rng ok`. **`LogEntry` format** (stable, replay-goldened): `{ class: i32, msg_id: i32, a: i32, b: i32 }` — rendered via a message table, never stored as strings.

```zig
pub const Expedition = struct {
    active: i32, zone: i32, fight_index: i32, seed: u32,
    hold: [MAX_PARTS]i32, hold_n: i32,     // parts; the persistent dock store (kept across depart, P22)
    tool: i32, tool_charge: i32, tool_broken: i32,  // per-expedition tool state (M5)
};
// GameState carries: exp: Expedition, pending_cond: i32.
pub const Effect = struct { op: i32, a: i32, b: i32 };
```

`gameStep` mutates `GameState`; all modules take `*GameState` (fight, rest, depart).

### 25.4 Fixed point

```zig
pub fn applyPct(v: i32, pct: i32) i32 { return (v * pct) / 100; }
```

**Truncation toward zero, applied once, after all multipliers accumulate.** Never chain `applyPct`. Margin: `(max_hp * margin_pct) / 100`. Surge restore uses integer ceil: `(max_res * 25 + 99) / 100` (M3 lever 2).

### 25.5 RNG — xorshift32

```zig
pub fn rngNext(s: *u32) u32 {
    var x = s.*;
    x = x ^ (x << 13);
    x = x ^ (x >> 17);
    x = x ^ (x << 5);
    s.* = x;
    return x;
}
pub fn rngRange(s: *u32, lo: i32, hi: i32) i32 {
    return lo + @intCast(i32, rngNext(s) % @intCast(u32, hi - lo + 1));
}
```

Shifts and XOR only — no overflow trap. Seed per fight: `expedition_seed + fight_index * 77`. **A subdue roll consumes exactly one draw; a decline consumes none.**

**RNG determinism contract (binding for replay goldens):**

| Event | Draws | Mapping |
| :--- | --: | :--- |
| Subdue roll | 1 | success iff `rngRange(1, 100) <= subdue_chance` |
| Decline / F / Esc | 0 | — |
| Ink randomization | 1 | `rngRange(0, 2)` → Strike/Restrain/Equipment (never Flee) |
| Blind roll | 1 | at Strike time, miss iff `rngRange(1, 100) <= pending_blind`; clear after |
| Rough-sleep condition | 1 | `rngRange(0, 2)` → Drowsy/Shaky/Exposed |
| Encounter weighted roll | 1 | `rngRange(1, total_weight)` across the apportioned table |
| Strike / Restrain damage | 1 | `rngRange(15, 25)` / `rngRange(10, 18)` |

Zero-seed guard: if state becomes 0, reseed to `0x9E3779B9`. Warm-up: run `rngNext` 3× on a fresh seed before first draw (kills seed correlation across fights; `+ fight_index*77` streams would otherwise overlap). Modulo bias in `rngRange` is accepted (ranges are small vs u32). World RNG: `World.rng_state` seeds `expedition_seed` at Depart (`expedition_seed = rngNext(&w.rng_state)`).

### 25.6 Behavior — a rule VM, not function pointers

```zig
pub const Rule = struct {
    cond_op: i32,   // HP_BELOW, RES_BELOW, ROUND_MOD, FIRST_ROUND, ALWAYS
    cond_a: i32, cond_b: i32,
    effect_op: i32, // REGEN_RES, REGEN_HP, HULL_DMG, SET_ARMOR, SET_FLEE,
                    // SET_BLIND, SET_INK, ADD_SPEED, MULT_ATK, MISS_STRIKE
                    // SET_BLIND uses effect_b = blind_chance pct (§8.7 timing: fires while condition true)
    effect_a: i32, effect_b: i32,
    timing: i32,    // 0 = one-shot on crossing, 1 = persistent while true
};
```

Chosen over fn pointers because: fn pointers need exact signature matches and cannot hold suspending functions; a rule table is serializable, validatable, and authorable **in the same text file as the stats**; the journal can generate its description from the same data. ~150 lines of interpreter, and the strongest data-driven showcase in the project.

One-shot detection: fire when `prev >= threshold && now < threshold`, then set a consumed bit.

**Every effect op executes — no silent no-ops.** `ADD_SPEED`/`MULT_ATK` adjust the computed speed/attack on top of the field-driven baseline (fields set the base; rules add/multiply, applied once per §25.4); `SET_BLIND`/`MISS_STRIKE` arm a strike latch consumed by the next Strike (blind rolls its chance then, 1 draw per §25.5; decoy misses deterministically); `SET_INK` arms the next-action randomiser (never Flee). A periodic trigger is `ROUND_MOD` + persistent timing: the condition holds on the matching rounds and the latch makes it fire once per matching round. **Phasing is the only behaviour not expressible as a rule** — §25.8 defines it as an algorithm (`floor((round-1)/2)%2`, Phase lock <30%) and the vocabulary has no phase op; it is driven by `F_PHASING` + `phase_state`.

The struct itself lives in `def.zig` and is re-exported as `behavior.Rule` (the op constants stay in `behavior.zig`), so `Tables` can hold rule rows without an import cycle.

### 25.7 World and cooldowns

```zig
pub const World = struct {
    cycle: i32, phase: i32,
    ready: [MAX_ZONES * MAX_CREATURES]i32,   // 672 entries
    seen_mask: [2]u32,                       // u32 words sized ceil(MAX_CREATURES/32)
    journal_mask: [2]u32,                    // journal entries unlocked (bit per def)
    tooltip_shown: u32,                      // once-only tooltips (bit flags)
    field_phases: i32,                       // total phases played (Field Record "time in the field")
    hull: i32,                               // current Hull — persists across fights and expeditions; base 100
    release_bonus: [MAX_ZONES]i32,
    lockout_until: [MAX_ZONES]i32,
    family_overkill_mask: u32, wary_mask: [2]u32,   // grudge mask cleared on Derelict kill (run boundary); wary/seen as u32 words sized ceil(MAX_CREATURES/32)
    rng_state: u32,                                  // world RNG (encounters, rough-sleep, expedition_seed)
    boat: [5]i32, money: i32,
    expertise: [MAX_MATERIALS]i32,
    materials: [MAX_MATERIALS]i32,          // refined materials, id 1..7 (M5)
    tools_owned: u32,                        // bit per tool id 1..7; owned forever (M5)
    tool_selected: i32,                      // dock tool choice carried into Depart (0 = none, M5)
    cosmetics_owned: u32, cosmetics_unlocked: u32,
    field_record_written: i32,
    field_record: FieldRecord,               // frozen at the first Derelict kill (P25/R2)
    last_run: LastRun,                       // overwritten each engagement (P25/R2)
    score_subdued: i32, score_killed: i32, score_overkilled: i32,
    score_money_earned: i32,                 // lifetime counters feeding Field Record
    boss_variants_seen: u32, boss_kills: i32,
};

// P25/R2 — flat scalar snapshots (no prose, no slices). Zeroed by zeroWorld;
// Field Record is copied once from the live World at the first Derelict kill,
// Last Run is overwritten at the end of every engagement.
pub const FieldRecord = struct {
    cycles: i32, field_phases: i32,
    creatures_seen: i32, rares_seen: i32, bosses_killed: i32,
    final_phase2: i32,
    subdued: i32, killed: i32, overkilled: i32,
    expertise: [MAX_MATERIALS]i32,
    money_earned: i32, cosmetics: i32,
    boat: [5]i32,
};
pub const LastRun = struct {
    cycles: i32, phase2: i32, outcome: i32,
    actions: i32, hull_spent: i32, boss_kills: i32,
};
```

Index `zone * MAX_CREATURES + def_index`. Available when `cycle > ready` or (`cycle == ready` and phase == Day). **Seen/journal tracking uses a `u32` word array sized `ceil(MAX_CREATURES/32)`**, not a single mask (roster exceeds 32).

### 25.8 Algorithms

| Algorithm | Rule |
| :--- | :--- |
| Turn order | compare speeds, ties player |
| Coupling | end-of-round gated regen (§8.5) |
| Overkill | overshoot vs margin (§8.6) |
| Threshold one-shot | prev/now crossing + consumed bit |
| Phasing | `floor((round-1)/2) % 2`; lock Phase below 30% HP |
| Ink | `SET_INK` rule (`ROUND_MOD` 3/0) arms the latch; consumer randomizes the next combat action, never Flee |
| Encounter | availability filter → rare-chance pipeline (§12) → weighted roll |
| Loot | fixed table + Cargo bonus to primary line |
| Expertise yield | 1→1/2/3; deep −1 below E5 |
| Dominant axis | max tier, tiebreak H>P>C>O>S, all-zero → Hull |
| Empty pool | no encounter, safe Rest |

### 25.9 Auto-sim policy (the §22 validator)

**Prepared-player policy (M13.1, tooling only):** every row equips its
`counter_tool` when present, otherwise Steel Plate. The policy chooses the
route from integer estimates: `subdue ≈ hp/2/20 + res*100/(14*resist)`,
`kill ≈ hp/20`; it takes kill only when kill is at least **3 actions shorter**,
otherwise subdue. `F_SHELL`: with Brine Net use subdue (Brine ignores Shell);
without Brine Net use Strike-only kill. `F_PHASING`: Phase → Restrain,
Solid → the normal `hp > 50% → Strike, else Restrain` split. Lure, Sonar,
Pressure Hook, Coral Shield, Electric Gland and Steel Plate keep their
normal counter effects. Modal states take Attempt. Boss: Steel Plate,
Strike-only, Restrain disabled. Reports avg actions, bar-switch % (only for
subdue or flee outcomes; pure kill/overkill exempt), outcome distribution,
**avg surges per rare fight**, **Emergency Ascent rate**. **Gate loadout:**
P33 row-specific Hull/Speed/Precision plus the row's counter tool (or Plate);
the boss uses the P33 Hull150/Hull200, Speed15, Precision15, Plate loadout.
Rare-fight actions are reported per-mille (`rare_actions_pm`) so the action
gate is exact: ≤12 actions ⇒ `rare_actions_pm <= 12000`.

---

### 25.10 `data.z98` file format (M6)

ASCII text, one statement per line. The scanner enforces this grammar; any violation is a `DamagedLine` at that line number.

- **Header:** the first non-blank, non-comment line is exactly `format=2`. It is published as `content_version`; the save's `data_version` must equal it (bumped only by spec amendment).
- **Sections:** `[creatures]`, `[rules]`, `[tools]`, `[upgrades]`, `[cosmetics]`, `[encounter]`, `[zones]`, `[text]`. Unknown section → error.
- **Comments/blank:** a line whose first non-space character is `#`, and empty lines, are ignored. Row lines longer than **4096 bytes** → error.
- **Rows:** comma-separated `key=value` fields, order-free. Values are the text between `=` and the next `,`; surrounding ASCII spaces are trimmed, inner spaces kept. Unknown key, duplicate key, or a missing required key → error. Rows are all-or-nothing: parsed into a temp and committed only on success.
- **`[creatures]`:** every §25.2 field by name. Array fields flattened: `sub0_part,sub0_count` … `sub5_part,sub5_count` (MAX_DROP_LINES=6), same for `kill*`/`over*` (omitted slot = empty); `respawn_sub,respawn_kill,respawn_over`; `flags` numeric. `zone_mask`/`phase_mask` numeric per the §25.2 comment. `name` ASCII ≤ `MAX_NAME_LEN`, unique. `rule_start/rule_count` are **not** authored.
- **`[rules]`:** `owner,cond_op,cond_a,cond_b,effect_op,effect_a,effect_b,timing`. `owner` is a creature `id`. The loader packs blocks in owner first-appearance order and sets each creature's `rule_start/rule_count`; validation requires a complete, non-overlapping partition (no orphan rules, no gaps).
- **`[tools]`:** `id,kind,cost0_kind,cost0_amt,cost1_kind,cost1_amt,cost2_kind,cost2_amt`; ids 1..7 unique; `kind` 0 activated / 1 rigged; cost kinds 0 (unused) or part id 1..9.
- **`[upgrades]`:** `axis,tier,cost0_kind,cost0_amt,cost1_kind,cost1_amt,cost2_kind,cost2_amt`; the full 5×3 grid (15 rows); `axis` = `World.boat` index 0..4; `tier` 1..3; cost kinds 0 / 1..7 material / 8..9 keystone.
- **`[cosmetics]`:** `name,price,unlock`; exactly 12 rows in item order (bit index 0..11); `unlock` is a condition id 1..4 (Z1/Z2/Z3/Derelict); `price > 0`.
- **`[encounter]`:** `zone,phase,def_index,weight`; `zone` = index 0..11, `phase` = 0 Day / 1 Night, `def_index` = **load-order** index (not `CreatureDef.id`); `weight > 0`; weights per zone/phase sum to 100 (an empty zone/phase is allowed).
- **`[zones]`:** `id,cost,boss`; `id` = zone index 0..11; `cost` ≥ 0; `boss` 0/1.
- **`[text]`:** multi-line prose. `key=` starts an entry; it continues until the next `key=` or `[section]`. A continuation line begins with exactly one space, which is stripped; a continuation line consisting of exactly that one space is a **retained blank line** (paragraph break). Inside an entry the comment/blank rules do **not** apply — a line beginning with `#` after the leading space is prose. Keys live in the fixed vocabulary `manual.1..9`, `journal.1..56` (one per load-order creature index + 1), `legend.1..5`, `zone.1..9` (zone index + 1: Z1..Z8 = 1..8, D = 9), `boss.1..5` (Phase-2 flavor lines), `cosmetic.1..12` (cosmetic descriptions), `error.1..6` (reserved; M7 owns the fatal/save copy as code constants, no reader today); caps `MAX_TEXT_KEYS` / `MAX_TEXT_BYTES`.
- **Storage:** the file buffer and all string bytes live in the permanent arena for the process lifetime; loaded slices point into it (never into a temporary read buffer). `[text]` is file-only: `data.z98` ships with the game, so the compiled-in fallback is tables-only (`text_count = 0`) and exists for dev tools/tests, not as a content substitute.

Loader errors use the §33 copy: missing → "Content file missing. Reinstall from CD."; malformed → "Content file is damaged at line N. Reinstall from CD."

---

## 26. Presentation Modes

| Mode | Backend | Surface | Ships to | Purpose |
| :--- | :--- | :--- | :--- | :--- |
| **Art** | `std_gfx_px` | 640×480 px, 16bpp | player | default |
| **Terminal** | `std_gfx` | 80×30 cells, 16 colours | player | fully playable fallback; <16bpp (including 256-colour 8bpp desktops); DD failure |
| **Console** | `gfxOpenMemory` + stdout | none | tooling | replay, sim, tests, CI |

All three consume the same `*GameState` read-only. **Switching modes must never change game behaviour.**

**Terminal mode is not new infrastructure.** `std_gfx` already ships the glyph atlas, cell primitives, 16-colour themes, full event pump, GDI fallback, and headless grid dump. The only new work is the game's cell layout.

**Terminal ≠ console.** Terminal is a *windowed* TUI (GUI subsystem). Console has no window (CUI subsystem). Win98 has no `AttachConsole`, so:

| Binary | Subsystem | Modes |
| :--- | :--- | :--- |
| `under.exe` | `WINDOWS_GUI` | Art + Terminal |
| `undtool.exe` | `WINDOWS_CUI` | Console only |

One source tree, two link configs, both no-CRT, both must pass `check_win9x_imports.sh <exe> 9x`.

`under.exe` opens **one** window: the shared window/pump from `std_gfx_pal`.
Dock/map/node/journal/help (and the whole game on a <16bpp desktop) present the
cell grid; a fight presents the `std_gfx_px` 640×480 surface over the same
window. Mode switching happens only at fight boundaries and never changes game
behaviour. `under.exe --perf` turns on the frame-timing log (percentiles appended
to `errors.log`; M16 consumes it — evidence only, never a gate).

```
undtool.exe --sim 200 --creature ghostray --seed 98
undtool.exe --replay run01.rep
undtool.exe --test-rules
undtool.exe --dump-grid out.txt --screen fight
undtool.exe --validate-assets assets.man
undtool.exe --save-roundtrip save0.dat
```

### Console mode — *nix analogue (binding)

The console/CUI mode is **plain text I/O with COMMAND.COM-era semantics**: 80-column text, CRLF line ends, no ANSI escapes, no colour codes, stdin line input — the same behaviour a player would see piping `undtool.exe` in a Win98 COMMAND.COM box. One source tree builds it **two ways**: `undtool.exe` (WINDOWS_CUI, Win98) and a **native Linux binary** (`undtool.nix`, plain stdio). The *nix build is the authoritative CI test path — same `game.z98` code, same byte-identical output goldens.

### Test model (binding, all milestones)

| Tier class | Runs on | Authority |
| :--- | :--- | :--- |
| Logic/unit/sim/replay/save/content goldens | **native *nix `undtool.nix`** (fast) | **the gate** |
| Cell grid goldens (`gfxDumpGrid`), z9edit goldens | native headless | the gate |
| Art framebuffer goldens (pre-present dumps) | native software compose | the gate |
| DD7/DSound probes, windowed rendering, Wine runs | Wine / real HW | **evidence only, never the gate** |
| Win98 fidelity, perf, working set | operator on real HW (M16) | manual attestation |

Tier scripts label themselves FAST (gate) or SLOW (evidence) and must be runnable in CI without Wine. Wine escapes use an env opt-out (e.g. `Z9_NO_XVFB=1` pattern from z9edit).

### Terminal layout (80×30)

```
┌─ UNDERSANDED ── Z3 / NIGHT ── Fight 2/3 ── Tool: Sonar (1) ────────────┐
│ Neon Ghost-Ray            RARE   Ray family   SPD ?? (no journal entry) │
│ Phasing: SOLID (flips in 1)                                             │
│ HP      [████████████░░░░░░░░░░░░]  62/100   ▒▒ red zone 0–15           │
│ RESOLVE [██████████░░░░░░░░░░░░░░]  48/110   THRASH +5                  │
│ HULL    [████████████████████░░░░]  84/100                              │
│ > You Restrain for 14 Resolve.                                          │
│ > Neon Ghost-Ray hits you for 10 Hull.                                  │
│ [S]trike  [R]estrain  [E]quipment  [F]lee     12 actions · 2 switches    │
└─────────────────────────────────────────────────────────────────────────┘
```

Red zone uses `▒` shading **plus** an explicit numeric range. Bars carry inline numerics. Coupling tags appear only when the gate is live.

---

## 27. Render Engine

### Dirty rectangles, retained widgets

Turn-based means most of the screen is static. Do not redraw 640×480 every frame.

```zig
pub const Widget = struct {
    x: i32, y: i32, w: i32, h: i32,
    kind: i32, dirty: i32,
    a: i32, b: i32, c: i32,     // flat payload, not a union (R1)
    text_off: i32, sprite: i32,
};
```

Fixed array of ~64 widgets, rebuilt on screen change. Each frame: mark dirty → lock → repaint only those rects → unlock → present per coalesced rect. **Coalescing algorithm:** bounded rect list (max 32); merge when bounding boxes overlap or touch; overflow → single full-frame present. A typical action dirties ~15% of screen **area** (assert area bounds, not rect count). **Art goldens are pre-present in-memory framebuffer dumps** (software-composed, checksum) — never post-present screen readback (Wine/driver-dependent).

### Bars

- Fill width = `hp * bar_w / max_hp`.
- Red zone width = `clamp((25 − margin) * bar_w / max_hp, 0, bar_w)`.
- **Red zone carries a 1px dotted border in addition to colour**, and every bar carries an inline numeric (`HP 42/70`) — colour-blind safety.
- Coupling tags drawn only when the gate is active.
- The terminal fight draws the same red-zone boundary (a `|` marker) and a `COND <name>` line when a rough-sleep condition is active; the art fight draws the condition in the stats line.

### Status line and transitions

- Cell screens use row 29 for the one-action status line (§7.1); it replaces the screen's bottom hint for that action and is cleared on the next key.
- The art loop writes the same line to cell row 29 after a fight ends; it never overwrites the art log while a fight is live.
- A subdue success is an explicit intro (`NAV_SUBDUE_INTRO`), not an immediate screen swap; art mode draws it as a modal over the last fight frame.

### Text

Art mode uses a **bitmap font atlas**, not GDI text — GDI metrics vary across Win98 machines and would break pixel-exact layout. 95 glyphs at 8×16 = 12 KB. Terminal mode keeps `gfxDrawText`.

### Layout (640×480, fixed)

```
┌──────────────────────────────────────────────┐
│ HUD: zone / phase / fight / tool / coins     │  32
├───────────────────────┬──────────────────────┤
│  creature sprite      │ name / role / family │
│  96×96 on zone bg     │ HP bar + red zone    │ 200
│                       │ Resolve bar          │
│                       │ Hull bar · spd/margin│
├───────────────────────┴──────────────────────┤
│ combat log (8 lines)                         │ 140
├──────────────────────────────────────────────┤
│ [Strike] [Restrain] [Equipment] [Flee]       │  56
└──────────────────────────────────────────────┘
```

No scaling. Window fixed-size in art mode.

---

## 28. Player Interaction

```
gfxPollEvent → RawEvent → keymap / hit-test → Action → game.z98
```

`Action` is `{ kind: i32, arg: i32 }`. **Every** mutation goes through an Action; no UI code writes `GameState` directly.

**Keyboard-first, fully playable without a mouse.**

| Key | Action |
| :--- | :--- |
| S / 1 | Strike |
| R / 2 | Restrain |
| E / 3 | Equipment |
| F / 4 | Flee |
| C | Continue on the subdue intro |
| 1 / 2 | Release / Sell on the settlement screen |
| arrows / Tab | move focus |
| Enter / Space | confirm |
| Esc | menu |
| J | journal |
| ? | manual page for this screen |

Mouse hit-tests `Event.px/py` against button rects; click emits the same Action as the hotkey.

**Rebindable actions (M12, P32):** exactly nine actions — Strike, Restrain, Equipment, Flee, Attempt, Decline, Continue, Journal, Help. Defaults are the keys above (`s/r/e/f/a/d/c/j/?`); options rejects unknown actions, duplicate keys, and non-printable keys. Keybindings apply to the window and console key maps.

**`?` key:** shows the **in-game manual page for the current screen**. All manual pages are embedded as plain text in `data.z98` (the HTML 4.0 CD manual is the same content republished — one source of truth). No browser launch.

**Guards:** actions rejected when the fight is over; Restrain disabled vs boss with the journal line; Equipment disabled at 0 charge or broken, with the reason shown. Ink randomization happens **inside `game.z98`**, never in the input layer, and never selects Flee or a dialog choice.

**Esc menu (M12):** Journal · Map · Save · Quit. Options live at the start menu only. M10.1 already leaves dock Esc=Save / q=Quit; M12 replaces the dock Esc binding with this menu. Save is greyed while a fight is live or a Release/Sell choice is pending; there is no mid-fight Esc menu. `[?]` is the always-available reference surface. Options open from the start menu only; when no save exists Options is greyed. Opening Options temp-loads the active save, edits `[options]` (and `options.cfg` `save_slot`), then writes the active save back through the normal save path before returning to the menu.

**Replay:** seed + action stream, version 2. Grammar (pinned): header `seed=` / `creature=<token>` / `zone=` / `phase=` / `tool=` then one `A <verb>` line per action where verb ∈ `strike|restrain|equipment|flee|attempt|decline`. **F and Esc both record as `decline`** (they are identical per §9.3). Ink and encounter draws are not recorded — they derive from the seed (§25.5 draw table). `creature` is the tooling token (`eel|electric_eel|steel_tuna|anemoniacus|freezing_perch` at M3); `zone`/`phase`/`tool` are recorded verbatim and are semantics-free until M4/M5.

```
seed=98
zone=Z3
phase=night
tool=sonar
A strike
A restrain
A attempt
...
```

---

## 29. Timing

**Nothing advances unless something happened.**

| Situation | Behaviour |
| :--- | :--- |
| Idle | `gfxWaitEvent(g, 250)` — blocks, 0% CPU |
| Tween running | `gfxWaitEvent(g, 16)` until complete |
| Ambient audio | started once, stopped on pause/quit — not timed |
| Focus lost | pause logic, stop ambience, keep last frame; **no auto-resume** |

Game logic is untimed. A fight resolves identically at 0 fps and 60 fps.

### Tween accumulator

`highRes()` can return equal consecutive samples on the fallback clock, and `delta_ms` truncates to 0 for short intervals — a tween updated as `t += delta_ms / duration` would **never advance**. Accumulate raw ticks, divide once:

```zig
const TWEEN_MS: u32 = 180;

fn tweenAdvance(tw: *Tween, now: u64, freq: u64) void {
    if (freq == 0) { tw.done = 1; return; }
    const ms = (now - tw.start) * 1000 / freq;
    if (ms >= TWEEN_MS) { tw.done = 1; tw.pos = tw.to; return; }
    tw.pos = tw.from + (tw.to - tw.from) * @intCast(i32, ms) / @intCast(i32, TWEEN_MS);
}
```

Equal samples produce the same position — harmless. No clamp, no skip. `u64` in locals only.

---

## 30. Asset Pipeline

### Where each stage runs

| Stages | Runs on | Shipped |
| :--- | :--- | :--- |
| 0–9 palette, generation, conversion, validation, manifest | host | manifest only |
| decode `.ZSP` → indexed + 565 LUT | **Win98, Z98** | yes |

**The runtime decoder is ~40 lines of Z98. Nothing else crosses onto the target.** No PNG parser, no SVG parser, no zlib, no zstd on Win98.

### Stage 0 — lock the palette first

256 entries = **16 ramps × 16 shades**; index 255 reserved as the transparent key. Emit `palette.gpl`, `palette.png` (256×1), `palette.json` from one source. Anchor hexes (Dark / Mid / Light / Hi) sit at shade indices **0 / 5 / 10 / 15**; intermediate shades are linear-interpolated in 8-bit RGB with integer round-to-nearest, and RGB565 uses round-to-nearest (`r5=(r*31+127)/255`, `g6=(g*63+127)/255`, `b5=(b*31+127)/255`). Because index 255 is the key, ramp 15 has only 15 usable shades (recolor `15/15` uses `base[254]`):

| Ramp | Purpose | Dark | Mid | Light | Hi |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 0 | UI neutrals / bevels / outlines | `#0A1420` | `#2A3A4A` | `#5A6A7A` | `#9AAABA` |
| 1 | Hull cyan | `#062A38` | `#0E5A72` | `#1E9AB8` | `#5FD4EC` |
| 2 | HP red → overkill crimson | `#3A0A10` | `#8A1622` | `#D42A3C` | `#FF6A78` |
| 3 | Resolve green | `#062A18` | `#0E6A3A` | `#22B46A` | `#6AE8A4` |
| 4 | Warning amber | `#3A2408` | `#8A5A12` | `#D49A28` | `#FFCC66` |
| 5 | Rare magenta | `#320A2A` | `#7A1A62` | `#C43AA0` | `#F47AD8` |
| 6 | Eel | `#06282E` | `#0E6270` | `#1CA8B8` | `#66E0EC` |
| 7 | Tuna | `#101C2E` | `#2A4468` | `#4A76A8` | `#8AB4DC` |
| 8 | Crab | `#3A1808` | `#8A4212` | `#D4762A` | `#F4B066` |
| 9 | Jelly | `#3A1428` | `#8A4468` | `#C88AA8` | `#F4C8DC` |
| 10 | Barnacle | `#14181C` | `#3A4248` | `#6A747C` | `#A8B2BA` |
| 11 | Anemone | `#3A0A22` | `#8A1A52` | `#D43A88` | `#FF7AC0` |
| 12 | Ray | `#122A18` | `#2E6A3C` | `#5AA868` | `#A0DCAC` |
| 13 | Squid | `#1A2836` | `#44607A` | `#8AAAC4` | `#CCE4F4` |
| 14 | Angler/rust | `#241608` | `#5A3A18` | `#8A6230` | `#C49A5C` |
| 15 | Wrasse | `#082A28` | `#126A5E` | `#28A88A` | `#6AE0C0` |

This is what makes recolors free: creatures need only **11 base silhouettes**, and the Derelict's five identities are one sprite with five ramp assignments.

### Stage 1 — source track

**SVG, authored at target size in ramp hexes** (no AI generation, no downscale, no quantize). UI chrome, icons, boat, cosmetic overlays, sigils, creature bases, backgrounds — all SVG. Fills use **only** the 256 locked hexes; no gradients, no opacity, no filters, no text elements. A **transitory, uncommitted** lint script enforces it (see converter policy below). `shape-rendering="crispEdges"`; batch with **rsvg-convert** (1:1, no resampling) — transitory tooling.

If any asset is ever produced as PNG instead: box-filter downscale (not Lanczos), alpha<128 → key, remap with `-dither None` (never dither), then the same outline/ramp stages.

### Stages 2–8

```
SVG ─[2 rasterize 1:1]─[3 alpha→key]─[5 outline]─[6 ramp assert]─[7 .ZSP]─[8 validate]
```

| Stage | Command / rule |
| :--- | :--- |
| 2 | `rsvg-convert $f -o ${f%.svg}.png` (declared target size; no resampling) — transitory |
| 3 | `alpha < 128 → index 255`; composite onto ramp-0 shade-0 first so edges don't fringe |
| 5 | enforce 1px ramp-0/shade-0 outline around the alpha mask (normalizes stroke rendering) |
| 6 | **assert only** — fail the build if a pixel falls outside the asset's allowed ramp set + key |
| 7 | encode `.ZSP` — transitory script; **canonical rule: one run per maximal stretch, count 1–255, split longer stretches** (byte-exact goldens depend on it) |
| 8 | validate; build fails on any violation |

**Validation checks** (run by the committed Z98 tool **`undtool --validate-assets`**, never by the transitory converter): dimensions match target · every pixel inside the asset's allowed ramp set + key · creature has a transparent border · RLE round-trip byte-exact · filename 8.3 lowercase no spaces · cumulative budget · manifest entry present.

### `.ZSP` format

```
header 16B: 'Z','S','P','1' | w u16 | h u16 | key u8 | ramp u8 | flags u16 | reserved u32
palette 512B: 256 × u16 RGB565
data: RLE runs [count u8][index u8], count 1..255
```

### Font — do not generate it

Use a **period bitmap font** (8×16 VGA ROM, public domain). Pixel-exact, era-correct, 12 KB. AI letterforms at 8px will be inconsistent and will break layout.

### Boat and cosmetics

One 200×150 SVG base (`boat00`). Paint = ramp swap on the hull region (zero new pixels). Figurehead / Flag / Decal = 64×64 overlays at fixed anchors (24,40) / (150,18) / (96,96). Blit order: base → paint ramp → decal → figurehead → flag. The three porthole circles are the only non-polygon primitives — if a rasterizer softens circles, replace with 16/12/8-sided polygons.

**Paint contract (M11):** the authored hull bbox is `x=30,y=42,w=153,h=67` (inclusive); paint is clipped to that rect. Only ramp-0 hull shades 5/10/15 change; outline shade 0 and porthole ramp 1 stay; ramp-0 pixels outside the bbox stay base. `boat00.zsp` header ramp is 1, so the hull swap uses `from_ramp=0`/a custom hull LUT explicitly. Shade LUTs: **Abyss Teal** 0→1 at the same shades; **Foam White** 5/10/15→10/15/15; **Leviathan Black** 5/10/15→0/5/10.

**Cosmetic slots:** indices 0/1/2 are the three paints; 3/4/5 map to `fig_merm`/`fig_angl`/`fig_krak`; 6/7/8 to `flag_pen`/`flag_ref`/`flag_trn`; 9/10/11 to `dec_barn`/`dec_sqid`/`dec_boss`. The **highest owned index per slot** is shown; there is no equip UI.

### Asset manifest (full game)

| Asset | 8.3 name(s) | Notes |
| :--- | :--- | :--- |
| Creature bases (11) | `eel00 tuna00 crab00 jelly00 barn00 anem00 ray00 squid00 angler00 wrasse00 boss00` | 96×96; 4 family bases → 6 recolors; 6 singletons; `boss00` re-authored at 96×96 with header ramp 10 (Armor) + 4 boss V rows; flex recolors: anem00 (Anemoniacus), tuna00 icy (Freezing Perch) |
| Backgrounds (demo 5) | `bg_a bg_b bg_c bg_d bg_dock` | 640×300, banded, ≤8 colours, ≤120 KB encoded each |
| Backgrounds (full +M14) | `bg_z4 bg_z5 bg_z6 bg_z7 bg_z8` | Z4–Z8; same rules |
| Boat | `boat00` | 200×150 |
| Cosmetic overlays (9) | `fig_merm fig_angl fig_krak flag_pen flag_ref flag_trn dec_barn dec_sqid dec_boss` | 64×64 (flags taller where authored) |
| Font | `font8x16` | 95 glyphs, 8×16 |

(T1 naming corrections applied: `barn00`, `anem00`, `fig_merm`, `fig_angl`, `fig_krak`, `flag_pen`, `flag_ref`, `flag_trn`, `dec_barn`, `dec_sqid`, `dec_boss` — all 8.3-safe.)

**Backgrounds are the budget risk.** Author large flat areas, render depth as **ordered bands** not smooth gradients, cap at 8 unique colours. If a background exceeds 120 KB encoded, reduce colours and re-encode. **Backgrounds load on demand** — only the current zone's background is resident (see §35).

### Asset conversion policy (era reproducibility — P19)

**No committed tooling outside Z98 + shell.** The SVG→`.ZSP` converter is **transitory and uncommitted**: an ad-hoc script (Python or anything else) runs on the author's machine, produces `.ZSP` files, and is thrown away. The **committed artifacts of record** are the `.ZSP` files (+ SVG sources as human-readable art documents) and the **Z98 `undtool --validate-assets`** tool that re-checks every invariant in CI with no Python present. Regeneration recipe (one paragraph, incl. canonical RLE rule) lives in NOTES.md.

This is stricter than "not shipped": a committed converter would mean the project cannot be built in its own era. Transitory Python for one-off translation or golden-seed generation is explicitly fine — it never becomes a build dependency, never enters the repo, and every committed check runs on Z98.

**zstd is offline only.** Pack `.ZSP` into `.ZPK` on the host if you want single-file distribution; the runtime stays RLE-only. Ship **loose files** — easier to debug and hot-swap during review.

---

## 31. Audio

| Item | Rule |
| :--- | :--- |
| Ambient | WAV 22.05 kHz, 16-bit, mono, 90 s = 3,969,000 bytes ≈ 3.79 MiB |
| Caps | `DSBCAPS_GLOBALFOCUS \| DSBCAPS_STATIC \| DSBCAPS_CTRLVOLUME` (**CTRLVOLUME is mandatory** — `SetVolume` returns `DSERR_CONTROLUNAVAIL` without it). **Never `LOCHARDWARE`** — a 3.9 MB buffer will not fit a 4 MB card. Accept software mixing. Cooperative level `DSSCL_NORMAL`. |
| Playback | `Play(0, 0, DSBPLAY_LOOPING)` once. No callback, no thread, no streaming. **Cue replay protocol: `Stop()` → `SetCurrentPosition(0)` → `Play(0)`** (a finished buffer resumes at end = silence otherwise). |
| **Focus loss** | **`Stop()` is mandatory.** GLOBALFOCUS keeps the buffer *playing*; without Stop the game "pauses" with audio running. Restart only after the player confirms resume. |
| Volume | `SetVolume` from options, persisted (0–100 → dsound hundredths-of-dB attenuation, negative range) |
| Loop point | authored gapless; offline 250 ms tail→head crossfade; verified on real hardware |

| Cue | Trigger | Length |
| :--- | :--- | :--- |
| `hit.wav` | any player Strike lands | ≤0.5 s |
| `subdue.wav` | subdue success | ≤1 s |
| `kill.wav` | kill outcome | ≤1 s |
| `bosskill.wav` | Derelict first kill | ≤3 s |

All 22.05 kHz mono, static buffers at startup, `Play(0)`, overlap allowed. **Overlap policy:** each hot cue (hit) gets 2 rotating duplicate buffers so rapid re-triggers don't cut each other; cold cues (subdue/kill/bosskill) restart via the replay protocol. **Subdue failure has no cue** — warn log + screen shake. No composed music; the ambient bed is the entire soundtrack.

**Source and purity (P32).** The five WAVs are **procedurally synthesized offline**; the generator is transitory/uncommitted and the committed WAVs plus provenance in NOTES are the artifacts of record. The pure fight/expedition path never calls audio I/O: it raises `GameState.cue_mask` bits (HIT from a landed Strike `MSG_STRIKE`, including a 0-damage armor hit; SUBDUE from `postFight` `OUT_SUBDUE`; KILL for `OUT_KILL`/`OUT_OVERKILL` after the Hull-0 guard and before the boss branch; BOSSKILL only when lifetime `world.boss_kills == 0` before `boss.onDefeat`). Never hook `fight.checkDeath`; misses, subdue failure/decline, flee and ascent stay silent. The window/audio layer consumes and clears the mask. BOSSKILL and KILL may overlap on the first defeat.

---

## 32. Save System

**Text, not binary.** Same `key=value` family as the data tables, human-readable, diffable — but a **save-local scanner and section vocabulary** (`version` / `data_version`, `[world]` … `[crc32]`), not `data.zig`'s §25.10 parser (P25).

```
version=2
data_version=2
[world]
cycle=...
[boat] ...
[cooldowns] ...
[journal] ...
[score]
field_record_written=0|1
field_record=...
boss_variants_seen=0..31
boss_kills=N
last_run=...
[options]
volume=0..100
keys=115,114,101,102,97,100,99,106,63
colorblind=0|1
[crc32]
hash=0x........
```

`version` = format layout. `data_version` = content IDs. `hash` = CRC32 of everything above `[crc32]`.

Grammar rules (P25): one scalar `key=value` per line; arrays are one line each, `name=i,i,i`; the line buffer is 8192 bytes so the worst-case `ready[672]` line always fits, and the whole file is capped at 64 KiB. `[crc32]` is last and nothing may follow it. Unknown keys are `Damaged`, except inside the reserved `[options]` section, which skips them (M12 fills it).

**`[options]` (M12, P32):** exactly `volume=0..100`, `keys=<nine ASCII ints>` (Strike, Restrain, Equipment, Flee, Attempt, Decline, Continue, Journal, Help), and `colorblind=0|1`. Keys are written by the normal serializer; absent values use defaults (volume 100, `s/r/e/f/a/d/c/j/?`, colour-blind off). `save_slot` is **not** in the save: it lives only in `options.cfg` beside the saves, read at boot before any save load, default 0, and M12 adds the writer. Options opened from the start menu temp-load the active save, edit these plus `save_slot`, then write the active save back through the normal save path; no save exists → Options greyed. No `version`/`data_version` bump.

**Additive keys (M8):** a key introduced after a format is frozen may be read as **optional** — absent means its zero value — and is always written by the current serializer, so older saves keep loading without a `version` bump; keys that were mandatory when the format shipped stay mandatory. The first such key is `journal_viewed` (a `u32[2]` viewed mask beside `journal_mask`; §18). M11 adds the optional `[score]` key `field_cosmetics` (`u32`): the cosmetic ownership mask frozen into the Field Record on the first defeat, written only when nonzero and read as 0 when absent; `data_version` stays 2 and `field_record`'s CSV length is unchanged. `[score]` carries the P25 `FieldRecord` / `LastRun` flat fields and lifetime counters; `[expedition]` carries the active expedition including `pending_cond`.

### Load checks

| Check | On failure |
| :--- | :--- |
| file exists | fresh install flow |
| `version` matches | error screen → fresh / backup slot / quit |
| `data_version` matches | error screen → same options. **No auto-migration.** |
| CRC32 matches | error screen → backup slot / fresh |
| all IDs resolve | error screen → same options |

Two error surfaces (P25): content/crash failures use the §33 fatal screen (`[Enter] Quit`); a failed save load-check uses a save-error screen with `[F]resh  [B]ackup slot  [Q]uit`. `version` / `data_version` / CRC / ID checks run in that order, and a load that fails any check leaves the in-memory world untouched.

### Write path (with rollback)

```
1. serialize → save.tmp
2. flush + close
3. re-read save.tmp, verify CRC
4. remove stale save.bak if present; rename save0.dat → save.bak
5. rename save.tmp → save0.dat
6. on ANY failure at 5: rename save.bak → save0.dat
```

Step 4's delete is **mandatory on Win9x** — `MoveFileA` fails when the destination exists (`MoveFileEx(MOVEFILE_REPLACE_EXISTING)` is not available on 9x). Host tests using POSIX rename(2) will NOT catch this bug.

**Startup recovery:** if `save0.dat` is missing but `save.bak` exists → restore `save.bak` → `save0.dat` (log it). Delete stale `save.tmp` on load. Step 6 is mandatory — without it a failed step 5 leaves no `save0.dat` at all.

`save1.dat` is a manual backup slot chosen in options, never auto-written.

### Save UX

Esc → Save, unavailable mid-fight **or while a subdue Release/Sell choice is pending** (P25/R1; travel is instantaneous at depart/return; there is no persistent in-transit state). Greyed with the reason otherwise. Quit prompts *"Save before quitting? [Y] [N] [Cancel]"* if unsaved. **No autosave.**

### Data directory

Resolve via `GetModuleFileNameA`, strip filename. **Probe writability** (create + delete `probe.tmp`). `data.z98` is always **read from the exe directory** (it is installed content). If the probe fails — CD-ROM, network share — **mutable files only** (saves, `options.cfg` (save-slot choice only), `crash.*`, `errors.log`, `grid.txt`, `probe.tmp`) are written to `C:\WINDOWS\TEMP\UNDERSAN\`; create it, log the redirect, show the path once.

---

## 33. Error UX and Crash Handling

### Fatal

| Condition | Message |
| :--- | :--- |
| `data.z98` missing | "Content file missing. Reinstall from CD." |
| `data.z98` parse failure | "Content file is damaged at line N. Reinstall from CD." |
| save corrupt, no backup | "Save file is damaged. Starting fresh." → fresh install |
| version mismatch | "Save is from a different version." → fresh / backup slot |
| DirectDraw cannot open | **not fatal** — fall back to terminal, log the reason |
| Audio cannot open | **not fatal** — continue silently |

Error screen: full-screen text, 640×480, era-authentic, `[Enter] Quit`.

### Non-fatal

Warnings go to `errors.log` beside the exe and never interrupt play: missing sprite → placeholder; missing cosmetic overlay; backup slot written. With `--perf` on, `errors.log` also receives per-session frame-timing percentiles (p50/p95/p99 in ms); this is measurement evidence for M16, not a gate.

### Crash — three files, not one

`std.debug.writeCoreDump` writes **registers only** (`eip, esp, ebp, eflags, eax, ebx, ecx, edx, esi, edi`, one `name=decimal` per line). It does not write game state.

| File | Contents |
| :--- | :--- |
| `crash.dmp` | registers, via `writeCoreDump` |
| `crash.log` | backtrace into a **pre-allocated** `std.buf.Buf` |
| `crashstate.dat` | game serialization — **best-effort, guarded, skipped if the arena looks poisoned** |

The trap handler must avoid operations that could themselves fault; serializing full state after an overflow/OOB trap risks a second fault. `std.debug.assert/panic` write to **buffered stdout that may be lost** — use `@stderrWrite` for reliable messages. Pre-allocate the backtrace buffer at startup, never inside the handler.

Then: error screen — *"The game has crashed. A crash file has been written. Please report it."*

---

## 34. Testing

| Gate | Mechanism | Where |
| :--- | :--- | :--- |
| UI layout regression | `gfxOpenMemory` + `gfxDumpGrid` → byte-compare golden | CI, headless |
| Combat correctness | replay → exact outcome + log match | CI |
| Balance | `--sim N` → actions, switch %, outcomes, surges, ascent rate | CI + manual |
| Rule VM | `--test-rules` — each Rule against scripted states; **exit 0/1**, print count | CI |
| Save integrity | save → load → save byte-compare; rollback path exercised | CI |
| Data version | save v1, load v2 → expect error screen | CI |
| Subdue determinism | same seed + same action stream → identical rolls | CI |
| **Decline costs no RNG** | RNG state byte-identical before/after F/Esc | CI |
| **Commons never prompt** | no prompt event across 200 sim fights | CI |
| Surge caps | attack bonus ≤ +25 pp; speed bonus ≤ +6 | CI |
| Boss sentinel | loader rejects `subdue_chance != -1` on boss, `-1` on non-boss | CI |
| Variants bit | set on Phase 2 entry, survives ascent | CI |
| Field Record | second kill leaves record byte-identical | CI |
| Restore rounding | `(max*25+99)/100` == ceil for max 50…195 incl. grudge/wariness | CI |
| First run | delete save, launch, page 1 appears, fresh save created | CI |
| Focus pause | `gfxTestFocus(g,false)` → logic halts, audio stops | CI |
| Cue requests | landed/miss/outcome matrix → exact `cue_mask` bits; pure fight/nav never calls audio | CI |
| Options | `[options]` round-trip, defaults on absent keys, keybind collision/unknown reject, save_slot via `options.cfg`, temp load/write-back preserves world/expedition | CI |
| Colour-blind | hatch-fill delta golden; dotted border + inline numerics unchanged | CI |
| Win98 fidelity | operator session on real hardware | manual |

Pixel output under Wine is font/driver-specific: **evidence, not a pass/fail gate.** The deterministic gates are the grid golden, the replay match, and the save round-trip.

---

## 35. Budgets

| Region | Size |
| :--- | --: |
| Permanent arena (`data.z98` buffer, string bytes, save image) | 256 KB |
| Content tables `Tables` (static; defs/rules/tools/upgrades/cosmetics/encounters/zones + text index) | 36 KB (M8; 6 drop slots) |
| Sprite arena (indexed + LUTs; creatures + font + UI + 1 resident background) | 2 MB |
| Frame arena | 64 KB |
| DD7 offscreen 640×480×16bpp | 600 KB |
| DD7 primary | 600 KB |
| Game state + world + logs | 64 KB |
| Ambient WAV static buffer | 3.9 MB |
| 4 cue buffers (hit ×2 rotating + 3 cold; 6.0 s total: hit×2 + subdue + kill + bosskill at 44.1 KB/s ≈ 265 KB) | 270 KB |
| **Total working set** | **≈ 7.5 MB** (≤ 8 MB target holds) |

Asset detail (demo gate, counted by distinct `A` rows; recolors/boss V rows add only 512-byte LUTs): 11 creature A sprites at 96×96 ≈99 KB · 5 backgrounds 960 KB · boat 30 KB · 9 overlays 37 KB · font 12 KB · UI chrome 60 KB ≈ **1.2 MB indexed** + 12 V LUTs ≈6 KB. Demo: indexed ≤**1.35 MB**; indexed+LUTs ≤**2 MB**. Full game (M14): **31 A rows** (26 existing + `bg_z4`–`bg_z8` appended) + **45 V rows** (12 existing + 33 T2–T4 recolors) + `F font8x16`; **48 recolor LUTs total** = 45 V + 3 boat-paint LUTs. Because only one background is resident, budget the **resident set**, not all A rows: `resident_indexed = non-bg A + largest bg` (≤**1.35 MB**); `resident_total = resident_indexed + 512*(A+V) + 3*512` (≤**2 MB**). Disk at RLE ~4×: demo ≤**400 KB**, full game ≤**750 KB** (gate; actual authored set may be far smaller). Per-background encoded cap: **120 KB**.

Performance target: **≤8 ms per dirty frame on a Pentium II 300**, achieved by dirty rects, LUT blits, and zero per-frame allocation.

---

## 36. Milestones M1–M16

The delivery spine. Each milestone is self-contained, testable in isolation, and has a hard exit criterion. Demo gate at M11. Plans live in `docs/superpowers/plans/2026-11-12-undersanded-mNN-*-plan.md`.

| # | Milestone | Deliverable | Exit criterion |
| :-- | :--- | :--- | :--- |
| **M1** | Stdlib audit + gaps | Re-derive the gap table against real `sf/src/`; patch G2–G5, G10, G11, G13; game-side writability probe (G14, `paths.zig`); scaffold G15 (2 link configs); `-W` clean; trap handler wired | No-CRT Win9x exe: opens a window, reads a text file, writes a file, writability probe works from a read-only dir, `check_win9x_imports.sh` passes |
| **M2** | Fight core + rule VM | Pure `game.z98` (flat structs, xorshift32, fixed-point), coupling rule §8.5, overkill margin, Attack, Hull clock, subdue roll + Last Surge, comparative Speed; 5 hardcoded creatures: Mystic Eel, Mystic Electric Eel, Steel Tuna + sim rares **Anemoniacus** and **Freezing Perch** (flex slots, subdue 60, modal path); text fight UI | Text fight playable 20×; the §41 three questions answered **yes** by hand |
| **M3** | Auto-sim + replay + `--test-rules` | `--sim`, `--replay` (v2 stream), `--test-rules`, console mode (*nix analogue first); sim policy §25.9 incl. subdue roll | **Sim gate:** avg rare-fight actions ≤12 · ascent rate ≤15% (measured at Hull 150 loadout) · bar-switch observed · decline costs no RNG · commons never prompt. Tuning levers (each = spec amendment, recorded in §38): rare chance 60→65 first; surge restore 30%→25% second. Do not tune coupling to compensate |
| **M4** | Calendar + expedition loop | Phases, travel ladder, per-zone respawn, rare pipeline, flee, Hull-0 emergency ascent, release/sell | Full dock→travel→fight→return loop playable in terminal; empty-pool safe Rest works |
| **M5** | Dock + economy | Refine/expertise 0–5, 5 boat axes + Heavy, tool crafting (7 tools), cosmetics (12), grudges | Real E0 walk spends **111 materials + Steel Fins ×2** and every axis buys T1–T3 behind its expertise gate; §17 table self-consistent; full-run pacing is M15; all dock actions 1 phase (refusals cost 0) |
| **M6** | Data tables + loader | `data.z98` format §25.10 + loader; full schema/capacities §25.1; **spec-complete T1 content** (18 rows: §14.2 stats + names + zone/phase masks, §14.4 drops incl. the five M2-era defs, 4 rules with `owner=`, §10–§11 tools/upgrades/cosmetics, §13 Z1–Z3 encounters, empty Z4–Z8, manual page 1 text); loaded tables == compiled-in fallback field-for-field; malformed rejection | Loader goldens pass; `--dump-defs` golden; every malformed class rejected with line numbers; 56/57 capacity boundary; bad boss sentinel rejected (fixture; boss row is M8/M11) |
| **M7** | Save system | CRC32, `data_version=2`, tmp+verify+rename+rollback, 2 slots, first-run lore page | Save round-trip golden passes; rollback path exercised; v1 save → v2 loader errors correctly |
| **M8** | Tier-1 content authoring | Verify M6's 18 rows/drops/tools/tables/zones/`manual.1`; append the Derelict row; wire blind/ink/decoy/phasing + Lure/Sonar; journal 19, manual 2–8, Legends 2, zone flavour 4 — §40 checklist | **Demo content-complete in terminal**; full T1 loop playable start→boss gate |
| **M9** | Pixel tier | `std_gfx_px` split into pure native core + thin `std_gfx_pal`-backed wrapper (fixed 640×480 window), typed Lock/Unlock/BltFast, 16bpp 565 SYSTEMMEMORY offscreen, 8×16 font atlas, bars + dotted red zone, dirty rects, surface-lost recovery, art fight (modal/help/tool status/hidden SPD), playable `under.exe` loop (cell screens + art fight + <16bpp fallback), `--perf`; **quality cut** (single-source ids/owners/primitives, generated fallback, render/fight/data/save splits, view decoupling) | Fight renders in art mode; dock→fight→dock playable in `under.exe`; terminal `--dump-grid` + z9edit goldens byte-identical; quality cut green with all goldens unchanged |
| **M10** | Asset pipeline + art | Palette lock, transitory SVG→`.ZSP` conversion (uncommitted, P19), committed Z98 `--validate-assets`, 11 creature A sprites (boss re-authored 96×96 ramp 10), 6 non-flex + 2 flex recolors, 4 boss V rows, 5 demo backgrounds, boat asset, 9 overlays; art fight wired to sprites + resident zone background (boat/score stay M11) | Demo asset budget met (indexed ≤1.35 MB, indexed+LUT ≤2 MB, backgrounds ≤120 KB each, RLE ≤400 KB); all 11 bases reviewed side-by-side as one set; art golden re-pinned once |
| **M10.1** | Settlement + field feedback UX | One-action field status line (terminal + window), `NAV_SUBDUE_INTRO` + `[C]`, settlement copy/keys 1/2, fight-outcome and refusal feedback, condition/wariness/grudge/rare/lockout/Heavy/sale visibility, help pages 1–9 + `[?]`/`[J]` hints, lore wrap, Fresh-erase confirm | Every field transition answers “what happened / what next”; no silent state change; no irreversible one-key mis-press; TIER_M10 stays green; new UX tier passes; console boot explicitly test-only |
| **M11** | Boss + score screen — **DEMO GATE** | The Derelict §15 (3 phases), 5 Phase-2 adaptive variants, **Kill or Overkill defeat bookkeeping**, credits, 3-panel score screen, boat paint/clip + highest-owned cosmetics, score/credits screens under the M10.1 status/help contract | Full boss loop completable; all 5 variants triggerable from a save; Field Record written once; both defeat outcomes bookkeep; demo shippable |
| **M12** | Audio + options | Procedurally synthesized ambient + 4 cues (§31) via pure cue requests, typed static DirectSound buffers, focus pause/Stop, start-menu options (volume, nine keybinds, save slot via `options.cfg`, colour-blind), Esc menu | Alt-tab pauses and silences; options persist; Esc menu works; audio plays with no callback thread; no pure-path audio I/O |
| **M13** | T2–T4 content | 33 creature rows (ids 20–52, indices 19–51; §21 taxonomy, rares unique per band), Z4–Z8 encounter tables, named keystones, journal/legends additions (journal 20–52, legend 3–5), economy re-derive | Full 52-row roster loads; every T2–T4 row sims within ≤12/14/15 action gates; **boss-feasibility sim: ≥50% at Hull 150+Plate, ≥90% at max Hull**; material sources complete |
| **M13.1** | Playability & balance | Prepared-player sim policy (row counter tool, kill/subdue, Shell/Brine, Phasing, Lure/Sonar/Hook/Shield), prepared gate; no creature/mechanic cut. Residual rows go to a STOP-present proposal; content/stat changes or counterplay additions only after approval | Prepared gate passes all 33 rows + boss; bar-switch checked only for subdue/flee; mechanics and roster intact; no save/RNG/phase/audio change |
| **M14** | T2–T4 assets | 33 recolor V rows (ids 20–52) + `bg_z4`–`bg_z8`; no new bases/overlays; exact ledger 31 A / 45 V / 1 F; 48 recolor LUTs = 45 V + 3 paint | Full-game resident budget + disk budget met; one-resident background verified; style set holds |
| **M15** | Full-game balance pass | Normal-route simulator; CASUAL 16/16 completed 100%; boat-T3 median 562.5 d (253–1387), 100% median 1956 d (1402–7155); AGGRESSIVE report-only; per-zone telemetry; material income; boss rerun | 100% proven on CASUAL seeds 0–15; normal-route metrics recorded; no dead days; every material 1–7 positive; S3 target recorded (562.5 d / 1956 d); M14 regression green |
| **M16** | Win98 hardware bring-up + ship | Hardware-first: generated `lin_bin/undersanded_m16_kit/`, OWC 1.9/MSVC 6 static-CRT compile, operator launch/play on real Win98SE/64 MB; Task 3a repairs hardware-discovered UX/perf/audio gaps with Option A full-backdrop pages, dirty-first/progressive rendering, CC0 ambient, restore/audio fixes; then crash UX (3 files), manual HTML pages 1–9 + Legends, CD layout/DX7, imports exact KERNEL32/USER32/GDI32/WINMM, 256-colour fallback | Kit compiles and runs on Win98SE/64 MB first; Task 3a consistent pages with visible zone art, input-to-first-pixel <100 ms, low idle CPU, correct restore, audible ambient/cues; full loop completable; crash trio proven; CD ready |

**Ordering:** M2–M3 are the design proof — nothing downstream starts until the sim gate passes. M4–M8 are terminal-mode only. M9–M10 build art. M11 is the demo. M12 may overlap M13. **M13.1 sits between M13 content and M13's final tier/Task 6**; M15 needs M13+M13.1+M14. **M16 is hardware-first:** OWC/MSVC compile + launch/play on real Win98SE; Task 3a repairs the first-play UX/perf/audio findings (Option A full backdrop, dirty-first/progressive render, CC0 ambient); only then crash/manual/release/CD work.

**M16 status:** **partial closeout** (user-authorized 2026-12-01). Tasks 0–3a landed and `undersanded/m16` was merged; Tasks 4–7 are deferred. No ship candidate, CD, ship tier, or release claim; see P47.

**Regression rule:** every milestone's gates keep passing in CI for all later milestones (z9edit goldens, replay goldens, save round-trip, sim thresholds).

---

## 37. Risk Register

| Risk | Severity | Mitigation |
| :--- | :--- | :--- |
| Two bars don't couple | Fatal | gating forces the switch; verified by sim at the M3 gate |
| Pixel-tier vtable slot error | High | slots from `ddraw.h`, unused preserved; minimal blit test first |
| Surface lost on alt-tab | High | `Restore()` + re-lock exercised deliberately in M9 |
| 8bpp windowed palette arbitration | High | **avoided by design** — 16bpp backbuffer |
| Content authoring overruns | High | variants not uniques; 11 bases, not 48 sprites; T2–T4 is rows in a table |
| Tagged-union payload store reject | Medium | flat state structs (R1) |
| `-fsafe` overflow trap in combat math | Medium | i32 everywhere, xorshift RNG, CI runs `-fsafe` |
| AI art style drift | Medium | n/a — SVG-authored set; still review 11 bases side-by-side |
| Save corruption on FAT32 | Medium | tmp + verify + rename + **rollback**, two slots, `.bak`, non-fatal load |
| CD install cannot write | Medium | writability probe + temp fallback |
| Busy-spin CPU on Win98 | Medium | `gfxWaitEvent` |
| Subdue roll lengthens rare fights | Medium | measured at the M3 gate; two tuning levers defined |
| Ambient loop gap | Medium | offline crossfade; hardware check in M12 |
| Calendar feels like a chore | Moderate | something always available; empty pool = safe Rest |
| Speed dominant | Moderate | comparative order + creature Speed; accept min-max breakage |
| Full-game map rework late | Moderate | zone ladder + full capacities from M1; M13 is data-only |
| Backgrounds blow the budget | Moderate | 8-colour banded authoring, 120 KB cap, on-demand loading |

---

# PART III — LOGS

## 38. Decision Log (all locked)

### Project-level (this design phase)

| # | Decision |
| :-- | :--- |
| P1 | Scope = **full 4-tier game**; demo gate at M11 is a checkpoint, not the deliverable |
| P2 | Exactly **one boss battle** (The Derelict) at end of Tier 4; its 5 adaptive Phase-2 variants are the multi-boss experience; no tier bosses |
| P3 | Map = one home dock + **travel-cost ladder**: 8 wider zones (Z1–Z8), tier band ≈ travel cost 1→5, boss route cost 5 at far reach |
| P4 | Approach A: spec-spine expansion into 16 self-contained milestones; full-size capacities/schemas from M1 |
| P5 | All 16 milestone plans written up front |
| P6 | Spec is fully self-contained; embeds all tables |
| P7 | Spec in `docs/superpowers/specs/`, plans in `docs/superpowers/plans/`, source in `examples/z98/undersanded/` |
| P8 | T2–T4 creature rows authored at M13; spec carries T1 tables + scaling rules (§21) |
| P9 | Expertise 2/4 **gate boat upgrade purchases** (T2 needs E2, T3 needs E4 in every material spent) |
| P10 | Grudge "run" = since last Derelict kill; boss kill clears the family-overkill mask |
| P11 | Axis tier values are **cumulative totals** (Hull 125/150/200, Speed 12/15/19); Cargo/Oxygen are current-tier values |
| P12 | `data.z98` read from exe dir; fallback dir is for mutable files only; journal entry at first fight end (any outcome); `?` shows embedded manual text; zone milestones = first arrival |
| P13 | **API generation lock: DirectX 7 only** — no DX8 anywhere; DX7 runtime prerequisite shipped/stated |
| P14 | Console mode = COMMAND.COM-era plain text, with a **native *nix build as the authoritative CI path**; test model: native gates, Wine evidence-only |
| P15 | Levers adjudication: subdue base 95/80/60/−1, surge restore 30% (now 25% — M3 lever 2 pulled), respawn triples are **spec-fixed**; M3's two levers are pre-authorized spec amendments when pulled (lever 1: Anemoniacus/Freezing Perch subdue 60→65; lever 2: surge restore 30%→25%); M15 tunes only in-band values (encounter weights, sale prices within §21.3 bands) |
| P16 | Rares unique per tier band (invented species names, e.g. Anemoniacus / Freezing Perch); flex slots filled by the two sim rares |
| P17 | Win9x save write path: delete stale `.bak` before rename (MoveFileA no-overwrite) + startup recovery |
| P18 | RNG determinism contract (§25.5 draw table, zero-seed guard, warm-up); art goldens = pre-present framebuffer dumps |
| P19 | **No committed tooling outside Z98 + shell.** Python = transitory, uncommitted (asset translation, golden-seed generation), never a build/test dependency. `.ZSP` + SVG sources + Z98 validator are the artifacts of record. |
| P20 | Fight length gates ≤12/12/14/15 (T1–T4); damage ranges never creep; **boss feasibility is a gate** (minimalist T4-proper loadout, kill-rate targets §21.3) |
| P21 | **M3 levers pulled (user-authorized “go 1, yes lets rebalance”):** lever 1 rare subdue 60→65 (Anemoniacus + Freezing Perch); lever 2 Last Surge restore 30%→25%. Anemoniacus content rebalance Resolve 115→80 keeps the ≤12 rare-actions gate met (seed 98: 11 actions). Ascent gate is measured at **Hull 150** (two T1 Hull upgrades): seed 98 Anemoniacus 4.0% ascent, worst cross-seed 8.5% (seed 4); Freezing Perch seed 98 1.5%, worst 5.0% (seed 59). |
| P22 | **M5 kickoff rulings (user-authorized):** (1) deep refine is legal at 0 yield and always grants +1 expertise (no clamp, no refusal) — parts are renewable so this is a setback, not a lock; (2) M5 wires only behaviours that exist after M4 (armor, shell/resist-restrain, discharge, flee, stun); blind/decoy/ink/phasing and their tool interactions move to M8; (3) Sonar lookahead peeks on a copied `FightState` (flat POD, discarded) — never mutates `GameState`/log/world; M8 extends it with ink/decoy; (4) `Expedition.hold` is the persistent dock parts store (kept across `depart`); (5) tool selection persists in `World.tool_selected` and is copied into `Expedition` at Depart (free, no extra phase); (6) failed dock actions cost no phase and no RNG; (7) the M5 economy walk starts at 0 materials / E0 and asserts materials **spent** = 111 + Steel Fins ×2 with §17 table self-consistency (full-run pacing stays M15); (8) tool effects/reveals that need blind/decoy/ink/phasing are authored and tested at M8; (9) refining a deep/rare-sourced batch (Glow Polyp, Glass Pane) needs a second confirming press whose message states the part count and the yield (including `0 materials` below E5), while common batches refine on a single press — no confirmation click on ordinary refining. |
| P23 | **M6 kickoff rulings (user-authorized):** (1) loaded tables reach consumers through the existing accessor layer (`defAt`/`rows` + new accessor twins for the const arrays) with a static `?*Tables` override installed by the loader — verified legal in Z98; compiled-in `creatures_t1`/`tables_t1` remain the fallback/golden and tests are untouched; (2) `CreatureDef` gains `name`/`name_len` (§25.2) so names live in data, not in a `render_term` switch — this retires the "Unknown Creature" display for the 13 M4 rows; (3) `data.z98` grammar is §25.10 as written (KV rows, indexed drop/respawn keys, `format=2` header, `owner=` rules, `textGet` bool+out-param); (4) M6 ships **spec-complete** §14.4 drops for all 18 rows (not the code-state blank tables), so `loop_golden.txt` and any drop-dependent golden are re-pinned inside M6 — the M4/M5 deferral of the five M2-era drop tables is closed early; (5) `Tables` is a static (BSS) struct of ≈32 KB and the permanent arena (raised 64 KB → 256 KB per §35) holds the `data.z98` buffer, string bytes and save image; (6) `undtool` tools keep the compiled-in fallback when no file is beside the exe, while the game (`app.run*`) treats missing/damaged `data.z98` as the §33 fatal path. |
| P24 | **M6 loader follow-ups (user-authorized):** (1) the compiled-in fallback is **tables-only** (`text_count = 0`) because `data.z98` is a shipped asset; validation requires `manual.1` in any loaded file but exempts the fallback builder, and the transcription test compares every table field and asserts the loaded text separately (has `manual.1`, non-empty, within caps). (2) `[text]` keeps paragraph breaks: a continuation line of exactly one space is a retained blank line, comment/blank rules do not apply inside an entry, and a `#` after the leading space is prose (§25.10). |
| P25 | **M7 kickoff rulings (user-authorized "R1–R4 yes"):** (R1) `canSave` blocks mid-fight **and** while a subdue Release/Sell choice is pending (settle state), with a greyed reason; nothing is lost because no other action is legal there. (R2) `FieldRecord` (frozen at the first Derelict kill), `LastRun` (overwritten each engagement) and lifetime score counters are added to `World` **now**, zeroed by `zeroWorld`, and persisted; M11 only populates them, so `version=2` never needs a format bump. (R3) fresh install follows §20 exactly (page 1 → world init → dock; no menu); the start menu appears only when a save exists. (R4) `New Game` on an existing save asks `Erase this save? [Y] [N]` and re-inits without repeating page 1. Also pinned: save-local scanner/sections (not the §25.10 parser), `data_version` compares to installed `Tables.content_version`, `manual.1` is consumed (M6 authors it), `pending_cond` moves into `Expedition` and is persisted, `World.rng_state` is persisted, `options.cfg` holds `save_slot` only (read-only reader in M7), save lines 8192 B / file 64 KiB, two error surfaces (§33 fatal vs save-load menu), and `errors.log` receives recovery/warning lines. |
| P26 | **M8 kickoff rulings (user-authorized):** (C1) the Derelict row lands in **M8** — `MAX_DROP_LINES` 4→6, `ROLE_BOSS=4`/`FAMILY_BOSS=13` (+validator ranges), `sale=0`/`resolve=0` boss exemptions, `subdue_chance=-1` with `F_BOSS`; the 5-line kill table is the reason the cap moves, and the frozen 6-slot layout raises the §35 `Tables` budget 32→36 KB (`CreatureDef` ≈324 B). (C2) the "New entry" marker is a persisted **additive optional save key** `journal_viewed` (absent = 0; §32). (C3) keep M7's Esc-at-dock = Save / `q` = Quit; M8 adds `J` (Journal) and a dock "New entry" line, and defers the Esc menu. (C4) zone flavor is authored **now**: `[text]` vocabulary gains `zone.1..9`, rendered on the node screen. (B) behavior driver table (§25.2) is binding: **rule rows** for discharge, Rust flee, blind, ink and decoy (every §25.6 effect op executes, incl. `ADD_SPEED`/`MULT_ATK`, so the VM is never silently incomplete); named fields for coupling/armor/speed/attack/flee-hit/grudge/resist; **phasing is the sole VM exception** (`F_PHASING` + §25.8 algorithm, no phase op — the vocab never claimed it). Thresholds are absolute precomputed integers. `error.1..6` stay accepted but unread (M7 owns the copy). |
| P27 | **M9 kickoff rulings (user-authorized, option A for under.exe scope):** (1) px builds on **`std_gfx_pal`'s window/pump** (spec §23.1 sentence is literal); `std_ddraw_pal:199-301` is the typed-signature source only. Lock/Unlock/BltFast get typed in `std_gfx_pal`. px owns its own opaque `Gfx` and a 16bpp 565 `DDSCAPS_SYSTEMMEMORY` offscreen alongside the shared window/clipper. (2) Native gate requires a **pure `std_gfx_px_core.zig`** (no Windows includes) + thin Windows wrapper; art goldens are core framebuffer dumps, and `<windows.h>`/Wine never enter the gate. (3) **`under.exe` becomes playable in M9**: one window, gfx `Event`→`Key` adapter, existing 80×30 `render_term` Screens cell-blitted for dock/map/node/journal/help, art px fight, switch at fight boundaries, <16bpp → all-cell fallback. `std_gfx` gains `gfxNativeState` and px gains `gfxPxAttach` so the single cell window/clipper/pump is shared (no second window). (4) G7 folds into `gfxPxOpen` (fixed 640×480, no resize/scale); G8 is `gfxPxPresent`; `gfxPxOpenMemory`/`gfxPxDump`/px event calls are added to §23.1. (5) `--perf` lives on `under.exe` and writes percentiles to `errors.log` (evidence only). (6) M8's six art-fight facts are binding in M9 (hidden SPD/Sonar, tool status line, mid-fight help overlay, zero-max Resolve guard, art subdue modal, shared `msgLine` parity). (7) New data/atlas code uses explicit `[N]T{...}` literals and no array-returning APIs (D24/D25). |
| P28 | **M9 quality-cut rulings (user-authorized):** the final two M9 tasks remove extension-risk debt before M10/M13: (1) **smell removal** — ids (`NAV_*`/`SCREEN_*`/`MSG_*`/`OUT_*`/`TOOL_*`/`UNLOCK_*`/`NO_FIGHT`) live only in `def.zig`; `items.zig` owns tool/material ownership/kind, `paths.join` and `text_scan.zig` own path/text primitives; dead/alias layers removed; `tests/quality_smells.sh` greps + LOC checks run in the tier. (2) **structural refactor** — compiled content fallback is generated from `data.z98` via `undtool --emit-fallback` with a byte-equal diff gate (M13 authors once); `render_text`/`fight_rules`/`fight_tools`/`data_scan`/`data_load`/`save_scan`/`save_io` splits; renderers stop importing dock/economy/save_ux/journal/data and consume a prepared view struct. Both tasks are golden-identical (any golden drift is a STOP); test-harness consolidation and PAL de-duplication stay deferred. |
| P29 | **M10 preflight rulings (user-authorized):** (1) palette anchors are at shade indices **0/5/10/15**, linear 8-bit interpolation with integer round-to-nearest, RGB565 round-to-nearest; index 255 is the key and ramp 15 has 15 usable shades (`15/15` recolor uses `base[254]`). (2) `boss00` is re-authored at **96×96** with header ramp **10** (Armor); `id=17` maps to `A boss00` with no V row, plus four V rows `10→2/4/13/5`. (3) exact manifest ledger is 26 A files + 12 V rows + `F font8x16`; `A` is the only indexed-byte source, `V` adds a 512-byte LUT. (4) M10 wires creature sprites + one resident zone background into the art fight and re-pins the art golden once; boat render/overlays/score stay M11. (5) Decoder precedes validator (`zspCanonicalEncode`/`zspRecolorLut` in `zsp.zig`); validator re-encodes and byte-compares, checks embedded palette equality, exact A/V/F ledger and per-asset allowed ramps. |
| P30 | **M10.1 UX rulings (user-authorized):** (1) one M10.1 milestone covers all UX tasks; (2) `undtool.exe` may skip boot (test-only; `under.exe` is the real game), recorded not fixed; (3) subdue success always shows `NAV_SUBDUE_INTRO` and `[C]ontinue`; settlement keys are **1/2**, never R/S; (4) one-action status line in terminal and window row 29, exact copy in §7.1; (5) help pages 1–9 with the §7.1 page map, `[?]` on every screen, `[J]ournal` on dock/field; (6) lore wraps, save-error `[F]resh` confirms erase; (7) silent mechanics get visible feedback (rough sleep, wariness, grudge, rare chance, lockout, Heavy, sale, respawn, phase); (8) art subdue intro is a modal over the last fight frame; (9) tool/upgrade/cosmetic effects get in-game copy; (10) art polish, Esc menu (M12), boss journal wiring (M11), `legend.1/2` and `zone.4..8` (M13/M16) stay deferred. |

| P31 | **M11 preflight rulings (user-authorized):** (1) **Boss defeat = Kill or Overkill** for credits, score, Field Record first-defeat, `journal.19`, `runReset`, and `boss_kills`; Overkill respawn stays 40 (Kill 20). (2) **Boat paint** shifts one shade and clips to bbox `x=30,y=42,w=153,h=67`: Abyss Teal ramp 0→1 at the same shades; Foam White 5/10/15→10/15/15; Leviathan Black 5/10/15→0/5/10; outline shade 0 and porthole ramp 1 stay; outside-bbox ramp-0 pixels stay base; `boat00.zsp` header ramp is 1 so the hull `from_ramp=0`/custom LUT is pinned explicitly. (3) **Cosmetics** map by index order: 3/4/5→figureheads, 6/7/8→flags, 9/10/11→decals; the highest owned index per slot shows; no equip UI. (4) **Hoard** jettisons the first non-empty non-keystone hold slot every 3 rounds. (5) **Field Record boat freeze (M11 final review):** `FieldRecord.cosmetics_mask: u32` snapshots `World.cosmetics_owned` at first defeat; it is saved as the optional `[score]` key `field_cosmetics`, written only when nonzero (absent = 0, `data_version` stays 2), and the score art boat uses that frozen mask while the `--screen boat` live screen keeps `World`. Also: boss defeat → credits → score → dock with normal D-route return travel; text keys `boss.1..5` / `cosmetic.1..12`; `LastRun.actions` = `FightState.actions` (combat actions). |
| P32 | **M12 preflight rulings (user-authorized):** (1) keybinds are exactly nine actions — **Strike / Restrain / Equipment / Flee / Attempt / Decline / Continue / Journal / Help**; unknown actions, duplicate keys, non-printables rejected; defaults `s/r/e/f/a/d/c/j/?`. (2) Audio WAVs are **procedurally synthesized offline**; the generator is transitory/uncommitted, the five WAVs + NOTES provenance are committed. (3) Options are start-menu only and **temp-load the active save**, edit `[options]`/`options.cfg` save_slot, then write the active save back through the normal save path; `[options]` keys are `volume`, `keys`, `colorblind`; `save_slot` only in `options.cfg`; no save-format bump. Also: cue requests only in the pure path (`GameState.cue_mask`), HIT=landed Strike, SUBDUE=`OUT_SUBDUE`, KILL=`OUT_KILL`/`OUT_OVERKILL` in `postFight` after the Hull-0 guard and before the boss branch, BOSSKILL only lifetime `boss_kills==0`; never `fight.checkDeath`; M12 adds Esc menu Journal/Map/Save/Quit. |

### Game design

| ID | Decision |
| :--- | :--- |
| A1 | Attack stat on every creature; commons 6–9, rares 9–12 |
| A2 | Player base Speed 10 |
| A3 | Hull 0 = Emergency Ascent; Hull persists everywhere; dock Rest +40; no free heal |
| A4 | Overkill = overshoot ≥ margin (10% base); red zone is a warning only |
| A5 | Subdue legal whenever HP > 0 *(now also requires the chance roll — D7)* |
| A6 | Coupling gated on the other bar being high; universal baseline with overrides |
| B1 | Kill incentive = speed/safety only; no exclusive drops |
| B2 | Grudges Named-only, overkill-only |
| B3 | Tunisteel grudge = flat armor 50%→30% |
| B4 | Mileel → Hooked Barbel; Tunisteel → Steel Fins ×2 |
| C1 | Activated tools 1 charge/expedition; rigged tools passive; owned forever |
| C2 | Mileel flees on a single hit >30% max HP; HP tuned 90→80 so it is reachable |
| C3 | Brine Net ignores Shell/Phasing; Coral Shield negates discharge |
| C4 | Lure prevents blind/decoy; Sonar shows Ghost-Ray flip; Plate halves volley |
| C5 | Precision T2+ tools break on a single hit ≥15 Hull |
| D1 | Lore = manual page 1, shown on fresh install |
| D2 | Player is a scavenger; no name, no face |
| D3 | Journal = personal diary, first-person, past tense |
| D4 | Named creatures rumored, not clued; Legends page: 2 entries in T1 + one per T2–T4 Named (5 total, `legend.1..5`) |
| D5 | Derelict is a mystery — "a signal, not a machine"; journal after first kill |
| D6 | Field Record written on first boss kill only |
| D7 | Subdue Chance + Last Surge |
| D8 | Esc menu: Journal / Map / Save / Quit; options at start menu |
| P33 | **M13 preflight rulings (user-authorized):** (1) legends = 5 total (`legend.1..5`): 2 T1 + one per T2–T4 Named; in-game Legends view from the Journal list via `[L]` (`NAV_LEGENDS=29`), `Esc` back. (2) Journal list pages 19 entries; `[`/`]` change page; `1-9/a-j` select within the page; header `Page n/N`. (3) Roster = 33 new rows (5 commons + 1 Named + 5 rares per tier), total 52, ids 20–52, indices 19–51 appended after the boss; `journal.20..52`; total text count 92. (4) Every T2–T4 row simmed (200 fights, seeds 0–15) with loadouts T2 Hull125/Speed12/Precision10, T3 150/15/15, T4 200/19/25, all Steel Plate; boss feasibility Hull150 and Hull200 + Speed15/Precision15/Plate, Armor; all five variants report-only. (5) `rule_consumed` becomes `[3]u32`; keystones ids 10–12; ARMOR grudge uses `cdef.grudge_value`; every material 1–7 gets a T2–T4 source; no save bump. |
| P34 | **M13.1 playability rulings (user-authorized):** keep all 33 rows and every mechanic; the sim gate measures a prepared player (row `counter_tool`, kill vs subdue, Shell+Brine, phase-aware, Lure/Sonar/Hook/Shield/Gland), not the naive loop; `bar-switch >0` only for subdue/flee; pure kill/overkill exempt; no player-damage creep; residual rows require a STOP-present exact proposal; content/stat changes or counterplay additions only after approval; no save/RNG/phase/audio change. |
| P35 | **M14 preflight rulings (user-authorized):** (D1) T2–T4 rares use **family-base recolors only**; no new bases and no per-creature overlays (boat cosmetic overlays are separate). (D2) the asset budget uses the **resident set**: `non-bg A + largest bg + 512*(A+V) + 3*512 boat-paint LUTs`; demo/full disk RLE caps remain ≤400 KB/≤750 KB. The old "sum every A row" validator/tier formula is retired; `tier_m10_assets.sh` expected values are updated in M14. (D3) Task 0 pins the exact 33-row def id 20–52 → base/from_ramp/to_ramp matrix and full ledger in NOTES: **31 A / 45 V / F**; `bg_z4..bg_z8` append at A indices 26–30; 48 recolor LUTs = 45 V + 3 paint. No save/RNG/phase/audio change. |
| P36 | **M15 preflight rulings (user-authorized):** (1) **100%** = all five boat axes T3 + 12 cosmetics + Derelict defeated + all 52 journal entries unlocked + all 5 legends viewed. (2) Subdue policy: **release rares; sell commons and Named**; both keep parts, so no recipe reservation changes the choice. (3) **No censoring**: every sweep seed must reach 100% by real mechanics; a `days_cap` hit is incomplete/STOP, never a median sample. (4) 1 cycle = 1 day = 2 phases; report days and `field_phases`. (5) Dead day = phase where every reachable Z1–Z8 has no encounter opportunity (`n > 0 && sum(weights) > 0`, same as `rollEncounter`); boss only while eligible; policy cannot hide zones. (6) Telemetry per zone/phase via `encounter.apportion` + `world.available`; materials 1–7 and parts/keystones 8–12 use separate arrays. (7) Tune `data.z98` only; regenerate `fallback_rows.zig`/`defs_golden.txt`; M14 regression always. |
| P37 | **M15 execution ruling (user-authorized):** the three `unlock=4` cosmetics (Derelict Cog, Trench Mark, Boss Sigil) are unlocked by a boss defeat (Kill or Overkill) through `World.cosmetics_unlocked`; this is the **only** approved runtime gameplay change in M15. |
| P38 | **M15 prepared-policy ruling (user-authorized):** the simulator uses a legal prepared expedition policy, not a literal cost-only loop. Zone safety: bands Z1–Z3=1, Z4–Z5=2, Z6–Z7=3, Z8=4; eligible only when band ≤ min(boat Hull tier+1, 4). Prefer eligible zones with an unseen available creature, then a drop needed by remaining upgrades/tools, then cost order. Boss only when gate open, boss undefeated, Hull ≥150, all non-boss journal entries unlocked, and all five axes T3. Tool = Plate for boss, else the chosen zone's available target counter tool. Legends are an explicit no-cost read. Evaluate dead-day/empty-pool telemetry every phase, not only at dock. No goal-aware filtering beyond these legal planning rules. |
| P39 | **M15 prepared-policy corrections (user-authorized B):** dock order is **Craft → Refine → Upgrade → Buy → Select tool → Rest → Depart** so tool recipes are not consumed by refining; tool recipes count as needs; if the current creature's Subdue table contains a needed part, take Subdue even when kill is shorter; boss readiness uses **current** `World.hull >= 150`, not `hullMax`; dead-day accounting starts at the first Hunt, pre-Hunt phases are exempt and tracked as `startup_dead_exempt`. |
| P40 | **M15 completion-policy ruling (user-authorized 1A+2A):** AGGRESSIVE rests at dock until current Hull reaches `min(150, hullMax)` before every departure and is the mandatory completion/S3 policy; every AGGRESSIVE seed must reach 100%. CASUAL is a report-only control (its one-fight-per-trip pacing is intentionally slow). `snapshotMaterials` reads only `World.materials[1..7]`. |
| P41 | **M15 target-rotation ruling (user-authorized):** target selection uses missing-journal defs: if a missing def is available in an eligible Z1–Z8 with positive opportunity, choose such a zone with the fewest recorded encounters for that zone and current phase (rotate by `zone+phase`, never by zone total; do not camp one rare phase). If none, target needed upgrade/tool drops, then cost order. Blocked missing-def zones prioritize the parts/tools that raise the safety band. Boss readiness unchanged. No gameplay/data change. |
| P42 | **M15 normal-route ruling (user-authorized B):** M15 no longer proves 100% completion. It measures normal-route economy/pacing/S3/fights/boss with AGGRESSIVE; CASUAL is report-only. 100% remains theoretically possible and is documented as unproven. S3 is median days-to-boat-T3; cosmetics and boss are reported separately. No completion gate. |
| P43 | **M15 measured-result ruling (user-authorized):** CASUAL 16/16 seeds completed 100%; boat-T3 median 562.5 days (253–1387), 100% median 1956 days. These measured medians are the S3 baseline and supersede the §17 fast-run estimates as gates. AGGRESSIVE is report-only (0/16 boat T3; policy limitation). The four over-LOC files are split rather than grandfathered. |
| P44 | **M16 hardware-first ruling (user-authorized):** M16 first proves the real Win9x build. Generate a git-ignored `lin_bin/undersanded_m16_kit/` containing emitted C, support files, `data.z98`, `sample.txt`, assets + all five WAVs, and OWC/MSVC6 static-CRT scripts. Operator compiles with OWC 1.9 and/or MSVC 6; at least one must produce `under.exe`, then launch/play on Win98SE/64 MB. Both failing or launch failure = HARD STOP; no crash/manual/release/CD/tier work before that pass. Final imports = `KERNEL32`/`USER32`/`GDI32`/**`WINMM`** (WINMM static `waveOut*` fallback; no static DDRAW/DSOUND); manual pages 1–9 + Legends; ship tier nests `tier_m15_balance.sh`. |
| P45 | **M16 hardware UX/perf repair ruling (user-authorized option 1):** the first hardware play pass is not shippable: cell screens are white-terminal, transitions lag, minimize/restore is black, idle CPU is high, and audio is silent. Task 3a is inserted after Task 3 and before crash/manual/release work. Binding repair: dark theme for the game window; top-level dock/map/node pages use the resident zone background as practical with dark body panels; journal/help/submenus stay dark readable panels; cell fallback below 16bpp/px failure; idle loop must block and redraw only on input/animation/focus/restore; cell text must be batched or use the px page path; focus-gained must restore surfaces and force a full repaint without auto-resuming audio; audioOpen must receive the real window HWND and log open/load/play failures. Existing terminal dumps/goldens stay unchanged; no save/RNG/phase/gameplay changes (P46 allows only the ambient replacement). Task 3 passes only after the Task 3a hardware rerun. |
| P46 | **M16 Task 3a rework (user-authorized):** second hardware pass shows the lag is overall, the zone background is hidden by the 16px header + near-black body, and ambient is not noticed although all WAVs contain audio. Binding: Option A presentation — full-screen zone art on top-level dock/map/node, no opaque full-body text box, transparent glyphs with dark shadow/wash; dark readable panels only for journal/help/submenus. Dirty-first/progressive frame job: immediate feedback region on input, dirty row/widget render and present, staged full-page transitions with input polling between chunks, batched glyph runs; only a real game input cancels/restarts a job — key-up/mouse-move/resize/paint events are drained and ignored, never abort a chunk (otherwise only the first 7 rows paint); target input-to-first-pixel <100 ms. Fight art uses retained dirty rects after the first frame; boss sprite only on phase/variant change. `--perf` gains separate page/art/dirty-present/full-present split fields while the existing frame line and golden stay unchanged. Audio keeps the real HWND and one-shot failure logs; add one ambient-success log and replace **only** `assets/audio/ambient.wav` with a CC0/public-domain track (URL/license/SHA256 recorded). Other WAVs/audio data, save/RNG/phase/gameplay unchanged. The first Task 3a implementation pass is superseded; review waits for this rework. |
| P47 | **M16 partial closeout (user-authorized, 2026-12-01):** M16 is closed partially, not completed and not shipped, so the shared stdlib paint/present work can take priority. Tasks 0–3a landed and `undersanded/m16` was merged; Tasks 4–7 (crash UX, manual/release/CD, full operator session, ship tier/final sign-off) are deferred to a future milestone/plan. Hardware compile/play and the P46 pass were exercised out-of-band; formal Task 2/Task 3 records and the Task 3a operator-rerun sign-off are not committed. No release candidate, CD, ship tier, or release claim; the merged build is development evidence only. App-level performance tracking remains in the existing example-performance program. |
| D9 | Manual save; prompt on quit; blocked mid-fight only (travel instantaneous, no persistent in-transit state); no autosave |
| D10 | **Commons auto-roll silently; modal for rare/named only** |
| D11 | **Dialog = Attempt / Fight on / Cancel; F and Esc identical, both set the flag** |
| D12 | **Field Record frozen + Variants Seen + Last Run** |

### Boss

| ID | Decision |
| :--- | :--- |
| BD1 | Adaptive Phase 2, 5 variants (Armor/Sliver/Hoard/Drown/Blur) |
| BD2 | No tier boss; the Derelict self-teaches; boss at end of Tier 4 |
| BD3 | Volley replaces standard attack; overkill → 40 cycles; Restrain disabled + journal line |
| BD4 | Gate = 6 distinct non-boss seen; Hull 150+ telegraphed on the node |

### Calendar and economy

| ID | Decision |
| :--- | :--- |
| E1 | Node Rest +30 with rough-sleep condition; empty pool = safe Rest |
| E2 | Flee = +1 phase **and** normal return travel |
| E3 | Creature flee keeps nothing, counts as seen, normal respawn |
| E4 | Per-zone per-species instances; renormalize; empty pool safe |
| E5 | Renewal from Day of cycle N |
| F1 | Wariness +15 Resolve, next rematch only, no stack |
| F2 | +8 pp/release, cap +40 pp, reset on rare, node-scoped, additive + renormalize |
| F3 | Node lockout 5 cycles + global echo −5 pp per locked node |
| G1 | Distinct part names; tools cost parts; upgrades cost materials |
| G2 | Refine converts all parts of one type per action |
| G3 | Cargo adds to the drop total |
| G4 | Deep materials lose 1/part below E5 |
| G5 | Soft max-all-five; only Heavy is a hard tradeoff |
| G6 | Pace is sacred; drops and costs re-derived to hold it |
| H1 | Roster T1 = 8 common / 2 named / 6 rare / 1 boss (+2 flex: Anemoniacus, Freezing Perch) |
| H2 | Ink never randomizes into Flee |
| H3 | Threshold damage is one-shot on crossing |
| H4 | Speed hidden until a journal entry exists |
| H5 | 0 coins start; cosmetics grayed, 3 unlocked per zone milestone |
| H6 | Sale range 10–70 (T1); rising with tier (§21.3) |
| H7 | Full roster **52**; T1 locked at 17 authored (+2 flex), M13 adds 33 |

### Scope and technical

| ID | Decision |
| :--- | :--- |
| S1 | Boss gate = 6 distinct **non-boss** creatures seen |
| S2 | 2 flex slots reserved at content level |
| S3 | Playtime target = measured CASUAL medians (P43): boat T3 **562.5 days** (253–1387), 100% **1956 days** (1402–7155); AGGRESSIVE report-only (0/16 boat T3) |
| S4 | Journal updates silently; "New entry" indicator; no popups |
| S5 | Ambient loop + 4 one-shot cues |
| S6 | Three presentation modes: art / terminal TUI / console |
| T1 | DirectSound, no callback, no thread; `DSBCAPS_GLOBALFOCUS`; looping ambient |
| T2 | Pause on focus loss; no auto-resume; audio Stop |
| T3 | `data_version` in save; refuse migration |
| T4 | CRC32 over the data section |
| T5 | `--test-rules`; exit 0/1, print count |
| T6 | Data directory = exe directory, **with writability probe + temp fallback** |
| T7 | Minimal full-screen text error screen |
| T8 | Colour-blind: dotted red-zone border + inline numerics |
| T9 | Frame-independent tweens via **raw-tick accumulator** |
| T10 | Sibling module `std_gfx_px`; cell contract untouched |
| T11 | Event-driven timing only |
| T12 | Assets authored as SVG at target size; offline pipeline → `.ZSP` |
| T13 | Backgrounds on-demand loaded (1 resident) |

---

## 39. Still TBD

| Item | When |
| :--- | :--- |
| ~~Playtime target (S3)~~ | closed at M15/P43: CASUAL boat-T3 median 562.5 d, 100% median 1956 d; AGGRESSIVE report-only |
| Score screen visual layout | M11 |
| Options menu exact list | M12 |
| Boss Phase-2 flavor lines (5) | M11 |
| Cosmetic descriptions (12) | M11 |
| T2–T4 creature rows, names, tables | M13 (authoring, rules locked in §21) |
| Legends entries T2–T4 | M13 |
| ~~Derelict kill drops are 5 lines vs `MAX_DROP_LINES`~~ — resolved M8/P26: cap raised to **6**, boss row lands at load-order index 18 | closed |

**No design questions remain open.** Everything above is authoring or measurement.

---

## 40. Authoring Checklist

| Item | Count | Milestone |
| :--- | :--- | :--- |
| Manual page 1 — The Drowned World | 2 paragraphs | M7 |
| Manual pages 2–8 | ~1 page each | M8 |
| Legends page T1 | 2 entries | M8 |
| Journal entries T1 | 18 non-boss + 1 boss = 19 | M8 / M11 |
| Error screen copy | 6 messages | M7 |
| Zone flavor text | 1 paragraph per zone (4 at demo, 9 full) | M8 / M13 |
| Cosmetic descriptions | 12 lines | M11 |
| Boss Phase-2 flavor lines | 5 lines | M11 |
| Last Surge flavor line | 1 line | M2 |
| Field Record title + closing line | 2 lines | M11 |
| Journal/legends T2–T4 | 33 journal entries (`journal.20..52`) + 3 Named legends (`legend.3..5`) | M13 |

---

## 41. What To Build First

The text-mode fight (M2). One creature, four actions, two bars, comparative Speed, the coupling rule, the overkill margin, the Attack stat, the Hull clock, the subdue roll.

Play it twenty times. Ask three questions:

1. Does the creature's behavior make me **switch which bar I push**, mid-fight?
2. Does the equipment slot change **how** I fight, or is it just a damage bonus?
3. Does Speed feel like a **trade-off**, or a dominant stat?

Then M3 proves it in data: yes to all three across the sim gate → the design is proven and the rest of the game is authoring and integration.

**The fight is the game.**

