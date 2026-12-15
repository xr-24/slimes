#!/usr/bin/env python3
"""Compile any SGG Builder map folder (or legacy PNG) into a Relic-Arena Luau map module + PixelSheet art."""

from __future__ import annotations

import argparse
import base64
import json
import math
import re
from pathlib import Path
from typing import Any

import numpy as np
from PIL import Image

B64_CHUNK_LIMIT = 160000
MAX_TILE_DIM = 1024
MAX_PALETTE_COLORS = 4094

SGG_LIGHTING_PRESETS: dict[str, dict[str, Any]] = {
    "none": dict(skyTint=0xFFFFFF, groundTint=0xFFFFFF, brightness=100, glow=0, effectLights=0, playerLight=0, vignette=0, pulse=0, banded=False),
    "dusk": dict(skyTint=0xFFAA96, groundTint=0x968CC8, brightness=78, glow=40, effectLights=70, playerLight=15, vignette=25, pulse=0, banded=False),
    "sunset": dict(skyTint=0xFFBE78, groundTint=0xE69678, brightness=90, glow=35, effectLights=55, playerLight=5, vignette=20, pulse=0, banded=False),
    "night": dict(skyTint=0x6E82C8, groundTint=0x465596, brightness=48, glow=55, effectLights=100, playerLight=30, vignette=40, pulse=0, banded=False),
    "moonlit": dict(skyTint=0xAABEFF, groundTint=0x6E82BE, brightness=62, glow=45, effectLights=85, playerLight=20, vignette=30, pulse=0, banded=False),
    "overcast": dict(skyTint=0xC8CDD7, groundTint=0xA5AAB4, brightness=82, glow=20, effectLights=45, playerLight=0, vignette=15, pulse=0, banded=False),
    "underground": dict(skyTint=0x5A5046, groundTint=0x463C37, brightness=32, glow=65, effectLights=100, playerLight=40, vignette=50, pulse=10, banded=True),
    "toxic": dict(skyTint=0x96E678, groundTint=0x5AAA5A, brightness=62, glow=60, effectLights=80, playerLight=20, vignette=35, pulse=35, banded=False),
    "bloodmoon": dict(skyTint=0xF05A50, groundTint=0x8C323C, brightness=55, glow=55, effectLights=90, playerLight=25, vignette=40, pulse=15, banded=False),
    "custom": dict(skyTint=0xFFFFFF, groundTint=0xFFFFFF, brightness=100, glow=40, effectLights=70, playerLight=15, vignette=20, pulse=0, banded=False),
}

ENTITY_BASE_DIMS: dict[str, tuple[float, float]] = {
    "spawnroom": (42.0, 42.0),
    "medcabinet": (32.0, 48.0),
    "cabinets": (32.0, 48.0),
    "healingcabinet": (32.0, 48.0),
    "killbox": (42.0, 42.0),
    "pitfall": (42.0, 42.0),
    "fragbox": (42.0, 42.0),
    "firebox": (42.0, 42.0),
    "burnbox": (42.0, 42.0),
    "redteamgate": (6.0, 60.0),
    "blueteamgate": (6.0, 60.0),
    "redteamgate2": (60.0, 6.0),
    "blueteamgate2": (60.0, 6.0),
    "barrier": (42.0, 42.0),
    "directionalwall": (42.0, 42.0),
    "playerwall": (6.0, 60.0),
    "playerwallhorizontal": (60.0, 6.0),
    "playerwall_horizontal": (60.0, 6.0),
    "leftdoor": (6.0, 60.0),
    "rightdoor": (6.0, 60.0),
    "dropdownplatform": (60.0, 6.0),
    "bulletwall": (6.0, 60.0),
    "bulletwallhorizontal": (60.0, 6.0),
    "bulletwall_horizontal": (60.0, 6.0),
    "capturepoint": (42.0, 42.0),
    "setupgate": (60.0, 6.0),
    "indoorregion": (42.0, 42.0),
    "healthpack": (24.0, 24.0),
    "medkit": (24.0, 24.0),
    "jumppad": (28.0, 12.0),
    "teleport": (42.0, 42.0),
    "teleportexit": (24.0, 40.0),
    "moving_platform": (60.0, 12.0),
    "damageable": (42.0, 42.0),
    "playertrigger": (42.0, 42.0),
    "area": (42.0, 42.0),
}


def lua_str(s: str) -> str:
    escaped = s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\r", "")
    return f'"{escaped}"'


def parse_hex_color(raw: Any, default: int) -> int:
    if not isinstance(raw, str):
        return default
    text = raw.strip().lstrip("#")
    if len(text) == 6:
        try:
            return int(text, 16)
        except ValueError:
            return default
    return default


def parse_float(val: Any, default: float) -> float:
    if val is None or val == "":
        return default
    try:
        return float(val)
    except (TypeError, ValueError):
        return default


def parse_int(val: Any, default: int) -> int:
    if val is None or val == "":
        return default
    try:
        return int(round(float(val)))
    except (TypeError, ValueError):
        return default


def parse_bool(val: Any, default: bool) -> bool:
    if isinstance(val, bool):
        return val
    if val is None or val == "":
        return default
    t = str(val).strip().lower()
    if t in ("true", "1", "on", "yes"):
        return True
    if t in ("false", "0", "off", "no"):
        return False
    return default


def greedy_mesh_walkmask(mask: np.ndarray, cell_w: float, cell_h: float) -> list[tuple[float, float, float, float]]:
    unused = mask.copy()
    check = np.zeros(mask.shape, dtype=np.uint8)
    rects: list[tuple[float, float, float, float]] = []
    h, w = unused.shape
    for y in range(h):
        row = unused[y]
        while row.any():
            x = int(row.argmax())
            r = x
            while r < w and row[r]:
                r += 1
            b = y + 1
            while b < h and unused[b, x:r].all():
                b += 1
            unused[y:b, x:r] = False
            check[y:b, x:r] += 1
            rects.append((
                round(x * cell_w, 3),
                round(y * cell_h, 3),
                round(r * cell_w, 3),
                round(b * cell_h, 3),
            ))
    assert np.array_equal(check, mask.astype(np.uint8)), "Walkmask greedy mesh mismatch"
    return rects


def snap_spawn_to_floor(
    mask: np.ndarray, scale: float, x_w: float, y_w: float, world_scale: float
) -> tuple[float, float]:
    h, w = mask.shape
    step = scale * world_scale
    base_col = max(0, min(w - 1, int(round(x_w / step))))
    foot_row = max(1, min(h - 1, int(round((y_w + 24.0 * world_scale) / step))))
    headroom_cells = max(7, int(math.ceil(46.0 / step)))
    half_w_cells = max(1, int(math.ceil(14.0 / step)))
    max_delta = max(24, int(math.ceil(180.0 / step)))
    max_dx = max(0, int(math.ceil(36.0 / step)))

    dx_offsets = [0]
    for d in range(1, max_dx + 1):
        dx_offsets.append(d)
        dx_offsets.append(-d)

    for dx in dx_offsets:
        col = base_col + dx
        if col < half_w_cells or col >= w - half_w_cells:
            continue
        for delta in range(0, max_delta):
            for sign in (1, -1):
                if delta == 0 and sign == -1:
                    continue
                r = foot_row + delta * sign
                if 2 <= r < h and mask[r, col] and not mask[r - 1, col]:
                    clear_top = max(0, r - headroom_cells)
                    left_c = max(0, col - half_w_cells)
                    right_c = min(w, col + half_w_cells + 1)
                    if not mask[clear_top:r, left_c:right_c].any():
                        floor_y = r * step
                        snap_x = x_w if dx == 0 else col * step
                        return round(snap_x, 2), round(floor_y - 24.0, 2)
    return round(x_w, 2), round(y_w, 2)


def find_free_air_point(
    mask: np.ndarray, step: float, target_x: float, pref_y: float, map_h: float
) -> tuple[float, float]:
    h, w = mask.shape
    col = max(2, min(w - 3, int(round(target_x / step))))
    start_row = max(2, min(h - 3, int(round(pref_y / step))))
    if not mask[start_row, col]:
        return round(target_x, 1), round(pref_y, 1)
    for dy in range(1, h):
        for r in (start_row - dy, start_row + dy):
            if 2 <= r < h - 2 and not mask[r, col]:
                return round(target_x, 1), round(r * step, 1)
    return round(target_x, 1), round(min(map_h - 48.0, max(48.0, pref_y)), 1)


