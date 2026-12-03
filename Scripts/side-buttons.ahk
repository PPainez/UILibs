; Mouse side buttons for xanhub scripts (AutoHotkey v1.1).
; Roblox never receives mouse buttons 4/5, so while Roblox is focused they become F13/F14,
; which the menu shows as M4/M5. Other windows keep normal back/forward.
#NoEnv
#SingleInstance Force
#IfWinActive ahk_exe RobloxPlayerBeta.exe
XButton1::F13
XButton2::F14
