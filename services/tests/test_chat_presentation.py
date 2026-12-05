"""Regression checks for chat scrolling and display-only answer text."""

import json
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]
VIEW = ROOT / "modules/sidebar/ai/ChatView.qml"
BUBBLE = ROOT / "modules/sidebar/ai/MessageBubble.qml"


def body(source, marker):
    start = source.index("{", source.index(marker)) + 1
    depth = 1
    for end in range(start, len(source)):
        depth += (source[end] == "{") - (source[end] == "}")
        if depth == 0:
            return source[start:end]
    raise ValueError(marker)


@unittest.skipUnless(shutil.which("node"), "Node.js is needed")
class ChatPresentation(unittest.TestCase):
    def run_js(self, program):
        result = subprocess.run(["node", "-e", program], capture_output=True,
                                text=True, check=True)
        return json.loads(result.stdout)

    def scroll_request(self, force):
        handler = body(VIEW.read_text(), "function onScrollToBottomRequested")
        return self.run_js("""
let positions = 0;
const root = {atBottom:false, followBottom:false, userAway:true};
const listView = {moving:false, positionViewAtEnd() {positions++;}};
const hideJump = {stop() {}};
const Qt = {callLater(fn) {fn();}};
const force = FORCE;
HANDLER
console.log(JSON.stringify({...root, positions}));
""".replace("FORCE", json.dumps(force)).replace("HANDLER", handler))

    def test_stream_update_does_not_override_user_scroll(self):
        state = self.scroll_request(False)
        self.assertTrue(state["userAway"])
        self.assertFalse(state["followBottom"])
        self.assertEqual(state["positions"], 0)

    def test_explicit_navigation_returns_to_latest(self):
        state = self.scroll_request(True)
        self.assertFalse(state["userAway"])
        self.assertTrue(state["followBottom"])
        self.assertEqual(state["positions"], 1)

    def test_queued_content_follow_rechecks_user_scroll(self):
        handler = body(VIEW.read_text(), "onContentHeightChanged:")
        state = self.run_js("""
let positions = 0, queued = [];
const root = {followBottom:true, userScrolling:false};
const listView = {moving:false, positionViewAtEnd() {positions++;}};
const Qt = {callLater(fn) {queued.push(fn);}};
HANDLER
root.followBottom = false;
queued.forEach(fn => fn());
console.log(JSON.stringify({positions}));
""".replace("HANDLER", handler))
        self.assertEqual(state["positions"], 0)

    def test_answer_and_thought_text_do_not_inject_blinking_cursor(self):
        source = BUBBLE.read_text()
        self.assertNotIn('"▌"', source)
        self.assertNotIn("property bool cursorVisible: true", source)

    def test_wheel_scroll_pauses_follow_before_next_stream_update(self):
        handler = body(VIEW.read_text(), "onWheel:")
        state = self.run_js("""
const root = {followBottom:true, userAway:false};
const event = {angleDelta:{y:120}, pixelDelta:{y:0}, accepted:true};
const hideJump = {stop() {}};
(EVENT => { HANDLER })(event);
console.log(JSON.stringify({...root, accepted:event.accepted}));
""".replace("HANDLER", handler).replace("EVENT", "event"))
        self.assertFalse(state["followBottom"])
        self.assertTrue(state["userAway"])
        self.assertFalse(state["accepted"])

    def test_latest_button_tracks_actual_scroll_position(self):
        source = VIEW.read_text()
        expression = source.split("readonly property bool shown:", 1)[1].splitlines()[0]
        state = self.run_js("""
const root = {atBottom:false, userAway:false};
const AiEngine = {chatHistory:{count:10}};
const shellPermissionCard = {visible:false};
console.log(JSON.stringify({shown:EXPRESSION}));
""".replace("EXPRESSION", expression))
        self.assertTrue(state["shown"])


if __name__ == "__main__":
    unittest.main()
