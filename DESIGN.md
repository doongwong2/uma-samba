# Beach Volley — Design Summary (v0.1)

Working title: **Beach Volley** (placeholder — pick a real name before any public demo).
An original 2v2 beach-volleyball game in Godot 4 (GDScript). The match *loop design* is inspired
by DOAXVV's stat-driven auto-matches; no DOAXVV names, UI, art or assets are used.

## 1. Decisions so far

| Topic | Decision |
|---|---|
| Engine / language | Godot 4.x (latest stable), GDScript. C# only if a concrete need appears. |
| Gameplay roadmap | **Mode A** auto-sim → **Mode C** hybrid (timing prompts) → **Mode B** full action |
| Match rules | 2v2, rally scoring, **first to 8 points wins**, single game, no win-by-2 |
| Roster | **8 playable characters** (Umamusume models, loaded locally — see §6) |
| Stats | **POW** (power), **TEC** (technique), **STM** (stamina), **SPD** (speed) |
| Gear | **Outfit** only for now (racewear / tracksuit / school swimsuit / G1 swimsuit) → stat bonuses. Support cards maybe later. |
| Skills | 1 **signature skill** per character (auto-triggers on a condition, has a cooldown) + shared **tension boost** (manual) |
| Progression | None. Exhibition matches only. |
| Simulation detail | **Every touch simulated**: serve → receive → set → attack → (block) → dig … |
| Shading | "Close enough" toon look first |
| UI language | English first; strings kept in one place for later translation |
| Audience | Personal now; possibly a public YouTube demo later (see §8 risks) |
| Repo | `scratch/beach-volley`, local git. User creates the GitHub remote later. |

## 2. Presentation rules (fixed)

Plain sports game. These hold for every mode and outfit:
- Broadcast-style sports camera; no close-up/photo/posing modes.
- Secondary physics for hair, skirt and tail only; no chest physics.
- Sports animations only.

## 3. Mode A — the match loop

The match plays itself touch by touch. The player makes the **attack decision** each time their
team gets a controlled ball (after a successful receive/dig):

1. **Who spikes** — either of your two players. Beach rules forbid two touches in a row, so:
   - **the receiver** → normal 3-touch play (partner sets, receiver spikes);
   - **the partner** → *attack on two*: no set, ball a bit worse (pass quality × 0.85),
     but the surprise halves the block chance.
2. **Style** — **POW** (power spike) or **TEC** (feint / placed shot).
3. **Target** — which opponent you aim at.

Plus, any time: **Tension Boost** when the gauge is full.
If the player doesn't decide within a few seconds, an auto choice is made. The AI makes the same
decisions for the opposing team.

### Resolution (starting formulas — balance later)

- **Effective stat** = `base + outfit bonus`, × stamina factor `(0.6 + 0.4 × stamina%)`, × active buffs.
- **Serve**: small fault chance; strength from server POW. Receiver defends with TEC + SPD.
- **Receive / dig**: defence score vs incoming strength. Too low → point for the attackers.
  Otherwise produces a *pass quality*.
- **Set**: setter TEC × pass quality → *set quality*. Small error chance.
- **Attack**
  - **POW**: strength from attacker POW × set quality. Target defends with **POW** + SPD.
    The non-targeted opponent may **block** (stuff = point, soft block = weakened ball).
    Higher error chance on bad sets.
  - **TEC**: strength from attacker TEC × set quality, slightly weaker. Target defends with
    **TEC** + SPD. **Cannot be blocked**; lower error chance.
- **Stamina**: every touch costs stamina (POW spikes most). Skills and tension cost extra.
  Max stamina scales with STM. Low stamina weakens all stats.
- **Tension gauge** (per team): fills on good touches and won points. When full, activate for
  +20% stats for the next 3 rallies, with extra stamina drain.
- **Signature skill**: data-driven trigger (e.g. "POW attack while behind") → effect
  (strength multiplier, ignore block, stamina restore, …), probability, cooldown in rallies.

### Serving
The team that won the last point serves. The same server keeps serving while their team keeps
scoring; each time a team wins the serve back, its other player serves (real beach rotation).

### Outcome model
Receives use a logistic fail chance on `defence / incoming strength` (≈20% fail at an even
matchup), so rallies end at a sensible rate. All numbers live in one tuning table in
`sim/match_sim.gd` (`DEFAULT_TUNING`) for the later balancing pass, and
`tests/balance_report.gd` prints per-character win rates and rally stats.

## 4. Roster (draft — easy to change in `data/characters.json`)

| Character | Leaning | Signature skill (our own mechanic) |
|---|---|---|
| Special Week | all-rounder | **Comeback Spike** — POW attack +35% when tied or behind |
| Silence Suzuka | SPD | **Early Lead** — serve +40% strength |
| Tokai Teio | TEC | **Light Step** — TEC attack +35% |
| Maruzensky | POW | **Top Gear** — POW attack ignores block |
| Oguri Cap | STM | **Second Wind** — on receive at <40% stamina, restore 15 stamina |
| Gold Ship | chaos | **Wild Card** — any attack ×0.8–1.8 random |
| Vodka | POW | **Full Throttle** — POW attack +30% |
| Daiwa Scarlet | TEC/defence | **Pride Dig** — receive quality +35% |

### Outfits (stat bonuses)

