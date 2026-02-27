#!/usr/bin/env python3
"""
JinOnline Auto Resolution Detector & GUI Scaler
================================================
Uses TWO reference files to generate correctly positioned GUI for any resolution:
  - GUI_1024x768.ini.original  (original game layout at 1024x768)
  - GUI 1600x900.ini           (hand-crafted layout at 1600x900)

For each element, the script computes the delta between the two known
layouts, then linearly interpolates/extrapolates for the target resolution.
This ensures every UI element is positioned exactly as the designer intended.

Modes:
  auto_resolution.py              Auto-detect & apply for current screen
  auto_resolution.py 1920 1080    Manual override for specific resolution
  auto_resolution.py --all        Generate GUI files for ALL resolutions

Supported resolutions:
  1024x768, 1360x768, 1600x900, 1920x1080
"""

import ctypes
import os
import re
import sys
import math
import shutil
from datetime import datetime

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
INI_DIR = os.path.join(SCRIPT_DIR, "ini")
SETTINGS_PATH = os.path.join(SCRIPT_DIR, "settings.ini")

# Two reference files for interpolation
REF_LOW_FILE = os.path.join(INI_DIR, "GUI_1024x768.ini.original")
REF_HIGH_FILE = os.path.join(INI_DIR, "GUI 1600x900.ini")
REF_LOW_W, REF_LOW_H = 1024, 768
REF_HIGH_W, REF_HIGH_H = 1600, 900

# The actual file the game loads
GUI_ACTIVE_FILE = os.path.join(INI_DIR, "GUI.ini")

# Supported resolutions (must match DefaultScreen numbering in settings.ini)
SUPPORTED_RESOLUTIONS = {
    1: (1024, 768),
    2: (1360, 768),
    3: (1600, 900),
    4: (1920, 1080),
}

# ---------------------------------------------------------------------------
# Resolution Detection
# ---------------------------------------------------------------------------

def detect_resolution():
    """Detect the primary monitor resolution on Windows."""
    try:
        # Set DPI awareness FIRST so GetSystemMetrics returns real pixels
        try:
            ctypes.windll.shcore.SetProcessDpiAwareness(2)  # Per-monitor DPI aware (Win 8.1+)
        except Exception:
            try:
                ctypes.windll.user32.SetProcessDPIAware()  # Fallback (Win Vista+)
            except Exception:
                pass

        user32 = ctypes.windll.user32
        w = user32.GetSystemMetrics(0)
        h = user32.GetSystemMetrics(1)
        if w > 0 and h > 0:
            return w, h
    except Exception:
        pass

    # Last fallback
    print("[WARN] Could not detect screen resolution, defaulting to 1024x768")
    return 1024, 768


def find_closest_supported(w, h):
    """Find the closest supported resolution by Euclidean distance."""
    best_key = 1
    best_dist = float("inf")
    for key, (sw, sh) in SUPPORTED_RESOLUTIONS.items():
        dist = math.sqrt((w - sw) ** 2 + (h - sh) ** 2)
        if dist < best_dist:
            best_dist = dist
            best_key = key
    return best_key, SUPPORTED_RESOLUTIONS[best_key]


# ---------------------------------------------------------------------------
# GUI INI Scaling via Linear Interpolation
# ---------------------------------------------------------------------------

# Regex to match x=, y=, w=, h= lines (only pure integer values)
RE_XYWH = re.compile(r"^([xywh])=(-?\d+)\s*$")


def read_ini_lines(filepath):
    """Read an INI file, returning list of lines (preserving endings)."""
    try:
        with open(filepath, "r", encoding="gbk", errors="replace") as f:
            return f.readlines()
    except UnicodeDecodeError:
        with open(filepath, "r", encoding="utf-8", errors="replace") as f:
            return f.readlines()


