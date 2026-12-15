# Slime Arena

Slime Arena is a 2D slime shooter with an offline Windows playtest and a Roblox multiplayer build. Windows opens in a free-for-all on Vesper against five bots. Start as a crawling slime, choose one of three drafted cores and fight for control of the hill. When you lose a fight, steer your surviving goo to safety and grow back into your equipped form. The project and main build still use the name `Relic Arena`.

| Start here | What it covers |
| --- | --- |
| [Game design](docs/game-design.md) | The player experience, design principles, visual direction and role of each core |
| [Status and roadmap](docs/roadmap.md) | What works today, what needs testing and the next 2v2 playtest |
| [Core notebook](docs/slime-cores.md) | SGG comparisons, ability values, interactions and King of the Hill rules |

Each core has a fixed palette across both teams. The default Roblox build runs team King of the Hill. The separate Practice build keeps the flat floor, two passive dummies and unrestricted kit selection.

## Offline Windows playtest

Run `python desktop/build.py` from the repository root on Windows x64 with Python 3.10+, CMake 3.24+ and Visual Studio 2022 C++ Build Tools with the Windows SDK. The first build downloads checksum-pinned Luau 0.750 source. The build packs the dependency graph into Luau bytecode, embeds it in a statically linked executable and runs a 1,440-frame smoke test before producing `build/SlimeArena-Windows.zip`. Distribute the ZIP with the notices and [controls](desktop/Tester.txt). The client requires no separate runtime or network access.

The native host in `desktop/main.cpp` displays the 640 × 360 scene at integer scale. The desktop loop directly drives WorldRuntime at a target of 60 Hz and shares the Roblox client's procedural renderer, attack art, camera, goo, HUD atlas and Vesper data. The desktop HUD and background drawing are adapted. Audio, multiplayer, account services, the lobby and Studio-specific effects are outside this build.

Desktop launches into Vesper FFA against five bots. Press 1–3 to pick a rolled core with Orbit, or press Shift+S or Shift+Down to cycle through the bar with Splash. S or Down crouches or drops through a ledge. Pickups append slots. Base is reserved for recovery. F5 starts a fresh FFA, F6 opens flat Practice, F7 starts 2v2 KOTH and F9 opens Vesper Practice. Use F2 to compare full redraws with the Roblox client cadence, F3 for FPS, F4 for a clean view and F8 to capture the logical framebuffer. Compare at 1280 × 720 in Studio and at 2× window scale on desktop. The toggle isolates body redraw cadence. It does not measure Studio overhead, network interpolation or display filtering. For automated checks, run `SlimeArena.exe --test` or `SlimeArena.exe --window-test` in a writable scratch directory. The latter runs a hidden window for 60 frames with scripted key events. Both write BMP files to the working directory.

## Layout

| Source | Roblox destination |
| --- | --- |
| `src/first` | `ReplicatedFirst` |
| `src/shared` | `ReplicatedStorage.Shared` |
| `src/server` | `ServerScriptService.Server` |
| `src/client` | `StarterPlayer.StarterPlayerScripts.Client` |

The server disables automatic Roblox character spawning and owns player movement, BotBrain autofill, map rotation, voting, and respawns. Clients boot into a Main Menu (Quickplay, Server Browser, Host Room, Client-Local Practice, Options, Controls), use the shared simulation for prediction and local Practice, and draw the arena and elemental sprites in a `ScreenGui`.

## HUD and player identification

The mint chevron and foot brackets mark your slime. A coral X marks enemies, a blue cross marks allies, and a gold pointer marks the player you are watching. In FFA all opponents count as enemies regardless of team. Each visible slime shows current HP and a bar relative to its own maximum. The pale strip shows recent damage, amber indicates 25% HP or less, and a striped violet bar tracks recovery toward 50 HP while devolved.

The client includes the generated atlas. To rebuild it, run <code>python -B scripts/hud.py</code> with Pillow, NumPy and the local Luau CLI installed. Pass the folder containing karmatic_arcade.zip and pixelsplitter.zip as the optional first argument. The default folder is Downloads. PixelSplitter by Manfred Klein supplies the interface lettering and Karmatic Arcade by Vic Fieger supplies display lettering. Text entry, longer wrapped text, score tables and unsupported glyphs retain native text rendering.

## Build and verify

Run the checks from the repo root in PowerShell.

```powershell
.\scripts\check.ps1
```

The script runs strict Luau analysis and simulation tests, checks the Roblox scripts against API definitions and the Rojo sourcemap, then builds `build/RelicArena.rbxlx` and `build/Practice.rbxlx`. Git ignores the build output, downloaded tools, and sourcemap.

The script accepts CLI tools on PATH or under these local directories.

