pragma Singleton

import QtQuick
import Quickshell
import Caelestia.I18n

Singleton {
    id: root

    readonly property var languages: [
        { code: "auto", name: Tr.tr("Detect language") },
        { code: "en", name: "English" },
        { code: "vi", name: "Vietnamese" },
        { code: "es", name: "Spanish" },
        { code: "fr", name: "French" },
        { code: "de", name: "German" },
        { code: "it", name: "Italian" },
        { code: "pt", name: "Portuguese" },
        { code: "ru", name: "Russian" },
        { code: "ja", name: "Japanese" },
        { code: "ko", name: "Korean" },
        { code: "zh-CN", name: "Chinese (Simplified)" },
        { code: "zh-TW", name: "Chinese (Traditional)" },
        { code: "ar", name: "Arabic" },
        { code: "hi", name: "Hindi" },
        { code: "th", name: "Thai" },
        { code: "id", name: "Indonesian" },
        { code: "ms", name: "Malay" },
        { code: "nl", name: "Dutch" },
        { code: "pl", name: "Polish" },
        { code: "tr", name: "Turkish" },
        { code: "uk", name: "Ukrainian" },
        { code: "sv", name: "Swedish" },
        { code: "no", name: "Norwegian" },
        { code: "da", name: "Danish" },
        { code: "fi", name: "Finnish" },
        { code: "cs", name: "Czech" },
        { code: "el", name: "Greek" },
        { code: "he", name: "Hebrew" },
        { code: "ro", name: "Romanian" },
        { code: "hu", name: "Hungarian" },
        { code: "bg", name: "Bulgarian" },
        { code: "sr", name: "Serbian" },
        { code: "hr", name: "Croatian" },
        { code: "sk", name: "Slovak" },
        { code: "bn", name: "Bengali" },
        { code: "ur", name: "Urdu" },
        { code: "fa", name: "Persian" },
        { code: "sw", name: "Swahili" },
        { code: "ca", name: "Catalan" },
        { code: "tl", name: "Filipino" }
    ]

    property string source: "auto"
    property string target: "en"
    property string input: ""
    property string output: ""
    property string detected: ""
    property bool loading: false
    property string error: ""
    property int _seq: 0

    function languageName(code: string): string {
        for (const lang of languages) {
            if (lang.code === code)
                return lang.name;
        }
        return code;
    }

    function schedule(): void {
        _seq++;
        if (input.trim() === "") {
            debounce.stop();
            loading = false;
            output = "";
            detected = "";
            error = "";
            return;
        }
        output = "";
        error = "";
        loading = true;
        debounce.restart();
    }

    function swap(): void {
        const oldTarget = target;
        let newTarget = source === "auto" ? (detected || "en") : source;
        source = oldTarget;
        if (newTarget === source)
            newTarget = source === "en" ? "vi" : "en";
        target = newTarget;
    }

    function _request(): void {
        const text = input.trim();
        if (text === "")
            return;
        const seq = ++_seq;
        const url = `https://translate.googleapis.com/translate_a/single?client=gtx&sl=${encodeURIComponent(source)}&tl=${encodeURIComponent(target)}&dt=t&q=${encodeURIComponent(text)}`;
        const xhr = new XMLHttpRequest();
        xhr.open("GET", url);
        xhr.onreadystatechange = function (): void {
            if (xhr.readyState !== XMLHttpRequest.DONE || seq !== root._seq)
                return;
            root.loading = false;
            if (xhr.status !== 200) {
                root.error = Tr.tr("Translation failed (%1)").arg(xhr.status);
                root.output = "";
                return;
            }
            try {
                const data = JSON.parse(xhr.responseText);
                const chunks = Array.isArray(data?.[0]) ? data[0] : [];
                root.output = chunks.map(c => (Array.isArray(c) && typeof c[0] === "string") ? c[0] : "").join("");
                root.detected = typeof data?.[2] === "string" ? data[2] : "";
                if (root.output === "")
                    root.error = Tr.tr("No translation returned");
            } catch (e) {
                root.error = Tr.tr("Invalid response");
                root.output = "";
            }
        };
        xhr.send();
    }

    onInputChanged: schedule()
    onSourceChanged: schedule()
    onTargetChanged: schedule()

    Timer {
        id: debounce

        interval: 350
        repeat: false
        onTriggered: root._request()
    }
}
