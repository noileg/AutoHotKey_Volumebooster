#Requires AutoHotkey v2.0
#SingleInstance Force
#NoTrayIcon

global INI_PATH         := A_ScriptDir "\VolumeBoost.ini"
global SEC_GENERAL      := "General"
global SEC_VOLUMES      := "Volumes"
global DEF_UI_HOTKEY    := "!v"
global DEF_BOOST_HOTKEY := "!b"

global g_entries  := []
global g_iniStamp := 0
global g_uiHotkey := DEF_UI_HOTKEY
global g_step     := 1.0         ; percent
global g_lang     := "en"

global g_mem   := Map()          ; process name -> remembered volume (0.0-1.0)
global g_state := Map()
global g_dirty := Map()
g_mem.CaseSense   := "Off"
g_state.CaseSense := "Off"
g_dirty.CaseSense := "Off"

global g_ui    := ""
global g_rows  := []
global g_uiKey := ""
global g_hold  := 0              ; until this tick, the watcher must not overwrite values the user is editing

global STRINGS := Map(
    "en", Map(
        "title",       "App Volume",
        "noApps",      "No apps are playing audio. Play something, then open this window again.",
        "idle",        " (idle)",
        "remember",    "Remember",
        "refresh",     "Refresh",
        "close",       "Close",
        "footer",      "{1}: show/hide  /  Esc: close  /  +/-: {2:g}% steps",
        "movedHotkey", "{1}: boost hotkey changed from {2} to {3}",
        "dupHotkey",   "{1}: {2} is already used by {3}, so this entry is disabled",
        "uiHotkeyErr", "Could not register the volume window hotkey `"{1}`""
    ),
    "ja", Map(
        "title",       "アプリ音量",
        "noApps",      "いま音を出しているアプリがありません。何か再生してから開き直してください。",
        "idle",        "（停止中）",
        "remember",    "記憶",
        "refresh",     "更新",
        "close",       "閉じる",
        "footer",      "{1} で開閉 / Esc で閉じる / ± は {2:g}%刻み",
        "movedHotkey", "{1}：ブーストのキーを {2} から {3} に変更しました",
        "dupHotkey",   "{1}：{2} は {3} と重複しているため無効です",
        "uiHotkeyErr", "音量UIのホットキー「{1}」を登録できませんでした"
    )
)

; Debug: --list [file] writes the audio sessions and exits. --set <process> <level> [file] sets a volume first.
if (A_Args.Length >= 1 && A_Args[1] = "--list") {
    DumpSessions(A_Args.Length >= 2 ? A_Args[2] : A_ScriptDir "\sessions.txt")
    ExitApp()
}
if (A_Args.Length >= 3 && A_Args[1] = "--set") {
    SetAppVolume(A_Args[2], Float(A_Args[3]))
    DumpSessions(A_Args.Length >= 4 ? A_Args[4] : A_ScriptDir "\sessions.txt")
    ExitApp()
}

LoadINI()
SetTimer(WatchINI, 2000)
SetTimer(WatchProcesses, 500)

LoadINI() {
    global INI_PATH, SEC_GENERAL, SEC_VOLUMES, DEF_UI_HOTKEY, DEF_BOOST_HOTKEY
    global g_entries, g_iniStamp, g_uiHotkey, g_step, g_lang, g_mem, g_ui

    if (g_ui != "")
        CloseVolumeUI()

    try Hotkey(g_uiHotkey, "Off")
    for e in g_entries
        try Hotkey(e.hotkey, "Off")
    g_entries := []

    if !FileExist(INI_PATH) {
        IniWrite("Microsoft.Media.Player.exe", INI_PATH, "Entry1", "TargetProcess")
        IniWrite("5",                          INI_PATH, "Entry1", "BoostFactor")
        IniWrite(DEF_BOOST_HOTKEY,             INI_PATH, "Entry1", "Hotkey")
    }

    ; [General] values are always written back so users can find the settings in the file.
    lang := Trim(IniRead(INI_PATH, SEC_GENERAL, "Language", ""))
    g_lang := (SubStr(lang, 1, 2) = "ja") ? "ja" : "en"
    IniWrite(g_lang, INI_PATH, SEC_GENERAL, "Language")

    hk := Trim(IniRead(INI_PATH, SEC_GENERAL, "VolumeUIHotkey", ""))
    g_uiHotkey := (hk = "") ? DEF_UI_HOTKEY : hk
    IniWrite(g_uiHotkey, INI_PATH, SEC_GENERAL, "VolumeUIHotkey")

    st := Trim(IniRead(INI_PATH, SEC_GENERAL, "StepPercent", ""))
    g_step := (st != "" && IsNumber(st) && Float(st) > 0) ? Float(st) : 1.0
    IniWrite(g_step, INI_PATH, SEC_GENERAL, "StepPercent")

    g_mem.Clear()
    for key, val in ReadSection(SEC_VOLUMES) {
        if IsNumber(val)
            g_mem[key] := Clamp(Float(val), 0.0, 1.0)
    }

    notice := ""
    used   := Map()
    used.CaseSense := "Off"
    sections := IniRead(INI_PATH)
    loop parse, sections, "`n", "`r" {
        sec := Trim(A_LoopField)
        if (!sec || sec = SEC_GENERAL || sec = SEC_VOLUMES)
            continue
        proc   := Trim(IniRead(INI_PATH, sec, "TargetProcess", ""))
        factor := Integer(IniRead(INI_PATH, sec, "BoostFactor", "5"))
        hk     := Trim(IniRead(INI_PATH, sec, "Hotkey", ""))
        if (!proc || !hk)
            continue

        ; Earlier versions kept one DefaultVolume per entry. Move it to [Volumes] (deleted afterwards, so this runs once).
        dv := Trim(IniRead(INI_PATH, sec, "DefaultVolume", ""))
        if (dv != "") {
            if (!g_mem.Has(proc) && IsNumber(dv))
                MemSet(proc, Clamp(Float(dv), 0.0, 1.0), true)
            IniDelete(INI_PATH, sec, "DefaultVolume")
        }

        ; Earlier versions used Alt+V for the boost, which now opens the volume window.
        if (hk = g_uiHotkey) {
            hk := DEF_BOOST_HOTKEY
            IniWrite(hk, INI_PATH, sec, "Hotkey")
            notice .= T("movedHotkey", sec, g_uiHotkey, hk) "`n"
        }
        if used.Has(hk) {
            notice .= T("dupHotkey", sec, hk, used[hk]) "`n"
            continue
        }
        used[hk] := sec

        entry := {sec: sec, process: proc, factor: factor, hotkey: hk, boosting: false, saved: -1.0}
        g_entries.Push(entry)
        RegisterBoostHotkey(entry)
    }

    try
        Hotkey(g_uiHotkey, ShowVolumeUIHandler, "On")
    catch
        notice .= T("uiHotkeyErr", g_uiHotkey) "`n"

    ; Take the timestamp last so our own writes above do not trigger a reload.
    g_iniStamp := FileExist(INI_PATH) ? FileGetTime(INI_PATH, "M") : 0

    if (notice != "")
        Notify(RTrim(notice, "`n"))
}

