import QtQuick

// Idle state for the dyn-lyric pill during gaps/instrumental sections: a small
// four-bar equalizer breathing with playback position, in the pill's own accent
// colour. Heights are pure functions of `phase` (playback seconds), so the motion
// stops when playback pauses and stays tied to the timeline.
Item {
    id: root

    property real phase: 0
    property color color: "#ffffff"
    property real barAreaHeight: 18

    readonly property int bars: 4
    readonly property real barWidth: 3
    readonly property real gap: 4

    implicitWidth: bars * barWidth + (bars - 1) * gap
    implicitHeight: barAreaHeight

    Row {
        anchors.centerIn: parent
        spacing: root.gap

        Repeater {
            model: root.bars

            Rectangle {
                required property int index

                width: root.barWidth
                radius: width / 2
                color: root.color
                anchors.verticalCenter: parent.verticalCenter
                height: {
                    const wave = 0.5 + 0.5 * Math.sin(root.phase * 3.1 + index * 0.85);
                    const wave2 = 0.5 + 0.5 * Math.sin(root.phase * 1.7 - index * 0.55);
                    const k = 0.25 + 0.75 * (0.65 * wave + 0.35 * wave2);
                    return Math.max(3, root.barAreaHeight * k);
                }
                opacity: 0.55 + 0.45 * Math.sin(root.phase * 2.2 + index * 1.1) * 0.5 + 0.225
            }
        }
    }
}
