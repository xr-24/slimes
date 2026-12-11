# Relic Arena

Relic Arena is the working title for a 2D elemental arena shooter on Roblox. The multiplayer movement sandbox pairs a shared 60 Hz movement and collision engine with a pixel-snapped camera and procedural Base Elemental and Relic of Embers sprites in a 1600 × 700 arena.

## Layout

| Source | Roblox destination |
| --- | --- |
| `src/shared` | `ReplicatedStorage.Shared` |
| `src/server` | `ServerScriptService.Server` |
| `src/client` | `StarterPlayer.StarterPlayerScripts.Client` |

The server disables automatic Roblox character spawning and owns player movement and respawns. Clients use the shared simulation for prediction and draw the arena and elemental sprites in a `ScreenGui`.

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

## Local movement playtest

Open `build/RelicArena.rbxlx` in Roblox Studio and choose **Play** for solo testing, or choose **Server & Clients** with two clients from the Test menu. Players initially spawn on opposite teams. Use **T** on one client to regroup at the same spawn and observe movement up close. [Studio testing modes](https://create.roblox.com/docs/studio/testing-modes#multi-client-simulation)

Move with **A/D**, aim with the mouse, and jump with **W/Space**. Press **S** to drop through one-way ledges or hold it to crawl as the Base Elemental. Use **B** to swap forms, **T** to swap teams, and **R** to reset to spawn. The server handles those requests and returns players to their team's spawn after pit falls. **F3** shows the local hitbox, server tick, ping, FPS, input acknowledgements, prediction corrections, and peer count.

For live editing, start `rojo serve` or `.\.tools\rojo\rojo.exe serve` from the repo root and connect using the Rojo Studio plugin. Install the plugin from the pinned CLI with `rojo plugin install` or `.\.tools\rojo\rojo.exe plugin install`. [Rojo installation](https://rojo.space/docs/v7/getting-started/installation/)

## Simulation contract

- The server advances `ArenaMovement` and `StepPlayer` at 60 Hz. Clients predict with the same code and replay unacknowledged inputs when a new baseline arrives. Snapshots preserve previous buttons, ground contact, ignored ledge ID, and remaining air jumps so replay can restore the whole movement state.
- The client sends binary input batches at 30 Hz with up to eight recent commands. The server buffers a few ticks, skips old commands when the queue falls too far behind, and sends paged binary snapshots at 20 Hz. Input and snapshots use unreliable messages. Form, team, and reset requests use a reliable message. Each respawn starts a new generation so messages from the previous life can't carry into the next one.
- Remote players interpolate against the synchronized server clock, 100 ms behind. A respawn snaps to its new position and remote rendering shares the available `EditableImage` updates among visible players.
- Positions are in logical world pixels, with `+X` right and `+Y` down. Velocities are in pixels per second. Tuning keeps its 30 Hz source units and converts at the simulation boundary. The renderer will snap its own coordinates.
- Solid sweeps assume a valid starting pose. Form transitions that enlarge a body will need to check clearance when combat is added.
- The reference checkout uses the half-tick friction divisor `1 + (factor - 1) * 0.5` where the kickoff described an exponential divisor. Airblast uses normal gravity, while Explosion Recovery, Rocket Juggle, and Friendly Juggle use reduced gravity. The reference multiplies gravity by `1.25` on descent. Phase 1 follows these source behaviors.

See the [roadmap and reference paths](docs/roadmap.md) for the remaining phases and Studio API decisions.
