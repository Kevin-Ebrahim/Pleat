"""Follow Codex usage from local rollouts through the chart and day summary."""

import json
import shutil
from datetime import datetime, timedelta, timezone

from .pleat_cli import ROOT, snapshot
from .sway import SwayTest


class AiUsageTest(SwayTest):
    def test_daily_summary(self):
        layout = self.home / "pleat.yaml"
        layout.write_text("""
islands: [{widgets: [ai-usage]}]
widgets: {ai-usage: {popup: {duration: 0, width: 240}}}
""")
        self.env.update(PLEAT_EXECUTABLE=str(ROOT / "pleat"), CODEX_HOME=str(self.home / "codex"), TZ="UTC")
        self.env["PLEAT_SNAPSHOT"] = json.dumps(snapshot(layout, self.env))
        sessions = self.home / "codex/sessions"
        sessions.mkdir(parents=True)
        now = datetime.now(timezone.utc)
        with (sessions / "rollout.jsonl").open("w") as log:
            for i, model in enumerate(["yesterday-model", "today-model"]):
                print(json.dumps(dict(type="turn_context", payload=dict(model=model, turn_id=str(i)))), file=log)
                totals = (dict(input_tokens=800000001, cached_input_tokens=400000000, output_tokens=199999999)
                          if i else dict(input_tokens=1, cached_input_tokens=0, output_tokens=0))
                window = dict(window_minutes=300, resets_at=int(now.timestamp())+3600, used_percent=72)
                payload = dict(type="token_count", info=dict(total_token_usage=totals),
                               rate_limits=dict(primary=window, limit_id="codex"))
                print(json.dumps(dict(type="event_msg", timestamp=(now-timedelta(days=1-i)).isoformat(),
                                      payload=payload)), file=log)

        ui = shutil.copytree(ROOT / "ui", self.home / "ui")
        shell = ui / "shell.qml"
        shell.write_text(shell.read_text().replace("import QtQuick", "import QtQuick\nimport QtTest")
                         .replace("id: panel", "id: panel; TestCase { id: keys; when: false }")
                         .replace('target: "pleat"', """
            target: "pleat"
            function drive(action: string): string {
                const slot = bar.findWidget("ai-usage")
                const view = slot.page.panel
                if (action === "bar") return slot.provider.suffix
                if (action === "open") keys.mouseClick(slot)
                if (!view) return ""
                function find(item) {
                    if (!item.visible) return null
                    if (item.Accessible?.selected && item.label?.endsWith(" tokens")) return item
                    for (const child of item.children) {
                        const hit = find(child)
                        if (hit) return hit
                    }
                    return null
                }
                if (action === "day") keys.mouseClick(find(view))
                if (action === "previous") keys.keyClick(Qt.Key_Left)
                if (action === "escape") keys.keyClick(Qt.Key_Escape)
                function texts(item) {
                    if (!item.visible || !item.opacity) return []
                    let result = [item.text]
                    for (const child of item.children) result = result.concat(texts(child))
                    return result
                }
                return texts(view).join("|")
            }
        """))
        self.host = self.start("qs", "-n", "-p", ui)
        self.wait_for(lambda: self.ipc("status").returncode == 0)

        def drive(action="read"):
            return self.ipc("drive", action).stdout.strip()

        self.wait_for(lambda: drive("bar") == "28%")
        drive("open")
        self.wait_for(lambda: "1B" in drive())
        self.assertIn("Avg 143M", drive())
        drive("day")
        self.wait_for(lambda: "today-model" in drive())
        self.assertIn("50%", drive())
        self.assertIn("1B tokens", drive())
        drive("previous")
        self.wait_for(lambda: "yesterday-model" in drive())
        self.assertIn("1 token", drive().split("|"))
        drive("escape")
        self.wait_for(lambda: "yesterday-model" not in drive() and "Daily tokens" in drive())
        self.assertNotRegex((self.home / "test.log").read_text(),
                            r"TypeError|ReferenceError|Binding loop|Unable to assign|Cannot assign|WARN.*\bqml\b")

    def test_startup_recovery_and_model_refresh(self):
        layout = self.home / "pleat.yaml"
        layout.write_text("islands: [{widgets: [ai-usage]}]\n")
        helper = self.home / "feed"
        self.env.update(PLEAT_EXECUTABLE=str(helper), PLEAT_SNAPSHOT=json.dumps(snapshot(layout, self.env)))
        ui = shutil.copytree(ROOT / "ui", self.home / "ui")
        feed = ui / "widgets/aiusage/AiUsageFeed.qml"
        feed.write_text(feed.read_text().replace("interval: 5000", "interval: 250"))
        shell = ui / "shell.qml"
        shell.write_text(shell.read_text().replace("import QtQuick", "import QtQuick\nimport QtTest")
                         .replace("id: panel", "id: panel; TestCase { id: keys; when: false }")
                         .replace('target: "pleat"', """
            target: "pleat"
            function selection(action: string): string {
                function list(item) {
                    if (!item) return null
                    if (item.count >= 12 && item.contentY !== undefined) return item
                    for (const child of item.children) {
                        const found = list(child)
                        if (found) return found
                    }
                    return null
                }
                const view = panel.popup.currentPage?.panel
                if (!view?.day) return ""
                const rows = list(view)
                if (action === "wheel") keys.mouseWheel(rows, 40, 40, 0, -152, Qt.NoButton)
                if (action === "focus") return rows.activeFocus ? "keyboard" : "pointer"
                if (action === "keyboard" && !rows?.activeFocus) {
                    view.choose(6, false)
                    if (!rows) return ""
                    rows.forceActiveFocus()
                    rows.currentIndex = 8
                    return ""
                }
                return [rows.currentItem.entry.name, rows.currentItem.entry.tokens, rows.contentY].join(",")
            }
        """))
        self.host = self.start("qs", "-n", "-p", ui)

        def status():
            result = self.ipc("status")
            if result.returncode == 0:
                return json.loads(result.stdout)["widgets"][0]

        self.wait_for(lambda: (status() or {}).get("failed"))
        models = [dict(name=f"model-{i}", tokens=100-i, turns=1) for i in range(12)]
        day = dict(date="2026-01-01", models=models, tokens=1134, turns=12, sessions=1, input=1000, output=134, cached=500)
        data = self.home / "sample"
        data.write_text(json.dumps(dict(days=[day]*7, limits=[]))+"\n")
        helper.write_text(f'''#!/bin/sh
if [ "$1" = ai-usage-feed ]; then
    exec tail -s 0.05 -n 1 -f "$HOME/sample"
fi
exec "{ROOT / 'pleat'}" "$@"
''')
        helper.chmod(0o755)
        self.wait_for(lambda: status()["aiUsage"].get("days"))
        self.assertEqual(status()["icon"], "codex")
        self.ipc("togglePopup", "ai-usage")

        def selection(action="read"):
            return self.ipc("selection", action).stdout.strip().split(",")

        self.wait_for(lambda: selection("keyboard")[0] == "model-8")
        before = selection()
        self.assertGreater(float(before[2]), 0)
        models[8]["tokens"] += 1
        with data.open("a") as log:
            print(json.dumps(dict(days=[day]*7, limits=[])), file=log)
        self.wait_for(lambda: status()["aiUsage"]["days"][6]["models"][8]["tokens"] == 93)
        self.assertEqual(selection(), ["model-8", "93", before[2]])
        models[8]["tokens"] = 101
        models.insert(0, models.pop(8))
        with data.open("a") as log:
            print(json.dumps(dict(days=[day]*7, limits=[])), file=log)
        self.wait_for(lambda: selection() == ["model-8", "101", "0"])

        selection("wheel")
        self.wait_for(lambda: selection()[2] == "76")
        self.assertEqual(selection("focus"), ["pointer"])
        for change in ("swap", "append"):
            with self.subTest(change=change):
                if change == "swap":
                    models[0], models[1] = models[1], models[0]
                else:
                    models.append(dict(name="new", tokens=1, turns=1))
                with data.open("a") as log:
                    print(json.dumps(dict(days=[day]*7, limits=[])), file=log)
                self.wait_for(lambda: status()["aiUsage"]["days"][6]["models"] == models)
                self.assertEqual(selection(), ["model-0", "100", "76"])
