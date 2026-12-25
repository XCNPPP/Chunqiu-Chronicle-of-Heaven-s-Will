#!/usr/bin/env python3
"""生成 W2-02 的两个手写占位夹具：normal 与 stress。

重要：这是界面/渲染测试专用的占位数据，不是正式规则、存档、历史地理或真实数值。
重新生成：python N1_灰盒/tests/tools/generate_w2_fixtures.py
"""
from __future__ import annotations

import json
import math
import random
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "data" / "fixtures"
COLS = 56
ROWS = 32
TILE_PX = 32

KINDS = [
    ("region", "疆域", "域", "#d8b36a"),
    ("town", "城邑", "邑", "#e9c37a"),
    ("village", "聚落", "村", "#d7d2c2"),
    ("field", "田地", "田", "#c9c45e"),
    ("project", "工程", "工", "#f0944f"),
    ("mine", "矿点", "矿", "#aebcc8"),
    ("workshop", "作坊", "坊", "#db917c"),
    ("pasture", "牧苑", "牧", "#8bc17a"),
    ("convoy", "粮车", "粮", "#e8d18a"),
    ("caravan", "商旅", "商", "#72b7b3"),
    ("army", "军务", "军", "#e06a5a"),
    ("official", "官吏", "吏", "#9eb9d8"),
]
LAYERS = [
    ("terrain", "地形"),
    ("water", "水系"),
    ("roads", "道路"),
    ("factions", "势力"),
    ("economy", "经济"),
    ("settlements", "聚落"),
    ("projects", "工程"),
    ("flows", "流动"),
    ("military", "军务"),
    ("season", "季候"),
    ("labels", "标注"),
]
## 实体显式声明的渲染图层（与渲染器固定层序中的可承载标记层一致）。
KIND_TO_LAYER = {
    "region": "factions",
    "town": "settlements",
    "village": "settlements",
    "official": "settlements",
    "field": "economy",
    "mine": "economy",
    "workshop": "economy",
    "pasture": "economy",
    "project": "projects",
    "convoy": "flows",
    "caravan": "flows",
    "army": "military",
}
PAGE_IDS = [
    ("overview", "国势总览"),
    ("map", "地图"),
    ("granary", "粮仓 / 田亩"),
    ("finance", "财政"),
    ("officials", "官员"),
    ("council", "国策与议政"),
    ("history", "国史 / 秘录"),
    ("settings", "设置"),
]
PAGE_SUMMARIES = {
    "overview": "占位总览：跨页读数与正式骨架留 W2-04；本页不自称真实规则。",
    "map": "占位地图：W2-02 的图层与图例；真实数据适配尚未接入。",
    "granary": "占位页：粮仓/田亩数据未接入，不展示真实数值。",
    "finance": "占位页：财政数据未接入，不展示真实数值。",
    "officials": "占位页：官员数据未接入，不展示真实数值。",
    "council": "占位页：国策与议政纪要未接入，不展示真实数值。",
    "history": "占位页：国史/秘录未接入，不展示真实内容。",
    "settings": "占位设置入口：模型/API Key 等配置不在 W2-02 范围。",
}
SEASONS = {
    "spring": {"label": "春", "name": "春耕", "weather": "微雨", "weather_symbol": "雨", "overlay_color": "#7fc8a9", "overlay_alpha": 0.07},
    "summer": {"label": "夏", "name": "盛夏", "weather": "燥热", "weather_symbol": "暑", "overlay_color": "#4fa36b", "overlay_alpha": 0.08},
    "autumn": {"label": "秋", "name": "秋收", "weather": "清霜", "weather_symbol": "霜", "overlay_color": "#d9a25b", "overlay_alpha": 0.09},
    "winter": {"label": "冬", "name": "冬藏", "weather": "细雪", "weather_symbol": "雪", "overlay_color": "#b9d4e6", "overlay_alpha": 0.13},
}


