"""Execute AiEngine's session JavaScript without starting the desktop."""

import json
from pathlib import Path
import shutil
import subprocess
import unittest


ENGINE = Path(__file__).resolve().parents[1] / "AiEngine.qml"


@unittest.skipUnless(shutil.which("node"), "Node.js is needed for the QML JavaScript harness")
class AiEngineSessions(unittest.TestCase):
    def run_session_action(self, name):
        source = ENGINE.read_text()
        start = source.index("    function " + name + "(")
        end = source.index("\n    function ", start + 1)
        function = source[start:end]
        harness = r"""
const vm = require('node:vm');
const timer = {stop() {}};
const state = {
    toolFollowupTimer: timer, retryTimer: timer,
    storeReady: false, isInitializing: true, currentRequest: null,
    currentChatId: 'old-chat', lastChatId: 'native-chat',
    hermesMode: true, hermesLastChatId: 'old-chat',
    _hermesMessages: [{role: 'assistant', content: 'old private conversation'}],
    chatHistory: {count: 2, clear() { this.count = 0; }},
    allChatSessions: [], hermesChatSessions: [],
    syncHistoryModel() {}, flushHistory() {}
};
vm.createContext(state);
vm.runInContext(FUNCTION_SOURCE + '\n' + ACTION_NAME + '();', state);
process.stdout.write(JSON.stringify({
    history: state._hermesMessages,
    visibleCount: state.chatHistory.count
}));
"""
        harness = harness.replace("FUNCTION_SOURCE", json.dumps(function))
        harness = harness.replace("ACTION_NAME", json.dumps(name))
        result = subprocess.run(["node", "-e", harness], check=True,
                                capture_output=True, text=True)
        return json.loads(result.stdout)

    def test_new_chat_does_not_replay_previous_hermes_conversation(self):
        state = self.run_session_action("createNewChat")
        self.assertEqual(state["visibleCount"], 0)
        self.assertEqual(state["history"], [])

    def test_clear_chat_does_not_replay_previous_hermes_conversation(self):
        state = self.run_session_action("clearCurrentChat")
        self.assertEqual(state["visibleCount"], 0)
        self.assertEqual(state["history"], [])

    def test_image_only_hermes_prompt_includes_image_payload(self):
        source = ENGINE.read_text()
        start = source.index("    function sendHermesPrompt(")
        end = source.index("\n    function ", start + 1)
        program = r"""
const vm = require('node:vm');
let request;
const state = {
 isTyping:false, readyAttachmentCount:0, attachedImageBase64:'aW1hZ2U=',
 currentChatId:'image-test', hermesModel:'', _hermesMessages:[],
 attachmentContext() {return {text:'', names:[]};},
 chatHistory:{append() {}}, scrollToBottomRequested() {}, clearAttachments() {},
 hermesSend(line) {request=JSON.parse(line);}
};
state.clearScreenshotAttachment = function() { state.attachedImageBase64 = ''; };
vm.createContext(state);
vm.runInContext(FUNCTION_SOURCE + '\nsendHermesPrompt("", "");', state);
console.log(JSON.stringify({request, attachment:state.attachedImageBase64}));
""".replace("FUNCTION_SOURCE", json.dumps(source[start:end]))
        result = subprocess.run(["node", "-e", program], capture_output=True,
                                text=True, check=True)
        state = json.loads(result.stdout)
        self.assertEqual(state["request"]["image_data_url"], "data:image/png;base64,aW1hZ2U=")
        self.assertTrue(state["request"]["message"])
        self.assertEqual(state["attachment"], "")


if __name__ == "__main__":
    unittest.main()
