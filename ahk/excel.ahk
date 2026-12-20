#Requires AutoHotkey v2.0

; ===============================
; 热键仅在 Excel 生效
; ===============================
#HotIf WinActive("ahk_exe EXCEL.EXE")

; Ctrl+Shift+H → 选择性粘贴格式（格式刷功能）
^+h:: {
    Send "^!v"     ; Ctrl+Alt+V
    Send "t"       ; T
    Send "{Enter}" ; Enter
}

#HotIf