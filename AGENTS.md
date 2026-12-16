# Pleat

- Use `$unslop` when writing or editing documentation.
- Before building, changing or reviewing UI, read [DESIGN.md](DESIGN.md).
- Define shared design values in [Style.qml](ui/Style.qml) and shared behaviour in reusable components. Keep widget-specific logic local. Flag duplicated values and behaviour during UI reviews.
- Use `FocusRing` for keyboard focus or bind an existing border to `tones.focusWidth`.
- Keep verification proportional to the change.
- Let CI run in the background.
- Run `scripts/verify` before shipping.
- Simulate power and display changes in headless Sway.
