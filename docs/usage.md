# Use the bar

Click a workspace number to switch workspaces. Click a widget to open
its panel.

To close a panel, click the highlighted icon again, use the close button
or press Escape while the panel has focus. On Hyprland you can also click
outside the panel.

## Audio

Scroll over the speaker to change the volume or right-click to mute.
Open Audio to adjust the output or microphone. Drag a meter to change
the level, click a channel icon to mute it or click a device name to
switch devices.

## Bluetooth

Click Bluetooth to switch the radio on or off and manage devices.

### Connect a Bluetooth device

Bluetooth lists devices on the default adapter, starting with connected
and paired devices. Choose **Scan** to look for nearby devices for up to
20 seconds. New results appear at the end. Choose **Stop**, open a device
or leave the panel to end the scan.

Type in **Search devices** and press Enter on a single match, or click a
device. For a new device, choose **Pair**. Choose **Connect** if the device
doesn't connect automatically. Connected devices show a battery percentage
when available.

**Before pairing a device that needs a PIN or passkey**, make an interactive
Bluetooth agent the default. Omarchy's background `NoInputNoOutput` agent
cannot display a code or ask you to enter or confirm one. Pleat relies on
the default agent for those prompts.

Use **Trust** or **Untrust** to change trust separately. **Disconnect**
keeps the pairing. To remove it, choose **Forget…** and confirm.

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

## Battery and power profiles

Click Battery to see charge, energy, capacity and health. Pleat uses
UPower's time estimate when available. Otherwise it estimates time to
full or empty from the remaining energy and power in watts.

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

Run these commands from the checkout or extracted directory you used to
launch the bar.

| Command | Effect |
| --- | --- |
| `./pleat start` | Start the bar in the background. |
| `./pleat` | Run in the foreground to see logs. Press Ctrl+C to quit. |
| `./pleat status` | Show the active file, accepted revision and last error. |
| `./pleat reload` | Check the active file again. |
| `./pleat stop` | Stop the bar started from this directory. |

To use a different file, [restart with another layout](configuration.md#preview-a-layout).
