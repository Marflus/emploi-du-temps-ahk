#Requires AutoHotkey v2.0
#SingleInstance Force
A_MaxHotkeysPerInterval := 1000

; ===== configuration (config.ini, cree au premier lancement a partir de config.exemple.ini) =====
global cfgFile := A_ScriptDir "\config.ini"
if !FileExist(cfgFile)
    FileCopy(A_ScriptDir "\config.exemple.ini", cfgFile)
global cfgKey := Trim(IniRead(cfgFile, "touche", "raccourci", "#+e"))
global cfgMode := Trim(IniRead(cfgFile, "touche", "mode", "maintenir"))

; ===== icone dans la barre des taches =====
A_IconTip := "Emploi du temps  (" cfgKey ")"
A_TrayMenu.Insert("1&", "Modifier la config", (*) => Run('notepad.exe "' cfgFile '"'))
A_TrayMenu.Insert("2&", "Lancer au demarrage", StartupToggle)
A_TrayMenu.Insert("3&")
if FileExist(StartupLnk())
    A_TrayMenu.Check("Lancer au demarrage")

StartupLnk() => A_Startup "\" RegExReplace(A_ScriptName, "i)\.ahk$") ".lnk"

StartupToggle(name, pos, menu)
{
    lnk := StartupLnk()
    if FileExist(lnk)
        FileDelete(lnk), menu.Uncheck(name)
    else
        FileCreateShortcut(A_ScriptFullPath, lnk, A_ScriptDir), menu.Check(name)
}

; ===== raccourci choisi dans config.ini =====
try Hotkey(cfgKey, OverlayKey)
catch
{
    MsgBox("Raccourci invalide dans config.ini : " cfgKey "`n`nExemples : #+e (Win+Maj+E), ^+F1, +#F23 (touche Copilot)", "Emploi du temps", "Icon!")
    Run('notepad.exe "' cfgFile '"')
    ExitApp()
}

~Esc::OverlayOff()

; maintenir = visible tant que la touche est enfoncee ; basculer = un appui affiche, un autre cache
OverlayKey(hk)
{
    global cfgMode
    k := KeyBase(hk)
    if (cfgMode = "basculer")
    {
        if OverlayVisible()
            OverlayOff()
        else
            OverlayOn()
        KeyWait(k)
        return
    }
    if OverlayVisible()
        return
    OverlayOn()
    KeyWait(k, "T60")
    OverlayOff()
}

; touche a surveiller pour le relachement : "#+e" -> "e", "+#F23" -> "F23", "CapsLock & x" -> "x"
KeyBase(hk) => RegExReplace(Trim(RegExReplace(RegExReplace(hk, "i)\s+up$"), ".*&")), "^[\^!+#<>*~$]+(?=.)")

OverlayOn() => EdtShow()
OverlayVisible() => EdtVisible()
OverlayOff()
{
    if OverlayVisible()
        EdtHide()
}

; ===== GDI+ (dessin) =====
DllCall("LoadLibrary", "Str", "gdiplus", "Ptr")
gdipIn := Buffer(24, 0), NumPut("UInt", 1, gdipIn)
DllCall("gdiplus\GdiplusStartup", "UPtr*", &gdipTok := 0, "Ptr", gdipIn, "Ptr", 0)

; ===== emploi du temps (fichier iCal : ADE, Google Agenda, Outlook...) =====
global edtUrl := Trim(IniRead(cfgFile, "agenda", "url", ""))
global edtFile := A_ScriptDir "\emploi-du-temps.ics", edtGui := 0, edtAlpha := 0, edtW := 900, edtH := 600, edtWeek := 0
global edtEvents := [], edtUpdated := "", edtErr := "", edtReq := 0, edtAt := 0
if FileExist(edtFile)
    try EdtParse(FileRead(edtFile, "UTF-8")), edtUpdated := FileGetTime(edtFile)
SetTimer(() => EdtFetch(), -8000)
SetTimer(EdtFetch, 3 * 3600 * 1000)

