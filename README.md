# JinOnline Client Updater

Auto-updater for JinOnline game client. Players run `UpdateClient.bat` to pull the latest patches from GitHub Releases.

## For Players

1. Download the base game client from your GM
2. Place `UpdateClient.bat` and `UpdateClient.ps1` in the game folder
3. Double-click **UpdateClient.bat**
4. Choose **[1] Check GitHub for new updates**
5. Done! The updater only changes files that are different.

### Requirements
- Windows 7 / 8 / 10 / 11
- PowerShell 3.0+ (Windows 7 users: install [WMF 5.1](https://aka.ms/wmf5download))
- .NET Framework 4.5+

## For GM (Creating Releases)

### How to publish a patch

1. Collect only the **changed files** (keep folder structure)
2. ZIP them → e.g. `patch_v1115.zip`
3. Go to [Releases → New Release](https://github.com/aimanmail/jinonline_client/releases/new)
4. Tag: `v1115` (must be numeric after `v`)
5. Title: describe what changed
6. Attach the ZIP file
7. Publish

The updater checks release tags against `client_version.txt` and applies all newer releases in order.

### Example release tags
| Current | Release Tag | What happens |
|---------|------------|--------------|
| v1114   | `v1115`    | Downloads & applies v1115 |
| v1114   | `v1115`, `v1116` | Applies v1115 first, then v1116 |
| v1116   | `v1115`, `v1116` | Already up to date, skipped |

### ZIP structure example
```
patch_v1115.zip
├── ini/
│   └── 3dobj.ini          ← updated config
├── c3/
│   └── monster/
│       └── newboss.c3     ← new monster model
└── soul.exe               ← updated game exe
```

## Features
- **Smart update** — skips files that haven't changed (SHA256 compare)
- **Backup & rollback** — auto-backs up replaced files
- **Patch history** — tracks all applied patches
- **Retry** — auto-retries failed downloads
- **Manual URL** — also supports Google Drive / direct HTTP links

## Files in this repo
| File | Purpose |
|------|---------|
| `UpdateClient.ps1` | Main updater script (PowerShell) |
| `UpdateClient.bat` | Easy double-click launcher |
| `client_version.txt` | Current client version number |
| `verify.txt` | SHA256 hash of last patch |
| `settings.ini` | Game client settings |
| `patches_template.json` | Reference for GM |
| `auto_resolution.py` | Auto screen resolution tool |
| `AutoResolution.ps1` | Resolution script (PowerShell) |
| `AutoResolution.bat` | Resolution launcher |
| `JinToolkit.ps1` | GM toolkit script |
| `JinToolkit.bat` | Toolkit launcher |
| `hotkey_automation.py` | Hotkey automation tool |
