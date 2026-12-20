# Agents Guide — `dev-centr/font-browser`

- Standalone D (`ldc2` + `dub`) desktop app on `dew` (GPU Vello DX12) + `dui` + `tgc` + `protorpc`.
- Protobuf contract lives in `proto/font_browser.proto` and must stay field-number compatible with `source/font_browser/rpc.d` and Vibrato's `app/src/modules/appearance/font_rpc_bridge.d`.
- Always use `dub build --config=windowed --compiler=ldc2 --build=release` for desktop binaries (`SUBSYSTEM:WINDOWS`, no console flash).
- See `skills/font-browser/SKILL.md` for CLI usage.
