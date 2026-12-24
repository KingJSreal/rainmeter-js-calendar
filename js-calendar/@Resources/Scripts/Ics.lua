-- 달력 날짜는 현지 자정과 분리. Windows의 음수 epoch 제한은 그레고리력 400년 주기로 우회.
local cycle = 146097 * 86400
local function civil(y,m,d,h,mi,s)
	local shift = y < 1971 and 400 or 0
	local t = os.time({year=y+shift, month=m, day=d, hour=h or 0, min=mi or 0, sec=s or 0})
	if not t then return nil end
	return t - (shift > 0 and cycle or 0)
end
local function parts(t)
	local f = os.date("*t", t < 0 and t + cycle or t)
	if t < 0 then f.year = f.year - 400 end
	return f
end
local function dnum(y,m,d)
	if m < 1 then y,m = y-1,m+12 elseif m > 12 then y,m = y+1,m-12 end
	if m <= 2 then y,m = y-1,m+12 end
	return 365*y + math.floor(y/4) - math.floor(y/100) + math.floor(y/400) + math.floor((153*(m-3)+2)/5) + d - 719469
end
local function dnumT(t)
	local f = parts(t)
	return dnum(f.year,f.month,f.day)
end
local function fromDnum(n)
	local f = os.date("!*t", n * 86400 + (n < 0 and cycle or 0))
	if n < 0 then f.year = f.year - 400 end
	return f
end
local function dayStart(n)
	local f = fromDnum(n)
	return civil(f.year,f.month,f.day)
end
local function wdOf(n) return (n + 4) % 7 end
local function daysInMonth(y,m) return dnum(y,m+1,1)-dnum(y,m,1) end

-- ─────────────────────────────── ICS 파싱
local function splitProp(line)
	local c = line:find(":", 1, true)
	if not c then return nil end
	local head = line:sub(1, c - 1)
	if head:find('"', 1, true) then
		local inq = false
		c = nil
		for i = 1, #line do
			local ch = line:sub(i, i)
			if ch == '"' then inq = not inq
			elseif ch == ":" and not inq then c = i break end
		end
		if not c then return nil end
		head = line:sub(1, c - 1)
	end
	local value = line:sub(c + 1)
	local name, rest = head:match("^([^;]+);?(.*)$")
	if not name then return nil end
	local params = {}
	local quoted, start = false, 1
	for j=1,#rest+1 do
		local ch = rest:sub(j,j)
		if ch == '"' then quoted = not quoted end
		if j > #rest or (ch == ";" and not quoted) then
			local k,v = rest:sub(start,j-1):match("^([^=]+)=(.*)$")
			if k then params[k:upper()] = v:gsub('^"', ""):gsub('"$', "") end
			start = j+1
		end
	end
	return name:upper(), params, value
end

local function unescape(v)
	return (v:gsub("\\([nN,;\\])", function(ch)
		if ch == "n" or ch == "N" then return " " end
		return ch
	end))
end

-- 반환: 로컬 epoch, 날짜만 여부

-- Index aliases once; decode transition arrays only for subscribed zones.
local zones = {utc={initial=0}}
local function loadZones(data)
	for names,rule in data:gmatch("([^\r\n\t]+)\t([^\r\n]+)") do
		local zone = {rule=rule}
		for name in names:gmatch("[^|]+") do zones[name:lower()] = zone end
	end
end

