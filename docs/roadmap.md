# Sandbox roadmap

## Phase 2 — Render and drive the local sandbox

Render the arena in a client-side `ScreenGui` with a camera transform, integer pixel snapping, and matching screen-to-world aiming. Roblox currently documents native orthographic projection as a Studio beta unavailable to published experiences. A GUI world layer gives the same coordinate convention in Studio and live builds. [Camera guide](https://create.roblox.com/docs/workspace/camera)

Render original Base and Embers silhouettes with 64 × 64 RGBA buffers, pixelated sampling, and a 2× intended display scale. Keep distinct warm red and cool blue team palettes. Use spring-damped globules and a crawl pose for the Base form, with a fire crown, directional lean, and a brighter attack pose for Embers.

Create blank client-side images with `AssetService:CreateEditableImage({ Size = Vector2.new(64, 64) })`, bind with `Content.fromObject(image)` on `ImageLabel.ImageContent`, and upload with `WritePixelsBuffer`. Published places require the Mesh / Image APIs setting, and creation can fail when the client exhausts its memory budget. Roblox displays updates to one `EditableImage` per frame. Test prioritized uploads, offscreen skipping, and a fallback silhouette before committing to the per-entity update cadence. [AssetService API](https://create.roblox.com/docs/reference/engine/classes/AssetService#CreateEditableImage) · [EditableImage API](https://create.roblox.com/docs/reference/engine/classes/EditableImage)

Use A/D to move, W/Space to jump, S to drop or crawl, mouse aim, M1/M2 for attacks or Base poses, Q/1/2 for slots, and R/B for spawn Relic selection.

## Phase 3 — Make the server authoritative

Run the server at 60 Hz. Send sequenced, buffer-packed input over an unreliable remote, and use a reliable remote for discrete actions such as Relic selection. Publish snapshots at a configurable 20–30 Hz. Reconcile from the acknowledged input sequence and replay pending input through the shared step. Interpolate remote players and dummies with roughly 100 ms of snapshot history. Add the F3 diagnostics for tick, ping, FPS, prediction corrections, velocity, and hitboxes.

## Phase 4 — Complete the Relic of Embers sandbox

- Default to Embers and let players select available Relics in their own spawn room. Base Elemental is a temporary form with a defensive split and slower melt/crawl pose.
- A lethal combat hit devolves the player to 1 HP and 0.25× scale, locks crawl, clears harmful statuses, drops objectives, and blocks objective participation and external healing. Regenerate at 8.2 HP/s up to 50 HP, scaling with `0.25 + 0.75 * frac^0.82`, then reform with full Relic HP. A further lethal hit resets regeneration. Three flung, bouncing motes give 3 HP and a short regeneration boost when reclaimed after grounding and a pickup delay. Environmental killboxes trigger a spawn-room respawn.
- Embers primary emits one flame per source tick, spending 2 of 200 energy and recovering 1 per source tick when idle. Start with 5° spread, speed of 5–10 px/source tick, up to 1.5× airborne reach, and stacking afterburn.
- Thermal Burst spends 20 energy with a 22-source-tick cooldown. It applies Airblast knockback, reflects enemy projectiles toward the aim with a small damage boost, and extinguishes allies in the cone.
- Ember Lance has one charge, a 45-source-tick use delay, a 15-source-tick reload, and speed of 15 px/source tick with a slight arc. It deals 20 direct damage and ignites, rising to 45 damage on a burning target.
- Use the three marked dummy spawns for a damage and devolution target, a projectile turret, and a burning ally. Add health, regeneration, Relic, energy, cooldown, and secondary status to the HUD.

## Phase 5 — Tune feel and performance

Tune hit feedback, damage numbers, screen shake, and audio. Verify frame pacing with several visible entities and constrained editable-image memory.

## OpenGarrison references

Use these paths relative to the separate OpenGarrison fork to compare timing and behavior. Relic Arena has an independent Rojo build and uses original characters and arena data.

| Reference | Path in OpenGarrison |
| --- | --- |
| Ground drive, friction, blast states, gravity | `Core/Simulation/Core/LegacyMovementModel.cs` |
| Gravity integration and movement order | `Core/Entities/Players/Movement/PlayerEntity.Movement.Runtime.cs` |
| Embers movement tuning | `Core/Content/Gameplay/stock.gg2/classes/pyro.json` |
| Flame stream and flare tuning | `Core/Content/Gameplay/stock.gg2/items/weapons/weapon.flamethrower.json` and `weapon.pyro-flaregun.json` in the same directory |
| Procedural motion | `Client/Rendering/Players/VoidProceduralPlayerRenderer.cs` |
| Regeneration and form changes | `Plugins/Packaged/Server/Lua.VoidClass/main.lua` |