def _territory_at(x: int, y: int) -> str:
    border_q = 18 + int(round(2.0 * math.sin(y * 0.35)))
    border_g = 44 + int(round(1.5 * math.sin(y * 0.4 + 1.0)))
    if x <= border_q:
        return "Q"
    if x >= border_g:
        return "G"
    border_j = 12 + int(round(2.0 * math.sin(x * 0.3)))
    return "J" if y <= border_j else "C"


def build_map(seed_id: str, title: str, season: str = "spring") -> dict:
    terrain: list[list[str]] = []
    for y in range(ROWS):
        row: list[str] = []
        for x in range(COLS):
            ch = "p"
            d_nw = ((x - 9.0) / 9.5) ** 2 + ((y - 6.0) / 4.8) ** 2
            if d_nw < 0.72:
                ch = "m"
            elif d_nw < 1.05:
                ch = "h"
            elif ((x - 9.0) / 14.0) ** 2 + ((y - 6.0) / 8.0) ** 2 < 1.0 and (x + y) % 3 == 0:
                ch = "h"
            elif x >= 40 and y <= 12 and ((x * 3 + y * 7) % 11) < 7:
                ch = "f"
            elif 28 <= x <= 39 and 14 <= y <= 20 and ((x * 5 + y * 3) % 17) < 4:
                ch = "f"
            elif 8 <= x <= 17 and 21 <= y <= 28 and ((x * 7 + y * 5) % 19) < 3:
                ch = "f"
            elif ch == "p" and ((x * 13 + y * 7) % 23) < 4:
                ch = "g"
            row.append(ch)
        terrain.append(row)

    water: list[list[str]] = [["."] * COLS for _ in range(ROWS)]
    for y in range(ROWS):
        for x in range(COLS):
            if ((x - 46.0) / 5.8) ** 2 + ((y - 8.0) / 3.4) ** 2 < 1.0:
                water[y][x] = "l"
    river_centers: list[int] = []
    for y in range(ROWS):
        cx = int(round(27.0 + 9.0 * y / (ROWS - 1) + 2.2 * math.sin(y * 0.42 + 0.3) + 1.1 * math.sin(y * 0.17 + 1.2)))
        river_centers.append(cx)
        width = 4 if 14 <= y <= 20 else 3
        for dx in range(-1, width - 1):
            xx = cx + dx
            if 0 <= xx < COLS:
                water[y][xx] = "r"

    road: list[list[str]] = [["."] * COLS for _ in range(ROWS)]
    # 东西向干道（每步只移动一格，保证四邻接连通），跨水即为桥。
    prev_y: int | None = None
    for x in range(3, 53):
        target = max(15, min(20, 17 + int(round(1.5 * math.sin(x * 0.25 + 0.4)))))
        if prev_y is None:
            y = target
        else:
            y = prev_y + (1 if target > prev_y else -1 if target < prev_y else 0)
            if y != prev_y:
                road[prev_y][x] = "d"
        road[y][x] = "d"
        prev_y = y
    # 南北向干道。
    prev_x: int | None = None
    for y in range(2, 31):
        target = max(17, min(21, 19 + int(round(1.6 * math.sin(y * 0.22 + 1.0)))))
        if prev_x is None:
            x = target
        else:
            x = prev_x + (1 if target > prev_x else -1 if target < prev_x else 0)
            if x != prev_x:
                road[y - 1][x] = "d"
        road[y][x] = "d"
        prev_x = x
    for y in range(ROWS):
        for x in range(COLS):
            if road[y][x] == "d" and water[y][x] != ".":
                road[y][x] = "b"

    territory: list[list[str]] = [[_territory_at(x, y) for x in range(COLS)] for y in range(ROWS)]

    ferries = [
        {"id": "ferry_west", "name": "西渡（占位）", "grid_x": river_centers[10], "grid_y": 10},
        {"id": "ferry_mid", "name": "中渡（占位）", "grid_x": river_centers[18], "grid_y": 18},
        {"id": "ferry_south", "name": "南渡（占位）", "grid_x": river_centers[26], "grid_y": 26},
    ]
    for f in ferries:
        # 渡口图标落在河面上；若中心格种到了岸边，仍以 river_centers 为准。
        assert 0 <= f["grid_x"] < COLS and 0 <= f["grid_y"] < ROWS

    return {
        "id": seed_id,
        "title": title,
        "cols": COLS,
        "rows": ROWS,
        "tile_px": TILE_PX,
        "season": season,
        "default_view": {"center_x": 896, "center_y": 512, "zoom_level": 1},
        "terrain_palette": {
            "m": {"id": "mountain", "name": "山地", "color": "#5d5951"},
            "h": {"id": "hills", "name": "丘陵", "color": "#6a634f"},
            "p": {"id": "plain", "name": "原野", "color": "#4b634b"},
            "f": {"id": "forest", "name": "林地", "color": "#2f4d3c"},
            "g": {"id": "grass", "name": "草泽", "color": "#456148"},
        },
        "water_palette": {
            "r": {"id": "river", "name": "河流", "color": "#2f637e", "bank_color": "#9db6b3"},
            "l": {"id": "lake", "name": "湖沼", "color": "#2b5871", "bank_color": "#8daaa9"},
        },
        "road_palette": {
            "d": {"id": "road", "name": "道路", "color": "#a38a5f", "width_px": 3.2},
            "b": {"id": "bridge", "name": "桥梁", "color": "#cfb07a", "width_px": 4.5},
        },
        "factions": [
            {"id": "Q", "name": "秦（占位）", "color": "#c25a4a"},
            {"id": "J", "name": "晋（占位）", "color": "#d2a35b"},
            {"id": "G", "name": "齐（占位）", "color": "#4f9a95"},
            {"id": "C", "name": "楚（占位）", "color": "#8c78c4"},
        ],
        "seasons": SEASONS,
        "ferries": ferries,
        "terrain_rows": ["".join(r) for r in terrain],
        "water_rows": ["".join(r) for r in water],
        "road_rows": ["".join(r) for r in road],
        "territory_rows": ["".join(r) for r in territory],
    }


