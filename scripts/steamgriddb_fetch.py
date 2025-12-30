#!/usr/bin/env python3
"""
Utility to fetch grid box art from SteamGridDB for ROMs.

- Scans a directory for ROM files (or runs a single name/id).
- Looks up each game in SteamGridDB.
- Downloads the first grid result and resizes it to a configurable physical size.

Requires:
  pip install requests pillow
  export STEAMGRIDDB_KEY=your_api_key
"""

from __future__ import annotations

import argparse
import os
import sys
from dataclasses import dataclass
from io import BytesIO
from pathlib import Path
from typing import Iterable, List, Optional
from urllib.parse import quote

import requests
from PIL import Image


API_ROOT = "https://www.steamgriddb.com/api/v2"
DEFAULT_EXTENSIONS = [
    ".nes",
    ".sfc",
    ".smc",
    ".gb",
    ".gbc",
    ".gba",
    ".n64",
    ".z64",
    ".v64",
    ".nds",
    ".iso",
    ".cso",
    ".cue",
    ".bin",
    ".chd",
    ".sms",
    ".gen",
    ".md",
    ".pce",
    ".gg",
]


@dataclass
class GameTarget:
    name: str
    explicit_id: Optional[int] = None


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Fetch and resize SteamGridDB grid art for ROMs or a single game."
    )
    parser.add_argument(
        "--rom-dir",
        type=Path,
        default=Path("."),
        help="Directory to scan for ROM files (ignored when --game-name or --game-id is set).",
    )
    parser.add_argument(
        "--output-dir",
        type=Path,
        default=Path("steamgrid_grids"),
        help="Where to place downloaded/resized grid art.",
    )
    parser.add_argument(
        "--width-mm",
        type=float,
        default=70.0,
        help="Target grid width in millimeters (default: 70mm).",
    )
    parser.add_argument(
        "--height-mm",
        type=float,
        default=40.0,
        help="Target grid height in millimeters (default: 57mm).",
    )
    parser.add_argument(
        "--dpi",
        type=int,
        default=300,
        help="DPI used to convert mm to pixels when resizing (default: 300).",
    )
    parser.add_argument(
        "--extensions",
        type=str,
        default=",".join(DEFAULT_EXTENSIONS),
        help="Comma-separated list of ROM file extensions to include.",
    )
    parser.add_argument(
        "--game-name",
        type=str,
        help="Run a one-off lookup by game name (skips directory scan).",
    )
    parser.add_argument(
        "--game-id",
        type=int,
        help="Run a one-off lookup by SteamGridDB game id (skips directory scan).",
    )
    parser.add_argument(
        "--api-key",
        type=str,
        default=os.environ.get("STEAMGRIDDB_KEY"),
        help="SteamGridDB API key (or set STEAMGRIDDB_KEY env var).",
    )
    parser.add_argument(
        "--overwrite",
        action="store_true",
        help="Re-download and overwrite existing grid art in the output directory.",
    )
    parser.add_argument(
        "--save-pdf",
        action="store_true",
        help="Also save a PDF per image at the same physical size (helps some print workflows).",
    )
    return parser.parse_args()


def mm_to_px(mm_value: float, dpi: int) -> int:
    return int(round(mm_value / 25.4 * dpi))


def slugify(name: str) -> str:
    safe = []
    for ch in name.strip():
        if ch.isalnum():
            safe.append(ch.lower())
        elif ch in (" ", "-", "_"):
            safe.append("_")
    slug = "".join(safe).strip("_")
    return slug or "untitled"


def find_rom_names(root: Path, extensions: Iterable[str]) -> List[str]:
    exts = {ext.lower() for ext in extensions}
    names = []
    for path in root.rglob("*"):
        if not path.is_file():
            continue
        if path.suffix.lower() not in exts:
            continue
        names.append(path.stem)
    return sorted(set(names))


def collect_targets(args: argparse.Namespace) -> List[GameTarget]:
    if args.game_name or args.game_id is not None:
        name = args.game_name or f"id-{args.game_id}"
        return [GameTarget(name=name, explicit_id=args.game_id)]

    extensions = [ext if ext.startswith(".") else f".{ext}" for ext in args.extensions.split(",") if ext]
    rom_names = find_rom_names(args.rom_dir, extensions)
    return [GameTarget(name=n) for n in rom_names]


