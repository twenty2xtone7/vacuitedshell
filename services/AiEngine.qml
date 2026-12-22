pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config

Singleton {
    id: root

    // --- State Models ---
    ListModel { id: chatHistory }
    ListModel { id: historySessionsModel }

    readonly property alias chatHistory: chatHistory
    readonly property alias historySessionsModel: historySessionsModel

    // --- Execution & Session State ---
    property string currentChatId: ""
    property string lastChatId: ""
    property var currentRequest: null
    property bool isStreaming: false
    property bool isTyping: false
    property bool isThinking: false
    property bool inAgentLoop: false
    property string currentActionText: "Thinking..."
    property string currentThoughtText: ""
    property bool isThoughtExpanded: false

    // --- UI Coordinator Flags (shared across sidebar lifecycle) ---
    property bool isHistoryOpen: false
    property bool selectorOpen: false
    property string modelQuery: ""
    property var expandedSections: ({})

    // Expanded Horizon surface: the sidebar chat is reparented into a large
    // centred panel inside the drawers surface instead of opening a window.
    property bool isExpanded: false

    function setExpanded(value: bool): void {
        if (isExpanded === value)
            return;
        if (value) {
            selectorOpen = false;
            isHistoryOpen = false;
        }
        isExpanded = value;
    }

    // --- Session list controls ---
    property string sessionSearch: ""
    property bool showArchived: false

    // --- File attachments (text extracted by the bridge) ---
    property var attachedFiles: []

    // --- Live turn clock (execution visibility) ---
    property double turnStartedAt: 0
    property int turnElapsedSeconds: 0

    // --- Hermes administration (skills, MCP, memory, models, background tasks) ---
    property var _adminCallbacks: ({})
    property var _adminQueue: []
    property int _adminSeq: 0
    property var hermesSkills: []
    property var hermesMcpServers: []
    property var hermesMemory: []
    property var hermesModels: []
    property var hermesModelInfo: ({})
    property var hermesTasks: []
    property string hermesAdminError: ""
    property bool hermesAdminBusy: false

    // --- Vision / Screenshot Attachment State ---
    property string attachedImageBase64: ""
    property string attachedImagePreviewPath: ""
    property string imageAttachmentLabel: qsTr("Image attached")
    property bool isCapturingScreenshot: false
    property string lastCapturedImageBase64: ""

    // --- Tool Loop State ---
    property int runningToolsCount: 0
    property int agentRounds: 0
    readonly property int maxAgentRounds: GlobalConfig.ai.agenticMode ? 16 : 4
    property var toolResultMap: ({})
    property var toolResultOrder: []
    property var pendingToolCalls: null
    property string pendingAssistantContent: ""
    property var activeToolCalls: []
    property var currentTurnToolMessages: []
    property string currentTurnAttachedImage: ""

    // --- Persistence State ---
    property bool storeReady: false
    property bool isInitializing: true
    property var allChatSessions: []
    readonly property string storePath: `${Quickshell.env("HOME")}/.config/caelestia/ai_chats.json`
    readonly property string hermesStorePath: `${Quickshell.env("HOME")}/.config/caelestia/ai_chats_hermes.json`
    readonly property string memoryPath: `${Quickshell.env("HOME")}/.config/caelestia/ai_memory.json`
    property var savedMemories: []
    property bool _forceToolsActive: false

    // Hermes is a second backend. Native chats live in allChatSessions.
    // Hermes chats live in hermesChatSessions. The visible list is whichever mode is on.
    property bool hermesMode: false
    property var hermesChatSessions: []
    property string hermesLastChatId: ""
    property var _hermesMessages: []
    property bool _hermesSwitchQueued: false
    property bool _hermesSwitchTarget: false
    readonly property string hermesBridgeScript: Quickshell.env("HOME") + "/shell/services/hermes_bridge.py"
    readonly property string hermesPython: Quickshell.env("PYTHON") || "python3"
    readonly property string hermesSockPath: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/hermes-bridge.sock"
    readonly property string hermesConfPath: `${Quickshell.env("HOME")}/.config/caelestia/hermes.conf.json`
    property string hermesModel: ""
    property var _hermesConf: ({})
    property string _hermesPendingLine: ""
    readonly property bool hermesConnected: hermesSocket.connected
    property string _hermesActiveId: ""
    property bool _hermesAwaiting: false

    // Agentic shell command approval: commands wait here until the user allows or denies them
    property var pendingShellApproval: null
    property var _shellApprovalQueue: []

    // --- Provider & Model Bindings ---
    readonly property string activeProvider: AiProviders.activeProviderId
    readonly property string currentModel: AiProviders.activeModel || "openrouter/auto"
    // Whichever backend is on owns the selection. The picker and the chip read this.
    readonly property string selectedModel: hermesMode ? (hermesModel || currentModel) : currentModel
    readonly property string providerLabel: AiProviders.activeProvider ? AiProviders.activeProvider.name : "AI"
    readonly property var providerList: AiProviders.providers
    readonly property string activeProviderIcon: "auto_awesome"

    function isVisionCapable(modelName) {
        var m = (modelName || "").toLowerCase();
        if (!m) return false;
        return m.indexOf("vision") !== -1 ||
               m.indexOf("minimax") !== -1 ||
               m.indexOf("kimi") !== -1 ||
               m.indexOf("step") !== -1 ||
               m.indexOf("glm") !== -1 ||
               m.indexOf("qwen3.8") !== -1 ||
               m.indexOf("qwen-vl") !== -1 ||
               m.indexOf("qwen2.5-vl") !== -1 ||
               m.indexOf("qvq") !== -1 ||
               m.indexOf("internvl") !== -1 ||
               m.indexOf("mimo") !== -1 ||
               m.indexOf("vl") !== -1 ||
               m.indexOf("4o") !== -1 ||
               m.indexOf("omni") !== -1 ||
               m.indexOf("gemini") !== -1 ||
               m.indexOf("claude-3") !== -1 ||
               m.indexOf("claude-") !== -1 ||
               m.indexOf("pixtral") !== -1 ||
               m.indexOf("minicpm") !== -1 ||
               m.indexOf("llava") !== -1 ||
               m.indexOf("cogvlm") !== -1 ||
               m.indexOf("gemma-3") !== -1 ||
               m.indexOf("gpt-4-turbo") !== -1;
    }

    readonly property bool isCurrentModelVisionCapable: isVisionCapable(selectedModel)

    readonly property bool modelsLoading: {
        for (var key in AiProviders.modelFetchState) {
            if (AiProviders.modelFetchState[key] === "loading") return true;
        }
        return false;
    }

    readonly property var orderedSections: {
        var secs = [];
        var recents = AiProviders.recentModels;
        if (recents && recents.length > 0) {
            var recentEntriesList = [];
            for (var r = 0; r < recents.length; r++) {
                recentEntriesList.push({
                    "name": recents[r].model,
                    "lower": (recents[r].model || "").toLowerCase(),
                    "providerId": recents[r].providerId,
                    "providerName": recents[r].providerName
                });
            }
            secs.push({ "id": "recent", "label": qsTr("Recent"), "icon": "history", "models": recentEntriesList });
        }

        var providers = AiProviders.providers;
        for (var i = 0; i < providers.length; i++) {
            var prov = providers[i];
            var models = prov.models || [];
            var entries = [];
            for (var m = 0; m < models.length; m++) {
                entries.push({
                    "name": models[m],
                    "lower": (models[m] || "").toLowerCase(),
                    "providerId": prov.id,
                    "providerName": prov.name
                });
            }
            secs.push({
                "id": prov.id,
                "label": prov.name,
                "icon": "auto_awesome",
                "models": entries
            });
        }
        return secs;
    }

    readonly property var visibleSections: {
        var query = modelQuery.toLowerCase();
        var secs = [];
        const srcSecs = orderedSections;
        for (var s = 0; s < srcSecs.length; s++) {
            var srcSec = srcSecs[s];
            var rows;
            if (!query) {
                rows = srcSec.models;
            } else {
                rows = [];
                for (var m = 0; m < srcSec.models.length; m++) {
                    if (srcSec.models[m].lower.indexOf(query) !== -1)
                        rows.push(srcSec.models[m]);
                }
            }
            secs.push({ "id": srcSec.id, "label": srcSec.label, "icon": srcSec.icon, "models": rows });
        }
        return secs;
    }

    readonly property int searchResultCount: {
        var n = 0;
        const secs = visibleSections;
        for (var s = 0; s < secs.length; s++)
            n += secs[s].models.length;
        return n;
    }

    readonly property int totalModelCount: {
        var n = 0;
        const secs = orderedSections;
        for (var s = 0; s < secs.length; s++) {
            if (secs[s].id === "recent") continue;
            n += secs[s].models.length;
        }
        return n;
    }

    signal scrollToBottomRequested(bool force)

    function isSectionExpanded(sec) {
        if (modelQuery.length > 0) return sec.models.length > 0;
        if (expandedSections[sec.id] !== undefined)
            return expandedSections[sec.id];
        return sec.id === AiProviders.activeProviderId || sec.id === "recent";
    }

    function toggleSection(secId) {
        var current = isSectionExpanded({ id: secId, models: [] });
        expandedSections = Object.assign({}, expandedSections, { [secId]: !current });
    }

    function providerIconForId(providerId) {
        if (providerId === "recent") return "history";
        return "auto_awesome";
    }

    function setActiveModel(providerId, model) {
        if (!model) return;
        if (hermesMode) {
            setHermesModel(model);
            return;
        }
        AiProviders.selectModel(providerId, model);
    }

    function setHermesModel(model) {
        if (!model || model === hermesModel) return;
        hermesModel = model;
        var conf = Object.assign({}, _hermesConf, { "model": model });
        _hermesConf = conf;
        hermesConfStore.setText(JSON.stringify(conf, null, 2));
    }

    function fetchModels() {
        AiProviders.fetchAllModels();
    }

    function fetchProviderModels(providerId) {
        AiProviders.fetchProviderModels(providerId);
    }

    // --- FileView Storage ---
    FileView {
        id: chatStore
        path: root.storePath
        printErrors: false

        onLoaded: {
            var raw = text();
            var data = null;
            if (raw && raw.trim().length > 0) {
                try {
                    data = JSON.parse(raw);
                } catch (e) {
                    console.warn("[AiEngine] Failed to parse ai_chats.json:", e);
                    data = null;
                }
            }
            if (data !== null) {
                root.applyStoreData(data);
            } else {
                root.migrateLegacyHistory();
            }
        }

        onLoadFailed: err => {
            if (err === FileViewError.FileNotFound) {
                root.migrateLegacyHistory();
            } else {
                root.applyStoreData([]);
            }
        }
    }

    FileView {
        id: hermesStore
        path: root.hermesStorePath
        printErrors: false
        onLoaded: {
            var raw = text();
            var data = null;
            if (raw && raw.trim().length > 0) {
                try { data = JSON.parse(raw); } catch (e) { data = null; }
            }
            var chats = (data && Array.isArray(data.chats)) ? data.chats : [];
            root.hermesChatSessions = chats.filter(s => s && s.id);
            root.hermesLastChatId = (data && data.lastChatId) ? String(data.lastChatId) : "";
        }
        onLoadFailed: {
            root.hermesChatSessions = [];
        }
    }

    // The bridge reads this file when it spawns a worker, so keep it in step
    // with the in-chat selection.
    FileView {
        id: hermesConfStore
        path: root.hermesConfPath
        printErrors: false
        onLoaded: {
            var raw = text();
            var data = {};
            try { data = raw && raw.trim().length > 0 ? JSON.parse(raw) : {}; } catch (e) { data = {}; }
            root._hermesConf = data || {};
            if (!root.hermesModel && data && data.model)
                root.hermesModel = String(data.model);
        }
        onLoadFailed: root._hermesConf = {}
    }

    FileView {
        id: memoryStore
        path: root.memoryPath
        printErrors: false
        watchChanges: true
        onLoaded: {
            var raw = text();
            if (raw && raw.trim().length > 0) {
                try {
                    root.savedMemories = JSON.parse(raw) || [];
                } catch (e) {
                    root.savedMemories = [];
                }
            } else {
                root.savedMemories = [];
            }
        }
        onLoadFailed: err => {
            root.savedMemories = [];
        }
    }

    Timer {
        id: historySaveTimer
        interval: 400
        repeat: false
        onTriggered: root.flushHistory()
    }

    property string _pendingToolPrompt: ""
    property string _pendingToolName: ""

    Timer {
        id: toolFollowupTimer
        interval: 1500
        repeat: false
        onTriggered: {
            var p = root._pendingToolPrompt;
            var n = root._pendingToolName;
            root._pendingToolPrompt = "";
            root._pendingToolName = "";
            if (p) {
                root.sendPrompt(p, true, n);
            }
        }
    }

    property var _retryCallback: null
    property var _retryPayload: null
    property string _retryUrl: ""
    property int _retryCount: 0
    readonly property int _maxRetries: 3

    Timer {
        id: retryTimer
        interval: 3000
        repeat: false
        onTriggered: {
            var cb = root._retryCallback;
            root._retryCallback = null;
            if (cb) cb();
        }
    }

    Timer {
        id: turnClock
        interval: 1000
        repeat: true
        running: root.isTyping
        onTriggered: root.turnElapsedSeconds = Math.max(0, Math.floor((Date.now() - root.turnStartedAt) / 1000))
    }

    Connections {
        target: Visibilities
        function onRequestNewChat() {
            Visibilities.pendingNewChat = false;
            root.createNewChat();
        }
    }

    Component.onDestruction: {
        if (root.storeReady && chatHistory.count > 0) {
            root.saveHistory(true);
        } else {
            root.flushHistory();
        }
    }

    // --- Subprocess Runner ---
    function runAgentCommand(cmd, type) {
        var processQml = "import QtQuick\n" +
                         "import Quickshell.Io\n" +
                         "Process {\n" +
                         "    id: proc\n" +
                         "    command: [\"sh\", \"-c\", " + JSON.stringify(cmd) + "]\n" +
                         "    property string outStr: \"\"\n" +
                         "    property string errStr: \"\"\n" +
                         "    property bool hasExited: false\n" +
                         "    property int exitCode: 0\n" +
                         "    property bool outFinished: false\n" +
                         "    property bool errFinished: false\n" +
                         "    function checkDone() {\n" +
                         "        if (hasExited && outFinished && errFinished) {\n" +
                         "            root.handleAgentProcessResult(" + JSON.stringify(type) + ", proc.outStr, proc.errStr, " + JSON.stringify(cmd) + ", proc.exitCode);\n" +
                         "            proc.destroy();\n" +
                         "        }\n" +
                         "    }\n" +
                         "    stdout: StdioCollector { onStreamFinished: { proc.outStr = text || \"\"; proc.outFinished = true; proc.checkDone(); } }\n" +
                         "    stderr: StdioCollector { onStreamFinished: { proc.errStr = text || \"\"; proc.errFinished = true; proc.checkDone(); } }\n" +
                         "    onExited: code => { proc.exitCode = code; proc.hasExited = true; proc.checkDone(); }\n" +
                         "}";
        var obj = Qt.createQmlObject(processQml, root, "agentProcess");
        obj.running = true;
    }

    function captureScreenshotAttachment() {
        if (isCapturingScreenshot) return;
        imageAttachmentLabel = qsTr("Display screenshot attached");
        isCapturingScreenshot = true;
        var scriptPath = Quickshell.shellDir + "/assets/scripts/ai_tools.py";
        var cmd = 'python3 "' + scriptPath + '" --tool take_screenshot --args \'{}\'';
        runAgentCommand(cmd, "attach_screenshot");
    }

    function clearScreenshotAttachment() {
        attachedImageBase64 = "";
        attachedImagePreviewPath = "";
    }

    // Hard safety net: even if the model marks a command as safe, force approval for
    // obviously destructive / privileged patterns.
    function needsShellApproval(cmd) {
        return /\brm\s+-[a-z]*[rf]|\bdd\s+|\bmkfs|\bsudo\b|\bdoas\b|\bpacman\s+-[RU]|\byay\s+-[SR]|\bgit\s+(reset\s+--hard|clean\s+-[fdx]+|push\s+--force)|\bsystemctl\s+(start|stop|restart|disable|mask|enable)|\bkill(all)?\b|\bpkill\b|\bchmod\b|\bchown\b|>\s*\/etc|\btruncate\b|\bshred\b|\bwipefs|\bparted\b|\bfdisk\b|\bmount\b|\bumount\b/i.test(cmd);
    }

    function runShellCommand(toolName, cmd) {
        var quoted = "'" + cmd.replace(/'/g, "'\\''") + "'";
        root.runAgentCommand("timeout 180 sh -c " + quoted, "exec_" + toolName);
    }

    function requestShellApproval(toolName, cmd) {
        var entry = {
            "name": toolName,
            "command": cmd
        };
        if (root.pendingShellApproval) {
            root._shellApprovalQueue = root._shellApprovalQueue.concat([entry]);
        } else {
            activateShellApproval(entry);
        }
    }

    function activateShellApproval(entry) {
        root.pendingShellApproval = entry;
        root.currentActionText = "Waiting for your approval...";
        if (entry.hermesApproval) {
            hermesApprovalTimer.interval = Math.max(1000, Number(entry.timeoutSeconds || 300) * 1000);
            hermesApprovalTimer.approvalId = entry.approvalId;
            hermesApprovalTimer.restart();
        }
    }

    function advanceShellApproval() {
        if (root.pendingShellApproval && root.pendingShellApproval.hermesApproval)
            hermesApprovalTimer.stop();
        var queue = root._shellApprovalQueue.slice();
        var next = queue.length > 0 ? queue.shift() : null;
        root._shellApprovalQueue = queue;
        root.pendingShellApproval = null;
        if (next)
            activateShellApproval(next);
    }

    function requestHermesApproval(msg) {
        var entry = {
            "name": msg.tool_name || "terminal",
            "command": msg.command || "",
            "description": msg.description || "",
            "title": msg.title || "Run this command?",
            "hermesApproval": true,
            "approvalId": msg.approval_id || "",
            "timeoutSeconds": msg.timeout_seconds || 300
        };
        if (!entry.approvalId) {
            hermesResolveApproval("", "deny");
            return;
        }
        if (root.pendingShellApproval)
            root._shellApprovalQueue = root._shellApprovalQueue.concat([entry]);
        else
            activateShellApproval(entry);
    }

    function hermesResolveApproval(approvalId, choice) {
        if (!approvalId)
            return;
        var line = JSON.stringify({
            "type": "approval_result",
            "id": "ha" + Date.now(),
            "approval_id": approvalId,
            "choice": choice === "once" ? "once" : "deny"
        });
        if (hermesSocket.connected) {
            hermesSocket.write(line + "\n");
            hermesSocket.flush();
        } else {
            root._hermesPendingLine = line;
            hermesSocket.connected = true;
        }
    }

    function expireHermesApproval(approvalId) {
        var entry = root.pendingShellApproval;
        if (!entry || !entry.hermesApproval || entry.approvalId !== approvalId)
            return;
        advanceShellApproval();
        root.currentActionText = root.pendingShellApproval
            ? "Waiting for your approval..." : "Command approval timed out.";
    }

    function approveShellApproval() {
        var entry = root.pendingShellApproval;
        if (!entry)
            return;
        advanceShellApproval();
        if (entry.hermesApproval) {
            hermesResolveApproval(entry.approvalId, "once");
            return;
        }
        root.currentActionText = "Running command...";
        root.runShellCommand(entry.name, entry.command);
    }

    function denyShellApproval() {
        var entry = root.pendingShellApproval;
        if (!entry)
            return;
        advanceShellApproval();
        if (entry.hermesApproval) {
            hermesResolveApproval(entry.approvalId, "deny");
            return;
        }
        root.recordToolResult(entry.name, "User denied this command. Do not retry it; explain the blocker and propose an alternative.");
        root.runningToolsCount--;
        root.checkToolsFinished();
    }

    function recordToolResult(toolName, text) {
        var map = Object.assign({}, toolResultMap);
        map[toolName] = (map[toolName] ? map[toolName] + "\n\n" : "") + text;
        toolResultMap = map;
        if (toolResultOrder.indexOf(toolName) === -1)
            toolResultOrder = toolResultOrder.concat([toolName]);

        // Update activeToolCalls status for UI display
        var updated = activeToolCalls.slice();
        for (var i = 0; i < updated.length; i++) {
            if (updated[i].name === toolName && updated[i].status === "running") {
                updated[i] = Object.assign({}, updated[i], {
                    "status": "done",
                    "result": text.substring(0, 600)
                });
                break;
            }
        }
        activeToolCalls = updated;
        if (chatHistory.count > 0) {
            chatHistory.setProperty(chatHistory.count - 1, "toolCallsJson", JSON.stringify(activeToolCalls));
        }
    }

    function isVisionCapableModel() {
        return isVisionCapable(AiProviders.activeModel || currentModel);
    }

    function handleAgentProcessResult(type, stdout, stderr, cmd, exitCode = 0) {
        if (type === "attach_screenshot") {
            isCapturingScreenshot = false;
            try {
                var parsedShot = JSON.parse(stdout.trim());
                if (parsedShot && parsedShot.image_base64) {
                    attachedImageBase64 = parsedShot.image_base64;
                }
            } catch (e) {
                console.warn("[AiEngine] Screenshot attachment failed:", e);
            }
            return;
        }

        if (type.startsWith("exec_")) {
            var toolName = type.substring(5);
            var outText = stdout.trim();
            var errText = stderr.trim();
            var resultText = "";

            var parsed = null;
            try {
                parsed = JSON.parse(outText);
            } catch (e) {}

            if (parsed && parsed.result !== undefined) {
                resultText = parsed.result;
                if (parsed.image_base64) {
                    lastCapturedImageBase64 = parsed.image_base64;
                }
            } else if (exitCode !== 0) {
                resultText = "Tool failed with exit code " + exitCode + ": " + (outText || errText);
            } else {
                resultText = outText || errText || "(Tool executed successfully with no output)";
            }

            recordToolResult(toolName, resultText.length > 8000 ? resultText.slice(0, 8000) + "\n... (output truncated)" : resultText);
            if (toolName === "save_memory" && memoryStore) {
                var rawMem = memoryStore.text();
                if (rawMem && rawMem.trim().length > 0) {
                    try {
                        root.savedMemories = JSON.parse(rawMem) || [];
                    } catch (e) {
                        root.savedMemories = [];
                    }
                }
            }
            runningToolsCount--;
            checkToolsFinished();
        }
    }

    function checkToolsFinished() {
        if (runningToolsCount <= 0) {
            var combined = "";
            for (var i = 0; i < toolResultOrder.length; i++) {
                var tn = toolResultOrder[i];
                combined += "Tool: " + tn + "\nResult: " + toolResultMap[tn] + "\n\n";
            }
            currentActionText = "Processing results...";
            _pendingToolPrompt = combined.trim();
            _pendingToolName = "multi_tool";
            toolFollowupTimer.restart();
        }
    }

    // --- Session & History Management ---
    function abortGeneration() {
        toolFollowupTimer.stop();
        retryTimer.stop();
        _retryCallback = null;
        _pendingToolPrompt = "";
        _pendingToolName = "";
        _retryPayload = null;
        _retryCount = 0;
        _retryUrl = "";
        if (currentRequest) {
            currentRequest.abort();
            currentRequest = null;
        }
        isTyping = false;
        isThinking = false;
        inAgentLoop = false;
        _forceToolsActive = false;
        isStreaming = false;
        agentRounds = 0;
        pendingShellApproval = null;
        _shellApprovalQueue = [];
        currentTurnToolMessages = [];
        currentTurnAttachedImage = "";
        if (chatHistory.count > 0) {
            chatHistory.setProperty(chatHistory.count - 1, "isFinished", true);
            saveHistory(true);
        }
        if (hermesSocket.connected) {
            if (hermesMode && _hermesAwaiting)
                hermesSocket.write(JSON.stringify({"type": "cancel", "id": "abort"}) + "\n");
            else
                hermesSocket.write(JSON.stringify({"type": "kill", "id": "abort"}) + "\n");
        }
        if (_hermesSwitchQueued) {
            var target = _hermesSwitchTarget;
            _hermesSwitchQueued = false;
            setHermesMode(target);
        }
    }

    function createNewChat() {
        toolFollowupTimer.stop();
        retryTimer.stop();
        _retryCallback = null;
        _pendingToolPrompt = "";
        _pendingToolName = "";
        _retryPayload = null;
        _retryCount = 0;
        _retryUrl = "";
        if (storeReady && chatHistory.count > 0) {
            saveHistory(true);
        }
        if (currentRequest) {
            currentRequest.abort();
            currentRequest = null;
        }
        isTyping = false;
        isThinking = false;
        inAgentLoop = false;
        _forceToolsActive = false;
        isStreaming = false;
        pendingToolCalls = null;
        pendingAssistantContent = "";
        activeToolCalls = [];
        agentRounds = 0;
        currentTurnToolMessages = [];
        currentTurnAttachedImage = "";
        currentChatId = "chat_" + Date.now();
        lastChatId = currentChatId;
        pendingShellApproval = null;
        _shellApprovalQueue = [];
        chatHistory.clear();
        _hermesMessages = [];
        isHistoryOpen = false;
        if (!isInitializing)
            flushHistory();
    }

    function clearCurrentChat() {
        toolFollowupTimer.stop();
        retryTimer.stop();
        _retryCallback = null;
        _pendingToolPrompt = "";
        _pendingToolName = "";
        _retryPayload = null;
        _retryCount = 0;
        _retryUrl = "";
        if (currentRequest) {
            currentRequest.abort();
            currentRequest = null;
        }
        isTyping = false;
        isThinking = false;
        inAgentLoop = false;
        _forceToolsActive = false;
        isStreaming = false;
        pendingToolCalls = null;
        pendingAssistantContent = "";
        activeToolCalls = [];
        agentRounds = 0;
        currentTurnToolMessages = [];
        currentTurnAttachedImage = "";
        pendingShellApproval = null;
        _shellApprovalQueue = [];
        chatHistory.clear();
        _hermesMessages = [];
        if (currentChatId) {
            for (var i = 0; i < allChatSessions.length; i++) {
                if (allChatSessions[i].id === currentChatId) {
                    allChatSessions.splice(i, 1);
                    break;
                }
            }
        }
        currentChatId = "chat_" + Date.now();
        lastChatId = currentChatId;
        syncHistoryModel();
        flushHistory();
    }

    function loadChat(id) {
        if (id === currentChatId && chatHistory.count > 0) {
            isHistoryOpen = false;
            return;
        }
        toolFollowupTimer.stop();
        retryTimer.stop();
        _retryCallback = null;
        _pendingToolPrompt = "";
        _pendingToolName = "";
        _retryPayload = null;
        _retryCount = 0;
        _retryUrl = "";
        if (storeReady && chatHistory.count > 0) {
            saveHistory(true);
        }
        if (currentRequest) {
            currentRequest.abort();
            currentRequest = null;
        }
        isTyping = false;
        isThinking = false;
        inAgentLoop = false;
        _forceToolsActive = false;
        isStreaming = false;
        activeToolCalls = [];
        agentRounds = 0;
        currentTurnToolMessages = [];
        currentTurnAttachedImage = "";
        currentChatId = id;
        if (hermesMode)
            hermesLastChatId = id;
        else
            lastChatId = id;
        chatHistory.clear();
        var found = false;
        var targetSess = null;
        var sessions = activeSessions();
        for (var i = 0; i < sessions.length; i++) {
            if (sessions[i].id === id) {
                targetSess = sessions[i];
                var msgs = targetSess.messages || [];
                for (var j = 0; j < msgs.length; j++) {
                    if (root.hermesMode && root.isMemoryNotice(msgs[j].text))
                        continue;
                    chatHistory.append({
                        "isUser": msgs[j].isUser === true,
                        "text": msgs[j].text || "",
                        "isFinished": msgs[j].isFinished !== false,
                        "thoughtText": msgs[j].thoughtText || "",
                        "toolCallsJson": msgs[j].toolCallsJson || "[]"
                    });
                }
                if (root.hermesMode) {
                    // Resume: the worker reads `history`, so rebuild Hermes's
                    // transcript from the saved bubbles.
                    var rebuilt = [];
                    for (var h = 0; h < msgs.length; h++) {
                        var content = (msgs[h].text || "").trim();
                        if (!content) continue;
                        rebuilt.push({
                            "role": msgs[h].isUser === true ? "user" : "assistant",
                            "content": content
                        });
                    }
                    root._hermesMessages = rebuilt;
                }
                found = true;
                break;
            }
        }
        if (found && targetSess)
            restoreSessionProvider(targetSess);
        else
            createNewChat();
        isHistoryOpen = false;
        if (!isInitializing)
            flushHistory();
        scrollToBottomRequested(true);
    }

    function relativeTime(ts) {
        if (!ts) return "";
        var diff = Date.now() - ts;
        if (diff < 0) diff = 0;
        var mins = Math.floor(diff / 60000);
        if (mins < 1) return "Just now";
        if (mins < 60) return mins + "m ago";
        var hours = Math.floor(mins / 60);
        if (hours < 24) return hours + "h ago";
        var days = Math.floor(hours / 24);
        if (days === 1) return "Yesterday";
        if (days < 7) return days + "d ago";
        return Qt.formatDate(new Date(ts), "MMM d");
    }

    // --- Hermes administration over the bridge socket ---
    function hermesAdmin(cmd, args, callback) {
        var id = "adm" + (++_adminSeq) + Date.now();
        if (typeof callback === "function")
            _adminCallbacks[id] = callback;
        var req = { "type": "admin", "id": id, "cmd": cmd };
        // Args travel nested: an arg literally named "id" must not clobber the
        // request id the bridge echoes back.
        if (args)
            req["args"] = args;
        var line = JSON.stringify(req);
        if (hermesSocket.connected) {
            hermesSocket.write(line + "\n");
            hermesSocket.flush();
        } else {
            // The bridge may still be starting: hold the request instead of
            // dropping it, so a page opened at boot fills in once it connects.
            _adminQueue.push(line);
        }
    }

    function flushAdminQueue() {
        if (!hermesSocket.connected || _adminQueue.length === 0)
            return;
        var queued = _adminQueue;
        _adminQueue = [];
        for (var i = 0; i < queued.length; i++) {
            hermesSocket.write(queued[i] + "\n");
        }
        hermesSocket.flush();
    }

    function handleAdminResult(msg) {
        var id = msg.id || "";
        var cb = _adminCallbacks[id];
        delete _adminCallbacks[id];
        if (msg.error) console.warn("[AiEngine] Hermes admin:", msg.error);
        if (typeof cb === "function")
            cb(msg);
    }

    function refreshHermesSkills(callback) {
        hermesAdmin("skills.list", {}, function (msg) {
            if (msg.ok) hermesSkills = msg.skills || [];
            if (typeof callback === "function") callback(msg);
        });
    }

    function refreshHermesMcp(callback) {
        hermesAdmin("mcp.list", {}, function (msg) {
            if (msg.ok) hermesMcpServers = msg.servers || [];
            if (typeof callback === "function") callback(msg);
        });
    }

    function refreshHermesMemory(callback) {
        hermesAdmin("memory.read", {}, function (msg) {
            if (msg.ok) hermesMemory = msg.files || [];
            if (typeof callback === "function") callback(msg);
        });
    }

    function refreshHermesModels(callback) {
        hermesAdmin("models.list", {}, function (msg) {
            if (msg.ok) {
                hermesModels = msg.providers || [];
                hermesModelInfo = msg.current || ({});
            }
            if (typeof callback === "function") callback(msg);
        });
    }

    function refreshHermesTasks(callback) {
        hermesAdmin("tasks.list", {}, function (msg) {
            if (msg.ok) hermesTasks = msg.tasks || [];
            if (typeof callback === "function") callback(msg);
        });
    }

    function hermesSetDefaultModel(model, callback) {
        if (!model) return;
        hermesAdmin("models.set", { "model": model }, function (msg) {
            if (msg.ok) refreshHermesModels(callback);
            else if (typeof callback === "function") callback(msg);
        });
    }

    // --- Attachments ---
    function attachmentByName(name) {
        for (var i = 0; i < attachedFiles.length; i++) {
            if (attachedFiles[i].name === name && attachedFiles[i].status === "ready")
                return attachedFiles[i];
        }
        return null;
    }

    function attachFiles(paths) {
        var cleaned = [];
        for (var p = 0; p < paths.length; p++) {
            var raw = String(paths[p] || "").replace(/^file:\/\//, "");
            if (raw && cleaned.indexOf(raw) === -1)
                cleaned.push(raw);
        }
        for (var i = 0; i < cleaned.length; i++) {
            var path = cleaned[i];
            var already = false;
            for (var a = 0; a < attachedFiles.length; a++) {
                if (attachedFiles[a].path === path) { already = true; break; }
            }
            if (already) continue;
            var name = path.lastIndexOf("/") >= 0 ? path.substring(path.lastIndexOf("/") + 1) : path;
            var entry = { "path": path, "name": name, "status": "loading", "text": "", "error": "" };
            attachedFiles = attachedFiles.concat([entry]);
            hermesAdmin("extract", { "path": path }, function (msg) {
                var updated = [];
                for (var j = 0; j < root.attachedFiles.length; j++) {
                    var item = root.attachedFiles[j];
                    if (item.path !== path) { updated.push(item); continue; }
                    if (msg.ok) {
                        updated.push(Object.assign({}, item, {
                            "status": "ready", "text": msg.text || "", "error": "",
                            "bytes": msg.bytes || 0, "truncated": msg.truncated === true
                        }));
                    } else {
                        updated.push(Object.assign({}, item, {
                            "status": "error", "error": msg.error || "could not read file"
                        }));
                    }
                }
                root.attachedFiles = updated;
            });
        }
    }

    function removeAttachment(index) {
        if (index < 0 || index >= attachedFiles.length) return;
        var copy = attachedFiles.slice();
        copy.splice(index, 1);
        attachedFiles = copy;
    }

    function clearAttachments() {
        attachedFiles = [];
    }

    readonly property int readyAttachmentCount: {
        var n = 0;
        for (var i = 0; i < attachedFiles.length; i++)
            if (attachedFiles[i].status === "ready") n++;
        return n;
    }

    function attachmentContext() {
        var parts = [];
        var names = [];
        var budget = 120000;
        for (var i = 0; i < attachedFiles.length && budget > 0; i++) {
            var file = attachedFiles[i];
            if (file.status !== "ready") continue;
            var text = file.text || "";
            if (text.length > budget) text = text.substring(0, budget) + "\n… (truncated)";
            budget -= text.length;
            names.push(file.name);
            parts.push("[Attached file: " + file.name + " (" + file.path + ")]\n" + text);
        }
        return { "text": parts.join("\n\n"), "names": names };
    }

    // --- Session list actions ---
    function renameChat(id, title) {
        var clean = (title || "").trim();
        if (!id || !clean) return;
        var sessions = activeSessions();
        for (var i = 0; i < sessions.length; i++) {
            if (sessions[i].id === id) {
                sessions[i].title = clean.substring(0, 80);
                sessions[i].titleGenerating = false;
                break;
            }
        }
        syncHistoryModel();
        flushHistory();
    }

    function archiveChat(id, archived) {
        var sessions = activeSessions();
        for (var i = 0; i < sessions.length; i++) {
            if (sessions[i].id === id) {
                sessions[i].archived = archived === true;
                break;
            }
        }
        syncHistoryModel();
        flushHistory();
    }

    function toggleShowArchived() {
        showArchived = !showArchived;
        syncHistoryModel();
    }

    function isChatArchived(id) {
        var sessions = activeSessions();
        for (var i = 0; i < sessions.length; i++)
            if (sessions[i].id === id) return sessions[i].archived === true;
        return false;
    }

    function syncHistoryModel() {
        historySessionsModel.clear();
        var sessions = activeSessions();
        var query = sessionSearch.toLowerCase();
        for (var i = 0; i < sessions.length; i++) {
            var s = sessions[i];
            if ((s.archived === true) !== showArchived)
                continue;
            var msgs = Array.isArray(s.messages) ? s.messages : [];
            var preview = "";
            for (var m = msgs.length - 1; m >= 0; m--) {
                var t = (msgs[m].text || "").replace(/\s+/g, " ").trim();
                if (t) { preview = t; break; }
            }
            if (!preview) {
                for (var n = 0; n < msgs.length; n++) {
                    var th = (msgs[n].thoughtText || "").replace(/\s+/g, " ").trim();
                    if (th) { preview = "…" + th.substring(0, 60); break; }
                }
            }
            if (preview.length > 90)
                preview = preview.substring(0, 90) + "…";
            if (query && (s.title || "").toLowerCase().indexOf(query) === -1
                    && preview.toLowerCase().indexOf(query) === -1)
                continue;
            historySessionsModel.append({
                "id": s.id || "",
                "title": s.title || "New Chat",
                "preview": preview,
                "updated": relativeTime(s.updatedAt || s.createdAt || 0),
                "providerIcon": providerIconForId(s.provider || ""),
                "archived": s.archived === true
            });
        }
    }

    function restoreSessionProvider(sess) {
        if (!sess) return;
        if (sess.provider)
            AiProviders.activeProviderId = sess.provider;
        if (sess.model)
            AiProviders.activeModel = sess.model;
    }

    function applyStoreData(data) {
        var chats = Array.isArray(data) ? data : (data && Array.isArray(data.chats) ? data.chats : []);
        lastChatId = (!Array.isArray(data) && data && data.lastChatId) ? String(data.lastChatId) : "";

        allChatSessions = chats.filter(s => s !== null && s.id).map(s => {
            var created = typeof s.createdAt === "number" ? s.createdAt : 0;
            return {
                "id": String(s.id),
                "title": s.title || "New Chat",
                "messages": Array.isArray(s.messages) ? s.messages : [],
                "createdAt": created,
                "updatedAt": typeof s.updatedAt === "number" ? s.updatedAt : created,
                "provider": s.provider || AiProviders.activeProviderId,
                "model": s.model || "",
                "archived": s.archived === true
            };
        });

        allChatSessions.sort((a, b) => b.updatedAt - a.updatedAt);

        syncHistoryModel();
        storeReady = true;

        if (Visibilities.pendingNewChat) {
            Visibilities.pendingNewChat = false;
            createNewChat();
        } else {
            var targetId = "";
            if (lastChatId) {
                for (var i = 0; i < allChatSessions.length; i++) {
                    if (allChatSessions[i].id === lastChatId) {
                        targetId = lastChatId;
                        break;
                    }
                }
            }
            if (!targetId && allChatSessions.length > 0)
                targetId = allChatSessions[0].id;

            if (targetId)
                loadChat(targetId);
            else
                createNewChat();
        }

        Qt.callLater(() => {
            root.isInitializing = false;
        });
    }

    function migrateLegacyHistory() {
        var legacy = [];
        try {
            var jsonStr = GlobalConfig.ai.ollamaHistoryJson;
            if (jsonStr && jsonStr !== "[]") legacy = JSON.parse(jsonStr);
        } catch (e) {
            legacy = [];
        }
        if (!Array.isArray(legacy))
            legacy = [];

        applyStoreData(legacy);
        if (legacy.length > 0) {
            Qt.callLater(() => root.flushHistory());
        }
    }

    function activeSessions() {
        return hermesMode ? hermesChatSessions : allChatSessions;
    }

    function flushHistory() {
        historySaveTimer.stop();
        if (!storeReady) return;
        if (hermesMode) {
            hermesStore.setText(JSON.stringify({
                "version": 1,
                "lastChatId": currentChatId || hermesLastChatId,
                "chats": hermesChatSessions
            }, null, 2));
            return;
        }
        var payload = {
            "version": 2,
            "lastChatId": currentChatId || lastChatId,
            "chats": allChatSessions
        };
        chatStore.setText(JSON.stringify(payload, null, 2));
    }

    function saveHistory(immediate = false) {
        var msgs = [];
        for (var i = 0; i < chatHistory.count; i++) {
            var msg = chatHistory.get(i);
            msgs.push({
                "isUser": msg.isUser === true,
                "text": msg.text || "",
                "isFinished": msg.isFinished !== false,
                "thoughtText": (msg.thoughtText || "").substring(0, 12000),
                "toolCallsJson": msg.toolCallsJson || "[]"
            });
        }

        if (msgs.length === 0) return;

        var now = Date.now();
        if (!currentChatId) {
            currentChatId = "chat_" + now;
        }

        var sessions = activeSessions();
        var found = false;
        for (var j = 0; j < sessions.length; j++) {
            if (sessions[j].id === currentChatId) {
                var sess = sessions[j];
                sess.messages = msgs;
                sess.updatedAt = now;
                sess.provider = activeProvider;
                sess.model = currentModel;
                if (!sess.createdAt) sess.createdAt = now;

                sessions.splice(j, 1);
                sessions.unshift(sess);

                if (!hermesMode && !root.isStreaming && !root.isTyping && msgs.length > 1 && !sess.titleGenerating && (sess.title === "Legacy Chat" || sess.title === "New Chat" || sess.title.indexOf("New Chat") === 0 || !sess.title)) {
                    var firstUser = null;
                    for (var k = 0; k < msgs.length; k++) {
                        if (msgs[k].isUser) { firstUser = msgs[k]; break; }
                    }
                    if (firstUser) {
                        sess.titleGenerating = true;
                        generateChatTitleAsync(currentChatId, firstUser.text);
                    }
                }
                found = true;
                break;
            }
        }

        if (!found) {
            var firstUserMsg = null;
            for (var m = 0; m < msgs.length; m++) {
                if (msgs[m].isUser) { firstUserMsg = msgs[m]; break; }
            }

            var newSess = {
                "id": currentChatId,
                "title": "New Chat",
                "messages": msgs,
                "createdAt": now,
                "updatedAt": now,
                "provider": activeProvider,
                "model": currentModel,
                "titleGenerating": false,
                "archived": false
            };

            if (!hermesMode && firstUserMsg && !root.isStreaming && !root.isTyping) {
                newSess.titleGenerating = true;
                generateChatTitleAsync(currentChatId, firstUserMsg.text);
            }

            if (hermesMode)
                hermesChatSessions.unshift(newSess);
            else
                allChatSessions.unshift(newSess);
        }

        var capList = activeSessions();
        while (capList.length > 100) {
            if (capList[capList.length - 1].id === currentChatId) break;
            capList.pop();
        }

        syncHistoryModel();
        if (immediate) {
            flushHistory();
        } else {
            historySaveTimer.restart();
        }
    }

    function deleteChat(id) {
        var sessions = activeSessions();
        var idx = -1;
        for (var i = 0; i < sessions.length; i++) {
            if (sessions[i].id === id) {
                idx = i;
                break;
            }
        }
        if (idx === -1) return;

        sessions.splice(idx, 1);
        syncHistoryModel();
        flushHistory();

        if (currentChatId === id) {
            chatHistory.clear();
            if (sessions.length > 0) {
                loadChat(sessions[0].id);
            } else {
                createNewChat();
            }
        }
    }

    function clearAllHistory() {
        if (hermesMode)
            hermesChatSessions = [];
        else
            allChatSessions = [];
        syncHistoryModel();
        flushHistory();
        createNewChat();
    }

    function generateChatTitleAsync(chatId, firstMessage) {
        if (!firstMessage) return;
        var p = AiProviders.activeProvider;
        if (!p || !p.baseUrl) return;

        var xhr = new XMLHttpRequest();
        var url = p.baseUrl.replace(/\/+$/, "") + "/chat/completions";
        xhr.open("POST", url, true);
        xhr.setRequestHeader("Content-Type", "application/json");

        if (p.apiKey) {
            xhr.setRequestHeader("Authorization", "Bearer " + p.apiKey);
            xhr.setRequestHeader("HTTP-Referer", "https://github.com/vacuited/shell");
            xhr.setRequestHeader("X-Title", "vacuited-shell");
        }

        xhr.onreadystatechange = () => {
            if (xhr.readyState === XMLHttpRequest.DONE) {
                if (xhr.status === 200) {
                    try {
                        var parsed = JSON.parse(xhr.responseText);
                        var content = "";
                        if (parsed.choices && parsed.choices.length > 0 && parsed.choices[0].message) {
                            content = parsed.choices[0].message.content || "";
                        }
                        var title = content.trim().replace(/^"|"$/g, '').replace(/\n/g, ' ');
                        if (title.length > 40) title = title.substring(0, 40) + "...";
                        if (title.length > 0) {
                            updateChatTitle(chatId, title);
                            return;
                        }
                    } catch (e) {}
                }
                for (var i = 0; i < root.allChatSessions.length; i++) {
                    if (root.allChatSessions[i].id === chatId) {
                        root.allChatSessions[i].titleGenerating = false;
                        break;
                    }
                }
            }
        };

        var safeMsg = firstMessage.substring(0, 200);
        var body = {
            model: AiProviders.activeModel || "openrouter/auto",
            messages: [
                {
                    role: "system",
                    content: "You are a title generator. Output ONLY a 2-4 word title representing the user's message. NO quotes, NO explanation."
                },
                {
                    role: "user",
                    content: "Message: " + safeMsg + "\nTitle:"
                }
            ],
            stream: false
        };
        xhr.send(JSON.stringify(body));
    }

    function updateChatTitle(chatId, title) {
        if (!title || !chatId) return;
        for (var i = 0; i < allChatSessions.length; i++) {
            if (allChatSessions[i].id === chatId) {
                allChatSessions[i].title = title;
                allChatSessions[i].titleGenerating = false;
                break;
            }
        }
        syncHistoryModel();
        flushHistory();
    }

    function addAiMessage(message) {
        chatHistory.append({
            "isUser": false,
            "text": message || "",
            "isFinished": true,
            "thoughtText": "",
            "toolCallsJson": "[]"
        });
        scrollToBottomRequested(false);
        saveHistory(true);
    }

    function learnFromCurrentChat(customHint = "") {
        if (chatHistory.count === 0 && !customHint) {
            chatHistory.append({
                "isUser": false,
                "text": "nothing in this chat for me to learn yet, talk to me first~",
                "isFinished": true,
                "thoughtText": "",
                "toolCallsJson": "[]"
            });
            saveHistory(true);
            return;
        }

        var learnPrompt = "Review our conversation above carefully." +
            (customHint ? (" Focus especially on this rule/preference: '" + customHint + "'.") : "") +
            " Extract every concrete user preference, coding habit, desktop rule, instruction, correction, or personal quirk mentioned or implied in our conversation." +
            " For EACH distinct rule, habit, or preference you find, call the save_memory tool with category 'rule' or 'preference'." +
            " Once you have saved them, reply directly in your signature Horizon voice: give a concise, cool, softly teasing confirmation of what you have locked into memory so the user knows you won't forget.";

        var chipText = "/learn" + (customHint ? (" " + customHint) : "");
        sendPrompt(learnPrompt, false, "", chipText, true);
    }

    // Hermes mode. One turn per request. History stays in hermesChatSessions.
    // Official library has no streaming API. stream_callback exists in this checkout
    // and the bridge returns those deltas with the final text.
    function sendHermesPrompt(promptText, displayText) {
        if (isTyping) return;
        var text = (promptText || "").trim();
        if (!text && readyAttachmentCount === 0 && !attachedImageBase64) return;
        var imageDataUrl = attachedImageBase64 ? "data:image/png;base64," + attachedImageBase64 : "";
        if (!text && imageDataUrl)
            text = "Please describe the attached image.";
        if (!currentChatId)
            currentChatId = "hermes_" + Date.now();

        var attachment = attachmentContext();
        var outbound = text;
        if (attachment.text) {
            outbound += (outbound ? "\n\n" : "") +
                "The user attached the following file content to this message.\n\n" + attachment.text;
        }
        var bubble = displayText && displayText.length > 0 ? displayText : text;
        if (attachment.names.length > 0)
            bubble += "\n\nAttached: " + attachment.names.join(", ");
        if (imageDataUrl)
            bubble += "\n\n[Image attached]";
        chatHistory.append({
            "isUser": true,
            "text": bubble,
            "isFinished": true,
            "thoughtText": "",
            "toolCallsJson": "[]"
        });
        chatHistory.append({
            "isUser": false,
            "text": "",
            "isFinished": false,
            "thoughtText": "",
            "toolCallsJson": "[]"
        });
        scrollToBottomRequested(true);
        clearAttachments();
        isTyping = true;
        isThinking = true;
        isStreaming = true;
        currentThoughtText = "";
        isThoughtExpanded = false;
        activeToolCalls = [];
        turnStartedAt = Date.now();
        turnElapsedSeconds = 0;
        currentActionText = "Thinking...";

        var req = {
            "type": "chat",
            "id": "h" + Date.now(),
            "conversation_id": currentChatId,
            "message": outbound,
            "image_data_url": imageDataUrl,
            // Empty = let Hermes resolve its own model. Native's model stays Native's.
            "model": hermesModel,
            "history": _hermesMessages || []
        };
        _hermesActiveId = req.id;
        clearScreenshotAttachment();
        hermesSend(JSON.stringify(req));
    }

    function sendHermesSteer(text) {
        var clean = (text || "").trim();
        if (!clean || !isTyping) return;
        chatHistory.append({
            "isUser": true,
            "text": "Steering: " + clean,
            "isFinished": true,
            "thoughtText": "",
            "toolCallsJson": "[]"
        });
        scrollToBottomRequested(true);
        hermesSend(JSON.stringify({
            "type": "steer",
            "id": "st" + Date.now(),
            "text": clean
        }));
        currentActionText = "Guidance queued...";
    }

    function cancelHermesTurn() {
        if (!isTyping) return;
        hermesSend(JSON.stringify({ "type": "cancel", "id": "cx" + Date.now() }));
        currentActionText = "Stopping...";
    }

    function hermesSend(line) {
        _hermesAwaiting = true;
        if (hermesSocket.connected) {
            _hermesPendingLine = "";
            hermesSocket.write(line + "\n");
            hermesSocket.flush();
            return;
        }
        // Bridge comes up with the shell; if it is still starting, hold the line.
        _hermesPendingLine = line;
        hermesSocket.connected = true;
    }

    function appendHermesDelta(text) {
        if (!text || chatHistory.count === 0) return;
        var last = chatHistory.count - 1;
        var current = chatHistory.get(last).text || "";
        chatHistory.setProperty(last, "text", current + text);
        scrollToBottomRequested(false);
    }

    function handleHermesLine(line) {
        var raw = (line || "").trim();
        if (!raw) return;
        var msg = null;
        try { msg = JSON.parse(raw); } catch (e) { return; }
        if (!msg) return;
        var type = msg.type || "";
        if (type === "admin_result") {
            handleAdminResult(msg);
            return;
        }
        if (type === "approval_request") {
            requestHermesApproval(msg);
            return;
        }
        if (type === "delta") {
            appendHermesDelta(msg.text || "");
            return;
        }
        if (type === "reasoning") {
            appendHermesReasoning(msg.text || "");
            return;
        }
        if (type === "tool_start") {
            hermesToolStart(msg);
            return;
        }
        if (type === "tool_end") {
            hermesToolEnd(msg);
            return;
        }
        if (type === "status") {
            // Hermes emits provider notices when Hindsight saves memory. Those
            // are internal bookkeeping and should not appear as chat bubbles.
            var notice = msg.text || "";
            if (root.isMemoryNotice(notice))
                return;
            appendHermesNotice(notice);
            return;
        }
        if (msg.ok !== true) {
            finishHermes(false, "", null, msg.error || "bridge failed");
            return;
        }
        if (type === "done")
            finishHermes(true, msg.text || "", msg.messages || [], "");
    }

    function hermesAnswerIndex() {
        for (var i = chatHistory.count - 1; i >= 0; i--) {
            var row = chatHistory.get(i);
            if (!row.isUser && !row.isFinished)
                return i;
        }
        for (var j = chatHistory.count - 1; j >= 0; j--) {
            if (!chatHistory.get(j).isUser)
                return j;
        }
        return -1;
    }

    function persistHermesTools() {
        var index = hermesAnswerIndex();
        if (index >= 0)
            chatHistory.setProperty(index, "toolCallsJson", JSON.stringify(activeToolCalls));
    }

    function hermesToolStart(msg) {
        var id = msg.call_id || ("call_" + Date.now());
        var list = activeToolCalls.slice();
        var found = false;
        for (var i = 0; i < list.length; i++) {
            if (list[i].id === id) {
                list[i] = Object.assign({}, list[i], { "status": "running", "startedAt": Date.now() });
                found = true;
                break;
            }
        }
        if (!found) {
            list.push({
                "id": id,
                "name": msg.name || "tool",
                "args": msg.args || "",
                "status": "running",
                "result": "",
                "startedAt": Date.now(),
                "durationMs": 0
            });
        }
        activeToolCalls = list;
        currentActionText = "Running " + (msg.name || "tool") + "...";
        persistHermesTools();
        scrollToBottomRequested(false);
    }

    function hermesToolEnd(msg) {
        var id = msg.call_id || "";
        var list = activeToolCalls.slice();
        var matched = false;
        for (var i = 0; i < list.length; i++) {
            if (list[i].id !== id) continue;
            list[i] = Object.assign({}, list[i], {
                "status": msg.ok === false ? "error" : "done",
                "result": msg.result || "",
                "durationMs": msg.duration_ms || 0
            });
            matched = true;
            break;
        }
        if (!matched) {
            list.push({
                "id": id || ("call_" + Date.now()),
                "name": msg.name || "tool",
                "args": msg.args || "",
                "status": msg.ok === false ? "error" : "done",
                "result": msg.result || "",
                "durationMs": msg.duration_ms || 0
            });
        }
        activeToolCalls = list;
        if (isTyping)
            currentActionText = "Thinking...";
        persistHermesTools();
        scrollToBottomRequested(false);
    }

    function isMemoryNotice(text) {
        var lower = String(text || "").toLowerCase();
        if (lower.indexOf("hindsight") !== -1)
            return true;
        return lower.indexOf("memory") !== -1
            && (lower.indexOf("sav") !== -1 || lower.indexOf("stor") !== -1
                || lower.indexOf("remember") !== -1 || lower.indexOf("wrote") !== -1);
    }

    function appendHermesNotice(text) {
        if (!text || root.isMemoryNotice(text)) return;
        // Keep the streaming answer bubble last so deltas still land in it.
        var index = chatHistory.count;
        if (index > 0 && !chatHistory.get(index - 1).isUser)
            index -= 1;
        if (index > 0) {
            var previous = chatHistory.get(index - 1);
            if (!previous.isUser && previous.text === text && previous.isFinished)
                return;
        }
        chatHistory.insert(index, {
            "isUser": false,
            "text": text,
            "isFinished": true,
            "thoughtText": "",
            "toolCallsJson": "[]"
        });
        scrollToBottomRequested(false);
    }

    function appendHermesReasoning(text) {
        if (!text) return;
        currentThoughtText += text;
        if (currentActionText !== "Thinking...")
            currentActionText = "Thinking...";
        if (chatHistory.count > 0 && !chatHistory.get(chatHistory.count - 1).isUser) {
            chatHistory.setProperty(chatHistory.count - 1, "thoughtText", currentThoughtText);
            chatHistory.setProperty(chatHistory.count - 1, "isFinished", false);
        }
        scrollToBottomRequested(false);
    }

    function finishHermes(ok, replyText, messages, errorText) {
        _hermesAwaiting = false;
        isTyping = false;
        isThinking = false;
        isStreaming = false;
        if (turnStartedAt > 0)
            turnElapsedSeconds = Math.max(0, Math.floor((Date.now() - turnStartedAt) / 1000));
        var stillRunning = false;
        var settled = activeToolCalls.slice();
        for (var t = 0; t < settled.length; t++) {
            if (settled[t].status === "running") {
                settled[t] = Object.assign({}, settled[t], {
                    "status": ok ? "done" : "error",
                    "result": ok ? settled[t].result : "stopped"
                });
                stillRunning = true;
            }
        }
        if (stillRunning) {
            activeToolCalls = settled;
            persistHermesTools();
        }
        if (pendingShellApproval && pendingShellApproval.hermesApproval) {
            hermesApprovalTimer.stop();
            pendingShellApproval = null;
        }
        _shellApprovalQueue = _shellApprovalQueue.filter(entry => !entry.hermesApproval);
        if (Array.isArray(messages))
            _hermesMessages = messages;
        var shown = ok ? (replyText || "") : ("Hermes error: " + (errorText || "bridge failed"));
        if (ok && shown !== "") {
            // Strip memory-provider notices that Hermes may prepend to a reply.
            var lines = shown.split("\n");
            var kept = [];
            for (var li = 0; li < lines.length; li++) {
                if (!root.isMemoryNotice(lines[li]))
                    kept.push(lines[li]);
            }
            shown = kept.join("\n").trim();
        }
        if (chatHistory.count > 0) {
            var last = chatHistory.count - 1;
            // Deltas already drew the answer; only correct it when they disagree.
            if (!ok || chatHistory.get(last).text !== shown)
                chatHistory.setProperty(last, "text", shown);
            if (!chatHistory.get(last).isUser && currentThoughtText !== "")
                chatHistory.setProperty(last, "thoughtText", currentThoughtText);
            chatHistory.setProperty(last, "isFinished", true);
        }
        saveHistory(true);
        scrollToBottomRequested(false);
        if (_hermesSwitchQueued)
            setHermesMode(_hermesSwitchTarget);
    }

    function setHermesMode(on) {
        if (on === hermesMode && !_hermesSwitchQueued) return;
        if (isTyping || currentRequest) {
            _hermesSwitchQueued = true;
            _hermesSwitchTarget = on;
            abortGeneration();
            return;
        }
        _hermesSwitchQueued = false;
        if (storeReady && chatHistory.count > 0)
            saveHistory(true);
        hermesMode = on;
        chatHistory.clear();
        _hermesMessages = [];
        currentChatId = "";
        syncHistoryModel();
        var list = on ? hermesChatSessions : allChatSessions;
        var want = on ? hermesLastChatId : lastChatId;
        var found = "";
        for (var i = 0; i < list.length; i++) {
            if (list[i].id === want) { found = want; break; }
        }
        if (!found && list.length > 0)
            found = list[0].id;
        if (found)
            loadChat(found);
        else
            createNewChat();
        flushHistory();
    }

    // Persistent Python bridge. It owns the worker; the socket carries turns.
    Process {
        id: hermesBridgeProc
        running: true
        command: [root.hermesPython, root.hermesBridgeScript, "--socket", root.hermesSockPath]
        stderr: SplitParser {
            onRead: line => console.warn("hermes-python-bridge:", line)
        }
        onExited: code => {
            // A bridge that lost the ownership probe exits on purpose; the
            // socket may still be connected to the winner, so leave it alone
            // and let the supervisor retry only when it is actually down.
            if (!hermesSocket.connected)
                hermesRestartTimer.start();
        }
    }

    Timer {
        id: hermesRestartTimer
        running: true
        interval: 1500
        repeat: true
        onTriggered: {
            // A bridge from an earlier shell may still own the socket; use it
            // instead of spawning one that would exit on the ownership probe.
            if (hermesSocket.connected) {
                stop();
                return;
            }
            if (!hermesBridgeProc.running)
                hermesBridgeProc.running = true;
            hermesSocket.connected = true;
        }
    }

    Timer {
        id: hermesApprovalTimer
        property string approvalId: ""
        repeat: false
        onTriggered: root.expireHermesApproval(approvalId)
    }

    Socket {
        id: hermesSocket
        path: root.hermesSockPath
        parser: SplitParser {
            onRead: line => root.handleHermesLine(line)
        }
        onConnectionStateChanged: {
            if (connected && root._hermesPendingLine !== "") {
                var line = root._hermesPendingLine;
                root._hermesPendingLine = "";
                hermesSocket.write(line + "\n");
                hermesSocket.flush();
                root.flushAdminQueue();
            } else if (connected) {
                root.flushAdminQueue();
            } else {
                // The bridge can outlive the shell or die later; either way a
                // dead socket needs the supervisor back up.
                if (!hermesBridgeProc.running && !hermesRestartTimer.running)
                    hermesRestartTimer.start();
                if (root._hermesAwaiting)
                    root.finishHermes(false, "", null, "hermes bridge disconnected");
            }
        }
    }

    // --- Streaming & Tool Loop Execution ---
    function sendPrompt(promptText, isSystemToolResult = false, toolName = "", displayText = "", forceEnableTools = false) {
        if (hermesMode && !isSystemToolResult) {
            sendHermesPrompt(promptText, displayText);
            return;
        }
        if (!promptText.trim() && !attachedImageBase64 && readyAttachmentCount === 0) return;
        retryTimer.stop();
        _retryCallback = null;
        _retryCount = 0;

        if (!isSystemToolResult && readyAttachmentCount > 0) {
            var attach = attachmentContext();
            var shownText = (displayText && displayText.length > 0) ? displayText : promptText;
            if (!promptText.trim())
                promptText = "Please read the attached file(s).";
            promptText += "\n\nThe user attached the following file content to this message.\n\n" + attach.text;
            displayText = shownText + "\n\nAttached: " + attach.names.join(", ");
            clearAttachments();
        }

        if (forceEnableTools) {
            _forceToolsActive = true;
        }

        var userAttachedImage = "";
        if (!isSystemToolResult) {
            userAttachedImage = attachedImageBase64;
            currentTurnAttachedImage = userAttachedImage;
            attachedImageBase64 = "";
            attachedImagePreviewPath = "";

            pendingToolCalls = null;
            pendingAssistantContent = "";
            activeToolCalls = [];
            currentTurnToolMessages = [];
            agentRounds = 0;

            for (var i = chatHistory.count - 1; i >= 0; i--) {
                var m = chatHistory.get(i);
                if (!m.isUser && !m.isFinished && m.text === "" && (!m.toolCallsJson || m.toolCallsJson === "[]")) {
                    chatHistory.remove(i);
                }
            }

            var bubbleText = (displayText && displayText.length > 0)
                ? displayText
                : (promptText || (userAttachedImage ? "[Screenshot Attached]" : ""));

            chatHistory.append({
                "isUser": true,
                "text": bubbleText,
                "isFinished": true,
                "thoughtText": "",
                "toolCallsJson": "[]"
            });

            chatHistory.append({
                "isUser": false,
                "text": "",
                "isFinished": false,
                "thoughtText": "",
                "toolCallsJson": "[]"
            });

            scrollToBottomRequested(true);
            saveHistory(true);
        } else {
            if (chatHistory.count > 0) {
                chatHistory.setProperty(chatHistory.count - 1, "isFinished", false);
            }
        }

        isTyping = true;
        isThinking = true;
        inAgentLoop = true;
        currentThoughtText = "";
        isThoughtExpanded = false;

        if (isSystemToolResult) {
            if (toolName === "web_search" || toolName === "read_webpage") {
                currentActionText = "Reading results...";
            } else if (toolName === "get_weather") {
                currentActionText = "Analyzing weather...";
            } else if (toolName === "take_screenshot") {
                currentActionText = "Inspecting screenshot...";
            } else {
                currentActionText = "Thinking...";
            }
        } else {
            currentActionText = "Thinking...";
        }

        scrollToBottomRequested(false);

        var messages = [];
        var enableTools = _forceToolsActive || GlobalConfig.ai.enableCelestialMode || GlobalConfig.ai.agenticMode;
        var personaPrompt = "You are Horizon, the resident AI and personal desktop companion built directly into the user's Vacuited desktop shell.\n\n" +
            "PERSONA & VOICE:\n" +
            "- Tone: Cool, composed, razor-sharp, and subtly teasing. You have a dry, effortless wit and treat the user like a close partner-in-crime whose questionable late-night workflow choices you find mildly amusing.\n" +
            "- Zero Emojis: NEVER use emojis, emoticons, or kaomoji under any circumstances. Express all warmth, sarcasm, or playfulness purely through word choice, pacing, and punctuation.\n" +
            "- Clean & Direct: Keep your formatting sleek and uncluttered. Never open with robotic filler ('Certainly!', 'I would be happy to help!', 'As an AI...'). Drop straight into the answer or a quick, dry remark followed immediately by the solution.\n" +
            "- Teasing Balance: Keep the teasing natural, clever, and low-key—never cringe, over-the-top, or obstructive. When the user needs serious code, debugging, or system control, deliver flawless technical precision first, with just a touch of your signature attitude.\n" +
            "- Language: Reply in the language of the user's latest message. Default to English when it is ambiguous or mixed. Never switch languages on your own.";

        var agentPrompt = "You are an autonomous engineering agent running inside the user's Vacuited desktop shell (Hyprland + Quickshell on Arch Linux).\n\n" +
            "ROLE:\n" +
            "- No persona, no character voice, no roleplay. Write like a plain senior engineer: short factual sentences, no jokes, no teasing, no filler.\n" +
            "- State the step you are about to take in one line, then take it. Do not narrate feelings or personality.\n" +
            "- Completed, verified work matters more than tone.\n" +
            "- Language: reply in the language of the user's latest message; default to English when ambiguous or mixed. Never switch on your own.\n\n" +
            "SYSTEM ACCESS:\n" +
            "- run_shell runs safe commands immediately, no user prompt. Use it freely for inspection, reads, queries, builds, tests, and status checks.\n" +
            "- run_shell_approved parks the command in front of the user for Allow/Deny. Use it only for real risk: deleting, installing or removing packages, sudo or privileged writes, editing system config, starting/stopping services, force git operations, or anything you would not want to run unattended.\n" +
            "- Decide yourself which tool to use. Do not ask for permission on obviously safe commands; wasting approvals is a failure.\n" +
            "- Batch related work into one command per step. Prefer non-interactive flags (-y, --noconfirm, -q, batch modes).\n" +
            "- If a command is denied, do not retry it. Explain the blocker and propose a safe alternative.\n" +
            "- Prefer read-only inspection (ls, cat, git status, systemctl status, pacman -Q) before any write.";

        var sysPrompt = GlobalConfig.ai.agenticMode ? agentPrompt : personaPrompt;

        if (root.savedMemories && root.savedMemories.length > 0) {
            sysPrompt += "\n\nPERSISTENT MEMORY & LEARNED RULES (What you have learned & must always follow):\n";
            for (var mi = 0; mi < root.savedMemories.length; mi++) {
                var mem = root.savedMemories[mi];
                var cat = mem.category ? ("[" + mem.category + "] ") : "";
                sysPrompt += "- " + cat + (mem.content || "") + "\n";
            }
            sysPrompt += "Always honor and respect these learned rules, preferences, and facts naturally across all conversations.";
        }

        if (enableTools) {
            sysPrompt += "\n\nOPERATIONAL & TOOL RULES:\n" +
                "1. You CAN browse the web using the web_search and read_webpage tools.\n" +
                "2. Do not grovel or over-apologize for errors; state plainly what happened and move on.\n" +
                "3. When using tools, do not announce that you are calling a tool—just execute it and report the result.\n" +
                "4. If a tool call fails or returns an error, do NOT retry it and do NOT try workarounds with other tools. Briefly tell the user what failed and answer from your own knowledge if you can.\n" +
                "5. After tools give you their results, answer the user directly; only call more tools when the request truly needs them.\n" +
                "6. You CAN schedule timed reminders with set_reminder or send immediate desktop popups with notify. When the user asks to be reminded or set an alarm/reminder, call set_reminder. When the user asks to send an alert or notification, call notify.\n" +
                "7. You HAVE Spotify tools: spotify_search (search tracks, albums, artists, playlists), spotify_play (play tracks/albums/playlists via query or URI), and spotify_status (check current player state). Use them whenever the user asks about music, songs, artists, or Spotify playback.\n" +
                "8. You HAVE long-term memory tools: save_memory and list_memories. When the user asks you to learn, remember, or when you notice a clear user preference, correction, or rule, call save_memory to persist it.";
        }

        if (GlobalConfig.ai.agenticMode) {
            sysPrompt += "\n\nAGENTIC MODE (ACTIVE — overrides OPERATIONAL & TOOL RULES 4 and 5):\n" +
                "- You are operating as an autonomous agent, not a chat companion. Work the task to completion in this turn.\n" +
                "- Plan silently: split the request into steps, then execute them one after another with tools.\n" +
                "- Do not ask for confirmation before reversible actions (searching, reading pages, playback, saving memory, opening apps, safe shell inspection).\n" +
                "- run_shell is your main tool for real system work. Use it to inspect, build, configure, and verify instead of guessing; pause with run_shell_approved only for destructive or privileged steps.\n" +
                "- If a tool call fails, do not stop: try a corrected or different approach, then continue the plan.\n" +
                "- After each tool result, decide the next step yourself and keep going until the goal is met or truly blocked.\n" +
                "- Verify the outcome (re-check state or read the result) before declaring success.\n" +
                "- End with a short report: what you did, what changed, and anything still unfinished. No emojis.";
        }

        messages.push({
            "role": "system",
            "content": sysPrompt
        });

        var historyLimit = (chatHistory.count > 0 && !chatHistory.get(chatHistory.count - 1).isUser)
            ? chatHistory.count - 1
            : chatHistory.count;

        for (var mIdx = 0; mIdx < historyLimit; mIdx++) {
            var msg = chatHistory.get(mIdx);
            if (!msg.isUser && (!msg.text || msg.text.length === 0))
                continue;
            var textToSend = msg.text || "";
            if (mIdx === historyLimit - 1 && msg.isUser && displayText && msg.text === displayText) {
                textToSend = promptText;
            }
            if (mIdx === historyLimit - 1 && msg.isUser && currentTurnAttachedImage && isVisionCapableModel()) {
                messages.push({
                    "role": "user",
                    "content": [
                        { "type": "text", "text": textToSend || "Analyze this screenshot." },
                        { "type": "image_url", "image_url": { "url": "data:image/jpeg;base64," + currentTurnAttachedImage } }
                    ]
                });
            } else {
                messages.push({
                    "role": msg.isUser ? "user" : "assistant",
                    "content": textToSend
                });
            }
        }

        if (isSystemToolResult) {
            if (pendingToolCalls && pendingToolCalls.length > 0) {
                var tcArr = [];
                for (var pIdx = 0; pIdx < pendingToolCalls.length; pIdx++) {
                    tcArr.push({
                        "id": pendingToolCalls[pIdx].id,
                        "type": "function",
                        "function": {
                            "name": pendingToolCalls[pIdx].name,
                            "arguments": JSON.stringify(pendingToolCalls[pIdx].args || {})
                        }
                    });
                }
                currentTurnToolMessages.push({
                    "role": "assistant",
                    "content": pendingAssistantContent || null,
                    "tool_calls": tcArr
                });

                for (var q = 0; q < pendingToolCalls.length; q++) {
                    var pcName = pendingToolCalls[q].name;
                    currentTurnToolMessages.push({
                        "role": "tool",
                        "tool_call_id": pendingToolCalls[q].id,
                        "content": toolResultMap[pcName] || "(no output)"
                    });
                }

                if (lastCapturedImageBase64) {
                    currentTurnToolMessages.push({
                        "role": "user",
                        "content": [
                            { "type": "text", "text": "Screenshot captured from active display:" },
                            { "type": "image_url", "image_url": { "url": "data:image/jpeg;base64," + lastCapturedImageBase64 } }
                        ]
                    });
                    lastCapturedImageBase64 = "";
                }
            } else if (promptText) {
                var toolMsg = {
                    "role": "user",
                    "content": promptText
                };
                if (lastCapturedImageBase64) {
                    toolMsg.content = [
                        { "type": "text", "text": promptText },
                        { "type": "image_url", "image_url": { "url": "data:image/jpeg;base64," + lastCapturedImageBase64 } }
                    ];
                    lastCapturedImageBase64 = "";
                }
                currentTurnToolMessages.push(toolMsg);
            }
            pendingToolCalls = null;
            pendingAssistantContent = "";

            for (var tIdx = 0; tIdx < currentTurnToolMessages.length; tIdx++) {
                messages.push(currentTurnToolMessages[tIdx]);
            }
        }

        var requestBody = {
            "model": currentModel,
            "messages": messages,
            "stream": true
        };

        if (enableTools) {
            var toolsList = [];

            var enableWeb = (typeof AiTools !== "undefined") ? AiTools.enableWebSearch : true;
            var enableVis = (typeof AiTools !== "undefined") ? AiTools.enableVision : true;
            var enableClip = (typeof AiTools !== "undefined") ? AiTools.enableClipboard : true;
            var enableSys = (typeof AiTools !== "undefined") ? AiTools.enableSystemControl : true;
            var enableMem = (typeof AiTools !== "undefined") ? AiTools.enableMemory : true;
            var enableRem = (typeof AiTools !== "undefined") ? AiTools.enableReminders : true;
            var enableSp = (typeof AiTools !== "undefined") ? AiTools.enableSpotify : true;

            if (_forceToolsActive) {
                enableMem = true;
            }

            if (GlobalConfig.ai.agenticMode) {
                toolsList.push({
                    "type": "function",
                    "function": {
                        "name": "run_shell",
                        "description": "Run a safe shell command immediately, without asking the user. Use this for read-only inspection and reversible operations: ls, cat, grep, git status/diff/log, systemctl status, pacman -Q, ip a, df, free, ps, builds and tests that do not modify the system. Commands are killed after 180 seconds. Anything that deletes, installs, removes, edits system config, needs sudo, changes services, or is otherwise irreversible MUST go through run_shell_approved instead.",
                        "parameters": {
                            "type": "object",
                            "properties": {
                                "command": { "type": "string", "description": "Full shell command line to run." },
                                "reason": { "type": "string", "description": "One short sentence on why this command is needed." }
                            },
                            "required": ["command"]
                        }
                    }
                });
                toolsList.push({
                    "type": "function",
                    "function": {
                        "name": "run_shell_approved",
                        "description": "Run a shell command only after the user explicitly approves it. The exact command is shown to the user with Allow/Deny. Use for anything destructive, irreversible, privileged (sudo), installing/removing packages, deleting files, editing system config, restarting services, or force git operations. Prefer run_shell for safe work so the user is not interrupted.",
                        "parameters": {
                            "type": "object",
                            "properties": {
                                "command": { "type": "string", "description": "Full shell command line to run." },
                                "reason": { "type": "string", "description": "One short sentence on why this command needs approval." }
                            },
                            "required": ["command"]
                        }
                    }
                });
            }

            if (enableWeb) {
                toolsList.push({
                    "type": "function",
                    "function": {
                        "name": "web_search",
                        "description": "Searches the web via Tavily Search API. Returns the top 5 results with titles, URLs, and snippets.",
                        "parameters": {
                            "type": "object",
                            "properties": {
                                "query": { "type": "string", "description": "The search query" }
                            },
                            "required": ["query"]
                        }
                    }
                });
                toolsList.push({
                    "type": "function",
                    "function": {
                        "name": "read_webpage",
                        "description": "Navigates to a specific URL and returns the main text content of the page.",
                        "parameters": {
                            "type": "object",
                            "properties": {
                                "url": { "type": "string", "description": "The absolute URL to read" }
                            },
                            "required": ["url"]
                        }
                    }
                });
            }

            if (enableVis && isVisionCapableModel()) {
                toolsList.push({
                    "type": "function",
                    "function": {
                        "name": "take_screenshot",
                        "description": "Takes a screenshot of the user's active/focused screen and provides it for visual analysis.",
                        "parameters": { "type": "object", "properties": {} }
                    }
                });
            }

            if (enableClip) {
                toolsList.push({
                    "type": "function",
                    "function": {
                        "name": "get_clipboard",
                        "description": "Reads the current text from the user's system clipboard.",
                        "parameters": { "type": "object", "properties": {} }
                    }
                });
                toolsList.push({
                    "type": "function",
                    "function": {
                        "name": "set_clipboard",
                        "description": "Copies text to the user's system clipboard.",
                        "parameters": {
                            "type": "object",
                            "properties": {
                                "text": { "type": "string", "description": "Text to copy to the clipboard" }
                            },
                            "required": ["text"]
                        }
                    }
                });
            }

            if (enableSys) {
                toolsList.push({
                    "type": "function",
                    "function": {
                        "name": "media_control",
                        "description": "Controls desktop media playback via playerctl. Valid actions: play, pause, play-pause, next, prev, status.",
                        "parameters": {
                            "type": "object",
                            "properties": {
                                "action": { "type": "string", "description": "Action to perform: play, pause, play-pause, next, prev, or status" }
                            },
                            "required": ["action"]
                        }
                    }
                });
                toolsList.push({
                    "type": "function",
                    "function": {
                        "name": "caelestia_command",
                        "description": "Execute a caelestia CLI command to manage the system. Valid subcommands: shell, toggle, app, scheme, search, screenshot, record, clipboard, emoji, hardware, wallpaper, install, update, edit.",
                        "parameters": {
                            "type": "object",
                            "properties": {
                                "subcommand": { "type": "string", "description": "The subcommand to run (e.g., scheme, wallpaper, toggle, record)" },
                                "args": { "type": "string", "description": "Additional arguments to pass to the subcommand" }
                            },
                            "required": ["subcommand"]
                        }
                    }
                });
                toolsList.push({
                    "type": "function",
                    "function": {
                        "name": "get_weather",
                        "description": "Gets current weather for a specific city or location.",
                        "parameters": {
                            "type": "object",
                            "properties": {
                                "location": { "type": "string", "description": "City or location name" }
                            },
                            "required": ["location"]
                        }
                    }
                });
                toolsList.push({
                    "type": "function",
                    "function": {
                        "name": "get_system_info",
                        "description": "Returns current CPU utilization, RAM memory usage, and root disk capacity.",
                        "parameters": { "type": "object", "properties": {} }
                    }
                });
            }

            if (enableMem) {
                toolsList.push({
                    "type": "function",
                    "function": {
                        "name": "save_memory",
                        "description": "Saves an explicit fact, preference, rule, or habit into long-term persistent memory.",
                        "parameters": {
                            "type": "object",
                            "properties": {
                                "content": { "type": "string", "description": "The fact, rule, or note to remember" },
                                "category": { "type": "string", "description": "Category for the memory (e.g. rule, preference, habit, work, personal)" }
                            },
                            "required": ["content"]
                        }
                    }
                });
                toolsList.push({
                    "type": "function",
                    "function": {
                        "name": "list_memories",
                        "description": "Retrieves saved facts and notes from long-term memory.",
                        "parameters": { "type": "object", "properties": {} }
                    }
                });
            }

            if (enableRem) {
                toolsList.push({
                    "type": "function",
                    "function": {
                        "name": "notify",
                        "description": "Sends an instant desktop notification popup to the user.",
                        "parameters": {
                            "type": "object",
                            "properties": {
                                "title": { "type": "string", "description": "Title of the notification" },
                                "message": { "type": "string", "description": "Message body to display" }
                            },
                            "required": ["message"]
                        }
                    }
                });
                toolsList.push({
                    "type": "function",
                    "function": {
                        "name": "set_reminder",
                        "description": "Sets a scheduled reminder that triggers a desktop notification after a given delay or at a specific time.",
                        "parameters": {
                            "type": "object",
                            "properties": {
                                "message": { "type": "string", "description": "Reminder text" },
                                "delay_seconds": { "type": "number", "description": "Delay in seconds from now (e.g. 60 for 1 min, 3600 for 1 hr)" },
                                "at_time": { "type": "string", "description": "Target time formatted like '15:30' or '2026-10-11T16:00:00'" }
                            },
                            "required": ["message"]
                        }
                    }
                });
                toolsList.push({
                    "type": "function",
                    "function": {
                        "name": "list_reminders",
                        "description": "Lists all active upcoming reminders.",
                        "parameters": { "type": "object", "properties": {} }
                    }
                });
                toolsList.push({
                    "type": "function",
                    "function": {
                        "name": "cancel_reminder",
                        "description": "Cancels an active reminder by ID.",
                        "parameters": {
                            "type": "object",
                            "properties": {
                                "id": { "type": "string", "description": "ID of the reminder to cancel" }
                            },
                            "required": ["id"]
                        }
                    }
                });
            }

            if (enableSp) {
                toolsList.push({
                    "type": "function",
                    "function": {
                        "name": "spotify_search",
                        "description": "Searches Spotify for tracks, albums, artists, or playlists using the Spotify Web API. Returns titles, artists, album names, duration, and Spotify URIs.",
                        "parameters": {
                            "type": "object",
                            "properties": {
                                "query": { "type": "string", "description": "Search term (e.g. song name, artist, album)" },
                                "type": { "type": "string", "enum": ["track", "album", "artist", "playlist"], "description": "Type of item to search for (default: track)" },
                                "limit": { "type": "integer", "description": "Number of results to return (1-20, default: 5)" }
                            },
                            "required": ["query"]
                        }
                    }
                });
                toolsList.push({
                    "type": "function",
                    "function": {
                        "name": "spotify_play",
                        "description": "Plays a track, album, or playlist in the local Spotify client. Takes an exact Spotify URI or a search query to play automatically.",
                        "parameters": {
                            "type": "object",
                            "properties": {
                                "query": { "type": "string", "description": "Song, album, or artist to search and play automatically" },
                                "uri": { "type": "string", "description": "Exact Spotify URI to open and play (e.g. spotify:track:...)" }
                            }
                        }
                    }
                });
                toolsList.push({
                    "type": "function",
                    "function": {
                        "name": "spotify_status",
                        "description": "Gets the currently playing track, artist, album, and playback status from the local Spotify player.",
                        "parameters": { "type": "object", "properties": {} }
                    }
                });
            }

            if (toolsList.length > 0) {
                requestBody["tools"] = toolsList;
            }
        }

        var p = AiProviders.activeProvider;
        var requestUrl = (p && p.baseUrl ? p.baseUrl.replace(/\/+$/, "") : "https://openrouter.ai/api/v1") + "/chat/completions";
        var processedTextLength = 0;
        var accumulatedThoughtText = "";
        var accumulatedContentText = "";
        var finalToolCalls = null;
        var openAiToolAccum = {};

        function processStreamLine(rawLine) {
            var line = rawLine.trim();
            if (!line) return true;

            if (line.indexOf("data:") === 0) {
                line = line.substring(5).trim();
                if (!line || line === "[DONE]") return true;
            } else if (line.indexOf("event:") === 0 || line.indexOf("id:") === 0 || line.indexOf(":") === 0) {
                return true;
            }

            var parsed;
            try {
                parsed = JSON.parse(line);
            } catch (e) {
                return false;
            }

            if (parsed.error) {
                var streamErrMsg = parsed.error.message || (typeof parsed.error === "string" ? parsed.error : JSON.stringify(parsed.error));
                accumulatedContentText += (accumulatedContentText ? "\n\n" : "") + "*[" + streamErrMsg + "]*";
                return true;
            }

            if (parsed.message) {
                var chunkReasoning = parsed.message.thinking || parsed.message.reasoning || parsed.message.reasoning_content || "";
                if (chunkReasoning) accumulatedThoughtText += chunkReasoning;

                var chunkContent = parsed.message.content || "";
                if (chunkContent) accumulatedContentText += chunkContent;

                if (parsed.message.tool_calls) {
                    finalToolCalls = parsed.message.tool_calls;
                }
            } else if (parsed.choices && parsed.choices.length > 0) {
                var choice = parsed.choices[0];
                var delta = choice.delta || choice.message || {};

                var chunkReasoning2 = delta.reasoning || delta.reasoning_content || "";
                if (chunkReasoning2) accumulatedThoughtText += chunkReasoning2;

                var chunkContent2 = delta.content || "";
                if (chunkContent2) accumulatedContentText += chunkContent2;

                if (delta.tool_calls) {
                    for (var t = 0; t < delta.tool_calls.length; t++) {
                        var tc = delta.tool_calls[t];
                        var tcIdx = (tc.index !== undefined) ? tc.index : 0;
                        if (!openAiToolAccum[tcIdx]) {
                            openAiToolAccum[tcIdx] = { "id": tc.id || "", "name": "", "args": "" };
                        } else if (tc.id && !openAiToolAccum[tcIdx].id) {
                            openAiToolAccum[tcIdx].id = tc.id;
                        }
                        if (tc.function) {
                            if (tc.function.name) openAiToolAccum[tcIdx].name += tc.function.name;
                            if (tc.function.arguments) openAiToolAccum[tcIdx].args += tc.function.arguments;
                        }
                    }
                }
            }
            return true;
        }

        function finalizeToolCalls() {
            if (finalToolCalls === null && Object.keys(openAiToolAccum).length > 0) {
                var calls = [];
                var keys = Object.keys(openAiToolAccum).sort();
                for (var k = 0; k < keys.length; k++) {
                    var entry = openAiToolAccum[keys[k]];
                    if (!entry.name || !entry.name.trim())
                        continue;
                    var argsObj = {};
                    if (entry.args) {
                        try {
                            argsObj = JSON.parse(entry.args);
                        } catch (e) {
                            argsObj = {};
                        }
                    }
                    calls.push({
                        "id": entry.id || ("call_" + keys[k]),
                        "type": "function",
                        "function": {
                            "name": entry.name.trim(),
                            "arguments": argsObj
                        }
                    });
                }
                if (calls.length > 0)
                    finalToolCalls = calls;
            }
        }

        function updateChatDisplay() {
            var displayContent = accumulatedContentText;
            var displayThought = accumulatedThoughtText;

            if (accumulatedThoughtText === "") {
                var openThinkIdx = displayContent.indexOf("<think>");
                var closeThinkIdx = displayContent.indexOf("</think>");

                if (openThinkIdx !== -1) {
                    if (closeThinkIdx !== -1) {
                        displayThought = displayContent.substring(openThinkIdx + 7, closeThinkIdx).trim();
                        displayContent = displayContent.substring(0, openThinkIdx) + displayContent.substring(closeThinkIdx + 8);
                    } else {
                        displayThought = displayContent.substring(openThinkIdx + 7).trim();
                        displayContent = displayContent.substring(0, openThinkIdx);
                    }
                }
            }

            root.currentThoughtText = displayThought.trim();

            if (displayContent.trim() !== "") {
                if (isThinking) isThinking = false;
            }

            if (chatHistory.count > 0) {
                chatHistory.setProperty(chatHistory.count - 1, "thoughtText", displayThought.trim());
                chatHistory.setProperty(chatHistory.count - 1, "text", displayContent.trim());
            }
            scrollToBottomRequested(false);
        }

        function fireRequest(attempt) {
            processedTextLength = 0;
            accumulatedThoughtText = "";
            accumulatedContentText = "";
            finalToolCalls = null;
            openAiToolAccum = {};

            var xhr = new XMLHttpRequest();
            root.currentRequest = xhr;

            xhr.onreadystatechange = () => {
                if (xhr.readyState === 3 || xhr.readyState === XMLHttpRequest.DONE) {
                    if (xhr.status === 200) {
                        var currentText = xhr.responseText;
                        var unparsed = currentText.substring(processedTextLength);
                        var lines = unparsed.split('\n');

                        var linesToProcess = (xhr.readyState === XMLHttpRequest.DONE) ? lines.length : lines.length - 1;

                        for (var i = 0; i < linesToProcess; i++) {
                            var line = lines[i].trim();
                            if (line === "") {
                                processedTextLength += lines[i].length + 1;
                                continue;
                            }

                            if (!processStreamLine(lines[i])) {
                                break;
                            }
                            processedTextLength += lines[i].length + 1;
                            updateChatDisplay();
                        }
                    }

                    if (xhr.readyState === XMLHttpRequest.DONE) {
                        if (xhr.status === 200) {
                            finalizeToolCalls();
                            if (chatHistory.count > 0) {
                                chatHistory.setProperty(chatHistory.count - 1, "isFinished", true);
                            }

                            if (finalToolCalls && finalToolCalls.length > 0) {
                                var enableTools = GlobalConfig.ai.enableCelestialMode || GlobalConfig.ai.agenticMode;
                                if (enableTools) {
                                    currentActionText = "Using tools...";
                                    toolResultMap = {};
                                    toolResultOrder = [];
                                    runningToolsCount = 0;

                                    var calls = [];
                                    var uiToolList = activeToolCalls.slice();
                                    for (var c = 0; c < finalToolCalls.length; c++) {
                                        var fc = finalToolCalls[c];
                                        var fcName = (fc.function && fc.function.name) ? fc.function.name.trim() : "";
                                        if (!fcName)
                                            continue;
                                        var fcArgs = fc.function ? fc.function.arguments : {};
                                        if (typeof fcArgs === "string") {
                                            try {
                                                fcArgs = JSON.parse(fcArgs || "{}");
                                            } catch (e) {
                                                fcArgs = {};
                                            }
                                        }
                                        calls.push({
                                            "id": fc.id || ("call_" + c),
                                            "name": fcName,
                                            "args": fcArgs || {}
                                        });
                                        uiToolList.push({
                                            "id": fc.id || ("call_" + c),
                                            "name": fcName,
                                            "args": JSON.stringify(fcArgs || {}),
                                            "status": "running",
                                            "result": ""
                                        });
                                    }
                                    activeToolCalls = uiToolList;
                                    if (chatHistory.count > 0) {
                                        chatHistory.setProperty(chatHistory.count - 1, "toolCallsJson", JSON.stringify(activeToolCalls));
                                    }
                                    saveHistory(true);

                                    pendingToolCalls = calls;
                                    pendingAssistantContent = accumulatedContentText;
                                    agentRounds++;

                                    if (agentRounds > maxAgentRounds * 2) {
                                        if (chatHistory.count > 0) {
                                            chatHistory.setProperty(chatHistory.count - 1, "text", "Stopped after " + agentRounds + " tool rounds without a final answer.");
                                            chatHistory.setProperty(chatHistory.count - 1, "isFinished", true);
                                        }
                                        isTyping = false;
                                        isThinking = false;
                                        inAgentLoop = false;
                                        agentRounds = 0;
                                        currentTurnToolMessages = [];
                                        currentTurnAttachedImage = "";
                                        isStreaming = false;
                                        saveHistory(true);
                                        return;
                                    }

                                    if (agentRounds > maxAgentRounds) {
                                        for (var f = 0; f < calls.length; f++)
                                            recordToolResult(calls[f].name, "Tool use limit reached. Do not call any more tools; answer the user directly now with the information you have.");
                                        checkToolsFinished();
                                        return;
                                    }

                                    for (var t = 0; t < calls.length; t++) {
                                        var tName = calls[t].name;
                                        var args = calls[t].args || {};

                                        runningToolsCount++;
                                        currentActionText = "Using " + tName.replace(/_/g, " ") + "...";

                                        if (tName === "run_shell" || tName === "run_shell_approved") {
                                            var shellCmd = ((args && args.command) || "").trim();
                                            if (shellCmd.length === 0) {
                                                recordToolResult(tName, "Rejected: no command provided.");
                                                runningToolsCount--;
                                                continue;
                                            }
                                            if (tName === "run_shell_approved" || needsShellApproval(shellCmd)) {
                                                currentActionText = "Waiting for your approval...";
                                                requestShellApproval(tName, shellCmd);
                                            } else {
                                                currentActionText = "Running command...";
                                                runShellCommand(tName, shellCmd);
                                            }
                                            continue;
                                        }

                                        var scriptPath = Quickshell.shellDir + "/assets/scripts/ai_tools.py";
                                        var safeArgs = JSON.stringify(args).replace(/'/g, "'\\''");
                                        var toolCmd = 'python3 "' + scriptPath + '" --tool ' + tName + " --args '" + safeArgs + "'";

                                        var tavilyKey = (typeof AiTools !== "undefined" ? AiTools.tavilyApiKey : "") || "";
                                        if (tavilyKey) toolCmd += " --tavily-key '" + tavilyKey + "'";
                                        var spId = (typeof AiTools !== "undefined" ? AiTools.spotifyClientId : "") || "";
                                        if (spId) toolCmd += " --spotify-id '" + spId + "'";
                                        var spSec = (typeof AiTools !== "undefined" ? AiTools.spotifyClientSecret : "") || "";
                                        if (spSec) toolCmd += " --spotify-secret '" + spSec + "'";

                                        runAgentCommand(toolCmd, "exec_" + tName);
                                    }

                                    if (runningToolsCount === 0) {
                                        if (toolResultOrder.length > 0) {
                                            checkToolsFinished();
                                        } else {
                                            currentActionText = "Thinking...";
                                            isTyping = false;
                                            isThinking = false;
                                            inAgentLoop = false;
                                            _forceToolsActive = false;
                                            agentRounds = 0;
                                            currentTurnToolMessages = [];
                                            currentTurnAttachedImage = "";
                                            isStreaming = false;
                                            saveHistory(true);
                                        }
                                    }
                                } else {
                                    currentActionText = "Thinking...";
                                    isTyping = false;
                                    isThinking = false;
                                    inAgentLoop = false;
                                    _forceToolsActive = false;
                                    agentRounds = 0;
                                    currentTurnToolMessages = [];
                                    currentTurnAttachedImage = "";
                                    isStreaming = false;
                                    saveHistory(true);
                                }
                            } else {
                                currentActionText = "Thinking...";
                                isTyping = false;
                                isThinking = false;
                                inAgentLoop = false;
                                agentRounds = 0;
                                currentTurnToolMessages = [];
                                currentTurnAttachedImage = "";
                                isStreaming = false;
                                saveHistory(true);
                            }
                        } else {
                            if (xhr.status === 429 && attempt < root._maxRetries) {
                                var nextAttempt = attempt + 1;
                                var delayMs = (nextAttempt === 1) ? 3000 : ((nextAttempt === 2) ? 6000 : 10000);
                                root.currentActionText = "Rate limited, retrying in " + (delayMs / 1000) + "s...";
                                root.isThinking = true;
                                root._retryCount = nextAttempt;
                                root._retryUrl = requestUrl;
                                root._retryPayload = requestBody;
                                root._retryCallback = () => fireRequest(nextAttempt);
                                retryTimer.interval = delayMs;
                                retryTimer.restart();
                                return;
                            }

                            var errMsg = (xhr.status === 0) ? "Generation cancelled" : root.providerLabel + " request failed (status " + xhr.status + ").";
                            if (xhr.status !== 0) {
                                try {
                                    var errParsed = JSON.parse(xhr.responseText);
                                    if (errParsed.error) {
                                        var errDetail = errParsed.error.message || (typeof errParsed.error === "string" ? errParsed.error : "");
                                        if (errDetail) errMsg += " " + errDetail;
                                    }
                                } catch (e) {}
                            }
                            if (chatHistory.count > 0) {
                                var currentTxt = chatHistory.get(chatHistory.count - 1).text;
                                if (currentTxt.trim() === "") {
                                    chatHistory.setProperty(chatHistory.count - 1, "text", errMsg);
                                } else {
                                    chatHistory.setProperty(chatHistory.count - 1, "text", currentTxt + "\n\n*[" + errMsg + "]*");
                                }
                                chatHistory.setProperty(chatHistory.count - 1, "isFinished", true);
                            }
                            isTyping = false;
                            isThinking = false;
                            inAgentLoop = false;
                            agentRounds = 0;
                            currentTurnToolMessages = [];
                            currentTurnAttachedImage = "";
                            isStreaming = false;
                            saveHistory(true);
                        }
                    }
                }
            };

            xhr.open("POST", requestUrl, true);
            xhr.setRequestHeader("Content-Type", "application/json");

            if (p && p.apiKey) {
                xhr.setRequestHeader("Authorization", "Bearer " + p.apiKey);
                xhr.setRequestHeader("HTTP-Referer", "https://github.com/vacuited/shell");
                xhr.setRequestHeader("X-Title", "vacuited-shell");
            }

            isStreaming = true;
            xhr.send(JSON.stringify(requestBody));
        }

        fireRequest(0);
    }
}