def generate_gui_ini(target_w, target_h, deploy_as_active=True):
    """Generate a GUI ini for the target resolution using linear interpolation.

    For each line:
      - If the line is IDENTICAL in both reference files -> keep unchanged
      - If the line DIFFERS and is an x/w coordinate -> interpolate using width ratio
      - If the line DIFFERS and is a y/h coordinate -> interpolate using height ratio
      - Non-xywh differences (e.g. URL) -> use the high-res version

    Interpolation formula:
      val_target = val_low + (val_high - val_low) * ratio
    where:
      ratio_x = (target_w - 1024) / (1600 - 1024)
      ratio_y = (target_h - 768)  / (900  - 768)

    This gives exact values at both reference points and correct
    interpolation/extrapolation for any other resolution.
    """
    for path in [REF_LOW_FILE, REF_HIGH_FILE]:
        if not os.path.isfile(path):
            print(f"[ERROR] Reference file not found: {path}")
            return None

    output_name = f"GUI_{target_w}x{target_h}.ini"
    output_path = os.path.join(INI_DIR, output_name)

    # Compute interpolation ratios
    width_diff = REF_HIGH_W - REF_LOW_W   # 576
    height_diff = REF_HIGH_H - REF_LOW_H  # 132
    ratio_x = (target_w - REF_LOW_W) / width_diff if width_diff != 0 else 0
    ratio_y = (target_h - REF_LOW_H) / height_diff if height_diff != 0 else 0

    print(f"[INFO] Generating GUI for {target_w}x{target_h}")
    print(f"       Interpolation ratios: X={ratio_x:.4f}, Y={ratio_y:.4f}")
    if ratio_x < 0 or ratio_x > 1 or ratio_y < 0 or ratio_y > 1:
        print(f"       (extrapolating beyond reference files)")

    # Read both reference files
    lines_low = read_ini_lines(REF_LOW_FILE)
    lines_high = read_ini_lines(REF_HIGH_FILE)

    if len(lines_low) != len(lines_high):
        print(f"[WARN] Reference files have different line counts: {len(lines_low)} vs {len(lines_high)}")

    # Backup existing file if present
    if os.path.isfile(output_path):
        backup = output_path + f".bak.{datetime.now().strftime('%Y%m%d_%H%M%S')}"
        shutil.copy2(output_path, backup)
        print(f"[INFO] Backed up existing: {os.path.basename(backup)}")

    result_lines = []
    count_interpolated = 0
    count_unchanged = 0

    for i in range(min(len(lines_low), len(lines_high))):
        line_low = lines_low[i]
        line_high = lines_high[i]
        stripped_low = line_low.rstrip("\r\n")
        stripped_high = line_high.rstrip("\r\n")

        # Determine line ending from the high-res reference
        if line_high.endswith("\r\n"):
            ending = "\r\n"
        elif line_high.endswith("\n"):
            ending = "\n"
        else:
            ending = ""

        # If lines are identical in both references -> keep unchanged
        if stripped_low == stripped_high:
            result_lines.append(stripped_high + ending)
            count_unchanged += 1
            continue

        # Lines differ - check if it's an xywh line
        m_low = RE_XYWH.match(stripped_low)
        m_high = RE_XYWH.match(stripped_high)

        if m_low and m_high and m_low.group(1) == m_high.group(1):
            key = m_low.group(1)
            val_low = int(m_low.group(2))
            val_high = int(m_high.group(2))
            delta = val_high - val_low

            # Choose ratio based on axis
            if key in ("x", "w"):
                ratio = ratio_x
            else:  # y, h
                ratio = ratio_y

            # Linear interpolation: val = low + delta * ratio
            new_val = int(round(val_low + delta * ratio))
            result_lines.append(f"{key}={new_val}" + ending)
            count_interpolated += 1
        else:
            # Non-xywh difference (e.g. URL link) - use the high-res version
            result_lines.append(stripped_high + ending)
            count_interpolated += 1

    # Write output
    try:
        with open(output_path, "w", encoding="gbk", errors="replace") as f:
            f.writelines(result_lines)
    except Exception:
        with open(output_path, "w", encoding="utf-8", errors="replace") as f:
            f.writelines(result_lines)

    print(f"[INFO] Interpolated {count_interpolated} lines, {count_unchanged} unchanged")
    print(f"[INFO] Generated: {output_name}")

    # Deploy as GUI.ini (the file the game actually loads)
    if deploy_as_active:
        if os.path.isfile(GUI_ACTIVE_FILE):
            backup = GUI_ACTIVE_FILE + f".bak.{datetime.now().strftime('%Y%m%d_%H%M%S')}"
            shutil.copy2(GUI_ACTIVE_FILE, backup)
        shutil.copy2(output_path, GUI_ACTIVE_FILE)
        print(f"[INFO] Deployed as GUI.ini (active game file)")

    return output_path


# ---------------------------------------------------------------------------
# Settings.ini Update
# ---------------------------------------------------------------------------

