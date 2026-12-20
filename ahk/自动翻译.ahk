; Alt+M 自动翻译，自动复制并打开迷你查词窗口查询
winTitle := "迷你查词 ahk_exe eudic.exe"

#HotIf WinActive("迷你查词 ahk_exe eudic.exe")
Esc::Send "^+m"
#HotIf

; Ctrl+Shift+M 欧路查词小窗口
; 注意更新后安装会导致提升至管理员权限（弹窗+确认权限），而此时的脚本是普通权限，无法发送Ctrl+C/V到迷你查词，需要重启一下欧路才行。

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