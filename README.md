# Relic Arena

Relic Arena is the working title for a 2D elemental arena shooter on Roblox. Phase 1 provides the shared movement and collision engine, Base Elemental and Relic of Embers form data, and a 1600 × 700 sandbox definition. The first rendered playtest begins in Phase 2.

## Layout

| Source | Roblox destination |
| --- | --- |
| `src/shared` | `ReplicatedStorage.Shared` |
| `src/server` | `ServerScriptService.Server` |
| `src/client` | `StarterPlayer.StarterPlayerScripts.Client` |

The server entry point disables automatic character spawning, and the client hides the default health and backpack UI. The arena is currently level data, so Play in Studio starts without a visible arena or controlled character.

## Build and verify

Run the checks from the repo root in PowerShell.

```powershell
.\scripts\check.ps1
```

The script runs strict Luau analysis and simulation tests, checks the Roblox scripts against API definitions and the Rojo sourcemap, then builds `build/RelicArena.rbxlx`. Git ignores the build output, downloaded tools, and sourcemap.

The script accepts CLI tools on PATH or under these local directories.

| Tool | Version | Local directory |
| --- | --- | --- |
| [Rojo](https://github.com/rojo-rbx/rojo/releases/tag/v7.7.1) | 7.7.1 | `.tools/rojo` |
| [Luau CLI and analyzer](https://github.com/luau-lang/luau/releases/tag/0.750) | 0.750 | `.tools/luau` |
| [Luau LSP](https://github.com/JohnnyMorganz/luau-lsp/releases/tag/1.70.1) | 1.70.1 | `.tools/luau-lsp` |

Save the [matching Roblox API definitions](https://raw.githubusercontent.com/JohnnyMorganz/luau-lsp/1.70.1/scripts/globalTypes.None.d.luau) as `.tools/luau-lsp/roblox.d.luau`. Rokit users can install the pinned Rojo version with `rokit install`.

Open the generated place locally in Studio for a build inspection. For live editing, start `rojo serve` or `.\.tools\rojo\rojo.exe serve` from the repo root and connect using the [Rojo Studio plugin](https://rojo.space/docs/v7/getting-started/installation/).

## Simulation contract

- `StepPlayer` advances one 60 Hz tick and returns a fresh state. Prediction can replay the same function from an authoritative baseline. Keep the previous buttons, ground contact, ignored ledge ID, and remaining air jumps in the state used for replay.
- Positions are in logical world pixels, with `+X` right and `+Y` down. Velocities are in pixels per second. Tuning keeps its 30 Hz source units and converts at the simulation boundary. The renderer will snap its own coordinates.
- Solid sweeps assume a valid starting pose. Form transitions that enlarge a body will need to check clearance when combat is added.
- The reference checkout uses the half-tick friction divisor `1 + (factor - 1) * 0.5` where the kickoff described an exponential divisor. Airblast uses normal gravity, while Explosion Recovery, Rocket Juggle, and Friendly Juggle use reduced gravity. The reference multiplies gravity by `1.25` on descent. Phase 1 follows these source behaviors.

See the [roadmap and reference paths](docs/roadmap.md) for the remaining phases and Studio API decisions.
