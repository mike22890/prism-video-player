import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Dialogs
import QtMultimedia
import Qt.labs.settings 1.1
import VOLTA
import "qrc:/qml"

/*
 * VOLTA 主入口。
 *
 * 网格是「按需长出来的」：默认一格，双击队列项再开一格，最多四格。
 * 一打开就把四个格子全塞满不是功能，那是把用户的选择权提前用完了。
 */
ApplicationWindow {
    id: win
    width: 1280
    height: 800
    minimumWidth: 900
    minimumHeight: 600
    visible: true
    title: "Prism — 多格视频播放器"

    flags: (typeof Qt !== "undefined" && Qt.platform && Qt.platform.os === "windows")
           ? (Qt.Window | Qt.FramelessWindowHint)
           : Qt.Window

    // 不透明窗口底色：保住 GL surface，全屏切换不黑屏。
    // 桌面不透进来靠 ThemeBackdrop 里那层不透明实心底（面板半透明只透它上面的动画）。
    color: Theme.bg

    // ── 主题音效 ─────────────────────────────────────────────
    // 每个主题一个专属 wav，切主题时 loadTheme 设好 Theme.soundPath，这里播。
    // 静音/缺文件时 source 为空，play() 静默失败，不影响界面。
    SoundEffect { id: themeSfx; volume: 0.55 }

    // ── 网格状态 ────────────────────────────────────────────
    // slotIdx[i] = 第 i 格放队列里的第几项；-1 = 空。slot0 永远跟当前项。
    property var slotIdx: []   // slotIdx[i] = 第 i 格（i>=1）放的队列下标
    property int gridCount: 1
    // 循环模式：全局（0 关 / 1 单集 / 2 整个队列），每个格子一起听令
    property int loopMode: 0
    property string lastDir: ""
    onGridCountChanged: console.log("VOLTA grid count=" + gridCount + " slots=" + JSON.stringify(slotIdx))
    property int viewStackDepth: 0
    property string viewMode: "grid"
    property int focusSlotId: 0
    // 格子对象由 delegate 自己登记进来 —— 比 grid.itemAt() 稳：
    // 不依赖 Layout 的实现细节，也不依赖 id 在函数作用域里能不能解析。
    property var slotRefs: []
    function registerSlot(i, item) {
        var a = slotRefs.slice()
        a[i] = item
        slotRefs = a            // 整只重新赋值，绑定才会重算
    }
    function trimSlotRefs(n) {
        // 4 个 VideoSlot 固定常驻（只用 visible 上场），不再销毁 → 登记表不动。
        // 保留函数空壳：调用点不用改，读的人也知道这里不再是「销毁 delegate」。
    }
    // 焦点格：跟着 focusSlotId 和登记表走
    readonly property var focusedSlot: {
        var id = focusSlotId
        return (id >= 0 && id < slotRefs.length) ? slotRefs[id] : null
    }

    readonly property bool isFullScreen: WindowCtl.fullScreen
    // 顶栏「正在播放」显示当前第 1 格的片名（以前绑的是 toastText，提示条一消失就没了）
    readonly property string currentTitle: {
        var _ = App.playlist.length
        var p = App.pathAt(App.currentIndex)
        if (!p) return ""
        return p.split(/[\\/]/).pop().replace(/\.[^.]+$/, "")
    }
    // 搜索框正在输入时，所有单键快捷键让路（否则打 "/" "t" "b" 直接触发播放器动作）
    readonly property bool typing: listPanel.searchFocused
    property bool helpOpen: false
    property string pickerMode: ""        // "" | theme | shader
    // 正在拖/拉窗口边框（WM_ENTERSIZEMOVE..WM_EXITSIZEMOVE）。拖动期间装饰动画
    // 一律停 —— 每一帧动画都要一次 present，而一次 present 就是 12~15ms；
    // 它和「跟手」抢的是同一个 vsync，抢输了窗口就掉到鼠标后面。
    readonly property bool windowResizing: WindowCtl.resizing

    // ── 主题 / 着色器 ─────────────────────────────────────────
    // 主题从 Theme 单例动态读（themes/ 下每个带 theme.json 的目录就是一个主题），
    // 加主题只要丢个目录进去，不用改这里 —— 不然「切换后逻辑死亡」。
    readonly property var themeIds: Theme.availableThemes()
    // 主题显示名：英文界面用英文名，中文界面用 theme.json 的中文名。
    // 读一次 App.language 建立依赖 —— 否则切语言时这个绑定不重算，名字卡在旧语言。
    readonly property var themeLabels: {
        var lang = App.language
        var enNames = {
            default: "Dark·Silence", gameboy: "GameBoy·4Green", nes: "8bit·NES",
            synthwave: "Synthwave·Sunset", terminal: "Terminal·Phosphor",
            determination: "Determination·Mono", winxp: "Blue·Luna"
        }
        var out = []
        for (var i = 0; i < themeIds.length; ++i) {
            var t = Theme.themeNameFor(themeIds[i])
            if (lang === "en") {
                var en = enNames[themeIds[i]]
                out.push(en || themeIds[i])
            } else {
                out.push(t || themeIds[i])
            }
        }
        return out
    }
    property int themeIdx: 0
    readonly property var shaderProfiles: ["", "crt", "vhs", "neon", "lcd", "pixel", "holo"]
    readonly property var shaderLabels: [App.tr["shader.off"], App.tr["shader.crt"], App.tr["shader.vhs"], App.tr["shader.neon"], App.tr["shader.lcd"], App.tr["shader.pixel"], App.tr["shader.holo"]]
    property int shaderIdx: 0
    readonly property string shaderProfile: shaderProfiles[shaderIdx]
    readonly property string themeLabel: themeLabels[themeIdx]
    readonly property string shaderLabel: shaderLabels[shaderIdx]

    // 队列页签 = 网格里正在放的这几格（跟「库」终于不是同一份数据了）
    readonly property var gridItems: {
        var _ = App.playlist.length          // 建立依赖
        var g = win.gridCount
        var out = []
        for (var i = 0; i < g; ++i) {
            var idx = (i === 0) ? App.currentIndex : win.slotIdx[i]
            if (idx === undefined || idx < 0) continue
            var p = App.pathAt(idx)
            if (p === "") continue
            var f = p.split(/[\\/]/).pop().replace(/\.[^.]+$/, "")
            out.push({ n: f, path: p, slot: "SLOT " + (i + 1), slotId: i,
                       cur: (i === 0), index: idx })
        }
        return out
    }

    function sourceForSlot(slotId) {
        var _ = App.playlist.length
        var idx = (slotId === 0) ? App.currentIndex : slotIdx[slotId]
        if (idx === undefined || idx < 0) return ""
        return App.pathAt(idx)
    }

    function addToGrid(index) {
        if (index < 0) return
        console.log("VOLTA addToGrid index=" + index + " gridBefore=" + gridCount)
        if (gridCount >= 4) {               // 硬上限：界面只有 4 个格子
            toast(App.tr["msg.maxSlots"])
            return
        }
        if (gridCount >= App.playlistCount) {
            toast(App.tr["msg.queued"])
            return
        }
        var a = slotIdx.slice()
        a[gridCount] = index
        slotIdx = a
        gridCount = gridCount + 1
        toast("第 " + gridCount + " 格：" + (App.pathAt(index) + "").split(/[\\/]/).pop())
    }

    function applyLoopMode(mode) {
        loopMode = mode
        console.log("VOLTA loop -> " + mode)
        // 同步给所有 4 个槽位（隐藏的也要）：它们常驻，等上场时才不会带着旧档位
        for (var i = 0; i < slotRefs.length; ++i) {
            var s = slotById(i)
            if (s) s.setLoopMode(mode)
        }
    }

    function onSlotEnded(slotId) {
        // 第 2..4 格不参与队列推进（推进只有第 1 格说了算）
        if (slotId !== 0) {
            var s = slotById(slotId)
            // 被独占逻辑暂停的格子播完不自启（否则「暂停其它」会被 EOF 偷偷解除）
            if (s && s.soloPaused) {
                console.log("VOLTA slot " + slotId + " ended while solo-paused, stay paused")
                return
            }
            // 循环关：停在最后一帧（之前这里无脑从头播）
            if (loopMode === 0) return
            if (s) { s.seekTo(0); s.play() }
            console.log("VOLTA slot " + slotId + " ended -> replay from 0")
            return
        }
        if (loopMode === 1) return                  // 单集：引擎自己重播，不会走到这
        if (loopMode === 2) {
            // 整列：单条队列时 next() 回到同一项 → source 不变不会重载 → 得自己 seek 回 0
            if (App.playlistCount <= 1) {
                var s0 = slotById(0)
                if (s0) { s0.seekTo(0); s0.play() }
            } else {
                App.next()
            }
            return
        }
        App.advance()                               // 其余：播完下一个
    }

    // 把某个队列项直接塞进指定格子（库页签点击用：悬停哪格就开哪格）
    function assignToSlot(slotId, idx) {
        if (idx < 0) return
        if (slotId === 0) { App.playIndex(idx); return }
        var a = slotIdx.slice()
        a[slotId] = idx
        slotIdx = a
        focusSlot(slotId)
        console.log("VOLTA assign slot=" + slotId + " index=" + idx)
    }

    function removeSlot(slotId) {
        if (gridCount <= 1) {
            toast(App.tr["msg.lastSlot"])
            return
        }
        if (slotId === 0) {
            // 关掉第 1 格：把第 2 格的内容顶上来到当前项
            var nextIdx = (slotIdx[1] !== undefined) ? slotIdx[1] : App.currentIndex
            if (nextIdx >= 0) App.playIndex(nextIdx)
            var a0 = slotIdx.slice()
            a0.splice(1, 1)
            slotIdx = a0
        } else {
            var a = slotIdx.slice()
            a.splice(slotId, 1)
            slotIdx = a
        }
        gridCount = gridCount - 1
        trimSlotRefs(gridCount)      // delegate 已被 Repeater 销毁，别留悬空引用
        focusSlot(Math.min(focusSlotId, gridCount - 1))
        console.log("VOLTA removeSlot " + slotId + " -> grid=" + gridCount
                    + " slots=" + JSON.stringify(slotIdx))
        toast(App.tr["toast.slotClosed"].replace("%1", slotId + 1))
    }

    function removeLastSlot() {
        if (gridCount <= 1) return
        var a = slotIdx.slice()
        a[gridCount - 1] = -1
        slotIdx = a
        gridCount = gridCount - 1
        trimSlotRefs(gridCount)
        if (focusSlotId >= gridCount) focusSlot(focusSlotId - 1)
        toast(App.tr["toast.slotClosed"].replace("%1", gridCount + 1))
    }

    function cycleGridCount() {
        // 硬上限 4：网格只有 4 个 VideoSlot，超过就回到单格
        if (gridCount >= 4) {
            slotIdx = [-1, -1, -1, -1]
            gridCount = 1
            focusSlot(0)
            toast(App.tr["toast.backSingle"])
        } else {
            // 用队列里的下一项填新格子
            var next = App.currentIndex + gridCount
            if (next < App.playlistCount) addToGrid(next)
            else toast(App.tr["msg.noMore"])
        }
    }

    function slotById(id) {
        return (id >= 0 && id < slotRefs.length) ? slotRefs[id] : null;
    }

    function focusSlot(id) {
        focusSlotId = id
        // 打 player 是为了证明「焦点 → 播放器对象」这条线真的接上了：
        // 上一版这里永远是 null，空格键按下去跟按在键盘上没区别。
        console.log("VOLTA focus slot=" + id + " player=" + (focusedSlot ? "ok" : "null")
                    + " refs=" + slotRefs.length)
    }

    function enterSolo(slotId) {
        viewStackDepth += 1
        viewMode = "solo"
        focusSlot(slotId)
        // 独占：当前格最佳画质、其它格暂停并降档（用户要的「放大看清楚」）
        for (var i = 0; i < win.gridCount; ++i) {
            var s = slotRefs[i]
            if (s) s.applySoloState(i === slotId)
        }
        toast(App.tr["toast.solo"].replace("%1", slotId + 1))
        console.log("VOLTA view solo slot=" + slotId)
    }

    function exitSolo() {
        if (viewStackDepth > 0) {
            viewStackDepth -= 1
            viewMode = "grid"
            for (var i = 0; i < win.gridCount; ++i) {
                var s = slotRefs[i]
                if (s) s.exitSoloState()
            }
            console.log("VOLTA view grid")
        }
    }

    function toggleSolo(slotId) {
        if (viewMode === "solo" && focusSlotId === slotId) exitSolo()
        else enterSolo(slotId)
    }

    function toggleFullScreen() {
        WindowCtl.setFullScreen(!WindowCtl.fullScreen)
        console.log("VOLTA fullscreen=" + (WindowCtl.fullScreen ? "on" : "off"))
    }

    // 主题切换转场：一条发光扫描线从上扫到下 + 播该主题的专属音效。
    // 转场层在 rootCol 里（id: themeWipe），这里只发信号触发。
    signal themeSwitchFlash()
    function selectTheme(idx) {
        themeIdx = ((idx % themeIds.length) + themeIds.length) % themeIds.length
        var id = themeIds[themeIdx]
        Theme.loadTheme(id)
        App.themeId = id
        Sfx.themeId = id
        // 切主题只换外观，不动着色器 —— 着色器是用户自己按 S 选的，
        // 主题偷偷改它会导致「我明明关了 FX 怎么又花了」（用户明确要求）。
        // 专属音效：Theme.soundPath 是切主题后 loadTheme 设好的当前主题音效
        if (themeSfx && Theme.soundPath !== "") {
            themeSfx.source = Theme.soundPath
            themeSfx.play()
        }
        themeSwitchFlash()
        toast(App.tr["toast.theme"].replace("%1", themeLabels[themeIdx] || id))
        console.log("VOLTA theme -> " + id)
    }
    function cycleTheme() { selectTheme(themeIdx + 1) }

    function selectShader(idx) {
        shaderIdx = ((idx % shaderProfiles.length) + shaderProfiles.length) % shaderProfiles.length
        toast(App.tr["toast.shader"].replace("%1", shaderLabels[shaderIdx]))
        console.log("VOLTA shader -> " + (shaderProfiles[shaderIdx] === ""
                                          ? "off" : shaderProfiles[shaderIdx]))
    }
    function cycleShader() {
        Sfx.play("toggle")
        selectShader(shaderIdx + 1)
    }

    // ── 主题 / 着色器 弹出选择框（点一次直接点中，不用一圈圈切）──
    readonly property var pickerItems: {
        var out = []
        if (pickerMode === "theme") {
            for (var i = 0; i < themeIds.length; ++i)
                out.push({ label: themeLabels[i] || themeIds[i], sub: themeIds[i] })
        } else if (pickerMode === "shader") {
            for (var j = 0; j < shaderProfiles.length; ++j)
                out.push({ label: shaderLabels[j], sub: shaderProfiles[j] === "" ? "off" : shaderProfiles[j] })
        }
        return out
    }
    readonly property int pickerActive: pickerMode === "theme" ? themeIdx
                                      : (pickerMode === "shader" ? shaderIdx : -1)
    readonly property string pickerTitle: pickerMode === "theme" ? App.tr["btn.theme"]
                                         : (pickerMode === "shader" ? App.tr["btn.shader"] : "")
    function openPicker(mode) { Sfx.play("tap"); pickerMode = mode }
    function closePicker() { pickerMode = "" }
    function pickerPick(i) {
        if (pickerMode === "theme") selectTheme(i)
        else if (pickerMode === "shader") { Sfx.play("toggle"); selectShader(i) }
        pickerMode = ""
    }

    // ── 播放速度（只作用于焦点格；每格各自记自己的倍率）──
    function changeSpeed(delta) {
        var s = win.focusedSlot
        if (!s) return
        var cur = s.speed > 0 ? s.speed : 1.0
        var next = Math.round((cur + delta) * 100) / 100
        next = Math.max(0.25, Math.min(4.0, next))
        if (next === cur) return
        s.setSpeed(next)
        toast((App.language === "en" ? "Speed " : "速度 ") + next + "×")
    }
    function resetSpeed() {
        var s = win.focusedSlot
        if (!s) return
        s.setSpeed(1.0)
        toast(App.language === "en" ? "Speed 1×" : "速度 1×")
    }

    // 快捷键帮助浮层的数据
    readonly property var helpRows: {
        var en = App.language === "en"
        return [
            ["Space",        en ? "Play / Pause" : "播放 / 暂停"],
            ["Left · Right", en ? "Seek -5s / +5s (Shift: ±30s)" : "后退 / 前进 5 秒（Shift：30 秒）"],
            ["Up · Down",    en ? "Volume ±5" : "音量 ±5"],
            ["M",            en ? "Mute" : "静音"],
            ["F",            en ? "Solo current slot" : "独占当前格"],
            ["1 2 3 4",      en ? "Focus slot N" : "焦点切到第 N 格"],
            ["G",            en ? "Add / cycle slot" : "加一格（循环）"],
            ["D",            en ? "Close last slot" : "关掉最后一格"],
            ["L",            en ? "Loop mode" : "循环模式"],
            ["B",            en ? "A-B loop" : "A-B 循环"],
            ["T",            en ? "Theme picker" : "主题选择"],
            ["S",            en ? "Shader picker" : "着色器选择"],
            ["A",            en ? "Ambient light" : "环境光开关"],
            ["F11",          en ? "Fullscreen" : "全屏"],
            ["O",            en ? "Open file" : "打开文件"],
            ["/",            en ? "Filter list" : "筛选列表"],
            ["[ · ] · 0",    en ? "Speed -0.1 / +0.1 / reset" : "减速 / 加速 0.1× / 归 1×"],
            ["? · F1",       en ? "This help" : "这个帮助"],
            ["Esc",          en ? "Close help / clear filter / exit fullscreen" : "关帮助 / 清筛选 / 退全屏或独占"]
        ]
    }

    // ── 提示条 ───────────────────────────────────────────────
    property string toastText: ""
    function toast(t) { toastText = t; toastTimer.restart() }
    Timer { id: toastTimer; interval: 1700; onTriggered: win.toastText = "" }

    // 换目录时才把网格收回一格。
    // 注意：App.currentDirectory 的 NOTIFY 是 playlistChanged —— 每次切集都会响，
    // 之前直接在这里重置，结果「播完自动下一集」把两格打回一格（用户骂的那个）。
    Connections {
        target: App
        // 单实例：第二个进程把视频路径转交进来 → 开成新的一格，而不是新窗口
        function onExternalFilesReceived(paths) {
            console.log("VOLTA external files: " + paths.length)
            for (var i = 0; i < paths.length; ++i) {
                var p = paths[i]
                // 空窗口：直接打开并扫描同目录（第 1 格有内容的常规入口）
                if (!sourceForSlot(0)) {
                    App.openFile("file:///" + p)
                    continue
                }
                // 已经有一格在放：第 1 格不许被换掉。以前这里走 App.openFile()，
                // 它会切 currentIndex → 第 1 格变新片，随后 addToGrid 又把同一项
                // 塞进第 2 格，于是两格放同一个新视频（用户报的 bug）。
                // 现在新文件只是 ensureInPlaylist 追加进队列，然后占下一格。
                if (p === sourceForSlot(0)) { focusSlot(0); continue }
                var idx = App.indexForPath(p)
                if (idx < 0) idx = App.ensureInPlaylist(p)
                if (idx >= 0) addToGrid(idx)
            }
        }
        function onPlaylistChanged() {
            if (App.currentDirectory !== win.lastDir) {
                win.lastDir = App.currentDirectory
                win.slotIdx = []
                win.gridCount = 1
                win.trimSlotRefs(1)
                win.focusSlot(0)
            }
        }
    }

    // 窗口尺寸变化不要再打日志：onWidthChanged 每变一像素响一次，
    // 拖一次窗口边缘就是几百条写盘，这就是「拖窗口卡」的来源之一。
    // 真要量尺寸，用窗口旁的 tools/vischeck.py 或者临时加回来。

    // ── 记住我动过的开关（2026-11-18：用户要求下次打开还是这套）──
    // 主题 / 着色器 / 循环 / 排序 / 窗口位置与大小，落在注册表（QSettings 的 Windows 后端）。
    // 写盘要防抖：拖窗口时每像素写一次注册表比写日志还贵。
    Settings {
        id: prefs
        category: "view"

        property int themeIdx: 0
        property int shaderIdx: 0
        property int loopMode: 0
        property int sortMode: 0
        property int windowX: -1
        property int windowY: -1
        property int windowW: 1280
        property int windowH: 800
    }

    Timer {
        id: geoDebounce
        interval: 700
        onTriggered: {
            // 最大化/全屏时的几何不是用户选的位置：存进去会让「还原」和下次启动
            // 都跑到最大化尺寸上（拖窗口松手 700ms 后正好是最大化状态）。
            if (win.visibility === Window.Maximized || win.visibility === Window.FullScreen)
                return
            prefs.windowX = Math.round(win.x)
            prefs.windowY = Math.round(win.y)
            prefs.windowW = Math.round(win.width)
            prefs.windowH = Math.round(win.height)
        }
    }

    onXChanged: geoDebounce.restart()
    onYChanged: geoDebounce.restart()
    onWidthChanged: geoDebounce.restart()
    onHeightChanged: geoDebounce.restart()
    onThemeIdxChanged: prefs.themeIdx = themeIdx
    onShaderIdxChanged: prefs.shaderIdx = shaderIdx
    onLoopModeChanged: prefs.loopMode = loopMode

    Component.onCompleted: {
        // 恢复上次的开关。先恢复窗口尺寸再摆位置，免得被最小尺寸夹一下。
        if (prefs.windowW >= minimumWidth && prefs.windowH >= minimumHeight) {
            win.width = prefs.windowW
            win.height = prefs.windowH
        }
        if (prefs.windowX > -100000 && prefs.windowY > -100000
                && prefs.windowX !== -1 && prefs.windowY !== -1) {
            win.x = prefs.windowX
            win.y = prefs.windowY
        }

        themeIdx = prefs.themeIdx % themeIds.length
        Theme.loadTheme(themeIds[themeIdx])
        App.themeId = themeIds[themeIdx]
        Sfx.themeId = themeIds[themeIdx]

        shaderIdx = prefs.shaderIdx % shaderProfiles.length
        applyLoopMode(prefs.loopMode % 3)
        console.log("VOLTA prefs restored: theme=" + themeIds[themeIdx]
                    + " shader=" + (shaderProfiles[shaderIdx] || "off")
                    + " loop=" + loopMode + " sort=" + prefs.sortMode)
        focusSlot(0)
        console.log("VOLTA DEBUG win=" + win.width + "x" + win.height
                    + " gridArea=" + gridArea.width + "x" + gridArea.height)

        // 诊断钩子：命令行带 --shot=<路径> 时延迟抓一张整窗自渲染图。
        // 绕开「GL 窗口 PrintWindow 只能抓到黑帧」+「键盘焦点被桌面端抢走 F12 收不到」两个坑。
        // 正常用户不带这个参数，这段静默跳过。
        var shotName = ""
        var wantFullScreen = false
        var forceTheme = ""
        try {
            var args = Qt.application.arguments
            for (var a = 1; a < args.length; ++a) {
                if (args[a].indexOf("--shot=") === 0) shotName = args[a]
                if (args[a] === "--fs") wantFullScreen = true
                if (args[a].indexOf("--theme=") === 0) forceTheme = args[a].substring(8)
                if (args[a] === "--help") win.helpOpen = true
                if (args[a].indexOf("--filter=") === 0) listPanel.filterText = args[a].substring(9)
                if (args[a].indexOf("--picker=") === 0) win.pickerMode = args[a].substring(9)
                if (args[a].indexOf("--shader=") === 0) {
                    var si = shaderProfiles.indexOf(args[a].substring(9))
                    if (si >= 0) win.shaderIdx = si
                }
            }
        } catch (e) {}
        // 命令行指定主题（验收入口）：覆盖 prefs，强制加载并同步索引
        if (forceTheme !== "") {
            var ti = themeIds.indexOf(forceTheme)
            if (ti >= 0) {
                themeIdx = ti
                Theme.loadTheme(forceTheme)
                App.themeId = forceTheme
                Sfx.themeId = forceTheme
                console.log("VOLTA forced theme -> " + forceTheme)
            }
        }
        if (shotName.indexOf("--shot=") === 0) {
            var shotFile = shotName.substring(7)
            diagTimer.path = shotFile
            if (wantFullScreen) {
                // 先延迟进全屏，再延迟截图，验全屏黑不黑
                fsTimer.path = shotFile
                fsTimer.start()
            } else {
                diagTimer.start()
            }
        }
    }

    Timer {
        id: fsTimer
        interval: 1000
        property string path: ""
        onTriggered: {
            win.toggleFullScreen()
            diagTimer.path = path
            diagTimer.interval = 1600
            diagTimer.start()
        }
    }

    Timer {
        id: diagTimer
        interval: 1800
        property string path: ""
        onTriggered: {
            if (path === "") return
            appRoot.grabToImage(function(result) {
                if (result && result.saveToFile(path))
                    console.log("VOLTA diag shot saved " + path)
                else
                    console.log("VOLTA diag shot FAILED " + path)
            })
            var bgPath = path.replace(/\.png$/i, "-bg.png")
            themeBg.grabToImage(function(result) {
                if (result && result.saveToFile(bgPath))
                    console.log("VOLTA diag bg saved " + bgPath)
                else
                    console.log("VOLTA diag bg FAILED " + bgPath)
            })
        }
    }

    function openDialogNow() {
        if (App.lastDirectory !== "")
            openDialog.currentFolder = "file:///" + App.lastDirectory
        openDialog.open()
    }

    // 统一的「打开」入口：空窗口 → 整目录打开（原行为）；
    // 已有第 1 格在放 → 不打断它，新文件排到后面的格（保住 A-B 循环/速度等设置）
    function openPaths(paths) {
        if (!sourceForSlot(0)) { App.openFiles(paths); return }
        for (var i = 0; i < paths.length; ++i) {
            var raw = String(paths[i])
            var p = raw.replace(/^file:\/\//, "")
            try { p = decodeURIComponent(p) } catch (e) {}
            if (p === "" || p === sourceForSlot(0)) continue
            var idx = App.indexForPath(p)
            if (idx < 0) idx = App.ensureInPlaylist(p)
            if (idx >= 0) addToGrid(idx)
        }
    }

    FileDialog {
        id: openDialog
        title: "打开视频"
        fileMode: FileDialog.OpenFile
        nameFilters: [
            "视频文件 (*.mp4 *.mkv *.webm *.avi *.mov *.m4v *.ts *.flv *.wmv *.mpg *.mpeg)",
            "所有文件 (*)"
        ]
        onAccepted: {
            console.log("VOLTA dialog picked " + selectedFile)
            win.openPaths([selectedFile])
        }
        onRejected: console.log("VOLTA dialog cancelled")
    }

    DropArea {
        id: dropArea
        anchors.fill: parent
        property bool dragActive: false
        onEntered: function(drag) { if (drag.hasUrls) dragActive = true }
        onExited: dragActive = false
        onDropped: function(drop) {
            dragActive = false
            if (!drop.hasUrls) return
            var files = []
            for (var i = 0; i < drop.urls.length; ++i) {
                if (drop.urls[i].toString().indexOf("file:") === 0)
                    files.push(drop.urls[i])
            }
            if (files.length > 0) {
                win.openPaths(files)
                toast(App.tr["toast.added"].replace("%1", files.length))
            }
        }
    }

    // ── 键盘 ────────────────────────────────────────────────
    Shortcut { sequences: [StandardKey.Open, "Ctrl+O", "O"]; enabled: !win.typing; onActivated: win.openDialogNow() }
    Shortcut { sequence: "Space"; enabled: !win.typing; onActivated: { Sfx.play("toggle"); if (win.focusedSlot) win.focusedSlot.togglePlay() } }
    Shortcut { sequence: "Right"; enabled: !win.typing; onActivated: { Sfx.play("tap"); if (win.focusedSlot) win.focusedSlot.seekRelative(5) } }
    Shortcut { sequence: "Shift+Right"; enabled: !win.typing; onActivated: if (win.focusedSlot) win.focusedSlot.seekRelative(30) }
    Shortcut { sequence: "Left"; enabled: !win.typing; onActivated: { Sfx.play("tap"); if (win.focusedSlot) win.focusedSlot.seekRelative(-5) } }
    Shortcut { sequence: "Shift+Left"; enabled: !win.typing; onActivated: if (win.focusedSlot) win.focusedSlot.seekRelative(-30) }
    Shortcut { sequence: "Up"; enabled: !win.typing; onActivated: App.volume = Math.min(100, App.volume + 5) }
    Shortcut { sequence: "Down"; enabled: !win.typing; onActivated: App.volume = Math.max(0, App.volume - 5) }
    Shortcut { sequence: "M"; enabled: !win.typing; onActivated: { Sfx.play("toggle"); App.muted = !App.muted; toast(App.muted ? "静音" : "取消静音") } }
    Shortcut { sequence: "F"; enabled: !win.typing; onActivated: win.toggleSolo(win.focusSlotId) }
    Shortcut { sequence: "F11"; onActivated: { Sfx.play("toggle"); win.toggleFullScreen() } }
    Shortcut { sequence: "T"; enabled: !win.typing && win.pickerMode === ""; onActivated: win.openPicker("theme") }
    Shortcut { sequence: "S"; enabled: !win.typing && win.pickerMode === ""; onActivated: win.openPicker("shader") }
    Shortcut { sequence: "A"; enabled: !win.typing; onActivated: { App.ambientLight = !App.ambientLight; win.toast(App.ambientLight ? "环境光：开" : "环境光：关") } }
    Shortcut { sequence: "G"; enabled: !win.typing; onActivated: { Sfx.play("toggle"); win.cycleGridCount() } }
    Shortcut { sequence: "D"; enabled: !win.typing; onActivated: { Sfx.play("toggle"); win.removeLastSlot() } }
    // 循环 / A-B 的键盘口子：按钮在底栏，位置会随文字宽度漂，
    // 键盘是唯一稳定的入口（顺手也给用户用）。
    Shortcut { sequence: "L"; enabled: !win.typing; onActivated: { Sfx.play("toggle"); bar.cycleLoop() } }
    Shortcut { sequence: "B"; enabled: !win.typing; onActivated: { Sfx.play("toggle"); bar.markAb() } }
    // 列表筛选 + 速度 + 帮助
    Shortcut { sequence: "/"; enabled: !win.typing; onActivated: listPanel.focusSearch() }
    Shortcut { sequence: "["; enabled: !win.typing; onActivated: win.changeSpeed(-0.1) }
    Shortcut { sequence: "]"; enabled: !win.typing; onActivated: win.changeSpeed(0.1) }
    Shortcut { sequence: "0"; enabled: !win.typing; onActivated: win.resetSpeed() }
    Shortcut { sequence: "?"; enabled: !win.typing; onActivated: win.helpOpen = !win.helpOpen }
    Shortcut { sequence: "F1"; enabled: !win.typing; onActivated: win.helpOpen = !win.helpOpen }
    // 调试用：F12 把整个窗口抓成 PNG（Qt 自己的 grabToImage，走 QQuick 渲染路径）。
    // 为什么需要：屏幕截图走 BitBlt/PrintWindow 对 GL 合成窗口只会吐旧帧，
    // 验收要看到「这一帧」只能让程序自己渲染一张。文件落在当前工作目录。
    Shortcut {
        sequence: "F12"
        onActivated: {
            var name = "shot-" + Date.now() + ".png"
            // 注意：contentItem 是 QQuickRootItem，它没有 QML engine，grabToImage 会直接拒绝。
            // 抓 rootCol（本文件里的 ColumnLayout，铺满整窗）才是能用的那个。
            rootCol.grabToImage(function (result) {
                if (result.saveToFile(name))
                    console.log("VOLTA shot saved " + name)
                else
                    console.log("VOLTA shot failed " + name)
            })
        }
    }
    Shortcut {
        sequences: ["Esc", "Backspace"]
        enabled: !win.typing
        onActivated: {
            console.log("VOLTA esc: fullscreen=" + WindowCtl.fullScreen + " view=" + win.viewMode)
            if (win.pickerMode !== "") { win.closePicker(); return }
            if (win.helpOpen) { win.helpOpen = false; return }
            if (listPanel.hasFilter) { listPanel.clearFilter(); return }
            if (WindowCtl.fullScreen) win.toggleFullScreen()
            else win.exitSolo()
        }
    }
    Shortcut { sequence: "1"; enabled: !win.typing; onActivated: { Sfx.play("nav"); win.focusSlot(0) } }
    Shortcut { sequence: "2"; enabled: !win.typing; onActivated: { Sfx.play("nav"); win.focusSlot(1) } }
    Shortcut { sequence: "3"; enabled: !win.typing; onActivated: { Sfx.play("nav"); win.focusSlot(2) } }
    Shortcut { sequence: "4"; enabled: !win.typing; onActivated: { Sfx.play("nav"); win.focusSlot(3) } }

    // 主题背景装饰 + 主内容，包在一个 Item 里：既是真实渲染层级，也能被 grabToImage
    // 一次抓全（backdrop 在底，rootCol 在上），不再出现「抓 rootCol 看不到背景」的自欺。
    Item {
        id: appRoot
        anchors.fill: parent
        opacity: 0
        Component.onCompleted: introFade.start()
        NumberAnimation { id: introFade; target: appRoot; property: "opacity"; from: 0; to: 1; duration: 180; easing.type: Easing.OutCubic }

        // 主题背景装饰：铺满整窗，内容盖在它上面
        ThemeBackdrop {
            id: themeBg
            anchors.fill: parent
            paused: win.windowResizing
        }

        ColumnLayout {
            id: rootCol
            anchors.fill: parent
            spacing: 0

        Shell {
            Layout.fillWidth: true
            visible: !win.isFullScreen
            Layout.preferredHeight: win.isFullScreen ? 0 : 46
            Layout.minimumHeight: win.isFullScreen ? 0 : 46
            Layout.maximumHeight: win.isFullScreen ? 0 : 46
            viewMode: win.viewMode
            viewStackDepth: win.viewStackDepth
            focusSlotId: win.focusSlotId
            nowPlaying: win.currentTitle
            onDragRequested: {
                var w = win
                if (w) w.startSystemMove()
            }
        }

        RowLayout {
            id: rowArea
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            PlaylistPanel {
                focusSlotId: win.focusSlotId
                id: listPanel
                sortMode: prefs.sortMode
                onSortModeChanged: prefs.sortMode = sortMode
                visible: win.viewMode === "grid" && !win.isFullScreen
                Layout.preferredWidth: visible ? 360 : 0
                Layout.minimumWidth: visible ? 360 : 0
                Layout.maximumWidth: visible ? 360 : 0
                Layout.fillHeight: true
                queueModel: win.gridItems
                onOpenRequested: win.openDialogNow()
                onFocusSlotRequested: function(id) { win.focusSlot(id) }
                onPlayIndexRequested: function(i) { App.playIndex(i); win.focusSlot(0) }
                onAddToGridRequested: function(path) {
                    var idx = App.ensureInPlaylist(path)
                    win.addToGrid(idx)
                }
                onOpenLibraryRequested: function(path) {
                    // 之前这里走 App.openLibraryItem(i)，它总是塞进第 1 格 ——
                    // 用户在第二个格子上悬停，点库里的片子，结果换的是第一个格。
                    var idx = App.ensureInPlaylist(path)
                    win.assignToSlot(win.focusSlotId, idx)
                }
            }

            Rectangle {
                id: gridArea
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumWidth: 0
                Layout.minimumHeight: 0
                // 透明：让主题背景从视频区四周透出（有视频时 MpvItem 盖住）
                color: "transparent"

                GridLayout {
                    id: grid
                    anchors.fill: parent
                    anchors.margins: 6
                    columns: win.gridCount === 1 ? 1 : Math.min(3, Math.ceil(Math.sqrt(win.gridCount)))
                    rows: win.gridCount <= 2 ? 1 : Math.ceil(win.gridCount / columns)
                    rowSpacing: 6
                    columnSpacing: 6

                    // 固定 4 个格子永远存在（只用 visible 控制谁上场）：
                    // 以前是 Repeater(model: gridCount)，加一格就会把所有 delegate
                    // 重建 → 第 1 格重新 loadfile，A-B 循环/速度/播放进度全被洗掉
                    // （用户报的「打开新视频，第一个视频的设置全刷新」）。
                    VideoSlot {
                        id: slot0
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumWidth: 0
                        Layout.minimumHeight: 0
                        Layout.maximumWidth: Infinity
                        Layout.maximumHeight: Infinity

                        slotId: 0
                        slotCount: win.gridCount
                        soloActive: win.viewMode === "solo"
                        Component.onCompleted: { setLoopMode(win.loopMode); win.registerSlot(0, this) }
                        visible: win.viewMode === "grid" || win.focusSlotId === 0
                        focused: win.focusSlotId === 0
                        shaderProfile: win.shaderProfile
                        source: win.sourceForSlot(0)

                        onSlotFocused: win.focusSlot(0)
                        onSlotDoubleClicked: win.toggleSolo(0)
                        onCloseRequested: win.removeSlot(0)
                        onPlaybackEnded: function(id) { win.onSlotEnded(id) }
                        onHint: function(t) { win.toast("SLOT 1 · " + t) }
                    }

                    Repeater {
                        model: 3
                        delegate: VideoSlot {
                            required property int index
                            readonly property int slotNo: index + 1

                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.minimumWidth: 0
                            Layout.minimumHeight: 0
                            Layout.maximumWidth: Infinity
                            Layout.maximumHeight: Infinity

                            slotId: slotNo
                            slotCount: win.gridCount
                            soloActive: win.viewMode === "solo"
                            Component.onCompleted: { setLoopMode(win.loopMode); win.registerSlot(slotNo, this) }
                            // 上场的条件：格数够 + (网格视图 或 正在独占这一格)
                            visible: slotNo < win.gridCount
                                     && (win.viewMode === "grid" || win.focusSlotId === slotNo)
                            focused: win.focusSlotId === slotNo
                            shaderProfile: win.shaderProfile
                            source: win.sourceForSlot(slotNo)

                            onSlotFocused: win.focusSlot(slotNo)
                            onSlotDoubleClicked: win.toggleSolo(slotNo)
                            onCloseRequested: win.removeSlot(slotNo)
                            onPlaybackEnded: function(id) { win.onSlotEnded(id) }
                            onHint: function(t) { win.toast("SLOT " + (slotNo + 1) + " · " + t) }
                        }
                    }
                }

                // 提示条（主题色）——滑入 + 轻微弹入 + 发光反馈
                Rectangle {
                    id: toastBox
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 12
                    z: 200
                    width: toastLab.implicitWidth + 34
                    height: 30
                    radius: 15
                    color: Theme.surface
                    border.color: Theme.accent
                    border.width: 1
                    // 左侧一颗主题色小圆点，提示条也有主视觉
                    Rectangle {
                        anchors.left: parent.left
                        anchors.leftMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        width: 6; height: 6; radius: 3
                        color: Theme.accent
                    }
                    opacity: win.toastText !== "" ? 0.97 : 0
                    visible: opacity > 0.01
                    scale: win.toastText !== "" ? 1 : 0.9
                    transformOrigin: Item.Center
                    transform: Translate {
                        id: toastSlide
                        y: 0
                    }
                    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack } }
                    // 从下方滑入：先设偏移再动画归零（不动 anchors，避免 y 冲突）
                    onVisibleChanged: {
                        if (visible) {
                            toastSlide.y = 22
                            toastBack.start()
                        }
                    }
                    NumberAnimation { id: toastBack; target: toastSlide; property: "y"; to: 0; duration: 240; easing.type: Easing.OutCubic }
                    // 发光层（Theme.glow 才开）
                    Rectangle {
                        anchors.fill: parent
                        radius: parent.radius
                        color: "transparent"
                        border.color: Theme.accent
                        border.width: 3
                        opacity: Theme.glow ? 0.18 : 0
                        visible: Theme.glow
                    }

                    Text {
                        id: toastLab
                        anchors.centerIn: parent
                        text: win.toastText
                        color: Theme.ink
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSize
                    }
                }
            }
        }

        TransportBar {
            id: bar
            Layout.fillWidth: true
            visible: !win.isFullScreen
            Layout.preferredHeight: win.isFullScreen ? 0 : 52
            Layout.minimumHeight: win.isFullScreen ? 0 : 52
            Layout.maximumHeight: win.isFullScreen ? 0 : 52
            player: win.focusedSlot
            viewMode: win.viewMode
            themeLabel: win.themeLabel
            shaderLabel: win.shaderLabel
            gridCount: win.gridCount
            loopMode: win.loopMode
            onLoopModeRequested: function(m) { win.applyLoopMode(m) }
            onGridCountRequested: win.cycleGridCount()
            onViewToggleRequested: win.toggleSolo(win.focusSlotId)
            onFullscreenRequested: win.toggleFullScreen()
            onThemeRequested: win.openPicker("theme")
            onShaderRequested: win.openPicker("shader")
            onHintRequested: function(t) { win.toast(t) }
            onPlayerChanged: bar.syncFromPlayer()
            Connections {
                target: win.focusedSlot
                function onPlaybackStateChanged() { bar.syncFromPlayer() }
            }
        }
    }
    // ── 拖入文件时的落点提示：一整块虚线感边框 + 主题色淡幕 ────────
    Item {
        id: dropOverlay
        anchors.fill: parent
        z: 1450
        visible: dropArea.dragActive
        Rectangle {
            id: dropCard
            anchors.fill: parent
            anchors.margins: 10
            color: Theme.accent
            opacity: 0.10
            radius: Theme.radiusPanel
            border.color: Theme.accent
            border.width: 2
            SequentialAnimation on border.width {
                running: dropArea.dragActive && !win.windowResizing
                loops: Animation.Infinite
                NumberAnimation { from: 2; to: 5; duration: 650; easing.type: Easing.InOutSine }
                NumberAnimation { from: 5; to: 2; duration: 650; easing.type: Easing.InOutSine }
            }
        }
        Text {
            anchors.centerIn: parent
            text: App.language === "en" ? "Drop to add to playlist" : "松手加入播放列表"
            color: Theme.ink
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize + 4
            font.bold: true
        }
    }

    // ── 快捷键帮助浮层（? / F1，Esc 关闭）────────────────────────
    Item {
        id: helpOverlay
        anchors.fill: parent
        z: 1500
        visible: win.helpOpen
        opacity: win.helpOpen ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

        Rectangle {
            anchors.fill: parent
            color: "#000000"
            opacity: 0.55
            MouseArea { anchors.fill: parent; onClicked: win.helpOpen = false }
        }

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(640, parent.width - 64)
            height: Math.min(helpCol.implicitHeight + 48, parent.height - 64)
            color: Theme.surface
            radius: Theme.radiusPanel
            border.color: Theme.accent
            border.width: 1
            opacity: 0.98
            // 吃掉面板上的点击，别穿到底下的遮罩把帮助关了
            MouseArea { anchors.fill: parent }

            ColumnLayout {
                id: helpCol
                anchors.fill: parent
                anchors.margins: 22
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: App.tr["help.title"]
                        color: Theme.ink
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSize + 2
                        font.bold: true
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: "? / F1 / Esc"
                        color: Theme.inkDim
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                    }
                }
                Rectangle { Layout.fillWidth: true; height: 1; color: Theme.border; opacity: 0.6 }

                Repeater {
                    model: win.helpRows
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 14
                        Text {
                            text: modelData[0]
                            color: Theme.accent
                            font.family: Theme.fontMono
                            font.pixelSize: Math.max(11, Theme.fontSize - 3)
                            Layout.preferredWidth: 110
                        }
                        Text {
                            text: modelData[1]
                            color: Theme.ink
                            font.family: Theme.fontFamily
                            font.pixelSize: Math.max(11, Theme.fontSize - 3)
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }

    // ── 主题 / 着色器 选择弹层（点底栏按钮或 T / S 打开，一次点中）──
    Item {
        id: pickerOverlay
        x: 0; y: 0
        width: win.width; height: win.height
        z: 1700
        visible: win.pickerMode !== ""
        opacity: visible ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

        Rectangle {
            anchors.fill: parent
            color: "#000000"
            opacity: 0.55
            MouseArea { anchors.fill: parent; onClicked: win.closePicker() }
        }

        Rectangle {
            id: pickerCard
            anchors.centerIn: parent
            width: Math.min(640, win.width - 80)
            height: pickerCol.implicitHeight + 40
            color: Theme.panelColor
            radius: Theme.radiusPanel
            border.color: Theme.accent
            border.width: 1
            opacity: 0.98

            ColumnLayout {
                id: pickerCol
                anchors.fill: parent
                anchors.margins: 20
                spacing: 14

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Rectangle {
                        width: 3; height: 16; radius: 1; color: Theme.accent
                    }
                    Text {
                        text: win.pickerTitle
                        color: Theme.ink
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSize + 3
                        font.bold: true
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: App.language === "en" ? "Click to pick · Esc to close"
                                                    : "点击选择 · Esc 关闭"
                        color: Theme.inkDim
                        opacity: 0.7
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: Theme.border; opacity: 0.4 }

                Flow {
                    Layout.fillWidth: true
                    spacing: 10
                    readonly property real tileW: (pickerCard.width - 40 - 20) / 3

                    Repeater {
                        model: win.pickerItems
                        delegate: Rectangle {
                            id: pickTile
                            readonly property bool active: index === win.pickerActive
                            width: parent.tileW
                            height: 58
                            radius: Theme.radiusButton
                            color: active ? Theme.accentDim
                                          : (tileMa.containsMouse ? Theme.surfaceAlt : Qt.rgba(0, 0, 0, 0.15))
                            border.color: active ? Theme.accent
                                                 : (tileMa.containsMouse ? Theme.accent : Theme.border)
                            border.width: active ? 2 : 1
                            scale: tileMa.containsMouse ? 1.03 : 1.0
                            Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                            Behavior on color { ColorAnimation { duration: 120 } }

                            Column {
                                anchors.centerIn: parent
                                spacing: 3
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: modelData.label
                                    color: pickTile.active ? Theme.ink : Theme.ink
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSize + 1
                                    font.bold: pickTile.active
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: modelData.sub
                                    color: Theme.inkDim
                                    opacity: 0.65
                                    font.family: Theme.fontMono
                                    font.pixelSize: 9
                                    font.letterSpacing: 1
                                }
                            }

                            MouseArea {
                                id: tileMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: win.pickerPick(index)
                            }
                        }
                    }
                }
            }
        }
    }
    }  // appRoot

    // ── 主题切换转场：发光扫描线从上扫到下 ─────────────────
    // 只在 cycleTheme 发信号时跑一遍，不常驻、不闪整屏。
    Rectangle {
        id: themeWipe
        anchors.fill: parent
        z: 1000
        visible: false
        color: "transparent"
        Rectangle {
            id: wipeLine
            anchors.left: parent.left; anchors.right: parent.right
            anchors.top: parent.top
            height: 4
            y: 0
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.5; color: Theme.accent }
                GradientStop { position: 1.0; color: "transparent" }
            }
            Rectangle {
                anchors.fill: parent
                anchors.topMargin: 2
                height: 2
                color: Theme.accent
                opacity: 0.25
            }
        }
        SequentialAnimation {
            id: wipeAnim
            onStarted: { themeWipe.visible = true; console.log("VOLTA wipe start") }
            onStopped: { themeWipe.visible = false; console.log("VOLTA wipe done") }
            // 整屏主题色幕布：高度从上压下再淡出（比一条 4px 线明显得多）
            ParallelAnimation {
                NumberAnimation { target: wipeCurtain; property: "height"; from: 0; to: win.height; duration: 320; easing.type: Easing.OutCubic }
                NumberAnimation { target: wipeCurtain; property: "opacity"; from: 0.45; to: 0.0; duration: 640; easing.type: Easing.OutQuad }
            }
            NumberAnimation { target: wipeLine; property: "y"; from: -8; to: win.height; duration: 520; easing.type: Easing.InOutQuad }
        }
        // 半透明主题色幕布（顶对齐，高度动画从上压下）
        Rectangle {
            id: wipeCurtain
            anchors.left: parent.left; anchors.right: parent.right
            anchors.top: parent.top
            height: 0
            color: Theme.accent
            opacity: 0
        }
        Connections {
            target: win
            function onThemeSwitchFlash() { console.log("VOLTA theme flash signal"); wipeAnim.restart() }
        }
    }

}
