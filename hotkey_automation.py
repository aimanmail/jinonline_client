"""
Skill Hotkey Automation
=======================
Press Numpad1-4 to send F1-F4 skill keys.
Uses Windows API directly — no packages needed, no admin needed.

Hotkeys:
  Numpad1 -> F1 (Skill 1)
  Numpad2 -> F2 (Skill 2)
  Numpad3 -> F3 (Skill 3)
  Numpad4 -> F4 (Skill 4)
  Home    -> Toggle auto-cycle (F1>F2>F3>F4 repeat)
  End     -> Exit
"""

import ctypes
import time
import threading

user32 = ctypes.windll.user32

# ========== KEY FUNCTIONS ==========
def press_key(vk):
    """Press and release a key using keybd_event (works with games)."""
    scan = user32.MapVirtualKeyW(vk, 0)
    user32.keybd_event(vk, scan, 0, 0)          # key down
    time.sleep(0.05)
    user32.keybd_event(vk, scan, 0x0002, 0)     # key up

def is_key_pressed(vk):
    """Check if key was just pressed (single-shot detection)."""
    return (user32.GetAsyncKeyState(vk) & 0x0001) != 0

# ========== VIRTUAL KEY CODES ==========
VK_F1     = 0x70
VK_F2     = 0x71
VK_F3     = 0x72
VK_F4     = 0x73
VK_NUM1   = 0x61  # Numpad 1
VK_NUM2   = 0x62  # Numpad 2
VK_NUM3   = 0x63  # Numpad 3
VK_NUM4   = 0x64  # Numpad 4
VK_HOME   = 0x24
VK_END    = 0x23

# ========== CONFIGURATION ==========
# Map: trigger key -> skill key to send
HOTKEY_TO_SKILL = {
    VK_NUM1: VK_F1,   # Numpad1 -> F1
    VK_NUM2: VK_F2,   # Numpad2 -> F2
    VK_NUM3: VK_F3,   # Numpad3 -> F3
    VK_NUM4: VK_F4,   # Numpad4 -> F4
}

SKILL_NAMES = {VK_F1: "F1", VK_F2: "F2", VK_F3: "F3", VK_F4: "F4"}
AUTO_CYCLE_DELAY = 0.4  # Seconds between skills in auto-cycle
POLL_INTERVAL = 0.03    # How often to check for key presses

# ========== STATE ==========
auto_running = False
auto_thread = None
stop_event = threading.Event()

# ========== FUNCTIONS ==========
def send_skill(vk_skill):
    """Send a skill keypress and print feedback."""
    name = SKILL_NAMES.get(vk_skill, f"0x{vk_skill:02X}")
    press_key(vk_skill)
    print(f"  -> Sent {name}")

def auto_cycle_loop():
    """Cycle F1>F2>F3>F4 continuously."""
    skills = [VK_F1, VK_F2, VK_F3, VK_F4]
    print("[Auto-Cycle] ON  (F1 > F2 > F3 > F4 > repeat)")
    while not stop_event.is_set():
        for vk in skills:
            if stop_event.is_set():
                break
            send_skill(vk)
            stop_event.wait(AUTO_CYCLE_DELAY)
    print("[Auto-Cycle] OFF")

def toggle_auto():
    """Toggle auto-cycle on/off."""
    global auto_running, auto_thread
    if auto_running:
        auto_running = False
        stop_event.set()
        if auto_thread:
            auto_thread.join(timeout=2)
    else:
        auto_running = True
        stop_event.clear()
        auto_thread = threading.Thread(target=auto_cycle_loop, daemon=True)
        auto_thread.start()

# ========== MAIN ==========
def main():
    print("=" * 40)
    print("  Skill Hotkey Automation")
    print("=" * 40)
    print()
    print("  Numpad1  ->  F1 (Skill 1)")
    print("  Numpad2  ->  F2 (Skill 2)")
    print("  Numpad3  ->  F3 (Skill 3)")
    print("  Numpad4  ->  F4 (Skill 4)")
    print("  Home     ->  Toggle Auto-Cycle")
    print("  End      ->  Exit")
    print()
    print("Running... press End to quit.")
    print()

    while True:
        # Check skill hotkeys
        if not auto_running:
            for trigger_vk, skill_vk in HOTKEY_TO_SKILL.items():
                if is_key_pressed(trigger_vk):
                    send_skill(skill_vk)

        # Toggle auto-cycle
        if is_key_pressed(VK_HOME):
            toggle_auto()

        # Exit
        if is_key_pressed(VK_END):
            if auto_running:
                auto_running = False
                stop_event.set()
            print("\nExiting. Goodbye!")
            break

        time.sleep(POLL_INTERVAL)

if __name__ == "__main__":
    main()