-- js-calendar for Rainmeter
-- Outlook · Google ICS 구독을 날짜별로 통합 표시
-- Rainmeter 5의 유니코드 모드에 필요한 UTF-8 BOM 유지

local WD = { "일", "월", "화", "수", "목", "금", "토" }
local N_ROWS, N_SET, N_CELLS = 48, 26, 42

local DEFAULTS = {
	IcsUrl = "", RefreshMin = 15, WeekStart = 1, ShowHolidays = 1, PastMode = 1, UpcomingDays = 14,
	Theme = 0, BgTrans = 20, SizePreset = 1, W = 360, H = 540, StartPinned = 1, Pinned = 0,
	OutlookMode = 0, TitleClickOpen = 1, ShowLastSync = 0, WeekendColors = 1, MarkMode = 0, DimOtherMonth = 1, ShowWeekNum = 0, TodayColor = 0,
	HighlightOngoing = 1, TimeFormat = 0, ShowEndTime = 0, ShowLocation = 0, SoonMin = 10,
	DateFormat = 0, ShowAllDayUpcoming = 1,
	Font = 0, Accent = 0, Radius = 8, RememberPos = 1, HoverOnly = 0, Ratio = 0.55, MidRatio = 0,
}
local KEY_ORDER = {
	"IcsUrl", "RefreshMin", "WeekStart", "ShowHolidays", "PastMode", "UpcomingDays",
	"Theme", "BgTrans", "SizePreset", "W", "H", "StartPinned", "Pinned",
	"OutlookMode", "TitleClickOpen", "ShowLastSync", "WeekendColors", "MarkMode", "DimOtherMonth", "ShowWeekNum", "TodayColor",
	"HighlightOngoing", "TimeFormat", "ShowEndTime", "ShowLocation", "SoonMin",
	"DateFormat", "ShowAllDayUpcoming",
	"Font", "Accent", "Radius", "RememberPos", "HoverOnly", "Ratio", "MidRatio",
}
local SIZE = { { 300, 450 }, { 360, 540 }, { 440, 660 } }
local FONTS = { { "Malgun Gothic", "맑은 고딕" }, { "Pretendard", "Pretendard" }, { "Segoe UI", "Segoe UI" }, { "NanumGothic", "나눔고딕" } }
local COLORS = { { "파랑", "70,130,240" }, { "초록", "50,170,110" }, { "보라", "145,105,235" }, { "주황", "235,135,45" }, { "빨강", "225,75,75" } }
local THEMES = {
	[0] = { bg = "24,26,31", text = "232,234,238", dim = "150,155,165", faint = "92,97,107", line = "58,62,70",
		sat = "110,160,255", sun = "255,105,105", warn = "255,170,60", input = "40,44,52", onAccent = "255,255,255" },
	[1] = { bg = "250,250,252", text = "28,30,36", dim = "105,110,120", faint = "180,184,192", line = "222,224,230",
		sat = "45,105,220", sun = "215,55,55", warn = "205,115,0", input = "235,237,242", onAccent = "255,255,255" },
}
local HOLIDAY_URL = "https://calendar.google.com/calendar/ical/ko.south_korea%23holiday%40group.v.calendar.google.com/public/basic.ics"

-- ─────────────────────────────── 상태
local RES = ""
local cfg, edit = {}, nil
local byDay, hol = {}, {}
local view = { y = 2000, m = 1 }
local sel, todayN = 0, 0
local sync = {}
local feeds, draft, row, inputKey = {}, nil, nil, nil
local services = { "Outlook", "Google" }
local nextId = 1
local function provider(url)
	local host = url:lower():match("^https://([^/]+)")
	if host == "calendar.google.com" or host == "www.google.com" then return "Google" end
	if host and (host:match("%.outlook%.com$") or host:match("^outlook%.") or host:match("%.office365%.com$")) then return "Outlook" end
end
local function normalize(url)
	url = url:match("^%s*(.-)%s*$"):gsub("^webcals?://", "https://")
	local host,path = url:match("^https://([%w%.%-]+)(/.+)$")
	if host and not url:find('[%s%c"<>#%[%]]') then return "https://"..host:lower()..path end
end
local settingsOpen, page, setScroll = false, "basic", 0
local scroll = { T = { pos = 0 }, U = { pos = 0 } }
local rowsT, rowsU, cellDate, slotItem, slotY = {}, {}, {}, {}, {}
local dragKind, pinnedNow, hovered = nil, false, false
local dragX, dragY, dragW, dragH, dragRatio
local resetArmed, actMsg = false, {}
local cache, dirty = {}, {}
local ready, tick = false, 0
local MAIN, SET = {}, {}

-- ─────────────────────────────── 유틸
local function R(x) return math.floor(x + 0.5) end
local function clamp(v, a, b) if v < a then return a elseif v > b then return b end return v end
local function copy(t) local c = {} for k, v in pairs(t) do c[k] = v end return c end
local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

local function readFile(p)
	local f = io.open(p, "rb")
	if not f then return nil end
	local d = f:read("*a")
	f:close()
	if d and d:sub(1, 3) == "\239\187\191" then d = d:sub(4) end
	return d
end
local function writeFile(p, d)
	local f = io.open(p, "wb")
	if not f then return false end
	local ok = f:write(d)
	return f:close() and ok ~= nil
end

local ics

-- ─────────────────────────────── Rainmeter 출력 헬퍼
local function so(m, o, v)
	v = tostring(v)
	local k = m .. "\1" .. o
	if cache[k] ~= v then
		cache[k] = v
		dirty[m] = true
		SKIN:Bang("!SetOption", m, o, v)
	end
end
local function hide(m)
	so(m, "Hidden", 1)
	-- DynamicWindowSize가 숨긴 미터의 이전 좌표까지 포함하지 않도록 초기화
	so(m, "X", 0)
	so(m, "Y", 0)
end
local function hideList(list) for _, m in ipairs(list) do hide(m) end end

local function txt(m, p)
	so(m, "X", R(p.x)); so(m, "Y", R(p.y))
	if p.w then so(m, p.fitText and "ClipStringW" or "W", math.max(1, R(p.w))) end
	if p.h then so(m, p.fitText and "ClipStringH" or "H", math.max(1, R(p.h))) end
	so(m, "Text", p.text or "")
	so(m, "FontColor", p.color)
	so(m, "FontSize", math.max(6, R(p.size)))
	so(m, "StringAlign", p.align or "LeftCenter")
	so(m, "FontWeight", p.bold and 700 or 400)
	so(m, "ClipString", p.fitText and 2 or p.clip and 1 or 0)
	if p.bgc then so(m, "SolidColor", p.bgc) end
	if p.padding then so(m, "Padding", p.padding) end
	so(m, "Hidden", 0)
end
local function box(m, x, y, w, h, color)
	so(m, "X", R(x)); so(m, "Y", R(y)); so(m, "W", math.max(1, R(w))); so(m, "H", math.max(1, R(h)))
	so(m, "SolidColor", color)
	so(m, "Hidden", 0)
end

local systemTheme = 0
local function th() return THEMES[(edit or cfg).Theme] or THEMES[systemTheme] end
local function accent() return COLORS[(edit or cfg).Accent + 1][2] end
local LIGHT_COLORS = {"30,83,166","16,108,67","105,62,177","152,73,5","177,40,44"}
local function sourceColor(index)
	return th()==THEMES[1] and LIGHT_COLORS[index+1] or COLORS[index+1][2]
end
local function todayColor() return COLORS[(cfg.TodayColor or 0) + 1][2] end
local function A(c, a) return c .. "," .. (a or 255) end
local function safe(s) return (tostring(s or ""):gsub("#","＃"):gsub("%[","［"):gsub("%]","］")) end

-- ─────────────────────────────── 설정 파일
local function fmtVal(k, v)
	if k == "Ratio" or k == "MidRatio" then return string.format("%.3f", v) end
	return tostring(v)
