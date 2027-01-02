#Requires AutoHotkey v2.0
#SingleInstance Force
SetWorkingDir A_ScriptDir

settings := A_ScriptDir "\my.ini"

; 每项依次为功能名、快捷键说明、使用提示。功能名也用作控件名和 my.ini 键名。
features := [
    ["窗口置顶", "Ctrl + Alt + [", "切换当前窗口的置顶状态"],
    ["剪贴板逐字输出", "Ctrl + Shift + V", "按 Esc 或切换窗口停止输出"],
    ["导航键互换", "PgUp ↔ Home   /   PgDn ↔ End", "Shift + PgUp / PgDn 也映射到 Shift + Home / End"],
    ["迷你查词", "Alt + M", "选中文字后查词，在迷你查词窗口按 Esc 收起"],
    ["经典右键菜单", "鼠标右键", "仅在文件资源管理器中模拟 Shift + 右键"]
]

; ── 配置读写 ─────────────────────────────────────────
; 手动编辑 INI 后，缺失、越界或非整数的值均回退到默认值。
ReadNumber(key, fallback, low, high) {
    value := IniRead(settings, "Options", key, fallback)
    return IsInteger(value) && value >= low && value <= high ? Integer(value) : fallback
}

SaveSetting(key, value) {
    try IniWrite(value, settings, "Options", key)
    catch Error as err
        MsgBox("设置保存失败，请检查目录写入权限。`n" settings "`n" err.Message)
}

; ── 管理面板与托盘 ───────────────────────────────────
BuildPanel() {
    panel := Gui(, "快捷键管理")
    panel.BackColor := "F3F5F9"
    panel.SetFont("s16 Bold c182941", "Microsoft YaHei UI")
    panel.AddText("x22 y17 w240 h36", "快捷键管理")
    panel.SetFont("s10 Norm c465974")
    panel.AddText("vStatus x24 y59 w300 h24")
    panel.AddCheckbox("v开机自启 x290 y29 w110 h26", "开机自启").OnEvent("Click", SetStartup)
    pauseBox := panel.AddCheckbox("vPaused x408 y29 w116 h26", "全部暂停")
    pauseBox.Value := ReadNumber("Paused", 0, 0, 1)
    pauseBox.OnEvent("Click", OnSwitchChanged)

    y := 92
    for item in features {
        AddFeatureRow(panel, y, item*)
        y += 76
    }
    AddFooter(panel, y)
    panel.OnEvent("Close", HidePanel)
    panel.OnEvent("Escape", HidePanel)
    return panel
}

AddFeatureRow(panel, y, name, shortcut, hint) {
    panel.AddText("x20 y" y " w510 h70 BackgroundWhite")
    panel.SetFont("s11 Bold c182941")
    box := panel.AddCheckbox("v" name " x35 y" (y+8) " w185 h26 BackgroundWhite", name)
    box.Value := ReadNumber(name, 1, 0, 1)
    box.OnEvent("Click", OnSwitchChanged)
    panel.SetFont("s10 Norm c1959AD")
    panel.AddText("x224 y" (y+10) " w288 h24 Right BackgroundWhite", shortcut)
    panel.SetFont("s9 c576982")
    panel.AddText("x55 y" (y+39) " w455 h23 BackgroundWhite", hint)
}

; 底部控件跟随功能列表，增减行时无需重新计算窗口高度。
AddFooter(panel, y) {
    panel.SetFont("s9 c576982")
    panel.AddText("x24 y" (y+7) " w325 h22", "Ctrl + Alt + F12 显示面板")
    panel.AddText("x24 y" (y+29) " w325 h22", "更改自动保存    ·    托盘右键退出")
    panel.SetFont("s10 c263B56")
    panel.AddButton("x360 y" (y+10) " w170 h35", "隐藏到系统托盘").OnEvent("Click", HidePanel)
}

SetupTray() {
    A_TrayMenu.Delete()
    A_TrayMenu.Add("显示管理面板", ShowPanel)
    A_TrayMenu.Default := "显示管理面板"
    A_TrayMenu.ClickCount := 1
    A_TrayMenu.Add("全部暂停", TogglePause)
    A_TrayMenu.Add()
    A_TrayMenu.Add("退出", (*) => ExitApp())
}

ShowPanel(*) {
    panel["开机自启"].Value := HasStartupLink()
    panel.Show("w550 h" (154 + 76 * features.Length))
}

HidePanel(*) {
    panel.Hide()
}

; ── 开机自启 ─────────────────────────────────────────
; 直接读取当前用户的启动快捷方式，不在 INI 中重复保存，也不受全部暂停影响。
startupLink := A_Startup "\快捷键管理.lnk"
startupArgs := '"' A_ScriptFullPath '" /silent'

HasStartupLink() {
    try {
        FileGetShortcut(startupLink, &target, , &args)
        return target = A_AhkPath && args = startupArgs
    }
    return false
}

SetStartup(box, *) {
    try {
        ; 避免覆盖或删除其他程序的同名快捷方式。
        if FileExist(startupLink) && !HasStartupLink()
            throw Error("启动文件夹中已有其他同名快捷方式。")
        if box.Value
            FileCreateShortcut(A_AhkPath, startupLink, A_ScriptDir, startupArgs)
        else if FileExist(startupLink)
            FileDelete(startupLink)
    } catch Error as err {
        box.Value := HasStartupLink()
        MsgBox("无法更改开机自启设置。`n" err.Message "`n" startupLink)
    }
}