local function toEpoch(zone, wall)
	if not zone then return wall end
	if zone.rule then
		zone.initial = tonumber(zone.rule:match("^%-?%d+"))
		for boundary,offset in zone.rule:gmatch("(%-?%d+):(%-?%d+)") do
			zone[#zone+1] = {tonumber(boundary),tonumber(offset)}
		end
		zone.rule = nil
	end
	local lo,hi = 1,#zone
	while lo <= hi do
		local mid = math.floor((lo+hi)/2)
		if zone[mid][1] <= wall then lo = mid+1 else hi = mid-1 end
	end
	return wall - (hi==0 and zone.initial or zone[hi][2])
end

local function parseDT(value, tzid)
	if not value then return nil end
	local y, m, d, hh, mi, ss, z = value:match("^(%d%d%d%d)(%d%d)(%d%d)T(%d%d)(%d%d)(%d%d)(Z?)")
	if not y then y,m,d = value:match("^(%d%d%d%d)(%d%d)(%d%d)$") end
	if y then
		y,m,d = tonumber(y),tonumber(m),tonumber(d)
		if y < 1601 or y > 2999 or m<1 or m>12 or d<1 or d>daysInMonth(y,m) then return nil end
		if not hh then return civil(y,m,d),true end
		hh,mi,ss = tonumber(hh),tonumber(mi),tonumber(ss)
		if hh>23 or mi>59 or ss>60 then return nil end
		local zone
		if z=="Z" then zone = zones.utc
		elseif tzid then zone = zones[tzid:lower():gsub("^/","")] end
		if not zone then return civil(y,m,d,hh,mi,ss),false end
		local wall = dnum(y,m,d)*86400 + hh*3600 + mi*60 + ss
		return toEpoch(zone,wall),false,zone,wall
	end
	return nil
end

local function parseDur(v)
	if not v then return nil end
	local sign = v:sub(1, 1) == "-" and -1 or 1
	local w = tonumber(v:match("(%d+)W")) or 0
	local dpart = v:match("P([^T]*)") or ""
	local d = tonumber(dpart:match("(%d+)D")) or 0
	local tp = v:match("T(.*)$") or ""
	local h = tonumber(tp:match("(%d+)H")) or 0
	local mi = tonumber(tp:match("(%d+)M")) or 0
	local s = tonumber(tp:match("(%d+)S")) or 0
	return sign * (w * 604800 + d * 86400 + h * 3600 + mi * 60 + s)
end

local function hmKey(t) return math.floor(t/60) end
local function dKey(t) return dnumT(t) end

local function parseICS(text)
	text = text:gsub("\r\n", "\n"):gsub("\r", "\n"):gsub("\n[ \t]", "")
	local events, cur = {}, nil
	for line in text:gmatch("[^\n]+") do
		if line == "BEGIN:VEVENT" then
			cur = { exHM = {}, exD = {}, title = "", loc = "", desc = "" }
		elseif line == "END:VEVENT" then
			if cur and cur.s then events[#events + 1] = cur end
			cur = nil
		elseif cur and line:match("^BEGIN:") then cur.depth = (cur.depth or 0)+1
		elseif cur and line:match("^END:") then cur.depth = math.max(0,(cur.depth or 0)-1)
		elseif cur and (cur.depth or 0)==0 then
			local name, params, value = splitProp(line)
			if name == "DTSTART" then
				cur.tzid = params.TZID
				cur.s, cur.allDay, cur.zone, cur.wall = parseDT(value,params.TZID)
				if params.VALUE == "DATE" then cur.allDay = true end
			elseif name == "DTEND" then
				cur.e = parseDT(value,params.TZID)
			elseif name == "DURATION" then
				cur.dur = parseDur(value)
			elseif name == "SUMMARY" then
				cur.title = unescape(value)
			elseif name == "LOCATION" then
				cur.loc = unescape(value)
			elseif name == "DESCRIPTION" then
				cur.desc = unescape(value)
			elseif name == "RRULE" then
				cur.rrule = value
			elseif name == "EXDATE" then
				for v in value:gmatch("[^,]+") do
					local t, isDate = parseDT(v,params.TZID)
					if t then
						if isDate or params.VALUE == "DATE" then cur.exD[dKey(t)] = true else cur.exHM[hmKey(t)] = true end
					end
				end
			elseif name == "RECURRENCE-ID" then
				cur.rid = parseDT(value,params.TZID)
			elseif name == "UID" then
				cur.uid = value
			elseif name == "STATUS" then
				cur.status = value:upper()
			elseif name == "X-MICROSOFT-CDO-ALLDAYEVENT" and value:upper() == "TRUE" then
				cur.allDay = true
			end
		end
	end
	for _, ev in ipairs(events) do
		if not ev.e then
			if ev.dur then ev.e = ev.s + ev.dur
			elseif ev.allDay then ev.e = dayStart(dnumT(ev.s)+1)
			else ev.e = ev.s end
		end
		if ev.e < ev.s then ev.e = ev.s end
	end
	return events
end

-- ─────────────────────────────── 일정 인덱스
local function addInst(s, e, ev, map)
	local it = { s = s, e = e, allDay = ev.allDay, title = ev.title ~= "" and ev.title or "(제목 없음)", loc = ev.loc or "" }
	local sd = dnumT(s)
	local ed = (e > s) and dnumT(e - 1) or sd
	if ed - sd > 62 then ed = sd + 62 end
	for k = sd, ed do
		local l = map[k]
		if not l then l = {} map[k] = l end
		l[#l + 1] = it
	end
end

local WDMAP = { SU = 0, MO = 1, TU = 2, WE = 3, TH = 4, FR = 5, SA = 6 }

local function expand(ev, ws, we, ovr, map)
	local r = {}
	for k, v in ev.rrule:gmatch("([^;=]+)=([^;]+)") do r[k:upper()] = v end
	local freq = (r.FREQ or ""):upper()
	if freq ~= "DAILY" and freq ~= "WEEKLY" and freq ~= "MONTHLY" and freq ~= "YEARLY" then
		addInst(ev.s, ev.e, ev, map)
		return
	end
	local interval = tonumber(r.INTERVAL) or 1
	if interval < 1 then interval = 1 end
	local count = tonumber(r.COUNT)
	local untilT, untilIsDate
	if r.UNTIL then untilT, untilIsDate = parseDT(r.UNTIL,ev.zone and ev.tzid) end
	-- Evaluate weekday and clock rules in the original calendar, not the PC zone.
	local sf
	if ev.wall then
		sf = fromDnum(math.floor(ev.wall/86400))
		ws,we = ws-2,we+2
	else
		sf = parts(ev.s)
	end
	local sDay = dnum(sf.year, sf.month, sf.day)
	local sWd = wdOf(sDay)
	local dur = ev.e - ev.s
	local byday = {}
	if r.BYDAY then
		for tok in r.BYDAY:gmatch("[^,]+") do
			local n, w = tok:match("^([+-]?%d*)(%a%a)$")
			if w and WDMAP[w:upper()] then byday[#byday + 1] = { wd = WDMAP[w:upper()], n = tonumber(n) } end
		end
	end
	local bymd
	if r.BYMONTHDAY then
		bymd = {}
		for v in r.BYMONTHDAY:gmatch("[^,]+") do bymd[#bymd + 1] = tonumber(v) end
	end
	local bymonth
	if r.BYMONTH then
		bymonth = {}
		for v in r.BYMONTH:gmatch("[^,]+") do bymonth[tonumber(v) or 0] = true end
	end
	local setpos = tonumber(r.BYSETPOS)
	local wkst = WDMAP[(r.WKST or "MO"):upper()] or 1

	local function inWd(wd)
		for _, b in ipairs(byday) do if b.wd == wd then return true end end
		return false
	end
	local function mdMatch(d, dim)
		for _, v in ipairs(bymd) do
			if v and ((v > 0 and v == d) or (v < 0 and dim + v + 1 == d)) then return true end
		end
		return false
	end
	local monthCache = {}
	local function monthSet(y, m, dim)
		local key = y * 100 + m
		local set = monthCache[key]
		if set then return set end
		local list = {}
		local wd1 = wdOf(dnum(y, m, 1))
		for dd = 1, dim do
			local w = (wd1 + dd - 1) % 7
			for _, b in ipairs(byday) do
				if b.wd == w then
					local ok = true
					if b.n then
						local pos = math.floor((dd - 1) / 7) + 1
						local neg = -(math.floor((dim - dd) / 7) + 1)
						ok = (b.n == pos or b.n == neg)
					end
					if ok then list[#list + 1] = dd break end
				end
			end
		end
		set = {}
		if setpos then
			local pick = setpos > 0 and list[setpos] or list[#list + setpos + 1]
			if pick then set[pick] = true end
		else
			for _, dd in ipairs(list) do set[dd] = true end
		end
		monthCache[key] = set
		return set
	end
	local function dayRule(y, m, d, dim)
		if bymd then return mdMatch(d, dim)
		elseif #byday > 0 then return monthSet(y, m, dim)[d] == true
		else return d == sf.day end
	end

	local startIter = count and sDay or math.max(sDay, ws)
	local endIter = we
	local untilDay = untilT and (untilIsDate or not ev.zone) and dnumT(untilT)
	if untilDay and untilDay < endIter then endIter = untilDay end
	if startIter > endIter then return end

	local f = fromDnum(startIter)
	local y, m, d = f.year, f.month, f.day
	local wd = wdOf(startIter)
	local dim = daysInMonth(y, m)
	local sWeek = sDay - ((sWd - wkst) % 7)
	local uid = ev.uid or ""
	local ovset = ovr[uid]
	local n = 0
	for day = startIter, endIter do
		local ok = false
		if freq == "DAILY" then
			ok = (day - sDay) % interval == 0
			if ok and #byday > 0 then ok = inWd(wd) end
			if ok and bymonth then ok = bymonth[m] == true end
			if ok and bymd then ok = mdMatch(d, dim) end
		elseif freq == "WEEKLY" then
			local wk = day - ((wd - wkst) % 7)
			if ((wk - sWeek) / 7) % interval == 0 then
				if #byday > 0 then ok = inWd(wd) else ok = (wd == sWd) end
				if ok and bymonth then ok = bymonth[m] == true end
			end
		elseif freq == "MONTHLY" then
			local md = (y * 12 + m) - (sf.year * 12 + sf.month)
			if md % interval == 0 and (not bymonth or bymonth[m]) then ok = dayRule(y, m, d, dim) end
		else -- YEARLY
			if (y - sf.year) % interval == 0 then
				local mok
				if bymonth then mok = bymonth[m] == true else mok = (m == sf.month) end
				if mok then ok = dayRule(y, m, d, dim) end
			end
		end
		if ok then
			local st
			if ev.wall then st = toEpoch(ev.zone,day*86400 + ev.wall%86400)
			else st = civil(y,m,d,sf.hour,sf.min,sf.sec) end
			if untilT and not untilIsDate and st > untilT then break end
			n = n + 1
			if count and n > count then break end
			if day >= ws then
				local hk = hmKey(st)
				if not ev.exHM[hk] and not ev.exD[day] and not (ovset and ovset[hk]) then
					addInst(st, ev.allDay and not ev.wall and dayStart(day+math.max(1,dnumT(ev.e)-sDay)) or st+dur, ev, map)
				end
			end
		end
		d = d + 1
		wd = (wd + 1) % 7
		if d > dim then
			d = 1
			m = m + 1
			if m > 12 then m = 1 y = y + 1 end
			dim = daysInMonth(y, m)
		end
	end
end

local function buildFrom(text,todayN)
	local events = parseICS(text)
	local map = {}
	local ws, we = todayN - 400, todayN + 800
	local ovr = {}
	for _, ev in ipairs(events) do
		if ev.rid then
			local u = ev.uid or ""
			ovr[u] = ovr[u] or {}
			ovr[u][hmKey(ev.rid)] = true
		end
	end
	for _, ev in ipairs(events) do
		if ev.status == "CANCELLED" then
			-- 취소된 일정은 표시하지 않음
		elseif ev.rid then
			addInst(ev.s, ev.e, ev, map)
		elseif ev.rrule then
			expand(ev, ws, we, ovr, map)
		else
			addInst(ev.s, ev.e, ev, map)
		end
	end
	return map
end

return {
	loadZones=loadZones, parseICS=parseICS, buildFrom=buildFrom,
	dnum=dnum, dnumT=dnumT, wdOf=wdOf, dayStart=dayStart, fromDnum=fromDnum,
	parts=parts, daysInMonth=daysInMonth, splitProp=splitProp, unescape=unescape
}