def _detail(kind: str, name: str, progress: float | None = None) -> dict:
    ri = "占位"
    base = {
        "region": [("辖区", "—", "邑（占位）"), ("户口", "—", "口（占位）"), ("田亩", "—", "亩（占位）")],
        "town": [("户口", "—", "口（占位）"), ("仓廪", "—", "石（占位）"), ("民情", "—", "（占位）")],
        "village": [("户数", "—", "户（占位）"), ("田亩", "—", "亩（占位）"), ("劳力", "—", "人（占位）")],
        "field": [("田亩", "—", "亩（占位）"), ("地力", "—", "等（占位）"), ("茬口", "—", "（占位）")],
        "project": [("进度", f"{int(progress or 0)}", "%（占位）"), ("工料", "—", "（占位）"), ("工期", "—", "月（占位）")],
        "mine": [("矿种", "—", "（占位）"), ("月产", "—", "斤（占位）"), ("匠人", "—", "人（占位）")],
        "workshop": [("行当", "—", "（占位）"), ("匠户", "—", "户（占位）"), ("月产", "—", "件（占位）")],
        "pasture": [("畜群", "—", "头（占位）"), ("草场", "—", "亩（占位）"), ("刍秣", "—", "石（占位）")],
        "convoy": [("去向", "—", "（占位）"), ("粮载", "—", "石（占位）"), ("脚程", "—", "日（占位）")],
        "caravan": [("行商", "—", "支（占位）"), ("货物", "—", "（占位）"), ("关税", "—", "（占位）")],
        "army": [("卒员", "—", "人（占位）"), ("军粮", "—", "石（占位）"), ("警讯", "—", "（占位）")],
        "official": [("官职", "—", "（占位）"), ("考绩", "—", "（占位）"), ("属署", "—", "（占位）")],
    }[kind]
    return {
        "title": f"{name} · 详情（{ri}）"[:48],
        "subtitle": "以下为界面占位字段，不是实际规则结算数据。",
        "rows": [{"label": a, "value": b, "unit": c} for a, b, c in base],
        "recent": f"占位记录：{name} 的近期变化尚未接入规则。[{ri}]"[:160],
    }