def quantize_tile_rgba(img: Image.Image) -> Image.Image:
    rgba = img.convert("RGBA")
    arr = np.array(rgba)
    u32 = arr.copy().view("<u4")[:, :, 0]
    uniq = np.unique(u32)
    if len(uniq) <= MAX_PALETTE_COLORS:
        return rgba
    alpha = arr[:, :, 3]
    rgb_img = rgba.convert("RGB")
    q_rgb = rgb_img.quantize(colors=MAX_PALETTE_COLORS - 2, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.NONE).convert("RGB")
    q_arr = np.array(q_rgb)
    out = np.zeros_like(arr)
    out[:, :, :3] = q_arr
    # Preserve binary-clean alpha from original image (treat alpha < 16 as fully transparent 0)
    out[:, :, 3] = np.where(alpha < 16, 0, np.where(alpha > 240, 255, alpha))
    # Ensure exact transparent black matches 0x00000000
    trans = out[:, :, 3] == 0
    out[trans] = [0, 0, 0, 0]
    # Re-check unique count; if translucent alpha inflated count, snap alpha to 0/255
    u32_q = out.copy().view("<u4")[:, :, 0]
    if len(np.unique(u32_q)) > MAX_PALETTE_COLORS:
        out[:, :, 3] = np.where(alpha < 128, 0, 255)
        out[out[:, :, 3] == 0] = [0, 0, 0, 0]
    return Image.fromarray(out, "RGBA")


def encode_pixelsheet(img: Image.Image) -> tuple[str, str]:
    q = quantize_tile_rgba(img)
    a = np.array(q).copy().view("<u4")[:, :, 0]
    palette, idx = np.unique(a, return_inverse=True)
    assert len(palette) <= MAX_PALETTE_COLORS, f"Palette overflow: {len(palette)}"
    idx = idx.reshape(a.shape) + 1
    idx[1:][a[1:] == a[:-1]] = 0
    chunks = []
    for row in idx:
        at = np.flatnonzero(np.diff(np.r_[-1, row, -1]))
        chunk = (np.diff(at) << 12) | row[at[:-1]]
        chunks.append(chunk)
    tokens = np.concatenate(chunks).astype(">u4").view("u1").reshape(-1, 4)[:, 1:].tobytes()
    return palette.tobytes().hex(), base64.b64encode(tokens).decode()


def merge_same_team_strips(
    rects: list[tuple[float, float, float, float, str | None]]
) -> list[tuple[float, float, float, float, str | None]]:
    """Merge vertically or horizontally contiguous unreferenced strips cleanly."""
    if not rects:
        return rects
    by_team: dict[str | None, list[tuple[float, float, float, float]]] = {}
    for l, t, r, b, team in rects:
        by_team.setdefault(team, []).append((l, t, r, b))
    out: list[tuple[float, float, float, float, str | None]] = []
    for team, group in by_team.items():
        group.sort(key=lambda g: (round(g[0], 2), round(g[1], 2)))
        merged_v: list[list[float]] = []
        for l, t, r, b in group:
            if merged_v and abs(merged_v[-1][0] - l) < 0.1 and abs(merged_v[-1][2] - r) < 0.1 and t <= merged_v[-1][3] + 0.5:
                merged_v[-1][3] = max(merged_v[-1][3], b)
            else:
                merged_v.append([l, t, r, b])
        merged_v.sort(key=lambda g: (round(g[1], 2), round(g[0], 2)))
        merged_h: list[list[float]] = []
        for l, t, r, b in merged_v:
            if merged_h and abs(merged_h[-1][1] - t) < 0.1 and abs(merged_h[-1][3] - b) < 0.1 and l <= merged_h[-1][2] + 0.5:
                merged_h[-1][2] = max(merged_h[-1][2], r)
            else:
                merged_h.append([l, t, r, b])
        for l, t, r, b in merged_h:
            out.append((l, t, r, b, team))
    return out


def load_sgg_document(source: Path) -> tuple[Path, dict[str, Any], Image.Image, Image.Image | None]:
    if source.is_dir():
        jsons = sorted(source.glob("*.json"))
        if not jsons:
            raise FileNotFoundError(f"No .json map manifest found in {source}")
        doc_path = jsons[0]
        base_dir = source
    elif source.suffix.lower() == ".json":
        doc_path = source
        base_dir = source.parent
    else:
        raise ValueError(f"Expected SGG map directory or .json file, got: {source}")

    data = json.loads(doc_path.read_text(encoding="utf-8-sig"))
    wm_path = base_dir / data.get("walkmaskImage", "walkmask.png")
    bg_name = data.get("backgroundImage", "background.png")
    bg_path = base_dir / bg_name
    wm_img = Image.open(wm_path).convert("RGBA")
    bg_img = Image.open(bg_path).convert("RGBA") if bg_path.exists() else None
    return base_dir, data, wm_img, bg_img


def entity_bounds(etype: str, x: float, y: float, x_scale: float, y_scale: float, ws: float) -> tuple[float, float, float, float]:
    bw, bh = ENTITY_BASE_DIMS.get(etype.lower(), (42.0, 42.0))
    xs = abs(x_scale) if abs(x_scale) > 0 else 1.0
    ys = abs(y_scale) if abs(y_scale) > 0 else 1.0
    left = x * ws
    top = y * ws
    w = bw * xs * ws
    h = bh * ys * ws
    return (round(left, 2), round(top, 2), round(left + w, 2), round(top + h, 2))