ShowVolumeUIHandler(*) {
    ToggleVolumeUI()
}

T(key, args*) {
    global STRINGS, g_lang
    return Format(STRINGS[g_lang][key], args*)
}

; Accepts both "key=value" lines and bare key names from IniRead.
ReadSection(section) {
    global INI_PATH
    out := Map()
    out.CaseSense := "Off"
    raw := ""
    try
        raw := IniRead(INI_PATH, section)
    catch
        return out
    loop parse, raw, "`n", "`r" {
        line := Trim(A_LoopField)
        if (line = "")
            continue
        p := InStr(line, "=")
        if (p > 1) {
            out[Trim(SubStr(line, 1, p - 1))] := Trim(SubStr(line, p + 1))
        } else {
            v := Trim(IniRead(INI_PATH, section, line, ""))
            if (v != "")
                out[line] := v
        }
    }
    return out
}

MemSet(proc, vol, immediate := false) {
    global g_mem, g_dirty
    g_mem[proc]   := Clamp(vol, 0.0, 1.0)
    g_dirty[proc] := g_mem[proc]
    if (immediate)
        FlushMem()
    else
        SetTimer(FlushMem, -600)          ; deferred so dragging a slider does not write the file on every step
}

MemForget(proc) {
    global INI_PATH, SEC_VOLUMES, g_mem, g_state, g_dirty, g_iniStamp
    ; Map.Delete() throws on a missing key.
    if g_mem.Has(proc)
        g_mem.Delete(proc)
    if g_dirty.Has(proc)
        g_dirty.Delete(proc)
    if g_state.Has(proc)
        g_state.Delete(proc)
    try IniDelete(INI_PATH, SEC_VOLUMES, proc)
    g_iniStamp := FileExist(INI_PATH) ? FileGetTime(INI_PATH, "M") : 0
}