end
local function writeSettings(c, list)
	local out = { "[Variables]" }
	for _, k in ipairs(KEY_ORDER) do
		if k ~= "IcsUrl" then out[#out+1] = k .. "=" .. fmtVal(k,c[k]) end
	end
	out[#out+1] = "NextId=" .. nextId
	for _, f in ipairs(list or feeds) do
		out[#out+1] = "Feed=" .. table.concat({f.id,f.enabled,f.service,f.color,f.name,f.url}, "\t")
	end
	return writeFile(RES .. "Settings.inc", table.concat(out, "\r\n") .. "\r\n")
end
local bounds = { OutlookMode=3, Font=#FONTS-1, Theme=2, Accent=#COLORS-1, TodayColor=#COLORS-1,
	SizePreset=3, DateFormat=2, PastMode=2, MarkMode=2, Radius=16, BgTrans=70, SoonMin=30 }
local function coerce(k,v)
	if k == "IcsUrl" then return trim(v) end
	local n = tonumber(v)
	if not n or n ~= n or math.abs(n) > 100000 then return DEFAULTS[k] end
	if k == "Ratio" or k == "MidRatio" then return clamp(n,0,1) end
	if n % 1 ~= 0 or n < 0 then return DEFAULTS[k] end
	if k == "RefreshMin" then return (n==5 or n==15 or n==30 or n==60) and n or DEFAULTS[k] end
	if k == "UpcomingDays" then return (n==7 or n==14 or n==30) and n or DEFAULTS[k] end
	if k == "W" or k == "H" then return n > 0 and n or DEFAULTS[k] end
	return n <= (bounds[k] or 1) and n or DEFAULTS[k]
end
local function applySettings(target, data, importing)
	for line in data:gmatch("[^\r\n]+") do
		local k, v = line:match("^([%w]+)=(.*)$")
		if DEFAULTS[k] ~= nil and not (importing and (k == "IcsUrl" or k == "Pinned")) then
			target[k] = coerce(k, v)
		end
	end
	target.Ratio = clamp(target.Ratio, 0.3, 0.75)
end
local function loadCfg()
	cfg = copy(DEFAULTS)
	local data = readFile(RES .. "Settings.inc") or ""
	applySettings(cfg,data,false)
	feeds = {}
	nextId = tonumber(data:match("\nNextId=(%d+)")) or 1
	if nextId < 1 or nextId >= 1000000000 then nextId = 1 end
	local seen = {}
	for line in data:gmatch("[^\r\n]+") do
		local id,on,kind,color,name,url = line:match("^Feed=(%d+)\t([01])\t(%a+)\t(%d+)\t([^%c]+)\t(.+)$")
		id = tonumber(id)
		if url then url = normalize(url) end
		if id and id>=1 and id<1000000000 and not seen[id] and url and not seen[url] then
			seen[id], seen[url] = true,true
			feeds[#feeds+1] = {id=id,enabled=tonumber(on),service=kind=="Google" and kind or "Outlook",
				color=coerce("Accent",color),name=name,url=url}
			nextId = math.max(nextId,id+1)
		end
	end
	local url = normalize(cfg.IcsUrl)
	if #feeds == 0 and url then
		local kind = provider(url) or "Outlook"
		feeds[1] = {id=nextId,enabled=1,service=kind,name=kind,color=cfg.Accent,url=url}
		nextId = nextId+1
	end
end

local function mergeFeeds()
	byDay, sync = {}, {active=0,services={}}
	for _, f in ipairs(feeds) do
		if f.enabled == 1 then
			sync.active = sync.active+1
			sync.services[f.service] = true
			if f.state == "error" then sync.state = "error" end
			if f.last then sync.last = math.max(sync.last or 0,f.last) end
			for day,items in pairs(f.map or {}) do
				local list = byDay[day] or {}
				for _,it in ipairs(items) do
					it.source = f
					list[#list+1] = it
				end
				byDay[day] = list
			end
		end
	end
	local function cmp(a,b)
		if a.allDay ~= b.allDay then return a.allDay end
		if a.s ~= b.s then return a.s < b.s end
		if a.title ~= b.title then return a.title < b.title end
		return a.source.id < b.source.id
	end
	for _,list in pairs(byDay) do table.sort(list,cmp) end
end

local function buildHol(text)
	local events = ics.parseICS(text)
	local map = {}
	for _, ev in ipairs(events) do
		local d = ev.desc or ""
		if not d:find("기념일", 1, true) and not d:lower():find("observance", 1, true) then
			local sd = ics.dnumT(ev.s)
			local ed = (ev.e > ev.s) and ics.dnumT(ev.e - 1) or sd
			for k = sd, math.min(ed, sd + 10) do map[k] = ev.title end
		end
	end
	hol = map
end

-- ─────────────────────────────── 포맷
local function fmtTime(t)
	if cfg.TimeFormat == 1 then
		local f = ics.parts(t)
		local h = f.hour % 12
		if h == 0 then h = 12 end
		return (f.hour < 12 and "오전 " or "오후 ") .. h .. string.format(":%02d", f.min)
	end
	local f = ics.parts(t)
	return string.format("%02d:%02d",f.hour,f.min)
end
local function fmtDate(n)
	local f = ics.fromDnum(n)
	return string.format("%d/%d (%s)", f.month, f.day, WD[ics.wdOf(n) + 1])
end

-- ─────────────────────────────── 레이아웃
-- 좌우 화살표, 경고, 새로고침, 설정, 고정
local slot, titleW, todayW, margin, todayGap = 28, 102, 48, 8, 6
local headerW = slot * 6 + titleW + todayW + margin * 2
local minScale = 0.88
local function limitSize(w, h)
	local maxW = tonumber(SELF:GetOption("DisplayW")) or 1920
	local workY = tonumber(SELF:GetOption("WorkY")) or 0
	local workH = tonumber(SELF:GetOption("WorkH")) or 1080
	local skinY = tonumber(SELF:GetOption("SkinY")) or workY
	local maxH = math.min(workH, math.max(380, workY + workH - skinY))
	return math.min(maxW, math.max(math.ceil(headerW * minScale + todayGap), w)), math.min(maxH, math.max(380, h))
end

local function layout()
	local W, H = cfg.W, cfg.H
	local S = math.min(W / 360, H / 540)
	local L = { W = W, H = H, S = S }
	L.pad = R(12 * S)
	L.headerScale = math.max(minScale, math.min(S, 1.15))
	L.hdr = R(44 * L.headerScale)
	L.fs = 10 * S
	L.calTop = L.hdr + R(4 * S)
	local avail = H - L.calTop - L.pad
	L.calH = R(avail * cfg.Ratio)
	L.listTop = L.calTop + L.calH
	L.avail = avail
	L.minList = math.ceil(56 * S)
	local mid = cfg.MidRatio > 0 and R(avail * cfg.MidRatio) or R((avail + L.calH) / 2)
	L.midTop = L.calTop + clamp(mid, L.calH + L.minList, avail - L.minList)
	return L
end

local function drawBg(L)
	local t = th()
	local alpha = settingsOpen and 255 or R(255 * (100 - cfg.BgTrans) / 100)
	so("MeterBg", "Shape", string.format("Rectangle 0,0,%d,%d,%d,%d | Fill Color %s,%d | StrokeWidth 0",
		L.W, L.H, (edit or cfg).Radius, (edit or cfg).Radius, t.bg, alpha))
	so("MeterBg", "Hidden", 0)
end

-- ─────────────────────────────── 메인 화면
local function dayItems(n)
	return byDay[n] or {}
end

local function renderMain()
	local L = layout()
	local t, S, fs, pad = th(), L.S, L.fs * 0.88, L.pad
	local acc = accent()
	local now = os.time()
	drawBg(L)
	hideList(SET)

	-- 헤더
	local hy = L.hdr / 2
	local hs = L.headerScale
	local gap = slot * hs
	local x0 = L.W - margin * hs - gap / 2
	local isz = 15 * hs
	local warnX = x0 - gap * 3
	local isToday = (sel == todayN)
	if isToday then
		hide("MeterTodayBg")
		hide("MeterTToday")
	else
		local bx = R(warnX - gap / 2 - todayGap - todayW * hs)
		local bw, bh, radius = R(todayW * hs), R(26 * hs), R(8 * hs)
		local light = t == THEMES[1]
		so("MeterTodayBg", "Shape", string.format("Rectangle %d,%d,%d,%d,%d,%d | Fill Color %s | StrokeWidth 1 | Stroke Color %s",
			bx, R(hy - bh / 2), bw, bh, radius, radius, light and "224,236,250" or "54,75,101", light and "181,204,232" or "90,118,150"))
		so("MeterTodayBg", "Hidden", 0)
		txt("MeterTToday", { x = bx + bw / 2, y = hy, w = bw, h = bh,
			text = "today", color = light and "43,78,121,255" or "225,239,255,255", size = 10 * hs, bold = true, align = "CenterCenter", bgc = "0,0,0,1" })
	end
	txt("MeterPin", { x = x0, y = hy, w = gap, h = gap, text = pinnedNow and "" or "", color = A(pinnedNow and t.text or acc), size = isz, align = "CenterCenter" })
	so("MeterPin", "ToolTipText", pinnedNow and "바탕화면 고정 해제" or "바탕화면에 고정")
	txt("MeterGear", { x = x0 - gap, y = hy, w = gap, h = gap, text = "", color = A(pinnedNow and t.faint or t.text), size = isz, align = "CenterCenter" })
	so("MeterGear", "MouseActionCursor", pinnedNow and 0 or 1)
	so("MeterGear", "ToolTipText", pinnedNow and "고정을 해제한 뒤 설정을 열 수 있습니다" or "설정")
	txt("MeterRefresh", { x = x0 - gap * 2, y = hy, w = gap, h = gap, text = "", color = A(t.text), size = isz, align = "CenterCenter" })
	if sync.state == "error" then
		txt("MeterWarn", { x = warnX, y = hy, text = "⚠", color = A(t.warn), size = isz, align = "CenterCenter" })
		local failed = {}
		for _,f in ipairs(feeds) do
			if f.enabled==1 and f.state=="error" then
				failed[#failed+1] = safe(f.name) .. " · " .. (f.last and os.date("%m/%d %H:%M",f.last) or "없음")
			end
		end
		so("MeterWarn","ToolTipText","동기화 실패 · 마지막 성공 " .. table.concat(failed,", "))
	else
		hide("MeterWarn")
	end
	local prevX = margin * hs + gap / 2
	local nextX = prevX + gap + titleW * hs
	txt("MeterPrev", { x = prevX, y = hy, text = "◀", color = A(t.dim), size = 12 * hs, align = "CenterCenter" })
	txt("MeterNext", { x = nextX, y = hy, text = "▶", color = A(t.dim), size = 12 * hs, align = "CenterCenter" })
	txt("MeterTitle", { x = (prevX + nextX) / 2, y = hy, text = string.format("%d년 %d월", view.y, view.m), color = A(t.text), size = 12 * hs, align = "CenterCenter", bold = true })
	box("MeterHdrLine", pad, L.hdr, L.W - 2 * pad, 1, A(t.line))

	-- 달력
	local cols = cfg.ShowWeekNum == 1 and 8 or 7
	local off = cols - 7
	local gridX, gridW = pad, L.W - 2 * pad
	local cw = gridW / cols
	local wdH = R(20 * S)
	local ch = (L.calH - wdH - R(4 * S)) / 6
	box("MeterCalHit", pad, L.calTop, gridW, L.calH, "0,0,0,1")
	for i = 0, 6 do
		local w = (cfg.WeekStart + i) % 7
		local c = t.dim
		if cfg.WeekendColors == 1 then
			if w == 0 then c = t.sun elseif w == 6 then c = t.sat end
		end
		txt("MeterWd" .. (i + 1), { x = gridX + (off + i + 0.5) * cw, y = L.calTop + wdH / 2, text = WD[w + 1], color = A(c), size = fs * 0.85, align = "CenterCenter" })
	end
	local f1 = ics.dnum(view.y, view.m, 1)
	local lead = (ics.wdOf(f1) - cfg.WeekStart) % 7
	local start = f1 - lead
	local r = math.min(cw, ch) * 0.34
	if r > fs * 1.3 then r = fs * 1.3 end
	local previewBase = clamp(R(fs * 0.55), 7, 9)
	local previewSize = previewBase + 2
	local lineH = R(previewSize * 2.2)
	local dayW = math.max(2 * r + 6, R(fs * 2.4))
	local previewW = math.floor(cw - dayW - 5)
	local capacity = previewW >= previewBase * 5.4 and math.min(3, math.floor((ch - 4) / lineH)) or 0
	local todayShown, selShown = false, false
	for i = 1, N_CELLS do
		local n = start + i - 1
		cellDate[i] = n
		local row, col = math.floor((i - 1) / 7), (i - 1) % 7
		local left = gridX + (off + col) * cw
		local top = L.calTop + wdH + row * ch
		local items = dayItems(n)
		local count = math.min(#items, capacity)
		local width = capacity > 0 and dayW or cw
		local cx = left + cw - width / 2
		local cy = L.calTop + wdH + row * ch + ch * 0.4
		local f = ics.fromDnum(n)
		local inMonth = (f.month == view.m)
		local dm, mm = "MeterDay" .. i, "MeterMark" .. i
		local visible = inMonth or cfg.DimOtherMonth ~= 0
		local w = ics.wdOf(n)
		local c = t.text
		local isHol = cfg.ShowHolidays == 1 and hol[n]
		if isHol or (cfg.WeekendColors == 1 and w == 0) then c = t.sun
		elseif cfg.WeekendColors == 1 and w == 6 then c = t.sat end
		local cell = "MeterCell" .. i
		if visible then
			box(cell, left + 1, top + 1, cw - 2, ch - 2, A(c, c == t.text and (inMonth and 16 or 8) or (inMonth and 52 or 24)))
		else
			hide(cell)
		end
		for j = 1, 3 do
			local m = "MeterEvent" .. i .. "_" .. j
			if visible and j <= count then
				txt(m, { x = left + 3, y = top + ch / 2 + (j - (count + 1) / 2) * lineH,
					w = previewW, h = lineH - 2, text = safe(items[j].title):gsub("[\r\n]+", " "),
					color = A(t.text, inMonth and 255 or 110), bgc = A(sourceColor(items[j].source.color), inMonth and 65 or 30), size = previewSize, clip = true })
			else
				hide(m)
			end
		end
		if not visible then
			hide(dm) hide(mm)
		else
			local alpha = inMonth and 255 or 90
			local bold = false
			if n == todayN then
				c = t.onAccent alpha = 255 bold = true
				todayShown = true
				so("MeterTodayDot", "Shape", string.format("Ellipse %d,%d,%d,%d | Fill Color %s,%d | StrokeWidth 0", R(cx), R(cy), R(r), R(r), todayColor(), inMonth and 255 or 120))
				so("MeterTodayDot", "Hidden", 0)
			end
			if n == sel and n ~= todayN then
				selShown = true
				so("MeterSelRing", "Shape", string.format("Ellipse %d,%d,%d,%d | Fill Color 0,0,0,1 | StrokeWidth %.1f | Stroke Color %s,255", R(cx), R(cy), R(r), R(r), math.max(1, 1.5 * S), acc))
				so("MeterSelRing", "Hidden", 0)
			end
			txt(dm, { x = cx, y = cy, w = width, h = ch * 0.62, text = tostring(f.day), color = A(c, alpha), size = fs + 1, align = "CenterCenter", bold = bold, bgc = "0,0,0,1" })
			so(dm, "ToolTipText", isHol and safe(isHol) or "")
			local cnt = #items
			if cnt == 0 then
				hide(mm)
			else
				local my = cy + r + fs * 0.45
				local ma = inMonth and 255 or 90
				if cfg.MarkMode == 1 then
					txt(mm, { x = cx, y = my, text = tostring(cnt), color = A(t.dim, ma), size = fs * 0.75, align = "CenterCenter" })
				elseif cfg.MarkMode == 2 and count == 0 then
					txt(mm, { x = cx - cw / 2 + 2, y = my, w = cw - 4, h = fs * 1.4, text = safe(items[1].title), color = A(t.dim, ma), size = fs * 0.7, align = "LeftCenter", clip = true })
				else
					txt(mm, { x = cx, y = my, text = "•", color = A(sourceColor(items[1].source.color), ma), size = fs * 0.9, align = "CenterCenter" })
				end
			end
		end
	end
	if not todayShown then hide("MeterTodayDot") end
	if not selShown then hide("MeterSelRing") end
	for rI = 1, 6 do
		local m = "MeterWk" .. rI
		if cfg.ShowWeekNum == 1 then
			local base = start + (rI - 1) * 7
			local thu = base
			for k = 0, 6 do if ics.wdOf(base + k) == 4 then thu = base + k end end
			local wk = math.floor((ics.fromDnum(thu).yday - 1) / 7) + 1
			txt(m, { x = gridX + 0.5 * cw, y = L.calTop + wdH + (rI - 1) * ch + ch * 0.4, text = tostring(wk), color = A(t.faint), size = fs * 0.75, align = "CenterCenter" })
		else
			hide(m)
		end
	end

	-- 구분선 / 비율 조절
	local function divider(line, grip, y)
		local right = line .. "Right"
		if pinnedNow then
			box(line, pad, y, L.W - 2 * pad, 1, A(t.line))
			hide(right) hide(grip)
		else
			local half = R(L.W / 2 - 30 * S) - pad
			box(line, pad, y, half, 1, A(t.line))
			box(right, L.W - pad - half, y, half, 1, A(t.line))
			txt(grip, { x = L.W / 2, y = y, w = 60 * S, h = 12 * S, text = "⇕", color = A(t.dim), size = fs * 0.8, align = "CenterCenter", bgc = "0,0,0,1" })
		end
	end
	divider("MeterSplit", "MeterSplitGrip", L.listTop)
	divider("MeterMidLine", "MeterMidGrip", L.midTop)

	local tH, uH = L.midTop - L.listTop, L.H - L.pad - L.midTop
	local rowH = R(19 * S)
	local function scrollbar(which, y, visible, total)
		local state = scroll[which]
		local hit = "Meter" .. which .. "ScrollHit"
		local track, thumb = "Meter" .. which .. "Track", "Meter" .. which .. "Thumb"
		state.max = math.max(0, total - visible)
		state.pos = clamp(state.pos, 0, state.max)
		if state.max == 0 or visible == 0 then
			hide(track) hide(thumb) hide(hit)
			return
		end
		local h = visible * rowH
		local size = math.max(R(h * visible / total), R(9 * S))
		local w = math.max(5, R(6 * S))
		local x = L.W - R((pad + w) / 2)
		state.travel = h - size
		box(track, x, y, w, h, A(t.dim, 45))
		box(hit, L.W - pad, y, pad, h, "0,0,0,1")
		box(thumb, x, y + state.travel * state.pos / state.max, w, size, A(t.dim, 210))
	end
	local function section(top, secH)
		local y0 = top + R(31 * S)
		local nrows = math.floor((top + secH - y0 - 2) / rowH)
		return clamp(nrows, 0, N_ROWS), y0
	end
	-- 오늘 / 선택한 날짜
	local listFs = L.fs * 0.75
	local tTop = L.listTop
	box("MeterTHit", pad, tTop + 1, L.W - 2 * pad, tH - 1, "0,0,0,1")
	local ttl = isToday and ("📅 오늘 · " .. fmtDate(sel)) or ("📅 " .. fmtDate(sel) .. " 일정")
	txt("MeterTTitle", { x = pad, y = tTop + R(15 * S), text = ttl, color = A(t.text), size = listFs * 0.95, align = "LeftCenter", bold = true })
	local right = L.W-pad
	local iconScale = math.max(0.8, S)
	for j=2,1,-1 do
		local kind = services[j]
		local m = j==1 and "MeterTOpen" or "MeterGoogle"
		if sync.services[kind] then
			so(m,"X",R(right-24*iconScale))
			so(m,"Y",R(tTop+15*S-10*iconScale))
			so(m,"IconScale",string.format("Scale %.3f,%.3f,0,0",iconScale,iconScale))
			so(m,"Hidden",0)
			right = right-32*iconScale
		else hide(m) end
	end
	box("MeterTLine", pad, tTop + R(27 * S), L.W - 2 * pad, 1, A(t.line))
	local nT, y0T = section(tTop, tH)
	local list = {}
	local ds = ics.dayStart(sel)
	for _, it in ipairs(dayItems(sel)) do
		local past = it.e <= now and it.e > it.s or (it.e == it.s and it.s < now)
		if not (past and cfg.PastMode == 0) then list[#list + 1] = { it = it, past = past } end
	end
	local tw = (cfg.ShowEndTime == 1 and 84 or 44) * S
	if cfg.TimeFormat == 1 then tw = tw + 26 * S end
	scrollbar("T", y0T, nT, #list)
	for i = 1, N_ROWS do
		local tm, tx = "MeterTTime" .. i, "MeterTText" .. i
		local idx = scroll.T.pos + i
		local y = y0T + (i - 1) * rowH + rowH / 2
		rowsT[i] = nil
		if i > nT then
			hide(tm) hide(tx)
		elseif sync.active == 0 and next(byDay) == nil and i == 1 then
			hide(tm)
			txt(tx, { x = pad, y = y, w = L.W - 2 * pad, h = rowH, text = "⚙ 설정에서 캘린더를 활성화해 주세요", color = A(t.dim), size = listFs * 0.9, fitText = true, bgc = "0,0,0,1" })
		elseif #list == 0 and i == 1 then
			hide(tm)
			local msg = (sync.state == "error" and not sync.last) and "일정을 불러오지 못했습니다" or "일정 없음"
			txt(tx, { x = pad, y = y, w = L.W - 2 * pad, h = rowH, text = msg, color = A(t.faint), size = listFs * 0.9, fitText = true, bgc = "0,0,0,1" })
		elseif list[idx] then
			local e = list[idx]
			local it = e.it
			local ts
			if it.allDay then ts = "종일"
			elseif it.s < ds then ts = "계속"
			else ts = fmtTime(it.s) .. (cfg.ShowEndTime == 1 and ("~" .. fmtTime(it.e)) or "") end
			local title = "● " .. it.source.name .. " · " .. it.title
			if cfg.ShowLocation == 1 and it.loc ~= "" then title = title .. "  @ " .. it.loc end
			local c, tc = t.text, t.dim
			if e.past and cfg.PastMode == 1 then c, tc = t.faint, t.faint
			elseif cfg.HighlightOngoing == 1 and not it.allDay and it.s <= now and now < it.e then c, tc = acc, acc
			elseif cfg.SoonMin > 0 and not it.allDay and it.s > now and it.s - now <= cfg.SoonMin * 60 then c, tc = t.warn, t.warn end
			txt(tm, { x = pad, y = y, w = tw, h = rowH, text = ts, color = A(tc), size = listFs * 0.9, clip = true, bgc = "0,0,0,1" })
			txt(tx, { x = pad + tw + R(6 * S), y = y, w = L.W - 2 * pad - tw - R(6 * S), h = rowH, text = safe(title), color = A(c==t.text and sourceColor(it.source.color) or c), size = listFs * 0.9, fitText = true, bgc = "0,0,0,1" })
			rowsT[i] = {day=sel,service=it.source.service}
		else
			hide(tm) hide(tx)
		end
	end

	-- 다가오는 일정
	local uTop = L.midTop
	box("MeterUHit", pad, uTop + 1, L.W - 2 * pad, uH - 1, "0,0,0,1")
	txt("MeterUTitle", { x = pad, y = uTop + R(15 * S), text = "🔜 다가오는 일정", color = A(t.text), size = listFs * 0.95, align = "LeftCenter", bold = true })
	if cfg.ShowLastSync == 1 and sync.last then
		txt("MeterUSync", { x = L.W - pad, y = uTop + R(15 * S), text = "동기화 " .. os.date("%H:%M", sync.last), color = A(t.faint), size = listFs * 0.75, align = "RightCenter" })
	else
		hide("MeterUSync")
	end
	box("MeterULine", pad, uTop + R(27 * S), L.W - 2 * pad, 1, A(t.line))
	local nU, y0U = section(uTop, uH)
	local ul = {}
	for n = todayN + 1, todayN + cfg.UpcomingDays do
		for _, it in ipairs(dayItems(n)) do
			if ics.dnumT(it.s) == n and (cfg.ShowAllDayUpcoming == 1 or not it.allDay) then ul[#ul + 1] = it end
		end
	end
	local dw = (cfg.DateFormat == 1 and 42 or 68) * S
	local uw = (cfg.TimeFormat == 1 and 70 or 40) * S
	scrollbar("U", y0U, nU, #ul)
	for i = 1, N_ROWS do
		local md, mt, mx = "MeterUDate" .. i, "MeterUTime" .. i, "MeterUText" .. i
		local idx = scroll.U.pos + i
		local y = y0U + (i - 1) * rowH + rowH / 2
		rowsU[i] = nil
		if i > nU then
			hide(md) hide(mt) hide(mx)
		elseif #ul == 0 and i == 1 then
			hide(md) hide(mt)
			if sync.active == 0 then hide(mx)
			else txt(mx, { x = pad, y = y, w = L.W - 2 * pad, h = rowH, text = "예정된 일정 없음", color = A(t.faint), size = listFs * 0.9, fitText = true, bgc = "0,0,0,1" }) end
		elseif ul[idx] then
			local it = ul[idx]
			local n = ics.dnumT(it.s)
			local diff = n - todayN
			local ds2
			if cfg.DateFormat == 1 then ds2 = "D-" .. diff
			elseif cfg.DateFormat == 2 and diff == 1 then ds2 = "내일"
			elseif cfg.DateFormat == 2 and diff == 2 then ds2 = "모레"
			else ds2 = fmtDate(n) end
			local ts = it.allDay and "종일" or fmtTime(it.s)
			local title = "● " .. it.source.name .. " · " .. it.title
			if cfg.ShowLocation == 1 and it.loc ~= "" then title = title .. "  @ " .. it.loc end
			local c = t.text
			if cfg.SoonMin > 0 and not it.allDay and it.s > now and it.s - now <= cfg.SoonMin * 60 then c = t.warn end
			txt(md, { x = pad, y = y, w = dw, h = rowH, text = ds2, color = A(t.dim), size = listFs * 0.9, clip = true, bgc = "0,0,0,1" })
			txt(mt, { x = pad + dw, y = y, w = uw, h = rowH, text = ts, color = A(t.dim), size = listFs * 0.9, clip = true, bgc = "0,0,0,1" })
			txt(mx, { x = pad + dw + uw + R(4 * S), y = y, w = L.W - 2 * pad - dw - uw - R(4 * S), h = rowH, text = safe(title), color = A(c==t.text and sourceColor(it.source.color) or c), size = listFs * 0.9, fitText = true, bgc = "0,0,0,1" })
			rowsU[i] = {day=n,service=it.source.service}
		else
			hide(md) hide(mt) hide(mx)
		end
	end

	-- 크기 조절 핸들
	if not pinnedNow then
		local half = R(9 * S)
		txt("MeterResize", { x = L.W - half, y = L.H - half, w = 2 * half, h = 2 * half, text = "◢", color = A(t.faint), size = fs * 0.9, align = "CenterCenter", bgc = "0,0,0,1" })
	else
		hide("MeterResize")
	end
end

-- ─────────────────────────────── 설정 화면
local function lab(map) return function(v) return map[v] or tostring(v) end end
local function unit(u) return function(v) return v .. u end end

local dropdown, slider
local BASIC = {
	{ h = "연결" },
	{ l = "캘린더 관리", t = "ics" },
	{ k = "RefreshMin", l = "새로고침 주기", t = "select", o = { 5, 15, 30, 60 }, f = unit("분") },
	{ h = "달력 · 일정" },
	{ k = "WeekStart", l = "주 시작 요일", t = "select", o = { 1, 0 }, f = lab({ [0] = "일요일", [1] = "월요일" }) },
	{ k = "ShowHolidays", l = "공휴일 표시", t = "toggle" },
	{ k = "PastMode", l = "지난 일정", t = "select", o = { 0, 1, 2 }, f = lab({ [0] = "숨김", "흐리게", "그대로" }) },
	{ k = "UpcomingDays", l = "다가오는 일정 범위", t = "select", o = { 7, 14, 30 }, f = unit("일") },
	{ h = "표시" },
	{ k = "Theme", l = "테마", t = "select", o = { 0, 1, 2 }, f = lab({ [0] = "다크 모드", "화이트 모드", "자동 모드" }) },
	{ k = "BgTrans", l = "배경 투명도", t = "slider", max = 70, u = "%" },
	{ k = "SizePreset", l = "크기", t = "select", o = { 0, 1, 2 }, f = lab({ [0] = "작게", "보통", "크게", "사용자 지정" }) },
	{ k = "StartPinned", l = "시작 시 고정 유지", t = "toggle" },
}
local function colorLab(v) return "■ " .. COLORS[v + 1][1] end
local ADV = {
	{ h = "연결" },
	{ k = "OutlookMode", l = "Outlook 열기", t = "select", o = { 0, 1, 2, 3 }, f = lab({ [0] = "자동", "새 Outlook", "클래식", "웹" }) },
	{ k = "TitleClickOpen", l = "일정 클릭 시 캘린더 열기", t = "toggle" },
	{ k = "ShowLastSync", l = "마지막 동기화 시각 표시", t = "toggle" },
	{ h = "달력" },
	{ k = "WeekendColors", l = "토·일 색상 표시", t = "toggle" },
	{ k = "MarkMode", l = "일정 표시 방식", t = "select", o = { 0, 1, 2 }, f = lab({ [0] = "점", "개수", "제목" }) },
	{ k = "DimOtherMonth", l = "지난달·다음달 날짜 흐리게", t = "toggle" },
	{ k = "ShowWeekNum", l = "주차 번호 표시", t = "toggle" },
	{ k = "TodayColor", l = "오늘 강조 색상", t = "select", o = { 0, 1, 2, 3, 4 }, f = colorLab, color = true },
	{ h = "오늘 일정" },
	{ k = "HighlightOngoing", l = "진행 중 일정 강조", t = "toggle" },
	{ k = "TimeFormat", l = "시간 형식", t = "select", o = { 0, 1 }, f = lab({ [0] = "24시간", "오전·오후" }) },
	{ k = "ShowEndTime", l = "종료 시간 표시", t = "toggle" },
	{ k = "ShowLocation", l = "장소 표시", t = "toggle" },
	{ k = "SoonMin", l = "시작 전 강조", t = "select", o = { 0, 5, 10, 15, 30 }, f = function(v) return v == 0 and "끄기" or (v .. "분 전") end },
	{ h = "다가오는 일정" },
	{ k = "DateFormat", l = "날짜 형식", t = "select", o = { 0, 1, 2 }, f = lab({ [0] = "12/30 (수)", "D-7", "내일·모레" }) },
	{ k = "ShowAllDayUpcoming", l = "종일 일정 표시", t = "toggle" },
	{ h = "디자인" },
	{ k = "Font", l = "글꼴", t = "select", o = { 0, 1, 2, 3 }, f = function(v) return FONTS[v + 1][2] end },
	{ k = "Accent", l = "강조 색상", t = "select", o = { 0, 1, 2, 3, 4 }, f = colorLab, color = true },
	{ k = "Radius", l = "모서리 둥글기", t = "slider", max = 16, u = "px" },
	{ h = "동작" },
	{ k = "RememberPos", l = "위치 기억", t = "toggle" },
	{ k = "HoverOnly", l = "마우스 올렸을 때만 진하게", t = "toggle" },
	{ h = "기타" },
	{ a = "export", l = "설정 내보내기", t = "action" },
	{ a = "import", l = "설정 가져오기", t = "action" },
	{ a = "reset", l = "설정 초기화", t = "action" },
}

local function settingsItems()
	if page == "basic" then return BASIC end
	if page == "adv" then return ADV end
	if page == "feed" then
		return {
			{l="이름",key="name",v=row.name=="" and "입력 ›" or safe(row.name),c=sourceColor(row.color)},
			{l="ICS 링크",key="url",v=row.url=="" and "입력 ›" or "••••  변경 ›"},
			{l="서비스",k="service",t="select",o=services,f=tostring},
			{l="표시 색상",k="color",t="select",o={0,1,2,3,4},f=colorLab,color=true},
			{l="사용",k="enabled",t="toggle"},
			{l="목록에 반영",key="done",v="완료  ›",c=accent()},
			{l=row.index and "구독 삭제" or "행 추가 취소",key="remove",v=actMsg.remove or (row.index and "삭제" or "취소"),c=th().warn},
			{h=actMsg.error or "저장 시 모든 변경 사항 적용"},
		}
	end
	local items = {{h="사용   이름",right="서비스    상태 · 편집"}}
	local liveById = {}
	for _,live in ipairs(feeds) do liveById[live.id] = live end
	for n,f in ipairs(draft) do
		local status = "대기"
		local live = liveById[f.id]
		if live and live.url == f.url then
			status = live.state=="error" and "실패" or live.last and os.date("%H:%M",live.last) or "대기"
		end
		items[#items+1] = {index=n,l=(f.enabled==1 and "☑   " or "☐   ") .. safe(f.name),
			v=f.service .. "   " .. (f.enabled==1 and status or "꺼짐") .. "  ›",c=sourceColor(f.color)}
	end
	items[#items+1] = {l="＋ 행 추가",v="›",key="add",c=accent()}
	return items
end
function CommitRow()
	local url = normalize(row.url)
	if not url then actMsg.error = "유효한 HTTPS 주소를 입력하세요" Redraw() return false end
	for n,f in ipairs(draft) do
		if n ~= row.index and f.url == url then actMsg.error = "이미 등록한 링크입니다" Redraw() return false end
	end
	row.url = url
	if row.name == "" then row.name = row.service end
	if not row.id then row.id,nextId = nextId,nextId+1 end
	local n = row.index or #draft+1
	row.index = nil
	draft[n] = row
	TitleClick()
	return true
end
local function valueOf(it)
	local t = th()
	local value = (row or edit)[it.k]
	if it.v then return it.v,it.c or t.text end
	if it.t == "ics" then
		local active = 0
		for _,f in ipairs(draft) do active = active+f.enabled end
		return string.format("활성 %d / %d  ›",active,#draft),accent()
	elseif it.t == "toggle" then
		if value == 1 then return "켬   ●", t.onAccent end
		return "●   끔", t.dim
	elseif it.t == "select" then
		return it.f(value) .. "   ▾", it.color and sourceColor(value) or t.text
	elseif it.t == "slider" then
		return value .. it.u, t.text
	elseif it.t == "action" then
		local labels = {export="내보내기", import="가져오기", reset="초기화"}
		return actMsg[it.a] or labels[it.a], it.a=="reset" and t.warn or t.text
	end
	return "",t.text
end

function PickSetting(n)
	if not dropdown then return end
	local it = dropdown.item
	local target = row or edit
	if it.o[n] ~= nil then target[it.k] = it.o[n] end
	dropdown = nil
	Redraw()
end

local function controlWidth(L)
	return R(108*L.S) + R(44*L.S) + math.max(4,R(5*L.S))
end

local function drawChoices(L, rowH, bottom)
	local t, S = th(), L.S
	local it = dropdown and dropdown.item
	if it then
		local w = controlWidth(L)
		local x = L.W-L.pad-w
		local y = R(slotY[dropdown.slot]+rowH/2)
		local h = #it.o*rowH
		if y+h > bottom then y = y-h-rowH end
		box("MeterSDismiss",0,0,L.W,L.H,"0,0,0,1")
		box("MeterSPanel",x-1,y-1,w+2,h+2,A(t.faint))
		for n,v in ipairs(it.o) do
			local selected = (row or edit)[it.k]==v
			local color = it.color and sourceColor(v) or t.text
			txt("MeterSChoice"..n,{x=x+w/2,y=y+(n-0.5)*rowH,w=w,h=rowH,
				text=(selected and "✓  " or "")..it.f(v),size=L.fs*0.92,bold=selected,
				color=A(color),bgc=A(selected and t.line or t.input),align="CenterCenter"})
		end
	else
		hide("MeterSDismiss") hide("MeterSPanel")
	end
	for n=it and #it.o+1 or 1,5 do hide("MeterSChoice"..n) end
end

local function drawSlider(it,L,y,rowH)
	local S = L.S
	local r = math.max(4,R(5*S))
	local x = L.W-L.pad-controlWidth(L)+r
	local width = L.W-L.pad-R(44*S)-x
	local pos = R(width*edit[it.k]/it.max)
	slider = {item=it,x=x,width=width}
	box("MeterSTrack",x,y-R(2*S),width,R(4*S),A(th().line))
	if pos>0 then box("MeterSFill",x,y-R(2*S),pos,R(4*S),A(accent()))
	else hide("MeterSFill") end
	so("MeterSKnob","X",x+pos-r)
	so("MeterSKnob","Y",R(y)-r)
	so("MeterSKnob","Shape",string.format("Ellipse %d,%d,%d,%d | Fill Color %s | StrokeWidth 0",r,r,r,r,accent()))
	so("MeterSKnob","Hidden",0)
	box("MeterSSlideHit",x-r,y-rowH/2,width+2*r,rowH,"0,0,0,1")
end

local function renderSettings()
	local L = layout()
	local t, S, fs, pad = th(), L.S, L.fs, L.pad
	local acc = accent()
	drawBg(L)
	hideList(MAIN)
	local hy = L.hdr / 2
	txt("MeterSTitle", { x = pad, y = hy, text = ({basic="⚙ 설정",adv="‹ 고급 설정",feeds="‹ 캘린더 관리",feed="‹ 구독 편집"})[page], color = A(t.text), size = fs * 1.1, bold = true, bgc = "0,0,0,1" })
	txt("MeterSClose", { x = L.W - pad, y = hy, text = "✕", color = A(t.dim), size = fs * 1.1, align = "RightCenter", bgc = "0,0,0,1", padding = "6,0,0,0" })
	box("MeterSHdrLine", pad, L.hdr, L.W - 2 * pad, 1, A(t.line))
	local fh = R(42 * S)
	local top = L.hdr + R(6 * S)
	local bottom = L.H - fh - R(4 * S)
	box("MeterSHit", pad, top, L.W - 2 * pad, bottom - top, "0,0,0,1")
	local rowH = R(29 * S)
	local fieldW = controlWidth(L)
	local labelW = L.W-2*pad-fieldW-R(12*S)
	slider = nil
	local items = settingsItems()
	local visible = clamp(math.floor((bottom - top) / rowH), 1, N_SET)
	setScroll = clamp(setScroll, 0, math.max(0, #items - visible))
	for i = 1, N_SET do
		local lm, vm = "MeterSL" .. i, "MeterSV" .. i
		local idx = setScroll + i
		local it = items[idx]
		slotItem[i] = nil
		if i <= visible and it then
			local y = top + (i - 1) * rowH + rowH / 2
			slotItem[i] = idx
			slotY[i] = y
			if it.h then
				txt(lm, { x = pad, y = y + R(3 * S), text = it.h, bgc="0,0,0,1", color = A(acc), size = fs * 0.8, bold = true })
				if it.right then
					txt(vm,{x=L.W-pad,y=y,w=fieldW,h=rowH,text=it.right,bgc="0,0,0,1",padding="0,0,0,0",color=A(acc),size=fs*0.8,align="RightCenter",bold=true})
				else hide(vm) end
			else
				local toggle = it.t=="toggle"
				local fill = toggle and ((row or edit)[it.k]==1 and acc or t.line) or t.input
				local plain = it.index or it.t=="slider" or it.key=="add"
				txt(lm,{x=pad+R(4*S),y=y,text=it.l,color=A(it.index and it.c or t.text),
					w=labelW,h=rowH,size=fs*0.92,fitText=true,bgc="0,0,0,1"})
				local v,c = valueOf(it)
				local w = it.t=="slider" and R(38*S) or fieldW
				txt(vm,{x=L.W-pad-(plain and 0 or w/2),y=y,text=v,w=w,h=R(23*S),
					color=A(c),size=fs*0.91,align=plain and "RightCenter" or "CenterCenter",
					clip=true,bgc=plain and "0,0,0,1" or A(fill),padding="0,0,0,0"})
				if it.t=="slider" then drawSlider(it,L,y,rowH) end
			end
		else
			hide(lm) hide(vm)
		end
	end
	if not slider then
		hide("MeterSTrack") hide("MeterSFill") hide("MeterSKnob") hide("MeterSSlideHit")
	end
	drawChoices(L,rowH,bottom)
	box("MeterSFootLine", pad, L.H - fh, L.W - 2 * pad, 1, A(t.line))
	local fy = L.H - fh / 2
	local bp = string.format("%d,%d,%d,%d", R(10 * S), R(4 * S), R(10 * S), R(4 * S))
	txt("MeterSCancel", { x = L.W - pad, y = fy, text = "취소", color = A(t.text), size = fs * 0.92, align = "RightCenter", bgc = A(t.line), padding = bp })
	txt("MeterSSave", { x = L.W - pad - R(58 * S), y = fy, text = actMsg.error=="저장 실패" and "저장 실패" or "저장", color = A(t.onAccent), size = fs * 0.92, align = "RightCenter", bgc = A(acc), padding = bp, bold = true })
	if page == "basic" then
		txt("MeterSAdv", { x = pad, y = fy, text = "고급 설정 ›", color = A(acc), size = fs * 0.92, bgc = "0,0,0,1", padding = "0,4,8,4" })
	else
		hide("MeterSAdv")
	end
end

-- ─────────────────────────────── 그리기 / 적용
function Redraw()
	if not ready then return end
	if settingsOpen then renderSettings() else renderMain() end
	local count = 0
	for _ in pairs(dirty) do count = count+1 end
	if count > 24 then
		SKIN:Bang("!UpdateMeter", "*")
	else
		for m in pairs(dirty) do SKIN:Bang("!UpdateMeter",m) end
	end
	dirty = {}
	SKIN:Bang("!Redraw")
end

local function setPin(p)
	pinnedNow = p
	if p then
		SKIN:Bang("!ZPos", "-2")
		SKIN:Bang("!Draggable", "0")
	else
		SKIN:Bang("!ZPos", "0")
		SKIN:Bang("!Draggable", "1")
	end
	SKIN:Bang("!KeepOnScreen", "1")
end

local pending, current, nextSync = {}, nil, 0
local function cachePath(f)
	return RES .. "Cache\\feed-" .. f.id .. ".ics"
end
local function restoreFeeds()
	for _,f in ipairs(feeds) do
		local raw = readFile(cachePath(f)) or ""
		local stamp, body = raw:match("^(%d+)\n(.*)$")
		if body and tonumber(stamp) <= os.time() and body:find("END:VCALENDAR",1,true) then
			local ok,map = pcall(ics.buildFrom,body,todayN)
			if ok then f.map,f.last,f.state = map,tonumber(stamp),"cached" end
		end
	end
	mergeFeeds()
end

-- WebParser 하나를 순차 재사용. 설정 변경 중에도 진행 중인 요청의 콜백까지 대기.
local function startNext()
	if current or #pending == 0 then return end
	current = table.remove(pending)
	SKIN:Bang("!SetOption","MeasureIcs","URL",current.url)
	SKIN:Bang("!EnableMeasure","MeasureIcs")
	SKIN:Bang("!WebParser:Refetch","MeasureIcs")
	SKIN:Bang("!UpdateMeasure","MeasureIcs")
end
local function schedule()
	pending = {}
	for i=#feeds,1,-1 do
		local f = feeds[i]
		if f.enabled == 1 and f ~= current then pending[#pending+1] = f end
	end
	nextSync = os.time()+cfg.RefreshMin*60
	startNext()
end
local function applyWeb(force)
	if force then schedule() end
	if cfg.ShowHolidays == 1 then
		SKIN:Bang("!SetOption", "MeasureHoliday", "URL", HOLIDAY_URL)
		SKIN:Bang("!EnableMeasure", "MeasureHoliday")
		if force then SKIN:Bang("!CommandMeasure", "MeasureHoliday", "Update") end
	else
		SKIN:Bang("!DisableMeasure", "MeasureHoliday")
	end
end

local function applyOpacity()
	local dim = not settingsOpen and cfg.HoverOnly == 1 and not hovered
	SKIN:Bang("!SetTransparency", dim and "110" or "255")
end

local function applyLook()
	cache = {}
	SKIN:Bang("!SetVariable", "FontFace", FONTS[cfg.Font + 1][1])
	SKIN:Bang("!SetOption", "MeasureInput", "FontFace", FONTS[cfg.Font + 1][1])
	applyOpacity()
end

-- ─────────────────────────────── Rainmeter 진입점
local function buildMeterLists()
	MAIN = { "MeterPrev", "MeterTitle", "MeterNext", "MeterWarn", "MeterRefresh", "MeterGear", "MeterPin", "MeterHdrLine",
		"MeterTodayDot", "MeterSelRing", "MeterCalHit", "MeterSplit", "MeterSplitRight", "MeterSplitGrip", "MeterMidLine", "MeterMidLineRight", "MeterMidGrip",
		"MeterTHit", "MeterTTitle", "MeterTodayBg", "MeterTToday", "MeterTOpen", "MeterGoogle", "MeterTLine",
		"MeterTTrack", "MeterTThumb", "MeterTScrollHit", "MeterUScrollHit", "MeterUTrack", "MeterUThumb",
		"MeterUHit", "MeterUTitle", "MeterUSync", "MeterULine", "MeterResize" }
	for i = 1, 7 do MAIN[#MAIN + 1] = "MeterWd" .. i end
	for i = 1, 6 do MAIN[#MAIN + 1] = "MeterWk" .. i end
	for i = 1, N_CELLS do
		MAIN[#MAIN + 1] = "MeterCell" .. i
		MAIN[#MAIN + 1] = "MeterDay" .. i
		MAIN[#MAIN + 1] = "MeterMark" .. i
		for j = 1, 3 do MAIN[#MAIN + 1] = "MeterEvent" .. i .. "_" .. j end
	end
	for i = 1, N_ROWS do
		for _, p in ipairs({ "MeterTTime", "MeterTText", "MeterUDate", "MeterUTime", "MeterUText" }) do MAIN[#MAIN + 1] = p .. i end
	end
	SET = { "MeterSTitle", "MeterSClose", "MeterSHdrLine", "MeterSHit", "MeterSFootLine", "MeterSAdv", "MeterSSave", "MeterSCancel" }
	for _,name in ipairs({"MeterSTrack","MeterSFill","MeterSKnob","MeterSSlideHit","MeterSDismiss","MeterSPanel"}) do
		SET[#SET+1] = name
	end
	for n=1,5 do SET[#SET+1] = "MeterSChoice"..n end
	for i = 1, N_SET do SET[#SET + 1] = "MeterSL" .. i SET[#SET + 1] = "MeterSV" .. i end
end

function Initialize()

	RES = SKIN:GetVariable("@")
	ics = dofile(RES .. "Scripts\\Ics.lua")
	ics.loadZones(readFile(RES .. "Scripts\\Zones.txt") or "")
	buildMeterLists()
	loadCfg()
	local now = os.date("*t")
	todayN = ics.dnum(now.year, now.month, now.day)
	view.y, view.m = now.year, now.month
	sel = todayN
	restoreFeeds()
	local h = readFile(RES .. "Cache\\holidays.ics")
	if h and h:find("BEGIN:VCALENDAR", 1, true) then pcall(buildHol, h) end

end

local function startup()
	cfg.W, cfg.H = limitSize(cfg.W, cfg.H)
	ready = true
	applyLook()
	if cfg.StartPinned == 1 then setPin(cfg.Pinned == 1) else setPin(false) end
	if cfg.RememberPos == 0 then SKIN:Bang("!Move", "80", "80") end
	applyWeb(true)
	Redraw()
end

function Update()
	local mode = SKIN:GetMeasure("MeasureAppTheme"):GetValue() == 1 and 1 or 0
	if mode ~= systemTheme then
		systemTheme = mode
		if ready and (edit or cfg).Theme == 2 then Redraw() end
	end
	if not ready then startup() return 0 end
	ReadInput()
	if not current and #pending == 0 and os.time() >= nextSync then schedule() else startNext() end
	if dragKind then return 0 end
	local w, h = limitSize(cfg.W, cfg.H)
	if w ~= cfg.W or h ~= cfg.H then
		cfg.W, cfg.H = w, h
		Redraw()
	end
	tick = tick + 1
	local now = os.date("*t")
	local n = ics.dnum(now.year, now.month, now.day)
	if n ~= todayN then
		local wasToday = (sel == todayN)
		todayN = n
		if wasToday then sel = n view.y, view.m = now.year, now.month end
		Redraw()
	elseif tick % 30 == 0 and not settingsOpen then
		Redraw()
	end
	return 0
end

-- WebParser 콜백
local function finishFeed(data)
	local f = current
	if not f then return end
	current = nil
	SKIN:Bang("!DisableMeasure","MeasureIcs")
	if f.retired then return end
	local ok,map
	if data and data:find("BEGIN:VCALENDAR",1,true) and data:find("END:VCALENDAR",1,true) then
		ok,map = pcall(ics.buildFrom,data,todayN)
	end
	if ok then
		f.map,f.last,f.state = map,os.time(),"ok"
		if not writeFile(cachePath(f), f.last .. "\n" .. data) then f.state = "error" end
	else
		f.state = "error"
	end
	mergeFeeds()
	Redraw()
end
function OnIcsDone()
	local m = SKIN:GetMeasure("MeasureIcs")
	finishFeed(m and m:GetStringValue())
end
function OnIcsError() finishFeed(nil) end
function OnHolidayDone()
	local m = SKIN:GetMeasure("MeasureHoliday")
	local data = readFile(m and m:GetStringValue() or "")
	if data and data:find("BEGIN:VCALENDAR", 1, true) then
		if pcall(buildHol, data) then writeFile(RES .. "Cache\\holidays.ics", data) end
		Redraw()
	end
end

-- 메인 화면 동작
function NavMonth(d)
	if settingsOpen then return end
	view.m = view.m + d
	while view.m < 1 do view.m = view.m + 12 view.y = view.y - 1 end
	while view.m > 12 do view.m = view.m - 12 view.y = view.y + 1 end
	if view.y < 1601 then view.y,view.m = 1601,1 end
	if view.y > 2999 then view.y,view.m = 2999,12 end
	Redraw()
end
function GoToday()
	local now = os.date("*t")
	view.y, view.m = now.year, now.month
	sel = todayN
	scroll.T.pos = 0
	Redraw()
end
function ClickDay(i)
	local n = cellDate[i]
	if not n then return end
	local f = ics.fromDnum(n)
	if f.month ~= view.m or f.year ~= view.y then view.y, view.m = f.year, f.month end
	sel = n
	scroll.T.pos = 0
	Redraw()
end
local function openOutlook(n)
	local f = ics.fromDnum(n)
	local date = string.format("%d/%d/%d", f.year, f.month, f.day)
	SKIN:Bang('["powershell.exe" -NoProfile -NonInteractive -WindowStyle Hidden -File "' .. RES .. 'Scripts\\OpenOutlook.ps1" ' .. cfg.OutlookMode .. ' ' .. date .. ']')
end
local function openCalendar(kind,n)
	if kind == "Google" then
		local f = ics.fromDnum(n)
		SKIN:Bang(string.format('["https://calendar.google.com/calendar/u/0/r/day/%d/%d/%d"]',f.year,f.month,f.day))
	else openOutlook(n) end
end
function OpenOutlookSel() openCalendar("Outlook",sel) end
function OpenGoogleSel() openCalendar("Google",sel) end
function ClickRow(which,i)
	if cfg.TitleClickOpen ~= 1 then return end
	local item = (which=="T" and rowsT or rowsU)[i]
	if item then openCalendar(item.service,item.day) end
end
function ScrollList(which, d)
	local state = scroll[which]
	local pos = clamp(state.pos+d,0,state.max)
	if pos==state.pos then return end
	state.pos = pos
	Redraw()
end
function RefreshNow()
	applyWeb(true)
end
function TogglePin()
	cfg.Pinned = pinnedNow and 0 or 1
	if edit then edit.Pinned = cfg.Pinned end
	writeSettings(cfg)
	setPin(cfg.Pinned == 1)
	Redraw()
end
function Hover(h)
	hovered = h == 1
	if not settingsOpen and cfg.HoverOnly == 1 then applyOpacity() end
end

-- 드래그 시작 위치를 기준으로 계산해 크기 제한을 지나도 손잡이가 밀리지 않게 한다.
function StartScroll(which, my)
	local state = scroll[which]
	local thumb = SKIN:GetMeter("Meter" .. which .. "Thumb")
	local track = SKIN:GetMeter("Meter" .. which .. "Track")
	local offset = thumb:GetY(true) - track:GetY(true)
	if my < offset or my >= offset + thumb:GetH() then
		ScrollList(which, R((my - thumb:GetH() / 2) * state.max / state.travel) - state.pos)
	end
	dragKind, dragY, dragRatio = which, track:GetY(true) + my, state.pos
end
function StartDrag(kind, mx, my)
	if pinnedNow or settingsOpen then return end
	local grip = SKIN:GetMeter(kind == "resize" and "MeterResize" or kind == "mid" and "MeterMidGrip" or "MeterSplitGrip")
	dragX, dragY = grip:GetX(true) + mx, grip:GetY(true) + my
	dragKind = kind
	dragW, dragH = cfg.W, cfg.H
	local L = layout()
	dragRatio = (kind == "mid" and L.midTop - L.calTop or L.calH) / L.avail
	SKIN:Bang("!KeepOnScreen", "0")
end
function StartSettingSlider(mx)
	if not slider or dropdown then return end
	dragKind = "setting"
	MoveDrag(SKIN:GetMeter("MeterSSlideHit"):GetX(true)+mx,0)
end
function MoveDrag(mx, my)
	if not dragKind then return end
	if dragKind=="setting" then
		if slider and edit then
			local it = slider.item
			local v = R(clamp((mx-slider.x)/slider.width,0,1)*it.max)
			if edit[it.k]~=v then edit[it.k]=v Redraw() end
		end
		return
	end
	local state = scroll[dragKind]
	if state then
		local pos = clamp(dragRatio + R((my - dragY) * state.max / state.travel), 0, state.max)
		if pos ~= state.pos then state.pos = pos Redraw() end
		return
	end
	local dx, dy = mx - dragX, my - dragY
	if dragKind == "resize" then
		local w, h = limitSize(dragW + dx, dragH + dy)
		if w == cfg.W and h == cfg.H then return end
		cfg.W, cfg.H = w, h
	else
		local L = layout()
		local mid = (L.midTop - L.calTop) / L.avail
		local minList = L.minList / L.avail
		local ratio = dragRatio + dy / L.avail
		local oldRatio,oldMid = cfg.Ratio,cfg.MidRatio
		if dragKind == "mid" then
			cfg.MidRatio = clamp(ratio, L.calH / L.avail + minList, 1 - minList)
		else
			cfg.Ratio = clamp(ratio, 0.3, math.min(0.75, mid - minList))
			cfg.MidRatio = mid
		end
		if oldRatio == cfg.Ratio and oldMid == cfg.MidRatio then return end
	end
	Redraw()
end
function EndDrag(mx, my)
	if not dragKind then return end
	MoveDrag(mx, my)
	if dragKind=="setting" or scroll[dragKind] then dragKind = nil return end
	if cfg.W ~= dragW or cfg.H ~= dragH then cfg.SizePreset = 3 end
	dragKind = nil
	writeSettings(cfg)
	SKIN:Bang("!KeepOnScreen", "1")
end

-- 설정 화면 동작
function OpenSettings()
	if pinnedNow or settingsOpen then return end
	dropdown = nil
	edit,draft,row,inputKey = copy(cfg),{},nil,nil
	for i,f in ipairs(feeds) do draft[i] = copy(f) end
	settingsOpen, page, setScroll = true, "basic", 0
	applyOpacity()
	resetArmed, actMsg = false, {}
	Redraw()
end
function CloseSettings()
	dropdown = nil
	settingsOpen,edit,draft,row,inputKey = false,nil,nil,nil,nil
	applyOpacity()
	Redraw()
end
function GoAdvanced()
	dropdown = nil
	page, setScroll = "adv", 0
	Redraw()
end
function TitleClick()
	dropdown = nil
	if page == "feed" then
		page,row,inputKey,setScroll = "feeds",nil,nil,actMsg.scroll or 0
	elseif page ~= "basic" then page,setScroll = "basic",0 end
	Redraw()
end
function ScrollSet(d)
	if dragKind=="setting" then return end
	if dropdown then PickSetting(0) return end
	setScroll = setScroll + d
	Redraw()
end

local function exportSettings()
	local out = { "[Variables]" }
	for _, k in ipairs(KEY_ORDER) do
		if k ~= "IcsUrl" and k ~= "Pinned" then out[#out + 1] = k .. "=" .. fmtVal(k, cfg[k]) end
	end
	return writeFile(RES .. "Export\\CalendarSettings.txt", table.concat(out, "\r\n") .. "\r\n")
end
local function importSettings()
	local d = readFile(RES .. "Export\\CalendarSettings.txt")
	if not d then return false end
	applySettings(edit, d, true)
	return true
end

function ClickSet(i, dir, left)
	if dropdown then PickSetting(0) return end
	ReadInput()
	local items = settingsItems()
	local it = slotItem[i] and items[slotItem[i]]
	if not it or it.h then return end
	if row and it.key~="remove" then actMsg.remove=nil end
	if it.a ~= "reset" then resetArmed = false if actMsg.reset then actMsg.reset = nil end end
	if it.t=="select" then
		dropdown = {item=it,slot=i}
	elseif it.t=="toggle" then
		local target = row or edit
		target[it.k] = 1-target[it.k]
	elseif it.t=="slider" then
		return
	elseif it.t == "ics" then
		page,setScroll = "feeds",0
	elseif page=="feeds" then
		if left and it.index then
			local f = draft[it.index]
			f.enabled = 1-f.enabled
		else
			row = it.index and copy(draft[it.index]) or {name="",url="",service="Outlook",enabled=1,color=#draft % #COLORS}
			row.index = it.index
			page,setScroll,actMsg = "feed",0,{scroll=setScroll}
		end
	elseif page=="feed" and it.key~="name" and it.key~="url" then
		if it.key=="done" then CommitRow() return
		elseif it.key=="remove" then
			if row.index and not actMsg.remove then actMsg.remove="한 번 더 클릭"
			else
				if row.index then table.remove(draft,row.index) end
				TitleClick()
				return
			end
		end
	elseif page=="feed" then
		inputKey,actMsg.error,actMsg.remove = it.key,nil,nil
		SKIN:Bang("!SetVariable","CalendarInput","__waiting__")
		local L = layout()
		local t = th()
		local rowH = R(29 * L.S)
		SKIN:Bang("!SetOption", "MeasureInput", "X", tostring(L.W-L.pad-controlWidth(L)))
		SKIN:Bang("!SetOption", "MeasureInput", "Y", tostring(R(slotY[i] - rowH / 2)))
		SKIN:Bang("!SetOption", "MeasureInput", "W", tostring(controlWidth(L)))
		SKIN:Bang("!SetOption", "MeasureInput", "H", tostring(rowH))
		SKIN:Bang("!SetOption", "MeasureInput", "FontSize", tostring(math.max(7, R(L.fs * 0.85))))
		SKIN:Bang("!SetOption", "MeasureInput", "SolidColor", A(t.input))
		SKIN:Bang("!SetOption", "MeasureInput", "FontColor", A(t.text))
		SKIN:Bang("!SetOption","MeasureInput","DefaultValue",it.key=="name" and safe(row.name) or "")
		SKIN:Bang("!UpdateMeasure", "MeasureInput")
		SKIN:Bang("!CommandMeasure","MeasureInput","CalendarInput")
		return
	elseif it.t == "action" then
		if it.a == "export" then
			actMsg.export = exportSettings() and "내보내기 완료" or "저장 실패"
		elseif it.a == "import" then
			actMsg.import = importSettings() and "가져옴 · 저장 필요" or "파일 없음"
		elseif it.a == "reset" then
			if not resetArmed then
				resetArmed = true
				actMsg.reset = "다시 눌러 초기화"
			else
				local keepUrl, keepPin = edit.IcsUrl, edit.Pinned
				edit = copy(DEFAULTS)
				edit.IcsUrl, edit.Pinned = keepUrl, keepPin
				resetArmed = false
				actMsg.reset = "초기화됨 · 저장 필요"
			end
		end
	end
	Redraw()
end

function ReadInput()
	if inputKey then
		local value = SKIN:GetVariable("CalendarInput")
		if value and value ~= "__waiting__" then OnIcsInput(value) end
	end
end
function CancelInput() inputKey = nil end
function OnIcsInput(v)
	if not row or not inputKey then return end
	local key = inputKey
	inputKey = nil
	v = trim(v)
	if key=="url" then
		row.url = normalize(v) or ""
		row.service = provider(row.url) or row.service
		if row.url=="" then actMsg.error = "HTTPS 링크를 확인하세요" end
	elseif not v:find("%c") then row.name = v end
	SKIN:Bang("!SetVariable","CalendarInput","__waiting__")
	Redraw()
end

function SaveSettings()
	dropdown = nil
	ReadInput()
	if not edit or (row and not CommitRow()) then return end
	if edit.SizePreset < 3 then
		edit.W, edit.H = SIZE[edit.SizePreset + 1][1], SIZE[edit.SizePreset + 1][2]
	end
	edit.W, edit.H = limitSize(edit.W, edit.H)
	if not writeSettings(edit,draft) then actMsg.error = "저장 실패" Redraw() return end
	local changed = cfg.RefreshMin ~= edit.RefreshMin or cfg.ShowHolidays ~= edit.ShowHolidays
	local old = {}
	for _,f in ipairs(feeds) do old[f.id] = f end
	for i,f in ipairs(draft) do
		local prev = old[f.id]
		if prev and prev.url == f.url then
			old[f.id] = nil
			if prev.enabled == f.enabled then
				prev.name,prev.service,prev.color = f.name,f.service,f.color
				draft[i] = prev
			else
				changed = true
				prev.retired = true
				f.map,f.last,f.state = prev.map,prev.last,prev.state
			end
		else
			changed = true
			f.map,f.last,f.state = nil,nil,nil
		end
	end
	for _,f in pairs(old) do
		changed = true
		f.retired = true
		os.remove(cachePath(f))
	end
	if cfg.IcsUrl ~= "" then
		os.remove(RES .. "Cache\\calendar.ics")
		os.remove(RES .. "Cache\\last.txt")
	end
	cfg,feeds,settingsOpen = edit,draft,false
	cfg.IcsUrl = ""
	edit,draft,row,inputKey = nil,nil,nil,nil
	mergeFeeds()
	applyLook()
	if changed then applyWeb(true) end
	Redraw()
end