def _make_entity(eid: str, kind: str, name: str, x: int, y: int, *, label: str = "", owner: str = "", anchor: str = "", progress: float | None = None, alert: bool | None = None) -> dict:
    if kind not in KIND_TO_LAYER:
        raise ValueError(f"unknown entity kind: {kind}")
    ent = {
        "id": eid,
        "kind": kind,
        "layer": KIND_TO_LAYER[kind],
        "name": name,
        "grid_x": int(x),
        "grid_y": int(y),
        "detail": _detail(kind, name, progress),
    }
    if label:
        ent["label"] = label[:16]
    if owner:
        ent["owner_id"] = owner
    if anchor:
        ent["anchor_id"] = anchor
    if progress is not None:
        ent["progress"] = float(progress)
    if alert is not None:
        ent["alert"] = bool(alert)
    return ent


class Placer:
    def __init__(self, map_data: dict) -> None:
        self.water = map_data["water_rows"]
        self.used: set[tuple[int, int]] = set()

    def _is_land(self, x: int, y: int) -> bool:
        return 0 <= x < COLS and 0 <= y < ROWS and self.water[y][x] == "."

    def put(self, x: int, y: int, avoid_water: bool = True) -> tuple[int, int]:
        x = max(1, min(COLS - 2, int(x)))
        y = max(1, min(ROWS - 2, int(y)))
        for radius in range(0, 16):
            candidates: list[tuple[int, int]] = []
            for dy in range(-radius, radius + 1):
                for dx in range(-radius, radius + 1):
                    if max(abs(dx), abs(dy)) != radius:
                        continue
                    nx, ny = x + dx, y + dy
                    if not (0 <= nx < COLS and 0 <= ny < ROWS):
                        continue
                    if (nx, ny) in self.used:
                        continue
                    if avoid_water and not self._is_land(nx, ny):
                        continue
                    candidates.append((nx, ny))
            if candidates:
                nx, ny = min(candidates, key=lambda p: (abs(p[0] - x) + abs(p[1] - y), p[1], p[0]))
                self.used.add((nx, ny))
                return nx, ny
        raise RuntimeError(f"no free tile near ({x},{y})")