def update_settings(default_screen, target_w, target_h):
    """Update settings.ini with the new resolution settings."""
    if not os.path.isfile(SETTINGS_PATH):
        print(f"[WARN] settings.ini not found at: {SETTINGS_PATH}")
        return

    with open(SETTINGS_PATH, "r", encoding="utf-8", errors="replace") as f:
        content = f.read()

    original = content

    # Update DefaultScreen
    content = re.sub(
        r"^(DefaultScreen\s*=\s*).*$",
        f"\\g<1>{default_screen}",
        content,
        flags=re.MULTILINE,
    )

    # Update ScreenWidth
    content = re.sub(
        r"^(ScreenWidth\s*=\s*).*$",
        f"\\g<1>{target_w}",
        content,
        flags=re.MULTILINE,
    )

    # Update ScreenHeight
    content = re.sub(
        r"^(ScreenHeight\s*=\s*).*$",
        f"\\g<1>{target_h}",
        content,
        flags=re.MULTILINE,
    )

    if content != original:
        # Backup
        backup = SETTINGS_PATH + f".bak.{datetime.now().strftime('%Y%m%d_%H%M%S')}"
        shutil.copy2(SETTINGS_PATH, backup)
        with open(SETTINGS_PATH, "w", encoding="utf-8") as f:
            f.write(content)
        print(f"[INFO] Updated settings.ini:")
        print(f"         DefaultScreen = {default_screen}")
        print(f"         ScreenWidth   = {target_w}")
        print(f"         ScreenHeight  = {target_h}")
    else:
        print(f"[INFO] settings.ini already up to date.")


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

def generate_all():
    """Generate GUI ini files for ALL supported resolutions."""
    print(f"[INFO] Generating GUI files for all {len(SUPPORTED_RESOLUTIONS)} resolutions")
    print(f"[INFO] Reference files:")
    print(f"         Low:  {os.path.basename(REF_LOW_FILE)} ({REF_LOW_W}x{REF_LOW_H})")
    print(f"         High: {os.path.basename(REF_HIGH_FILE)} ({REF_HIGH_W}x{REF_HIGH_H})\n")

    for screen_id, (tw, th) in sorted(SUPPORTED_RESOLUTIONS.items()):
        print(f"--- Resolution {screen_id}: {tw}x{th} ---")
        result = generate_gui_ini(tw, th, deploy_as_active=False)
        if result is None:
            print(f"[ERROR] Failed to generate for {tw}x{th}")
        print()


def main():
    print("=" * 60)
    print("  JinOnline Auto Resolution Configurator")
    print(f"  References: {REF_LOW_W}x{REF_LOW_H} + {REF_HIGH_W}x{REF_HIGH_H}")
    print("=" * 60)

    # --all mode: generate for all resolutions
    if len(sys.argv) == 2 and sys.argv[1] == "--all":
        print()
        generate_all()

        # Auto-detect and set settings.ini to current screen
        detected_w, detected_h = detect_resolution()
        screen_id, (target_w, target_h) = find_closest_supported(detected_w, detected_h)
        print(f"[INFO] Detected screen: {detected_w}x{detected_h} -> using {target_w}x{target_h}")
        update_settings(screen_id, target_w, target_h)

        # Deploy the active resolution's file as GUI.ini
        active_file = os.path.join(INI_DIR, f"GUI_{target_w}x{target_h}.ini")
        if os.path.isfile(active_file):
            if os.path.isfile(GUI_ACTIVE_FILE):
                backup = GUI_ACTIVE_FILE + f".bak.{datetime.now().strftime('%Y%m%d_%H%M%S')}"
                shutil.copy2(GUI_ACTIVE_FILE, backup)
            shutil.copy2(active_file, GUI_ACTIVE_FILE)
            print(f"[INFO] Deployed GUI_{target_w}x{target_h}.ini as GUI.ini")

        print()
        print("=" * 60)
        print(f"  Generated ALL resolutions. Active: {target_w}x{target_h}")
        print("=" * 60)
        return

    # Determine target resolution
    if len(sys.argv) == 3:
        try:
            manual_w = int(sys.argv[1])
            manual_h = int(sys.argv[2])
            print(f"\n[INFO] Manual resolution override: {manual_w}x{manual_h}")
            detected_w, detected_h = manual_w, manual_h
        except ValueError:
            print("[ERROR] Invalid arguments. Usage: python auto_resolution.py [width height | --all]")
            sys.exit(1)
    else:
        detected_w, detected_h = detect_resolution()
        print(f"\n[INFO] Detected screen resolution: {detected_w}x{detected_h}")

    # Map to closest supported resolution
    screen_id, (target_w, target_h) = find_closest_supported(detected_w, detected_h)

    if (detected_w, detected_h) != (target_w, target_h):
        print(f"[INFO] Mapped to nearest supported: {target_w}x{target_h} (DefaultScreen={screen_id})")
    else:
        print(f"[INFO] Exact match found: {target_w}x{target_h} (DefaultScreen={screen_id})")

    # Generate scaled GUI ini
    print()
    result = generate_gui_ini(target_w, target_h)
    if result is None:
        print("[ERROR] Failed to generate GUI ini file.")
        sys.exit(1)

    # Update settings.ini
    print()
    update_settings(screen_id, target_w, target_h)

    print()
    print("=" * 60)
    print(f"  Configuration complete! Resolution: {target_w}x{target_h}")
    print("=" * 60)


if __name__ == "__main__":
    main()
