# Pleat

Pleat is a status bar for Hyprland. A **layout** describes how the bar looks and which controls it offers.

## Language

**Island** is a group of items that share a position and shape on the bar.

**Widget** is a named control or indicator. Its **definition** supplies its default appearance and behaviour.

**Definition** is a widget author's description of a **widget**, independent of where a user places it.

**Layout** is a user's arrangement of **islands**, including overrides for individual **widgets**.

**Provider** is the part of a **widget** that reads live data and handles actions.

**Panel** is the expanded view of a **widget**. The icon and the panel share one **provider**.

**Snapshot** is the result of checking a **layout**. It records the files to watch and either the resolved settings or the reason the check failed.

**Revision** counts changes the running bar accepts. A failed edit keeps the last working **layout** and its revision.
