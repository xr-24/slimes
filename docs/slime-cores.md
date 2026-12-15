# Slime Arena core notebook

[Game design](game-design.md) | [Priorities and playtest plan](roadmap.md) | [Controls](../README.md#studio-combat-playtest)

This notebook records current mechanics and tuning. For a full round, open `build/RelicArena.rbxlx` and see [King of the Hill](#king-of-the-hill). For repeatable kit comparisons, open `build/Practice.rbxlx`.

## Practice drills

The sandbox is one continuous flat floor with two passive dummies and no floating text. Open the selector with B or R near your starting position. Try hovering a bubble with Gale, then press Space to launch it. In solo play, heal the nearer dummy with Water and damage the farther one. The friendly dummy starts at 40/120 HP and returns to 40 after three seconds at full health once any shield wears off. Switching teams mirrors the pair.

## Magma, Ice and Water

Comparison uses the local `OpenGarrison Active/OpenGarrison-Fork/Core` checkout, stock loadouts and the default 30 Hz source clock. One source tick spans two arena ticks. Speeds below are world pixels per source tick. The shared registry converts speeds to pixels per second and cooldowns to arena ticks.

| Core | HP / run power | Action | Current tuning |
| --- | --- | --- | --- |
| Magma / Pyro | 120 / 1.1 | Flame | 30/s, 3.14 contact damage, 6.5-10 speed before inheritance, 15 ticks airborne. The 200 fuel pool spends 1.8 per flame and restores 1.8 per source tick after a 7-tick delay. |
| | | Wildfire (custom) | Hold Space for up to 1.5 seconds of cursor flight at 330 px/s. Contact deals 30 damage and adds 8 HP/s of afterburn for 2 seconds before resistance and caps. Recharge takes 2.5 seconds even after an early release. |
| Ice / Heavy | 200 / 0.8 | Icicles | 15/s, 8 damage, speed 12-13, spread +/-7 degrees. Spend 4 of 200 per shot, regain 1 per source tick. Firing scales drive to 37.5%. |
| | | Hail | Four volleys of five fragments. Each deals 7, speed 11-15, spread +/-5 degrees. 20-tick delay, then one shell per 15 ticks. |
| | | Ice Block | Up to 200 HP over 124 ticks. Recovery lasts 1,350 ticks after healing, or 2,700 on cancel. Starting at full health consumes no cooldown unless hurt. |
| Water / Medic | 120 / 1.09 | Stream | 300 px range, 8 px aim tolerance, cursor priority inside 150 px. Heal 30 HP/s below half health and 15 HP/s thereafter. Accelerate burn expiry. On enemies, drain 7 HP/s and recover 75% of actual damage. Hold W through landing to keep bouncing in bubble form. |
| | | Surge | Gain 2.5 charge per source tick on wounded allies or 1.75 at full health. At 2,000 charge, grant eight seconds of protection. A broken link leaves three source ticks of grace. |
| | | Drops | 40 per magazine, 10/s, 4 damage, speed 7-10, spread +/-4 degrees. 55-tick full reload after the firing delay. |

Wildfire can fly straight up, pass through one-way ledges and hover at the cursor. Solid terrain and enemy gates block travel. Projectiles pass through Magma and attacks cannot hurt him during flight. Releasing Space, entering spawn, timeout or touching an enemy ends flight. Two opposing Wildfires cancel each other without damage. Try flying through the friendly dummy into the enemy in Practice.

### Where the numbers came from

- `Content/Gameplay/stock.gg2/classes` and `items/weapons` define class stats, stock slots, spread and timing. `items/abilities` supplies the special actions.
- `Entities/Players/Core/PlayerEntity.cs` and `Entities/Players/Combat/PlayerEntity.Combat.Weapons.Pyro.cs` explain why Flame uses 1.8 fuel despite a nominal item cost of 2. `PlayerEntity.Afterburn.cs` caps intensity at 13 HP/s. The usual duration cap is 210 ticks, or 10 for Magma. Decay starts after 90 ticks and runs for another 90.
- `Simulation/Systems/Combat/WeaponFireHandler.FlameWeapons.cs`, `WeaponFireHandler.ProjectileWeapons.cs` and `WeaponFireHandler.StandardWeapons.cs` supply projectile launch behavior. The projectile entities under `Entities/Projectiles` define gravity and lifetime.
- `Simulation/Systems/Support/SupportRulesSystem.Medic.cs`, `Simulation/Systems/Abilities/MedicBeamDefaults.cs` and `Entities/Players/Abilities/PlayerEntity.Abilities.cs` cover the beam, charge, passive regeneration and self-heal.

### Differences worth playtesting

The arena uses slime body centers and swept contacts, including the initial launch offset. SGG uses sprite pivots. Random spread samples, contact order, fractional healing and exact cooldown edges can differ. Burst retains the arena's wall checks, reflection multiplier and movement lock. The support beam excludes turrets and forced crawlers. The goo recovery loop stays intact. Wildfire replaces the stock secondary. Alternate loadouts, separate utility abilities such as Heavy's dash, and mode-specific modifiers remain open.

## Custom elemental kits

The sandbox offers all seven kits plus Base. The table uses the same 30 Hz units as above. Movement and health follow the stock classes. The custom effects and costs below are starting values for playtesting. Tune them in `src/shared/Config/WeaponRegistry.luau`.

| Core / reference | HP / run | Stock timing retained | Slime attack |
| --- | --- | --- | --- |
| Tempest / Scout | 100 / 1.4 | 6 charges, 20 ticks between attacks, 15 ticks per reload | Shock deals all six hits of 8 as a single 48-damage cone. The cone reaches 105 px, spans 64 degrees and stops at cover. |
| Gale / Demoman | 120 / 1.0 | 8 charges, 26 ticks between attacks, 15 ticks per reload | A 30 HP bubble flies to the cursor up to 215 px away, then hangs in place. Up to eight can be active. |
| Geode / Soldier | 160 / 0.9 | 4 charges, 30 ticks between attacks, 22 ticks per reload | A crystal travels 13 px per tick for up to 800 px. It shatters for 25 direct damage plus up to 30 splash in a 65 px radius. |
| Bloom / Engineer | 120 / 1.0 | Custom kit | The 125 px vine winds up for 0.1 seconds and extends over 0.2 seconds before dealing 29 damage. The interval is 24 source ticks (0.8 seconds), extended until a pull finishes. Contact with a solid surface pulls Bloom toward it only if the whip misses all enemy slimes. The pull eases up to 260 px/s before movement friction and slows near the anchor. Bloom settles into a squat on landing. |

### Try these interactions

- **Tempest** jumps again in midair to rise as ball lightning. A/D steers a 0.3-second dodge with a 540 px/s diagonal launch. With neither held, Tempest carries horizontal momentum. Gravity applies throughout. Tempest remains vulnerable. Press Space over a point and immediately move the mouse away. The ring stays at the clicked point. After 1.5 seconds lightning pierces cover for 58 damage within 42 px. That rounds a 20% bonus over Shock. The cooldown is 3 seconds.
- **Gale** can pop all owned bubbles with M2. Enemy contact pops one. A pop deals up to 48 damage in a 56 px radius. Destroying a bubble with enemy attacks safely deflates it. Space fires Burst. It deals 22 damage, pushes enemies, launches owned bubbles at 18 px per tick, extinguishes allies and reflects crystals. Watch for hit sparks.
- **Geode** can plant one spire on ground or a walkable platform within 210 px. An enemy within 64 px and in sight starts the glow and shake. Moving away cannot disarm it. After 1.5 seconds it shatters for up to the same 55 damage as a direct crystal hit, falling off over 65 px. The cooldown is 4 seconds.
- **Bloom** uses Space to mark the closest walkable surface in the cursor column within 190 px of Bloom. Roots emerge after 3 seconds, reduced to 1.5 seconds if an allied Lily is planted within 92 px of the marked ground at cast time. They slow grounded opponents by 20% for as long as they stand in the patch. The patch extends 50 px each way and lasts 5 seconds. The cooldown is 4 seconds.
- **Bloom's garden** starts with six Seeds and grows one every 3 seconds up to six. M2 spends three for Thorn, which aims at the nearest visible, non-devolved enemy within 255 px and fires a 9-damage seed every 12 ticks at 17 px per tick. Seeds pass through devolved slimes. Shift+M2 spends two for Lily, which heals visible evolved allies within 92 px for 12 HP/s. Each plant has 90 HP. Replanting replaces the same species.

Changing kits or devolving clears the owner's field objects. An invalid placement refunds its cost or cooldown. Tests in `tests/Phase7.luau` exercise these kits on the 60 Hz arena clock.

## Draft roles

Offense has Magma, Tempest and Geode. Defense has Ice, Gale and Bloom. Water is the only current Support. The two remaining slots are reserved for original designs. Spy and Sniper are out of the planned roster.

## King of the Hill

The first player starts a 10-second setup. The server deals one core from each role per player. Late joiners receive their own hand. Base starts in crawl. Select a core to leave spawn. Re-entering spawn lets you change among unlocked cores. Devolution suspends capture and pickup eligibility until reform, which restores the equipped form.

Each side gem unlocks one Offense or Defense core for the player who collects it until the next draft. Already-owned gems stay available for other players. A claimed gem returns after 20 seconds as a different core. Primordial first appears above center 15 seconds into play and returns 45 seconds after collection. For 12 seconds its holder can choose any elemental core. While Primordial is active, the holder cannot collect other gems. Field changes preserve health percentage and afterburn, grant no extra air jumps and have a one-second cooldown. The last choice persists after expiry without permanently unlocking it.

Each team has a separate 90-second clock. Three seconds with only your team present claims the point. Extra teammates do not accelerate capture. Both central floors count. Contesting freezes capture progress, while leaving lets it drain at double speed. The owner's clock runs even when the point is empty or contested. At zero, enemy presence or outstanding capture progress forces overtime. A steal resumes play with the new owner's remaining time. Otherwise the leader wins once the challenge clears. After eight seconds the server clears combat objects, balances teams and issues fresh drafts on the same map.

See `src/shared/Sim/HillMatch.luau` for timing, `src/server/AuthoritativeWorld.luau` for inventory enforcement and `tests/Phase8.luau` for round, traversal and packet tests.