; fleches = changer de semaine pendant l'affichage
#HotIf EdtVisible()
*Left::EdtMove(-1)
*Right::EdtMove(1)
*Up::EdtMove(0)
*Down::EdtMove(0)
#HotIf

EdtVisible()
{
    global edtGui
    return edtGui && DllCall("IsWindowVisible", "Ptr", edtGui.Hwnd)
}

EdtMove(d)
{
    global edtWeek
    edtWeek := d ? edtWeek + d : 0
    EdtDraw()
}

EdtShow()
{
    global edtGui, edtAlpha, edtW, edtH, edtWeek
    if !edtGui
        edtGui := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x80020 -DPIScale")
    edtWeek := (A_WDay = 1 || A_WDay = 7) ? 1 : 0
    try EdtFetch()
    edtAlpha := 0
    MonitorGetWorkArea(MonitorGetPrimary(), &l, &t, &r, &b)
    pw := Round(edtW * A_ScreenDPI / 96), ph := Round(edtH * A_ScreenDPI / 96)
    edtGui.Show("NoActivate x" (l + (r - l - pw) // 2) " y" (t + (b - t - ph) // 2) " w" pw " h" ph)
    EdtDraw()
    EdtFade(255)
    SetTimer(EdtDraw, 5000)
}

EdtHide()
{
    global edtGui
    SetTimer(EdtDraw, 0)
    EdtFade(0)
    edtGui.Hide()
}

EdtFade(target)
{
    global edtGui, edtAlpha
    loop 6
    {
        edtAlpha := Round(edtAlpha + (target - edtAlpha) / (7 - A_Index))
        DllCall("UpdateLayeredWindow", "Ptr", edtGui.Hwnd, "Ptr", 0, "Ptr", 0, "Ptr", 0, "Ptr", 0, "Ptr", 0, "UInt", 0, "UInt*", 0x01000000 | edtAlpha << 16, "UInt", 2)
        Sleep(12)
    }
}

EdtFetch()
{
    global edtReq, edtAt, edtUrl
    if (edtReq || (edtAt && A_TickCount - edtAt < 3 * 3600 * 1000 - 60000))
        return
    if (edtUrl = "")
        return
    try
    {
        edtReq := ComObject("WinHttp.WinHttpRequest.5.1")
        edtReq.Open("GET", edtUrl, true)
        edtReq.Send()
        SetTimer(EdtPoll, 500)
    }
    catch
        edtReq := 0
}

EdtPoll()
{
    global edtReq, edtAt, edtFile, edtUpdated, edtErr
    try
    {
        if !edtReq.WaitForResponse(0)
            return
        status := edtReq.Status
        if (status = 200)
        {
            arr := edtReq.ResponseBody
            txt := StrGet(NumGet(ComObjValue(arr) + 8 + A_PtrSize, "Ptr"), arr.MaxIndex() + 1, "UTF-8")
        }
    }
    catch
        status := 0
    SetTimer(EdtPoll, 0), edtReq := 0
    if (status = 200 && InStr(txt, "BEGIN:VCALENDAR"))
    {
        EdtParse(txt)
        f := FileOpen(edtFile, "w", "UTF-8-RAW"), f.Write(txt), f.Close()
        edtUpdated := A_Now, edtErr := "", edtAt := A_TickCount
        if EdtVisible()
            EdtDraw()
    }
    else
        edtErr := "hors ligne  " Chr(0xB7) "  copie locale", edtAt := A_TickCount - 3 * 3600 * 1000 + 900000
}

EdtParse(ics)
{
    global edtEvents
    ics := RegExReplace(ics, "\r?\n[ \t]")
    ev := [], pos := 1
    while (p := RegExMatch(ics, "s)BEGIN:VEVENT(.*?)END:VEVENT", &m, pos))
    {
        pos := p + m.Len
        b := m[1]
        if !(RegExMatch(b, "m)^DTSTART[^:]*:(\d{8})T(\d{6})(Z?)", &s) && RegExMatch(b, "m)^DTEND[^:]*:(\d{8})T(\d{6})(Z?)", &e))
            continue
        t := RegExMatch(b, "m)^SUMMARY:([^\r\n]*)", &x) ? EdtUnesc(x[1]) : ""
        l := RegExMatch(b, "m)^LOCATION:([^\r\n]*)", &x) ? RegExReplace(RegExReplace(StrReplace(EdtUnesc(x[1]), "*"), "\s{2,}", " "), ",(?=\S)", ", ") : ""
        w := ""
        if RegExMatch(b, "m)^DESCRIPTION:([^\r\n]*)", &x)
        {
            for ln in StrSplit(x[1], "\n")
            {
                ln := Trim(RegExReplace(EdtUnesc(ln), "^\$\$\s*-\s*"))
                if (RegExMatch(ln, "[A-Z]{2}") && ln == StrUpper(ln) && !RegExMatch(ln, "^S\d"))
                    w .= (w = "" ? "" : ", ") StrTitle(ln)
            }
        }
        ev.Push({s: EdtLocal(s[1] s[2], s[3]), e: EdtLocal(e[1] e[2], e[3]), t: t, l: l, w: w})
    }
    edtEvents := ev
}

EdtUnesc(s) => StrReplace(StrReplace(StrReplace(s, "\,", ","), "\;", ";"), "\\", "\")

; heure UTC du fichier -> heure locale (gere l'heure d'ete/hiver)
EdtLocal(ts, z)
{
    if (z != "Z")
        return ts
    st := Buffer(16, 0), lt := Buffer(16, 0)
    NumPut("UShort", Integer(SubStr(ts, 1, 4)), "UShort", Integer(SubStr(ts, 5, 2)), "UShort", 0, "UShort", Integer(SubStr(ts, 7, 2)), "UShort", Integer(SubStr(ts, 9, 2)), "UShort", Integer(SubStr(ts, 11, 2)), "UShort", Integer(SubStr(ts, 13, 2)), "UShort", 0, st)
    DllCall("SystemTimeToTzSpecificLocalTime", "Ptr", 0, "Ptr", st, "Ptr", lt)
    return Format("{:04}{:02}{:02}{:02}{:02}{:02}", NumGet(lt, 0, "UShort"), NumGet(lt, 2, "UShort"), NumGet(lt, 6, "UShort"), NumGet(lt, 8, "UShort"), NumGet(lt, 10, "UShort"), NumGet(lt, 12, "UShort"))
}

EdtDraw()
{
    global edtGui, edtAlpha, edtW, edtH, edtEvents, edtWeek, edtUpdated, edtErr, edtUrl
    c := LayerBegin(edtW, edtH), g := c.g
    mon := DateAdd(SubStr(A_Now, 1, 8), 7 * edtWeek - Mod(A_WDay + 5, 7), "Days")
    nxt := DateAdd(mon, 7, "Days"), today := SubStr(A_Now, 1, 8)
    week := [], nDays := 5, h0 := 8, h1 := 18, tot := 0
    for e in edtEvents
    {
        if (e.s >= mon && e.s < nxt)
        {
            week.Push(e), nDays := Max(nDays, DateDiff(SubStr(e.s, 1, 8), mon, "Days") + 1), tot += DateDiff(e.e, e.s, "Minutes")
            h0 := Min(h0, SubStr(e.s, 9, 2) + 0), h1 := Max(h1, SubStr(e.e, 9, 2) + (SubStr(e.e, 11, 2) > 0))
        }
    }

    EdtHeader(g, mon, nDays, week.Length, tot)

    ; colonnes des jours
    gx := 62, gy := 92, gb := edtH - 16, gap := 6
    colW := (edtW - 16 - gx - gap * (nDays - 1)) / nDays, hh := (gb - gy) / (h1 - h0)
    loop nDays
    {
        d := DateAdd(mon, A_Index - 1, "Days"), x := gx + (A_Index - 1) * (colW + gap)
        isToday := SubStr(d, 1, 8) = today
        FillRound(g, isToday ? 0xFF1C2230 : 0xFF1A1A1A, x, gy, colW, gb - gy, 8)
        lbl := FormatTime(d, "ddd d"), lbl := StrUpper(SubStr(lbl, 1, 1)) SubStr(lbl, 2)
        if isToday
            FillRound(g, 0xFF3B82F6, x + colW / 2 - 36, 62, 72, 22, 11)
        Txt(g, lbl, x, 64, colW, 12, isToday ? 0xFFFFFFFF : 0xFF9CA3AF, isToday ? "Segoe UI Semibold" : "Segoe UI", 1)
    }

    ; lignes des heures
    Gp("CreatePen1", "UInt", 0xFF262626, "Float", 1, "Int", 0, "Ptr*", &p := 0)
    loop h1 - h0 + 1
    {
        y := gy + (A_Index - 1) * hh
        Txt(g, Format("{:02}:00", h0 + A_Index - 1), 12, y - 7, 42, 10, 0xFF6B7280, , 2)
        Gp("DrawLine", "Ptr", g, "Ptr", p, "Float", gx, "Float", y, "Float", edtW - 16, "Float", y)
    }
    Gp("DeletePen", "Ptr", p)

    ; cours
    pal := [0x60A5FA, 0xA78BFA, 0x34D399, 0xFB923C, 0xF472B6, 0x22D3EE, 0xFBBF24, 0xF87171, 0x818CF8, 0x2DD4BF]
    for e in week
    {
        d := DateDiff(SubStr(e.s, 1, 8), mon, "Days")
        m0 := (SubStr(e.s, 9, 2) - h0) * 60 + SubStr(e.s, 11, 2), m1 := (SubStr(e.e, 9, 2) - h0) * 60 + SubStr(e.e, 11, 2)
        x := gx + d * (colW + gap) + 3, w := colW - 6, y := gy + m0 / 60 * hh + 1, h := (m1 - m0) / 60 * hh - 2
        k := 0
        Loop Parse StrSplit(e.t, [" ", "-"])[1]
            k += Ord(A_LoopField)
        rgb := pal[Mod(k, pal.Length) + 1], past := e.e < A_Now
        FillRound(g, (past ? 0x38000000 : 0x99000000) | rgb, x, y, w, h, 6)
        FillRound(g, (past ? 0x80000000 : 0xFF000000) | rgb, x, y, 3, h, 1.5)
        lines := [[e.t, 11.5, past ? 0xFF9CA3AF : 0xFFFFFFFF, "Segoe UI Semibold"]
            , [FormatTime(e.s, "HH:mm") " " Chr(0x2013) " " FormatTime(e.e, "HH:mm"), 10, past ? (0x99000000 | rgb) : 0xE6FFFFFF, "Segoe UI"]
            , [e.l, 10, past ? 0xFF6B7280 : 0xDDFFFFFF, "Segoe UI"]
            , [e.w, 10, past ? 0xFF6B7280 : 0xB3FFFFFF, "Segoe UI"]]
        ty := y + 4
        for i, ln in lines
        {
            if (ty + ln[2] * 1.35 > y + h)
                break
            if (i = 3)
                TxtRoom(g, ln[1], x + 8, ty, w - 11, ln[2], ln[3])
            else
                TxtE(g, ln[1], x + 8, ty, w - 11, ln[2], ln[3], ln[4])
            ty += ln[2] * 1.4
        }
    }

    ; trait rouge = maintenant
    if (today >= SubStr(mon, 1, 8) && today < SubStr(nxt, 1, 8))
    {
        d := DateDiff(today, mon, "Days"), mm := (A_Hour - h0) * 60 + A_Min
        if (d < nDays && mm >= 0 && mm <= (h1 - h0) * 60)
        {
            x := gx + d * (colW + gap), y := gy + mm / 60 * hh
            FillRound(g, 0xFFF87171, x, y - 1, colW, 2, 1)
            FillRound(g, 0xFFF87171, x - 4, y - 4, 8, 8, 4)
        }
    }

    if !week.Length
        Txt(g, edtUrl = "" ? "Ajoute le lien iCal dans config.ini (clic droit sur l'icone > Modifier la config)" : edtEvents.Length ? "Aucun cours cette semaine" : "Emploi du temps pas encore t" Chr(0xE9) "l" Chr(0xE9) "charg" Chr(0xE9), gx, gy + (gb - gy) / 2 - 10, edtW - 16 - gx, 14, 0xFF6B7280, , 1)
    LayerEnd(c, edtGui.Hwnd, edtAlpha)
}

LayerBegin(w, h)
{
    s := A_ScreenDPI / 96
    c := {pw: Round(w * s), ph: Round(h * s)}
    bi := Buffer(40, 0), NumPut("UInt", 40, "Int", c.pw, "Int", -c.ph, "UShort", 1, "UShort", 32, bi)
    c.hbm := DllCall("CreateDIBSection", "Ptr", 0, "Ptr", bi, "UInt", 0, "Ptr*", 0, "Ptr", 0, "UInt", 0, "Ptr")
    c.hdc := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr"), c.obm := DllCall("SelectObject", "Ptr", c.hdc, "Ptr", c.hbm, "Ptr")
    Gp("CreateFromHDC", "Ptr", c.hdc, "Ptr*", &g := 0)
    c.g := g
    Gp("SetSmoothingMode", "Ptr", g, "Int", 4)
    Gp("SetTextRenderingHint", "Ptr", g, "Int", 4)
    Gp("ScaleWorldTransform", "Ptr", g, "Float", s, "Float", s, "Int", 0)
    Gp("GraphicsClear", "Ptr", g, "UInt", 0)
    FillRound(g, 0xFF2C2C2C, 0, 0, w, h, 14)
    FillRound(g, 0xFF141414, 1, 1, w - 2, h - 2, 13)
    return c
}

LayerEnd(c, hwnd, alpha)
{
    sz := Buffer(8), NumPut("Int", c.pw, "Int", c.ph, sz)
    DllCall("UpdateLayeredWindow", "Ptr", hwnd, "Ptr", 0, "Ptr", 0, "Ptr", sz, "Ptr", c.hdc, "Int64*", 0, "UInt", 0, "UInt*", 0x01000000 | alpha << 16, "UInt", 2)
    Gp("DeleteGraphics", "Ptr", c.g)
    DllCall("SelectObject", "Ptr", c.hdc, "Ptr", c.obm), DllCall("DeleteObject", "Ptr", c.hbm), DllCall("DeleteDC", "Ptr", c.hdc)
}

; texte sur une ligne, coupe avec "..." s'il est trop long
TxtE(g, str, x, y, w, size, argb, fam := "Segoe UI")
{
    if (str = "" || w < 8)
        return
    if Gp("CreateFontFamilyFromName", "WStr", fam, "Ptr", 0, "Ptr*", &ff := 0)
        Gp("CreateFontFamilyFromName", "WStr", "Segoe UI", "Ptr", 0, "Ptr*", &ff := 0)
    Gp("CreateFont", "Ptr", ff, "Float", size, "Int", 0, "Int", 2, "Ptr*", &f := 0)
    Gp("CreateStringFormat", "Int", 0x1000, "Int", 0, "Ptr*", &sf := 0)
    Gp("SetStringFormatTrimming", "Ptr", sf, "Int", 3)
    Gp("CreateSolidFill", "UInt", argb, "Ptr*", &b := 0)
    rc := Buffer(16), NumPut("Float", x, "Float", y, "Float", w, "Float", size * 1.6, rc)
    Gp("DrawString", "Ptr", g, "WStr", str, "Int", -1, "Ptr", f, "Ptr", rc, "Ptr", sf, "Ptr", b)
    Gp("DeleteBrush", "Ptr", b), Gp("DeleteStringFormat", "Ptr", sf), Gp("DeleteFont", "Ptr", f), Gp("DeleteFontFamily", "Ptr", ff)
}

; lieu du cours : numeros de salle (3 chiffres) en gras, coupe avec "..." s'il est trop long
TxtRoom(g, str, x, y, w, size, argb)
{
    if (str = "" || w < 8)
        return
    Gp("CreateFontFamilyFromName", "WStr", "Segoe UI", "Ptr", 0, "Ptr*", &ff := 0)
    Gp("CreateFont", "Ptr", ff, "Float", size, "Int", 0, "Int", 2, "Ptr*", &fr := 0)
    Gp("CreateFont", "Ptr", ff, "Float", size, "Int", 1, "Int", 2, "Ptr*", &fb := 0)
    Gp("StringFormatGetGenericTypographic", "Ptr*", &sf0 := 0)
    Gp("CloneStringFormat", "Ptr", sf0, "Ptr*", &sf := 0)
    Gp("SetStringFormatFlags", "Ptr", sf, "Int", 0x1800)
    Gp("SetStringFormatTrimming", "Ptr", sf, "Int", 3)
    Gp("CreateSolidFill", "UInt", argb, "Ptr*", &b := 0)
    rc := Buffer(16), out := Buffer(16), cx := x + size / 6, pos := 1, n := StrLen(str)
    while (pos <= n && cx < x + w - 2)
    {
        p := RegExMatch(str, "\d{3}", &m, pos)
        if (p = pos)
            seg := m[0], fnt := fb
        else
            seg := SubStr(str, pos, p ? p - pos : n), fnt := fr
        pos += StrLen(seg)
        NumPut("Float", cx, "Float", y, "Float", x + w - cx, "Float", size * 1.6, rc)
        Gp("DrawString", "Ptr", g, "WStr", seg, "Int", -1, "Ptr", fnt, "Ptr", rc, "Ptr", sf, "Ptr", b)
        Gp("MeasureString", "Ptr", g, "WStr", seg, "Int", -1, "Ptr", fnt, "Ptr", rc, "Ptr", sf, "Ptr", out, "Int*", 0, "Int*", 0)
        cx += NumGet(out, 8, "Float")
    }
    Gp("DeleteBrush", "Ptr", b), Gp("DeleteStringFormat", "Ptr", sf), Gp("DeleteFont", "Ptr", fr), Gp("DeleteFont", "Ptr", fb), Gp("DeleteFontFamily", "Ptr", ff)
}

EdtHeader(g, mon, nDays, nCours, tot)
{
    global edtW, edtWeek, edtEvents, edtUpdated, edtErr
    fri := DateAdd(mon, nDays - 1, "Days")
    Txt(g, "Semaine du " FormatTime(mon, SubStr(mon, 5, 2) = SubStr(fri, 5, 2) ? "d" : "d MMMM") " au " FormatTime(fri, "d MMMM yyyy"), 18, 9, 550, 20, 0xFFFFFFFF, "Segoe UI Semibold")
    rel := edtWeek = 0 ? "Cette semaine" : edtWeek = 1 ? "Semaine prochaine" : edtWeek = -1 ? "Semaine derni" Chr(0xE8) "re" : (edtWeek > 0 ? "Dans " : "Il y a ") Abs(edtWeek) " semaines"
    x := 18
    for cp in [["S" (SubStr(FormatTime(mon, "YWeek"), 5) + 0), 0xFF3B82F6, 0xFFFFFFFF], [rel, 0xFF262626, 0xFFE5E7EB], [nCours " cours", 0xFF262626, 0xFFE5E7EB], [tot // 60 " h" (Mod(tot, 60) ? " " Format("{:02}", Mod(tot, 60)) : "") " de cours", 0xFF262626, 0xFFE5E7EB]]
        x := Chip(g, x, 37, cp[1], cp[2], cp[3]) + 6
    Txt(g, edtErr != "" ? edtErr : edtUpdated ? "m" Chr(0xE0) "j " FormatTime(edtUpdated, "HH:mm") : "", x + 4, 39, 180, 10, 0xFF6B7280)

    Txt(g, FormatTime(, "HH:mm"), edtW - 424, 6, 100, 24, 0xFFFFFFFF, "Segoe UI Semibold", 2)
    Txt(g, FormatTime(, "dddd"), edtW - 424, 38, 100, 10.5, 0xFF9CA3AF, , 2)
    ; carte "en cours" / "prochain cours"
    now := A_Now, cur := "", nx := ""
    for e in edtEvents
    {
        if (e.s <= now && e.e > now)
            cur := e
        else if (e.s > now && (!IsObject(nx) || e.s < nx.s))
            nx := e
    }
    cx := edtW - 316, cy := 8, cw := 300, ch := 46
    FillRound(g, 0xFF1E1E1E, cx, cy, cw, ch, 10)
    e := IsObject(cur) ? cur : nx
    if (!IsObject(e) || (!IsObject(cur) && DateDiff(e.s, now, "Hours") >= 72))
    {
        Txt(g, "Aucun cours pr" Chr(0xE9) "vu", cx, cy + 15, cw, 12, 0xFF6B7280, , 1)
        return
    }
    if !IsObject(cur)
    {
        today := SubStr(now, 1, 8), hadToday := false
        for ev in edtEvents
            if (SubStr(ev.s, 1, 8) = today)
                hadToday := true
        if (SubStr(e.s, 1, 8) != today)
        {
            rgb := EdtColor(e.t)
            FillRound(g, 0xFF000000 | rgb, cx, cy, 4, ch, 2)
            Txt(g, hadToday ? "JOURN" Chr(0xC9) "E TERMIN" Chr(0xC9) "E" : "PAS DE COURS AUJOURD'HUI", cx + 14, cy + 6, 270, 9.5, 0xFF9CA3AF, "Segoe UI Semibold")
            dn := DateDiff(SubStr(e.s, 1, 8), today, "Days") = 1 ? "Demain" : FormatTime(e.s, "dddd")
            TxtE(g, StrUpper(SubStr(dn, 1, 1)) SubStr(dn, 2) " " FormatTime(e.s, "HH:mm") "  " Chr(0xB7) "  " e.t, cx + 14, cy + 21, 272, 12, 0xFFFFFFFF, "Segoe UI Semibold")
            return
        }
    }
    rgb := EdtColor(e.t), isCur := IsObject(cur)
    FillRound(g, 0xFF000000 | rgb, cx, cy, 4, ch, 2)
    mins := Ceil(DateDiff(isCur ? e.e : e.s, now, "Seconds") / 60)
    Txt(g, isCur ? "EN COURS" : "PROCHAIN COURS" (SubStr(e.s, 1, 8) = SubStr(now, 1, 8) ? "" : "  " Chr(0xB7) "  " FormatTime(e.s, "ddd HH:mm")), cx + 14, cy + 6, 180, 9.5, 0xFF000000 | rgb, "Segoe UI Semibold")
    TxtE(g, e.t (e.l != "" ? "  " Chr(0xB7) "  " e.l : ""), cx + 14, cy + 20, 176, 12, 0xFFFFFFFF, "Segoe UI Semibold")
    Txt(g, FmtDur(mins), cx + 190, cy + 4, 96, 17, 0xFFFFFFFF, "Segoe UI Semibold", 2)
    Txt(g, isCur ? "restantes" : "avant le d" Chr(0xE9) "but", cx + 190, cy + 26, 96, 10, 0xFF9CA3AF, , 2)
    if isCur
        Bar(g, cx + 14, cy + ch - 7, cw - 28, 3, 100 * DateDiff(now, e.s, "Seconds") / DateDiff(e.e, e.s, "Seconds"), 0xFF000000 | rgb)
}

; pastille arrondie avec texte, renvoie sa position droite
Chip(g, x, y, str, bg, fg)
{
    w := TxtWidth(g, str, 10.5) + 18
    FillRound(g, bg, x, y, w, 19, 9.5)
    Txt(g, str, x, y + 2, w, 10.5, fg, , 1)
    return x + w
}

TxtWidth(g, str, size, fam := "Segoe UI")
{
    Gp("CreateFontFamilyFromName", "WStr", fam, "Ptr", 0, "Ptr*", &ff := 0)
    Gp("CreateFont", "Ptr", ff, "Float", size, "Int", 0, "Int", 2, "Ptr*", &f := 0)
    Gp("CreateStringFormat", "Int", 0x1000, "Int", 0, "Ptr*", &sf := 0)
    rc := Buffer(16, 0), NumPut("Float", 0, "Float", 0, "Float", 1000, "Float", 100, rc), out := Buffer(16, 0)
    Gp("MeasureString", "Ptr", g, "WStr", str, "Int", -1, "Ptr", f, "Ptr", rc, "Ptr", sf, "Ptr", out, "Int*", 0, "Int*", 0)
    Gp("DeleteStringFormat", "Ptr", sf), Gp("DeleteFont", "Ptr", f), Gp("DeleteFontFamily", "Ptr", ff)
    return NumGet(out, 8, "Float")
}

; meme couleur par matiere que dans la grille
EdtColor(t)
{
    static pal := [0x60A5FA, 0xA78BFA, 0x34D399, 0xFB923C, 0xF472B6, 0x22D3EE, 0xFBBF24, 0xF87171, 0x818CF8, 0x2DD4BF]
    k := 0
    Loop Parse StrSplit(t, [" ", "-"])[1]
        k += Ord(A_LoopField)
    return pal[Mod(k, pal.Length) + 1]
}

; ===== outils de dessin =====
Gp(fn, args*) => DllCall("gdiplus\Gdip" fn, args*)

FmtDur(m) => m >= 1440 ? m // 1440 " j " Mod(m // 60, 24) " h" : m >= 60 ? m // 60 " h " Format("{:02}", Mod(m, 60)) : m " min"

Bar(g, x, y, w, h, pct, argb)
{
    FillRound(g, 0xFF2A2A2A, x, y, w, h, h / 2)
    if (pct != "" && pct > 0)
        FillRound(g, argb, x, y, Max(h, w * Min(pct, 100) / 100), h, h / 2)
}

FillRound(g, argb, x, y, w, h, r)
{
    d := r * 2
    Gp("CreatePath", "Int", 0, "Ptr*", &p := 0)
    Gp("AddPathArc", "Ptr", p, "Float", x, "Float", y, "Float", d, "Float", d, "Float", 180, "Float", 90)
    Gp("AddPathArc", "Ptr", p, "Float", x + w - d, "Float", y, "Float", d, "Float", d, "Float", 270, "Float", 90)
    Gp("AddPathArc", "Ptr", p, "Float", x + w - d, "Float", y + h - d, "Float", d, "Float", d, "Float", 0, "Float", 90)
    Gp("AddPathArc", "Ptr", p, "Float", x, "Float", y + h - d, "Float", d, "Float", d, "Float", 90, "Float", 90)
    Gp("ClosePathFigure", "Ptr", p)
    Gp("CreateSolidFill", "UInt", argb, "Ptr*", &b := 0)
    Gp("FillPath", "Ptr", g, "Ptr", b, "Ptr", p)
    Gp("DeleteBrush", "Ptr", b), Gp("DeletePath", "Ptr", p)
}

Txt(g, str, x, y, w, size, argb, fam := "Segoe UI", align := 0)
{
    if (str = "")
        return
    if Gp("CreateFontFamilyFromName", "WStr", fam, "Ptr", 0, "Ptr*", &ff := 0)
        Gp("CreateFontFamilyFromName", "WStr", "Segoe UI", "Ptr", 0, "Ptr*", &ff := 0)
    Gp("CreateFont", "Ptr", ff, "Float", size, "Int", 0, "Int", 2, "Ptr*", &f := 0)
    Gp("CreateStringFormat", "Int", 0x1000, "Int", 0, "Ptr*", &sf := 0)
    Gp("SetStringFormatAlign", "Ptr", sf, "Int", align)
    Gp("CreateSolidFill", "UInt", argb, "Ptr*", &b := 0)
    rc := Buffer(16), NumPut("Float", x, "Float", y, "Float", w, "Float", size * 2, rc)
    Gp("DrawString", "Ptr", g, "WStr", str, "Int", -1, "Ptr", f, "Ptr", rc, "Ptr", sf, "Ptr", b)
    Gp("DeleteBrush", "Ptr", b), Gp("DeleteStringFormat", "Ptr", sf), Gp("DeleteFont", "Ptr", f), Gp("DeleteFontFamily", "Ptr", ff)
}