def auth_headers(api_key: str) -> dict:
    return {"Authorization": f"Bearer {api_key}"}


def request_json(session: requests.Session, url: str, api_key: str, **params) -> dict:
    resp = session.get(url, headers=auth_headers(api_key), params=params, timeout=20)
    resp.raise_for_status()
    return resp.json()


def lookup_game_id(session: requests.Session, api_key: str, name: str) -> Optional[int]:
    url = f"{API_ROOT}/search/autocomplete/{quote(name)}"
    try:
        data = request_json(session, url, api_key)
    except requests.HTTPError as exc:
        print(f"[warn] search failed for '{name}': {exc}", file=sys.stderr)
        return None

    results = data.get("data") or []
    if not results:
        print(f"[warn] no results for '{name}'", file=sys.stderr)
        return None

    return results[0].get("id")


def fetch_grid_url(session: requests.Session, api_key: str, game_id: int) -> Optional[str]:
    url = f"{API_ROOT}/grids/game/{game_id}"
    try:
        data = request_json(session, url, api_key, limit=50)
    except requests.HTTPError as exc:
        print(f"[warn] grid lookup failed for game {game_id}: {exc}", file=sys.stderr)
        return None

    grids = data.get("data") or []
    if not grids:
        print(f"[warn] no grids for game {game_id}", file=sys.stderr)
        return None

    return grids[0].get("url")


def download_image(session: requests.Session, url: str) -> Image.Image:
    resp = session.get(url, timeout=30)
    resp.raise_for_status()
    return Image.open(BytesIO(resp.content))


def resize_image(img: Image.Image, width_mm: float, height_mm: float, dpi: int) -> Image.Image:
    width_px = mm_to_px(width_mm, dpi)
    height_px = mm_to_px(height_mm, dpi)
    return img.resize((width_px, height_px), Image.LANCZOS)


def ensure_output_path(base_dir: Path, name: str, game_id: Optional[int]) -> Path:
    slug = slugify(name)
    suffix = f"_{game_id}" if game_id is not None else ""
    return base_dir / f"{slug}{suffix}.png"


def process_target(
    session: requests.Session,
    api_key: str,
    target: GameTarget,
    args: argparse.Namespace,
) -> None:
    game_id = target.explicit_id
    if game_id is None:
        game_id = lookup_game_id(session, api_key, target.name)
        if game_id is None:
            return

    output_path = ensure_output_path(args.output_dir, target.name, game_id)
    if output_path.exists() and not args.overwrite:
        print(f"[skip] {target.name} -> {output_path} (exists)")
        return

    icon_url = fetch_grid_url(session, api_key, game_id)
    if not icon_url:
        return

    try:
        original = download_image(session, icon_url)
    except requests.HTTPError as exc:
        print(f"[warn] download failed for game {game_id}: {exc}", file=sys.stderr)
        return

    resized = resize_image(original, args.width_mm, args.height_mm, args.dpi)
    output_path.parent.mkdir(parents=True, exist_ok=True)
    # Embed DPI metadata so print software preserves the intended physical size.
    resized.save(output_path, dpi=(args.dpi, args.dpi))
    if args.save_pdf:
        pdf_path = output_path.with_suffix(".pdf")
        resized.save(pdf_path, "PDF", resolution=args.dpi)

    print(
        f"[ok] {target.name} (id={game_id}) -> {output_path} "
        f"({resized.width}x{resized.height}px from {original.width}x{original.height}px)"
    )


def main() -> int:
    args = parse_args()
    if not args.api_key:
        print("STEAMGRIDDB_KEY not set and --api-key not provided", file=sys.stderr)
        return 1

    targets = collect_targets(args)
    if not targets:
        print("No ROMs found and no game specified.", file=sys.stderr)
        return 1

    with requests.Session() as session:
        for target in targets:
            process_target(session, args.api_key, target, args)

    return 0


if __name__ == "__main__":
    sys.exit(main())