FlushMem() {
    global INI_PATH, SEC_VOLUMES, g_dirty, g_iniStamp
    if !g_dirty.Count
        return
    for proc, vol in g_dirty
        IniWrite(Format("{:.4f}", vol), INI_PATH, SEC_VOLUMES, proc)
    g_dirty.Clear()
    g_iniStamp := FileExist(INI_PATH) ? FileGetTime(INI_PATH, "M") : 0
}

GetState(proc) {
    global g_state
    if !g_state.Has(proc)
        g_state[proc] := {active: false, last: -1.0, attempts: 0, target: 0.0}
    return g_state[proc]
}

WatchProcesses() {
    global g_mem, g_entries, g_ui
    snap := ListAudioApps()

    for proc, remembered in g_mem {
        st := GetState(proc)
        if snap.Has(proc) {
            if !st.active {
                ; Apps often reset their own volume right after they start playing,
                ; so apply the remembered volume 4 times over 2 seconds.
                st.active   := true
                st.attempts := 4
                st.target   := remembered
            }
            if (st.attempts > 0) {
                SetAppVolume(proc, st.target)
                st.attempts--
            } else if (!IsBoosting(proc) && snap[proc] > 0) {
                st.last := snap[proc]          ; never remember a boosted level
            }
        } else if (st.active) {
            ; The app left the mixer: save its last level.
            st.active   := false
            st.attempts := 0
            if (st.last > 0)
                MemSet(proc, st.last)
        }
    }

    for e in g_entries {
        if (e.boosting && !snap.Has(e.process)) {
            e.boosting := false
            e.saved    := -1.0
        }
    }

    if (g_ui != "")
        SyncUI(snap)
}

WatchINI() {
    global INI_PATH, g_iniStamp, g_entries
    if !FileExist(INI_PATH)
        return
    stamp := FileGetTime(INI_PATH, "M")
    if (stamp = g_iniStamp)
        return
    g_iniStamp := stamp
    for e in g_entries
        if e.boosting
            DoToggle(e)
    LoadINI()
}

RegisterBoostHotkey(entry) {
    try Hotkey(entry.hotkey, MakeToggleFn(entry), "On")
    MakeToggleFn(e) {
        return (*) => DoToggle(e)
    }
}

DoToggle(e) {
    global g_state
    if g_state.Has(e.process)
        g_state[e.process].attempts := 0      ; cancel a pending restore so it does not undo this

    if !e.boosting {
        vol := GetAppVolume(e.process)
        if (vol <= 0.0)
            return
        e.saved    := vol
        e.boosting := true
        SetAppVolume(e.process, Min(vol * e.factor, 1.0))
    } else {
        e.boosting := false
        if (e.saved > 0.0)
            SetAppVolume(e.process, e.saved)
        e.saved := -1.0
    }
}

IsBoosting(proc) {
    global g_entries
    for e in g_entries
        if (e.boosting && e.process = proc)
            return true
    return false
}

CancelBoost(proc) {
    global g_entries
    for e in g_entries {
        if (e.process = proc) {
            e.boosting := false
            e.saved    := -1.0
        }
    }
}

ToggleVolumeUI() {
    global g_ui
    if (g_ui != "")
        CloseVolumeUI()
    else
        BuildUI()
}

