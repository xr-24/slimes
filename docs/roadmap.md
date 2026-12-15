# Slime Arena — Status and roadmap

**Current milestone reached — one playable King of the Hill round, from draft through rematch.** The next priority is a four-player Studio session. The main uncertainty is how the systems interact when both teams are actively trying to win.

[Design philosophy](game-design.md) · [Build and controls](../README.md) · [Core values and hill rules](slime-cores.md)

## What is in

| Area | Playable today | Still needs evidence or work |
| --- | --- | --- |
| Core Skeleton | Main Menu, Server Browser, Host Room (`ReserveServer` + Studio fallback), Local Practice, Options & Rebindable Controls, Pause Menu, Loading Screens, Spectate, Kill Feed, Auto-Balance | Live universe multi-server `MemoryStoreService` / `TeleportService` stress test |
| Maps & Rotation | Four maps (`practice_flat`, `koth_basalt`, `koth_canopy`, `koth_citadel`), `MapRotation`, `VoteCoordinator` (end-of-round + RTV), dynamic renderer & codec rebuild | Additional map layouts & custom map authoring polish |
| Bots (BotBrain) | `NavGraphBuilder`, `NavGraph` A*, `KitPolicy` for all 7 cores + Base recovery, `BotBrainController`, staggered `BotManager` (Practice + Online 3v3 autofill) | Tuning bot aggression and per-map flank priorities from playtests |
| Match | Mirrored KOTH maps, protected team spawns, low and high routes, two-level hill, independent team clocks, overtime, enriched Tab scoreboard and automatic rematches | Live matches with teams, late joins and departures. Route balance, spawn pressure and the clarity of overtime. |
| Core selection | One Offense, one Defense and Water per player. Two side pickups expand the hand. Primordial above center enables field switching. | Pickup value, frequency of useful switches and whether hill ownership also locks down Primordial. |
| Combat | Seven kits with distinct movement, projectiles, healing, area denial, structures and hit feedback | Counterplay in groups, sustain under focus fire and overlapping ability warnings. Two original Support slots remain open. |
| Recovery | Lethal hits force a crawl. Goo speeds healing. Full recovery restores the equipped core when there is room. | Can a crawler escape a defended point? Can reformation stall under cover? How often do opponents reset the same player? |
| Presentation | Procedural low-resolution bodies and attack effects, fixed elemental colors, hill ring, pickup gems, core menu, loading overlay, kill feed and HUD | Liquid transitions between forms, distinct combat and objective audio, crowded-fight readability and a fallback if the shared image fails. |
| Practice | Client-local `WorldRuntime` with selectable map (`practice_flat` or KOTH maps), configurable friendly/enemy BotBrain counts, and optional passive dummies | Keep this fast to use for isolated checks whenever a kit changes. |
| Multiplayer | Server-owned simulation, client prediction and reconciliation, `ClockSync` adaptive interpolation, paged snapshots, `DataStoreService` settings and F3 diagnostics | Studio testing under latency and packet loss, frame pacing with several bodies and effects, and memory limits on target devices. |

### Evidence so far

The latest verification suite (`scripts/check.ps1`) runs strict `luau-analyze`, Phases 1–16 headless simulations (`tests/Phase1.luau`–`tests/Phase16.luau`), strict Roblox `luau-lsp --flag:LuauSolverV2=true`, and Rojo builds for `build/RelicArena.rbxlx` and `build/Practice.rbxlx`. **Live Roblox universe multi-server teleportation and high-player-count Studio soak testing remain to be exercised in Studio/published place.**

## 1. Play a full 2v2 before expanding the roster

