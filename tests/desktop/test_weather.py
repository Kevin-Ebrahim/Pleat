"""Click a rain alert and navigate the native forecast without a network."""

import json
import shutil
import time

from .pleat_cli import ROOT, snapshot
from .sway import SwayTest


class WeatherTest(SwayTest):
    def test_weather(self):
        shell = shutil.copytree(ROOT / "ui", self.home / "ui")
        layout = self.home / "pleat.yaml"
        layout.write_text("""
islands:
  - position: center
    widgets: [bar.clock]
    dynamic: {activities: [timer], feedback: [weather]}
  - widgets: [weather]
widgets:
  weather:
    label: Johannesburg
    location: {latitude: -26.2, longitude: 28.04}
    popup: {duration: 0, background: ["#ff0000", "#0000ff"]}
""")
        forecast = self.home / "forecast"
        now = int(time.time())
        days = [
            dict(name=name, code=i, low=11+i, high=25+i, hours=[
                dict(hour=h, time=now+(i*24+h-15)*3600, temperature=22+i-abs(h-15),
                     code=61 if h == 16 else 2, wind=10, daylight=h < 19, chance=80 if h == 16 else 10)
                for h in range(0 if i else 15, 24)
            ]) for i, name in enumerate(["Today", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"])
        ]
        forecast.write_text(json.dumps(dict(days=days, rain_at=now+900)))
        coast = [dict(days[0], hours=[dict(days[0]["hours"][0], temperature=14)])] + days[1:]
        (self.home / "coast").write_text(json.dumps(dict(days=coast, rain_at=now+900)))
        cities = self.home / "cities"
        cities.write_text(json.dumps([
            dict(id=1, name="Cape Town", admin1="Western Cape", country="South Africa",
                 latitude=-33.92, longitude=18.42),
            dict(id=2, name="Cape Coral with a very long name that wraps across several lines",
                 admin1="Florida", country="United States", latitude=26.56, longitude=-81.95),
        ]))
        helper = self.home / "helper"
        helper.write_text(f"""#!/bin/sh
if [ "$1" = weather-forecast ]; then
  echo "$2 $3" > "$HOME/coordinates"
  if [ "$2" = "-33.92" ]; then
    cat "$HOME/coast"
  else
    cat "$HOME/forecast"
  fi
elif [ "$1" = weather-cities ]; then
  [ "$3" = cape ] && cat "$HOME/cities"
else
  exec "{ROOT / 'pleat'}" "$@"
fi
""")
        helper.chmod(0o755)
        self.env.update(PLEAT_EXECUTABLE=str(helper), PLEAT_SNAPSHOT=json.dumps(snapshot(layout, self.env)))
        # Control the forecast clock without waiting for the next refresh.
        provider = shell / "widgets/weather/WeatherState.qml"
        provider.write_text(provider.read_text().replace("readonly property double minute:",
                                                         "property double minute:"))
        source = shell / "shell.qml"
        source.write_text(source.read_text().replace("import QtQuick", "import QtQuick\nimport QtTest")
                          .replace("id: panel", "id: panel; TestCase { id: keys; when: false }")
                          .replace('target: "pleat"', """
            target: "pleat"
            function probe(action: string): string {
                const slot = bar.findWidget("weather")
                const state = slot.provider
                const page = slot.page.panel
                if (action.startsWith("press:")) {
                    const [_, x, y] = action.split(":")
                    keys.mouseClick(panel.contentItem, Number(x), Number(y))
                    return "ok"
                }
                if (action === "tints") return JSON.stringify([state.tint.toString(), page.sky.tint.toString()])
                if (action === "rain") return String(state.rainSoon)
                if (action === "city") return state.location?.name ?? ""
                if (action === "focus") return slot.page.Window.activeFocusItem?.Accessible.name ?? ""
                if (action === "wash") {
                    const chart = slot.page.Window.activeFocusItem.parent
                    const trace = chart.children.find(child => child instanceof Canvas)
                    if (!trace?.available) return ""
                    const ctx = trace.getContext("2d")
                    const alpha = y => ctx.getImageData(Math.floor(trace.width / 2), y, 1, 1).data[3]
                    const middle = alpha(Math.floor(trace.height / 2))
                    return middle ? JSON.stringify([alpha(0), middle, alpha(trace.height - 1)]) : ""
                }
                if (action === "ring") {
                    const input = slot.page.Window.activeFocusItem
                    return String(input.children.find(child => child instanceof FocusRing).visible)
                }
                if (action === "search") return page.searching ? "open" : "closed"
                if (action === "delete") keys.keyClick(Qt.Key_Delete)
                if (action === "escape") keys.keyClick(Qt.Key_Escape)
                if (action === "type") {
                    for (const key of [Qt.Key_C, Qt.Key_A, Qt.Key_P, Qt.Key_E]) keys.keyClick(key)
                }
                if (action === "searchFailed") return String(page.cityPicker.failed)
                if (action === "count") return String(page.cityPicker.results.length)
                if (action === "advance") state.minute += 10
                if (action === "refresh") state.updateForecast()
                if (action === "timer") bar.findWidget("timer").provider.start()
                if (action === "ready") return String(!state.loading && !state.failed)
                if (action === "index") return String(page.selected)
                if (action === "key") keys.keyClick(Qt.Key_Right)
                if (action === "home") keys.keyClick(Qt.Key_Home)
                if (action === "end") keys.keyClick(Qt.Key_End)
                if (action === "back") keys.keyClick(Qt.Key_Backtab)
                if (action === "tab") keys.keyClick(Qt.Key_Tab)
                if (action === "up") keys.keyClick(Qt.Key_Up)
                if (action === "wrapped") {
                    const button = slot.page.Window.activeFocusItem
                    const labels = button.content.find(child => child instanceof Column)
                    const city = labels.children[0]
                    return String(city.lineCount > 1 && !city.truncated && labels.height <= button.height
                        && !button.content.some(child => child instanceof PanelHint && child.active))
                }
                if (action === "down") keys.keyClick(Qt.Key_Down)
                if (action === "enter") keys.keyClick(Qt.Key_Return)
                if (action === "alert") return String(bar.islandFeedback.completion.clickable)
                if (action === "bar") return state.suffix
                if (action === "spacing") {
                    const island = bar.plan.surfaces.find(group => group.members.includes("weather"))
                    const face = slot.children.find(item => item instanceof PressFace)
                    const pill = face.children.find(item => item instanceof Surface)
                    const icon = face.children.find(item => item instanceof SwapGlyph)
                    const label = slot.clockLabel
                    const left = pill.mapToItem(bar, 0, 0).x - island.x
                    const textStart = label.x + (label.width - label.implicitWidth) / 2
                    return JSON.stringify([left, island.width - left - pill.width,
                        pill.y, slot.height - pill.y - pill.height,
                        textStart - icon.mapToItem(face, icon.width, 0).x])
                }
                if (action === "failed") return String(state.failed && !state.loading)
                if (!page) return "closed"
                if (action === "height") return String(page.implicitHeight)
                if (page.weekly) return "week"
                return page.reading ? [page.day, page.reading.hour].join(",") : "loading"
            }
        """))
        self.host = self.start("qs", "-n", "-p", shell)
        self.wait_for(lambda: self.ipc("status").returncode == 0)

        def probe(action="read"):
            result = self.ipc("probe", action)
            self.assertEqual(result.returncode, 0, result.stderr)
            return result.stdout.strip()

        def click(x, y):
            probe(f"press:{x}:{y}")

        self.wait_for(lambda: probe("alert") == "true")
        self.assertEqual(probe("bar"), "22°")
        # The shorter reading keeps its normal icon gap inside the reserved -88° width.
        left, right, top, bottom, gap = json.loads(probe("spacing"))
        self.assertEqual((left, right, top, bottom), (3, 3, 3, 3))
        self.assertAlmostEqual(gap, 4)
        probe("timer")
        self.wait_for(lambda: json.loads(self.ipc("status").stdout)["activities"]["left"]["current"] == "timer")
        click(640, 58)
        self.wait_for(lambda: probe() == "0,16")
        self.assertEqual(json.loads(probe("tints")), ["#ffcd75", "#89a4ff"])
        height = probe("height")
        click(1170, 132)
        self.wait_for(lambda: probe() == "week")
        self.assertEqual(probe("height"), height)
        click(1100, 220)
        self.wait_for(lambda: probe() == "1,16")
        click(975, 259)
        self.wait_for(lambda: probe() == "1,0")
        self.assertEqual(probe("focus"), "Hourly forecast")
        top, middle, bottom = json.loads(self.wait_for(lambda: probe("wash")))
        self.assertLessEqual(max(top, bottom), 2)
        self.assertAlmostEqual(middle, 0.12 * 255, delta=2)
        self.assertEqual(probe("ring"), "false")
        probe("home")
        self.assertEqual(probe("ring"), "true")
        click(1170, 132)
        self.wait_for(lambda: probe() == "week")
        click(1040, 132)
        self.wait_for(lambda: probe() == "1,0")
        self.assertEqual(probe("ring"), "false")
        self.assertEqual(probe("key"), "1,1")
        self.assertEqual(probe("ring"), "true")
        probe("refresh")
        self.wait_for(lambda: probe("ready") == "true")
        self.assertEqual(probe("alert"), "false")
        forecast.write_text("broken")
        probe("refresh")
        self.wait_for(lambda: probe("failed") == "true")
        self.assertEqual(probe("bar"), "22°")
        self.assertEqual(probe("height"), height)
        forecast.write_text(json.dumps(dict(days=days, rain_at=None)))
        probe("refresh")
        self.wait_for(lambda: probe("ready") == "true")
        self.assertEqual(probe("height"), height)

        def refresh(updated):
            forecast.write_text(json.dumps(dict(days=updated)))
            probe("refresh")
            self.wait_for(lambda: probe("ready") == "true")

        # The first 01:00 stays selected across a refresh. Right visits the
        # repeated hour, then 02:00, even as tomorrow becomes today.
        hours = days[1]["hours"]
        hours.insert(2, dict(hours[1]))
        for reading in hours[2:] + [hour for day in days[2:] for hour in day["hours"]]:
            reading["time"] += 3600
        refresh(days)
        self.assertEqual(probe("key"), "1,1")
        self.assertEqual(probe("index"), "2")
        self.assertEqual(probe("key"), "1,2")
        refresh(days[1:] + [days[-1]])
        self.assertEqual(probe(), "0,2")
        forecast.write_text(json.dumps(dict(days=[dict(hours=[])] * 7)))
        probe("refresh")
        self.wait_for(lambda: probe("failed") == "true")
        self.assertEqual(probe(), "0,2")
        # Keep a useful window after 23:00 and preserve focus across updates.
        late = [dict(days[1], hours=hours[-1:])] + days[2:] + [days[-1]]
        refresh(late)
        self.assertEqual(probe("home"), "0,23")
        self.assertEqual(probe("key"), "1,0")
        self.assertEqual(probe("index"), "1")
        self.assertEqual(probe("end"), "1,6")
        self.assertEqual(probe("home"), "0,23")
        probe("back")
        self.assertEqual(probe("key"), "week")
        self.assertEqual(probe("ring"), "true")
        click(1040, 132)
        self.assertEqual(probe("focus"), "Hourly")
        self.assertEqual(probe("ring"), "false")
        self.assertEqual(probe("key"), "week")
        self.assertEqual(probe("ring"), "true")
        probe("tab")
        probe("down")
        refresh(late)
        self.assertEqual(probe("enter"), "1,23")
        self.assertEqual(probe("ring"), "true")
        self.assertEqual(probe("home"), "1,0")

        click(1040, 78)
        self.assertEqual(probe("search"), "open")
        probe("escape")
        self.assertEqual(probe("search"), "closed")
        self.assertTrue(probe("focus").startswith("Choose city,"))
        self.assertEqual(probe(), "1,0")
        click(1040, 78)
        cities.rename(self.home / "offline")
        probe("type")
        self.wait_for(lambda: probe("searchFailed") == "true")
        self.assertEqual(probe("city"), "Johannesburg")
        (self.home / "offline").rename(cities)
        probe("enter")
        self.wait_for(lambda: probe("count") == "2")
        probe("down")
        probe("down")
        self.wait_for(lambda: probe("wrapped") == "true")
        probe("up")
        probe("enter")
        self.wait_for(lambda: probe("city") == "Cape Town" and probe("ready") == "true")
        self.assertEqual((self.home / "coordinates").read_text().strip(), "-33.92 18.42")
        self.assertEqual(probe(), "0,15")
        self.assertEqual(probe("bar"), "14°")
        self.assertEqual(probe("rain"), "true")
        # A repeat search and a return to a fresh forecast work offline.
        cities.rename(self.home / "offline")
        click(1040, 78)
        probe("type")
        self.assertEqual(probe("count"), "2")
        probe("escape")
        click(1040, 78)
        self.assertEqual(probe("count"), "2")
        click(1040, 224)
        self.assertEqual(probe("city"), "Johannesburg")
        self.assertEqual(probe(), "0,23")
        self.assertEqual(probe("rain"), "false")
        self.assertEqual((self.home / "coordinates").read_text().strip(), "-33.92 18.42")
        probe("advance")
        self.wait_for(lambda: probe("ready") == "true")
        self.assertEqual((self.home / "coordinates").read_text().strip(), "-26.2 28.04")
        click(1040, 78)
        click(1040, 224)
        self.wait_for(lambda: probe("bar") == "14°")
        self.assertEqual((self.home / "coordinates").read_text().strip(), "-33.92 18.42")
        # Remove the active city without closing the picker, then remove
        # an inactive city with the keyboard without changing the forecast.
        click(1040, 78)
        click(1228, 180)
        self.assertEqual(probe("search"), "open")
        self.assertEqual(probe("count"), "1")
        self.assertEqual(probe("city"), "Johannesburg")
        probe("type")
        click(1040, 180)
        self.wait_for(lambda: probe("bar") == "14°")
        click(1040, 78)
        click(1040, 224)
        click(1040, 78)
        probe("down")
        probe("down")
        probe("delete")
        self.assertEqual(probe("count"), "1")
        self.assertEqual(probe("city"), "Johannesburg")
        self.assertNotRegex((self.home / "test.log").read_text(),
                            r"TypeError|ReferenceError|Binding loop|Unable to assign|Cannot assign")