| Outfit | Bonus | Availability |
|---|---|---|
| G1 racewear | +4 all | everyone |
| School tracksuit | +8 STM, +6 SPD | everyone |
| School swimsuit | +6 SPD, +6 TEC | everyone |
| G1 swimsuit | +8 POW, +6 TEC | only characters who have one (e.g. Maruzensky, Gold Ship) |

## 5. Architecture

```
beach-volley/
  project.godot
  DESIGN.md
  data/            characters.json, outfits.json   (pure data, tunable)
  sim/             pure GDScript (RefCounted, no Nodes) — deterministic, seeded RNG
    match_sim.gd   touch-by-touch state machine, emits event dictionaries
    athlete.gd     runtime player state (stamina, buffs, cooldowns)
    team.gd        two athletes, score, tension
    ai_policy.gd   attack-decision heuristics (used for CPU team and auto-choice)
    roster.gd      loads/validates data files
  game/            Godot scenes: menu, 3D court, placeholder capsules, HUD
  tests/           headless smoke tests (godot --headless)
  models/          LOCAL ONLY, git-ignored — extracted character models
```

- The sim never touches the scene tree, so it runs headless for tests and so modes C and B can
  reuse it (they replace "decide by stats" with "decide by player timing/inputs" per touch).
- The 3D scene only *plays back* sim events (ball arcs, who moves where, score updates).

## 6. Character models (Umamusume)

- Source: user's own Steam install (`AppData\LocalLow\Cygames\Umamusume\dat`, plain UnityFS
  bundles; the `meta` index is encrypted). We do not write decryptors.
- Extraction is offline and personal use only; it is against Cygames' ToS — the user's call.
- Models live in `models/` which is **git-ignored**. Nothing from the game is ever committed.

### Pipeline (researched — to be validated in M3)
1. **UmaViewer** (github.com/katboi01/UmaViewer; supports Global; reads the encrypted meta
   itself; no license file → use, don't redistribute). Region = Global, point at the
   `LocalLow\Cygames\Umamusume` folder (needs `meta`, `master/master.mdb`, `dat`; do the in-game
   "Download All" first). Load character + outfit → **export PMX** (its only model format;
   README calls export "incomplete").
2. **Blender 4.2–4.5** + **mmd_tools** → import PMX. Optional: Blender-Uma-Addon (bone cleanup).
   Apply transforms (scale 1), delete MMD rigid bodies.
3. Export **glTF 2.0** with skin + shape keys; copy `_diff` / `_shad_c` / `_base` / `_ctrl` textures.
4. **Godot**: import glTF; ShaderMaterial toon shader (ramp from `_shad_c`, masks from
   `_base`/`_ctrl`; start from a generic MIT cel shader); **SpringBoneSimulator3D** chains for
   hair / tail / skirt only (no chest chains — see §2).

Asset layout: body per outfit `bdy{id}_{costume}`, head `chr{id}_{costume}`, tail
`tail{id}_{costume}`; UmaViewer merges head/tail onto the body by bone name. The face is
bone-driven in-game; UmaViewer bakes expressions into blendshapes.

- Until then: capsule placeholders (`match.gd::_make_body` is the swap point).

## 7. Animations

Mixamo for basics + AI video mocap (e.g. Rokoko Vision / DeepMotion) for gaps (spikes, dives),
retargeted via a bone map. IK hand/ball layer added for modes C/B.

## 8. Smoke tests

Run headless: `godot --headless --path . --script res://tests/run_smoke.gd`
1. **Boots** — all scripts and scenes load without parse errors.
2. **Critical path** — a match starts and ends with a winner at 8 points.
3. **No hangs / crashes** — 1,000 seeded matches, each with an event-count watchdog.
4. **Invariants** — legal scores, alternating servers, valid ball state, stamina in range, events in legal order.
5. **Assets / data** — data files validate (8 characters, known stats, valid skills/outfits); main scene instantiates.

## 9. Risks / open items

- **Public demo with Umamusume models**: a YouTube demo shows extracted Cygames assets in an
  unofficial game. That can attract takedowns. Option: record public demos with original
  (e.g. VRoid) characters and keep Uma models private.
- Toon shader effort may be larger than expected.
- Animation retargeting quality across 8 characters × 4 outfits.

## 9b. Balance findings (first report, 4,000 AI matches — fix in the balance pass)

- Pace is fine: ~12.6 rallies/match, ~7.4 touches/rally, average margin 3.4 points.
- Point mix: kills 70%, aces 11% (was 16% → serve strength lowered), errors ~16%, blocks 3%.
- POW vs TEC usage ~47/53 with similar kill rates — the core choice is balanced.
- **TEC is overloaded**: it drives serve-receive, setting, TEC attacks and TEC defence.
  Tokai Teio (TEC 84) wins ~70%, Daiwa Scarlet ~58%; SPD-heavy Silence Suzuka ~40%.
  Likely fix: give SPD a bigger role (dig reach, serve receive) and/or move setting to its own
  weighting.
- Oguri Cap's skill almost never fires (stamina rarely <40% in an 8-point match).
  Likely fix: change trigger threshold or make it "after a long rally".

## 10. Milestones

1. **M1 — Mode A sim + smoke tests** (headless, no visuals).
2. **M2 — Playable Mode A** with capsule placeholders: team select, 3D court, HUD, decisions.
3. **M3 — Model spike**: one character extracted → imported into Godot → standing on the court.
4. M4 — Toon shader + animations for all 8.
5. M5 — Mode C timing prompts.
6. M6 — Mode B action.