Open `build/RelicArena.rbxlx` with **Server & Clients** in Studio. Use four clients and, for the gameplay questions, four human players. A single tester switching windows can check replication and transitions. Use [the controls](../README.md#studio-combat-playtest) and keep the first session on the current tuning.

| Pass | What to do | What to record |
| --- | --- | --- |
| First impression | Play a round with minimal coaching. Ask each player who owns the point and what they can equip. | Confusion about the draft, gates, ledges, clocks, pickup ownership or how to switch. |
| Routes and pressure | Try both approaches from both teams. Compare a fast opener with Ice. Give the losing side a chance to regroup. | Time to first contact, unused routes, safe exits and whether defenders can hold both spawn approaches. |
| Recovery | Force a fight on the lower floor, then under an arch. Protect one crawler and pursue another. | Time out of combat, repeated resets, stuck growth and whether either player has a meaningful escape or pursuit choice. |
| Economy | Collect side gems and Primordial. Switch while wounded. Check choices again after expiry and reformation. | Which team held the hill at each pickup, which unlocks got used and whether the lead changed afterward. |
| Endgame | Contest as a clock reaches zero. Try both a steal and a withdrawal. Stay through the next draft. | Agreement across clients on winner, point state, timers, fresh hands and cleared structures. |
| Network | Join and leave mid-round. Repeat a busy exchange with network emulation and F3. | Stale players or effects, movement corrections, ping, frame drops and disagreements about hits or position. |

**Session notes** — Copy one row per round. Include a clip or reproduction steps for a failure when available.

| Build / players | Teams and opening cores | First contact / route | Pickup team / hill owner | Recovery or readability issues | Winner / overtime | One change to try |
| --- | --- | --- | --- | --- | --- | --- |
| | | | | | | |

Move on when both teams can finish and restart a round, players understand the objective and the biggest recurring frustration has a reproducible example. Fix any state disagreement, stuck player or broken rematch first.

## 2. Make fights and recovery easy to read

- Review one busy capture from both teams' perspectives. Check elemental silhouettes, the hill boundary, owner and challenger, incoming lightning, armed spires, roots, healing links and devolved silhouettes.
- Start with the cue that players missed most. Use pose, timing, contrast and sound before adding more visual effects. Preserve the clean playfield.
- Give hits, healing, devolution, reform, capture, overtime and Primordial expiry distinguishable audio. Build the liquid transition between Base and each core while keeping the instant of gameplay control clear.
- Repeat the same exchange. A player should be able to identify what hit them, where they could have moved and whether they can contest.

## 3. Tune the round using the session notes

Treat all current timers and ranges as starting values. Change one variable per comparison. If the owner monopolizes Primordial, try a different access route or spawn time. If leaving the hill for a side gem never pays off, test the trip back to spawn. If fights stall, separate healing, recovery and map cover before changing damage across the roster.

Use [Practice](../README.md#studio-combat-playtest) to isolate individual attacks, then repeat the team scenario. Keep the SGG comparison values in [the notebook](slime-cores.md) alongside intentional deviations. Add a regression test for every reproducible rules bug.

## 4. Expand once the first map works

1. Prototype one original Support around a team need seen in play. Test drafts without Water, then use the result to guide the second slot. Neither design is locked.
2. Test a second layout only when it answers a specific question about routes, range or recovery. Keep the first layout available for comparison.
3. Before widening access, exercise the intended player count on representative devices. Check image allocation failure, input and HUD usability, frame times and network behavior. Decide which devices and control schemes to support based on those tests.

Free-for-all is an open direction. Before changing the rules, prototype how Water heals, how Bloom's Lily chooses beneficiaries and what the draft offers solo players. The current team build also needs a way to recognize allies without recoloring their bodies.

Team size, final round length and the two Support identities are open decisions. The 2v2 session is a practical starting point.

## Implementation map

| Change | Start here |
| --- | --- |
| World runtime, rotation & voting | [WorldRuntime](../src/shared/Runtime/WorldRuntime.luau), [MapRegistry](../src/shared/Maps/MapRegistry.luau), [MapRotation](../src/shared/Maps/MapRotation.luau), and [VoteCoordinator](../src/shared/Maps/VoteCoordinator.luau) |
| BotBrain AI & navigation | [NavGraphBuilder](../src/shared/BotBrain/NavGraphBuilder.luau), [BotBrainController](../src/shared/BotBrain/BotBrainController.luau), [KitPolicy](../src/shared/BotBrain/KitPolicy.luau), and [BotManager](../src/shared/BotBrain/BotManager.luau) |
| Menus, loading & lobby | [UiState](../src/shared/UI/UiState.luau), [LoadingScreen](../src/client/UI/LoadingScreen.luau), [MainMenu](../src/client/UI/MainMenu.luau), [ServerBrowser](../src/client/UI/ServerBrowser.luau), and [RoomTeleportService](../src/server/Lobby/RoomTeleportService.luau) |
| Draft, drops, hill and timers | [HillMatch](../src/shared/Sim/HillMatch.luau) and [AuthoritativeWorld](../src/server/AuthoritativeWorld.luau) |
| Map and traversal | [SandboxArenaLevel](../src/shared/Levels/SandboxArenaLevel.luau) and [ArenaMovement](../src/shared/Sim/ArenaMovement.luau) |
| Kits and recovery | [RelicRegistry](../src/shared/Config/RelicRegistry.luau), [WeaponRegistry](../src/shared/Config/WeaponRegistry.luau), [FieldAbilities](../src/shared/Sim/FieldAbilities.luau) and [DevolutionRules](../src/shared/Sim/DevolutionRules.luau) |
| Rendering and HUD | [Void](../src/shared/Void), [Slimes](../src/shared/Slimes), [WorldCanvas](../src/client/WorldCanvas.luau) and [HudController](../src/client/HudController.luau) |
| Network and diagnostics | [ClockSync](../src/shared/Net/ClockSync.luau), [BufferCodec](../src/shared/Net/BufferCodec.luau), [PredictionController](../src/client/PredictionController.luau) and [ClientSessionController](../src/client/ClientSessionController.luau) |

Rendering references from the original roadmap — [Camera](https://create.roblox.com/docs/workspace/camera), [AssetService](https://create.roblox.com/docs/reference/engine/classes/AssetService#CreateEditableImage) and [EditableImage](https://create.roblox.com/docs/reference/engine/classes/EditableImage).

## OpenGarrison references

Use these paths relative to the separate OpenGarrison fork to compare timing and behavior. Relic Arena has an independent Rojo build and uses original characters and arena data.

| Reference | Path in OpenGarrison |
| --- | --- |
| Ground drive, friction, blast states, gravity | `Core/Simulation/Core/LegacyMovementModel.cs` |
| Gravity integration and movement order | `Core/Entities/Players/Movement/PlayerEntity.Movement.Runtime.cs` |
| Magma movement tuning | `Core/Content/Gameplay/stock.gg2/classes/pyro.json` |
| Flame stream and flare tuning | `Core/Content/Gameplay/stock.gg2/items/weapons/weapon.flamethrower.json` and `weapon.pyro-flaregun.json` in the same directory |
| Procedural motion | `Client/Rendering/Players/VoidProceduralPlayerRenderer.cs` |
| Regeneration, poses and goo chunks | `Plugins/Packaged/Server/Lua.VoidClass/main.lua` |
| Pixel hitbox and field kernel | `Core/Gameplay/VoidProceduralModel.cs` |
| Split resistance and forced crawl hooks | `Core/Gameplay/VoidFormState.cs` |
