# Beach Volley

Original 2v2 beach volleyball in Godot 4.8 (GDScript). Mode A: stat-driven auto matches where
you choose **who spikes, POW or TEC, and which opponent to aim at**. First to 8 points wins.

See [DESIGN.md](DESIGN.md) for the full design, roadmap and model pipeline.

## Run

Open the folder in Godot 4.8 and press F5, or:

```
godot --path .
```

Godot was installed with winget:
`%LOCALAPPDATA%\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_*\Godot_v4.8-stable_win64.exe`

## Test

```
godot --headless --fixed-fps 60 --path . --script res://tests/run_smoke.gd   # 5 smoke tests, exit code 0/1
godot --headless --path . --script res://tests/balance_report.gd             # win rates & rally stats
godot --path . --script res://tests/screenshot.gd -- <out_dir>               # renders menu + match PNGs
```

(Use the `_console.exe` build on Windows to see output.)

## Layout

| Folder | What |
|---|---|
| `sim/` | Pure match logic (no Nodes, deterministic): `match_sim.gd`, `ai_policy.gd`, `team.gd`, `athlete.gd`, `roster.gd` |
| `data/` | `characters.json` (stats, outfits, signature skills), `outfits.json` (stat bonuses) |
| `game/` | Menu, 3D match scene with capsule placeholders, HUD |
| `tests/` | Smoke tests, balance report, screenshot tool |
| `models/` | **Local only, git-ignored.** Extracted character models never get committed. |

Balance numbers: `DEFAULT_TUNING` in `sim/match_sim.gd` + `data/*.json`.
