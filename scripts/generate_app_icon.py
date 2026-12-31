#!/usr/bin/env python3
"""Generate a clean 1024x1024 PNG app icon for Deal Radar using Python stdlib only."""

from __future__ import annotations

import math
import struct
import zlib
from pathlib import Path

SIZE = 1024
OUTPUT = (
    Path(__file__).resolve().parent.parent
    / "DealRadar"
    / "Resources"
    / "Assets.xcassets"
    / "AppIcon.appiconset"
    / "AppIcon.png"
)


def png_chunk(chunk_type: bytes, data: bytes) -> bytes:
    crc = zlib.crc32(chunk_type + data) & 0xFFFFFFFF
    return struct.pack(">I", len(data)) + chunk_type + data + struct.pack(">I", crc)


def render_pixels() -> bytes:
    cx = SIZE * 0.5
    cy = SIZE * 0.5
    rows = bytearray()

    for y in range(SIZE):
        rows.append(0)  # filter byte: None
        ny = y / (SIZE - 1)
        for x in range(SIZE):
            nx = x / (SIZE - 1)

            # Deep navy to indigo-blue diagonal gradient
            t = 0.55 * nx + 0.45 * ny
            r = int(14 + 34 * t)
            g = int(28 + 68 * t)
            b = int(78 + 135 * t)

            dx = x - cx
            dy = y - cy
            dist = math.hypot(dx, dy)

            # Subtle concentric radar rings
            for radius in (190.0, 295.0, 400.0):
                ring_d = abs(dist - radius)
                if ring_d < 7.0:
                    alpha = (1.0 - ring_d / 7.0) * 0.34
                    r = int(r * (1 - alpha) + 120 * alpha)
                    g = int(g * (1 - alpha) + 215 * alpha)
                    b = int(b * (1 - alpha) + 255 * alpha)

            # Radar sweep wedge (upper-right quadrant)
            angle = math.atan2(dy, dx)
            if -1.25 <= angle <= -0.15 and dist <= 400.0:
                sweep_a = ((angle + 1.25) / 1.1) * 0.22 * (1.0 - dist / 460.0)
                r = int(r * (1 - sweep_a) + 75 * sweep_a)
                g = int(g * (1 - sweep_a) + 210 * sweep_a)
                b = int(b * (1 - sweep_a) + 255 * sweep_a)

            # Rounded card silhouette in center
            card_hw, card_hh, corner = 240.0, 152.0, 34.0
            qx = max(abs(dx) - (card_hw - corner), 0.0)
            qy = max(abs(dy) - (card_hh - corner), 0.0)
            card_sdf = math.hypot(qx, qy) - corner
            if card_sdf < 1.5:
                alpha = 1.0 if card_sdf < -1.0 else max(0.0, (1.5 - card_sdf) / 2.5)
                # Crisp white card with slight warm bottom sheen
                ct = (dy + card_hh) / (2.0 * card_hh)
                cr = int(252 - 18 * ct)
                cg = int(253 - 14 * ct)
                cb = int(255 - 4 * ct)
                # Gold chip stripe on left of card
                if -185.0 <= dx <= -105.0 and -36.0 <= dy <= 34.0:
                    chip_qx = max(abs(dx + 145.0) - 28.0, 0.0)
                    chip_qy = max(abs(dy + 1.0) - 23.0, 0.0)
                    if math.hypot(chip_qx, chip_qy) <= 12.0:
                        cr, cg, cb = 242, 188, 66
                # Subtle accent bar across top
                if -112.0 <= dy <= -82.0:
                    cr, cg, cb = 222, 62, 75

                r = int(r * (1 - alpha) + cr * alpha)
                g = int(g * (1 - alpha) + cg * alpha)
                b = int(b * (1 - alpha) + cb * alpha)

            # Ping dot at upper-right intersection
            ping_d = math.hypot(dx - 235.0, dy + 178.0)
            if ping_d < 34.0:
                if ping_d < 20.0:
                    r, g, b = 255, 92, 92
                else:
                    glow = (1.0 - (ping_d - 20.0) / 14.0) * 0.65
                    r = int(r * (1 - glow) + 255 * glow)
                    g = int(g * (1 - glow) + 120 * glow)
                    b = int(b * (1 - glow) + 120 * glow)

            rows.extend((r, g, b))

    return bytes(rows)


def main() -> None:
    raw = render_pixels()
    ihdr = struct.pack(">IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0)
    idat = zlib.compress(raw, level=9)
    png = b"\x89PNG\r\n\x1a\n" + png_chunk(b"IHDR", ihdr) + png_chunk(b"IDAT", idat) + png_chunk(b"IEND", b"")
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_bytes(png)
    print(f"Wrote {OUTPUT} ({len(png)} bytes)")


if __name__ == "__main__":
    main()
