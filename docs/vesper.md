# Vesper

Vesper reuses the packaged Super Gang Garrison ctf_conflict layout. Amber edge lights follow the walkable hull. The dark panels, tanks and suspended gantries behind the deck are scenery. The starfield, planet, escorts and docks move across seven camera planes.

## Play

- In Roblox Studio, open build/RelicArena.rbxlx, press Play and choose **Practice → Vesper**. The standalone Practice.rbxlx still boots into the flat test room. Vesper stays out of live rotation.
- In SGG, extract build/ctf_vesper.zip into Maps/Super Gang Garrison/ctf so ctf_vesper/ctf_vesper.json sits alongside the existing Conflict package in its own folder. The same folder is available under assets/ctf_vesper in this repo.

The SGG package preserves the original walkmask and all 82 entities, including 36 dynamic lights. It keeps dusk lighting, uses a mint rim and removes falling leaves. Roblox Practice uses baked lamp glow and camera-driven parallax. Two striped one-way grates cover the maintenance shafts below the spawn doors in Practice only. Press Down while centered on a grate to drop through. It uses the local Practice rules and does not implement SGG intel, ziplines or pickups. If EditableImage allocation fails, the client shows collision geometry.

## Rebuild

With Python, Pillow and NumPy installed, run the following from the repository root.

~~~powershell
python -B scripts/vesper/pack.py --preview
./scripts/check.ps1
~~~

The generator reads scripts/vesper/conflict.json and assets/ctf_vesper/walkmask.png. Edit scripts/vesper/ship.py for art changes. Each mask cell spans six world units and three art pixels. The packer checks the source hash and reconstructs every mask cell from the exported collision rectangles. It regenerates the SGG package, Roblox image modules, collision data and previews in build. Omit --preview to skip the animated GIF. Phase19 exercises the Practice map and image decoder.
