# Slime Arena — Game design

Slime Arena is a side-view team shooter on Roblox. You play one persistent slime. A core changes what your body can do, how it moves and what your team needs from you. Lose a fight and you spill across the floor, scramble after your own goo and grow back into the fight.

The central design question is **when is it worth giving up ground to change what you can do?** You can stay on the hill with the kit you have, leave to collect a promising core, return to spawn to switch, or risk the exposed platform above the fight for a few seconds of unrestricted transformation.

[Current build and priorities](roadmap.md) · [Controls and Studio setup](../README.md) · [Core tuning and round rules](slime-cores.md)

## What a round should feel like

You draw Tempest, Bloom and Water. You open as Tempest, zip over the first fight and spot an Ice gem on the far arch. Taking it gives you a new option, but your teammate is alone on the hill. You get knocked down to a tiny crawler. A piece of your goo has landed behind cover. Another sits right under the opposing Geode.

Those are three decisions in one exchange. Do you leave your teammate? Do you risk the faster recovery? Once you reform, do you keep pressuring as Tempest or make the trip home to bring Ice back to the point? The design succeeds when different answers make sense as the fight changes.

## Principles

### Keep the movement familiar and the bodies strange

Gang Garrison 2 and Brandon's OpenGarrison port (SGG) are the starting point for acceleration, jump arcs, class speed, durability and attack rhythm. Use the source values as a baseline so a change has a measurable effect. Preserve a familiar combat job where it works. Let the element determine how the player performs it.

Tempest keeps the Scout's six-shot rhythm. A close electric cone makes sense for a charged slime, and turning into ball lightning makes the second jump part of the same idea. Gale can hang a bubble in a doorway, then use the same air that formed it to launch it down a lane. That connection between moves is worth looking for in every kit.

### Give the player a reason to adapt

The opening draft gives each player one option in each role. It guarantees access to a role without assigning anyone to play it. A side pickup widens one player's choices for the rest of the round. Primordial briefly removes the trip home. The next round deals a fresh hand.

The test for the draft is whether players can explain why they switched or stayed. If every losing team needs one specific counter, examine what the other kits can do against that threat. If the team holding center always wins Primordial too, examine the routes and timing before increasing its power.

### Make losing a fight playable

Lethal damage costs the team an active fighter and their presence on the objective. The player still steers, looks for cover and chooses which goo to recover. Teammates can protect an escape. Opponents can reset recovery with another lethal hit, but chasing a crawler takes attention away from the hill.

The vulnerable slime should be easy to recognize at a glance. Thorn ignores devolved players, Water cannot heal them, and they cannot claim cores or contest. Watch for players who spend several recoveries trapped in the same fight. Repeated resets are a design risk even when the regeneration math is correct.

### Make the body carry the action

Base and Void are the quality reference. Keep the low-resolution pixel grid, fluid weight transfer and distinct silhouettes. A run, turn, jump, landing and attack should each reveal what the slime is made of. Judge motion at gameplay zoom, from both the owner's and the opponent's view.

Bloom is a useful benchmark. Roots take the weight of a stride, a vine loads and extends, then the result branches. A hit on an enemy ends the attack without pulling Bloom. A terrain catch draws the body toward the anchor and ends in a landing squat. An observer should be able to tell which happened from the motion alone.

Color identifies the element. A core keeps its palette across bodies, pickups, transformations and attacks regardless of team. Base and recovered goo share a violet-black palette. The current hill prototype still uses team colors for objectives, spawn gates and the scoreboard. The Windows playtest opens on Vesper in free-for-all. Every other slime is hostile. Swap among rolled and collected cores anywhere while alive, retaining your health percentage and each kit’s ammo and cooldowns. Give dangerous actions a readable origin, affected area, timing and result. A spire shaking before it shatters earns its pixels. Decorative particles that hide the whip tip do not. Keep names, timers and instructions in the HUD and leave the playfield free of floating text.

| Core | Silhouette and motion | Palette |
| --- | --- | --- |
| Magma | Three flame tongues stretch above a cracked shell and molten drips | Ember orange and gold |
| Ice | A broad, low mantle braces under overlapping frozen shoulder plates | Glacier blue and snow white |
| Water | A wave curls over a pulsing bell with trailing tendrils | Deep blue and turquoise |
| Tempest | A compact body leans into motion as its forked crest streams back | Electric yellow and violet |
| Gale | Wind ribbons sweep around an open vortex and taper into a twisting foot | Mint and dark teal |
| Geode | A suspended split crystal opens on recoil with smaller floating facets | Amethyst and pink quartz |
| Bloom | Planted roots carry a braided mass of vines, folded leaves and a seed | Fern green and amber |

## What each core contributes

These are intended jobs. The [core notebook](slime-cores.md) records the implemented mechanics and numbers.

| Role | Core | Decision it creates |
| --- | --- | --- |
| Offense | Magma | Spend Wildfire to ram and ignite a target or keep it for an escape? |
| Offense | Tempest | Spend the zip to get into Shock range or save it for an escape? |
| Offense | Geode | Aim for a direct shatter or use a spire to make a route dangerous? |
| Defense | Ice | Commit to a firing lane, reposition or risk standing still to recover? |
| Defense | Gale | Leave a bubble guarding the flank, pop it now or launch it into the fight? |
| Defense | Bloom | Use terrain to move or hold a route with roots and a garden? |
| Support | Water | Stay linked to the frontline, change patients or break away to defend yourself? |

Two original Support designs remain open. Water is currently in every hand. Adding another Support changes that guarantee, so test whether a team without Water can still recover and push. Spy and Sniper are outside the planned roster. Start the new designs from problems teammates face during a round.

## One slime, several states

| Term | Meaning in the current build |
| --- | --- |
| Base / Void | The underlying body. In a hill round it begins in spawn as a crawler. Practice exposes the full Void moveset, including Split and Melt. |
| Equipped core | The elemental form you fight in and return to after recovery. |
| Unlocked cores | Your opening choices plus side pickups for this round. Switching among them normally requires your spawn room. |
| Devolved | The vulnerable, regenerating Base body after lethal damage. Your equipped core and unlocks survive. |
| Primordial Core | The temporary pickup above center. It allows any of the seven elemental forms in the field. The final form stays equipped when time runs out, but the borrowed core does not join your hand. |

## How to judge a change

1. What choice does it create for the player, and what can an opponent do in response?
2. Can someone watching a crowded fight recognize the core acting, where the danger is and when it ends?
3. Does it still work when a player devolves, reforms, changes core or starts a new round?
4. Can we reproduce the interaction in Practice or a small hill match and compare it with the previous version?

Use [the roadmap](roadmap.md) to decide which question needs evidence next.