def build_normal() -> dict:
    m = build_map("qin_valley_placeholder", "秦地河谷 · 占位沙盘（normal）")
    p = Placer(m)
    ents: list[dict] = []

    # 1) 疆域（4）—— 颜色由势力图层负责，实体用中性的疆域金。
    for eid, name, label, owner, x, y in [
        ("region_qin", "秦西隅（占位）", "秦·西隅", "Q", 9, 16),
        ("region_jin", "晋北原（占位）", "晋·北原", "J", 24, 5),
        ("region_qi", "齐海岱（占位）", "齐·海岱", "G", 49, 17),
        ("region_chu", "楚南泽（占位）", "楚·南泽", "C", 33, 28),
    ]:
        px, py = p.put(x, y)
        ents.append(_make_entity(eid, "region", name, px, py, label=label, owner=owner))

    # 2) 城邑（4），anchor 到各自疆域。
    towns = [
        ("town_qin", "雍邑（占位）", "雍邑", "Q", 13, 14, "region_qin"),
        ("town_jin", "绛邑（占位）", "绛邑", "J", 29, 10, "region_jin"),
        ("town_qi", "临淄（占位）", "临淄", "G", 46, 12, "region_qi"),
        ("town_chu", "郢都（占位）", "郢都", "C", 34, 23, "region_chu"),
    ]
    town_ids = []
    for eid, name, label, owner, x, y, anchor in towns:
        px, py = p.put(x, y)
        ents.append(_make_entity(eid, "town", name, px, py, label=label, owner=owner, anchor=anchor))
        town_ids.append(eid)

    # 3) 聚落（8），少量进入初始 1× 视口中央。
    villages = [
        ("village_qin_w", "西畴里（占位）", "Q", 8, 22),
        ("village_qin_c", "渭上里（占位）", "Q", 15, 22),
        ("village_jin_s", "原上里（占位）", "J", 23, 9),
        ("village_jin_e", "岭下里（占位）", "J", 35, 8),
        ("village_qi_w", "海曲里（占位）", "G", 42, 16),
        ("village_chu_n", "泽畔里（占位）", "C", 24, 21),
        ("village_chu_e", "郢东里（占位）", "C", 38, 21),
        ("village_qi_e", "东盐里（占位）", "G", 48, 8),
    ]
    for eid, name, owner, x, y in villages:
        px, py = p.put(x, y)
        ents.append(_make_entity(eid, "village", name, px, py, owner=owner))

    # 4) 工程项目（6）—— 带进度与标注；占位进度不参与规则。
    projects = [
        ("project_west_canal", "西渠岁修（占位）", "西渠", "Q", 15, 19, 65),
        ("project_east_granary", "东仓扩建（占位）", "东仓", "J", 26, 16, 35),
        ("project_north_road", "北道修治（占位）", "北道", "J", 29, 8, 80),
        ("project_south_dike", "南堤筑防（占位）", "南堤", "C", 37, 21, 15),
        ("project_mine_smelt", "铜冶扩炉（占位）", "铜冶", "G", 43, 9, 50),
        ("project_academy", "学宫营造（占位）", "学宫", "Q", 24, 12, 25),
    ]
    for eid, name, label, owner, x, y, progress in projects:
        px, py = p.put(x, y)
        ents.append(_make_entity(eid, "project", name, px, py, label=label, owner=owner, progress=progress))

    # 5) 矿点（5）。
    for eid, name, owner, x, y in [
        ("mine_bronze", "铜山（占位）", "Q", 8, 6),
        ("mine_tin", "锡谷（占位）", "Q", 12, 10),
        ("mine_iron", "铁岭（占位）", "J", 23, 18),
        ("mine_stone", "石场（占位）", "J", 16, 5),
        ("mine_salt", "盐泽（占位）", "G", 43, 8),
    ]:
        px, py = p.put(x, y)
        ents.append(_make_entity(eid, "mine", name, px, py, owner=owner))

    # 6) 作坊（5，含东侧不在初始视口，用于平移可见性）。
    for eid, name, owner, x, y in [
        ("workshop_pottery", "公室陶坊（占位）", "Q", 10, 16),
        ("workshop_bronze", "西冶铜坊（占位）", "Q", 13, 12),
        ("workshop_weave", "南织坊（占位）", "J", 22, 18),
        ("workshop_fish", "东海渔坊（占位）", "G", 49, 13),
        ("workshop_lacquer", "郢都漆坊（占位）", "C", 33, 21),
    ]:
        px, py = p.put(x, y)
        ents.append(_make_entity(eid, "workshop", name, px, py, owner=owner))

    # 7) 牧苑（4），其中一个在初始视口内。
    for eid, name, owner, x, y in [
        ("pasture_west", "西牧苑（占位）", "Q", 6, 26),
        ("pasture_north", "北牧苑（占位）", "J", 22, 4),
        ("pasture_mid", "中牧苑（占位）", "Q", 18, 21),
        ("pasture_east", "东牧苑（占位）", "G", 50, 21),
    ]:
        px, py = p.put(x, y)
        ents.append(_make_entity(eid, "pasture", name, px, py, owner=owner))

    # 8) 流动标识（粮车 2 + 商旅 2），静态占位，无动画/寻路。
    for eid, name, owner, x, y in [
        ("convoy_wei", "渭上粮车（占位）", "Q", 17, 17),
        ("convoy_north", "北道粮车（占位）", "J", 20, 20),
        ("caravan_west", "西市商旅（占位）", "Q", 20, 19),
        ("caravan_east", "东海商旅（占位）", "G", 39, 12),
    ]:
        px, py = p.put(x, y)
        ents.append(_make_entity(eid, "caravan" if eid.startswith("caravan") else "convoy", name, px, py, owner=owner))

    # 9) 军务（2）：一个常态，一个带警戒。
    for eid, name, owner, x, y, alert in [
        ("army_west", "西境戍卒（占位）", "Q", 16, 13, False),
        ("army_north", "北境斥候（占位）", "J", 33, 11, True),
    ]:
        px, py = p.put(x, y)
        ents.append(_make_entity(eid, "army", name, px, py, owner=owner, alert=alert))

    # 10) 官吏（2），anchor 到城邑。
    for eid, name, x, y, anchor in [
        ("official_ambassador", "行人 · 占位甲", 15, 15, "town_qin"),
        ("official_situ", "司徒 · 占位乙", 29, 12, "town_jin"),
    ]:
        px, py = p.put(x, y)
        ents.append(_make_entity(eid, "official", name, px, py, anchor=anchor))

    # 11) 田地（72）：四个片区各 18 块，避开河/湖/已占格。
    rng = random.Random(77002)
    field_areas = [
        ("qin", "秦西畴", "Q", 4, 17, 18, 28),
        ("jin", "晋北畴", "J", 21, 35, 3, 10),
        ("qi", "齐东畴", "G", 41, 52, 15, 24),
        ("chu", "楚南畴", "C", 23, 35, 22, 29),
    ]
    for code, area_name, owner, x0, x1, y0, y1 in field_areas:
        cands = [(x, y) for y in range(y0, y1 + 1) for x in range(x0, x1 + 1) if p._is_land(x, y) and (x, y) not in p.used and m["road_rows"][y][x] == "."]
        rng.shuffle(cands)
        chosen = sorted(cands[:18], key=lambda t: (t[1], t[0]))
        if len(chosen) < 18:
            raise RuntimeError(f"not enough field tiles in {area_name}")
        for idx, (x, y) in enumerate(chosen, start=1):
            p.used.add((x, y))
            name = f"{area_name}田 {idx:02d}（占位）"
            eid = f"field_{code}_{idx:02d}"
            ents.append(_make_entity(eid, "field", name, x, y, owner=owner))

    # 按图层类型稳定排序（渲染器仍按自身图层顺序绘制，不依赖此顺序）。
    kind_order = {k[0]: i for i, k in enumerate(KINDS)}
    ents.sort(key=lambda e: (kind_order[e["kind"]], e["grid_y"], e["grid_x"], e["id"]))
    _assert_all_kinds(ents)
    return _wrap_data("normal", "W2 占位数据（normal）· 非正式规则/地图/数字", m, ents)


