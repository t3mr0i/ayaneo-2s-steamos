// The window that the icon "AYANEO 2S" opens. Started by window.py, which also decides what is shown: read its first lines.
// Works like the launcher of a console: tiles at the bottom, the picture and the control of the selected one above them. Works with a
// finger, a D-pad and a keyboard: on the desktop Steam turns the D-pad into arrow keys, A into Return and B into Escape.
// Everything is drawn 1670 x 1043 and then scaled to the window. White at full strength means "you are here", and nothing else.
import QtQuick
import QtQuick.Shapes
import QtQuick.Window
import Qt.labs.folderlistmodel

Window {
    id: win

    readonly property string folder: Qt.application.arguments[Qt.application.arguments.length - 1]
    readonly property string face: Qt.fontFamilies().includes("Cantarell") ? "Cantarell" : "Noto Sans"
    readonly property real k: Math.min(width / 1670, height / 1043)
    readonly property color night: "#0b0d10"
    readonly property color alarm: "#ff7d6b"

    property var s: ({ kind: "looking", job: "", title: "One moment", text: "", note: "", warn: false, button: null, more: [], line: "", parts: [], reasons: [], done: 0, total: 10,
                       working: false, ask: null, battery: 0, live: null, ring: null, dials: [], report: null, still: true, ready: false, bios: "" })
    property string raw: ""
    property string page: ""       // "" is what window.py says, else doctor, parts, remove, leave
    property string view: "vibration"   // the tile you are on
    property bool inside: false    // in the control of this tile
    property bool later: false     // an update is ready, but you want the settings first
    property bool touched: false
    property bool sent: false      // tapped, and window.py has not answered yet
    property var picks: ({})       // what you have just chosen, until window.py says the same

    readonly property bool home: !s.ask && !page && s.ready && (!s.button || later)
    readonly property var tiles: [
        ...(s.button && s.ready ? [{ id: "first", name: s.button[0].replace("Switch off", "Switch\noff").replace("Finish ", "Finish\n"), icon: s.button[1] === "off" ? "power" : "load", value: "" }] : []),
        ...s.dials.map(d => ({ id: d.id, name: d.name, icon: "", value: d.steps[chosen(d)].name })),
        { id: "doctor", name: "Find a\nproblem", icon: "find", value: "" }, { id: "parts", name: "What is\ninstalled", icon: "list", value: "" }, { id: "remove", name: "Remove\nall", icon: "bin", value: "" }]
    readonly property int at: Math.max(0, tiles.findIndex(t => t.id === view))
    readonly property string here: tiles[at].id
    readonly property var dial: s.dials.find(d => d.id === here) || null
    readonly property int now: dial ? chosen(dial) : 0
    readonly property var step: dial ? dial.steps[chosen(dial)] : ({ key: "", name: "", hint: "", number: 0, hue: null, curve: [] })
    readonly property bool unsaved: !!dial && !dial.free && now !== dial.now

    // The light around the sticks, as [hue, saturation], or null if it is off
    readonly property var chosenLight: { const d = s.dials.find(d => d.id === "color"); return d ? d.steps[chosen(d)].hue : s.ring }
    readonly property var chargeLight: { const d = s.dials.find(d => d.id === "lights"); return d && d.steps[chosen(d)].key === "0" ? chosenLight : [(s.live && ["full", "held"].includes(s.live.state) ? 100 : s.battery) / 300, 1] }

    // Everything on the left if you are not among the tiles. A button is [label, action]
    readonly property var hero: page === "remove" ? { title: "Remove all?", text: "All ten parts go. If you had Handheld Daemon, it comes back.", buttons: [["Keep it", "back"], ["Remove all", "removeNow"]] }
        : page === "leave" ? { title: "Stop now?", text: "What is finished stays. You can continue later.", buttons: [["Keep going", "back"], ["Stop", "stop"]] }
        : { title: s.title, text: s.text, buttons: [...(s.button ? [s.button] : []), ...(s.ready ? s.button ? [["Settings", "settings"]] : [] : s.more.filter(m => m[1] !== "close"))] }
    readonly property bool heroShown: !home && !s.ask && page !== "doctor" && page !== "parts"
    readonly property string closing: { const m = s.more.find(m => m[1] === "close"); return m ? m[0] : "Close" }
    readonly property var hints: s.ask ? [["B", "Cancel"]] : page ? [["B", "Back"]] : home ? inside ? [[here === "color" ? "dpad" : "sides", "Choose"], ["A", unsaved ? "Save" : "Done"], ...(unsaved ? [["B", "Back"]] : [])]
            : [...(s.working ? [] : [["A", dial ? "Change" : "Open"]]), ["B", "Close"]]
        : s.working || s.kind === "unfit" ? [] : [[s.ready && s.button ? "" : "B", closing]]   // B opens the settings there, a finger can still close
    readonly property string status: s.ask || page ? "" : home ? s.working ? "One moment. This takes a few seconds." : unsaved ? "Not saved yet. Saving asks for your password." : s.bios || (s.kind === "looking" ? "Looking at the device…" : s.button ? s.title : plain(s.text))
        : s.kind === "running" ? s.line.charAt(0).toUpperCase() + s.line.slice(1) : s.note
    readonly property bool warned: !s.ask && !page && (home ? s.bios !== "" && status === s.bios : s.warn)
    readonly property string measured: visibility === Window.Minimized ? "" : home && here === "color" ? "color" : "status"

    readonly property var icons: ({
        bolt: "M13 2 5 13.5h6L10 22l9-12.5h-6.5z", heat: "M14 14.5V5a2.5 2.5 0 0 0-5 0v9.5a4.5 4.5 0 1 0 5 0z",
        fan: circle(12, 12, 2.2) + "M12 9.8C10 7 11 3 14 3s3 4.5 0 7M14 13c3.4.3 6.4 2.8 4.9 5.4S13.5 19 12.8 15M10 13c-1.6 3-5.5 4-7 1.5S5.5 10 9.5 11",
        battery: box(2.5, 7, 16.5, 10, 2.5) + "M22 10.5v3", bars: "M5.5 10v4M8.5 10v4", find: circle(10.5, 10.5, 6.5) + "M20 20l-4.8-4.8",
        list: "m3.5 6.5 1.7 1.7L8.5 5M3.5 16l1.7 1.7 3.3-3.2M12.5 7H21M12.5 16.5H21", bin: "M4 7h16M9.5 7V4.5h5V7M6.5 7l1 13h9l1-13",
        load: "M12 3.5v11.5M7 10.5l5 5 5-5M4.5 20.5h15", power: "M12 3v8.5M7.2 6.2a8 8 0 1 0 9.6 0",
        check: "m4.5 12.5 5 5L19.5 7", alarm: "M12 4.5v9.5M12 19.4v.2", dash: "M6 12h12", dot: "M12 11.9v.2",
        sides: "M9.5 5 3 12l6.5 7zM14.5 5l6.5 7-6.5 7z", dpad: "M9 3h6v6h6v6h-6v6H9v-6H3V9h6z",
        // the ten parts
        controller: "M7 7h10a5 5 0 0 1 5 5.5c0 3-1 5-2.7 5-1.8 0-2.3-2.5-4.3-2.5H9c-2 0-2.5 2.5-4.3 2.5C3 17.5 2 15.5 2 12.5A5 5 0 0 1 7 7zM7.5 9.5v3.4M5.8 11.2h3.4M16.5 11.2h.1",
        tdp: "M13 2 5 13.5h6L10 22l9-12.5h-6.5z", vibration: box(8, 4, 8, 16, 2) + "M4.5 8.5v7M1.5 10.5v3M19.5 8.5v7M22.5 10.5v3",
        charge: box(2.5, 7, 16.5, 10, 2.5) + "M22 10.5v3M14 4v16", leds: circle(12, 12, 5) + "M12 1.5v2M12 20.5v2M1.5 12h2M20.5 12h2M4.6 4.6 6 6M18 18l1.4 1.4M4.6 19.4 6 18M18 6l1.4-1.4",
        standby: "M20 14.5A8.5 8.5 0 1 1 9.5 4a7 7 0 0 0 10.500 10.5z", sensor: "M20.5 12a8.5 8.5 0 1 1-2.500-6M18.5 2v4.5H14", display: box(2.5, 4, 19, 13, 2) + "M8.5 21h7",
        headphones: "M4 15v-3a8 8 0 0 1 16 0v3" + box(2.5, 14, 4.5, 7, 1.8) + box(17, 14, 4.5, 7, 1.8)
    })

    function circle(x, y, r) { return `M${x - r} ${y}a${r} ${r} 0 1 0 ${2 * r} 0a${r} ${r} 0 1 0 ${-2 * r} 0` }
    function box(x, y, w, h, r) { return `M${x + r} ${y}h${w - 2 * r}a${r} ${r} 0 0 1 ${r} ${r}v${h - 2 * r}a${r} ${r} 0 0 1 ${-r} ${r}h${2 * r - w}a${r} ${r} 0 0 1 ${-r} ${-r}v${2 * r - h}a${r} ${r} 0 0 1 ${r} ${-r}z` }
    function plain(text) { return text.indexOf(".") === text.length - 1 ? text.slice(0, -1) : text }   // one sentence alone needs no full stop
    function chosen(d) { const i = picks[d.id] === undefined ? -1 : d.steps.findIndex(x => x.key === picks[d.id]); return i < 0 ? d.now : i }

    // The colors of the screen are softer than the pure ones the rings need
    readonly property var wheel: ["#ff2d2d", "#ff7a1a", "#ffd21f", "#a6f02c", "#2fe04a", "#25e6a0", "#1fd9f0", "#2f9bff", "#3b5bff", "#8a4bff", "#e03cff", "#ff4fa0"].map(c => Qt.color(c))
    function blend(a, b, f) { return Qt.rgba(a.r + (b.r - a.r) * f, a.g + (b.g - a.g) * f, a.b + (b.b - a.b) * f, 1) }
    function tone(light) {
        if (!light) return Qt.color("#c9d2de")
        const spot = light[0] * 12 % 12, i = Math.floor(spot)
        return blend(Qt.color("#ffffff"), blend(wheel[i], wheel[(i + 1) % 12], spot - i), light[1])
    }
    function lightOf(id) { return id === "color" ? chosenLight : id === "lights" ? chargeLight : s.ring }

    // --- talking to window.py -----------------------------------------------------------------------------------------
    function tell(order) {
        const pipe = new XMLHttpRequest()
        pipe.open("PUT", "file://" + folder + "/in")
        pipe.send(JSON.stringify(order) + "\n")
    }
    function send(order) { tell(order); sent = true; patience.restart() }

    function look() {
        const file = new XMLHttpRequest()
        file.onreadystatechange = () => {
            if (file.readyState !== XMLHttpRequest.DONE || !file.responseText || file.responseText === raw) return
            raw = file.responseText
            const before = s.kind, said = JSON.parse(raw)
            if (before === "looking" && said.kind !== "looking" && touched) later = true   // you are already at a setting
            else if (!said.button) later = false
            s = said
            sent = false
            if (page === "leave" && !s.working) page = ""
            const left = {}
            for (const d of s.dials) if (picks[d.id] !== undefined && picks[d.id] !== d.steps[d.now].key && (d.free ? settled.running : inside || s.ask || s.working)) left[d.id] = picks[d.id]
            picks = left
        }
        file.open("GET", "file://" + folder + "/state.json")
        file.send()
    }

    // --- what you do --------------------------------------------------------------------------------------------------
    function act(what) {
        if (sent) return
        if (what === "close") Qt.quit()
        else if (what === "back") page = ""
        else if (what === "settings") later = true
        else if (what === "remove" || what === "parts") page = what
        else if (what === "stop" && page !== "leave") page = "leave"   // one press of A must not be enough
        else if (what === "doctor") { page = what; send({ "do": what }) }
        else if (what === "check") send({ "do": "doctor" })
        else if (what === "save") send({ "do": what })
        else { send({ "do": what === "removeNow" ? "remove" : what }); page = "" }
    }

    function back() {
        if (s.ask) send({ "do": "cancel" })
        else if (page) page = ""
        else if (home && inside) leave()
        else if (home && !s.working) Qt.quit()
        else if (s.working) page = "leave"
        else if (s.ready && s.button) later = true
        else Qt.quit()
    }

    function enter() {
        if (dial) inside = !s.working
        else if (here === "first") later = false
        else act(here)
    }

    function leave() {
        if (unsaved) { const left = Object.assign({}, picks); delete left[here]; picks = left }
        inside = false
    }

    function done() {
        if (unsaved) send({ "do": "set", what: here, to: step.key })
        inside = false
    }

    function choose(i) {   // another step of the setting you are on
        i = Math.max(0, Math.min(dial.steps.length - 1, i))
        if (i === now || s.working) return
        const step = dial.steps[i]
        picks = Object.assign({}, picks, { [here]: step.key })
        if (!dial.free) return
        settled.restart()
        tell({ "do": "set", what: here, to: step.key })
        if (here === "vibration" && step.number) feel(step.number)
    }

    function feel(strength) {
        if (s.still) return
        scenery.throw_ = 2 + strength / 14
        shake.restart()
    }

    function homeKey(key, again) {
        const side = key === Qt.Key_Left || key === Qt.Key_Backtab ? -1 : key === Qt.Key_Right || key === Qt.Key_Tab ? 1 : 0, go = !again && (key === Qt.Key_Return || key === Qt.Key_Enter || key === Qt.Key_Space)
        touched = true
        if (!inside) {
            if (side) view = tiles[Math.max(0, Math.min(tiles.length - 1, at + side))].id
            else if (go || key === Qt.Key_Up && dial) enter()
        }
        else if (side) choose(now + side)
        else if (go) done()
        else if (here === "color" && key === Qt.Key_Up && now >= hues.columns) choose(now - hues.columns)
        else if (here === "color" && key === Qt.Key_Down && now < hues.columns) choose(now + hues.columns)
        else if (key === Qt.Key_Down) leave()
    }

    // --- focus on the other pages: the arrow keys go to whatever is nearest in that direction ----------------------------
    function stops(item, found) {
        for (const c of item.children) {
            if (!c.visible || !c.enabled) continue
            if (c.stop === true) found.push(c)
            else stops(c, found)
        }
        return found
    }
    function focused() { return stops(stage, []).find(c => c.focus) || null }

    function arrive() { settle(true) }
    function settle(anew) {   // the focus goes to the main thing on a new page, and never stays on something that is gone
        if (home) return stage.quietly()
        if (anew !== true && focused()) return
        if (s.ask) return password.first.forceActiveFocus()
        if (s.working && !page) return stage.quietly()   // one press of A must not stop anything
        enterPage()
    }
    function enterPage() { const all = stops(stage, []); const c = all.find(c => c.main) || all[0]; if (c) c.forceActiveFocus(); else stage.quietly() }

    function move(dx, dy) {
        const from = focused()
        if (!from) return enterPage()
        const a = from.mapToItem(stage, 0, 0, from.width, from.height)
        let best = null, least = Infinity
        for (const c of stops(stage, [])) {
            if (c === from) continue
            const b = c.mapToItem(stage, 0, 0, c.width, c.height)
            const ahead = dx > 0 ? b.x - a.x - a.width : dx < 0 ? a.x - b.x - b.width : dy > 0 ? b.y - a.y - a.height : a.y - b.y - b.height
            if (ahead < -2) continue
            // no detour if the two overlap when seen in this direction
            const gap = dx ? Math.max(0, b.y - a.y - a.height, a.y - b.y - b.height) : Math.max(0, b.x - a.x - a.width, a.x - b.x - b.width)
            const off = dx ? Math.abs(b.y + b.height / 2 - a.y - a.height / 2) : Math.abs(b.x + b.width / 2 - a.x - a.width / 2)
            const cost = ahead + gap * 3 + off * 0.3
            if (cost < least) { least = cost; best = c }
        }
        if (best) best.forceActiveFocus()
    }

    title: "AYANEO 2S"
    width: 1280
    height: 800
    minimumWidth: 800
    minimumHeight: 500
    visible: true
    visibility: Window.Maximized
    flags: Qt.Window | Qt.FramelessWindowHint   // not full screen, or Steam's keyboard opens behind it
    color: night

    onSChanged: Qt.callLater(settle)
    onPageChanged: Qt.callLater(arrive)
    onHomeChanged: { inside = false; Qt.callLater(arrive) }
    onHereChanged: inside = false
    onMeasuredChanged: tell({ "do": "at", row: measured })
    onClosing: close => {
        if (s.working) { close.accepted = false; page = "leave" }
    }
    Component.onCompleted: { look(); tell({ "do": "at", row: measured }); tell({ "do": "hello" }) }

    Connections {
        property string kind: win.s.kind + !!win.s.ask
        target: win
        function onSChanged() { const kind = win.s.kind + !!win.s.ask; if (kind !== this.kind) { this.kind = kind; Qt.callLater(win.arrive) } }
    }

    // window.py gives a file in the folder the next number whenever there is something new. So nothing here has to run all the time
    FolderListModel { id: news; folder: "file://" + win.folder; nameFilters: ["*.tick"]; showDirs: false }
    Instantiator {
        property bool works: false
        id: watcher
        model: news
        delegate: QtObject {
            required property string fileName
            onFileNameChanged: { watcher.works = watcher.works || Date.now() - win.began > 300; win.look() }
        }
    }
    readonly property double began: Date.now()
    Timer { interval: 250; repeat: true; running: !watcher.works; onTriggered: win.look() }   // until the first news, or for good where a folder cannot be watched
    Timer { id: patience; interval: 2500; onTriggered: win.sent = false }
    Timer { id: settled; interval: 1200; onTriggered: win.picks = {} }
    Timer { id: clock; property string time: ""; interval: 100; running: true; repeat: true; onTriggered: { const n = new Date(); time = Qt.formatTime(n, "HH:mm"); interval = 60050 - n.getSeconds() * 1000 - n.getMilliseconds() } }

    // --- the pieces ---------------------------------------------------------------------------------------------------
    // Qt sets bold letters as narrow as the regular ones if it gets the weight of this font as a weight, so it gets it as an axis
    function bold(weight) { return ({ "wght": weight }) }

    component Words: Item {
        id: words

        property string text: ""
        property real size: 29
        property real line: size * 1.4
        property int weight: 400
        property color color: "#ffffff"
        property bool even: false       // lines of about the same length
        property int most: 99
        property int side: Text.AlignLeft
        property bool rich: false
        property real fit: width

        function balance() {
            fit = width
            if (!even || inner.lineCount < 2) return
            const lines = inner.lineCount
            let low = 60, high = width
            while (high - low > 2) {
                fit = (low + high) / 2
                if (inner.lineCount > lines || inner.contentWidth > fit) low = fit
                else high = fit
            }
            fit = Math.ceil(high)
        }

        implicitWidth: inner.implicitWidth
        implicitHeight: text ? inner.lineCount * line : 0
        onWidthChanged: balance()
        Component.onCompleted: balance()
        Accessible.role: Accessible.StaticText
        Accessible.name: text

        Text {
            id: inner
            y: (words.line - words.size * 1.2) / 2
            width: words.fit
            text: words.text
            textFormat: words.rich ? Text.StyledText : Text.PlainText
            color: words.color
            font { family: win.face; pixelSize: words.size; variableAxes: win.bold(words.weight); letterSpacing: words.size >= 60 ? -0.025 * words.size : 0; features: ({ "tnum": 1 }) }
            wrapMode: Text.WordWrap
            lineHeightMode: Text.FixedHeight
            lineHeight: words.line
            maximumLineCount: words.most
            elide: words.most < 99 ? Text.ElideRight : Text.ElideNone
            horizontalAlignment: words.side
            onTextChanged: words.balance()
        }
    }

    component Icon: Item {
        id: icon

        property string name: ""
        property real size: 40
        property color color: "#ffffff"
        property real weight: 1.9
        property bool solid: false

        implicitWidth: size
        implicitHeight: size
        Shape {
            width: 24
            height: 24
            scale: icon.size / 24
            transformOrigin: Item.TopLeft
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: icon.solid ? "transparent" : icon.color
                strokeWidth: icon.solid ? -1 : icon.weight
                fillColor: icon.solid ? icon.color : "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathSvg { path: win.icons[icon.name] || "" }
            }
        }
    }

    // A button of the device: a disc with its letter
    component Disc: Rectangle {
        id: disc

        property string sign: "A"
        property color ink: win.night

        implicitWidth: sign === "sides" ? 54 : 38
        implicitHeight: 38
        radius: height / 2
        color: "#ffffff"
        Text {
            anchors.centerIn: parent
            visible: disc.sign.length === 1
            text: disc.sign
            color: disc.ink
            font { family: win.face; pixelSize: disc.height * 0.58; variableAxes: win.bold(800) }
        }
        Icon { anchors.centerIn: parent; visible: disc.sign.length > 1; name: visible ? disc.sign : ""; size: 27; solid: true; color: disc.ink }
    }

    component Tap: Rectangle {
        id: tap

        property bool stop: true
        property bool keepsFocus: false   // a key of the keyboard must not take the focus away from the password
        property bool main: false
        property bool strong: false
        property string label: ""
        property string sign: ""
        readonly property color ink: focus ? win.night : "#ffffff"
        readonly property bool badge: sign !== "" && (sign !== "A" || focus)   // A only does what you are on
        signal hit()

        implicitWidth: caption.implicitWidth + (main ? 152 : sign ? 124 : 80)
        implicitHeight: main ? 96 : 84
        radius: 16
        color: focus ? area.pressed ? "#d5dade" : "#ffffff" : area.pressed ? "#66ffffff" : strong ? "#4dffffff" : "#29ffffff"
        opacity: win.sent && !keepsFocus ? 0.55 : 1
        scale: area.pressed && !win.s.still ? 0.97 : 1
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: label
        Accessible.focusable: true
        Accessible.focused: activeFocus
        Accessible.onPressAction: hit()
        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
        Keys.onPressed: event => {
            if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter && event.key !== Qt.Key_Space) return
            event.accepted = true
            if (!event.isAutoRepeat) hit()
        }

        Row {
            id: row
            x: tap.badge ? tap.main ? 34 : 26 : (tap.width - width) / 2
            anchors.verticalCenter: parent.verticalCenter
            spacing: tap.main ? 18 : 16
            Disc { visible: tap.badge; sign: tap.sign; width: tap.main ? 48 : 42; height: width; color: tap.focus ? win.night : "#ffffff"; ink: tap.focus ? "#ffffff" : win.night }
            Text {
                id: caption
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, tap.width - (tap.sign ? 0 : 12))
                text: tap.label
                textFormat: Text.PlainText
                color: tap.ink
                font { family: win.face; pixelSize: tap.main ? 36 : 29; variableAxes: win.bold(tap.main ? 800 : 700) }
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: 20
            }
        }
        MouseArea {
            id: area
            anchors.fill: parent
            onClicked: {
                if (!tap.keepsFocus) tap.forceActiveFocus()
                tap.hit()
            }
        }
    }

    component Frame: Rectangle {   // you are here
        property real line: 5
        property real inner: 16
        anchors.fill: parent
        anchors.margins: -line
        radius: inner + line
        color: "transparent"
        border.width: line
        border.color: "#ffffff"
    }

    component Bar: Rectangle {   // there is more below
        required property Flickable list
        parent: list
        anchors.right: parent.right
        width: 6
        radius: 3
        y: list.visibleArea.yPosition * list.height
        height: list.visibleArea.heightRatio * list.height
        color: list.focus ? "#ffffff" : "#73ffffff"
        visible: list.visibleArea.heightRatio < 0.999
    }

    component Field: Rectangle {
        id: field

        property alias input: input
        property string hint: ""
        property bool open: false
        readonly property bool mine: password.target === input

        implicitHeight: 84
        radius: 16
        color: "#29ffffff"
        border { width: 3; color: mine ? "#b0ffffff" : "transparent" }
        Frame { visible: input.focus }
        Words { anchors.verticalCenter: parent.verticalCenter; x: 28; text: field.hint; color: "#b0ffffff"; visible: !input.text }
        TextInput {
            id: input
            property bool stop: true
            anchors.fill: parent
            anchors.leftMargin: 28
            anchors.rightMargin: 28
            verticalAlignment: TextInput.AlignVCenter
            clip: true
            color: "#ffffff"
            selectionColor: "#66ffffff"
            font { family: win.face; pixelSize: 34 }
            echoMode: field.open ? TextInput.Normal : TextInput.Password
            inputMethodHints: Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
            activeFocusOnTab: true
            Accessible.name: field.hint
            onActiveFocusChanged: if (activeFocus) password.target = input
            onAccepted: password.go()
        }
    }

    // One of the pictures: the device, and its light in the color it has now. Painted, because only that gives light which adds to what is
    // below it, any color and round corners without a graphics effect. The files are read in the size they are drawn in, because a canvas scales badly
    component Picture: Item {
        id: picture

        property string name: ""
        property var light: null
        property var crop: [0.5, 0.5, 1]      // the point in the middle, and how much larger than the frame
        property real across: width           // the size it has after the animation
        property real up: height
        property bool tile: false
        property string shown: ""             // the picture that is painted
        readonly property color tint: win.tone(light)
        readonly property bool lit: !!light
        readonly property real ratio: Screen.devicePixelRatio
        readonly property real whole: Math.max(across * crop[2], up * 1670 / 1043)
        readonly property real fine: Math.min(win.k * ratio, 1670 / whole)   // pixels of the screen, but never more than the files have
        readonly property int wide: Math.round(whole * fine)
        readonly property var files: name ? ["", "-ring", "-screen", "-core"].map(n => Qt.resolvedUrl("art/" + name + n + ".webp")) : []

        onFilesChanged: Qt.callLater(canvas.fetch)
        onWideChanged: Qt.callLater(canvas.fetch)
        onUpChanged: Qt.callLater(canvas.fetch)
        onTintChanged: canvas.requestPaint()
        onLitChanged: canvas.requestPaint()

        Canvas {
            id: canvas

            property var had: []
            property real wide: 0
            property real high: 0

            function fetch() {
                for (const f of had) unloadImage(f)
                had = picture.files
                wide = picture.wide
                high = Math.round(wide * 1043 / 1670)
                for (const f of had) loadImage(f, Qt.size(wide, high))
                arrive()
            }
            function arrive() {
                if (!had.length || !had.every(f => isImageLoaded(f))) return
                width = Math.max(1, Math.round(picture.across * picture.fine)) / picture.ratio
                height = Math.max(1, Math.round(picture.up * picture.fine)) / picture.ratio
                requestPaint()
            }

            transform: Scale { xScale: canvas.width ? picture.width / canvas.width : 1; yScale: canvas.height ? picture.height / canvas.height : 1 }
            onImageLoaded: arrive()
            onPaint: {
                if (!had.length || !had.every(f => isImageLoaded(f))) return
                const g = getContext("2d"), crop = picture.crop, lit = picture.lit, w = Math.round(width * picture.ratio), h = Math.round(height * picture.ratio)
                const x = Math.round(Math.min(0, Math.max(w - wide, w / 2 - crop[0] * wide))), y = Math.round(Math.min(0, Math.max(h - high, h * (picture.tile ? 0.42 : 0.5) - crop[1] * high)))
                const draw = i => g.drawImage(had[i], x, y, wide, high)
                g.reset()
                g.scale(1 / picture.ratio, 1 / picture.ratio)
                if (lit) draw(1)
                draw(2)
                g.globalCompositeOperation = "source-in"
                g.fillStyle = picture.tint
                g.fillRect(0, 0, w, h)
                g.globalCompositeOperation = "qt-screen"
                draw(0)
                g.globalAlpha = 0.8
                if (lit) draw(3)
                g.globalAlpha = 1
                if (picture.tile) {
                    const shade = g.createLinearGradient(0, h, 0, 0), corner = 16 * picture.fine
                    for (const [stop, dark] of [[0, 0.9], [0.38, 0.6], [0.72, 0], [1, 0]]) shade.addColorStop(stop, `rgba(11, 13, 16, ${dark})`)
                    g.globalCompositeOperation = "source-over"
                    g.fillStyle = shade
                    g.fillRect(0, 0, w, h)
                    g.globalCompositeOperation = "destination-out"   // everything outside of the round corners
                    g.fillStyle = "#000000"
                    g.fillRule = Qt.OddEvenFill
                    g.beginPath()
                    g.rect(-1, -1, w + 2, h + 2)
                    g.roundedRect(0, 0, w, h, corner, corner)
                    g.fill()
                }
                picture.shown = picture.name
            }
        }
    }

    // --- the screen ---------------------------------------------------------------------------------------------------
    FocusScope {
        id: stage

        function quietly() { nowhere.forceActiveFocus() }

        width: win.width / win.k
        height: win.height / win.k
        scale: win.k
        transformOrigin: Item.TopLeft
        focus: true
        Keys.onPressed: event => {
            const way = { [Qt.Key_Left]: [-1, 0], [Qt.Key_Right]: [1, 0], [Qt.Key_Up]: [0, -1], [Qt.Key_Down]: [0, 1] }[event.key]
            if (event.key === Qt.Key_Escape) { if (!event.isAutoRepeat) win.back() }
            else if (win.home) win.homeKey(event.key, event.isAutoRepeat)
            else if (way) win.move(way[0], way[1])
            else return
            event.accepted = true
        }

        Item {
            id: nowhere
            focus: true
            Accessible.role: Accessible.PageTab
            Accessible.name: win.home ? win.tiles[win.at].name.replace("\n", " ") + (win.dial ? ": " + win.step.name : "") : win.hero.title
        }

        // the picture. A new one is loaded behind the old one and then fades in over it
        Item {
            id: scenery

            readonly property string want: win.home && win.dial ? win.dial.id === "lights" ? "charge" : win.dial.id : "hero"
            property Picture front: one
            property real throw_: 0
            property real dx: 0

            function change() {
                const behind = front === one ? two : one
                if (front.name === want) return
                fade.complete()
                behind.name = want
                if (behind.shown === want) swap()
            }
            function swap() {
                const old = front
                front = old === one ? two : one
                front.z = 1
                old.z = 0
                if (!old.name || win.s.still) old.name = old.shown = ""
                else fade.restart()
            }
            function painted(picture) { if (picture !== front && picture.shown && picture.shown === want) swap() }

            x: dx
            scale: shake.running ? 1.012 : 1  // so that no edge shows while it shakes
            width: parent.width
            height: parent.height
            onWantChanged: change()
            Component.onCompleted: change()

            Picture { id: one; width: parent.width; height: parent.height; light: win.lightOf(one.name === "charge" ? "lights" : one.name); onShownChanged: scenery.painted(one) }
            Picture { id: two; width: parent.width; height: parent.height; light: win.lightOf(two.name === "charge" ? "lights" : two.name); onShownChanged: scenery.painted(two) }
            ParallelAnimation {
                id: fade
                NumberAnimation { target: scenery.front; property: "opacity"; from: 0; to: 1; duration: 220; easing.type: Easing.OutCubic }
                NumberAnimation { target: scenery.front; property: "x"; from: 12; to: 0; duration: 220; easing.type: Easing.OutCubic }
                onFinished: { const old = scenery.front === one ? two : one; old.name = old.shown = "" }
            }
            SequentialAnimation {
                id: shake
                NumberAnimation { target: scenery; property: "dx"; to: scenery.throw_; duration: 20 }
                NumberAnimation { target: scenery; property: "dx"; to: -scenery.throw_; duration: 40 }
                NumberAnimation { target: scenery; property: "dx"; to: scenery.throw_ * 0.7; duration: 40 }
                NumberAnimation { target: scenery; property: "dx"; to: -scenery.throw_ * 0.4; duration: 40 }
                NumberAnimation { target: scenery; property: "dx"; to: 0; duration: 40 }
            }
        }
        Rectangle { anchors.fill: parent; gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: "#d90b0d10" } GradientStop { position: 0.36; color: "#990b0d10" } GradientStop { position: 0.58; color: "#000b0d10" } } }
        Rectangle { anchors.fill: parent; gradient: Gradient { GradientStop { position: 0.54; color: "#000b0d10" } GradientStop { position: 0.76; color: "#cc0b0d10" } GradientStop { position: 1; color: "#f20b0d10" } } }
        Rectangle { anchors.fill: parent; gradient: Gradient { GradientStop { position: 0; color: "#b00b0d10" } GradientStop { position: 0.13; color: "#000b0d10" } } }
        Rectangle { anchors.fill: parent; color: win.night; visible: !!win.s.ask || win.page === "doctor" || win.page === "parts" }

        // --- the top line ---------------------------------------------------------------------------------------------
        Words { x: 64; y: 30; line: 44; text: "AYANEO 2S"; size: 27; weight: 700 }
        Row {
            anchors { right: parent.right; rightMargin: 64 }
            y: 30
            spacing: 38
            Repeater {
                model: 5
                Row {
                    id: value
                    required property int index
                    readonly property var live: win.s.live || {}
                    readonly property var number: [live.chip_watts, live.degrees, live.fan_rpm, win.raw ? win.s.battery : null, 0][index]
                    visible: number !== null && number !== undefined
                    spacing: 11
                    Item {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: value.index < 4
                        width: 27
                        height: 27
                        opacity: 0.85
                        Icon { name: ["bolt", "heat", "fan", "battery", ""][value.index]; size: 27; color: "#d0ffffff" }
                        Icon { visible: value.index === 3; name: "bars"; size: 27; weight: 2.6; color: "#d0ffffff" }
                    }
                    Words {
                        line: 44
                        size: 25
                        color: "#d0ffffff"
                        text: !value.visible ? "" : [n => Math.round(n) + " W", n => n + " °C", n => (Math.round(n / 50) * 50).toString().replace(/(\d)(\d{3})$/, "$1,$2") + " rpm", n => n + " %", () => clock.time][value.index](value.number)
                    }
                }
            }
        }

        // --- the settings ---------------------------------------------------------------------------------------------
        Item {
            id: settings

            readonly property var steps: win.dial ? win.dial.steps : []
            readonly property int count: steps.length

            anchors.fill: parent
            visible: win.home

            Column {
                x: 64
                y: 196
                width: 700
                Words { width: 900; size: 92; line: 92; weight: 800; text: win.tiles[win.at].name.replace("\n", " ") }
                Item { width: 1; height: 22 }
                Words {
                    width: 620
                    line: 40
                    even: true
                    color: "#d4ffffff"
                    text: win.dial ? win.dial.text || win.step.hint
                        : ({ first: win.s.text, doctor: "Checks all ten parts and says what to do.", parts: "The ten parts and what they do.", remove: "The device is then as it was before." })[win.here] || ""
                }

                // Vibration and color: the name of the step, and below it
                Item { width: 1; height: 44; visible: chosenName.visible }
                Words { id: chosenName; visible: win.here === "vibration" || win.here === "color"; size: 34; line: 47.6; weight: 700; text: win.step.name }
                Item { width: 1; height: 20; visible: chosenName.visible }
                Item {
                    visible: win.here === "vibration"
                    width: 680
                    height: 62
                    Repeater {
                        model: win.here === "vibration" ? settings.count : 0
                        Rectangle {
                            required property int index
                            readonly property real wide: (680 - 8 * (settings.count - 1)) / settings.count
                            x: index * (wide + 8)
                            width: wide
                            height: 62
                            radius: 7
                            color: index > win.now ? "#2bffffff" : !win.inside ? "#8cffffff" : index < win.now ? "#c0ffffff" : "#ffffff"
                            border { width: index === win.now && !win.inside ? 3 : 0; color: "#d0ffffff" }
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -8
                        preventStealing: true
                        function set(x) { win.choose(Math.floor((x - 4) / 688 * settings.count)) }
                        onPressed: mouse => {
                            const old = win.now
                            win.touched = win.inside = true
                            set(mouse.x)
                            if (win.now === old && win.dial.free && win.dial.steps[old].number) { win.tell({ "do": "feel" }); win.feel(win.dial.steps[old].number) }
                        }
                        onPositionChanged: mouse => set(mouse.x)
                    }
                }
                Item {
                    id: hues

                    readonly property int columns: Math.ceil(settings.count / 2)
                    readonly property real disc: columns > 7 ? 72 : 76
                    readonly property real across: columns > 1 ? (680 - disc) / (columns - 1) : 0

                    visible: win.here === "color"
                    width: 680
                    height: 2 * disc + 14
                    Repeater {
                        model: win.here === "color" ? settings.count : 0
                        Rectangle {
                            id: hue
                            required property int index
                            readonly property var step: settings.steps[index] || { hue: null, name: "" }
                            x: index % hues.columns * hues.across
                            y: Math.floor(index / hues.columns) * (hues.disc + 14)
                            width: hues.disc
                            height: hues.disc
                            radius: width / 2
                            color: step.hue ? win.tone(step.hue) : "#1fffffff"
                            Accessible.role: Accessible.RadioButton
                            Accessible.name: step.name
                            Accessible.checked: index === win.now
                            Accessible.onPressAction: win.choose(index)
                            Shape {
                                visible: !hue.step.hue
                                anchors.centerIn: parent
                                width: 76; height: 76
                                preferredRendererType: Shape.CurveRenderer
                                ShapePath { strokeColor: "#ffffff"; strokeWidth: 4; capStyle: ShapePath.RoundCap; startX: 26; startY: 50; PathLine { x: 50; y: 26 } }
                            }
                            Rectangle {
                                visible: hue.index === win.now
                                anchors.fill: parent
                                anchors.margins: win.inside ? -11 : -8
                                radius: width / 2
                                color: "transparent"
                                border { width: win.inside ? 6 : 3; color: win.inside ? "#ffffff" : "#c0ffffff" }
                            }
                            MouseArea { anchors.fill: parent; anchors.margins: -5; onPressed: { win.touched = win.inside = true; win.choose(hue.index) } }
                        }
                    }
                }

                // Fan and charge lights: every step has room for its name
                Item { width: 1; height: 46; visible: segments.visible }
                Row {
                    id: segments
                    visible: win.here === "fan" || win.here === "lights"
                    spacing: 10
                    Repeater {
                        model: segments.visible ? settings.count : 0
                        Rectangle {
                            id: segment
                            required property int index
                            readonly property bool on: index === win.now
                            width: (680 - 10 * (settings.count - 1)) / settings.count
                            height: 84
                            radius: 14
                            color: !on ? press.pressed ? "#4dffffff" : "#1fffffff" : win.inside ? "#ffffff" : "#4dffffff"
                            border { width: on && !win.inside ? 3 : 0; color: "#b0ffffff" }
                            Accessible.role: Accessible.RadioButton
                            Accessible.name: label.text
                            Accessible.checked: on
                            Accessible.onPressAction: win.choose(index)
                            Text {
                                id: label
                                anchors { fill: parent; leftMargin: 6; rightMargin: 6 }
                                text: (settings.steps[segment.index] || { name: "" }).name
                                color: segment.on && win.inside ? win.night : "#ffffff"
                                font { family: win.face; pixelSize: 27; variableAxes: win.bold(segment.on ? 700 : 600) }
                                wrapMode: Text.WordWrap
                                lineHeight: 0.9
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                            MouseArea { id: press; anchors.fill: parent; onPressed: { win.touched = win.inside = true; win.choose(segment.index) } }
                        }
                    }
                }

                // how fast the fan turns at which temperature, and where it is now
                Item { width: 1; height: 30; visible: chart.visible }
                Item {
                    id: chart

                    readonly property var curve: win.here === "fan" && win.step.curve || []
                    readonly property var degrees: win.s.live ? win.s.live.degrees : null
                    readonly property real spot: Math.max(40, Math.min(90, degrees || 0))

                    function px(t) { return (t - 40) / 50 * 680 }
                    function py(p) { return 170 - p * 1.6433 }
                    function height_(points, t) {   // on the line
                        const i = points.findIndex(p => p[0] > t)
                        if (i <= 0) return points[i < 0 ? points.length - 1 : 0][1]
                        const a = points[i - 1], b = points[i]
                        return a[1] + (b[1] - a[1]) * (t - a[0]) / (b[0] - a[0])
                    }
                    function path(points) { return points.length ? [40, ...points.map(p => p[0]).filter(t => t > 40 && t < 90), 90].map(t => Qt.point(px(t), py(height_(points, t)))) : [] }
                    function speed(points, t) { return points.reduce((had, p) => p[0] <= t ? p[1] : had, points[0][1]) }   // the fan keeps the speed of a point until the next one

                    visible: curve.length > 0
                    width: 680
                    height: 199
                    Repeater {
                        model: chart.visible ? settings.count + 1 : 0   // the last one is the one in use, on top
                        Shape {
                            id: graph
                            required property int index
                            readonly property bool on: index === settings.count
                            visible: on || index !== win.now
                            preferredRendererType: Shape.CurveRenderer
                            ShapePath {
                                strokeColor: graph.on ? "#ffffff" : "#3dffffff"
                                strokeWidth: graph.on ? 6.8 : 3.4
                                fillColor: "transparent"
                                capStyle: ShapePath.RoundCap
                                joinStyle: ShapePath.RoundJoin
                                PathPolyline { path: chart.path(graph.on ? chart.curve : (settings.steps[graph.index] || {}).curve || []) }
                            }
                        }
                    }
                    Rectangle {
                        id: spot
                        visible: chart.visible && !!chart.degrees
                        x: chart.px(chart.spot) - width / 2
                        y: visible ? chart.py(chart.height_(chart.curve, chart.spot)) - height / 2 : 0
                        width: 35
                        height: 35
                        radius: width / 2
                        color: win.tone(win.s.ring)
                        border { width: 5.7; color: win.night }
                    }
                    Words {
                        id: heat
                        visible: spot.visible
                        x: Math.min(spot.x + 42, 680 - width)
                        y: spot.y + (x < spot.x + 42 ? 38 : 26)
                        size: 23.8
                        weight: 700
                        text: visible ? chart.degrees + " °C, " + chart.speed(chart.curve, chart.degrees) + " %" : ""
                    }
                    Words { visible: !heat.visible || heat.x > width + 24 || heat.y + heat.height < y; y: 173; size: 23.8; weight: 500; color: "#b0ffffff"; text: "40 °C" }   // makes room for the words of a cold device
                    Words { y: 173; anchors.right: parent.right; size: 23.8; weight: 500; color: "#b0ffffff"; text: "90 °C" }
                }

                // the battery in the colors of the rings
                Item { width: 1; height: 40; visible: charge.visible }
                Column {
                    id: charge

                    readonly property real share: Math.max(0.02, win.s.battery / 100)

                    visible: win.here === "lights"
                    spacing: 12
                    Row {
                        spacing: 10
                        Words { size: 26; line: 36.4; weight: 700; text: "Battery" }
                        Words { size: 26; line: 36.4; color: "#d0ffffff"; text: win.s.battery + " %" }
                    }
                    Item {
                        width: 680
                        height: 26
                        Rectangle { anchors.fill: parent; radius: 6; opacity: 0.22; gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: "#ff2a1a" } GradientStop { position: 0.5; color: "#ffd400" } GradientStop { position: 1; color: "#2fe04a" } } }
                        Rectangle {
                            id: full
                            readonly property color end: charge.share > 0.5 ? win.blend(Qt.color("#ffd400"), Qt.color("#2fe04a"), charge.share * 2 - 1) : win.blend(Qt.color("#ff2a1a"), Qt.color("#ffd400"), charge.share * 2)
                            width: 680 * charge.share
                            height: 26
                            radius: 6
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: "#ff2a1a" }
                                GradientStop { position: Math.min(0.999, 0.5 / charge.share); color: charge.share > 0.5 ? "#ffd400" : full.end }
                                GradientStop { position: 1; color: full.end }
                            }
                        }
                    }
                }
            }

            // --- the tiles --------------------------------------------------------------------------------------------
            Item {   // the shadow of the tile you are on, below all of them
                readonly property Item owner: tileList.count ? tileList.itemAt(win.at) : null
                visible: !!owner && !win.inside
                x: shelf.x + (owner ? owner.x : 0)
                y: shelf.y + (owner ? owner.y : 0)
                width: owner ? owner.width : 0
                height: owner ? owner.height : 0
                Repeater { model: 12; Rectangle { required property int index; anchors.fill: parent; anchors.margins: 6 - 4 * index; anchors.topMargin: 24 - 4 * index; anchors.bottomMargin: -12 - 4 * index; radius: 16 + 4 * index; color: "#12000000" } }
            }
            Row {
                id: shelf

                readonly property int small: win.tiles.filter(t => t.icon).length
                readonly property int large: win.tiles.length - small
                readonly property real wide: large ? Math.min(400, (parent.width - 128 - 17 * (win.tiles.length - 1) - 136 * small) / (large + 296 / 245 - 1)) : 0

                x: 64
                y: parent.height - 98 - 212
                height: 212
                spacing: 17
                Repeater {
                    id: tileList
                    model: win.tiles.length
                    Item {
                        id: tile

                        required property int index
                        readonly property var is: win.tiles[index] || { id: "", name: "", icon: "", value: "" }
                        readonly property bool on: index === win.at
                        readonly property real wide: is.icon ? on ? 156 : 136 : on ? shelf.wide * 296 / 245 : shelf.wide
                        readonly property real high: on ? 212 : 188

                        y: 212 - height
                        width: wide
                        height: high
                        Behavior on width { enabled: !win.s.still && settings.visible; NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        Behavior on height { enabled: !win.s.still && settings.visible; NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        Accessible.role: Accessible.Button
                        Accessible.name: is.name.replace("\n", " ") + (is.value ? ": " + is.value : "")
                        Accessible.onPressAction: finger.clicked(null)

                        Rectangle { anchors.fill: parent; radius: 16; color: finger.pressed ? "#2b3138" : "#1c2025" }
                        Picture {
                            readonly property var crops: ({ vibration: [0.70, 0.35, 1.9], fan: [0.80, 0.27, 1.9], color: [0.725, 0.40, 1.9], charge: [0.78, 0.33, 1.7] })
                            anchors.fill: parent
                            tile: true
                            name: tile.is.icon ? "" : tile.is.id === "lights" ? "charge" : tile.is.id
                            crop: crops[name] || [0.5, 0.5, 1]
                            across: tile.wide
                            up: tile.high
                            light: win.lightOf(tile.is.id)
                            visible: name !== ""
                        }
                        Icon { visible: tile.is.icon !== ""; x: 14; y: 18; size: 46; name: tile.is.icon }
                        Words { visible: tile.is.icon !== ""; x: 14; width: parent.width - 24; anchors.bottom: parent.bottom; anchors.bottomMargin: 14; size: 23; line: 26.7; weight: 600; text: visible ? tile.is.name : "" }
                        Words { visible: !tile.is.icon; x: 18; width: parent.width - 30; anchors.bottom: parent.bottom; anchors.bottomMargin: 46; size: 26; line: 31.7; weight: 700; most: 1; text: visible ? tile.is.name : "" }
                        Words { visible: !tile.is.icon; x: 18; width: parent.width - 30; anchors.bottom: parent.bottom; anchors.bottomMargin: 14; size: 24; line: 29.3; most: 1; color: "#d0ffffff"; text: tile.is.value }
                        Frame { visible: tile.on; line: win.inside ? 3 : 5; border.color: win.inside ? "#80ffffff" : "#ffffff" }
                        MouseArea {
                            id: finger
                            anchors.fill: parent
                            onClicked: {
                                win.touched = true
                                win.leave()
                                win.view = tile.is.id
                                if (tile.is.icon) win.enter()   // there is nothing to set, so it opens at once
                            }
                        }
                    }
                }
            }
        }

        // --- everything else: what is going on, what you can do, and the ten parts --------------------------------------
        Item {
            id: hall

            anchors.fill: parent
            visible: win.heroShown

            Column {
                id: story
                x: 64
                y: 196
                width: 720
                Words { id: title; width: 720; size: 80; line: 83.2; weight: 800; even: true; text: win.hero.title; Accessible.role: Accessible.Heading }
                Item { width: 1; height: 22 }
                Words { id: tale; width: 620; line: 40; even: true; color: "#d4ffffff"; text: win.hero.text }
                Item { width: 1; height: 24; visible: why.visible }
                Flickable {
                    id: why

                    property bool stop: contentHeight > height + 1

                    visible: !win.page && !win.s.ready && win.s.reasons.length > 0
                    width: 680
                    height: Math.min(contentHeight, hall.height - 310 - 24 - 36 - 24 - buttons.height - 196 - title.height - tale.height - 22)
                    contentHeight: list.height
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    Keys.onPressed: event => {
                        const by = event.key === Qt.Key_Down ? 1 : event.key === Qt.Key_Up ? -1 : 0
                        if (!by || (by > 0 ? atYEnd : atYBeginning)) return
                        contentY = Math.max(0, Math.min(contentHeight - height, contentY + by * 68))
                        event.accepted = true
                    }
                    Column {
                        id: list
                        width: 680
                        spacing: 10
                        Repeater {
                            model: win.s.reasons.length
                            Words {
                                required property int index
                                readonly property var reason: win.s.reasons[index] || ["", "", ""]
                                width: 660
                                size: 26
                                line: 33
                                rich: true
                                color: "#d4ffffff"
                                text: `<font color="${reason[2] === "left" ? "#ffffff" : win.alarm}">${reason[0]}.</font> ` + reason[1].replace(/&/g, "&amp;").replace(/</g, "&lt;")
                            }
                        }
                    }
                    Bar { list: why }
                    Frame { parent: story; anchors { fill: undefined; margins: 0 } x: -14; y: why.y - 10; width: 680 + 46; height: why.height + 20; line: 4; inner: 12; visible: why.visible && why.focus }
                }
                Item { width: 1; height: 46; visible: way.visible }
                Rectangle {
                    id: way
                    visible: win.s.working && !win.page
                    width: 680
                    height: 14
                    radius: 7
                    color: "#2effffff"
                    Rectangle {
                        readonly property real share: win.s.total ? Math.min(1, (win.s.done + (win.s.parts.some(p => p.mark === "now") ? 0.4 : 0)) / win.s.total) : 0
                        width: Math.max(14, 680 * share)
                        height: 14
                        radius: 7
                        Behavior on width { enabled: !win.s.still; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    }
                }
                Item { width: 1; height: why.visible ? 36 : way.visible ? 40 : 44 }
                Flow {
                    id: buttons
                    width: 720
                    spacing: 16
                    Repeater {
                        model: win.hero.buttons.length
                        Tap {
                            required property int index
                            readonly property var is: win.hero.buttons[index] || ["", ""]
                            main: index === 0 && is[1] !== "stop"
                            implicitHeight: win.hero.buttons[0] && win.hero.buttons[0][1] === "stop" ? 84 : 96
                            sign: main ? "A" : is[1] === "settings" || is[1] === "stop" && !win.page ? "B" : ""
                            label: is[0]
                            onHit: win.act(is[1])
                        }
                    }
                }
            }

            Grid {
                id: cards

                readonly property bool mixed: win.s.kind !== "removed" && win.s.kind !== "unfit" && win.s.kind !== "looking" && win.s.kind !== "paused" && win.s.parts.some(p => p.mark !== "none")

                x: 64
                y: parent.height - 98 - 212
                columns: 5
                spacing: 16
                Repeater {
                    model: win.s.parts.length
                    Rectangle {
                        id: card

                        required property int index
                        readonly property var part: win.s.parts[index] || { id: "", name: "", text: "", mark: "none" }
                        readonly property bool dim: cards.mixed && (part.mark === "wait" && win.s.job !== "remove" || part.mark === "none" && win.s.kind !== "update" || part.mark === "left")
                        readonly property string mark: !cards.mixed ? "" : part.mark === "none" && win.s.kind === "update" ? "load" : ({ ok: "check", old: "load", off: "power", bad: "alarm", net: "alarm", left: "dash" })[part.mark] || ""
                        readonly property bool tight: cards.mixed   // the same for all, or names and marks do not line up

                        width: (stage.width - 128 - 64) / 5
                        height: 98
                        radius: 16
                        color: part.mark === "now" ? "#40ffffff" : dim ? "#15181c" : "#1c2025"
                        border { width: part.mark === "now" ? 3 : 0; color: "#c0ffffff" }
                        Accessible.role: Accessible.ListItem
                        Accessible.name: part.name + ": " + part.text
                        Icon { x: card.tight ? 18 : 22; anchors.verticalCenter: parent.verticalCenter; size: card.tight ? 36 : 40; name: card.part.id; color: named.color }
                        Text {
                            id: named
                            x: card.tight ? 66 : 80
                            anchors.verticalCenter: parent.verticalCenter
                            text: card.part.name
                            color: card.dim ? "#a8ffffff" : "#ffffff"
                            font { family: win.face; pixelSize: card.tight ? 25 : 28; variableAxes: win.bold(700) }
                            scale: card.tight ? Math.min(1, (card.width - 66 - 48) / implicitWidth) : 1
                            transformOrigin: Item.Left
                        }
                        Icon {
                            visible: card.mark !== ""
                            anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
                            size: 26
                            weight: card.mark === "load" || card.mark === "power" ? 2.4 : 3
                            name: card.mark
                            color: card.mark === "alarm" ? win.alarm : named.color
                        }
                    }
                }
            }
        }

        // --- what the ten parts do ------------------------------------------------------------------------------------
        Item {
            anchors.fill: parent
            visible: win.page === "parts"
            Words { x: 64; y: 196; size: 80; line: 83.2; weight: 800; text: "What is installed" }
            Words { x: 64; y: 301; line: 40; color: "#d4ffffff"; text: win.s.title === "Everything is set up" ? win.s.text : win.s.title + ". " + win.s.text }
            Grid {
                x: 64
                y: parent.height - 98 - 554
                columns: 2
                spacing: 16
                flow: Grid.TopToBottom
                rows: 5
                Repeater {
                    model: win.s.parts.length
                    Rectangle {
                        id: part
                        required property int index
                        readonly property var is: win.s.parts[index] || { id: "", name: "", text: "", mark: "none" }
                        readonly property var why: win.s.reasons.find(r => r[0] === is.name)
                        readonly property bool dim: is.mark === "none" || is.mark === "left"
                        width: (stage.width - 128 - 16) / 2
                        height: 98
                        radius: 16
                        color: dim ? "#15181c" : "#1c2025"
                        Accessible.role: Accessible.ListItem
                        Accessible.name: is.name + ": " + does.text
                        Icon { x: 22; anchors.verticalCenter: parent.verticalCenter; name: part.is.id; color: part.dim ? "#a8ffffff" : "#ffffff" }
                        Words { x: 80; anchors.verticalCenter: parent.verticalCenter; size: 28; weight: 700; text: part.is.name; color: part.dim ? "#a8ffffff" : "#ffffff" }
                        Words { id: does; x: 306; width: parent.width - 306 - 74; anchors.verticalCenter: parent.verticalCenter; size: 26; line: 31; most: 3; color: "#d0ffffff"; text: part.why ? part.why[1] : part.is.mark === "none" ? "Not installed" : part.is.text }
                        Icon {
                            readonly property string mark: ({ ok: "check", old: "load", off: "power", bad: "alarm", net: "alarm", left: "dash" })[part.is.mark] || ""
                            visible: mark !== ""
                            anchors { right: parent.right; rightMargin: 22; verticalCenter: parent.verticalCenter }
                            size: 32
                            weight: mark === "load" || mark === "power" ? 2.4 : 3
                            name: mark
                            color: mark === "alarm" ? win.alarm : part.dim ? "#a8ffffff" : "#ffffff"
                        }
                    }
                }
            }
        }

        // --- what the check found -------------------------------------------------------------------------------------
        Item {
            id: clinic

            readonly property var report: win.s.report || { busy: true, title: "Looking…", saved: "", lines: [], again: false }
            readonly property bool trouble: report.lines.some(l => l[0] === "problem")

            anchors.fill: parent
            visible: win.page === "doctor"
            Column {
                x: 64
                y: 196
                width: 680
                Words { width: 620; size: 80; line: 83.2; weight: 800; even: true; text: clinic.report.title }
                Item { width: 1; height: 22 }
                Words {
                    width: 560
                    line: 40
                    even: true
                    color: "#d4ffffff"
                    text: clinic.report.busy ? "This takes a few seconds." : clinic.report.saved || (clinic.trouble ? "Start with the first one. The report for GitHub contains no names and no addresses." : "Something wrong anyway? Save a report for GitHub. It contains no names and no addresses.")
                }
                Item { width: 1; height: 44 }
                Flow {
                    width: 680
                    spacing: 16
                    visible: !clinic.report.busy
                    Repeater {
                        model: clinic.report.again ? [["Set up again", "setup"], ["Save a report", "save"]] : [["Save a report", "save"], ["Check again", "check"]]
                        Tap { required property var modelData; required property int index; main: index === 0; implicitHeight: 96; sign: main ? "A" : ""; label: modelData[0]; onHit: win.act(modelData[1]) }
                    }
                }
            }
            ListView {
                id: findings

                property bool stop: count > 0

                anchors { right: parent.right; top: parent.top; bottom: parent.bottom; rightMargin: 64 + 34; topMargin: 130 + 24; bottomMargin: 98 + 24 }
                width: parent.width - 760 - 64 - 68
                clip: true
                activeFocusOnTab: true
                boundsBehavior: Flickable.StopAtBounds
                model: clinic.report.lines.length
                spacing: 24
                Accessible.role: Accessible.List
                Accessible.name: "What the check found"
                Keys.onPressed: event => {
                    const by = event.key === Qt.Key_Down ? 1 : event.key === Qt.Key_Up ? -1 : 0
                    if (!by) return
                    contentY = Math.max(originY, Math.min(originY + Math.max(0, contentHeight - height), contentY + by * 140))
                    event.accepted = true
                }
                delegate: Item {
                    id: finding
                    required property int index
                    readonly property var line: clinic.report.lines[index] || ["ok", "", "", ""]
                    width: findings.width - 20
                    height: says.height
                    Accessible.role: Accessible.ListItem
                    Accessible.name: line.slice(1).join(": ")
                    Icon { y: 3; size: 32; weight: 3; name: ({ problem: "alarm", note: "dash" })[finding.line[0]] || "check"; color: finding.line[0] === "problem" ? win.alarm : "#ffffff" }
                    Column {
                        id: says
                        x: 54
                        width: parent.width - 54
                        Words { width: parent.width; size: 28; line: 38; weight: 700; text: finding.line[1] }
                        Words { width: parent.width; size: 26; line: 33; color: "#d0ffffff"; text: finding.line[2] }
                        Words { width: parent.width; size: 26; line: 33; text: finding.line[3] }
                    }
                }
                Rectangle { parent: findings.parent; z: -1; anchors.fill: findings; anchors.margins: -24; anchors.leftMargin: -34; anchors.rightMargin: -34; radius: 16; color: "#1c2025"; visible: findings.count > 0; Frame { visible: findings.focus } }
                Bar { list: findings }
                Rectangle {   // the last line fades out as long as there is more below
                    parent: findings
                    anchors { left: parent.left; right: parent.right; rightMargin: 14; bottom: parent.bottom }
                    height: 96
                    visible: findings.contentHeight > findings.height + 1 && !findings.atYEnd
                    gradient: Gradient { GradientStop { position: 0; color: "#001c2025" } GradientStop { position: 1; color: "#1c2025" } }
                }
            }
        }

        // --- the bottom line ------------------------------------------------------------------------------------------
        Item {
            x: 64
            y: parent.height - 98
            width: parent.width - 128
            height: 98
            visible: !win.s.ask
            Icon { id: flag; visible: win.warned; anchors.verticalCenter: said.verticalCenter; size: 32; weight: 3; name: "alarm"; color: win.alarm }
            Words {
                id: said
                x: flag.visible ? 42 : 0
                y: 49 - height / 2
                width: parent.width - x - keys.width - 60
                size: 25
                line: 32
                most: 2
                color: win.warned ? "#ffffff" : "#b0ffffff"
                text: win.status
            }
            Words { visible: win.s.working && !win.home && !win.page; anchors.right: parent.right; y: 31; size: 25; line: 35; color: "#d8ffffff"; text: win.s.done + " of " + win.s.total + " done" }
        }
        Row {
            id: keys
            anchors { right: parent.right; rightMargin: 64 }
            y: parent.height - 85
            spacing: 38
            Repeater {
                model: win.hints.length
                Item {
                    id: hint
                    required property int index
                    readonly property var is: win.hints[index] || ["", ""]
                    width: what.x + what.width
                    height: 72
                    Disc { id: which; visible: sign !== ""; anchors.verticalCenter: parent.verticalCenter; sign: hint.is[0]; opacity: push.pressed ? 0.7 : 1 }
                    Words { id: what; x: which.visible ? which.width + 12 : 0; opacity: push.pressed ? 0.7 : 1; anchors.verticalCenter: parent.verticalCenter; size: 25; color: "#d8ffffff"; text: hint.is[1] }
                    MouseArea { id: push; anchors.fill: parent; anchors.leftMargin: -14; anchors.rightMargin: -14; enabled: hint.is[0].length < 2; onClicked: !hint.is[0] ? Qt.quit() : hint.is[0] === "B" ? win.back() : win.homeKey(Qt.Key_Return, false) }
                }
            }
        }

        // --- the password, with a keyboard of its own: Steam's needs two buttons at once and covers half of the window ---
        Item {
            id: password

            readonly property bool fresh: !!win.s.ask && win.s.ask.new
            readonly property bool busy: !!win.s.ask && win.s.ask.busy
            readonly property string error: win.s.ask ? win.s.ask.error : ""
            property var target: first
            property alias first: once.input
            property bool caps: false
            property bool signs: false
            property bool open: false

            function type(text) { target.insert(target.cursorPosition, text); caps = false }
            function erase() { if (target.selectedText) target.remove(target.selectionStart, target.selectionEnd); else if (target.cursorPosition > 0) target.remove(target.cursorPosition - 1, target.cursorPosition) }
            function clear() { once.input.clear(); twice.input.clear(); target = first; caps = signs = open = false }
            function go() {
                if (busy || win.sent) return
                if (fresh && once.input.text && !twice.input.text) { twice.input.forceActiveFocus(); target = twice.input; return }
                if (!once.input.text) return win.stops(keyboard.itemAt(1), [])[0].forceActiveFocus()
                win.send({ "do": "password", text: once.input.text, again: twice.input.text })
                clear()
                first.forceActiveFocus()
            }

            anchors.fill: parent
            visible: !!win.s.ask
            onVisibleChanged: { clear(); if (visible) first.forceActiveFocus() }
            Keys.onPressed: event => {   // somebody types on a real keyboard while the focus is somewhere else
                if (event.text.length !== 1 || event.text < " " || event.modifiers & (Qt.ControlModifier | Qt.AltModifier)) { if (event.key !== Qt.Key_Backspace) return; erase() }
                else type(event.text)
                event.accepted = true
            }

            Words { x: 64; y: 104; size: 64; line: 68; weight: 800; text: password.fresh ? "Choose a password" : "Your password" }
            Words {
                x: 64
                y: 182
                line: 40
                text: password.error || (password.fresh ? "SteamOS has none yet. Remember it, you will need it again." : "The one you have set in SteamOS. It stays on this device.")
                color: password.error ? win.alarm : "#d4ffffff"
            }
            Row {
                x: 64
                y: 246
                width: parent.width - 128
                spacing: 12
                opacity: password.busy ? 0.5 : 1
                Field { id: once; width: password.fresh ? (parent.width - show.width - 2 * parent.spacing) / 2 : parent.width - show.width - parent.spacing; hint: "Password"; open: password.open }
                Field { id: twice; width: once.width; visible: password.fresh; hint: "The same again"; open: password.open }
                Tap { id: show; width: 160; label: password.open ? "Hide" : "Show"; keepsFocus: true; onHit: password.open = !password.open }
            }
            Words { x: 64; y: 346; size: 25; line: 40; color: "#b0ffffff"; text: "Other letters: Steam button + X opens Steam's keyboard." }
            Column {
                id: board

                readonly property real gap: 12
                readonly property real key: (width - 9 * gap) / 10

                x: 64
                y: 402
                width: parent.width - 128
                spacing: gap
                Repeater {
                    id: keyboard
                    model: 4
                    Row {
                        id: keyRow
                        required property int index
                        readonly property string chars: (password.signs ? ["!@#$%^&*()", "-_=+/\\|~`'", "[]{}<>;:", "\",.?"] : ["1234567890", "qwertyuiop", "asdfghjkl", "zxcvbnm"])[index]
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: board.gap
                        Tap { visible: keyRow.index === 3; enabled: !password.signs; opacity: enabled ? 1 : 0.35; width: board.key * 1.5 + board.gap / 2; height: 96; label: "Shift"; strong: password.caps; keepsFocus: true; onHit: password.caps = !password.caps }
                        Repeater {
                            model: keyRow.chars.length
                            Tap {
                                required property int index
                                readonly property string letter: keyRow.chars.charAt(index)
                                width: board.key
                                height: 96
                                label: password.caps ? letter.toUpperCase() : letter
                                keepsFocus: true
                                onHit: password.type(label)
                            }
                        }
                        Tap { visible: keyRow.index === 3; width: board.key * 1.5 + board.gap / 2; height: 96; label: "Delete"; keepsFocus: true; onHit: password.erase() }
                    }
                }
                Row {
                    spacing: board.gap
                    Tap { width: board.key * 1.5 + board.gap / 2; height: 96; label: password.signs ? "abc" : "#+="; keepsFocus: true; onHit: password.signs = !password.signs }
                    Tap { width: board.key * 5.5 + board.gap * 4.5; height: 96; label: "Space"; keepsFocus: true; onHit: password.type(" ") }
                    Tap { width: board.width - x; height: 96; label: password.busy ? "Checking…" : "Continue"; strong: true; keepsFocus: true; onHit: password.go() }
                }
            }
        }
    }
}
