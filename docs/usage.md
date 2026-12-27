# Use the bar

Click a widget to open its panel.

To close a panel, click the highlighted icon again or press Escape while
the panel has focus. Most panels also have a close button. On Hyprland
you can click outside the panel.

- **Desktop** · [Workspaces](#workspaces) · [Quick Access](#quick-access) · [System tray](#system-tray) · [Start and stop Pleat](#start-and-stop-pleat)
- **Time** · [Clock and calendar](#clock-and-calendar) · [Timer and stopwatch](#timer-and-stopwatch) · [World clock](#world-clock) · [Weather](#weather)
- **Devices** · [Audio](#audio) · [Bluetooth](#bluetooth) · [Network](#network) · [Night Light](#night-light)
- **Usage** · [Resources](#resource-monitors) · [Battery and power](#battery-and-power-profiles) · [Codex](#codex-usage)

## Workspaces

Click a marker or scroll over the strip to switch workspaces. Scrolling
stops at the ends. The accent marks your current workspace. Dim markers
are empty. An orange dot means a window needs attention.

Hover over an occupied workspace for a moment to see its windows. Move
across the strip to compare workspaces, then click a window title to
focus it. Scroll inside the preview to see more than five windows.

[Configure the strip](configuration.md#workspaces) to change the markers,
show fewer workspaces or turn off previews.

## Quick Access

Add `quick-access` to an island, for example `widgets: [quick-access, audio, battery]`.
Right-click the sliders or use **Keep awake** in the panel. The coffee cup
means Pleat is asking Wayland to prevent idle while the bar is running.

Open **Screenshots** or **Videos** to browse the newest files first.
Right-click a thumbnail to copy a screenshot as an image or a video as
a file. You can also press Ctrl+C or select **Copy** in the preview.
Copying requires `wl-clipboard`.

In the preview, **Open** launches your usual app. The folder icon beside
the close button opens the containing folder in your file manager.
Escape goes back one page.

Pleat uses `ffmpeg` for video thumbnails. Press **Play** to
start inline playback, which needs Qt Multimedia with a video backend
(`qt6-multimedia-ffmpeg` on Arch) and a hardware-capable Qt scene graph.

Pleat checks `OMASNAP_SCREENSHOT_DIR` first, then `OMARCHY_SCREENSHOT_DIR`.
If neither is set, it looks for files starting with `screenshot` in Pictures
and images in its `Screenshots` and `screenshots` folders. Videos come from
`OMARCHY_SCREENRECORD_DIR` or Videos. Pleat respects `XDG_PICTURES_DIR` and
`XDG_VIDEOS_DIR` when set. Reopen the panel to refresh the galleries.

On Omarchy, choosing a theme applies it immediately. **Wallpaper** shows
the current theme’s backgrounds and your additions in
`~/.config/omarchy/backgrounds/<theme>/`. Browse with the arrows or
thumbnails, then click **Set wallpaper**.

## System tray

Add `tray` to an island's widget list, for example `widgets: [tray, audio, battery]`.
The tray appears when an app registers a status icon. Click the grid to
see all tray apps. If a name is cut off, hover over it to see the full name.
Hover over a pinned icon in the bar to see its name and status.

Click an app to open it. Some apps open a menu instead. Middle-click
runs the app's secondary action if it has one.

The menu stays open while you change settings or skip tracks. After a
menu action, the tray closes when a window takes focus or the app quits.

Right-click an app and click the pin in the top right of its menu to
keep its icon beside the grid while it runs. The pin fills in and the
menu stays open. Click the pin again to unpin the app. Pleat remembers
pins across restarts. If you configure a custom tray popup, click the grid
to open it. Right-click a pinned icon to open the app's own menu.

A dot on the grid means an unpinned app needs attention. Pinned apps
show the dot on their own icons. With the grid focused, use the arrow
keys to move between apps, Enter to open one and Shift+F10 for its menu.
Escape goes back one level or closes the grid.

## Clock and calendar

Hover over the time to see the date. Right-click the time in the bar
or in the Clock panel to switch between 12-hour and 24-hour time.

In the default layout, click the clock to open Calendar. Click the globe
to change that clock's time zone. In the Clock panel, choose **Time zone**.
Search for a city or select **Automatic** to follow the system time zone.
Pleat saves these choices per clock.

Scroll over the dates or click the arrows to change months. Click the
selected date above the month to copy it, including the year by default.
Hover over the date or tab to it to reveal the copy icon.
When you select another day, a dot marks today's date and **Today**
appears to take you back.
The date grid has focus when Calendar opens. Use Left and Right to move
by day, Up and Down to move by week, Page Up and Page Down to change
months and Home to return to today.

## Timer and stopwatch

[Add the widgets](configuration.md#clock-and-time-tools) to see a countdown
or elapsed time in the bar. Click a timer field to edit it or choose a
preset. Click **Start**. You can pause, resume or add a minute while
the timer runs. **Cancel** clears the countdown.

Start the stopwatch and click **Lap** to record a split. The first time
in each row is the lap duration. The second is the total elapsed time.
After two laps, Pleat highlights the fastest split. Pause the stopwatch
to reset it.

Both keep counting with their panels closed and restore their state when
Pleat restarts. If a timer expires while Pleat is stopped, the notification
arrives the next time Pleat loads that timer.

## World clock

[Add `world-clock` to your layout](configuration.md#clock-and-time-tools)
or [preview the clock and time tools](configuration.md#preview-a-layout).
Click the globe in the bar to open the city list.

![The same moment in the city list and on the globe. It's 18:42 in Johannesburg and already tomorrow in Tokyo.](images/world-clock.webp)

Choose **Add city** and search by city, country, time zone or UTC offset
such as `UTC+05:45`. Press Enter when only one result matches. World clock
uses the bar clock's 12-hour or 24-hour format.

Your system time zone starts at the top. Hover over a city or tab to it
and choose the house to compare times against that city instead. Home
and your system zone stay pinned. Drag the other city names to reorder
them, or focus a timeline and press Ctrl+Up or Ctrl+Down. Choose × to
remove a city. **Undo** stays available for five seconds.

The warm part of each line shows daylight. Hover over it for estimated
sunrise and sunset. Drag anywhere on a line to preview that time across
all cities. Left and Right move by 15 minutes, or by an hour with Shift.
Choose **Now** or press Escape to return to live time.

Open the globe in the header to explore the same instant. Drag to rotate
it or use the arrow keys. Click a dot or choose **Jump to city** to
select a location, then **Add city** to keep it.

The globe works offline. It uses [Natural Earth land data](https://www.naturalearthdata.com/downloads/110m-physical-vectors/110m-land/)
and [NOAA's solar equations](https://gml.noaa.gov/grad/solcalc/solareqns.PDF).
Locations come from the system time zone database. Zones without
coordinates, such as UTC, have no daylight estimate or map pin.

## Codex usage

Add `ai-usage` to an island, for example `widgets: [ai-usage, battery]`.
The bar shows the lowest percentage left across the quota windows
Codex last reported. The icon turns amber at 10% left and red when the
quota runs out. A dash means no current reading is available.

Click the Codex icon to see the last seven days in local time. Click a
day or use Left and Right to see which models you used, how many turns
each handled and how many tokens they consumed. **Cached** is the share
of input tokens read from cache. Escape collapses the summary. The quota
and reset times always refer to the latest reading.

Pleat checks local Codex sessions and archived sessions every 30 seconds
under `$CODEX_HOME` (default `~/.codex`). Totals include local agent
sessions. A turn that uses tokens on two days counts once on each day.
Work on other machines can affect your quota without appearing in the
chart. Pleat doesn't sign in or send your session data anywhere.

When you restart Pleat during the same login, it can reuse daily totals
and quota windows from unchanged logs. The private cache at
`$XDG_RUNTIME_DIR/pleat-ai-usage-v1.json` contains no messages.

## Weather

Click the weather icon, then **Choose city**. Type a city name and
select a result, or press Down and Enter. To switch cities, click the
city name at the top of the forecast. You can pick a recent city or
return to your [configured location](configuration.md#weather).
Press Escape to go back without changing cities.

The bar shows the temperature in °C and current conditions. Click the
temperature to open **Hourly**. The line shows temperature and the
bars show the chance of precipitation. Move across the chart or focus
it and press Left or Right to check a time. Times use the forecast
location's time zone.

Choose **Week** to compare the daily lows and highs. Select a day to
see its hourly forecast. Pleat keeps the same hour selected when
available. If an update fails, the panel keeps the last forecast and
offers **Retry**.

If you enable rain notices, click **Rain likely soon** under the clock
to jump to the hour covering the forecast rain. You can also check
the forecast from the weather button while music or a timer is running.

## Audio

Scroll over the speaker to change the volume or right-click to mute.
Open Audio to adjust the output or microphone. Drag a meter to change
the level, click a channel icon to mute it or click a device name to
switch devices. If PipeWire keeps the previous device, Pleat shows
**Change failed** beside the channel and restores the device name.

## Bluetooth

Click Bluetooth to switch the radio on or off and manage devices.

### Connect a Bluetooth device

Choose **Connect** beside a paired device or click its name to see details.
With four or more devices, use the search icon to filter the list. Connected
devices show their battery level when available. The battery icon turns
amber at 20% and red at 10%.

Choose **Pair new device** to scan for up to 20 seconds. New results
appear at the end of the list. Choose **Stop**, open a device or leave
the panel to end the scan. Click a device or press Enter on a single
search result, then choose **Pair**. Choose **Connect** if the device
doesn't connect automatically.

**Before pairing a device that needs a PIN or passkey**, make an interactive
Bluetooth agent the default. Omarchy's background `NoInputNoOutput` agent
cannot display a code or ask you to enter or confirm one. Pleat relies on
the default agent for those prompts.

### Manage a paired device

Click the pencil to rename the device on this computer. Press Enter to
save or Escape to cancel. You can copy the Bluetooth address and change
the **Trusted** switch independently of the connection. **Disconnect**
keeps the pairing. To remove it, choose **Forget…** and confirm.

If a connected headset offers both audio profiles, choose **Music** for
stereo playback or **Headset + mic** to use its microphone. Switching
profiles can briefly interrupt audio.

### Restore a missing adapter

On Omarchy with one adapter, Pleat uses `omarchy-bluetooth-power` to
remember the setting across reboots. The switch can bring the adapter
back if turning it off removes it from BlueZ. With multiple adapters or
without the helper, Pleat changes only the displayed adapter via BlueZ.

If a saved block hides the radio at login, open Bluetooth. When rfkill
reports a single software-blocked Bluetooth switch, turn on Bluetooth
to unblock just that switch. Clear any hardware block first.

## Network

Open Network to toggle Wi-Fi or switch networks. Select the connected
network to see live download and upload rates, copy the IPv4 address
or gateway, or disconnect. Pleat samples traffic once a second while
these details are open. Link speed is the Wi-Fi transmit rate.

**Saved** lists Wi-Fi profiles even when they are out of range. Choose a
profile to connect or select **Forget…** and confirm. Forgetting the
active profile also disconnects it. The gear opens network settings.

Plug in an Ethernet cable to see its controls. Pleat refreshes local
IPv4 addresses every three seconds while the panel is open.

### Join a Wi-Fi network

**Nearby** shows saved networks first. New results appear at the end so
the rows stay in place while you browse. Use the refresh button to scan
again or the search button to filter the current list. Press Enter on a
single result or select a row to review it, then choose **Connect**.

Open and saved networks use NetworkManager directly. For new WPA/WPA2
Personal and WPA3-SAE networks, enter the password in the masked field.
Pleat passes it to NetworkManager. Set up hidden and enterprise networks
in NetworkManager first.

Pleat shows one adapter of each type, preferring connected adapters.
When both are connected, the bar shows Ethernet. A connected link does
not guarantee internet access.

## Resource monitors

Click the dials on the bar, then choose CPU, RAM or GPU. **Details** shows
the load on each CPU thread, a memory breakdown or the available GPU sensors.
The thermometer turns orange at 80 °C. In the RAM bar, the solid section
shows memory in use and the lighter tint shows reclaimable memory.
On Intel i915, **Estimated activity** measures the time the GPU spends
outside its RC6 sleep state. A dash means a reading is unavailable.

Open **History** to compare the last minute or five minutes of readings.
Drag across the charts to pause at a particular time. Choose **Resume**
to follow new readings. Pleat keeps this history in memory until it exits.

**Apps** lists the top three apps for the selected resource. Expand the
list to see up to ten. Pleat groups processes by name. It takes an initial
reading for each dial when the panel opens, refreshes the lists while
**Apps** is visible and discards them when the panel closes. GPU rankings
require per-process engine times from the driver.

Open the gear and choose **Solo** to give a resource its own percentage
on the bar. Choose **Group** for two or more resources to share dials.
**Hide** removes a resource from the bar. Pleat remembers these choices.
To put monitors in different islands, [edit the layout](configuration.md#resource-monitors).

Choose **Open btop** or right-click the widget to launch btop in a
terminal. You can turn off the right-click shortcut in the gear menu.

## Battery and power profiles

While the battery drains, the icon and percentage turn amber at 20%.
At 10% they turn red and an exclamation mark appears inside the battery.
Pleat sends a notification at 10% and again at 5%, with the estimated
time left when available. Charging clears the warnings.

Click Battery to see the current charge and power flow in watts. Pleat
uses UPower's time estimate when available. Otherwise it estimates time
to full or empty from the remaining energy and power in watts.

Choose **Show details** to check energy, battery health and charge cycles.
When UPower supports battery history, choose **6h**, **24h** or **7d**.
The graph opens on **24h** unless only the week has enough readings.
Shaded bands mark charging periods. Hover over the graph or focus it
and use the arrow keys to read the percentage at a specific time.

Choose a power profile in Battery. The list comes from `powerprofilesctl`.
Omarchy remembers separate choices for AC and battery. Elsewhere Pleat
calls `powerprofilesctl set`. Battery readings work without profiles.

## Night Light

Click Night Light to open the panel or right-click to toggle it. Scroll up
for warmer light and down for cooler light. Pleat remembers the last
temperature you used and restores it when you turn Night Light back on.

Expand **Schedule** and choose **Daily** to turn Night Light on at 20:00
and off at 07:00. Use the minus and plus buttons to change either time
in 15-minute steps. A manual change lasts until the next scheduled start
or end. Choose **Off** to stop scheduling and keep the current setting.

Use the pause button beside the switch to turn Night Light off for
30 minutes or an hour. Turn it back on to end a pause early. If the
scheduled end comes first, Night Light stays off.

Pleat runs the schedule while the widget is loaded and checks it again
at startup. It leaves your Hyprsunset configuration alone. See the
[installation guide](installation.md#outside-omarchy) for other desktops.

## Start and stop Pleat

Use the [copy you launched](installation.md#which-copy-am-i-running).
For a portable copy or checkout, run `./pleat` from its directory.

| Command | Effect |
| --- | --- |
| `pleat start` | Start the bar in the background. |
| `pleat` | Run in the foreground to see logs. Press Ctrl+C to quit. |
| `pleat status` | Show the active file, accepted revision and last error. |
| `pleat status --json` | Inspect individual widgets, failed activities and the open panel. |
| `pleat reload` | Check the active file again. |
| `pleat stop` | Stop this copy of the bar. |

To use a different file, [restart with another layout](configuration.md#preview-a-layout).