CloseVolumeUI() {
    global g_ui, g_rows, g_uiKey
    if (g_ui = "")
        return
    try g_ui.Destroy()
    g_ui    := ""
    g_rows  := []
    g_uiKey := ""
    FlushMem()
}

UiAppList(snap := "") {
    global g_mem
    if (snap = "")
        snap := ListAudioApps()
    live := "", idle := ""
    for p, v in snap
        live .= p "`n"
    for p, v in g_mem
        if !snap.Has(p)
            idle .= p "`n"
    rows := []
    for name in SortedLines(live)
        rows.Push({proc: name, vol: snap[name], present: true})
    for name in SortedLines(idle)
        rows.Push({proc: name, vol: g_mem[name], present: false})
    return rows
}

SortedLines(text) {
    out := []
    text := Trim(text, "`n")
    if (text = "")
        return out
    for line in StrSplit(Sort(text), "`n")
        if (Trim(line) != "")
            out.Push(Trim(line))
    return out
}

RowsKey(rows) {
    k := ""
    for r in rows
        k .= r.proc "|" (r.present ? "1" : "0") "`n"
    return k
}

BuildUI() {
    global g_ui, g_rows, g_uiKey, g_mem, g_uiHotkey, g_step

    x := 0, y := 0, hadWin := false
    if (g_ui != "") {
        try {
            g_ui.GetPos(&x, &y)
            hadWin := true
        }
        try g_ui.Destroy()
        g_ui := ""
    }

    apps    := UiAppList()
    g_rows  := []
    g_uiKey := RowsKey(apps)

    X_NAME   := 10,  W_NAME   := 186
    X_MINUS  := 200, X_SLIDER := 232, W_SLIDER := 190, X_PLUS := 428
    X_EDIT   := 462, W_EDIT   := 44,  X_PCT    := 510, X_CHK  := 528, W_CHK := 80
    ROW_H    := 30,  W_ALL    := 610

    ui := Gui("+AlwaysOnTop +ToolWindow", T("title"))
    ui.SetFont("s9", "Yu Gothic UI")
    ui.OnEvent("Escape", (*) => CloseVolumeUI())
    ui.OnEvent("Close",  (*) => CloseVolumeUI())
    g_ui := ui

    yy := 10
    if !apps.Length {
        ui.Add("Text", Format("x{} y{} w{}", X_NAME, yy, W_ALL - 20), T("noApps"))
        yy += 26
    }

    for i, a in apps {
        row := {proc: a.proc, present: a.present, vol: a.vol, updating: false}

        label := a.present ? a.proc : a.proc T("idle")
        ui.Add("Text", Format("x{} y{} w{} h20 +0x200", X_NAME, yy + 1, W_NAME), label)

        row.bMinus := ui.Add("Button", Format("x{} y{} w26 h22", X_MINUS, yy), "-")
        row.sl     := ui.Add("Slider", Format("x{} y{} w{} h22 Range0-1000 NoTicks", X_SLIDER, yy, W_SLIDER))
        row.bPlus  := ui.Add("Button", Format("x{} y{} w26 h22", X_PLUS, yy), "+")
        row.ed     := ui.Add("Edit",   Format("x{} y{} w{} h22 Right", X_EDIT, yy, W_EDIT), PctText(a.vol))
        ui.Add("Text", Format("x{} y{} w14 h20 +0x200", X_PCT, yy + 1), "%")
        ; Aligned with y, not +0x200: on a CheckBox that style is BS_RIGHT and moves the label to the right edge.
        row.chk    := ui.Add("CheckBox", Format("x{} y{} w{} h20", X_CHK, yy + 2, W_CHK), T("remember"))

        row.sl.Value  := VolToSlider(a.vol)
        row.chk.Value := g_mem.Has(a.proc) ? 1 : 0

        row.sl.OnEvent("Change",    MakeSliderFn(row))
        row.ed.OnEvent("Change",    MakeEditFn(row))
        row.bMinus.OnEvent("Click", MakeStepFn(row, -1))
        row.bPlus.OnEvent("Click",  MakeStepFn(row,  1))
        row.chk.OnEvent("Click",    MakeMemFn(row))

        g_rows.Push(row)
        yy += ROW_H
    }

    yy += 6
    btnRefresh := ui.Add("Button", Format("x{} y{} w80 h26", X_NAME, yy), T("refresh"))
    btnClose   := ui.Add("Button", Format("x{} y{} w80 h26", X_NAME + 90, yy), T("close"))
    btnRefresh.OnEvent("Click", (*) => RefreshUI(true))
    btnClose.OnEvent("Click",   (*) => CloseVolumeUI())
    ui.Add("Text", Format("x{} y{} w{} h20 +0x200", X_NAME + 190, yy + 3, W_ALL - X_NAME - 200)
         , T("footer", g_uiHotkey, g_step))
    yy += 36

    opt := Format("w{} h{}", W_ALL, yy)
    if (hadWin)
        opt .= Format(" x{} y{}", x, y)
    ui.Show(opt " NoActivate")
    return

    MakeSliderFn(r) {
        return (*) => OnSlider(r)
    }
    MakeEditFn(r) {
        return (*) => OnEdit(r)
    }
    MakeStepFn(r, dir) {
        return (*) => OnStep(r, dir)
    }
    MakeMemFn(r) {
        return (*) => OnMem(r)
    }
}

