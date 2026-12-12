# Relic Arena

Relic Arena is the working title for a 2D elemental arena shooter on Roblox. The multiplayer sandbox includes the Relic of Embers combat kit, forced devolution, and three training dummies in a 1600 × 700 arena.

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

## Studio combat playtest

Open `build/RelicArena.rbxlx` in Roblox Studio and choose **Play** for solo testing, or **Server & Clients** with two clients from the Test menu. Players initially spawn on opposite teams. The Red side can practice extinguishing its burning ally on the west approach, reflecting orbs from the Blue turret on the east approach, and fighting the Blue target on the center ledge. [Studio testing modes](https://create.roblox.com/docs/studio/testing-modes#multi-client-simulation)

Move with **A/D**, aim with the mouse, and jump with **W/Space**. Press **S** to drop through one-way ledges. **M1** fires Flame Stream or Ember Lance, **M2** uses Thermal Burst, and **Q/1/2** selects the weapon. In your own spawn room, open the Relic selector with **B/R** and click Embers or press **Enter**. Use **T** to change teams and **F3** to show the hitbox and network diagnostics.

Lethal combat damage turns Embers into a crawling Base Elemental with 1 HP. Hold **M1** to split and resist part of the incoming damage. Base has one air jump. It grows while regenerating and reforms at full Relic health once there is room. Reclaim grounded motes from your own devolution for healing and faster regeneration. A lethal follow-up resets recovery. A pit fall returns you to spawn at full Relic health.

For live editing, start `rojo serve` or `.\.tools\rojo\rojo.exe serve` from the repo root and connect using the Rojo Studio plugin. Install the plugin from the pinned CLI with `rojo plugin install` or `.\.tools\rojo\rojo.exe plugin install`. [Rojo installation](https://rojo.space/docs/v7/getting-started/installation/)

## Simulation contract

- The server advances `ArenaMovement` and `StepPlayer` at 60 Hz. Clients predict with the same code and replay unacknowledged inputs when a new baseline arrives. Snapshots preserve previous buttons, ground contact, ignored ledge ID, and remaining air jumps so replay can restore the whole movement state.
- The client sends binary input batches at 30 Hz with up to eight recent commands. The server buffers a few ticks, skips old commands when the queue falls too far behind, and sends paged binary snapshots at 20 Hz. Input and snapshots use unreliable messages. Spawn Relic and team requests use a reliable message. Each respawn starts a new generation so messages from the previous life can't carry into the next one.
- Clients predict weapon resources and cooldowns. The server owns projectile contacts, damage, afterburn, devolution, motes, and reformation. Snapshots carry actors, projectiles, and recent combat feedback.
- Remote players interpolate against the synchronized server clock, 100 ms behind. A respawn snaps to its new position and remote rendering shares the available `EditableImage` updates among visible players.
- Positions are in logical world pixels, with `+X` right and `+Y` down. Velocities are in pixels per second. Tuning keeps its 30 Hz source units and converts at the simulation boundary. The renderer will snap its own coordinates.
- Solid sweeps assume a valid starting pose. Form transitions that enlarge a body will need to check clearance when combat is added.
- The reference checkout uses the half-tick friction divisor `1 + (factor - 1) * 0.5` where the kickoff described an exponential divisor. Airblast uses normal gravity, while Explosion Recovery, Rocket Juggle, and Friendly Juggle use reduced gravity. The reference multiplies gravity by `1.25` on descent. Phase 1 follows these source behaviors.

See the [roadmap and reference paths](docs/roadmap.md) for the remaining phases and Studio API decisions.
