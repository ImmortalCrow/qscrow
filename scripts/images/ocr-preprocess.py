#!/usr/bin/env python3
"""Outline-aware subtitle & dark-mode OCR image preprocessor for Tesseract.
Improves OCR accuracy on white-text-with-dark-outline game/anime subtitles
and dark-background UI screenshots without requiring OpenCV.
"""

import sys


def preprocess(src_path: str, dst_path: str) -> bool:
    try:
        from PIL import Image, ImageOps, ImageFilter, ImageEnhance
        import numpy as np
    except Exception:
        return False

    img = Image.open(src_path).convert("RGB")
    w, h = img.size

    # Upscale small crops so Tesseract gets >= 30px glyph height
    if min(w, h) < 220:
        scale = 3 if min(w, h) < 80 else 2
        img = img.resize((w * scale, h * scale), Image.Resampling.LANCZOS)

    arr = np.asarray(img, dtype=np.float32)
    lum = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]

    # Detect outlined bright subtitles on noisy/dark video frames:
    # bright low-saturation text pixels adjacent to dark stroke pixels
    sat = (arr.max(axis=2) - arr.min(axis=2)) / (arr.max(axis=2) + 1e-5)
    bright_neutral = (lum > 195.0) & (sat < 0.28)
    dark_pixels = lum < 65.0

    # Check if a bright outlined subtitle is present (small bright region next to dark border)
    bright_ratio = float(bright_neutral.mean())
    dark_ratio = float(dark_pixels.mean())

    if 0.008 <= bright_ratio <= 0.32 and dark_ratio >= 0.05:
        # Dilate dark mask by 2px using a cheap slice shift to verify outline adjacency
        p = np.pad(dark_pixels, 2, mode="constant", constant_values=False)
        near_dark = (
            p[0:-4, 2:-2] | p[4:, 2:-2] | p[2:-2, 0:-4] | p[2:-2, 4:]
            | p[1:-3, 1:-3] | p[1:-3, 3:-1] | p[3:-1, 1:-3] | p[3:-1, 3:-1]
        )
        outlined = bright_neutral & near_dark
        if float(outlined.mean()) / max(bright_ratio, 1e-6) > 0.22:
            # Clean black-text-on-white mask ideal for Tesseract
            mask = np.where(bright_neutral, 0, 255).astype(np.uint8)
            out = Image.fromarray(mask, mode="L")
            out = ImageOps.expand(out, border=16, fill=255)
            out.save(dst_path)
            return True

    # Standard dark-mode / normal text enhancement
    gray = img.convert("L")
    if float(lum.mean()) < 115.0:
        gray = ImageOps.invert(gray)
    gray = ImageOps.autocontrast(gray, cutoff=1)
    gray = ImageEnhance.Sharpness(gray).enhance(1.6)
    gray = ImageOps.expand(gray, border=16, fill=255)
    gray.save(dst_path)
    return True


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(1)
    ok = preprocess(sys.argv[1], sys.argv[2])
    sys.exit(0 if ok else 1)