; Rebuild only when the set of apps changes: rebuilding destroys the control the user is dragging.
RefreshUI(force := false) {
    global g_ui, g_uiKey
    if (g_ui = "")
        return
    if (force || RowsKey(UiAppList()) != g_uiKey)
        BuildUI()
}

SyncUI(snap) {
    global g_ui, g_rows, g_uiKey, g_hold
    if (g_ui = "")
        return
    if (RowsKey(UiAppList(snap)) != g_uiKey) {
        BuildUI()
        return
    }
    if (A_TickCount < g_hold)
        return
    for r in g_rows {
        if (!r.present || !snap.Has(r.proc))
            continue
        v := snap[r.proc]
        if (Abs(v - r.vol) > 0.0005)
            SetRowValue(r, v)
    }
}

SetRowValue(r, vol) {
    r.vol := Clamp(vol, 0.0, 1.0)
    r.updating := true
    try {
        r.sl.Value := VolToSlider(r.vol)
        r.ed.Value := PctText(r.vol)
    }
    r.updating := false
}

ApplyRow(r, vol) {
    global g_state
    r.vol := Clamp(vol, 0.0, 1.0)
    if (r.present)
        SetAppVolume(r.proc, r.vol)
    CancelBoost(r.proc)
    st := GetState(r.proc)
    st.attempts := 0                          ; cancel a pending restore so it does not undo this
    st.target   := r.vol
    st.last     := r.vol
    if (!r.chk.Value)
        r.chk.Value := 1                      ; changing a row remembers it
    MemSet(r.proc, r.vol)
}

OnSlider(r) {
    global g_hold
    if (r.updating)
        return
    g_hold := A_TickCount + 1500
    v := SliderToVol(r.sl.Value)
    r.updating := true
    try r.ed.Value := PctText(v)
    r.updating := false
    ApplyRow(r, v)
}

OnStep(r, dir) {
    global g_hold, g_step
    g_hold := A_TickCount + 1500
    SetRowValue(r, r.vol + dir * g_step / 100)
    ApplyRow(r, r.vol)
}

OnEdit(r) {
    global g_hold
    if (r.updating)
        return
    g_hold := A_TickCount + 3000
    SetTimer(MakeEditFlush(r), -600)          ; wait so a half-typed number is not applied
    MakeEditFlush(rr) {
        return () => FlushEdit(rr)
    }
}

FlushEdit(r) {
    global g_ui
    if (g_ui = "")
        return
    txt := Trim(r.ed.Value)
    if (txt = "" || !IsNumber(txt))
        return
    v := Clamp(Float(txt) / 100, 0.0, 1.0)
    r.updating := true
    try r.sl.Value := VolToSlider(v)
    r.updating := false
    ApplyRow(r, v)
}

OnMem(r) {
    if (r.chk.Value)
        MemSet(r.proc, r.vol, true)
    else
        MemForget(r.proc)
}