def import_map(args: argparse.Namespace) -> None:
    src = Path(args.source).resolve()
    out_root = Path(args.out_root).resolve()
    base_dir, data, wm_img, bg_img = load_sgg_document(src)

    raw_name = data.get("name") or src.stem
    map_id = args.id or re.sub(r"[^a-zA-Z0-9_]", "_", raw_name).lower()
    display_name = args.name or re.sub(r"^(?:koth|ctf|cp|ad|dkoth|arena)_", "", raw_name, flags=re.IGNORECASE).replace("_", " ").title()

    scale = float(data.get("scale", 6))
    ws = float(args.world_scale)
    cell_size = scale * ws
    wm_arr = np.array(wm_img)[:, :, 3] != 0
    hm, wm = wm_arr.shape
    width = round(wm * cell_size, 2)
    height = round(hm * cell_size, 2)

    rects = greedy_mesh_walkmask(wm_arr, cell_size, cell_size)
    metadata: dict[str, Any] = data.get("metadata") or {}
    entities: list[dict[str, Any]] = data.get("entities") or []

    # Collect activator targets so targeted colliders keep their exact entityId
    activator_targets: set[str] = set()
    for e in entities:
        if e.get("type", "").lower() == "activator":
            props = e.get("properties") or {}
            tgt = str(props.get("activatorEntity", "")).strip()
            if tgt:
                activator_targets.add(tgt.lower())

    inferred_mode = str(metadata.get("gameMode", "")).strip().lower()
    default_mode = args.mode
    if not default_mode:
        if inferred_mode in ("koth", "kingofthehill"):
            default_mode = "KOTH"
        elif inferred_mode in ("tdm",):
            default_mode = "TDM"
        elif inferred_mode in ("ffa", "free"):
            default_mode = "FFA"
        else:
            default_mode = "KOTH"

    colliders: list[dict[str, Any]] = [
        dict(id="west-wall", kind="Solid", bounds=(-24, -24, 0, height)),
        dict(id="east-wall", kind="Solid", bounds=(width, -24, width + 24, height)),
        dict(id="ceiling", kind="Solid", bounds=(0, -24, width, 0)),
    ]
    for i, (l, t, r, b) in enumerate(rects):
        colliders.append(dict(id=f"hull-{i + 1}", kind="Solid", bounds=(l, t, r, b)))

    platforms: list[dict[str, Any]] = []
    red_spawns: list[tuple[float, float]] = []
    blue_spawns: list[tuple[float, float]] = []
    free_spawns: list[tuple[float, float]] = []
    spawn_tiles_red: list[tuple[float, float, float, float]] = []
    spawn_tiles_blue: list[tuple[float, float, float, float]] = []
    spawn_tiles_unassigned: list[tuple[float, float, float, float]] = []
    cap_tiles: list[tuple[float, float, float, float]] = []
    koth_cp_pos: tuple[float, float] | None = None
    untargeted_gates: list[tuple[float, float, float, float, str | None]] = []
    mode_pickups: list[dict[str, Any]] = []
    medkit_spots: list[tuple[float, float]] = []

    sgg_entities: list[dict[str, Any]] = []
    sgg_lights: list[dict[str, Any]] = []
    indoor_regions: list[tuple[float, float, float, float]] = []
    logic_nodes: list[dict[str, Any]] = []
    logic_activators: list[dict[str, Any]] = []
    area_extensions: list[tuple[str, tuple[float, float, float, float]]] = []

    for idx, e in enumerate(entities):
        etype = str(e.get("type", ""))
        elower = etype.lower()
        ex = float(e.get("x", 0.0))
        ey = float(e.get("y", 0.0))
        xs = float(e.get("xScale", 1.0) or 1.0)
        ys = float(e.get("yScale", 1.0) or 1.0)
        props: dict[str, Any] = e.get("properties") or {}
        eid = str(props.get("mapEntityId") or f"ent_{idx}")
        b = entity_bounds(etype, ex, ey, xs, ys, ws)
        is_targeted = eid.lower() in activator_targets

        if elower.startswith("redspawn"):
            red_spawns.append(snap_spawn_to_floor(wm_arr, scale, ex * ws, ey * ws, ws))
        elif elower.startswith("bluespawn"):
            blue_spawns.append(snap_spawn_to_floor(wm_arr, scale, ex * ws, ey * ws, ws))
        elif elower == "spawn":
            st = str(props.get("team", "neutral")).strip().lower()
            pt = snap_spawn_to_floor(wm_arr, scale, ex * ws, ey * ws, ws)
            if st == "red":
                red_spawns.append(pt)
            elif st == "blue":
                blue_spawns.append(pt)
            else:
                free_spawns.append(pt)
        elif elower == "spawnroom":
            if not is_targeted:
                spawn_tiles_unassigned.append(b)
        elif elower in ("kothcontrolpoint", "arenacontrolpoint", "controlpoint", "controlpoint1", "controlpoint2", "controlpoint3"):
            if koth_cp_pos is None or elower in ("kothcontrolpoint", "arenacontrolpoint", "controlpoint2"):
                koth_cp_pos = (round(ex * ws, 2), round(ey * ws, 2))
        elif elower == "capturepoint":
            cap_tiles.append(b)
        elif elower in ("redteamgate", "redteamgate2", "blueteamgate", "blueteamgate2"):
            team = "Red" if elower.startswith("red") else "Blue"
            if is_targeted:
                colliders.append(dict(id=f"gate-{eid}", kind="TeamGate", bounds=b, passTeam=team, entityId=eid))
            else:
                untargeted_gates.append((b[0], b[1], b[2], b[3], team))
        elif elower == "dropdownplatform":
            c = dict(id=f"ledge-{eid}", kind="OneWay", bounds=b, entityId=eid if is_targeted else None)
            colliders.append(c)
            platforms.append(c)
        elif elower == "barrier":
            rp = str(props.get("redPlayers", "block")).lower() == "block"
            bp = str(props.get("bluePlayers", "block")).lower() == "block"
            rs = str(props.get("redShots", "allow")).lower() == "block"
            bs = str(props.get("blueShots", "allow")).lower() == "block"
            pass_team = "Red" if (not rp and bp) else ("Blue" if (not bp and rp) else None)
            colliders.append(dict(
                id=f"barrier-{eid}",
                kind="Barrier",
                bounds=b,
                passTeam=pass_team,
                blocksPlayers=(rp or bp),
                blocksShots=(rs or bs),
                entityId=eid if is_targeted else None,
            ))
        elif elower == "directionalwall":
            pd_raw = str(props.get("passDirection", "right")).strip().lower()
            pd_map = {"up": "Up", "down": "Down", "left": "Left", "right": "Right"}
            pd = pd_map.get(pd_raw, "Right")
            pl_mode = str(props.get("players", "block")).strip().lower()
            pr_mode = str(props.get("projectiles", "ignore")).strip().lower()
            colliders.append(dict(
                id=f"dirwall-{eid}",
                kind="DirectionalWall",
                bounds=b,
                passDir=pd,
                blocksPlayers=(pl_mode != "ignore"),
                blocksShots=(pr_mode != "ignore"),
                entityId=eid if is_targeted else None,
            ))
        elif elower in ("playerwall", "playerwallhorizontal", "playerwall_horizontal"):
            colliders.append(dict(id=f"pwall-{eid}", kind="Barrier", bounds=b, blocksPlayers=True, blocksShots=False, entityId=eid if is_targeted else None))
        elif elower in ("bulletwall", "bulletwallhorizontal", "bulletwall_horizontal"):
            colliders.append(dict(id=f"bwall-{eid}", kind="Barrier", bounds=b, blocksPlayers=False, blocksShots=True, entityId=eid if is_targeted else None))
        elif elower == "leftdoor":
            colliders.append(dict(id=f"ldoor-{eid}", kind="DirectionalWall", bounds=b, passDir="Right", blocksPlayers=True, blocksShots=False, entityId=eid if is_targeted else None))
        elif elower == "rightdoor":
            colliders.append(dict(id=f"rdoor-{eid}", kind="DirectionalWall", bounds=b, passDir="Left", blocksPlayers=True, blocksShots=False, entityId=eid if is_targeted else None))
        elif elower == "modepickupspawn":
            tag = str(props.get("tag", "core")).strip().lower()
            kind_prop = str(props.get("kind", "")).strip()
            site_kind = "Prime" if tag in ("primordial", "prime", "core_prime") else "Side"
            mode_pickups.append(dict(x=round(ex * ws, 2), y=round(ey * ws, 2), kind=site_kind, form=kind_prop or None))
        elif elower in ("killbox", "pitfall", "fragbox"):
            sgg_entities.append(dict(id=eid, kind="Killbox", bounds=b))
        elif elower in ("firebox", "burnbox"):
            sgg_entities.append(dict(id=eid, kind="Firebox", bounds=b))
        elif elower in ("medcabinet", "cabinets", "healingcabinet"):
            t = "Red" if (ex * ws < width * 0.5) else "Blue"
            sgg_entities.append(dict(id=eid, kind="MedCabinet", bounds=b, team=t))
        elif elower in ("healthpack", "medkit"):
            size_p = str(props.get("size", "medium")).lower()
            val = 0.2 if size_p == "small" else (1.0 if size_p == "large" else 0.4)
            respawn = parse_float(props.get("respawnSeconds"), 10.0)
            sgg_entities.append(dict(id=eid, kind="HealthPack", bounds=b, value=val, speed=respawn))
            medkit_spots.append((round(ex * ws, 2), round(ey * ws, 2)))
        elif elower == "jumppad":
            vx = parse_float(props.get("vx"), 0.0) * ws
            vy = parse_float(props.get("vy"), -460.0) * ws
            sgg_entities.append(dict(id=eid, kind="JumpPad", bounds=b, vx=vx, vy=vy))
        elif elower == "teleport":
            sgg_entities.append(dict(id=eid, kind="Teleport", bounds=b, team=str(props.get("team", "all")), targetTag=str(props.get("teleportExit", ""))))
        elif elower == "teleportexit":
            sgg_entities.append(dict(id=eid, kind="TeleportExit", bounds=b, tag=str(props.get("mapEntityName") or props.get("name") or eid)))
        elif elower == "zipline":
            end_x = parse_float(props.get("endX"), ex) * ws
            end_y = parse_float(props.get("endY"), ey) * ws
            sgg_entities.append(dict(id=eid, kind="Zipline", bounds=(round(ex * ws, 2), round(ey * ws, 2), round(ex * ws + 4, 2), round(ey * ws + 4, 2)), endX=round(end_x, 2), endY=round(end_y, 2), speed=240.0))
        elif elower == "moving_platform":
            sgg_entities.append(dict(
                id=eid,
                kind="MovingPlatform",
                bounds=b,
                topOffset=parse_float(props.get("top"), 60.0) * ws,
                leftOffset=parse_float(props.get("left"), 0.0) * ws,
                upspeed=parse_float(props.get("upspeed"), 3.0) * ws,
                downspeed=parse_float(props.get("downspeed"), 3.0) * ws,
            ))
        elif elower == "damageable":
            sgg_entities.append(dict(
                id=eid,
                kind="Damageable",
                bounds=b,
                health=parse_float(props.get("health"), 100.0),
                blockPlayers=parse_bool(props.get("blockPlayers"), False),
            ))
        elif elower in ("message", "gameplaymessage"):
            sgg_entities.append(dict(id=eid, kind="GameplayMessage", bounds=b, logicInput=str(props.get("logicInput", "")), message=str(props.get("message") or props.get("text") or "")))
        elif elower == "score":
            sgg_entities.append(dict(id=eid, kind="ScoreTrigger", bounds=b, logicInput=str(props.get("logicInput", "")), team=str(props.get("scoreTeam", "red")), scoreChange=str(props.get("change", "add")), value=parse_int(props.get("value"), 1)))
        elif elower == "indoorregion":
            indoor_regions.append(b)
        elif elower == "light":
            kind_l = str(props.get("kind", "lamp")).strip().lower()
            if kind_l not in ("lamp", "searchlight", "laser"):
                kind_l = "lamp"
            flick_l = str(props.get("flicker", "steady")).strip().lower()
            if flick_l not in ("steady", "flicker", "pulse", "siren"):
                flick_l = "steady"
            fall_l = str(props.get("falloff", "map")).strip().lower()
            if fall_l not in ("map", "smooth", "retro"):
                fall_l = "map"
            mot_l = str(props.get("motion", "none")).strip().lower()
            if mot_l not in ("none", "sweep", "spin"):
                mot_l = "none"
            main_col = parse_hex_color(props.get("color"), 0xFFCF80)
            sgg_lights.append(dict(
                id=eid,
                x=round(ex * ws, 2),
                y=round(ey * ws, 2),
                color=main_col,
                altColor=parse_hex_color(props.get("altColor"), main_col),
                altColor2=parse_hex_color(props.get("altColor2"), main_col),
                radius=round(parse_float(props.get("radius"), 160.0) * ws, 2),
                intensity=parse_int(props.get("intensity"), 100),
                kind=kind_l,
                flicker=flick_l,
                falloff=fall_l,
                direction=parse_float(props.get("direction"), 0.0),
                spread=parse_float(props.get("spread"), 360.0),
                width=parse_float(props.get("width"), 4.0) * ws,
                haze=parse_int(props.get("haze"), 100),
                motion=mot_l,
                arc=parse_float(props.get("arc"), 90.0),
                speed=parse_float(props.get("speed"), 10.0),
                phase=parse_float(props.get("phase"), 0.0),
                beams=parse_int(props.get("beams"), 1),
                fanSpread=parse_float(props.get("fanSpread"), 30.0),
                startOn=parse_bool(props.get("startOn"), True),
                onInput=str(props.get("onInput", "")),
                offInput=str(props.get("offInput", "")),
                toggleInput=str(props.get("toggleInput", "")),
                followInput=str(props.get("followInput", "")),
                colorInput=str(props.get("colorInput", "")),
                fadeTime=parse_float(props.get("fadeTime"), 0.0),
                damage=parse_bool(props.get("damage"), False),
                damagePerSecond=parse_float(props.get("damagePerSecond"), 60.0),
                burn=parse_bool(props.get("burn"), False),
                damageTeam=str(props.get("damageTeam", "all")),
                stopsAtPlayers=parse_bool(props.get("stopsAtPlayers"), False),
            ))
        elif elower == "area":
            target_id = str(props.get("extends", "")).strip()
            if target_id:
                area_extensions.append((target_id, b))
        elif elower == "activator":
            beh = str(props.get("activatorBehavior", "disable")).strip().lower()
            if beh not in ("enable", "disable", "toggle"):
                beh = "disable"
            logic_activators.append(dict(
                id=eid,
                behavior=beh,
                targetId=str(props.get("activatorEntity", "")).strip(),
                inputKey=str(props.get("logicInput", "")).strip(),
                activateOnStart=parse_bool(props.get("activateOnStart"), False),
            ))
        elif elower == "playertrigger":
            logic_nodes.append(dict(
                id=eid, logicKey=str(props.get("logicKey", "")), kind="PlayerTrigger", bounds=b,
                team=str(props.get("team", "any")), signalMode=str(props.get("signal", "latch")),
                maxFires=parse_int(props.get("maxFires"), 0), nodePriority=parse_int(props.get("nodePriority"), 0),
            ))
        elif elower in ("cptrigger", "logiccptrigger"):
            logic_nodes.append(dict(
                id=eid, logicKey=str(props.get("logicKey", "")), kind="CpTrigger",
                requiredOwner=str(props.get("requiredOwner", "red")), nodePriority=parse_int(props.get("nodePriority"), 0),
            ))
        elif elower == "damagetrigger":
            raw_pct = str(props.get("triggerBelowPercent", "50")).rstrip("%")
            logic_nodes.append(dict(
                id=eid, logicKey=str(props.get("logicKey", "")), kind="DamageTrigger",
                damageableEntity=str(props.get("damageableEntity", "")),
                triggerBelowThreshold=parse_bool(props.get("triggerBelowThreshold"), False),
                triggerBelowPercent=parse_int(raw_pct, 50),
                triggerOnAnyDamage=parse_bool(props.get("triggerOnAnyDamage"), False),
                anyDamageCooldown=parse_float(props.get("anyDamageCooldown"), 0.25),
                triggerOnHeal=parse_bool(props.get("triggerOnHeal"), False),
                triggerWhenDestroyed=parse_bool(props.get("triggerWhenDestroyed"), False),
                nodePriority=parse_int(props.get("nodePriority"), 0),
            ))
        elif elower in ("gate", "logicgate"):
            gt = str(props.get("gateType", "and")).lower()
            if gt not in ("and", "or", "xor"):
                gt = "and"
            logic_nodes.append(dict(
                id=eid, logicKey=str(props.get("logicKey", "")), kind="Gate", gateType=gt,
                inputKey1=str(props.get("logicInput1", "")), inputKey2=str(props.get("logicInput2", "")), inputKey3=str(props.get("logicInput3", "")),
                nodePriority=parse_int(props.get("nodePriority"), 0),
            ))
        elif elower == "not":
            logic_nodes.append(dict(id=eid, logicKey=str(props.get("logicKey", "")), kind="Not", inputKey=str(props.get("logicInput", "")), nodePriority=parse_int(props.get("nodePriority"), 0)))
        elif elower == "risingedge":
            logic_nodes.append(dict(id=eid, logicKey=str(props.get("logicKey", "")), kind="RisingEdge", inputKey=str(props.get("logicInput", "")), nodePriority=parse_int(props.get("nodePriority"), 0)))
        elif elower == "latch":
            logic_nodes.append(dict(id=eid, logicKey=str(props.get("logicKey", "")), kind="Latch", inputKey=str(props.get("logicInput", "")), resetKey=str(props.get("logicReset", "")), nodePriority=parse_int(props.get("nodePriority"), 0)))
        elif elower == "timer":
            logic_nodes.append(dict(
                id=eid, logicKey=str(props.get("logicKey", "")), kind="Timer",
                inputKey=str(props.get("logicInput", "")),
                countdownSeconds=parse_float(props.get("countdownSeconds"), 1.0),
                triggerOnStart=parse_bool(props.get("triggerOnStart"), False),
                delayedTrue=parse_bool(props.get("delayedTrue"), True),
                delayedFalse=parse_bool(props.get("delayedFalse"), True),
                nodePriority=parse_int(props.get("nodePriority"), 0),
            ))
        elif elower == "oscillator":
            logic_nodes.append(dict(
                id=eid, logicKey=str(props.get("logicKey", "")), kind="Oscillator",
                trueTime=parse_float(props.get("trueTime"), 1.0), falseTime=parse_float(props.get("falseTime"), 1.0),
                initialValue=parse_bool(props.get("initialValue"), True), autostart=parse_bool(props.get("autostart"), False),
                startWhen=str(props.get("startWhen", "")), endWhen=str(props.get("endWhen", "")),
                nodePriority=parse_int(props.get("nodePriority"), 0),
            ))
        elif elower == "roundend":
            logic_nodes.append(dict(
                id=eid, logicKey=str(props.get("logicKey", "")), kind="RoundEnd",
                inputKey=str(props.get("logicInput", "")),
                countdownSeconds=parse_float(props.get("countdownSeconds"), 0.0),
                winner=str(props.get("winner", "red")), nodePriority=parse_int(props.get("nodePriority"), 0),
            ))

    # Merge untargeted team gates
    for g_idx, (l, t, r, bot, team) in enumerate(merge_same_team_strips(untargeted_gates)):
        colliders.append(dict(id=f"teamgate-{g_idx + 1}", kind="TeamGate", bounds=(l, t, r, bot), passTeam=team))

    # Attach Area extensions to PlayerTrigger nodes
    for ext_target, eb in area_extensions:
        for node in logic_nodes:
            if node["id"] == ext_target or node.get("logicKey") == ext_target:
                node.setdefault("extraBounds", []).append(eb)

    # Resolve primary Red & Blue spawn points
    if not red_spawns:
        red_spawns.append(snap_spawn_to_floor(wm_arr, scale, width * 0.12, height * 0.65, ws))
    if not blue_spawns:
        blue_spawns.append(snap_spawn_to_floor(wm_arr, scale, width * 0.88, height * 0.65, ws))

    red_center = (sum(p[0] for p in red_spawns) / len(red_spawns), sum(p[1] for p in red_spawns) / len(red_spawns))
    blue_center = (sum(p[0] for p in blue_spawns) / len(blue_spawns), sum(p[1] for p in blue_spawns) / len(blue_spawns))

    def has_clean_headroom(pt: tuple[float, float]) -> bool:
        col = int(round(pt[0] / cell_size))
        foot_row = int(round((pt[1] + 24.0) / cell_size))
        head_cells = max(7, int(math.ceil(46.0 / cell_size)))
        half_w = max(1, int(math.ceil(14.0 / cell_size)))
        if col < half_w or col >= wm - half_w or foot_row < head_cells or foot_row >= hm:
            return False
        if not wm_arr[foot_row, col] or wm_arr[foot_row - 1, col]:
            return False
        return not wm_arr[max(0, foot_row - head_cells):foot_row, max(0, col - half_w):min(wm, col + half_w + 1)].any()

    if not free_spawns:
        candidates_free: list[tuple[float, float]] = []
        for hx, hy in medkit_spots:
            candidates_free.append((hx, hy))
        if koth_cp_pos:
            candidates_free.append(koth_cp_pos)
        for frac in (0.35, 0.50, 0.65):
            candidates_free.append((width * frac, height * 0.45))
            candidates_free.append((width * frac, height * 0.65))
        min_x_free, max_x_free = width * 0.18, width * 0.82
        existing_pts = list(red_spawns) + list(blue_spawns)
        for cx_f, cy_f in candidates_free:
            if len(free_spawns) >= 4:
                break
            snapped = snap_spawn_to_floor(wm_arr, scale, cx_f, cy_f, ws)
            if snapped[0] < min_x_free or snapped[0] > max_x_free:
                continue
            if not has_clean_headroom(snapped):
                continue
            too_close = any((snapped[0] - px) ** 2 + (snapped[1] - py) ** 2 < 180.0 ** 2 for px, py in existing_pts + free_spawns)
            if not too_close:
                free_spawns.append(snapped)

    for sb in spawn_tiles_unassigned:
        cx = (sb[0] + sb[2]) * 0.5
        cy = (sb[1] + sb[3]) * 0.5
        dr = (cx - red_center[0]) ** 2 + (cy - red_center[1]) ** 2
        db = (cx - blue_center[0]) ** 2 + (cy - blue_center[1]) ** 2
        if dr <= db:
            spawn_tiles_red.append(sb)
        else:
            spawn_tiles_blue.append(sb)

    def union_boxes(boxes: list[tuple[float, float, float, float]], fallback_pt: tuple[float, float]) -> tuple[float, float, float, float]:
        if not boxes:
            return (round(fallback_pt[0] - 90, 2), round(fallback_pt[1] - 90, 2), round(fallback_pt[0] + 90, 2), round(fallback_pt[1] + 30, 2))
        return (
            round(min(x[0] for x in boxes), 2),
            round(min(x[1] for x in boxes), 2),
            round(max(x[2] for x in boxes), 2),
            round(max(x[3] for x in boxes), 2),
        )

    spawn_room_red = union_boxes(spawn_tiles_red, red_spawns[0])
    spawn_room_blue = union_boxes(spawn_tiles_blue, blue_spawns[0])

    # KOTH Capture Point AABB
    if cap_tiles:
        point_bounds = union_boxes(cap_tiles, (width * 0.5, height * 0.5))
    elif koth_cp_pos:
        px, py = koth_cp_pos
        point_bounds = (round(px - 80, 2), round(py - 90, 2), round(px + 80, 2), round(py + 30, 2))
    else:
        point_bounds = (round(width * 0.5 - 80, 2), round(height * 0.5 - 80, 2), round(width * 0.5 + 80, 2), round(height * 0.5 + 30, 2))

    ring_cx = round((point_bounds[0] + point_bounds[2]) * 0.5, 2)
    ring_cy = round(point_bounds[1] - 8.0, 2)
    upper_bar_y = round(point_bounds[1] + (point_bounds[3] - point_bounds[1]) * 0.4, 2)

    # Core pickups (modePickupSpawn + stock-map fallback)
    if not mode_pickups:
        # Derive 2 symmetric side sites + 1 Prime above hill
        left_cand = [m for m in medkit_spots if m[0] < width * 0.45]
        right_cand = [m for m in medkit_spots if m[0] > width * 0.55]
        s1 = left_cand[0] if left_cand else find_free_air_point(wm_arr, cell_size, width * 0.30, point_bounds[1] - 24, height)
        s2 = right_cand[0] if right_cand else find_free_air_point(wm_arr, cell_size, width * 0.70, point_bounds[1] - 24, height)
        prime_pt = find_free_air_point(wm_arr, cell_size, ring_cx, max(48.0, point_bounds[1] - 54), height)
        mode_pickups = [
            dict(x=s1[0], y=s1[1], kind="Side", form=None),
            dict(x=s2[0], y=s2[1], kind="Side", form=None),
            dict(x=prime_pt[0], y=prime_pt[1], kind="Prime", form=None),
        ]

    # Parse Lighting & Weather metadata
    preset_raw = str(metadata.get("lighting", "none")).strip().lower().replace(" ", "")
    sgg_lighting: dict[str, Any] | None = None
    if preset_raw in SGG_LIGHTING_PRESETS and preset_raw != "none":
        base_l = dict(SGG_LIGHTING_PRESETS[preset_raw])
        rim_col_raw = str(metadata.get("lightRimColor", "light")).lower()
        sgg_lighting = dict(
            preset=preset_raw,
            skyTint=parse_hex_color(metadata.get("lightSkyTint"), base_l["skyTint"]),
            groundTint=parse_hex_color(metadata.get("lightGroundTint"), base_l["groundTint"]),
            brightness=parse_int(metadata.get("lightBrightness"), base_l["brightness"]),
            glow=parse_int(metadata.get("lightGlow"), base_l["glow"]),
            effectLights=parse_int(metadata.get("lightEffects"), base_l["effectLights"]),
            playerLight=parse_int(metadata.get("lightPlayers"), base_l["playerLight"]),
            playerRange=parse_int(metadata.get("lightPlayerRange"), 100),
            effectRange=parse_int(metadata.get("lightEffectRange"), 100),
            vignette=parse_int(metadata.get("lightVignette"), base_l["vignette"]),
            pulse=parse_int(metadata.get("lightPulse"), base_l["pulse"]),
            banded=(str(metadata.get("lightStyle", "retro" if base_l["banded"] else "smooth")).strip().lower() == "retro"),
            bandSteps=max(2, parse_int(metadata.get("lightBandSteps"), 8)),
            bandPixel=max(1, parse_int(metadata.get("lightBandPixel"), 2)),
            skyReach=parse_int(metadata.get("lightSkyReach"), 0),
            rimLight=parse_int(metadata.get("lightRim"), 0),
            rimWidth=parse_int(metadata.get("lightRimWidth"), 1),
            rimWrap=parse_int(metadata.get("lightRimWrap"), 25),
            rimColorMode=rim_col_raw,
            rimSource=str(metadata.get("lightRimSource", "lights")).lower(),
            rimCustomColor=parse_hex_color(metadata.get("lightRimCustomColor"), 0xFFECC8),
            rimOpacity=parse_int(metadata.get("lightRimOpacity"), 100),
            castShadow=parse_int(metadata.get("lightShadow"), 0),
            shadowDistance=parse_int(metadata.get("lightShadowDistance"), 3),
            bodyShade=parse_int(metadata.get("lightBodyShade"), 0),
            bodySaturation=parse_int(metadata.get("lightBodySaturation"), 100),
            beamHaze=parse_int(metadata.get("lightBeamHaze"), 0),
        )

    w_kind = str(metadata.get("weather", "none")).strip().lower()
    sgg_weather: dict[str, Any] | None = None
    if w_kind in ("rain", "snow", "leaves", "fireflies"):
        w_int = str(metadata.get("weatherIntensity", "medium")).strip().lower()
        w_wind = str(metadata.get("weatherWind", "calm")).strip().lower()
        w_fstyle = str(metadata.get("weatherFireflyStyle", "fireflies")).strip().lower()
        sgg_weather = dict(
            kind=w_kind,
            intensity=w_int if w_int in ("light", "medium", "heavy", "storm") else "medium",
            wind=w_wind if w_wind in ("calm", "left", "right") else "calm",
            rainColor=parse_hex_color(metadata.get("weatherRainColor"), 0xBACCE4),
            fireflyColor=parse_hex_color(metadata.get("weatherFireflyColor"), 0xD6FF6E),
            fireflyDensity=parse_int(metadata.get("weatherFireflyDensity"), 50),
            fireflyGlow=parse_int(metadata.get("weatherFireflyGlow"), 60),
            fireflyStyle=w_fstyle if w_fstyle in ("fireflies", "subtle") else "fireflies",
        )

    # Pack art unless --no-art
    art_id: str | None = None
    art_scale = width / max(1, bg_img.width) if bg_img is not None else cell_size
    fg_path = base_dir / "bg_foreground.png"
    fg_img = Image.open(fg_path).convert("RGBA") if fg_path.exists() else None
    if not args.no_art and (bg_img is not None or fg_img is not None or data.get("parallaxLayers")):
        art_id = map_id
        art_dir = out_root / "src" / "client" / "MapArt" / map_id
        art_dir.mkdir(parents=True, exist_ok=True)
        for old in art_dir.glob("*.luau"):
            old.unlink()

        manifest_entries: list[str] = []

        def emit_sheet(sheet_name: str, img: Image.Image, sx: float, sy: float, fx: float, fy: float, world_scale_px: float, layer: str) -> None:
            pal, runs = encode_pixelsheet(img)
            parts = []
            for j in range(0, len(runs), B64_CHUNK_LIMIT):
                chunk_name = f"{sheet_name}_{j // B64_CHUNK_LIMIT}"
                chunk_path = art_dir / f"{chunk_name}.luau"
                chunk_path.write_text(f'--!strict\n-- Generated by scripts/import_sgg_map.py\nreturn "{runs[j:j + B64_CHUNK_LIMIT]}"\n', encoding="utf-8")
                parts.append(f'require("./{chunk_name}")')
            runs_expr = "table.concat({" + ", ".join(parts) + "})" if len(parts) > 1 else parts[0]
            manifest_entries.append(
                f'\t{{ x = {round(sx, 3)}, y = {round(sy, 3)}, w = {img.width}, h = {img.height}, fx = {fx}, fy = {fy}, '
                f'pxScale = {round(world_scale_px, 6)}, layer = {lua_str(layer)}, palette = "{pal}", runs = {runs_expr} }},'
            )

        def emit_tiled_layer(prefix: str, src_img: Image.Image, layer_name: str, layer_scale: float) -> None:
            tile_idx = 0
            for ty in range(0, src_img.height, MAX_TILE_DIM):
                for tx in range(0, src_img.width, MAX_TILE_DIM):
                    tw = min(MAX_TILE_DIM, src_img.width - tx)
                    th = min(MAX_TILE_DIM, src_img.height - ty)
                    tile = src_img.crop((tx, ty, tx + tw, ty + th))
                    bbox = tile.getchannel("A").getbbox()
                    if not bbox:
                        continue
                    bx0, by0, bx1, by1 = bbox
                    cropped = tile.crop((bx0, by0, bx1, by1))
                    emit_sheet(
                        f"{prefix}{tile_idx}",
                        cropped,
                        (tx + bx0) * layer_scale,
                        (ty + by0) * layer_scale,
                        1,
                        1,
                        layer_scale,
                        layer_name,
                    )
                    tile_idx += 1

        plx_layers = data.get("parallaxLayers") or []
        vis_scale = float(data.get("visualScale", 2.0)) * ws
        for li, plx in enumerate(plx_layers):
            res_name = str(plx.get("resourceName") or "").strip()
            default_rel = f"{res_name}.png" if res_name else f"bg_layer{li}.png"
            plx_path = base_dir / str(plx.get("imagePath") or plx.get("path") or default_rel)
            if plx_path.exists():
                pimg = Image.open(plx_path).convert("RGBA")
                if not pimg.getchannel("A").getbbox():
                    continue
                orig_w = pimg.width
                max_dim = max(pimg.width, pimg.height)
                layer_scale = vis_scale
                if pimg.width > MAX_TILE_DIM or pimg.height > MAX_TILE_DIM:
                    ratio = 768.0 / max_dim
                    new_w = max(1, int(round(pimg.width * ratio)))
                    new_h = max(1, int(round(pimg.height * ratio)))
                    pimg = pimg.resize((new_w, new_h), Image.Resampling.NEAREST)
                    layer_scale = vis_scale * (orig_w / new_w)
                fx = float(plx.get("xFactor", 1.5))
                fy = float(plx.get("yFactor", fx))
                emit_sheet(f"Plx{li}", pimg, 0, 0, fx, fy, layer_scale, "parallax")

        if bg_img is not None:
            art_scale = width / max(1, bg_img.width)
            emit_tiled_layer("Bg", bg_img, "bg", art_scale)

        if fg_img is not None:
            fg_scale = width / max(1, fg_img.width)
            emit_tiled_layer("Fg", fg_img, "fg", fg_scale)

        manifest_src = "--!strict\n-- Generated by scripts/import_sgg_map.py\nreturn {\n" + "\n".join(manifest_entries) + "\n}\n"
        (art_dir / "Manifest.luau").write_text(manifest_src, encoding="utf-8")

    # Emit shared Luau map module
    imported_dir = out_root / "src" / "shared" / "Maps" / "Imported"
    imported_dir.mkdir(parents=True, exist_ok=True)
    sky_hex = parse_hex_color(metadata.get("void"), 0x161824)
    if sgg_lighting:
        sky_hex = sgg_lighting["groundTint"]

    lines: list[str] = [
        "--!strict",
        f"-- Generated by scripts/import_sgg_map.py from {raw_name}",
        "",
        'local AABB = require("../../Math/AABB")',
        'local WorldCollision = require("../../Sim/WorldCollision")',
        'local MapTypes = require("../MapTypes")',
        "",
        "local function col(",
        "\tid: string, kind: WorldCollision.ColliderKind, l: number, t: number, r: number, b: number,",
        "\tpassTeam: WorldCollision.Team?, bp: boolean?, bs: boolean?, pd: WorldCollision.PassDirection?, eid: string?",
        "): WorldCollision.Collider",
        "\treturn table.freeze({",
        "\t\tid = id, kind = kind, bounds = table.freeze(AABB.fromEdges(l, t, r, b)),",
        "\t\tpassTeam = passTeam, blocksPlayers = bp, blocksShots = bs, passDir = pd, entityId = eid,",
        "\t})",
        "end",
        "",
        "local walkmask: { number } = {",
    ]
    wm_flat = []
    for l, t, r, b in rects:
        wm_flat.extend([str(l), str(t), str(r), str(b)])
    for i in range(0, len(wm_flat), 32):
        lines.append("\t" + ", ".join(wm_flat[i:i + 32]) + ",")
    lines.extend([
        "}",
        "local colliders: { WorldCollision.Collider } = {",
        '\tcol("west-wall", "Solid", -24, -24, 0, ' + str(height) + "),",
        '\tcol("east-wall", "Solid", ' + str(width) + ", -24, " + str(round(width + 24, 2)) + ", " + str(height) + "),",
        '\tcol("ceiling", "Solid", 0, -24, ' + str(width) + ", 0),",
        "}",
        "for i = 1, #walkmask, 4 do",
        '\ttable.insert(colliders, col("hull-" .. tostring(i), "Solid", walkmask[i], walkmask[i + 1], walkmask[i + 2], walkmask[i + 3]))',
        "end",
    ])
    for c in colliders:
        if c["id"].startswith("hull-") or c["id"] in ("west-wall", "east-wall", "ceiling"):
            continue
        b = c["bounds"]
        pt = lua_str(c["passTeam"]) if c.get("passTeam") else "nil"
        bp = ("true" if c["blocksPlayers"] else "false") if "blocksPlayers" in c else "nil"
        bs = ("true" if c["blocksShots"] else "false") if "blocksShots" in c else "nil"
        pd = lua_str(c["passDir"]) if c.get("passDir") else "nil"
        eid = lua_str(c["entityId"]) if c.get("entityId") else "nil"
        lines.append(f'table.insert(colliders, col({lua_str(c["id"])}, {lua_str(c["kind"])}, {b[0]}, {b[1]}, {b[2]}, {b[3]}, {pt}, {bp}, {bs}, {pd}, {eid}))')

    lines.append("local platforms: { WorldCollision.Collider } = {")
    for p in platforms:
        b = p["bounds"]
        eid = lua_str(p["entityId"]) if p.get("entityId") else "nil"
        lines.append(f'\tcol({lua_str(p["id"])}, {lua_str(p["kind"])}, {b[0]}, {b[1]}, {b[2]}, {b[3]}, nil, nil, nil, nil, {eid}),')
    lines.append("}")

    def fmt_pt(pt: tuple[float, float]) -> str:
        return f"table.freeze({{ x = {pt[0]}, y = {pt[1]} }})"

    def fmt_box(bx: tuple[float, float, float, float]) -> str:
        return f"table.freeze(AABB.fromEdges({bx[0]}, {bx[1]}, {bx[2]}, {bx[3]}))"

    lines.append("local sites: { MapTypes.ExtendedSite } = {")
    for s in mode_pickups:
        fm = lua_str(s["form"]) if s.get("form") else "nil"
        sk = s["kind"]
        lines.append(f'\ttable.freeze({{ x = {s["x"]}, y = {s["y"]}, kind = {lua_str(sk)} :: {lua_str(sk)}, form = {fm} }}),')
    lines.append("}")

    lines.append("local spawns: MapTypes.SpawnPool = table.freeze({")
    lines.append("\tRed = table.freeze({ " + (", ".join(fmt_pt(p) for p in red_spawns) if red_spawns else "") + " } :: { MapTypes.Point2D }),")
    lines.append("\tBlue = table.freeze({ " + (", ".join(fmt_pt(p) for p in blue_spawns) if blue_spawns else "") + " } :: { MapTypes.Point2D }),")
    lines.append("\tFree = table.freeze({ " + (", ".join(fmt_pt(p) for p in free_spawns) if free_spawns else "") + " } :: { MapTypes.Point2D }),")
    lines.append("})")

    # SGG subtables
    lines.append("local sggEntities: { MapTypes.SggEntity } = {}")
    if sgg_entities:
        lines.extend([
            "local function mkEnt(",
            '\tid: string, kind: "Killbox" | "Firebox" | "MedCabinet" | "HealthPack" | "JumpPad" | "Teleport" | "TeleportExit" | "Zipline" | "MovingPlatform" | "Damageable" | "GameplayMessage" | "GameplaySound" | "ScoreTrigger" | "RoundEnd" | "BotSpawn",',
            "\tbounds: AABB.Bounds, team: string?, tag: string?, targetTag: string?,",
            "\tvx: number?, vy: number?, endX: number?, endY: number?, speed: number?,",
            "\ttopOffset: number?, leftOffset: number?, upspeed: number?, downspeed: number?,",
            "\thealth: number?, blockPlayers: boolean?, logicInput: string?, message: string?,",
            "\tscoreChange: string?, value: number?, winner: string?, startActive: boolean?",
            "): MapTypes.SggEntity",
            "\treturn table.freeze({",
            "\t\tid = id, kind = kind, bounds = bounds, team = team, tag = tag, targetTag = targetTag,",
            "\t\tvx = vx, vy = vy, endX = endX, endY = endY, speed = speed,",
            "\t\ttopOffset = topOffset, leftOffset = leftOffset, upspeed = upspeed, downspeed = downspeed,",
            "\t\thealth = health, blockPlayers = blockPlayers, logicInput = logicInput, message = message,",
            "\t\tscoreChange = scoreChange, value = value, winner = winner, startActive = startActive,",
            "\t})",
            "end",
        ])
    for e in sgg_entities:
        ek = lua_str(e["kind"])
        def opt_s(k: str) -> str:
            v = e.get(k)
            return lua_str(str(v)) if v is not None and v != "" else "nil"
        def opt_n(k: str) -> str:
            v = e.get(k)
            return str(v) if v is not None else "nil"
        def opt_b(k: str) -> str:
            v = e.get(k)
            return ("true" if v else "false") if v is not None else "nil"
        e_args = [
            lua_str(e["id"]), f"{ek} :: {ek}", fmt_box(e["bounds"]),
            opt_s("team"), opt_s("tag"), opt_s("targetTag"),
            opt_n("vx"), opt_n("vy"), opt_n("endX"), opt_n("endY"), opt_n("speed"),
            opt_n("topOffset"), opt_n("leftOffset"), opt_n("upspeed"), opt_n("downspeed"),
            opt_n("health"), opt_b("blockPlayers"), opt_s("logicInput"), opt_s("message"),
            opt_s("scoreChange"), opt_n("value"), opt_s("winner"), opt_b("startActive"),
        ]
        lines.append("table.insert(sggEntities, mkEnt(" + ", ".join(e_args) + "))")

    lines.append("local sggLights: { MapTypes.SggLight } = {}")
    if sgg_lights:
        lines.extend([
            "local function mkLight(",
            "\tid: string, x: number, y: number, color: number, altColor: number, altColor2: number,",
            '\tradius: number, intensity: number, kind: "lamp" | "searchlight" | "laser",',
            '\tflicker: "steady" | "flicker" | "pulse" | "siren", falloff: "map" | "smooth" | "retro",',
            '\tdirection: number, spread: number, w: number, haze: number, motion: "none" | "sweep" | "spin",',
            "\tarc: number, speed: number, phase: number, beams: number, fanSpread: number, startOn: boolean,",
            "\tonIn: string, offIn: string, togIn: string, folIn: string, colIn: string, fade: number,",
            "\tdmg: boolean, dps: number, burn: boolean, dmgTeam: string, stopPlr: boolean",
            "): MapTypes.SggLight",
            "\treturn table.freeze({",
            "\t\tid = id, x = x, y = y, color = color, altColor = altColor, altColor2 = altColor2,",
            "\t\tradius = radius, intensity = intensity, kind = kind, flicker = flicker, falloff = falloff,",
            "\t\tdirection = direction, spread = spread, width = w, haze = haze, motion = motion,",
            "\t\tarc = arc, speed = speed, phase = phase, beams = beams, fanSpread = fanSpread, startOn = startOn,",
            "\t\tonInput = onIn, offInput = offIn, toggleInput = togIn, followInput = folIn, colorInput = colIn,",
            "\t\tfadeTime = fade, damage = dmg, damagePerSecond = dps, burn = burn, damageTeam = dmgTeam, stopsAtPlayers = stopPlr,",
            "\t})",
            "end",
        ])
    for l in sgg_lights:
        args_l = [
            lua_str(l["id"]), str(l["x"]), str(l["y"]),
            f'0x{l["color"]:06X}', f'0x{l["altColor"]:06X}', f'0x{l["altColor2"]:06X}',
            str(l["radius"]), str(l["intensity"]),
            lua_str(l["kind"]), lua_str(l["flicker"]), lua_str(l["falloff"]),
            str(l["direction"]), str(l["spread"]), str(l["width"]), str(l["haze"]),
            lua_str(l["motion"]), str(l["arc"]), str(l["speed"]), str(l["phase"]),
            str(l["beams"]), str(l["fanSpread"]), "true" if l["startOn"] else "false",
            lua_str(l["onInput"]), lua_str(l["offInput"]), lua_str(l["toggleInput"]),
            lua_str(l["followInput"]), lua_str(l["colorInput"]), str(l["fadeTime"]),
            "true" if l["damage"] else "false", str(l["damagePerSecond"]),
            "true" if l["burn"] else "false", lua_str(l["damageTeam"]),
            "true" if l["stopsAtPlayers"] else "false",
        ]
        lines.append("table.insert(sggLights, mkLight(" + ", ".join(args_l) + "))")

    lines.append("local indoorRegions: { AABB.Bounds } = {")
    for ir in indoor_regions:
        lines.append(f"\t{fmt_box(ir)},")
    lines.append("}")

    lines.append("local logicNodes: { MapTypes.SggLogicNode } = {}")
    if logic_nodes:
        lines.extend([
            "local function mkNode(",
            '\tid: string, logicKey: string, kind: "CpTrigger" | "PlayerTrigger" | "DamageTrigger" | "Gate" | "Not" | "RisingEdge" | "Latch" | "Timer" | "Oscillator" | "RoundEnd",',
            '\tbounds: AABB.Bounds?, extraBounds: { read [number]: AABB.Bounds }?, gateType: ("and" | "or" | "xor")?,',
            "\tinputKey: string?, inputKey1: string?, inputKey2: string?, inputKey3: string?, resetKey: string?,",
            "\tstartWhen: string?, endWhen: string?, team: string?, requiredOwner: string?, signalMode: string?,",
            "\tmaxFires: number?, nodePriority: number?, countdownSeconds: number?, triggerOnStart: boolean?,",
            "\tdelayedTrue: boolean?, delayedFalse: boolean?, trueTime: number?, falseTime: number?,",
            "\tinitialValue: boolean?, autostart: boolean?, damageableEntity: string?, triggerBelowThreshold: boolean?,",
            "\ttriggerBelowPercent: number?, triggerOnAnyDamage: boolean?, anyDamageCooldown: number?, triggerOnHeal: boolean?,",
            "\ttriggerWhenDestroyed: boolean?, winner: string?",
            "): MapTypes.SggLogicNode",
            "\treturn table.freeze({",
            "\t\tid = id, logicKey = logicKey, kind = kind, bounds = bounds, extraBounds = extraBounds, gateType = gateType,",
            "\t\tinputKey = inputKey, inputKey1 = inputKey1, inputKey2 = inputKey2, inputKey3 = inputKey3, resetKey = resetKey,",
            "\t\tstartWhen = startWhen, endWhen = endWhen, team = team, requiredOwner = requiredOwner, signalMode = signalMode,",
            "\t\tmaxFires = maxFires, nodePriority = nodePriority, countdownSeconds = countdownSeconds, triggerOnStart = triggerOnStart,",
            "\t\tdelayedTrue = delayedTrue, delayedFalse = delayedFalse, trueTime = trueTime, falseTime = falseTime,",
            "\t\tinitialValue = initialValue, autostart = autostart, damageableEntity = damageableEntity, triggerBelowThreshold = triggerBelowThreshold,",
            "\t\ttriggerBelowPercent = triggerBelowPercent, triggerOnAnyDamage = triggerOnAnyDamage, anyDamageCooldown = anyDamageCooldown, triggerOnHeal = triggerOnHeal,",
            "\t\ttriggerWhenDestroyed = triggerWhenDestroyed, winner = winner,",
            "\t})",
            "end",
        ])
    for n in logic_nodes:
        nk = lua_str(n["kind"])
        def n_s(k: str) -> str:
            v = n.get(k)
            return lua_str(str(v)) if v is not None and v != "" else "nil"
        def n_n(k: str) -> str:
            v = n.get(k)
            return str(v) if v is not None else "nil"
        def n_b(k: str) -> str:
            v = n.get(k)
            return ("true" if v else "false") if v is not None else "nil"
        nb = fmt_box(n["bounds"]) if n.get("bounds") else "nil"
        neb = ("table.freeze({ " + ", ".join(fmt_box(eb) for eb in n["extraBounds"]) + " })") if n.get("extraBounds") else "nil"
        gt_val = n.get("gateType")
        ngt = f'{lua_str(str(gt_val))} :: {lua_str(str(gt_val))}' if gt_val else "nil"
        n_args = [
            lua_str(n["id"]), lua_str(n["logicKey"]), f"{nk} :: {nk}", nb, neb, ngt,
            n_s("inputKey"), n_s("inputKey1"), n_s("inputKey2"), n_s("inputKey3"), n_s("resetKey"),
            n_s("startWhen"), n_s("endWhen"), n_s("team"), n_s("requiredOwner"), n_s("signalMode"),
            n_n("maxFires"), n_n("nodePriority"), n_n("countdownSeconds"), n_b("triggerOnStart"),
            n_b("delayedTrue"), n_b("delayedFalse"), n_n("trueTime"), n_n("falseTime"),
            n_b("initialValue"), n_b("autostart"), n_s("damageableEntity"), n_b("triggerBelowThreshold"),
            n_n("triggerBelowPercent"), n_b("triggerOnAnyDamage"), n_n("anyDamageCooldown"), n_b("triggerOnHeal"),
            n_b("triggerWhenDestroyed"), n_s("winner"),
        ]
        lines.append("table.insert(logicNodes, mkNode(" + ", ".join(n_args) + "))")

    lines.append("local logicActivators: { MapTypes.SggLogicActivator } = {")
    for act in logic_activators:
        beh_s = lua_str(act["behavior"])
        lines.append(
            f'\ttable.freeze({{ id = {lua_str(act["id"])}, behavior = {beh_s} :: {beh_s}, '
            f'targetId = {lua_str(act["targetId"])}, inputKey = {lua_str(act["inputKey"])}, '
            f'activateOnStart = {"true" if act["activateOnStart"] else "false"} }}),'
        )
    lines.append("}")

    lighting_expr = "nil"
    if sgg_lighting:
        lf = []
        for k, v in sgg_lighting.items():
            if isinstance(v, bool):
                lf.append(f'{k} = {"true" if v else "false"}')
            elif isinstance(v, int) and ("Tint" in k or "Color" in k):
                lf.append(f"{k} = 0x{v:06X}")
            elif isinstance(v, str):
                lf.append(f"{k} = {lua_str(v)}")
            else:
                lf.append(f"{k} = {v}")
        lighting_expr = "table.freeze({ " + ", ".join(lf) + " })"

    weather_expr = "nil"
    if sgg_weather:
        wf = []
        for k, v in sgg_weather.items():
            if isinstance(v, int) and "Color" in k:
                wf.append(f"{k} = 0x{v:06X}")
            elif isinstance(v, str):
                s_v = lua_str(v)
                wf.append(f"{k} = {s_v} :: {s_v}")
            else:
                wf.append(f"{k} = {v}")
        weather_expr = "table.freeze({ " + ", ".join(wf) + " })"

    lines.extend([
        f"local lighting: MapTypes.SggLighting? = {lighting_expr}",
        f"local weather: MapTypes.SggWeather? = {weather_expr}",
        "local sgg: MapTypes.SggMapData = table.freeze({",
        "\tentities = table.freeze(sggEntities),",
        "\tlights = table.freeze(sggLights),",
        "\tindoorRegions = table.freeze(indoorRegions),",
        "\tlighting = lighting,",
        "\tweather = weather,",
        "\tlogicNodes = table.freeze(logicNodes),",
        "\tlogicActivators = table.freeze(logicActivators),",
        f'\tartId = {lua_str(art_id) if art_id else "nil"},',
        f"\tartScale = {art_scale},",
        f"\tparallaxCenter = table.freeze({{ x = {round(width * 0.5, 2)}, y = {round(height * 0.5, 2)} }}),",
        "})",
        "",
        f"local spawnRoomsTable: {{ read [WorldCollision.Team]: AABB.Bounds }} = {{ Red = {fmt_box(spawn_room_red)}, Blue = {fmt_box(spawn_room_blue)} }}",
        "local spawnRooms: { read [WorldCollision.Team]: AABB.Bounds } = table.freeze(spawnRoomsTable)",
        f"local playerSpawnsTable: {{ read [WorldCollision.Team]: MapTypes.Point2D }} = {{ Red = {fmt_pt(red_spawns[0])}, Blue = {fmt_pt(blue_spawns[0])} }}",
        "local playerSpawns: { read [WorldCollision.Team]: MapTypes.Point2D } = table.freeze(playerSpawnsTable)",
        "",
        "local mapDef: MapTypes.SggMapDefinition = table.freeze({",
        f"\tid = {lua_str(map_id)},",
        f"\tcode = {args.code},",
        f"\tdisplayName = {lua_str(display_name)},",
        f'\tmode = {lua_str(default_mode)} :: MapTypes.GameMode,',
        '\tauthor = "SGG Builder",',
        f'\tdescription = {lua_str(args.description or f"Imported SGG map ({raw_name}).")},',
        f"\twidth = {width},",
        f"\theight = {height},",
        f'\thill = {"true" if default_mode == "KOTH" else "false"},',
        "\tcolliders = table.freeze(colliders),",
        "\tplatforms = table.freeze(platforms),",
        f"\tpoint = {fmt_box(point_bounds)},",
        f"\tringCenter = table.freeze({{ x = {ring_cx}, y = {ring_cy} }}),",
        f"\tupperBarY = {upper_bar_y},",
        "\tspawnRooms = spawnRooms,",
        "\tplayerSpawns = playerSpawns,",
        "\tspawns = spawns,",
        '\tsupportedModes = table.freeze({ "KOTH", "TDM", "FFA", "Practice" } :: { MapTypes.GameMode }),',
        f"\tkillbox = table.freeze(AABB.fromEdges(0, {height}, {width}, {round(height + 24, 2)})),",
        "\tsites = table.freeze(sites) :: { read [number]: MapTypes.PickupSite },",
        f"\ttheme = table.freeze({{ sky = 0x{sky_hex:06X}, pillar = 0x261B28, pillarCap = 0x4E323D, solid = 0x2D2430, solidEdge = 0xB86A6E, ledge = 0x3D2E38, ledgeEdge = 0xE68F85, shadow = 0x16121C }}),",
        "\tpillarSeed = 43,",
        "\tsgg = sgg,",
        f"\tworldScale = {ws},",
        "})",
        "",
        "return mapDef",
        "",
    ])

    out_map = imported_dir / f"{map_id}.luau"
    out_map.write_text("\n".join(lines), encoding="utf-8")
    print(f"Imported {map_id}: {width}x{height}, {len(rects)} walkmask solids, {len(sgg_lights)} lights, {len(mode_pickups)} core sites -> {out_map}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", help="Path to SGG Builder map folder or <map>.json")
    parser.add_argument("--id", help="Target Luau map id")
    parser.add_argument("--name", help="Display name")
    parser.add_argument("--code", type=int, default=6, help="Unique numeric map code (u8)")
    parser.add_argument("--mode", choices=["KOTH", "TDM", "FFA", "Practice"], help="Default game mode")
    parser.add_argument("--description", help="Map description")
    parser.add_argument("--world-scale", type=float, default=1.0, help="Coordinate multiplier (default 1.0)")
    parser.add_argument("--no-art", action="store_true", help="Skip PixelSheet art packing")
    parser.add_argument("--out-root", default=str(Path(__file__).resolve().parents[1]), help="Relic-Arena project root")
    args = parser.parse_args()
    import_map(args)


if __name__ == "__main__":
    main()