def build_stress() -> dict:
    m = build_map("w2_stress_placeholder", "压力占位沙盘（236 标记）")
    rng = random.Random(770236)
    # 全部标记放在初始 1× 可见范围（cols 10..35, rows 7..24），且避开右上叠层覆盖区。
    pool = [(x, y) for y in range(7, 25) for x in range(10, 36) if m["water_rows"][y][x] == "."]
    rng.shuffle(pool)
    counts = [
        ("region", 4, "疆域"),
        ("town", 6, "城邑"),
        ("village", 16, "聚落"),
        ("field", 140, "田块"),
        ("project", 12, "工程"),
        ("mine", 10, "矿点"),
        ("workshop", 10, "作坊"),
        ("pasture", 8, "牧苑"),
        ("convoy", 8, "粮车"),
        ("caravan", 8, "商旅"),
        ("army", 8, "军务"),
        ("official", 6, "官吏"),
    ]
    # 先给 region/town 固定位置，其余从剩余池取；保证 anchor 目标已存在。
    ents: list[dict] = []
    used: set[tuple[int, int]] = set()
    idx = 0

    def take() -> tuple[int, int]:
        nonlocal idx
        while idx < len(pool) and pool[idx] in used:
            idx += 1
        if idx >= len(pool):
            raise RuntimeError("stress pool exhausted")
        xy = pool[idx]
        idx += 1
        used.add(xy)
        return xy

    for i in range(4):
        x, y = take()
        label = ["秦·压力", "晋·压力", "齐·压力", "楚·压力"][i]
        ents.append(_make_entity(f"region_stress_{i:02d}", "region", f"压力疆域 {i + 1:02d}（占位）", x, y, label=label))
    town_ids = []
    for i in range(6):
        x, y = take()
        eid = f"town_stress_{i:02d}"
        ents.append(_make_entity(eid, "town", f"压力城邑 {i + 1:02d}（占位）", x, y, label=f"邑{i + 1:02d}"))
        town_ids.append(eid)
    for kind, total, base_name in counts[2:]:
        for i in range(total):
            x, y = take()
            name = f"{base_name}{i + 1:02d}（压力占位）"
            progress = None
            alert = None
            anchor = ""
            if kind == "project":
                progress = float((i * 17 + 11) % 91)
            elif kind == "army":
                alert = (i % 3 == 0)
            elif kind == "official":
                anchor = town_ids[i % len(town_ids)]
            ents.append(_make_entity(f"{kind}_stress_{i:02d}", kind, name, x, y, progress=progress, alert=alert, anchor=anchor))
    _assert_all_kinds(ents)
    assert len(ents) == 236, len(ents)
    # 所有格必须在初始 1× 视口内（中心 896,512；可见世界约 [289,1503] × [234,790]）。
    for e in ents:
        cx = (e["grid_x"] + 0.5) * TILE_PX
        cy = (e["grid_y"] + 0.5) * TILE_PX
        assert 289 <= cx <= 1503 and 234 <= cy <= 790, (e["id"], cx, cy)
    return _wrap_data("stress", "W2 占位数据（stress 236 标记）· 非正式规则/地图/数字", m, ents)