VolToSlider(v) {
    return Round(Clamp(v, 0.0, 1.0) * 1000)
}

SliderToVol(s) {
    return Clamp(s / 1000, 0.0, 1.0)
}

PctText(v) {
    return Format("{:.1f}", Clamp(v, 0.0, 1.0) * 100)
}

Clamp(v, lo, hi) {
    return Max(lo, Min(hi, v))
}

Notify(msg) {
    ToolTip(msg)
    SetTimer(() => ToolTip(), -5000)
}

MakeGUID(str) {
    buf := Buffer(16, 0)
    DllCall("ole32\CLSIDFromString", "wstr", str, "ptr", buf)
    return buf
}

; "list": returns Map(process name -> volume) of all sessions.
; "set":  sets level on every session of proc and returns whether any succeeded.
WalkSessions(mode, proc := "", level := 0.0) {
    result := (mode = "list") ? Map() : false
    if (mode = "list")
        result.CaseSense := "Off"

    pEnum := ComObject("{BCDE0395-E52F-467C-8E3D-C4579291692E}", "{A95664D2-9614-4F35-A746-DE8DB63617E6}")
    pDevice := 0
    if (ComCall(4, pEnum, "int", 0, "int", 1, "ptr*", &pDevice) != 0 || !pDevice)
        return result

    guidSM2 := MakeGUID("{77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F}")
    pSM2 := 0
    hr := ComCall(3, pDevice, "ptr", guidSM2, "uint", 1, "ptr", 0, "ptr*", &pSM2)
    ObjRelease(pDevice)
    if (hr != 0 || !pSM2)
        return result

    pSessEnum := 0
    hr := ComCall(5, pSM2, "ptr*", &pSessEnum)
    ObjRelease(pSM2)
    if (hr != 0 || !pSessEnum)
        return result

    count := 0
    ComCall(3, pSessEnum, "int*", &count)

    guidSC2 := MakeGUID("{BFB7FF88-7239-4FC9-8FA2-07C950BE9C6D}")
    guidSAV := MakeGUID("{87CE5498-68D6-44E5-9215-6DA47EF883D8}")
    safeLevel := Max(0.0, Min(1.0, level))

    loop count {
        pCtrl := 0
        ComCall(4, pSessEnum, "int", A_Index - 1, "ptr*", &pCtrl)
        if !pCtrl
            continue

        pCtrl2 := 0
        ComCall(0, pCtrl, "ptr", guidSC2, "ptr*", &pCtrl2)
        ObjRelease(pCtrl)
        if !pCtrl2
            continue

        pid := 0
        ComCall(14, pCtrl2, "uint*", &pid)

        sName := ""
        if (pid > 0)                                  ; PID 0 is System Sounds, which has no process name
            try sName := ProcessGetName(pid)

        if (sName != "" && (mode = "list" || sName = proc)) {
            pVol := 0
            ComCall(0, pCtrl2, "ptr", guidSAV, "ptr*", &pVol)
            if pVol {
                if (mode = "list") {
                    vol := 0.0
                    if (ComCall(4, pVol, "float*", &vol) == 0 && !result.Has(sName))
                        result[sName] := vol
                } else {
                    if (ComCall(3, pVol, "float", safeLevel, "ptr", 0) == 0)
                        result := true
                }
                ObjRelease(pVol)
            }
        }
        ObjRelease(pCtrl2)
    }

    ObjRelease(pSessEnum)
    return result
}

ListAudioApps() {
    return WalkSessions("list")
}

GetAppVolume(processName) {
    if (processName = "")
        return -1
    m := ListAudioApps()
    return m.Has(processName) ? m[processName] : -1
}

SetAppVolume(processName, level) {
    if (processName = "")
        return false
    return WalkSessions("set", processName, level)
}

DumpSessions(outPath) {
    txt := ""
    for p, v in ListAudioApps()
        txt .= Format("{}`t{:.4f}`n", p, v)
    if (txt = "")
        txt := "(no sessions)`n"
    try FileDelete(outPath)
    FileAppend(txt, outPath, "UTF-8")
}