| Tool | Version | Local directory |
| --- | --- | --- |
| [Rojo](https://github.com/rojo-rbx/rojo/releases/tag/v7.7.1) | 7.7.1 | `.tools/rojo` |
| [Luau CLI and analyzer](https://github.com/luau-lang/luau/releases/tag/0.750) | 0.750 | `.tools/luau` |
| [Luau LSP](https://github.com/JohnnyMorganz/luau-lsp/releases/tag/1.70.1) | 1.70.1 | `.tools/luau-lsp` |

Save the [matching Roblox API definitions](https://raw.githubusercontent.com/JohnnyMorganz/luau-lsp/1.70.1/scripts/globalTypes.None.d.luau) as `.tools/luau-lsp/roblox.d.luau`. Rokit users can install the pinned Rojo version with `rokit install`.

## Studio combat playtest

Open `build/RelicArena.rbxlx` in Roblox Studio and choose **Play** for solo testing, or **Server & Clients** with two clients from the Test menu. One player starts the round. Joining players fill the smaller team. The first two players start on opposite sides.

- Choose one of the three offered cores during the 10-second setup. Click a row, press its displayed number or press **Enter** for the drafted Offense core. Open the menu again with **B/R**. Base can only crawl inside spawn. The gates let teammates through, and spawn protects and heals you.
- Follow the ledges to center. Use **S** to drop through a striped ledge. Build three seconds of capture progress between the posts on either central floor. Both teams together pause progress. Leaving the point lets progress drain. The owner's 90-second clock keeps counting down even when the point is empty. Hold **Tab** for time spent on the hill by player.
- Touch a colored gem on a side arch to unlock that core for the round. Equip it back in spawn. The purple Primordial gem above center appears after 15 seconds. It lets you switch in the field with **B/R** for 12 seconds. You keep your last form at expiry.
- For an overtime test, let the opposing team take the hill, then enter before their clock reaches zero. Stay on the point until you steal it or leave and let the capture bar drain. The winner appears for eight seconds before the next draft.

For unrestricted kit testing, open `build/Practice.rbxlx`. Two passive slimes stand on the flat floor without labels. In solo play the closer one is a wounded teammate and the farther one is an opponent. After three seconds at full health the friendly dummy returns to one-third health for another healing test. [Studio testing modes](https://create.roblox.com/docs/studio/testing-modes#multi-client-simulation)

Move with **A/D**, aim with the mouse, and jump with **W**. Hold **S** to melt while grounded. Open the core selector with **B/R** in spawn. In practice all cores are available, including **1** for Base. The remaining shortcuts are **2** for Magma, **3** for Ice, **4** for Water, **5** for Tempest, **6** for Gale, **7** for Geode or **8** for Bloom. **Enter** picks Magma in practice. Use **T** in spawn to change teams when balance permits and **F3** for shortcuts and diagnostics.

**M1** fires the primary action. **Space** directly activates the secondary power. **M2** handles class abilities, including Water’s projectiles. Ice and Water reload automatically between shots.

| Core | M1 | Space | M2 |
| --- | --- | --- | --- |
| Magma | Flame ignites enemies. Release M1 when empty. | Hold Space for Wildfire. Steer with the cursor for up to 1.5 seconds. You are invulnerable until you release, time out or ram an enemy to ignite them. Recharge takes 2.5 seconds. | None. Gale has Burst. |
| Ice | Icicles slow your movement while firing. | Hail fires a fan of five fragments. | Ice Block roots you while healing. Press again to cancel at double cooldown. You can still take damage. |
| Water | Hold to heal an ally or drain an enemy. Release to retarget. Hold W to bounce. | At full charge, Surge protects you and your linked ally for up to eight seconds. | Drops arc under gravity. |
| Tempest | Shock hits a short cone. Jump again in midair for a second upward impulse. Steer the 0.3-second plasma dodge with A/D. | Lightning strikes the clicked point through cover after 1.5 seconds. | None |
| Gale | Float a bubble until enemy contact. | Burst damages and pushes enemies and launches bubbles. | Pop all your bubbles. |
| Geode | Fire a shattering crystal. | Plant a spire on solid ground. Enemy proximity starts a 1.5-second fuse. | None |
| Bloom | Whip enemies. Grapple terrain only if the whip misses enemies. | Roots slow enemies by 20% after 3 seconds, or 1.5 seconds near an allied Lily. | Plant Thorn for three Seeds or use Shift+M2 for Lily for two. |

See [core tuning, playtest notes and draft roles](docs/slime-cores.md).

## Base and Void mechanics

The full Base moveset below is available in Practice. Hill rounds start with a crawl confined to spawn until you equip a core. Forced devolution also locks the crawl, but lets you move around the arena. The Primordial pickup grants temporary access to every elemental kit.

The Base Elemental draws on Void, the OpenGarrison plugin class (`Plugins/Packaged/Server/Lua.VoidClass/main.lua`, `Core/Gameplay/VoidProceduralModel.cs`, `Client/Rendering/Players/VoidProceduralPlayerRenderer.cs`).

- **Stats:** 50 HP, run power 1.15, jump 8.0, one air jump, collision box (-8, -22, 8, 24).
- **Hold M1 to Split.** The body peels open down the center. While M1 is held in the Split pose, combat damage is scaled by 0.70, and once the blend passes 42% shots pass through the open channel.
- **Hold M2 to Melt** into a low crawling slug. Melt changes the silhouette and hurtbox, not the run speed.
- **Pose timing:** pose blend counts source ticks from 0 to 12. Holding adds 2 per source tick and releasing removes 1, so a pose opens in 0.2 s and closes in 0.4 s. M1 wins over M2.
- **Pixel hitbox:** the server evaluates Void's procedural silhouette on a 44 × 36 art-cell grid for every shot that reaches the Base form's broad-phase box. The seven elemental forms use their class bounds.
- **Goo:** each hit of 4 or more damage (summed per source tick) sheds a chunk, up to four, but not while crawling. Chunks bounce, settle, then crawl back toward their owner within 94 px. Reabsorbing one heals 3 HP and adds 5 HP/s for 3 s in any form.
- **Forced devolution:** lethal combat damage locks a full Melt crawl at 1 HP and quarter scale, clears afterburn, and throws three chunks. Regeneration runs at 8.2 HP/s and scale grows as `0.25 + 0.75 * frac^0.82`. Another lethal hit resets to 1 HP. At 50 HP the player reforms into the equipped core once there is room.

Each slime uses a 76 x 60 procedural canvas with two world pixels per cell on each axis. Attacks share that grid.

The client renders Void with the full procedural body: four spring globules, eight braided cords, five Verlet feelers, six stepping split roots, the jump helix pour, squibs, floor tar and the two-tone mantle shader in Void's quantized palette. Every body, goo chunk and tar pool is composited into one world-aligned `EditableImage`, because Roblox displays only one `EditableImage` update per frame. Run `luau tests/tools/VoidRender.luau > frames.txt` then `python tests/tools/void_sheet.py frames.txt sheet.png` to render a contact sheet without Studio.

For live editing, start `rojo serve` or `.\.tools\rojo\rojo.exe serve` from the repo root and connect using the Rojo Studio plugin. Install the plugin from the pinned CLI with `rojo plugin install` or `.\.tools\rojo\rojo.exe plugin install`. [Rojo installation](https://rojo.space/docs/v7/getting-started/installation/)

## Simulation contract

- The server advances `ArenaMovement` and `StepPlayer` at 60 Hz. Clients predict with the same code and replay unacknowledged inputs when a new baseline arrives. Snapshots preserve previous buttons, ground contact, ignored ledge ID, and remaining air jumps so replay can restore the whole movement state.
- The client sends binary input batches at 30 Hz with up to eight recent commands. The server buffers a few ticks, skips old commands when the queue falls too far behind, and sends paged binary snapshots at 20 Hz. Input and snapshots use unreliable messages. Core selection and team requests use a reliable message. Each respawn starts a new generation so messages from the previous life can't carry into the next one.
- Clients predict weapon resources and cooldowns. The server owns projectile contacts, damage, afterburn, devolution, goo chunks, and reformation. Snapshots carry actors, projectiles, and recent combat feedback.
- Remote players interpolate against the synchronized server clock, 100 ms behind. A respawn snaps to its new position and remote rendering shares the available `EditableImage` updates among visible players.
- Positions are in logical world pixels, with `+X` right and `+Y` down. Velocities are in pixels per second. Tuning keeps its 30 Hz source units and converts at the simulation boundary. The renderer snaps its own coordinates.
- The shared `Void` modules (field kernel, hitbox, body sim, rasterizer, goo and compositor) are pure Luau so tests and the render harness run them outside Roblox.
- Solid sweeps assume a valid starting pose. Reformation and field switches check clearance before resizing the body.
- The reference checkout uses the half-tick friction divisor `1 + (factor - 1) * 0.5` where the kickoff described an exponential divisor. Airblast uses normal gravity, while Explosion Recovery, Rocket Juggle, and Friendly Juggle use reduced gravity. The reference multiplies gravity by `1.25` on descent. Phase 1 follows these source behaviors.

See the [roadmap](docs/roadmap.md) for current priorities, playtest scenarios and reference paths.
