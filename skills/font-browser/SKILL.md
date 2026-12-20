---
name: font-browser
description: Browse multi-warehouse fonts (Installed, Google Fonts, Nerd Fonts, Fontshare), generate self-hosted install guides, and interact with Vibrato via protorpc.
---

# Font Browser CLI

Prefer the headless `--json` CLI over scraping GUIs:

```powershell
FontBrowser warehouses --json
FontBrowser installed --json
FontBrowser search <query> --json
FontBrowser guide "<font-family>" [project-path] --json
FontBrowser --self-test
FontBrowser --version
```

IPC contract: `proto/font_browser.proto` over `pipe://devcentr-vibrato-fonts` (Windows) or `unix:///tmp/devcentr-vibrato-fonts.sock` (POSIX).
