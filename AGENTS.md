# Pleat

- Use `$unslop` when writing or editing documentation.
- Before building, changing or reviewing UI, read [DESIGN.md](DESIGN.md).
- Define shared design values in [Style.qml](ui/Style.qml) and shared behaviour in reusable components. Keep widget-specific logic local. Flag duplicated values and behaviour during UI reviews.
- Use `FocusRing` for keyboard focus or bind an existing border to `tones.focusWidth`.
- Keep verification proportional to the change.
- Test each behaviour at the cheapest layer that can catch the regression.
- Extend a related scenario when it saves a desktop launch. Keep tests independent and safe to run in parallel.
- Wait for observable state. Use fixed delays only when timing is part of the behaviour.
- Measure and explain significant increases in CI time.
- Let CI run in the background.
- Run `scripts/verify` before shipping.
- Simulate power and display changes in headless Sway.