def _assert_all_kinds(ents: list[dict]) -> None:
    kinds = {e["kind"] for e in ents}
    missing = [k[0] for k in KINDS if k[0] not in kinds]
    if missing:
        raise RuntimeError(f"fixture missing kinds: {missing}")


def _wrap_data(name: str, label: str, m: dict, ents: list[dict]) -> dict:
    pages = [
        {"id": pid, "title": title, "status": "W2 占位", "summary": PAGE_SUMMARIES[pid]}
        for pid, title in PAGE_IDS
    ]
    return {
        "schema_version": 1,
        "fixture": True,
        "read_only": True,
        "generated_note": "W2-02 确定性占位夹具：由 tests/tools/generate_w2_fixtures.py 生成；非正式数据、非规则来源，仅用于只读图层与界面验证。",
        "label": label,
        "notice": "手写界面占位夹具，不是正式规则、存档或历史地理；所有数值、名称与进度仅供 W2 只读界面开发与验收。",
        "map": m,
        "status_strip": {
            "nation": "秦（占位）",
            "year_label": "公元前 770 年 · 春（占位）",
            "season_label": "春 · 微雨（占位）",
            "summary": "占位读数：仓廪、口户、田亩、工坊均未接入真实规则；仅演示只读状态带。",
            "metrics": [
                {"label": "仓廪", "value": "46", "unit": "石（占位）", "trend": "持平"},
                {"label": "田亩", "value": "72", "unit": "块（占位）", "trend": "上升"},
                {"label": "工坊", "value": "5", "unit": "处（占位）", "trend": "持平"},
                {"label": "戍卒", "value": "2", "unit": "支（占位）", "trend": "下降"},
            ],
        },
        "pages": {"default": "overview", "items": pages},
        "legend": {
            "title": "图例与图层（占位）",
            "note": "标记用形状 + 颜色双编码；图层开关只改本地显示。底图/标记均非正式数据。",
            "layers": [{"id": i, "label": t} for i, t in LAYERS],
            "kinds": [{"kind": k, "label": l, "symbol": s, "color": c} for k, l, s, c in KINDS],
        },
        "entities": ents,
    }


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    normal = build_normal()
    stress = build_stress()
    for fname, data in [("w2_demo_view.json", normal), ("w2_stress_view.json", stress)]:
        path = OUT_DIR / fname
        path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        kinds = sorted({e["kind"] for e in data["entities"]})
        print(f"wrote {path} entities={len(data['entities'])} kinds={len(kinds)}")


if __name__ == "__main__":
    main()