; ── 开关状态 ─────────────────────────────────────────
; 暂停只屏蔽热键，保留单项选择。面板和托盘共用同一套控件状态。
Enabled(name) {
    return !panel["Paused"].Value && panel[name].Value
}

TogglePause(*) {
    box := panel["Paused"]
    box.Value := !box.Value
    ; 代码修改复选框不会触发 Click，需要主动同步。
    OnSwitchChanged(box)
}

OnSwitchChanged(box, *) {
    SaveSetting(box.Name, box.Value)
    RefreshState()
}

RefreshState() {
    if !Enabled("剪贴板逐字输出")
        StopTyping()
    paused := panel["Paused"].Value
    if paused
        A_TrayMenu.Check("全部暂停")
    else
        A_TrayMenu.Uncheck("全部暂停")

    count := 0
    for item in features
        count += panel[item[1]].Value
    summary := (paused ? "已暂停   ·   已选择 " : "已启用 ") count " / " features.Length " 项功能"
    panel["Status"].Text := summary
    A_IconTip := "快捷键管理  |  " summary
}

; ── 快捷键绑定 ───────────────────────────────────────
; 管理入口始终可用，包括全部暂停时。#HotIf 只影响其后的热键。
^!F12::ShowPanel()

; 窗口置顶
#HotIf Enabled("窗口置顶")
^![:: {
    if hwnd := WinExist("A") {
        WinSetAlwaysOnTop(-1, "ahk_id " hwnd)  ; -1 切换置顶状态
        SoundPlay("*-1")
    }
}
#HotIf

; 导航键互换，仅在此段强制使用键盘钩子，避免互相触发。
#UseHook
#HotIf Enabled("导航键互换")
PgUp::Send "{Home}"
PgDn::Send "{End}"
Home::Send "{PgUp}"
End::Send "{PgDn}"
+PgUp::Send "+{Home}"
+PgDn::Send "+{End}"

#HotIf
#UseHook False

; 资源管理器经典右键菜单
#HotIf Enabled("经典右键菜单") && (WinActive("ahk_class CabinetWClass") || WinActive("ahk_class ExploreWClass"))
RButton::Send "+{Click Right}"

#HotIf

; ── 剪贴板逐字输出 ───────────────────────────────────
typing := false

; Esc 优先中止输出，其次才是收起迷你查词窗口。
#HotIf typing
Esc::StopTyping()

#HotIf Enabled("剪贴板逐字输出")
^+v:: {
    global typing
    if typing
        return
    target := WinExist("A")
    if !ClipWait(1) {
        MsgBox("剪贴板中没有文本。")
        return
    }
    content := StrReplace(A_Clipboard, "`r`n", "`n")
    ; 等待触发键释放，避免首字符被当成组合键。
    KeyWait("Ctrl")
    KeyWait("Shift")
    if !Enabled("剪贴板逐字输出") || !WinActive("ahk_id " target) || content = ""
        return
    typing := {target: target, content: content, pos: 1}
    TypeNext()
}

TypeNext() {
    ; 只保护单次发送和定时器重设，避免 Esc 取消后又安排下一次发送。
    Critical()
    job := typing
    if !job || !Enabled("剪贴板逐字输出") || !WinActive("ahk_id " job.target) {
        StopTyping()
        return
    }
    ; s) 让点号匹配换行，按匹配长度推进，避免拆开表情符号的 UTF-16 代理对。
    if !RegExMatch(job.content, "s).", &part, job.pos) {
        StopTyping()
        return
    }
    SendText(part[0])
    job.pos += part.Len
    if job.pos > StrLen(job.content)
        StopTyping()
    else
        SetTimer(TypeNext, -120)  ; 120 毫秒后发送下一个字符，负数表示只执行一次
}

StopTyping() {
    global typing
    SetTimer(TypeNext, 0)
    typing := false
}
#HotIf

; ── 迷你查词 ─────────────────────────────────────
winTitle := "迷你查词 ahk_exe eudic.exe"

; Ctrl+Shift+M 为欧路迷你查词快捷键。欧路和脚本需以相同权限运行。
#HotIf Enabled("迷你查词") && WinActive(winTitle)
Esc::Send "^+m"

#HotIf Enabled("迷你查词")
!m::{
    ; 1. 复制选中文字
    A_Clipboard := ""
    Send "^c"

    if !ClipWait(1)
        return

    text := Trim(A_Clipboard)

    if (text = "")
        return

    ; 2. 检测迷你查词窗口
    hwnd := WinExist(winTitle)

    if !hwnd {
        Send "^+m"

        hwnd := WinWait(winTitle,, 2)

        if !hwnd {
            MsgBox "未检测到欧路迷你查词窗口"
            return
        }
    }

    ; 3. 激活窗口
    WinActivate "ahk_id " hwnd

    if !WinWaitActive("ahk_id " hwnd,, 2)
        return

    Sleep 50

    ; 4. 输入并查询
    Send "^a"
    Sleep 50
    SendText text
    Sleep 50
    Send "{Enter}"
}
#HotIf

; ── 启动 ─────────────────────────────────────────────
; 各功能的专用变量初始化后，再创建面板读取配置。
panel := BuildPanel()
SetupTray()
RefreshState()
; 开机快捷方式传入 /silent，只隐藏面板，仍加载所有已启用的快捷键。
if !(A_Args.Length && A_Args[1] = "/silent")
    ShowPanel()

