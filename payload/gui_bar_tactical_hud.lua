-- SPDX-License-Identifier: GPL-2.0-or-later
-- @installed-components
-- BAR Tactical HUD 1.24 B1 | Standalone EN / KO | Tactical map, resources, grid, command icons and hotkeys, resource panel, cursor cards, unit details and preferences. Local display only. No gameplay commands.
-- Keep the stock Info widget active. Its position, build menu and fonts are read via WG.
-- BAR's widget loader handles room and client permissions. Read live data only
-- from the local Spring team, including when sharing control in co-op.
local widget = widget
-- The full Korean patch and either legacy install can draw the same HUD.
-- Never alter a user's existing files or other widgets.
if VFS and VFS.FileExists then
    local prior = {
        "LuaUI/Widgets/gui_bar_ko_resources.lua",
        "LuaUI/Widgets/gui_bar_ko_tactics/gui_bar_ko_tactics.lua",
        "LuaUI/Widgets/gui_bar_ko_tactics.lua",
    }
    for _,path in ipairs(prior) do
        if VFS.FileExists(path,VFS.RAW) then
            if Spring and Spring.Echo then
                Spring.Echo("[BAR Tactical HUD] Skipping duplicate HUD. Found "..path.." | Keep one edition installed.")
            end
            return false
        end
    end
end
if Spring.IsReplay() then
    return false
end

-- The widget translates its own labels. It never changes BAR's language,
-- patches UnitDefs, or writes to the stock localization catalogs.
local lang = { initializers = {} }
function lang.detect()
    if VFS and VFS.FileExists and (VFS.FileExists("language/en/zz_bar_ko.json",VFS.RAW)
        or VFS.FileExists("language/en/zz_bar_ko_units.json",VFS.RAW)) then
        local active=Spring.GetConfigString and Spring.GetConfigString("language","en") or "en"
        if active=="en" or active=="" then return "ko" end
    end
    local api = BAR and BAR.I18N
    local code
    if type(api) == "table" and type(api.getLocale) == "function" then
        local ok, active = pcall(api.getLocale)
        if ok and type(active) == "string" and active ~= "" then code = active end
    end
    if not code and Spring.GetConfigString then
        code = Spring.GetConfigString("language", "en")
    end
    if type(code) ~= "string" then return "en" end
    code = code:lower():match("^%s*([%a]+)") or "en"
    if code == "kr" or code == "korean" or code == "kor" then return "ko" end
    return code
end
function lang.select(mode)
    lang.code = lang.detect()
    lang.ko = mode == 3 or (mode ~= 2 and lang.code == "ko")
    lang.englishUnits = mode == 2 and lang.code ~= "en"
    lang.cache = {}
    for _,init in ipairs(lang.initializers) do init() end
end
function lang.bind(fn)
    lang.initializers[#lang.initializers+1] = fn
    fn()
end
lang.select(1)
local function L(ko,en)
    if lang.ko then return ko end
    return en
end

function widget:GetInfo()
    return {
        name = "BAR Tactical HUD",
        desc = L("상단에서 금속과 에너지의 고갈 예상 시간을 확인하세요. 건설 목록과 전장에서는 커서 옆에 비용과 설명이 표시됩니다. /barui로 설정을 열고 Shift로 상세 정보, Alt로 기본 정보를 보세요.","Metal and energy stall timers, unit costs, stats and shortcuts. /barui for settings, Shift for details, Alt for the default info panel."),
        author = "BAR-KO", license = "GNU GPL v2 or later",
        layer = -99010, enabled = true,
    }
end

local floor, min, max, abs, fmt = math.floor, math.min, math.max, math.abs, string.format
local S = Spring
-- During widget reloads some providers publish an incomplete position first.
local function valid(x)
    return type(x)=="number" and x==x and abs(x)<1e14
end
local function validBounds(p)
    return type(p)=="table" and valid(p[1]) and valid(p[2]) and valid(p[3]) and valid(p[4])
end
local function barEdge(api,p,gap)
    local skew=api.GetSkewConfig and api.GetSkewConfig()
    if type(skew)~="table" or (skew.useSkew and not valid(skew.skewTan)) then return end
    return p[1]-gap-(skew.useSkew and floor((p[4]-p[2])*skew.skewTan) or 0)
end
local function num(x) return tonumber(x) or 0 end
local function positive(x) return max(0, num(x)) end
local function round(x) return floor(x+0.5) end
local function number(x)
    local n = abs(x)
    if n < 0.0000001 then return "0" end
    if n < 0.005 then return "<0.01" end
    local s = fmt(n < 100 and "%.2f" or (n < 1000 and "%.1f" or "%.0f"), n)
    local int, frac = s:match("^(%d+)%.?(%d*)$")
    if not int then return "–" end
    int = int:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    frac = frac:gsub("0+$","")
    return int .. (frac ~= "" and "." .. frac or "")
end

local function color(hex)
    local bytes = {}
    for pair in hex:gmatch("%x%x") do bytes[#bytes+1]=tonumber(pair,16)/255 end
    return bytes
end
local ink, dim, muted, quiet = color("F1F6FB"),color("B6C6D9"),color("90A7BD"),color("758BA2")
local steel, gold, mint, coral = color("8DD4FF"),color("FFD26B"),color("69EBBF"),color("FF927C")
local aqua, grass, lilac = color("56D4F7"),color("78E5BC"),color("C5ADFF")
local panel, row1, row2, edge = color("0B1420"),color("152537"),color("1C2632"),color("33495E")
local line, groove = color("304153"),color("233444")
local building = {aqua,color("103347"),color("255871")}
local mobile = {grass,color("12372F"),color("265843")}
local commander = {lilac,color("292740"),color("514471")}
-- Values are bounded indexes. BAR saves these along with the player's other widget settings.
local options
lang.bind(function()
    options={
        {"layout",L("화면 구성","Layout"),4,L("간편형","Simple"),L("기존형","Classic"),L("전술형","Tactical"),L("통합형","Full HUD")},
        {"tips",L("커서 정보","Tooltips"),1,L("모두","All"),L("목록만","Build menu"),L("전장만","Map"),L("끔","Off")},
        {"tipSize",L("커서 정보 크기","Tooltip size"),2,"90%","100%","115%"},
        {"delay",L("표시 지연","Tooltip delay"),1,L("즉시","Instant"),L("0.2초","0.2s"),L("0.5초","0.5s")},
        {"detail",L("상세창","Details"),1,L("커서 올릴 때","On hover"),L("항상","Always"),L("끔","Off")},
        {"detailSize",L("상세창 크기","Detail size"),2,"90%","100%","115%"},
        {"depth",L("세부 제원","Unit stats"),2,L("간단히","Basic"),L("자세히","Advanced")},
        {"mods",L("무기별 피해 배율","Damage modifiers"),1,L("표시","Show"),L("숨김","Hide")},
        {"font",L("하단 글자","Panel text"),1,L("기본","Default"),L("크게","Large")},
        {"theme",L("색상","Colors"),1,L("남색","Navy"),L("청록","Teal"),L("고대비","High contrast")},
        {"tint",L("전술형 색상","HUD colors"),1,L("주간","Day"),L("야간","Night"),L("고대비","High contrast")},
        {"balance",L("보유량 비교","Compare costs"),1,L("표시","Show"),L("숨김","Hide")},
        {"mapFrame",L("미니맵","Minimap"),1,L("전술 지도","Tactical"),L("테두리","Frame"),L("기본","Default")},
        {"teamBars",L("상단 자원바","Resource bars"),1,L("상세","Detailed"),L("간결","Compact"),L("기본","Default")},
        {"tileStyle",L("건설·생산","Build menu"),1,L("이름과 비용","Name & cost"),L("테두리","Frame"),L("기본","Default")},
        {"pace",L("정보 갱신","Refresh rate"),1,L("표준","Normal"),L("절전","Low power")},
        {"tipDock",L("목록 설명 위치","Build tooltips"),1,L("커서 옆","By cursor"),L("목록 밖","By menu")},
        {"icons",L("유닛 아이콘","Unit icons"),1,L("게임 원본","Game art"),L("역할 기호","Role icons")},
        {"orders",L("명령 메뉴","Orders"),1,L("모두 표시","All"),L("아이콘+키","Icon+key"),L("키 숨김","No keys"),L("기본","Default")},
        {"depletion",L("고갈 예상 시간","Stall timers"),1,L("항상","Always"),L("감소 시","Draining"),L("끔","Off")},
        {"hudLanguage",L("언어","Language"),1,L("게임 언어","Auto"),"English",L("한국어","Korean")},
    }
end)
local cfg, scaleChoices, delays = {}, {0.9,1,1.15}, {0,0.2,0.5}
local palettes={
    {"0B1420","152537","1C2632","33495E","304153","233444","B6C6D9","90A7BD","56D4F7"},
    {"081C1E","123235","193438","356362","295251","204345","C0DFD9","91BFB6","73F2CE"},
    {"030508","171C22","1C2027","697886","57616D","394553","EFF6FF","D1DBE8","FFE89C"}
}
local accent, revision
local function configure(input)
    for _,opt in ipairs(options) do
        local n=type(input)=="table" and input[opt[1]]
        cfg[opt[1]]=type(n)=="number" and n>=1 and n<=#opt-3 and n==floor(n) and n or opt[3]
    end
    lang.select(cfg.hudLanguage)
    local palette=palettes[cfg.theme]
    panel,row1,row2,edge,line,groove,dim,muted,accent=
        color(palette[1]),color(palette[2]),color(palette[3]),color(palette[4]),
        color(palette[5]),color(palette[6]),color(palette[7]),color(palette[8]),color(palette[9])
    revision=(revision or 0)+1
end
configure()
function widget:GetConfigData()
    local copy={}
    for _,entry in ipairs(options) do copy[entry[1]]=cfg[entry[1]] end
    return copy
end

local function positiveFlag(x) return x == true or x == 1 or x == "1" or x == "true" end
local function classify(d,p)
    local group = p.unitgroup or ""
    local folder = (p.subfolder or ""):lower()
    if positiveFlag(p.iscommander) then return commander,L("지휘","Command"),"com" end
    if d.isFactory then return building,L("생산 건물","Factory"),"factory" end
    if d.isBuilding or (num(d.speed)==0 and not d.canFly) then
        if num(p.energyconv_capacity)>0 then return building,L("변환 건물","Converter"),"metal" end
        if num(d.extractsMetal)>0 or num(p.metal_extractor)>0 then return building,L("채굴 건물","Extractor"),"metal" end
        if group=="energy" or num(d.energyMake)>0 or num(d.energyUpkeep)<0 then return building,L("에너지 건물","Power"),"power" end
        if group=="metal" then return building,L("자원 건물","Economy"),"metal" end
        if group=="weapon" or num(d.maxWeaponRange)>16 then return building,L("방어 건물","Defense"),"turret" end
        if d.isBuilder then return building,L("건설 지원","Assist"),"builder" end
        return building,L("지원 건물","Support"),"station"
    end
    if d.isBuilder then return mobile,L("건설 유닛","Builder"),"builder" end
    if d.canFly then return mobile,L("항공 유닛","Aircraft"),"air" end
    if folder:find("ship") or folder:find("naval") then return mobile,L("해상 유닛","Ship"),"ship" end
    if folder:find("bot") then return mobile,L("봇 유닛","Bot"),"bot" end
    if folder:find("vehicle") then return mobile,L("차량 유닛","Vehicle"),"tank" end
    return mobile,L("기동 유닛","Mobile"),"tank"
end

-- Cost is the one-time price. Unit resources are already rates, not frame totals.
local function liveRates(id)
    local m,u,e,v = S.GetUnitResources(id)
    if not (m and u and e and v) then return end
    local pair = S.GetUnitRulesParam(id, "pairedUnitID")
    if pair and pair~=id and S.ValidUnitID(pair) and S.GetUnitTeam(pair)==S.GetMyTeamID() then
        local a,b,c,d = S.GetUnitResources(pair)
        if a and b and c and d then m,u,e,v=m+a,u+b,e+c,v+d end
    end
    return m,u,e,v
end
local function baseRates(d,p)
    local m = positive(d.metalMake)+positive(d.makesMetal)+positive(-num(d.metalUpkeep))
    local e = positive(d.energyMake)+positive(-num(d.energyUpkeep))
    local u,v = positive(d.metalUpkeep),positive(d.energyUpkeep)
    local capacity,efficiency = positive(p.energyconv_capacity),positive(p.energyconv_efficiency)
    if capacity>0 and efficiency>0 then
        return m+capacity*efficiency, u, e, v+capacity, true
    end
    if num(d.extractsMetal)>0 or num(p.metal_extractor)>0 then m=L("매장지별","By spot") end
    if num(d.windGenerator)>0 then e=L("풍속에 따라","Wind") end
    if num(d.tidalGenerator)>0 then e=L("조력에 따라","Tide") end
    return m,u,e,v,false
end
local function price(n) return n and number(n) or "–" end
local function rate(n,sign)
    if type(n)=="string" then return n,dim end
    if not n then return "–",quiet end
    local val = n*sign
    if abs(val)<0.0000001 then return "0",muted end
    if val>0 then return "+"..number(val),mint end
    return "−"..number(val),coral
end

-- Only show an estimate for a builder that can actually produce this blueprint.
-- It assumes that one builder works at full unassisted speed with no stalls.
local function workEstimate(defID, d)
    local src = WG.gridmenu and WG.gridmenu.getActiveBuilder and WG.gridmenu.getActiveBuilder()
    if not src then
        if S.GetGameFrame()<=0 then src=S.GetTeamRulesParam(S.GetMyTeamID(),"startUnit")
        elseif S.GetSelectedUnitsCount()==1 then
            local id=S.GetSelectedUnits()[1]
            if id and S.GetUnitTeam(id)==S.GetMyTeamID() then src=S.GetUnitDefID(id) end
        end
    end
    local builder=src and UnitDefs[src]
    if builder and num(builder.buildSpeed)>0 and num(d.buildTime)>0 then
        for _,opt in ipairs(builder.buildOptions or {}) do
            if opt==defID then return d.buildTime/builder.buildSpeed, builder.buildSpeed end
        end
    end
end

local function stats(d,p,t,bp)
    local out={}
    local function add(name,value,c)
        if #out<3 and value and value~=0 then
            out[#out+1]={name,type(value)=="number" and number(value) or value,c or ink}
        end
    end
    if t then add(L("예상 시간","Build time"),number(t)..L("초","s"),aqua); add(L("기준 건설력","Build power"),bp) end
    if d.canCloak and positiveFlag(p.iscommander) then
        add(L("정지 은폐/초","Cloak/s"),positive(d.cloakCost),gold)
        add(L("이동 은폐/초","Move cloak/s"),positive(d.cloakCostMoving),gold)
    end
    local shot=0
    if #out<3 and not positiveFlag(p.iscommander) then
        for _, w in ipairs(d.weapons or {}) do
            local def=WeaponDefs[w.weaponDef]
            if def then shot=max(shot,positive(def.energyCost)) end
        end
        if shot>0 then add(L("발당 에너지","E/shot"),shot,gold) end
    end
    if d.isFactory or d.isBuilder or d.canAssist then add(L("건설력","Build power"),positive(d.buildSpeed)) end
    if num(d.maxWeaponRange)>16 then add(L("최대 사거리","Max range"),d.maxWeaponRange) end
    if d.canCloak and not positiveFlag(p.iscommander) then add(L("정지 은폐/초","Cloak/s"),positive(d.cloakCost),gold) end
    add(L("이동 속도","Speed"),positive(d.speed))
    add(L("레이더","Radar"),positive(d.radarDistance))
    add(L("레이더 교란","Radar jam"),positive(d.radarDistanceJam))
    add(L("소나","Sonar"),positive(d.sonarDistance))
    add(L("금속 저장","M storage"),positive(d.metalStorage),steel)
    add(L("에너지 저장","E storage"),positive(d.energyStorage),gold)
    add(L("시야","Sight"),positive(d.sightDistance))
    add(L("작업량","Work"),positive(d.buildTime))
    return out
end

-- The standalone pack localizes its own cards, never writing to UnitDefs.
local unitLabel
do
    local names = {
    ["armaak"] = "아크엔젤",
    ["armaap"] = "고급 항공기 공장",
    ["armaas"] = "드래곤슬레이어",
    ["armaca"] = "고급 건설기",
    ["armack"] = "고급 건설 봇",
    ["armacsub"] = "고급 건설 잠수함",
    ["armacv"] = "고급 건설 차량",
    ["armadvsol"] = "고급 태양광 발전기",
    ["armafus"] = "고급 핵융합로",
    ["armafust3"] = "초대형 핵융합로",
    ["armageo"] = "고급 지열 발전소",
    ["armah"] = "스위퍼",
    ["armalab"] = "고급 봇 공장",
    ["armamb"] = "래틀스네이크",
    ["armamd"] = "시타델",
    ["armamex"] = "트와일라이트",
    ["armamph"] = "플래티퍼스",
    ["armamsub"] = "수륙양용 공장",
    ["armanac"] = "크로커다일",
    ["armanavaldefturret"] = "리퀴파이어",
    ["armanni"] = "펄서",
    ["armannit3"] = "에픽 펄서",
    ["armantiship"] = "헤이븐",
    ["armap"] = "항공기 공장",
    ["armapt3"] = "실험형 항공기 공장",
    ["armarad"] = "고급 레이더탑",
    ["armart"] = "셸쇼커",
    ["armaser"] = "스머글러",
    ["armason"] = "고급 소나 기지",
    ["armassimilator"] = "어시밀레이터",
    ["armassistdrone"] = "지원 드론",
    ["armassistdrone_land"] = "지원 차량",
    ["armasy"] = "고급 조선소",
    ["armatl"] = "모레이",
    ["armatlas"] = "스토크",
    ["armavp"] = "고급 차량 공장",
    ["armawac"] = "오라클",
    ["armbanth"] = "타이탄",
    ["armbats"] = "드레드노트",
    ["armbeamer"] = "비머",
    ["armbeaver"] = "비버",
    ["armblade"] = "호넷",
    ["armbotrail"] = "폰 런처",
    ["armbrawl"] = "러프넥",
    ["armbrtha"] = "바실리카",
    ["armbull"] = "불",
    ["armca"] = "건설기",
    ["armcarry"] = "헤이븐",
    ["armch"] = "건설 호버크래프트",
    ["armcir"] = "체인소",
    ["armck"] = "건설 봇",
    ["armckfus"] = "은폐형 핵융합로",
    ["armclaw"] = "드래곤스 클로",
    ["armcom"] = "아르마다 사령관",
    ["armcomboss"] = "에픽 사령관 (최종 보스)",
    ["armcomlvl10"] = "아르마다 사령관 10레벨",
    ["armcomlvl2"] = "아르마다 사령관 2레벨",
    ["armcomlvl3"] = "아르마다 사령관 3레벨",
    ["armcomlvl4"] = "아르마다 사령관 4레벨",
    ["armcomlvl5"] = "아르마다 사령관 5레벨",
    ["armcomlvl6"] = "아르마다 사령관 6레벨",
    ["armcomlvl7"] = "아르마다 사령관 7레벨",
    ["armcomlvl8"] = "아르마다 사령관 8레벨",
    ["armcomlvl9"] = "아르마다 사령관 9레벨",
    ["armcomnew"] = "아르마다 사령관",
    ["armconsul"] = "콘술",
    ["armcroc"] = "터틀",
    ["armcrus"] = "팔라딘",
    ["armcs"] = "건설선",
    ["armcsa"] = "건설 수상기",
    ["armcv"] = "건설 차량",
    ["armdecade"] = "돌핀",
    ["armdecadet3"] = "에픽 돌핀",
    ["armdecom"] = "사령관",
    ["armdf"] = "미끼 핵융합로",
    ["armdfly"] = "앱덕터",
    ["armdl"] = "아네모네",
    ["armdrag"] = "드래곤스 티스",
    ["armdrone"] = "공격 드론",
    ["armdronecarry"] = "넥서스",
    ["armdronecarryland"] = "넥서스 테라",
    ["armdroneold"] = "공격 드론",
    ["armemp"] = "패럴라이저",
    ["armepoch"] = "에포크",
    ["armestor"] = "에너지 저장소",
    ["armexcalibur"] = "엑스칼리버",
    ["armeyes"] = "비홀더",
    ["armfark"] = "버틀러",
    ["armfast"] = "스프린터",
    ["armfatf"] = "해상 정밀 조준기",
    ["armfav"] = "로버",
    ["armfboy"] = "팻보이",
    ["armfdrag"] = "샤크스 티스",
    ["armfepocht4"] = "플라잉 에포크",
    ["armferret"] = "페럿",
    ["armfflak"] = "네이벌 아바레스트",
    ["armfgate"] = "오로라",
    ["armfhlt"] = "만타",
    ["armfhp"] = "해상 호버크래프트 기지",
    ["armfido"] = "하운드",
    ["armfify"] = "파이어플라이",
    ["armfig"] = "팰컨",
    ["armflak"] = "아바레스트",
    ["armflash"] = "블리츠",
    ["armflea"] = "틱",
    ["armfmine3"] = "대형 기뢰",
    ["armfmkr"] = "해상 에너지 변환기",
    ["armfort"] = "요새 방벽",
    ["armfrad"] = "해상 레이더·소나 기지",
    ["armfrock"] = "스컴백",
    ["armfrt"] = "네이벌 네틀",
    ["armfus"] = "핵융합로",
    ["armgate"] = "키퍼",
    ["armgatet3"] = "어사일럼",
    ["armgeo"] = "지열 발전소",
    ["armgmm"] = "프루드",
    ["armgplat"] = "해상 포대",
    ["armgremlin"] = "그렘린",
    ["armguard"] = "건틀릿",
    ["armham"] = "메이스",
    ["armhawk"] = "하이윈드",
    ["armhlt"] = "오버워치",
    ["armhp"] = "호버크래프트 기지",
    ["armhvytrans"] = "오스프리",
    ["armjam"] = "엄브라",
    ["armjamt"] = "스니키 피트",
    ["armjanus"] = "야누스",
    ["armjeth"] = "크로스보우",
    ["armjuno"] = "주노",
    ["armkam"] = "밴시",
    ["armkraken"] = "고르곤",
    ["armlab"] = "봇 공장",
    ["armlance"] = "코모런트",
    ["armlatnk"] = "재규어",
    ["armliche"] = "리치",
    ["armlichet4"] = "에픽 리치",
    ["armllt"] = "센트리",
    ["armlship"] = "메일스트롬",
    ["armlun"] = "렁크헤드",
    ["armlunchbox"] = "런치박스",
    ["armlwall"] = "드래곤스 퓨리",
    ["armmakr"] = "에너지 변환기",
    ["armmanni"] = "스타라이트",
    ["armmar"] = "머로더",
    ["armmark"] = "컴퍼스",
    ["armmart"] = "마우저",
    ["armmav"] = "건슬링어",
    ["armmeatball"] = "미트볼",
    ["armmercury"] = "머큐리",
    ["armmerl"] = "앰배서더",
    ["armmex"] = "금속 채굴기",
    ["armmh"] = "포섬",
    ["armmine1"] = "소형 지뢰",
    ["armmine2"] = "중형 지뢰",
    ["armmine3"] = "대형 지뢰",
    ["armminivulc"] = "미니 라그나로크",
    ["armmls"] = "보이저",
    ["armmlv"] = "그라운드호그",
    ["armmmkr"] = "고급 에너지 변환기",
    ["armmmkrt3"] = "초대형 에너지 변환기",
    ["armmoho"] = "고급 금속 채굴기",
    ["armmship"] = "롱보우",
    ["armmstor"] = "금속 저장소",
    ["armmygalomorph"] = "미갈로모프",
    ["armnanotc"] = "건설 포탑",
    ["armnanotc2plat"] = "고급 해상 건설 포탑",
    ["armnanotcplat"] = "해상 건설 포탑",
    ["armnanotct2"] = "고급 건설 포탑",
    ["armnavaldefturret"] = "코터라이저",
    ["armpb"] = "핏불",
    ["armpeep"] = "블링크",
    ["armpincer"] = "핀서",
    ["armplat"] = "수상기 기지",
    ["armpnix"] = "블리자드",
    ["armprowl"] = "프라울러",
    ["armpship"] = "엘리소",
    ["armpshipt3"] = "에픽 엘리소",
    ["armpt"] = "스케이터",
    ["armptt2"] = "에픽 스케이터",
    ["armpw"] = "폰",
    ["armpw_wings"] = "폰 윙스",
    ["armpwt4"] = "에픽 폰",
    ["armrad"] = "레이더탑",
    ["armrattet4"] = "라테",
    ["armraz"] = "레이저백",
    ["armrecl"] = "그림 리퍼",
    ["armrectr"] = "라자루스",
    ["armrespawn"] = "기지 건설 유닛",
    ["armrl"] = "네틀",
    ["armrock"] = "로켓티어",
    ["armroy"] = "커세어",
    ["armsaber"] = "세이버",
    ["armsam"] = "휘슬러",
    ["armsat"] = "인공위성",
    ["armsb"] = "쓰나미",
    ["armscab"] = "엄브렐라",
    ["armscavengerbossv2"] = "에픽 사령관 (최종 보스)",
    ["armsd"] = "트레이서",
    ["armseadragon"] = "시드래곤",
    ["armseap"] = "퍼핀",
    ["armseer"] = "프로핏",
    ["armsehak"] = "호라이즌",
    ["armserp"] = "서펀트",
    ["armserpt3"] = "에픽 서펀트",
    ["armsfig"] = "사이클론",
    ["armsfig2"] = "사이클론",
    ["armsh"] = "시커",
    ["armshltx"] = "실험형 조립 공장",
    ["armshltxuw"] = "수중 실험형 조립 공장",
    ["armshockwave"] = "쇼크웨이브",
    ["armsilo"] = "아마겟돈",
    ["armsjam"] = "버뮤다",
    ["armsnipe"] = "샤프슈터",
    ["armsolar"] = "태양광 발전기",
    ["armsonar"] = "소나 기지",
    ["armspid"] = "웨버",
    ["armsptk"] = "레클루스",
    ["armsptkt4"] = "에픽 레클루스",
    ["armspy"] = "고스트",
    ["armstil"] = "스틸레토",
    ["armstump"] = "스타우트",
    ["armsub"] = "일",
    ["armsubk"] = "바라쿠다",
    ["armsy"] = "조선소",
    ["armtarg"] = "핀포인터",
    ["armtdrone"] = "폭뢰 드론",
    ["armthor"] = "토르",
    ["armthund"] = "스톰브링어",
    ["armthundt4"] = "에픽 스톰브링어",
    ["armtide"] = "조력 발전기",
    ["armtl"] = "하푼",
    ["armtorps"] = "어뢰정",
    ["armtrident"] = "트라이던트",
    ["armuwadves"] = "장갑 에너지 저장소",
    ["armuwadvms"] = "장갑 금속 저장소",
    ["armuwageo"] = "고급 수중 지열 발전소",
    ["armuwes"] = "해상 에너지 저장소",
    ["armuwfus"] = "해상 핵융합로",
    ["armuwgeo"] = "해상 지열 발전소",
    ["armuwmme"] = "고급 수중 금속 채굴기",
    ["armuwmmm"] = "해상 고급 에너지 변환기",
    ["armuwms"] = "해상 금속 저장소",
    ["armvader"] = "텀블위드",
    ["armvadert4"] = "에픽 텀블위드",
    ["armvang"] = "뱅가드",
    ["armveil"] = "베일",
    ["armvp"] = "차량 공장",
    ["armvulc"] = "라그나로크",
    ["armwar"] = "센추리온",
    ["armwin"] = "풍력 발전기",
    ["armwint2"] = "고급 풍력 발전기",
    ["armyork"] = "슈레더",
    ["armzapper"] = "재퍼",
    ["armzeus"] = "웰더",
    ["ceg_test_projectile_unit"] = "발사체 효과 테스트",
    ["comeffigy"] = "사령관 분신상",
    ["coraak"] = "맨티코어",
    ["coraap"] = "고급 항공기 공장",
    ["coraca"] = "고급 건설기",
    ["corack"] = "고급 건설 봇",
    ["coracsub"] = "고급 건설 잠수함",
    ["coracv"] = "고급 건설 차량",
    ["coradvsol"] = "고급 태양광 발전기",
    ["corafus"] = "고급 핵융합로",
    ["corafust3"] = "초대형 핵융합로",
    ["corageo"] = "고급 지열 발전소",
    ["corah"] = "버드이터",
    ["corak"] = "그런트",
    ["corakt4"] = "에픽 그런트",
    ["coralab"] = "고급 봇 공장",
    ["coramph"] = "덕",
    ["coramsub"] = "수륙양용 공장",
    ["coranavaldefturret"] = "오르트로스",
    ["corantiship"] = "오아시스",
    ["corap"] = "항공기 공장",
    ["corape"] = "와스프",
    ["corapt3"] = "실험형 항공기 공장",
    ["corarad"] = "고급 레이더탑",
    ["corarch"] = "애로우 스톰",
    ["corason"] = "고급 소나 기지",
    ["corassistdrone"] = "지원 드론",
    ["corassistdrone_land"] = "지원 차량",
    ["corasy"] = "고급 조선소",
    ["coratl"] = "램프리",
    ["coravp"] = "고급 차량 공장",
    ["corawac"] = "콘도르",
    ["corban"] = "배니셔",
    ["corbats"] = "데스포트",
    ["corbhmth"] = "케르베로스",
    ["corblackhy"] = "블랙 히드라",
    ["corbuzz"] = "캘러미티",
    ["corbw"] = "슈리켄",
    ["corca"] = "건설기",
    ["corcan"] = "스모",
    ["corcarry"] = "오아시스",
    ["corcat"] = "캐터펄트",
    ["corch"] = "건설 호버크래프트",
    ["corck"] = "건설 봇",
    ["corcom"] = "코텍스 사령관",
    ["corcomboss"] = "에픽 사령관 (최종 보스)",
    ["corcomlvl10"] = "코텍스 사령관 10레벨",
    ["corcomlvl2"] = "코텍스 사령관 2레벨",
    ["corcomlvl3"] = "코텍스 사령관 3레벨",
    ["corcomlvl4"] = "코텍스 사령관 4레벨",
    ["corcomlvl5"] = "코텍스 사령관 5레벨",
    ["corcomlvl6"] = "코텍스 사령관 6레벨",
    ["corcomlvl7"] = "코텍스 사령관 7레벨",
    ["corcomlvl8"] = "코텍스 사령관 8레벨",
    ["corcomlvl9"] = "코텍스 사령관 9레벨",
    ["corcrash"] = "트래셔",
    ["corcrus"] = "버커니어",
    ["corcrw"] = "아케익 드래곤",
    ["corcrwh"] = "드래곤",
    ["corcrwt4"] = "에픽 드래곤",
    ["corcs"] = "건설선",
    ["corcsa"] = "건설 수상기",
    ["corcut"] = "커틀러스",
    ["corcv"] = "건설 차량",
    ["cordeadeye"] = "데드아이",
    ["cordecom"] = "사령관",
    ["cordemon"] = "데몬",
    ["cordesolator"] = "데솔레이터",
    ["cordl"] = "젤리피시",
    ["cordoom"] = "불워크",
    ["cordoomt3"] = "에픽 불워크",
    ["cordrag"] = "드래곤스 티스",
    ["cordrone"] = "공격 드론",
    ["cordronecarry"] = "디스퍼서",
    ["cordronecarryair"] = "디스퍼서 옴니",
    ["cordroneold"] = "공격 드론",
    ["cords"] = "디스그런틀러",
    ["corenaa"] = "네이벌 버드샷",
    ["corerad"] = "이래디케이터",
    ["corestor"] = "에너지 저장소",
    ["coresupp"] = "서포터",
    ["coresuppt3"] = "어주디케이터",
    ["coreter"] = "옵스큐러",
    ["corexp"] = "익스플로이터",
    ["coreyes"] = "비홀더",
    ["corfast"] = "트위처",
    ["corfatf"] = "해상 정밀 조준기",
    ["corfav"] = "래스컬",
    ["corfblackhyt4"] = "플라잉 블랙 히드라",
    ["corfdoom"] = "데버스테이터",
    ["corfdrag"] = "샤크스 티스",
    ["corfgate"] = "아톨",
    ["corfhlt"] = "코랄",
    ["corfhp"] = "해상 호버크래프트 기지",
    ["corfink"] = "핀치",
    ["corflak"] = "버드샷",
    ["corfmd"] = "프리베일러",
    ["corfmine3"] = "대형 기뢰",
    ["corfmkr"] = "해상 에너지 변환기",
    ["corforge"] = "스미시",
    ["corfort"] = "요새 방벽",
    ["corfrad"] = "해상 레이더·소나 기지",
    ["corfrock"] = "재니터",
    ["corfrt"] = "슬링샷",
    ["corfship"] = "브림스톤",
    ["corftiger"] = "히트 타이거",
    ["corfus"] = "핵융합로",
    ["corgant"] = "실험형 조립 공장",
    ["corgantuw"] = "수중 실험형 조립 공장",
    ["corgarp"] = "가파이크",
    ["corgate"] = "오버시어",
    ["corgatet3"] = "생추어리",
    ["corgator"] = "인사이저",
    ["corgatreap"] = "레이저 타이거",
    ["corgeo"] = "지열 발전소",
    ["corgol"] = "차르",
    ["corgolt4"] = "에픽 차르",
    ["corgplat"] = "해상 포대",
    ["corhal"] = "할버드",
    ["corhllllt"] = "쿼드 가드",
    ["corhllt"] = "트윈 가드",
    ["corhlt"] = "워든",
    ["corhltfus"] = "오버로드",
    ["corhp"] = "호버크래프트 기지",
    ["corhrk"] = "아비터",
    ["corhunt"] = "워처",
    ["corhurc"] = "헤일스톰",
    ["corhvytrans"] = "헤파이스토스",
    ["corint"] = "바실리스크",
    ["corjamt"] = "카스트로",
    ["corjugg"] = "베히모스",
    ["corjuno"] = "주노",
    ["corkarg"] = "카르가네스",
    ["corkarganetht4"] = "에픽 카르가네스",
    ["corkark"] = "아케익 카르키노스",
    ["corkorg"] = "저거너트",
    ["corlab"] = "봇 공장",
    ["corlevlr"] = "파운더",
    ["corllt"] = "가드",
    ["cormabm"] = "세이비어",
    ["cormadsam"] = "샘",
    ["cormakr"] = "에너지 변환기",
    ["cormando"] = "코만도",
    ["cormandot4"] = "에픽 코만도",
    ["cormart"] = "퀘이커",
    ["cormaw"] = "드래곤스 모",
    ["cormex"] = "금속 채굴기",
    ["cormexp"] = "고급 익스플로이터",
    ["cormh"] = "망고넬",
    ["cormine1"] = "소형 지뢰",
    ["cormine2"] = "중형 지뢰",
    ["cormine3"] = "대형 지뢰",
    ["cormine4"] = "중형 지뢰",
    ["corminibuzz"] = "미니 캘러미티",
    ["cormist"] = "래셔",
    ["cormls"] = "패스파인더",
    ["cormlv"] = "트래퍼",
    ["cormmkr"] = "고급 에너지 변환기",
    ["cormmkrt3"] = "초대형 에너지 변환기",
    ["cormoho"] = "고급 금속 채굴기",
    ["cormort"] = "셸던",
    ["cormship"] = "메신저",
    ["cormstor"] = "금속 저장소",
    ["cormuskrat"] = "머스크랫",
    ["cormwall"] = "드래곤스 레이지",
    ["cornanotc"] = "건설 포탑",
    ["cornanotc2plat"] = "고급 해상 건설 포탑",
    ["cornanotcplat"] = "해상 건설 포탑",
    ["cornanotct2"] = "고급 건설 포탑",
    ["cornavaldefturret"] = "사이클롭스",
    ["cornecro"] = "그레이브로버",
    ["corobligator"] = "오블리게이터",
    ["coronager"] = "오나거",
    ["corparrow"] = "포이즌 애로우",
    ["corphantom"] = "팬텀",
    ["corplat"] = "수상기 기지",
    ["corprince"] = "블랙 프린스",
    ["corprinter"] = "프린터",
    ["corpship"] = "립타이드",
    ["corpt"] = "헤링",
    ["corpun"] = "애지테이터",
    ["corpyro"] = "핀드",
    ["corrad"] = "레이더탑",
    ["corraid"] = "브루트",
    ["correap"] = "타이거",
    ["correcl"] = "데스 캐벌리",
    ["correspawn"] = "기지 건설 유닛",
    ["corrl"] = "시슬",
    ["corroach"] = "베드버그",
    ["corroy"] = "오프레서",
    ["corsala"] = "샐러맨더",
    ["corsat"] = "인공위성",
    ["corsb"] = "댐 버스터",
    ["corscavdrag"] = "드래곤스 티스",
    ["corscavdtf"] = "드래곤스 모",
    ["corscavdtl"] = "드래곤스 클로",
    ["corscavdtm"] = "미사일 방벽",
    ["corscavfort"] = "요새 방벽",
    ["corscreamer"] = "스크리머",
    ["corsd"] = "네메시스",
    ["corseah"] = "스카이훅",
    ["corseal"] = "앨리게이터",
    ["corseap"] = "몬순",
    ["corsent"] = "퓨리",
    ["corsentinel"] = "센티널",
    ["corsfig"] = "배트",
    ["corsfig2"] = "배트",
    ["corsh"] = "군",
    ["corshad"] = "휠윈드",
    ["corshark"] = "프레데터",
    ["corshiva"] = "시바",
    ["corshroud"] = "슈라우드",
    ["corsiegebreaker"] = "시지브레이커",
    ["corsilo"] = "아포칼립스",
    ["corsjam"] = "판타즘",
    ["corsktl"] = "스커틀",
    ["corslrpc"] = "리바이어던",
    ["corsnap"] = "케이맨",
    ["corsok"] = "캐터프랙트",
    ["corsolar"] = "태양광 발전기",
    ["corsonar"] = "소나 기지",
    ["corspec"] = "디시버",
    ["corspy"] = "스펙터",
    ["corssub"] = "크라켄",
    ["corstorm"] = "애그라베이터",
    ["corsub"] = "오르카",
    ["corsumo"] = "매머드",
    ["corsy"] = "조선소",
    ["cortarg"] = "핀포인터",
    ["cortdrone"] = "폭뢰 드론",
    ["cortermite"] = "터마이트",
    ["corthermite"] = "서마이트",
    ["corthud"] = "서그",
    ["cortide"] = "조력 발전기",
    ["cortitan"] = "앵글러",
    ["cortl"] = "어친",
    ["cortoast"] = "퍼시큐터",
    ["cortorch"] = "토치",
    ["cortrem"] = "트레머",
    ["cortron"] = "캐털리스트",
    ["coruwadves"] = "장갑 에너지 저장소",
    ["coruwadvms"] = "장갑 금속 저장소",
    ["coruwageo"] = "고급 수중 지열 발전소",
    ["coruwes"] = "해상 에너지 저장소",
    ["coruwfus"] = "해상 핵융합로",
    ["coruwgeo"] = "해상 지열 발전소",
    ["coruwmme"] = "고급 수중 금속 채굴기",
    ["coruwmmm"] = "해상 고급 에너지 변환기",
    ["coruwms"] = "해상 금속 저장소",
    ["corvac"] = "프린터",
    ["corvacct"] = "프린터 부착형 건설 포탑",
    ["corvalk"] = "헤라클레스",
    ["corvamp"] = "나이트호크",
    ["corveng"] = "발리언트",
    ["corves"] = "베수비우스",
    ["corvipe"] = "스콜피온",
    ["corvoyr"] = "오거",
    ["corvp"] = "차량 공장",
    ["corvrad"] = "오멘",
    ["corvroc"] = "네고시에이터",
    ["corwin"] = "풍력 발전기",
    ["corwint2"] = "고급 풍력 발전기",
    ["corwolv"] = "울버린",
    ["cosmeticitem"] = "장식 아이템",
    ["critter_ant"] = "개미",
    ["critter_crab"] = "게",
    ["critter_duck"] = "오리",
    ["critter_goldfish"] = "금붕어",
    ["critter_gull"] = "갈매기",
    ["critter_penguin"] = "펭귄",
    ["critter_penguinbro"] = "펭귄 형제",
    ["critter_penguinking"] = "황제펭귄",
    ["dbg_sphere"] = "디버그 구체",
    ["dbg_sphere_fullmetal"] = "디버그 구체",
    ["dice"] = "주사위",
    ["freefusion"] = "무료 핵융합로",
    ["leegmech"] = "프라이토리안",
    ["legaabot"] = "톡소타이",
    ["legaap"] = "리전 고급 항공기 공장",
    ["legabm"] = "이지스",
    ["legaca"] = "고급 건설기",
    ["legaceb"] = "프로테우스",
    ["legack"] = "고급 건설 봇",
    ["legacluster"] = "이비서레이터",
    ["legacv"] = "고급 건설 차량",
    ["legadvaabot"] = "아퀼론",
    ["legadveconv"] = "고급 에너지 변환기",
    ["legadveconvt3"] = "초대형 에너지 변환기",
    ["legadvestore"] = "장갑 에너지 저장소",
    ["legadvshipyard"] = "고급 조선소",
    ["legadvsol"] = "고급 태양광 발전기",
    ["legafcv"] = "아케소",
    ["legafigdef"] = "아약스",
    ["legafus"] = "고급 핵융합로",
    ["legafust3"] = "초대형 핵융합로",
    ["legageo"] = "고급 지열 발전소",
    ["legah"] = "알페우스",
    ["legaheattank"] = "프로메테우스",
    ["legajam"] = "에레보스",
    ["legajamk"] = "테이레시아스",
    ["legalab"] = "리전 고급 봇 공장",
    ["legamcluster"] = "클리버",
    ["legamph"] = "텔키네",
    ["legamphlab"] = "수륙양용 공장",
    ["legamphtank"] = "케투스",
    ["legamstor"] = "장갑 금속 저장소",
    ["leganavalaaturret"] = "풀멘",
    ["leganavaladvgeo"] = "고급 수중 지열 발전소",
    ["leganavaldefturret"] = "이오니아",
    ["leganavaleconv"] = "해상 고급 에너지 변환기",
    ["leganavalfusion"] = "해상 핵융합로",
    ["leganavalmex"] = "고급 수중 금속 채굴기",
    ["leganavalpinpointer"] = "해상 정밀 조준기",
    ["leganavalsonarstation"] = "아우스쿨토르",
    ["leganavaltorpturret"] = "델피누스",
    ["leganavyaaship"] = "노토스",
    ["leganavyantinukecarrier"] = "헤카테",
    ["leganavyantiswarm"] = "레오캄푸스",
    ["leganavyartyship"] = "코린트",
    ["leganavybattleship"] = "스킬라",
    ["leganavybattlesub"] = "아르키테우티스",
    ["leganavyconsub"] = "고급 건설 잠수함",
    ["leganavycruiser"] = "탈라사",
    ["leganavyengineer"] = "아르티펙스",
    ["leganavyflagship"] = "넵튠",
    ["leganavyheavysub"] = "스피르나",
    ["leganavymissileship"] = "울토르",
    ["leganavyradjamship"] = "돌루스",
    ["legap"] = "리전 드론 공장",
    ["legapollyon"] = "아폴리온",
    ["legapopupdef"] = "키메라",
    ["legapt3"] = "실험형 항공기 조립 공장",
    ["legarad"] = "고급 레이더탑",
    ["legaradk"] = "유클리드",
    ["legaskirmtank"] = "글래디에이터",
    ["legaspy"] = "에이돌론",
    ["legassistdrone"] = "지원 드론",
    ["legassistdrone_land"] = "지원 차량",
    ["legatorpbomber"] = "아이사코스",
    ["legatrans"] = "히포테스",
    ["legavantinuke"] = "헤라",
    ["legavjam"] = "키케로",
    ["legavp"] = "고급 차량 공장",
    ["legavrad"] = "페메",
    ["legavroc"] = "보레아스",
    ["legbal"] = "발리스타",
    ["legbar"] = "배라지",
    ["legbart"] = "벨처",
    ["legbastion"] = "바스티온",
    ["legbombard"] = "봄바디어",
    ["legbunk"] = "필룸",
    ["legca"] = "리전 건설기",
    ["legcar"] = "카르데아",
    ["legcen"] = "포보스",
    ["legch"] = "건설 호버크래프트",
    ["legcib"] = "블라인드폴드",
    ["legck"] = "리전 건설 봇",
    ["legcluster"] = "앰퓨테이터",
    ["legcom"] = "리전 사령관",
    ["legcomecon"] = "경제형 사령관",
    ["legcomlvl10"] = "리전 사령관 10레벨",
    ["legcomlvl2"] = "리전 사령관 2레벨",
    ["legcomlvl3"] = "리전 사령관 3레벨",
    ["legcomlvl4"] = "리전 사령관 4레벨",
    ["legcomlvl5"] = "리전 사령관 5레벨",
    ["legcomlvl6"] = "리전 사령관 6레벨",
    ["legcomlvl7"] = "리전 사령관 7레벨",
    ["legcomlvl8"] = "리전 사령관 8레벨",
    ["legcomlvl9"] = "리전 사령관 9레벨",
    ["legcomoff"] = "공격형 사령관",
    ["legcomt2com"] = "전투형 사령관",
    ["legcomt2def"] = "전술 방어 사령관",
    ["legcomt2off"] = "전술 공격 사령관",
    ["legctl"] = "에우리알레",
    ["legcv"] = "리전 건설 차량",
    ["legdecom"] = "리전 사령관",
    ["legdeflector"] = "소테리아",
    ["legdrag"] = "드래곤스 티스",
    ["legdrone"] = "리전 드론",
    ["legdtf"] = "드래곤스 모",
    ["legdtl"] = "드래곤스 클로",
    ["legdtm"] = "드래곤스 테일",
    ["legdtr"] = "드래곤스 조",
    ["legeallterrainmech"] = "미르미돈",
    ["legeconv"] = "에너지 변환기",
    ["legeheatraymech"] = "솔 인빅투스",
    ["legeheatraymech_old"] = "아케익 솔 인빅투스",
    ["legehovertank"] = "카리브디스",
    ["legelrpcmech"] = "아스트라이오스",
    ["legerailtank"] = "다이달로스",
    ["legeshotgunmech"] = "프라이토리안",
    ["legestor"] = "에너지 저장소",
    ["legeyes"] = "아르고스",
    ["legfdrag"] = "샤크스 티스",
    ["legfeconv"] = "해상 에너지 변환기",
    ["legfhive"] = "네이벌 하이브",
    ["legfhp"] = "해상 호버크래프트 기지",
    ["legfig"] = "녹투아",
    ["legflak"] = "플루토",
    ["legfloat"] = "트리톤",
    ["legfmg"] = "겔라스마",
    ["legfort"] = "티라누스",
    ["legforti"] = "요새 방벽",
    ["legfortt4"] = "에픽 티라누스",
    ["legfrad"] = "해상 레이더·소나 기지",
    ["legfrl"] = "폴리볼로스",
    ["legfus"] = "핵융합로",
    ["leggant"] = "실험형 조립 공장",
    ["leggantuw"] = "수중 실험형 조립 공장",
    ["leggat"] = "데쿠리온",
    ["leggatet3"] = "엘리시움",
    ["leggeo"] = "지열 발전소",
    ["leggob"] = "고블린",
    ["leggobt3"] = "에픽 고블린",
    ["leghades"] = "알라리스",
    ["legheavydrone"] = "리전 중무장 드론",
    ["legheavydronesmall"] = "리전 중무장 드론",
    ["leghelios"] = "헬리오스",
    ["leghive"] = "하이브",
    ["leghp"] = "호버크래프트 기지",
    ["leghrk"] = "타나토스",
    ["leginc"] = "인시너레이터",
    ["leginf"] = "인페르노",
    ["leginfestor"] = "인페스터",
    ["legionnaire"] = "리저너리",
    ["legjam"] = "닉스",
    ["legjav"] = "재블린",
    ["legjuno"] = "주노",
    ["legkam"] = "마터",
    ["legkark"] = "카르키노스",
    ["legkeres"] = "케레스",
    ["leglab"] = "리전 봇 공장",
    ["leglht"] = "파로스",
    ["leglob"] = "새티어",
    ["leglraa"] = "크시스톤",
    ["leglrpc"] = "올림포스",
    ["leglts"] = "아이올로스",
    ["leglupara"] = "루파라",
    ["legmed"] = "메두사",
    ["legmex"] = "금속 채굴기",
    ["legmext15"] = "과충전 금속 채굴기",
    ["legmg"] = "카코포니",
    ["legmh"] = "살라키아",
    ["legmine1"] = "소형 지뢰",
    ["legmine2"] = "중형 지뢰",
    ["legmine3"] = "대형 지뢰",
    ["legmineb"] = "하빈저",
    ["legministarfall"] = "미니 스타폴",
    ["legmlv"] = "새퍼",
    ["legmoho"] = "고급 금속 채굴기",
    ["legmohobp"] = "포티파이어",
    ["legmohobpct"] = "포티파이어",
    ["legmohocon"] = "고급 요새형 금속 채굴기",
    ["legmohoconct"] = "고급 요새형 금속 채굴기",
    ["legmohoconin"] = "고급 요새형 금속 채굴기",
    ["legmos"] = "모스키토",
    ["legmost3"] = "에픽 모스키토",
    ["legmrv"] = "퀵샷",
    ["legmstor"] = "금속 저장소",
    ["legnanotc"] = "건설 포탑",
    ["legnanotcbase"] = "기지 건설 유닛",
    ["legnanotcplat"] = "해상 건설 포탑",
    ["legnanotct2"] = "고급 건설 포탑",
    ["legnanotct2plat"] = "고급 해상 건설 포탑",
    ["legnap"] = "와일드파이어",
    ["legnavaldefturret"] = "포르키스",
    ["legnavyaaship"] = "이아페토스",
    ["legnavyartyship"] = "옥테레스",
    ["legnavyconship"] = "건설선",
    ["legnavydestro"] = "시라쿠시아",
    ["legnavyfrigate"] = "아르고노트",
    ["legnavyrezsub"] = "디오니소스",
    ["legnavyscout"] = "히포캄푸스",
    ["legnavysub"] = "케테아",
    ["legner"] = "네레우스",
    ["legotter"] = "오터",
    ["legpede"] = "무카데",
    ["legperdition"] = "퍼디션",
    ["legphoenix"] = "피닉스",
    ["legrad"] = "레이더탑",
    ["legrail"] = "랜스",
    ["legrampart"] = "램파트",
    ["legrezbot"] = "자그레우스",
    ["legrhapsis"] = "랍시스",
    ["legrl"] = "브램블",
    ["legrwall"] = "드래곤스 컨스티튜션",
    ["legscout"] = "휠리",
    ["legsd"] = "이크나이아",
    ["legsh"] = "글라우코스",
    ["legshot"] = "팔랑크스",
    ["legsilo"] = "슈퍼노바",
    ["legsnapper"] = "스내퍼",
    ["legsolar"] = "태양광 발전기",
    ["legspbomber"] = "피르포로스",
    ["legspcarrier"] = "헤카톤케이르",
    ["legspcon"] = "건설 수상기",
    ["legspfighter"] = "아스트라피오스",
    ["legsplab"] = "해상 수상기 기지",
    ["legspradarsonarplane"] = "오케아노스",
    ["legspsurfacegunship"] = "에니오",
    ["legsptorpgunship"] = "라돈",
    ["legsrail"] = "아르케부스",
    ["legsrailt4"] = "에픽 아르케부스",
    ["legstarfall"] = "스타폴",
    ["legstr"] = "호플리테스",
    ["legstronghold"] = "스트롱홀드",
    ["legsy"] = "조선소",
    ["legtarg"] = "핀포인터",
    ["legtide"] = "조력 발전기",
    ["legtl"] = "스테노",
    ["leguwestore"] = "해상 에너지 저장소",
    ["leguwgeo"] = "해상 지열 발전소",
    ["leguwmstore"] = "해상 금속 저장소",
    ["legvcarry"] = "맨티스",
    ["legvenator"] = "베나토르",
    ["legvflak"] = "카론",
    ["legvision"] = "비전",
    ["legvp"] = "리전 차량 공장",
    ["legwhisper"] = "위스퍼",
    ["legwin"] = "풍력 발전기",
    ["legwint2"] = "고급 풍력 발전기",
    ["lootboxbronze"] = "청동 자원 생성기",
    ["lootboxgold"] = "황금 자원 생성기",
    ["lootboxnano_t1"] = "청동 유닛 생산기",
    ["lootboxnano_t2"] = "은빛 유닛 생산기",
    ["lootboxnano_t3"] = "황금 유닛 생산기",
    ["lootboxnano_t4"] = "백금 유닛 생산기",
    ["lootboxplatinum"] = "백금 자원 생성기",
    ["lootboxsilver"] = "은빛 자원 생성기",
    ["lootdroppod_gold"] = "보급품 투하정",
    ["lootdroppod_printer"] = "보급품 투하정",
    ["meteor"] = "운석",
    ["mission_command_tower"] = "지휘탑",
    ["nuketest"] = "신형 핵미사일 생성기",
    ["nuketestcor"] = "신형 핵미사일 생성기",
    ["nuketestcororg"] = "코텍스 구형 핵 생성기",
    ["nuketestorg"] = "아르마다 구형 핵 생성기",
    ["pbr_cube"] = "PBR 시험용 큐브",
    ["random"] = "무작위",
    ["raptor_air_bomber_acid_t2_v1"] = "산성 폭격수",
    ["raptor_air_bomber_basic_t1_v1"] = "어린 폭격수",
    ["raptor_air_bomber_basic_t2_v1"] = "봄바디어",
    ["raptor_air_bomber_basic_t2_v2"] = "봄바디어",
    ["raptor_air_bomber_basic_t4_v1"] = "최상위 폭격수",
    ["raptor_air_bomber_basic_t4_v2"] = "최상위 폭격수",
    ["raptor_air_bomber_brood_t4_v2"] = "유생 폭격수",
    ["raptor_air_bomber_brood_t4_v3"] = "유생 폭격수",
    ["raptor_air_bomber_brood_t4_v4"] = "유생 폭격수",
    ["raptor_air_bomber_emp_t2_v1"] = "마비 폭격수",
    ["raptor_air_fighter_basic_t1_v1"] = "어린 공중 전투병",
    ["raptor_air_fighter_basic_t2_v1"] = "공중 전투병",
    ["raptor_air_fighter_basic_t2_v2"] = "공중 전투병",
    ["raptor_air_fighter_basic_t2_v3"] = "공중 전투병",
    ["raptor_air_fighter_basic_t2_v4"] = "공중 전투병",
    ["raptor_air_fighter_basic_t4_v1"] = "최상위 공중 전투병",
    ["raptor_air_kamikaze_basic_t2_v1"] = "비행 자폭병",
    ["raptor_air_scout_basic_t2_v1"] = "감시자",
    ["raptor_air_scout_basic_t3_v1"] = "성체 감시자",
    ["raptor_air_scout_basic_t4_v1"] = "최상위 감시자",
    ["raptor_allterrain_arty_acid_t2_v1"] = "산성 박격포",
    ["raptor_allterrain_arty_acid_t4_v1"] = "최상위 산성 박격포",
    ["raptor_allterrain_arty_basic_t2_v1"] = "박격포",
    ["raptor_allterrain_arty_basic_t4_v1"] = "최상위 박격포",
    ["raptor_allterrain_arty_brood_t2_v1"] = "유생 포병",
    ["raptor_allterrain_arty_brood_t4_v1"] = "최상위 유생 포병",
    ["raptor_allterrain_arty_emp_t2_v1"] = "마비 박격포",
    ["raptor_allterrain_arty_emp_t4_v1"] = "최상위 마비 박격포",
    ["raptor_allterrain_assault_acid_t2_v1"] = "전지형 산성 격투병",
    ["raptor_allterrain_assault_basic_t2_v1"] = "전지형 격투병",
    ["raptor_allterrain_assault_basic_t2_v2"] = "전지형 격투병",
    ["raptor_allterrain_assault_basic_t2_v3"] = "전지형 격투병",
    ["raptor_allterrain_assault_basic_t4_v1"] = "최상위 전지형 격투병",
    ["raptor_allterrain_assault_basic_t4_v2"] = "최상위 전지형 격투병",
    ["raptor_allterrain_assault_emp_t2_v1"] = "전지형 마비 격투병",
    ["raptor_allterrain_swarmer_acid_t2_v1"] = "전지형 산성 분사병",
    ["raptor_allterrain_swarmer_basic_t2_v1"] = "전지형 군집병",
    ["raptor_allterrain_swarmer_basic_t3_v1"] = "성체 전지형 군집병",
    ["raptor_allterrain_swarmer_basic_t4_v1"] = "최상위 전지형 군집병",
    ["raptor_allterrain_swarmer_emp_t2_v1"] = "전지형 마비병",
    ["raptor_allterrain_swarmer_fire_t2_v1"] = "전지형 방화병",
    ["raptor_antinuke"] = "랩터 핵 요격 시설",
    ["raptor_hive"] = "랩터 둥지",
    ["raptor_land_assault_acid_t2_v1"] = "최상위 산성 분사병",
    ["raptor_land_assault_basic_t2_v1"] = "격투병",
    ["raptor_land_assault_basic_t2_v2"] = "격투병",
    ["raptor_land_assault_basic_t2_v3"] = "격투병",
    ["raptor_land_assault_basic_t4_v1"] = "최상위 격투병",
    ["raptor_land_assault_basic_t4_v2"] = "최상위 격투병",
    ["raptor_land_assault_emp_t2_v1"] = "마비 격투병",
    ["raptor_land_assault_spectre_t2_v1"] = "유령 격투병",
    ["raptor_land_assault_spectre_t4_v1"] = "최상위 유령 격투병",
    ["raptor_land_kamikaze_basic_t2_v1"] = "자폭병",
    ["raptor_land_kamikaze_basic_t4_v1"] = "최상위 자폭병",
    ["raptor_land_kamikaze_emp_t2_v1"] = "마비 자폭병",
    ["raptor_land_kamikaze_emp_t4_v1"] = "최상위 마비 자폭병",
    ["raptor_land_spiker_basic_t2_v1"] = "가시포",
    ["raptor_land_spiker_basic_t4_v1"] = "최상위 가시포",
    ["raptor_land_spiker_spectre_t4_v1"] = "최상위 유령 가시포",
    ["raptor_land_swarmer_acids_t2_v1"] = "산성 분사병",
    ["raptor_land_swarmer_basic_t1_v1"] = "어린 군집병",
    ["raptor_land_swarmer_basic_t2_v1"] = "군집병",
    ["raptor_land_swarmer_basic_t2_v2"] = "군집병",
    ["raptor_land_swarmer_basic_t2_v3"] = "군집병",
    ["raptor_land_swarmer_basic_t2_v4"] = "군집병",
    ["raptor_land_swarmer_basic_t3_v1"] = "성체 군집병",
    ["raptor_land_swarmer_basic_t3_v2"] = "성체 군집병",
    ["raptor_land_swarmer_basic_t3_v3"] = "성체 군집병",
    ["raptor_land_swarmer_basic_t4_v1"] = "최상위 군집병",
    ["raptor_land_swarmer_basic_t4_v2"] = "최상위 군집병",
    ["raptor_land_swarmer_brood_t2_v1"] = "유생",
    ["raptor_land_swarmer_brood_t3_v1"] = "성체 유생",
    ["raptor_land_swarmer_brood_t4_v1"] = "최상위 유생",
    ["raptor_land_swarmer_emp_t2_v1"] = "마비 군집병",
    ["raptor_land_swarmer_fire_t2_v1"] = "방화병",
    ["raptor_land_swarmer_fire_t4_v1"] = "최상위 방화병",
    ["raptor_land_swarmer_heal_t1_v1"] = "어린 치유사",
    ["raptor_land_swarmer_heal_t2_v1"] = "치유사",
    ["raptor_land_swarmer_heal_t3_v1"] = "성체 치유사",
    ["raptor_land_swarmer_heal_t4_v1"] = "최상위 치유사",
    ["raptor_land_swarmer_spectre_t3_v1"] = "유령 군집병",
    ["raptor_land_swarmer_spectre_t4_v1"] = "최상위 유령 군집병",
    ["raptor_matriarch_acid"] = "산성 우두머리",
    ["raptor_matriarch_basic"] = "랩터 우두머리",
    ["raptor_matriarch_electric"] = "마비 우두머리",
    ["raptor_matriarch_fire"] = "화염 우두머리",
    ["raptor_matriarch_healer"] = "치유 우두머리",
    ["raptor_matriarch_spectre"] = "유령 우두머리",
    ["raptor_queen_easy"] = "랩터 여왕 (최종 보스)",
    ["raptor_queen_epic"] = "랩터 여왕 (최종 보스)",
    ["raptor_queen_hard"] = "랩터 여왕 (최종 보스)",
    ["raptor_queen_normal"] = "랩터 여왕 (최종 보스)",
    ["raptor_queen_veryeasy"] = "랩터 여왕 (최종 보스)",
    ["raptor_queen_veryhard"] = "랩터 여왕 (최종 보스)",
    ["raptor_turret_acid_t2_v1"] = "산성 촉수",
    ["raptor_turret_acid_t3_v1"] = "성체 산성 촉수",
    ["raptor_turret_acid_t4_v1"] = "최상위 산성 촉수",
    ["raptor_turret_acid_t4_v2"] = "최상위 산성 촉수",
    ["raptor_turret_antiair_t2_v1"] = "대공 촉수",
    ["raptor_turret_antiair_t3_v1"] = "성체 대공 촉수",
    ["raptor_turret_antiair_t4_v1"] = "최상위 대공 촉수",
    ["raptor_turret_antinuke_t2_v1"] = "핵 요격 촉수",
    ["raptor_turret_antinuke_t3_v1"] = "성체 핵 요격 촉수",
    ["raptor_turret_basic_t2_v1"] = "촉수",
    ["raptor_turret_basic_t3_v1"] = "성체 촉수",
    ["raptor_turret_basic_t4_v1"] = "최상위 촉수",
    ["raptor_turret_basic_t4_v2"] = "최상위 촉수",
    ["raptor_turret_brood_t2_v1"] = "부화 촉수",
    ["raptor_turret_brood_t3_v1"] = "성체 부화 촉수",
    ["raptor_turret_brood_t4_v1"] = "최상위 부화 촉수",
    ["raptor_turret_brood_t4_v2"] = "최상위 부화 촉수",
    ["raptor_turret_burrow_t2_v1"] = "촉수",
    ["raptor_turret_emp_t2_v1"] = "마비 촉수",
    ["raptor_turret_emp_t3_v1"] = "성체 마비 촉수",
    ["raptor_turret_emp_t4_v1"] = "최상위 마비 촉수",
    ["raptor_turret_emp_t4_v2"] = "최상위 마비 촉수",
    ["raptor_turret_meteor_t4_v1"] = "운석 촉수",
    ["raptorbasic"] = "기본 랩터",
    ["raptorc2"] = "전지형 방화병",
    ["raptorh1b"] = "청소부",
    ["raptorh5"] = "오버시어",
    ["raptormasterhive"] = "랩터 중앙 둥지",
    ["raptors3"] = "비행 가시포",
    ["resourcecheat"] = "무한 자원",
    ["scavbeacon_t1"] = "1단계 순간이동 신호기",
    ["scavbeacon_t2"] = "2단계 순간이동 신호기",
    ["scavbeacon_t3"] = "3단계 순간이동 신호기",
    ["scavbeacon_t4"] = "4단계 순간이동 신호기",
    ["scavempspawner"] = "EMP 미사일 생성기",
    ["scavengerbossv4"] = "콜로서스",
    ["scavengerbossv5"] = "디바우러",
    ["scavengerdroppod"] = "스캐빈저 투하정",
    ["scavengerdroppodfriendly"] = "아군 투하정",
    ["scavmist"] = "미스트",
    ["scavmistxl"] = "미스트",
    ["scavmistxxl"] = "미스트",
    ["scavsafeareabeacon"] = "스프레더",
    ["scavtacnukespawner"] = "전술핵 투하",
    ["scavwraith"] = "스캐빈저 레이스",
    ["vision_grant"] = "시야 제공 장치",
    ["volcano_projectile_unit"] = "화산 분출물",
    ["xmasball"] = "크리스마스 장식",
    ["xmasball1_1"] = "크리스마스 장식",
    ["xmasball1_2"] = "크리스마스 장식",
    ["xmasball1_3"] = "크리스마스 장식",
    ["xmasball1_4"] = "크리스마스 장식",
    ["xmasball1_5"] = "크리스마스 장식",
    ["xmasball1_6"] = "크리스마스 장식",
    ["xmasball2"] = "크리스마스 장식",
    ["xmasball2_1"] = "크리스마스 장식",
    ["xmasball2_2"] = "크리스마스 장식",
    ["xmasball2_3"] = "크리스마스 장식",
    ["xmasball2_4"] = "크리스마스 장식",
    ["xmasball2_5"] = "크리스마스 장식",
    ["xmasball2_6"] = "크리스마스 장식",
}
    local descriptions = {
    ["armaak"] = "중거리와 장거리 대공 미사일을 갖춘 고급 수륙양용 봇입니다. (Archangel)",
    ["armaap"] = "고급 전투기와 폭격기 등 2단계 항공기를 생산합니다.",
    ["armaas"] = "함대를 호위하며 대공포와 미사일로 적기를 요격합니다. (Dragonslayer)",
    ["armaca"] = "공중에서 2단계 시설을 짓고 아군을 수리합니다.",
    ["armack"] = "2단계 시설을 짓고 아군 유닛을 수리합니다.",
    ["armacsub"] = "수중에서 2단계 시설을 짓고 아군을 수리합니다.",
    ["armacv"] = "2단계 시설을 짓고 아군 유닛을 수리합니다.",
    ["armadvsol"] = "풍속과 관계없이 초당 에너지 80을 생산합니다.",
    ["armafus"] = "초당 에너지 3,000을 생산합니다. 파괴 시 폭발 위험",
    ["armafust3"] = "초당 에너지 30,000을 생산합니다. 파괴 시 대폭발 위험",
    ["armageo"] = "지열 분출구에서 초당 에너지 1,250을 생산합니다. 파괴 시 폭발 위험",
    ["armah"] = "육지와 수면을 오가며 적 항공기를 요격합니다. (Sweeper)",
    ["armalab"] = "고급 전투 봇과 건설 봇 등 2단계 봇을 생산합니다.",
    ["armamb"] = "은폐가 가능한 매립식 장거리 플라스마포입니다. (Rattlesnake)",
    ["armamd"] = "요격 미사일을 비축해 적 핵미사일을 격추합니다. (Citadel)",
    ["armamex"] = "적 레이더에 잡히지 않는 금속 채굴기로, 은폐도 가능합니다. (Twilight)",
    ["armamph"] = "레이저와 대공 미사일을 갖춘 수륙양용 봇입니다. (Platypus)",
    ["armamsub"] = "수륙양용 유닛과 수중 유닛을 생산합니다.",
    ["armanac"] = "육지와 수면을 오가며 플라스마포로 공격하는 호버 전차입니다. (Crocodile)",
    ["armanavaldefturret"] = "타키온포와 가우스포로 적 함정의 접근을 막습니다. (Liquifier)",
    ["armanni"] = "타키온 가속기에서 강력한 광선을 쏴 멀리 있는 적을 공격합니다. (Pulsar)",
    ["armannit3"] = "과충전한 타키온 가속기로 장거리 광선 공격을 가합니다. (Epic Pulsar)",
    ["armantiship"] = "핵 요격과 발전을 겸하는 레이더·소나 탑재 지원함입니다. (Haven)",
    ["armap"] = "전투기와 폭격기 등 1단계 항공기를 생산합니다.",
    ["armapt3"] = "실험형 항공기를 생산합니다.",
    ["armarad"] = "장거리 레이더로 먼 곳에서 접근하는 적을 탐지합니다.",
    ["armart"] = "멀리서 플라스마탄을 곡사하는 경량 자주포입니다. (Shellshocker)",
    ["armaser"] = "적 레이더를 교란해 주변 아군을 숨기는 봇입니다. (Smuggler)",
    ["armason"] = "장거리 소나로 넓은 해역의 적을 탐지합니다.",
    ["armassimilator"] = "육지와 물속을 오가며 싸우는 전투 메크입니다. (Assimilator)",
    ["armassistdrone"] = "공중에서 아군의 건설 작업을 돕습니다.",
    ["armassistdrone_land"] = "건설 현장으로 이동해 아군의 건설을 돕습니다.",
    ["armasy"] = "전함을 비롯한 2단계 함선을 건조합니다.",
    ["armatl"] = "장거리 어뢰로 함선과 잠수함의 접근을 막습니다. (Moray)",
    ["armatlas"] = "가벼운 지상 유닛을 공중으로 수송합니다. (Stork)",
    ["armavp"] = "중장갑 전차 등 2단계 차량을 생산합니다.",
    ["armawac"] = "상공에서 레이더와 소나로 적을 탐지합니다. (Oracle)",
    ["armbanth"] = "장거리 레이저와 유도 미사일로 돌파구를 여는 돌격 메크입니다. (Titan)",
    ["armbats"] = "장거리 플라스마 함포로 적 함대와 해안 시설을 포격합니다. (Dreadnought)",
    ["armbeamer"] = "연속 레이저로 몰려오는 지상군을 저지합니다. (Beamer)",
    ["armbeaver"] = "육지와 물속을 오가며 건설을 지원합니다. (Beaver)",
    ["armblade"] = "빠르게 접근해 관통 미사일로 지상군을 공격하는 강습 건십입니다. (Hornet)",
    ["armbotrail"] = "보병 봇 폰을 멀리 쏘아 적진에 투입합니다. (Pawn Launcher)",
    ["armbrawl"] = "상공에서 플라스마포를 연사해 지상군을 지원합니다. (Roughneck)",
    ["armbrtha"] = "먼 거리에서 플라스마 포탄으로 적 기지를 포격합니다. (Basilica)",
    ["armbull"] = "플라스마 중포를 앞세워 전선을 돌파하는 중전차입니다. (Bull)",
    ["armca"] = "공중에서 1단계 시설을 짓고 아군을 수리합니다.",
    ["armcarry"] = "적 핵미사일을 요격할 수 있는 항공모함입니다. (Haven)",
    ["armch"] = "육지와 수면을 오가며 1단계 시설을 짓고 아군을 수리합니다.",
    ["armcir"] = "중거리에서 미사일로 적 항공기를 요격합니다. (Chainsaw)",
    ["armck"] = "1단계 시설을 짓고 아군 유닛을 수리합니다.",
    ["armckfus"] = "초당 에너지 750을 생산하며 은폐할 수 있습니다.",
    ["armclaw"] = "땅속에 숨어 있다가 접근하는 적에게 전격을 가합니다. (Dragon's Claw)",
    ["armcom"] = "기지 건설·아군 수리·분해포 공격",
    ["armcomboss"] = "이런, 우린 다 죽었어.",
    ["armcomlvl10"] = "포탑과 경험치를 공유하는 방어 특화 사령관입니다.",
    ["armcomlvl2"] = "플라스마 방어막과 분해포를 갖춘 사령관입니다.",
    ["armcomlvl3"] = "포탑과 경험치를 공유하는 방어 특화 사령관입니다.",
    ["armcomlvl4"] = "포탑과 경험치를 공유하는 방어 특화 사령관입니다.",
    ["armcomlvl5"] = "포탑과 경험치를 공유하는 방어 특화 사령관입니다.",
    ["armcomlvl6"] = "포탑과 경험치를 공유하는 방어 특화 사령관입니다.",
    ["armcomlvl7"] = "포탑과 경험치를 공유하는 방어 특화 사령관입니다.",
    ["armcomlvl8"] = "포탑과 경험치를 공유하는 방어 특화 사령관입니다.",
    ["armcomlvl9"] = "포탑과 경험치를 공유하는 방어 특화 사령관입니다.",
    ["armcomnew"] = "기지 건설·아군 수리·분해포 공격",
    ["armconsul"] = "전방에서 방어 시설을 짓고 아군을 수리합니다. (Consul)",
    ["armcroc"] = "가우스포와 대공 미사일을 갖춘 수륙양용 중전차입니다. (Turtle)",
    ["armcrus"] = "가우스포와 레이저, 대잠 폭뢰를 갖춘 순양함입니다. (Paladin)",
    ["armcs"] = "해상에서 1단계 시설을 짓고 아군을 수리합니다.",
    ["armcsa"] = "수면에 착륙할 수 있으며 1단계 시설을 짓고 아군을 수리합니다.",
    ["armcv"] = "1단계 시설을 짓고 아군 유닛을 수리합니다.",
    ["armdecade"] = "적 함정에 빠르게 접근해 플라스마포를 연사하는 초계함입니다. (Dolphin)",
    ["armdecadet3"] = "장거리에서 플라스마포를 연사하는 포격함입니다. (Epic Dolphin)",
    ["armdecom"] = "진짜 사령관을 흉내 내 적의 공격을 유인합니다.",
    ["armdf"] = "적을 속이는 가짜 핵융합로입니다. 에너지 생산량은 0입니다.",
    ["armdfly"] = "EMP 광선을 갖춘 대형 스텔스 수송기입니다. (Abductor)",
    ["armdl"] = "해안에서 폭뢰를 발사해 적 함정의 접근을 막습니다. (Anemone)",
    ["armdrag"] = "지상 유닛의 진로를 막아 우회를 유도합니다. (Dragon's Teeth)",
    ["armdrone"] = "모함에서 출격해 주변의 적을 공격합니다.",
    ["armdronecarry"] = "드론을 출격시켜 주변의 적을 공격합니다. (Nexus)",
    ["armdronecarryland"] = "드론을 출격시켜 주변의 적을 공격합니다. (Nexus Terra)",
    ["armdroneold"] = "모함에서 출격해 주변의 적을 공격합니다.",
    ["armemp"] = "EMP 미사일로 범위 안의 적을 일시적으로 마비시킵니다. (Paralyzer)",
    ["armepoch"] = "장거리 플라스마포를 연사하고 대공포로 함대를 지키는 기함입니다. (Epoch)",
    ["armestor"] = "에너지 저장 한도를 6,000만큼 늘립니다.",
    ["armexcalibur"] = "수중에서 타키온 광선으로 해안의 적을 공격하는 잠수함입니다. (Excalibur)",
    ["armeyes"] = "기지 주변의 시야를 확보해 적의 접근을 감시합니다. (Beholder)",
    ["armfark"] = "전선을 빠르게 오가며 건설과 수리를 지원합니다. (Butler)",
    ["armfast"] = "빠르게 접근해 플라스마포를 연사하는 기습용 봇입니다. (Sprinter)",
    ["armfatf"] = "레이더로 포착한 적을 조준할 때 오차를 줄입니다.",
    ["armfav"] = "레이저로 무장한 소형 정찰 차량입니다. (Rover)",
    ["armfboy"] = "플라스마 중포로 밀집한 지상군을 포격합니다. (Fatboy)",
    ["armfdrag"] = "바다에 장벽을 세워 함선의 진로를 막습니다. (Shark's Teeth)",
    ["armfepocht4"] = "수직 이착륙 추진기를 단 기함… 잠깐, 뭐라고? (Flying Epoch)",
    ["armferret"] = "지면에서 솟아올라 대공 미사일을 발사합니다. (Ferret)",
    ["armfflak"] = "해상에서 대공 포탄을 터뜨려 적기를 공격합니다. (Naval Arbalest)",
    ["armfgate"] = "플라스마 포탄을 튕겨 내는 해상 방어막입니다. (Aurora)",
    ["armfhlt"] = "해상에 설치하는 고출력 레이저 방어탑입니다. (Manta)",
    ["armfhp"] = "육지와 수면을 오가는 호버크래프트를 생산합니다.",
    ["armfido"] = "플라스마탄을 곡사해 적을 견제하는 봇입니다. (Hound)",
    ["armfify"] = "적 레이더에 잡히지 않으며 공중에서 아군을 수리하고 잔해를 복구하거나 회수합니다. (Firefly)",
    ["armfig"] = "적 항공기를 요격해 아군의 제공권을 지킵니다. (Falcon)",
    ["armflak"] = "공중에서 포탄을 터뜨려 적 항공기를 공격합니다. (Arbalest)",
    ["armflash"] = "적진을 파고드는 고속 돌격 전차입니다. (Blitz)",
    ["armflea"] = "근접 레이저로 무장한 고속 정찰 봇입니다. (Tick)",
    ["armfmine3"] = "해상에 설치해 접근하는 적 함정에 큰 피해를 줍니다.",
    ["armfmkr"] = "최대 가동 시 초당 에너지 70을 금속 1로 바꿉니다.",
    ["armfort"] = "튼튼한 방벽으로 적 지상군의 진로를 막습니다.",
    ["armfrad"] = "레이더와 소나로 육지와 바다에서 접근하는 적을 탐지합니다.",
    ["armfrock"] = "해상에서 대공 미사일로 적 항공기를 요격합니다. (Scumbag)",
    ["armfrt"] = "해상 시설을 적의 공습으로부터 지킵니다. (Naval Nettle)",
    ["armfus"] = "초당 에너지 750을 생산합니다.",
    ["armgate"] = "플라스마 포탄을 튕겨 내 주변 아군을 보호합니다. (Keeper)",
    ["armgatet3"] = "일부 소형 에너지 무기의 공격을 막습니다. (Asylum)",
    ["armgeo"] = "지열 분출구에서 초당 에너지 300을 생산합니다.",
    ["armgmm"] = "초당 에너지 750을 생산하는 안전한 지열 발전소입니다. (Prude)",
    ["armgplat"] = "플라스마탄으로 접근하는 적을 막는 소형 방어포입니다.",
    ["armgremlin"] = "적 레이더를 피해 가우스포로 기습하는 스텔스 전차입니다. (Gremlin)",
    ["armguard"] = "플라스마 포격으로 넓은 지역을 제압합니다. (Gauntlet)",
    ["armham"] = "경량 플라스마포로 지상 병력을 공격합니다. (Mace)",
    ["armhawk"] = "레이더를 피해 적 항공기를 기습합니다. (Highwind)",
    ["armhlt"] = "고출력 레이저로 지상군의 접근을 막습니다. (Overwatch)",
    ["armhp"] = "육지와 수면을 오가는 호버크래프트를 생산합니다.",
    ["armhvytrans"] = "무거운 지상 유닛을 공중으로 수송합니다. (Osprey)",
    ["armjam"] = "적 레이더를 교란해 주변 아군을 숨기는 차량입니다. (Umbra)",
    ["armjamt"] = "적 레이더를 교란해 주변 아군을 숨깁니다. (Sneaky Pete)",
    ["armjanus"] = "쌍열 로켓 발사기로 지상군을 공격합니다. (Janus)",
    ["armjeth"] = "물속을 건너 이동할 수 있는 미사일 대공 봇입니다. (Crossbow)",
    ["armjuno"] = "레이더와 교란기, 지뢰밭, 정찰 유닛 무리를 미사일로 제거합니다. (Juno)",
    ["armkam"] = "근거리에서 플라스마포를 연사하는 경량 건십입니다. (Banshee)",
    ["armkraken"] = "해상에 설치하는 속사 가우스포입니다. (Gorgon)",
    ["armlab"] = "보병 봇과 건설 봇 등 1단계 봇을 생산합니다.",
    ["armlance"] = "유도 어뢰를 투하해 적 함정을 공격하는 뇌격기입니다. (Cormorant)",
    ["armlatnk"] = "가까운 적에게 전격을 가하고 대공 미사일로 적기를 요격합니다. (Jaguar)",
    ["armliche"] = "전술 핵 유도 미사일로 적진을 공격하는 폭격기입니다. (Liche)",
    ["armlichet4"] = "주요 목표에 핵폭탄을 투하하는 전략 폭격기입니다. (Epic Liche)",
    ["armllt"] = "접근하는 지상군을 레이저로 공격하는 소형 방어탑입니다. (Sentry)",
    ["armlship"] = "전격과 대공 미사일로 무장한 고속 기습함입니다. (Maelstrom)",
    ["armlun"] = "로켓과 수중포, 폭뢰를 갖춘 중무장 호버 전차입니다. (Lunkhead)",
    ["armlunchbox"] = "험지를 넘나들며 장거리 플라스마 중포로 화력을 지원합니다. (Lunchbox)",
    ["armlwall"] = "지면에서 솟아올라 적에게 전격을 연속으로 가합니다. (Dragon's Fury)",
    ["armmakr"] = "최대 가동 시 초당 에너지 70을 금속 1로 바꿉니다.",
    ["armmanni"] = "전선을 따라 이동하며 타키온 광선을 발사합니다. (Starlight)",
    ["armmar"] = "가우스포와 대공 미사일을 갖춘 수륙양용 돌격 메크입니다. (Marauder)",
    ["armmark"] = "부대를 따라가며 시야 밖의 적을 탐지하는 레이더 봇입니다. (Compass)",
    ["armmart"] = "장거리 플라스마포로 전선을 지원하는 자주포입니다. (Mauser)",
    ["armmav"] = "자가 수리하는 견제 봇입니다. 경험치에 따라 사거리가 늘어납니다. (Gunslinger)",
    ["armmeatball"] = "가우스포와 장거리 플라스마포를 갖춘 수륙양용 돌격 메크입니다. (Meatball)",
    ["armmercury"] = "장거리 대공 미사일로 멀리 있는 적기를 요격합니다. (Mercury)",
    ["armmerl"] = "적 레이더를 피해 로켓으로 고정 방어 시설을 공략합니다. (Ambassador)",
    ["armmex"] = "금속 매장지에 건설하면 자동으로 금속을 채굴합니다.",
    ["armmh"] = "육지와 수면에서 로켓으로 원거리 공격을 지원합니다. (Possum)",
    ["armmine1"] = "적이 접근하면 폭발하는 소형 지뢰입니다.",
    ["armmine2"] = "적이 접근하면 폭발하는 중형 지뢰입니다.",
    ["armmine3"] = "적이 접근하면 폭발하는 대형 지뢰입니다.",
    ["armminivulc"] = "장거리에서 플라스마탄을 연사하는 소형 포대입니다. (Mini Ragnarok)",
    ["armmls"] = "해상 시설 건설과 함선 수리를 지원합니다. (Voyager)",
    ["armmlv"] = "적 레이더를 피해 지뢰를 설치하거나 제거합니다. (Groundhog)",
    ["armmmkr"] = "최대 가동 시 초당 에너지 600을 금속 10.3으로 바꿉니다.",
    ["armmmkrt3"] = "최대 가동 시 초당 에너지 6,000을 금속 120으로 바꿉니다. 파괴 시 폭발 위험",
    ["armmoho"] = "금속 채굴량과 저장 한도를 늘립니다.",
    ["armmship"] = "장거리 미사일과 대공 미사일을 갖춘 순양함입니다. (Longbow)",
    ["armmstor"] = "금속 저장 한도를 3,000만큼 늘립니다.",
    ["armmygalomorph"] = "플라스마 무기로 적의 허점을 노리는 변종입니다. (Mygalomorph)",
    ["armnanotc"] = "넓은 범위에서 건설과 공장 생산을 돕고 아군을 수리합니다.",
    ["armnanotc2plat"] = "더 넓은 범위에서 건설과 공장 생산을 돕고 아군을 수리합니다.",
    ["armnanotcplat"] = "넓은 범위에서 건설과 공장 생산을 돕고 아군을 수리합니다.",
    ["armnanotct2"] = "더 넓은 범위에서 건설과 공장 생산을 돕고 아군을 수리합니다.",
    ["armnavaldefturret"] = "쌍열 가우스포로 적 함정의 접근을 막습니다. (Cauteriser)",
    ["armobli"] = "고출력 타키온 광선으로 적의 중장갑 전력을 저지합니다.",
    ["armpb"] = "지면에서 솟아올라 가우스포로 적을 공격합니다. (Pit Bull)",
    ["armpeep"] = "상공에서 넓은 지역을 정찰합니다. (Blink)",
    ["armpincer"] = "물속을 건너 적의 측면을 기습하는 경전차입니다. (Pincer)",
    ["armplat"] = "수면에서 이착륙하는 항공기를 생산합니다.",
    ["armpnix"] = "주요 시설에 대형 충격탄을 투하하는 전략 폭격기입니다. (Blizzard)",
    ["armprowl"] = "쌍열 가우스포와 대공 미사일을 갖춘 전차입니다. (Prowler)",
    ["armpship"] = "장거리 플라스마포로 공격을 지원하는 돌격 호위함입니다. (Ellysaw)",
    ["armpshipt3"] = "4연장 개틀링 레이저를 갖춘 돌격함입니다. (Epic Ellysaw)",
    ["armpt"] = "적 레이더에 잡히지 않으며 대공 미사일과 소나를 갖춘 경비정입니다. (Skater)",
    ["armptt2"] = "폭뢰로 잠수함을 공격하고 대공 미사일로 적기를 요격합니다. (Epic Skater)",
    ["armpw"] = "근거리에서 플라스마포를 연사하는 고속 보병 봇입니다. (Pawn)",
    ["armpw_wings"] = "포로 쏘아 올린 폰이 착지할 때 떨어져 나가는 날개입니다. (Pawn Wings)",
    ["armpwt4"] = "물속을 건너 적진을 기습하는 고속 보병 봇입니다. (Epic Pawn)",
    ["armrad"] = "시야 밖에서 접근하는 적을 레이더로 탐지합니다.",
    ["armrattet4"] = "물속을 건너 밀집한 적을 제압하는 초중전차입니다. (Ratte)",
    ["armraz"] = "근거리에서 관통 레이저를 연사하는 전투 메크입니다. (Razorback)",
    ["armrecl"] = "가라앉은 잔해에서 유닛을 복구하는 잠수함입니다. (Grim Reaper)",
    ["armrectr"] = "적 레이더에 잡히지 않으며 아군을 수리하고 잔해를 복구하거나 회수합니다. (Lazarus)",
    ["armrespawn"] = "매우 넓은 범위에서 건설과 공장 생산을 돕고 아군을 수리합니다.",
    ["armrl"] = "대공 미사일로 적기를 요격하는 소형 방어탑입니다. (Nettle)",
    ["armrock"] = "고정 방어 시설을 공격하는 데 유리한 로켓 봇입니다. (Rocketeer)",
    ["armroy"] = "장거리 플라스마포와 대잠 폭뢰를 갖춘 구축함입니다. (Corsair)",
    ["armsaber"] = "수면에서 이착륙하며 아군에게 화력을 지원합니다. (Sabre)",
    ["armsam"] = "지상과 공중의 적을 모두 공격할 수 있는 미사일 트럭입니다. (Whistler)",
    ["armsat"] = "인공위성",
    ["armsb"] = "수면에서 이착륙하며 적진에 폭탄을 투하합니다. (Tsunami)",
    ["armscab"] = "험지를 넘어 이동하며 핵미사일을 요격합니다. (Umbrella)",
    ["armscavengerbossv2"] = "이런, 우린 다 죽었어.",
    ["armsd"] = "스텔스 유닛, 은폐 중인 유닛, 레이더 교란 유닛의 대략적인 위치를 탐지합니다. (Tracer)",
    ["armseadragon"] = "수중에서 대륙간 핵미사일을 발사하는 잠수함입니다. (Seadragon)",
    ["armseap"] = "공중에서 적 함정에 유도 어뢰를 발사하는 건십입니다. (Puffin)",
    ["armseer"] = "레이더를 탑재한 차량으로 시야 밖의 적을 탐지합니다. (Prophet)",
    ["armsehak"] = "고급 레이더와 소나로 적을 탐지하는 정찰기입니다. (Horizon)",
    ["armserp"] = "장거리에서 유도 어뢰로 적 함정을 공격하는 잠수함입니다. (Serpent)",
    ["armserpt3"] = "유도 어뢰로 여러 표적을 동시에 공격하는 잠수함입니다. (Epic Serpent)",
    ["armsfig"] = "무리를 지어 공대공 미사일로 공격하는 수상 전투기입니다. (Cyclone)",
    ["armsfig2"] = "범위 공격으로 밀집한 적기를 상대하는 대형 수상 전투기입니다. (Cyclone)",
    ["armsh"] = "육지와 수면을 빠르게 오가며 근접 레이저로 기습합니다. (Seeker)",
    ["armshltx"] = "실험형 유닛을 생산합니다.",
    ["armshltxuw"] = "대형 수륙양용 유닛을 생산합니다.",
    ["armshockwave"] = "EMP 포탑으로 적을 마비시키는 고급 금속 채굴기입니다. (Shockwave)",
    ["armsilo"] = "대륙간 핵미사일을 비축해 멀리 있는 적 기지를 공격합니다. (Armageddon)",
    ["armsjam"] = "적 레이더를 교란해 아군 함대의 위치를 숨깁니다. (Bermuda)",
    ["armsnipe"] = "멀리서 중요한 표적을 골라 정밀 사격합니다. (Sharpshooter)",
    ["armsolar"] = "풍속과 관계없이 초당 에너지 20을 생산합니다.",
    ["armsonar"] = "소나로 수상 함선과 수중 유닛을 탐지합니다.",
    ["armspid"] = "가파른 지형을 오르는 거미 봇입니다. 근거리 EMP 공격과 잔해 회수가 가능합니다. (Webber)",
    ["armsptk"] = "가파른 지형을 오르며 로켓을 곡사하는 거미 봇입니다. (Recluse)",
    ["armsptkt4"] = "험지와 물속을 오가며 로켓을 곡사하는 거미 봇입니다. (Epic Recluse)",
    ["armspy"] = "레이더와 소나에 잡히지 않는 첩보 봇입니다. 은폐와 EMP 자폭이 가능합니다. (Ghost)",
    ["armstil"] = "EMP 폭탄을 투하해 범위 안의 적을 마비시킵니다. (Stiletto)",
    ["armstump"] = "플라스마포로 방어선을 돌파하는 중형 돌격 전차입니다. (Stout)",
    ["armsub"] = "수중에서 경어뢰로 적 함정을 공격하는 잠수함입니다. (Eel)",
    ["armsubk"] = "빠르게 접근해 관통 어뢰를 발사하는 돌격 잠수함입니다. (Barracuda)",
    ["armsy"] = "초계함과 건설선 등 1단계 함선을 건조합니다.",
    ["armtarg"] = "여러 기를 지을수록 레이더 조준 오차가 줄어듭니다. (Pinpointer)",
    ["armtdrone"] = "폭뢰를 투하해 물속의 적을 공격합니다.",
    ["armthor"] = "EMP 로켓과 전격포를 갖춘 실험형 전차입니다. (Thor)",
    ["armthund"] = "지상 목표에 경량 충격탄을 투하하는 폭격기입니다. (Stormbringer)",
    ["armthundt4"] = "융단 폭격을 가하는 실험형 폭격기입니다. (Epic Stormbringer)",
    ["armtide"] = "초당 에너지 생산량은 지도의 조력 수치와 같습니다.",
    ["armtl"] = "어뢰로 접근하는 함선과 잠수함을 공격합니다. (Harpoon)",
    ["armtorps"] = "어뢰를 발사해 적 함정을 공격하는 소형 함정입니다.",
    ["armtrident"] = "폭뢰를 투하하는 드론으로 잠수함을 상대합니다. (Trident)",
    ["armuwadves"] = "에너지 저장 한도를 40,000만큼 늘립니다.",
    ["armuwadvms"] = "금속 저장 한도를 10,000만큼 늘립니다.",
    ["armuwageo"] = "지열 분출구에서 초당 에너지 1,250을 생산합니다. 파괴 시 폭발 위험",
    ["armuwes"] = "에너지 저장 한도를 6,000만큼 늘립니다.",
    ["armuwfus"] = "초당 에너지 1,200을 생산합니다.",
    ["armuwgeo"] = "지열 분출구에서 초당 에너지 300을 생산합니다.",
    ["armuwmme"] = "해저 매장지에서 금속을 더 많이 채굴하고 저장 한도도 늘립니다.",
    ["armuwmmm"] = "최대 가동 시 초당 에너지 600을 금속 10.3으로 바꿉니다.",
    ["armuwms"] = "금속 저장 한도를 3,000만큼 늘립니다.",
    ["armvader"] = "육지와 물속을 굴러다니며 적을 폭파하는 자폭 유닛입니다. (Tumbleweed)",
    ["armvadert4"] = "물속을 건너 적진에서 핵폭발을 일으킵니다. (Epic Tumbleweed)",
    ["armvang"] = "험지를 넘나들며 장거리 플라스마 중포로 화력을 지원합니다. (Vanguard)",
    ["armveil"] = "장거리 교란기로 넓은 범위의 아군을 적 레이더에서 숨깁니다. (Veil)",
    ["armvp"] = "정찰차부터 전차까지 1단계 차량을 생산합니다.",
    ["armvulc"] = "멀리서 플라스마 포탄을 연속으로 발사합니다. (Ragnarok)",
    ["armwar"] = "쌍열 레이저로 몰려오는 적을 막는 근접 전투 봇입니다. (Centurion)",
    ["armwin"] = "풍속에 따라 초당 에너지 생산량이 달라집니다.",
    ["armwint2"] = "풍속에 따라 초당 에너지 생산량이 달라집니다.",
    ["armyork"] = "지상군을 따라가며 대공포와 미사일로 적기를 요격합니다. (Shredder)",
    ["armzapper"] = "EMP로 적을 일시적으로 마비시키는 경차량입니다. (Zapper)",
    ["armzeus"] = "적진에 파고들어 근거리에서 전격을 가하는 돌격 봇입니다. (Welder)",
    ["ceg_test_projectile_unit"] = "발사체의 시각 효과를 확인하는 테스트 유닛",
    ["chip"] = "칩",
    ["comeffigy"] = "사령관이 죽으면 분신상을 소모해 그 자리에 부활합니다. 하나만 지으세요.",
    ["coraak"] = "대공포와 미사일을 갖춘 중무장 수륙양용 봇입니다. (Manticore)",
    ["coraap"] = "고급 전투기와 폭격기 등 2단계 항공기를 생산합니다.",
    ["coraca"] = "공중에서 2단계 시설을 짓고 아군을 수리합니다.",
    ["corack"] = "2단계 시설을 짓고 아군 유닛을 수리합니다.",
    ["coracsub"] = "수중에서 2단계 시설을 짓고 아군을 수리합니다.",
    ["coracv"] = "2단계 시설을 짓고 아군 유닛을 수리합니다.",
    ["coradvsol"] = "풍속과 관계없이 초당 에너지 80을 생산합니다.",
    ["corafus"] = "초당 에너지 3,000을 생산합니다. 파괴 시 폭발 위험",
    ["corafust3"] = "초당 에너지 30,000을 생산합니다. 파괴 시 대폭발 위험",
    ["corageo"] = "지열 분출구에서 초당 에너지 1,250을 생산합니다. 파괴 시 폭발 위험",
    ["corah"] = "육지와 수면을 오가며 적 항공기를 요격합니다. (Birdeater)",
    ["corak"] = "레이저로 무장한 고속 보병 봇입니다. (Grunt)",
    ["corakt4"] = "물속을 건너 적진을 기습하는 고속 보병 봇입니다. (Epic Grunt)",
    ["coralab"] = "고급 전투 봇과 건설 봇 등 2단계 봇을 생산합니다.",
    ["coramph"] = "레이저와 어뢰로 무장한 수륙양용 봇입니다. (Duck)",
    ["coramsub"] = "수륙양용 유닛과 수중 유닛을 생산합니다.",
    ["coranavaldefturret"] = "블라스터와 플라스마포로 적 함정의 접근을 막습니다. (Orthrus)",
    ["corantiship"] = "핵 요격과 발전을 겸하는 레이더·소나 탑재 지원함입니다. (Oasis)",
    ["corap"] = "전투기와 폭격기 등 1단계 항공기를 생산합니다.",
    ["corape"] = "상공에서 파편 미사일로 지상군을 지원합니다. (Wasp)",
    ["corapt3"] = "실험형 항공기를 생산합니다.",
    ["corarad"] = "장거리 레이더로 먼 곳에서 접근하는 적을 탐지합니다.",
    ["corarch"] = "함대를 호위하며 대공포와 미사일로 적기를 요격합니다. (Arrow Storm)",
    ["corarmag"] = "고출력 에너지 무기로 적의 진격을 저지합니다.",
    ["corason"] = "장거리 소나로 넓은 해역의 적을 탐지합니다.",
    ["corassistdrone"] = "공중에서 아군의 건설 작업을 돕습니다.",
    ["corassistdrone_land"] = "건설 현장으로 이동해 아군의 건설을 돕습니다.",
    ["corasy"] = "전함을 비롯한 2단계 함선을 건조합니다.",
    ["coratl"] = "장거리 어뢰로 함선과 잠수함의 접근을 막습니다. (Lamprey)",
    ["coravp"] = "중장갑 전차 등 2단계 차량을 생산합니다.",
    ["corawac"] = "상공에서 레이더와 소나로 적을 탐지합니다. (Condor)",
    ["corban"] = "미사일로 화력을 지원하는 중전차입니다. (Banisher)",
    ["corbats"] = "함포와 레이저로 적 함대와 해안 시설을 공격합니다. (Despot)",
    ["corbhmth"] = "지열 분출구에 건설해 플라스마 포탄을 발사합니다. (Cerberus)",
    ["corblackhy"] = "함포와 레이저, 대공 미사일로 무장한 기함입니다. (Black Hydra)",
    ["corbuzz"] = "멀리서 플라스마 포탄을 연속으로 발사합니다. (Calamity)",
    ["corbw"] = "적을 일시적으로 마비시키는 소형 드론입니다. (Shuriken)",
    ["corca"] = "공중에서 1단계 시설을 짓고 아군을 수리합니다.",
    ["corcan"] = "장갑을 앞세워 레이저로 공격하는 돌격 봇입니다. (Sumo)",
    ["corcarry"] = "적 핵미사일을 요격할 수 있는 항공모함입니다. (Oasis)",
    ["corcat"] = "강력한 로켓으로 아군의 진격을 지원합니다. (Catapult)",
    ["corch"] = "육지와 수면을 오가며 1단계 시설을 짓고 아군을 수리합니다.",
    ["corck"] = "1단계 시설을 짓고 아군 유닛을 수리합니다.",
    ["corcom"] = "기지 건설·아군 수리·분해포 공격",
    ["corcomboss"] = "이런, 우린 다 죽었어.",
    ["corcomlvl10"] = "최전선에서 직접 싸우는 데 특화된 사령관입니다.",
    ["corcomlvl2"] = "플라스마 방어막과 분해포를 갖춘 사령관입니다.",
    ["corcomlvl3"] = "최전선에서 직접 싸우는 데 특화된 사령관입니다.",
    ["corcomlvl4"] = "최전선에서 직접 싸우는 데 특화된 사령관입니다.",
    ["corcomlvl5"] = "최전선에서 직접 싸우는 데 특화된 사령관입니다.",
    ["corcomlvl6"] = "최전선에서 직접 싸우는 데 특화된 사령관입니다.",
    ["corcomlvl7"] = "최전선에서 직접 싸우는 데 특화된 사령관입니다.",
    ["corcomlvl8"] = "최전선에서 직접 싸우는 데 특화된 사령관입니다.",
    ["corcomlvl9"] = "최전선에서 직접 싸우는 데 특화된 사령관입니다.",
    ["corcrash"] = "물속을 건너 이동할 수 있는 미사일 대공 봇입니다. (Trasher)",
    ["corcrus"] = "레이저와 대잠 폭뢰를 갖춘 순양함입니다. (Buccaneer)",
    ["corcrw"] = "고출력 레이저로 지상군을 공격하는 비행 요새입니다. (Archaic Dragon)",
    ["corcrwh"] = "레이저와 화염방사기, 대공 미사일을 갖춘 비행 요새입니다. (Dragon)",
    ["corcrwt4"] = "레이저와 화염방사기, 대공 미사일을 갖춘 비행 요새입니다. (Epic Dragon)",
    ["corcs"] = "해상에서 1단계 시설을 짓고 아군을 수리합니다.",
    ["corcsa"] = "수면에 착륙할 수 있으며 1단계 시설을 짓고 아군을 수리합니다.",
    ["corcut"] = "수면에서 이착륙하며 아군에게 화력을 지원합니다. (Cutlass)",
    ["corcv"] = "1단계 시설을 짓고 아군 유닛을 수리합니다.",
    ["cordeadeye"] = "대형 블라스터로 무장한 전투 봇입니다. (Deadeye)",
    ["cordecom"] = "진짜 사령관을 흉내 내 적의 공격을 유인합니다.",
    ["cordemon"] = "장거리 화염방사기로 넓은 지역을 휩쓰는 메크입니다. (Demon)",
    ["cordesolator"] = "수중에서 대륙간 핵미사일을 발사하는 잠수함입니다. (Desolator)",
    ["cordl"] = "해안에서 폭뢰를 발사해 적 함정의 접근을 막습니다. (Jellyfish)",
    ["cordoom"] = "타키온 광선과 레이저로 접근하는 적을 공격합니다. (Bulwark)",
    ["cordoomt3"] = "강력한 열선과 타키온 광선으로 적의 진격을 저지합니다. (Epic Bulwark)",
    ["cordrag"] = "지상 유닛의 진로를 막아 우회를 유도합니다. (Dragon's Teeth)",
    ["cordrone"] = "모함에서 출격해 주변의 적을 공격합니다.",
    ["cordronecarry"] = "드론을 출격시켜 주변의 적을 공격합니다. (Disperser)",
    ["cordronecarryair"] = "드론을 출격시켜 주변의 적을 공격합니다. (Disperser Omni)",
    ["cordroneold"] = "모함에서 출격해 주변의 적을 공격합니다.",
    ["cords"] = "폭탄으로 적을 공격합니다. (Disgruntler)",
    ["corenaa"] = "해상에서 대공 포탄을 터뜨려 적기를 공격합니다. (Naval Birdshot)",
    ["corerad"] = "중거리에서 미사일로 적 항공기를 요격합니다. (Eradicator)",
    ["corestor"] = "에너지 저장 한도를 6,000만큼 늘립니다.",
    ["coresupp"] = "함포로 해상 전투를 지원하는 소형 함선입니다. (Supporter)",
    ["coresuppt3"] = "강력한 열선을 앞세워 돌파하는 전함입니다. (Adjudicator)",
    ["coreter"] = "적 레이더를 교란해 주변 아군을 숨기는 차량입니다. (Obscurer)",
    ["corexp"] = "금속을 채굴하며 레이저로 접근하는 적을 공격합니다. (Exploiter)",
    ["coreyes"] = "기지 주변의 시야를 확보해 적의 접근을 감시합니다. (Beholder)",
    ["corfast"] = "전방에서 방어 시설을 짓고 아군을 수리합니다. (Twitcher)",
    ["corfatf"] = "레이더로 포착한 적을 조준할 때 오차를 줄입니다.",
    ["corfav"] = "레이저로 무장한 소형 정찰 차량입니다. (Rascal)",
    ["corfblackhyt4"] = "수직 이착륙 추진기를 단 기함… 잠깐, 뭐라고? (Flying Black Hydra)",
    ["corfdoom"] = "플라스마포와 레이저로 해상 시설을 방어합니다. (Devastator)",
    ["corfdrag"] = "바다에 장벽을 세워 함선의 진로를 막습니다. (Shark's Teeth)",
    ["corfgate"] = "플라스마 포탄을 튕겨 내는 해상 방어막입니다. (Atoll)",
    ["corfhlt"] = "해상에 설치하는 고출력 레이저 방어탑입니다. (Coral)",
    ["corfhp"] = "육지와 수면을 오가는 호버크래프트를 생산합니다.",
    ["corfink"] = "상공에서 넓은 지역을 정찰합니다. (Finch)",
    ["corflak"] = "공중에서 포탄을 터뜨려 적 항공기를 공격합니다. (Birdshot)",
    ["corfmd"] = "요격 미사일을 비축해 적 핵미사일을 격추합니다. (Prevailer)",
    ["corfmine3"] = "해상에 설치해 접근하는 적 함정에 큰 피해를 줍니다.",
    ["corfmkr"] = "최대 가동 시 초당 에너지 70을 금속 1로 바꿉니다.",
    ["corforge"] = "전선에서 건설과 수리를 돕는 화염방사기 장착 공병입니다. (Smithy)",
    ["corfort"] = "튼튼한 방벽으로 적 지상군의 진로를 막습니다.",
    ["corfrad"] = "레이더와 소나로 육지와 바다에서 접근하는 적을 탐지합니다.",
    ["corfrock"] = "해상에서 대공 미사일로 적 항공기를 요격합니다. (Janitor)",
    ["corfrt"] = "해상 시설을 적의 공습으로부터 지킵니다. (Slingshot)",
    ["corfship"] = "화염방사기로 몰려오는 적을 제압하는 함선입니다. (Brimstone)",
    ["corftiger"] = "열선으로 무장한 주력 전차입니다. (Heat Tiger)",
    ["corfus"] = "초당 에너지 850을 생산합니다.",
    ["corgant"] = "실험형 유닛을 생산합니다.",
    ["corgantuw"] = "대형 수륙양용 유닛을 생산합니다.",
    ["corgarp"] = "물속을 건너 적의 측면을 기습하는 경전차입니다. (Garpike)",
    ["corgate"] = "플라스마 포탄을 튕겨 내 주변 아군을 보호합니다. (Overseer)",
    ["corgatet3"] = "일부 소형 에너지 무기의 공격을 막습니다. (Sanctuary)",
    ["corgator"] = "기동력을 살려 적의 측면을 노리는 경전차입니다. (Incisor)",
    ["corgatreap"] = "고출력 레이저로 방어선을 돌파하는 중전차입니다. (Laser Tiger)",
    ["corgeo"] = "지열 분출구에서 초당 에너지 300을 생산합니다.",
    ["corgol"] = "두꺼운 장갑과 중포로 전선을 돌파하는 초중전차입니다. (Tzar)",
    ["corgolt4"] = "물속을 건너 강력한 화력으로 돌파하는 초중전차입니다. (Epic Tzar)",
    ["corgplat"] = "플라스마탄으로 접근하는 적을 막는 소형 방어포입니다.",
    ["corhal"] = "고출력 레이저로 방어선을 돌파하는 돌격 호버 전차입니다. (Halberd)",
    ["corhllllt"] = "레이저포 네 문으로 가까이 다가오는 적을 막습니다. (Quad Guard)",
    ["corhllt"] = "쌍열 레이저로 몰려오는 적을 제압합니다. (Twin Guard)",
    ["corhlt"] = "고출력 레이저로 지상군의 접근을 막습니다. (Warden)",
    ["corhltfus"] = "레이저로 주변을 방어하는 핵융합로입니다. (Overlord)",
    ["corhp"] = "육지와 수면을 오가는 호버크래프트를 생산합니다.",
    ["corhrk"] = "강력한 로켓으로 아군의 진격을 지원합니다. (Arbiter)",
    ["corhunt"] = "고급 레이더와 소나로 적을 탐지하는 정찰기입니다. (Watcher)",
    ["corhurc"] = "주요 시설에 대형 소이탄을 투하하는 전략 폭격기입니다. (Hailstorm)",
    ["corhvytrans"] = "무거운 지상 유닛을 공중으로 수송합니다. (Hephaestus)",
    ["corint"] = "먼 거리에서 플라스마 포탄으로 적 기지를 포격합니다. (Basilisk)",
    ["corjamt"] = "가까운 아군을 적 레이더에서 숨깁니다. (Castro)",
    ["corjugg"] = "가우스포와 레이저를 갖춘 저속 이동식 중포탑입니다. (Behemoth)",
    ["corjuno"] = "레이더와 교란기, 지뢰밭, 정찰 유닛 무리를 미사일로 제거합니다. (Juno)",
    ["corkarg"] = "험지를 넘어 로켓과 미사일로 공격하는 돌격 메크입니다. (Karganeth)",
    ["corkarganetht4"] = "산과 물을 건너 적진을 파고드는 돌격 메크입니다. (Epic Karganeth)",
    ["corkark"] = "두 종류의 무기를 갖춘 중형 보병 봇입니다. (Archaic Karkinos)",
    ["corkorg"] = "진압포와 열선, 로켓으로 방어선을 돌파하는 실험형 봇입니다. (Juggernaut)",
    ["corlab"] = "보병 봇과 건설 봇 등 1단계 봇을 생산합니다.",
    ["corlevlr"] = "한꺼번에 몰려오는 적을 제압하는 전차입니다. (Pounder)",
    ["corllt"] = "접근하는 지상군을 레이저로 공격하는 소형 방어탑입니다. (Guard)",
    ["cormabm"] = "전선을 따라 이동하며 핵미사일을 요격합니다. (Saviour)",
    ["cormadsam"] = "장갑을 두른 포대에서 대공 미사일을 발사합니다. (SAM)",
    ["cormakr"] = "최대 가동 시 초당 에너지 70을 금속 1로 바꿉니다.",
    ["cormando"] = "레이더를 피해 적진에 투입하는 공수 봇입니다. (Commando)",
    ["cormandot4"] = "은폐와 교란 작전에 특화된 수륙양용 공수 봇입니다. (Epic Commando)",
    ["cormart"] = "플라스마포로 전선을 지원하는 자주포입니다. (Quaker)",
    ["cormaw"] = "땅속에 숨어 있다가 다가오는 적에게 화염을 뿜습니다. (Dragon's Maw)",
    ["cormex"] = "금속 매장지에 건설하면 자동으로 금속을 채굴합니다.",
    ["cormexp"] = "레이저와 미사일을 갖춘 고급 금속 채굴기입니다. (Advanced Exploiter)",
    ["cormh"] = "육지와 수면에서 로켓으로 원거리 공격을 지원합니다. (Mangonel)",
    ["cormine1"] = "적이 접근하면 폭발하는 소형 지뢰입니다.",
    ["cormine2"] = "적이 접근하면 폭발하는 중형 지뢰입니다.",
    ["cormine3"] = "적이 접근하면 폭발하는 대형 지뢰입니다.",
    ["cormine4"] = "적이 접근하면 폭발하는 중형 지뢰입니다.",
    ["corminibuzz"] = "장거리에서 플라스마탄을 연사하는 소형 포대입니다. (Mini Calamity)",
    ["cormist"] = "지상과 공중의 적을 모두 공격할 수 있는 미사일 트럭입니다. (Lasher)",
    ["cormls"] = "해상 시설 건설과 함선 수리를 지원합니다. (Pathfinder)",
    ["cormlv"] = "적 레이더를 피해 지뢰를 설치하거나 제거합니다. (Trapper)",
    ["cormmkr"] = "최대 가동 시 초당 에너지 600을 금속 10.3으로 바꿉니다.",
    ["cormmkrt3"] = "최대 가동 시 초당 에너지 6,000을 금속 120으로 바꿉니다. 파괴 시 폭발 위험",
    ["cormoho"] = "금속 채굴량과 저장 한도를 늘립니다.",
    ["cormort"] = "전선을 따라 이동하며 박격포로 화력을 지원합니다. (Sheldon)",
    ["cormship"] = "장거리 순항 미사일과 대공 미사일을 발사합니다. (Messenger)",
    ["cormstor"] = "금속 저장 한도를 3,000만큼 늘립니다.",
    ["cormuskrat"] = "육지와 물속을 오가며 건설을 지원합니다. (Muskrat)",
    ["cormwall"] = "지면에서 솟아올라 로켓을 연속으로 발사합니다. (Dragon's Rage)",
    ["cornanotc"] = "넓은 범위에서 건설과 공장 생산을 돕고 아군을 수리합니다.",
    ["cornanotc2plat"] = "더 넓은 범위에서 건설과 공장 생산을 돕고 아군을 수리합니다.",
    ["cornanotcplat"] = "넓은 범위에서 건설과 공장 생산을 돕고 아군을 수리합니다.",
    ["cornanotct2"] = "더 넓은 범위에서 건설과 공장 생산을 돕고 아군을 수리합니다.",
    ["cornavaldefturret"] = "강력한 플라스마 폭발로 적 함정을 공격합니다. (Cyclops)",
    ["cornecro"] = "적 레이더에 잡히지 않으며 아군을 수리하고 잔해를 복구하거나 회수합니다. (Graverobber)",
    ["corobligator"] = "중무장 미사일 포대로 멀리 있는 적을 공격합니다. (Obligator)",
    ["coronager"] = "수중에서 장거리 미사일로 해안의 적을 공격하는 잠수함입니다. (Onager)",
    ["corparrow"] = "물속을 건널 수 있는 초중전차입니다. (Poison Arrow)",
    ["corphantom"] = "물과 육지를 오가며 레이더를 피해 정찰합니다. (Phantom)",
    ["corplat"] = "수면에서 이착륙하는 항공기를 생산합니다.",
    ["corprince"] = "장거리 플라스마 함포와 대공포를 갖춘 중무장 포격함입니다. (Black Prince)",
    ["corprinter"] = "장갑을 갖추고 전선에서 건설과 수리를 지원합니다. (Printer)",
    ["corpship"] = "함포를 앞세워 돌격하는 호위함입니다. (Riptide)",
    ["corpt"] = "대공 미사일과 소나를 갖춘 미사일 초계함입니다. (Herring)",
    ["corpun"] = "플라스마 포격으로 넓은 지역을 제압합니다. (Agitator)",
    ["corpyro"] = "화염방사기로 적진을 휩쓰는 고속 돌격 봇입니다. (Fiend)",
    ["corrad"] = "시야 밖에서 접근하는 적을 레이더로 탐지합니다.",
    ["corraid"] = "경포를 앞세워 방어선을 돌파하는 중형 돌격 전차입니다. (Brute)",
    ["correap"] = "플라스마포를 앞세워 전선을 돌파하는 중전차입니다. (Tiger)",
    ["correcl"] = "가라앉은 잔해에서 유닛을 복구하는 잠수함입니다. (Death Cavalry)",
    ["correspawn"] = "매우 넓은 범위에서 건설과 공장 생산을 돕고 아군을 수리합니다.",
    ["corrl"] = "대공 미사일로 적기를 요격하는 소형 방어탑입니다. (Thistle)",
    ["corroach"] = "물속을 건너 적에게 접근한 뒤 자폭합니다. (Bedbug)",
    ["corroy"] = "중포와 대잠 폭뢰를 갖춘 구축함입니다. (Oppressor)",
    ["corsala"] = "물속을 건너 열선으로 공격하는 중형 전차입니다. (Salamander)",
    ["corsat"] = "인공위성",
    ["corsb"] = "수면에서 이착륙하며 적진에 폭탄을 투하합니다. (Dam Buster)",
    ["corscavdrag"] = "지상 유닛의 진로를 막아 우회를 유도합니다. (Dragon's Teeth)",
    ["corscavdtf"] = "땅속에 숨어 있다가 다가오는 적에게 화염을 뿜습니다. (Dragon's Maw)",
    ["corscavdtl"] = "땅속에 숨어 있다가 접근하는 적에게 전격을 가합니다. (Dragon's Claw)",
    ["corscavdtm"] = "지면에서 솟아올라 미사일을 발사합니다.",
    ["corscavfort"] = "튼튼한 방벽으로 적 지상군의 진로를 막습니다.",
    ["corscreamer"] = "장거리 대공 미사일로 멀리 있는 적기를 요격합니다. (Screamer)",
    ["corsd"] = "스텔스 유닛, 은폐 중인 유닛, 레이더 교란 유닛의 대략적인 위치를 탐지합니다. (Nemesis)",
    ["corseah"] = "지상 유닛을 적진에 투입하는 대형 수송기입니다. (Skyhook)",
    ["corseal"] = "물속을 건널 수 있는 중형 전차입니다. (Alligator)",
    ["corseap"] = "공중에서 적 함정에 유도 어뢰를 발사하는 건십입니다. (Monsoon)",
    ["corsent"] = "지상군을 따라가며 대공포와 미사일로 적기를 요격합니다. (Fury)",
    ["corsentinel"] = "폭뢰를 투하하는 드론으로 잠수함을 상대합니다. (Sentinel)",
    ["corsfig"] = "무리를 지어 공대공 미사일로 공격하는 수상 전투기입니다. (Bat)",
    ["corsfig2"] = "범위 공격으로 밀집한 적기를 상대하는 대형 수상 전투기입니다. (Bat)",
    ["corsh"] = "육지와 수면을 빠르게 오가며 근접 레이저로 기습합니다. (Goon)",
    ["corshad"] = "지상 목표에 소이탄을 투하하는 폭격기입니다. (Whirlwind)",
    ["corshark"] = "빠르게 접근해 관통 어뢰를 발사하는 돌격 잠수함입니다. (Predator)",
    ["corshiva"] = "중포와 로켓으로 방어 시설을 공격하는 수륙양용 공성 메크입니다. (Shiva)",
    ["corshroud"] = "장거리 교란기로 넓은 범위의 아군을 적 레이더에서 숨깁니다. (Shroud)",
    ["corsiegebreaker"] = "장거리 이온 가속기를 갖춘 중무장 구축전차입니다. (Siegebreaker)",
    ["corsilo"] = "대륙간 핵미사일을 비축해 멀리 있는 적 기지를 공격합니다. (Apocalypse)",
    ["corsjam"] = "적 레이더를 교란해 아군 함대의 위치를 숨깁니다. (Phantasm)",
    ["corsktl"] = "물속을 건너 적진 깊숙이 침투한 뒤 자폭합니다. (Skuttle)",
    ["corslrpc"] = "원거리에서 플라스마 포격으로 아군을 지원합니다. (Leviathan)",
    ["corsnap"] = "육지와 수면을 오가며 플라스마포로 공격하는 호버 전차입니다. (Cayman)",
    ["corsok"] = "레이저와 대잠 폭뢰를 갖춘 중무장 호버 전차입니다. (Cataphract)",
    ["corsolar"] = "풍속과 관계없이 초당 에너지 20을 생산합니다.",
    ["corsonar"] = "소나로 수상 함선과 수중 유닛을 탐지합니다.",
    ["corspec"] = "적 레이더를 교란해 주변 아군을 숨기는 봇입니다. (Deceiver)",
    ["corspy"] = "레이더와 소나에 잡히지 않는 첩보 봇입니다. 은폐와 EMP 자폭이 가능합니다. (Spectre)",
    ["corssub"] = "먼 거리에서 어뢰로 적 함정을 공격하는 전투 잠수함입니다. (Kraken)",
    ["corstorm"] = "고정 방어 시설을 공격하는 데 유리한 로켓 봇입니다. (Aggravator)",
    ["corsub"] = "수중에서 경어뢰로 적 함정을 공격하는 잠수함입니다. (Orca)",
    ["corsumo"] = "두꺼운 장갑과 고출력 레이저로 방어선을 돌파하는 봇입니다. (Mammoth)",
    ["corsy"] = "초계함과 건설선 등 1단계 함선을 건조합니다.",
    ["cortarg"] = "여러 기를 지을수록 레이더 조준 오차가 줄어듭니다. (Pinpointer)",
    ["cortdrone"] = "폭뢰를 투하해 물속의 적을 공격합니다.",
    ["cortermite"] = "가파른 지형을 오르며 열선으로 공격하는 중무장 거미 봇입니다. (Termite)",
    ["corthermite"] = "험지를 넘으며 열선과 화염방사기로 공격하는 초대형 거미 봇입니다. (Thermite)",
    ["corthud"] = "경량 플라스마포로 지상 병력을 공격합니다. (Thug)",
    ["cortide"] = "초당 에너지 생산량은 지도의 조력 수치와 같습니다.",
    ["cortitan"] = "유도 어뢰를 투하해 적 함정을 공격하는 뇌격기입니다. (Angler)",
    ["cortl"] = "어뢰로 접근하는 함선과 잠수함을 공격합니다. (Urchin)",
    ["cortoast"] = "지면에서 솟아올라 플라스마탄을 발사합니다. (Persecutor)",
    ["cortorch"] = "빠르게 파고들어 화염으로 적을 휩씁니다. (Torch)",
    ["cortrem"] = "전선을 따라 이동하며 중포 사격을 지원합니다. (Tremor)",
    ["cortron"] = "주요 목표에 전술 미사일을 발사합니다. (Catalyst)",
    ["coruwadves"] = "에너지 저장 한도를 40,000만큼 늘립니다.",
    ["coruwadvms"] = "금속 저장 한도를 10,000만큼 늘립니다.",
    ["coruwageo"] = "지열 분출구에서 초당 에너지 1,250을 생산합니다. 파괴 시 폭발 위험",
    ["coruwes"] = "에너지 저장 한도를 6,000만큼 늘립니다.",
    ["coruwfus"] = "초당 에너지 1,220을 생산합니다.",
    ["coruwgeo"] = "지열 분출구에서 초당 에너지 300을 생산합니다.",
    ["coruwmme"] = "해저 매장지에서 금속을 더 많이 채굴하고 저장 한도도 늘립니다.",
    ["coruwmmm"] = "최대 가동 시 초당 에너지 600을 금속 10.3으로 바꿉니다.",
    ["coruwms"] = "금속 저장 한도를 3,000만큼 늘립니다.",
    ["corvac"] = "이동 중 수리·회수가 가능한 장갑 공병 · 포탑 건설력 200 · 초당 에너지 +15 (Printer)",
    ["corvacct"] = "금속 채굴기, 태양광 발전기, 레이더탑과 방벽을 건설합니다.",
    ["corvalk"] = "가벼운 지상 유닛을 공중으로 수송합니다. (Hercules)",
    ["corvamp"] = "레이더를 피해 적 항공기를 기습합니다. (Nighthawk)",
    ["corveng"] = "적 항공기를 요격해 아군의 제공권을 지킵니다. (Valiant)",
    ["corves"] = "물속을 건너 강력한 화력으로 돌파하는 초중전차입니다. (Vesuvius)",
    ["corvipe"] = "지면에서 솟아올라 관통 로켓을 발사합니다. (Scorpion)",
    ["corvoyr"] = "부대를 따라가며 시야 밖의 적을 탐지하는 레이더 봇입니다. (Augur)",
    ["corvp"] = "정찰차부터 전차까지 1단계 차량을 생산합니다.",
    ["corvrad"] = "레이더를 탑재한 차량으로 시야 밖의 적을 탐지합니다. (Omen)",
    ["corvroc"] = "적 레이더를 피해 로켓으로 고정 방어 시설을 공략합니다. (Negotiator)",
    ["corwin"] = "풍속에 따라 초당 에너지 생산량이 달라집니다.",
    ["corwint2"] = "풍속에 따라 초당 에너지 생산량이 달라집니다.",
    ["corwolv"] = "아군 뒤에서 포격을 지원하는 경량 자주포입니다. (Wolverine)",
    ["cosmeticitem"] = "노획한 뒤 착용할 수 있는 장식 아이템입니다.",
    ["critter_ant"] = "혼돈이다!",
    ["critter_crab"] = "집게로 콕콕!",
    ["critter_duck"] = "꽥꽥!",
    ["critter_goldfish"] = "반짝반짝!",
    ["critter_gull"] = "난 정말 잘 날아!",
    ["critter_penguin"] = "멋지다!",
    ["critter_penguinbro"] = "멋지다!",
    ["critter_penguinking"] = "멋지다!",
    ["dbg_sphere"] = "디버그 구체",
    ["dbg_sphere_fullmetal"] = "디버그 구체",
    ["dice"] = "주사위",
    ["freefusion"] = "에너지를 대량으로 생산합니다.",
    ["leegmech"] = "장갑 돌격 메크 (Praetorian)",
    ["legaabot"] = "물속을 건너 이동하며 적 항공기를 격추합니다. (Toxotai)",
    ["legaap"] = "2단계 항공기를 생산합니다.",
    ["legabm"] = "요격 미사일을 비축해 적 핵미사일을 격추합니다. (Aegis)",
    ["legaca"] = "공중에서 2단계 시설을 짓고 아군을 수리합니다.",
    ["legaceb"] = "가파른 지형을 넘나들며 건설과 수리를 지원합니다. (Proteus)",
    ["legack"] = "2단계 시설을 짓고 아군 유닛을 수리합니다.",
    ["legacluster"] = "지면에서 솟아올라 집속 플라스마탄을 발사합니다. (Eviscerator)",
    ["legacv"] = "2단계 시설을 짓고 아군 유닛을 수리합니다.",
    ["legadvaabot"] = "대공포와 레일건을 갖춘 중무장 수륙양용 봇입니다. (Aquilon)",
    ["legadveconv"] = "최대 가동 시 초당 에너지 600을 금속 10.3으로 바꿉니다.",
    ["legadveconvt3"] = "최대 가동 시 초당 에너지 6,000을 금속 120으로 바꿉니다. 파괴 시 폭발 위험",
    ["legadvestore"] = "에너지 저장 한도를 40,000만큼 늘립니다.",
    ["legadvshipyard"] = "리전의 2단계 함선을 건조합니다.",
    ["legadvsol"] = "풍속과 관계없이 초당 에너지 100을 생산합니다.",
    ["legafcv"] = "빠르게 이동하며 건설을 지원하는 경차량입니다. (Aceso)",
    ["legafigdef"] = "대구경 개틀링포로 제공권을 지키는 방어형 전투기입니다. (Ajax)",
    ["legafus"] = "초당 에너지 3,300을 생산합니다. 파괴 시 폭발 위험",
    ["legafust3"] = "초당 에너지 30,000을 생산합니다. 파괴 시 대폭발 위험",
    ["legageo"] = "지열 분출구에서 초당 에너지 1,250을 생산합니다. 파괴 시 폭발 위험",
    ["legah"] = "육지와 수면을 오가며 적 항공기를 요격합니다. (Alpheus)",
    ["legaheattank"] = "강력한 열선으로 방어선을 돌파하는 중전차입니다. (Prometheus)",
    ["legajam"] = "장거리 교란기로 넓은 범위의 아군을 적 레이더에서 숨깁니다. (Erebus)",
    ["legajamk"] = "적 레이더를 교란해 주변 아군을 숨기는 봇입니다. (Tiresias)",
    ["legalab"] = "2단계 전투 봇과 지원 봇을 생산합니다.",
    ["legamcluster"] = "집속탄으로 넓은 지역을 포격하는 자주포입니다. (Cleaver)",
    ["legamph"] = "열선과 대잠 폭뢰로 해안을 지키는 고급 수륙양용 돌격 봇입니다. (Telchine)",
    ["legamphlab"] = "수륙양용 유닛과 수중 유닛을 생산합니다.",
    ["legamphtank"] = "물속을 건너 적의 측면을 기습하는 경전차입니다. (Cetus)",
    ["legamstor"] = "금속 저장 한도를 10,000만큼 늘립니다.",
    ["leganavalaaturret"] = "개틀링포로 해상 시설을 공습에서 지킵니다. (Fulmen)",
    ["leganavaladvgeo"] = "지열 분출구에서 초당 에너지 1,250을 생산합니다. 파괴 시 폭발 위험",
    ["leganavaldefturret"] = "기관총과 산탄포로 적 함정의 접근을 막습니다. (Ionia)",
    ["leganavaleconv"] = "최대 가동 시 초당 에너지 600을 금속 10.3으로 바꿉니다.",
    ["leganavalfusion"] = "초당 에너지 1,220을 생산합니다.",
    ["leganavalmex"] = "해저 매장지에서 금속을 더 많이 채굴하고 저장 한도도 늘립니다.",
    ["leganavalpinpointer"] = "레이더 조준 오차를 줄입니다. 여러 기를 지으면 효과가 커집니다.",
    ["leganavalsonarstation"] = "장거리 소나로 넓은 해역의 적을 탐지합니다. (Auscultor)",
    ["leganavaltorpturret"] = "장거리 어뢰로 함선과 잠수함의 접근을 막습니다. (Delphinus)",
    ["leganavyaaship"] = "개틀링 대공포와 미사일로 함대를 지키는 고급 방공함입니다. (Notus)",
    ["leganavyantinukecarrier"] = "드론을 운용하며 핵미사일을 요격하는 함대 지원함입니다. (Hecate)",
    ["leganavyantiswarm"] = "진압포로 몰려오는 적을 막고 대공 미사일로 적기를 요격합니다. (Leocampus)",
    ["leganavyartyship"] = "멀리서 집속 플라스마탄으로 넓은 지역을 포격합니다. (Corinth)",
    ["leganavybattleship"] = "육지와 바다를 오가며 장거리 함포를 쏘는 전함입니다. (Scylla)",
    ["leganavybattlesub"] = "어뢰로 적 함정을 기습하는 고속 잠수함입니다. (Architeuthis)",
    ["leganavyconsub"] = "수중에서 2단계 시설을 짓고 아군을 수리합니다.",
    ["leganavycruiser"] = "개틀링포와 산탄포, 대잠 폭뢰를 갖춘 순양함입니다. (Thalassa)",
    ["leganavyengineer"] = "해상 시설 건설과 함선 수리를 지원합니다. (Artifex)",
    ["leganavyflagship"] = "열병기와 레일건으로 무장한 리전의 기함입니다. (Neptune)",
    ["leganavyheavysub"] = "장거리 중어뢰로 적 함정을 공격하는 전투 잠수함입니다. (Sphyrna)",
    ["leganavymissileship"] = "장거리 다연장 로켓과 대공 미사일을 갖춘 순양함입니다. (Ultor)",
    ["leganavyradjamship"] = "레이더로 적을 탐지하고 적 레이더를 교란하는 지원함입니다. (Dolus)",
    ["legap"] = "정찰과 전투에 쓰이는 드론을 생산합니다.",
    ["legapollyon"] = "회전포와 로켓으로 화력을 지원하고 대공포로 적기를 요격합니다. (Apollyon)",
    ["legapopupdef"] = "지면에서 솟아올라 진압포와 기관총으로 적을 저지합니다. (Chimera)",
    ["legapt3"] = "실험형 유닛을 생산합니다.",
    ["legarad"] = "장거리 레이더로 먼 곳에서 접근하는 적을 탐지합니다.",
    ["legaradk"] = "부대를 따라가며 시야 밖의 적을 탐지하는 레이더 봇입니다. (Euclid)",
    ["legaskirmtank"] = "플라스마포를 끊어 쏘며 적을 견제하는 중형 전차입니다. (Gladiator)",
    ["legaspy"] = "레이더와 소나에 잡히지 않는 첩보 봇입니다. 은폐와 EMP 자폭이 가능합니다. (Eidolon)",
    ["legassistdrone"] = "공중에서 아군의 건설 작업을 돕습니다.",
    ["legassistdrone_land"] = "건설 현장으로 이동해 아군의 건설을 돕습니다.",
    ["legatorpbomber"] = "유도 어뢰를 투하해 적 함정을 공격하는 뇌격기입니다. (Aesacus)",
    ["legatrans"] = "무거운 지상 유닛을 공중으로 수송합니다. (Hippotes)",
    ["legavantinuke"] = "부대와 함께 이동하며 핵미사일을 요격합니다. (Hera)",
    ["legavjam"] = "적 레이더를 교란해 주변 아군을 숨기는 차량입니다. (Cicero)",
    ["legavp"] = "중장갑 전차 등 2단계 차량을 생산합니다.",
    ["legavrad"] = "레이더를 탑재한 차량으로 시야 밖의 적을 탐지합니다. (Pheme)",
    ["legavroc"] = "적 레이더를 피해 이동한 뒤 로켓을 발사합니다. (Boreas)",
    ["legbal"] = "로켓으로 화력을 지원하는 중형 전투 봇입니다. (Ballista)",
    ["legbar"] = "네이팜탄으로 지면에 불을 질러 접근을 막습니다. (Barrage)",
    ["legbart"] = "네이팜탄으로 불길을 만들어 적을 견제합니다. (Belcher)",
    ["legbastion"] = "고출력 열선으로 접근하는 적을 저지합니다. (Bastion)",
    ["legbombard"] = "지면에서 솟아올라 유탄을 발사합니다. (Bombardier)",
    ["legbunk"] = "레일건을 앞세워 빠르게 돌격하는 메크입니다. (Pilum)",
    ["legca"] = "공중에서 1단계 시설을 짓고 아군을 수리합니다.",
    ["legcar"] = "육지와 수면을 오가며 근거리에서 산탄을 발사합니다. (Cardea)",
    ["legcen"] = "근거리에서 가우스포를 쏘는 고속 돌격 봇입니다. (Phobos)",
    ["legch"] = "육지와 수면을 오가며 1단계 시설을 짓고 아군을 수리합니다.",
    ["legcib"] = "주노 폭탄으로 지뢰, 정찰 유닛, 레이더와 교란기를 제거합니다. (Blindfold)",
    ["legck"] = "1단계 시설을 짓고 아군 유닛을 수리합니다.",
    ["legcluster"] = "집속탄을 퍼뜨려 넓은 지역을 제압합니다. (Amputator)",
    ["legcom"] = "기지 건설·아군 수리·분해포 공격",
    ["legcomecon"] = "자원 생산량과 건설력이 증가하고 건설 범위가 넓어집니다.",
    ["legcomlvl10"] = "고속 강습 유닛을 생산하는 이동식 공장을 겸합니다.",
    ["legcomlvl2"] = "기관총과 어뢰, 대공 미사일, 분해포를 갖춘 사령관입니다.",
    ["legcomlvl3"] = "고속 강습 유닛을 생산하는 이동식 공장을 겸합니다.",
    ["legcomlvl4"] = "고속 강습 유닛을 생산하는 이동식 공장을 겸합니다.",
    ["legcomlvl5"] = "고속 강습 유닛을 생산하는 이동식 공장을 겸합니다.",
    ["legcomlvl6"] = "고속 강습 유닛을 생산하는 이동식 공장을 겸합니다.",
    ["legcomlvl7"] = "고속 강습 유닛을 생산하는 이동식 공장을 겸합니다.",
    ["legcomlvl8"] = "고속 강습 유닛을 생산하는 이동식 공장을 겸합니다.",
    ["legcomlvl9"] = "고속 강습 유닛을 생산하는 이동식 공장을 겸합니다.",
    ["legcomoff"] = "무기가 강력해지고 이동 속도가 빨라집니다.",
    ["legcomt2com"] = "덩치가 커지고 체력과 무기 수가 늘지만 이동 속도가 느려집니다.",
    ["legcomt2def"] = "자원 생산량이 늘고 EMP 수류탄과 플라스마 방어막을 갖춥니다.",
    ["legcomt2off"] = "이동 속도가 빨라지고 낙하해도 생존합니다. 유닛 생산과 근거리 레이더 교란이 가능합니다.",
    ["legctl"] = "해안에서 유도 어뢰를 발사해 적 함정의 접근을 막습니다. (Euryale)",
    ["legcv"] = "1단계 시설을 짓고 아군 유닛을 수리합니다.",
    ["legdecom"] = "진짜 사령관을 흉내 내 적의 공격을 유인합니다.",
    ["legdeflector"] = "플라스마 포탄을 튕겨 내 주변 아군을 보호합니다. (Soteria)",
    ["legdrag"] = "지상 유닛의 진로를 막아 우회를 유도합니다. (Dragon's Teeth)",
    ["legdrone"] = "아군을 지원하는 소형 전투 드론입니다.",
    ["legdtf"] = "땅속에 숨어 있다가 다가오는 적에게 화염을 뿜습니다. (Dragon's Maw)",
    ["legdtl"] = "땅속에 숨어 있다가 접근하는 적에게 전격을 가합니다. (Dragon's Claw)",
    ["legdtm"] = "지면에서 솟아올라 미사일을 발사합니다. (Dragon's Tail)",
    ["legdtr"] = "지면에서 솟아올라 진압포로 몰려오는 적을 막습니다. (Dragon's Jaw)",
    ["legeallterrainmech"] = "험지를 넘나들며 드론과 집속 플라스마포로 공격하는 메크입니다. (Myrmidon)",
    ["legeconv"] = "최대 가동 시 초당 에너지 70을 금속 1로 바꿉니다.",
    ["legeheatraymech"] = "열선과 진압 무기를 함께 운용하는 실험형 메크입니다. (Sol Invictus)",
    ["legeheatraymech_old"] = "열병기로 적을 공격하는 실험형 메크입니다. (Archaic Sol Invictus)",
    ["legehovertank"] = "열선과 로켓, 폭뢰로 무장한 돌격 호버 전차입니다. (Charybdis)",
    ["legelrpcmech"] = "멀리서 집속 플라스마탄을 쏘는 공성 메크입니다. (Astraeus)",
    ["legerailtank"] = "레일건을 탑재한 실험형 전차입니다. (Daedalus)",
    ["legeshotgunmech"] = "산탄포와 로켓, 대공포를 갖춘 돌격 메크입니다. (Praetorian)",
    ["legestor"] = "에너지 저장 한도를 6,000만큼 늘립니다.",
    ["legeyes"] = "기지 주변의 시야를 확보해 적의 접근을 감시합니다. (Argus)",
    ["legfdrag"] = "바다에 장벽을 세워 함선의 진로를 막습니다. (Shark's Teeth)",
    ["legfeconv"] = "최대 가동 시 초당 에너지 70을 금속 1로 바꿉니다.",
    ["legfhive"] = "드론을 최대 6대까지 운용합니다. (대당 금속 15, 에너지 500) (Naval Hive)",
    ["legfhp"] = "육지와 수면을 오가는 호버크래프트를 생산합니다.",
    ["legfig"] = "정찰과 공중전을 맡는 기관총 탑재 드론입니다. (Noctua)",
    ["legflak"] = "회전식 대공포로 접근하는 적기를 요격합니다. (Pluto)",
    ["legfloat"] = "육지에서는 중전차로, 물에서는 함선으로 전환합니다. (Triton)",
    ["legfmg"] = "해상에서 대구경 개틀링포로 지상군과 항공기를 공격합니다. (Gelasma)",
    ["legfort"] = "다양한 실탄 무기를 갖춘 비행 요새입니다. (Tyrannus)",
    ["legforti"] = "튼튼한 방벽으로 적 지상군의 진로를 막습니다.",
    ["legfortt4"] = "플라스마포와 미사일로 무장한 초대형 비행 요새입니다. (Epic Tyrannus)",
    ["legfrad"] = "레이더와 소나로 육지와 바다에서 접근하는 적을 탐지합니다.",
    ["legfrl"] = "적 항공기를 격추해 해상 시설을 지킵니다. (Polybolos)",
    ["legfus"] = "초당 에너지 950을 생산합니다.",
    ["leggant"] = "실험형 유닛을 생산합니다.",
    ["leggantuw"] = "대형 수륙양용 유닛을 생산합니다.",
    ["leggat"] = "장갑을 앞세워 적진으로 돌격합니다. (Decurion)",
    ["leggatet3"] = "방어막으로 소형 투사체와 에너지 무기의 공격을 막습니다. (Elysium)",
    ["leggeo"] = "지열 분출구에서 초당 에너지 300을 생산합니다.",
    ["leggob"] = "기관총을 연사하며 치고 빠지는 경량 봇입니다. (Goblin)",
    ["leggobt3"] = "거리를 유지하며 적을 견제하는 전투 봇입니다. (Epic Goblin)",
    ["leghades"] = "적진을 파고드는 고속 돌격 전차입니다. (Alaris)",
    ["legheavydrone"] = "열선으로 지상군을 공격하는 중무장 방어 드론입니다.",
    ["legheavydronesmall"] = "열선으로 지상군을 공격하는 중무장 방어 드론입니다.",
    ["leghelios"] = "열선으로 적을 견제하는 전차입니다. (Helios)",
    ["leghive"] = "드론을 최대 6대까지 운용합니다. (대당 금속 15, 에너지 500) (Hive)",
    ["leghp"] = "육지와 수면을 오가는 호버크래프트를 생산합니다.",
    ["leghrk"] = "여러 발의 로켓을 한꺼번에 퍼붓습니다. (Thanatos)",
    ["leginc"] = "이동은 매우 느리지만 강력한 열선을 발사합니다. (Incinerator)",
    ["leginf"] = "멀리서 네이팜탄을 점사하는 자주포입니다. (Inferno)",
    ["leginfestor"] = "험지를 넘어 근접 열선으로 공격하는 감염형 거미 봇입니다. (Infestor)",
    ["legionnaire"] = "쌍열 기관총으로 적기를 요격하는 방어형 전투기입니다. (Legionnaire)",
    ["legjam"] = "중거리 교란기로 주변 아군을 적 레이더에서 숨깁니다. (Nyx)",
    ["legjav"] = "육지와 물속을 오가며 쌍열 기관총으로 적을 기습합니다. (Javelin)",
    ["legjuno"] = "레이더와 교란기, 지뢰밭, 정찰 유닛 무리를 미사일로 제거합니다. (Juno)",
    ["legkam"] = "목표 지점에서 자폭해 주변에 폭발 피해를 줍니다. (Martyr)",
    ["legkark"] = "열선과 산탄포를 갖춘 중형 보병 봇입니다. (Karkinos)",
    ["legkeres"] = "진압포와 회전포로 몰려오는 적을 돌파하는 중전차입니다. (Keres)",
    ["leglab"] = "1단계 전투 봇과 건설 봇을 생산합니다.",
    ["leglht"] = "열선으로 적의 접근을 막는 소형 방어탑입니다. (Pharos)",
    ["leglob"] = "경량 플라스마포로 지상 병력을 공격합니다. (Satyr)",
    ["leglraa"] = "장거리 레일건과 대공 미사일로 적기를 요격합니다. (Xyston)",
    ["leglrpc"] = "멀리서 집속 플라스마탄으로 넓은 지역을 포격합니다. (Olympus)",
    ["leglts"] = "가벼운 지상 유닛을 공중으로 수송합니다. (Aeolus)",
    ["leglupara"] = "폭격에 강한 대공포대로 중거리에서 적기를 요격합니다. (Lupara)",
    ["legmed"] = "멀리서 유도 로켓을 일제 발사하는 중전차입니다. (Medusa)",
    ["legmex"] = "금속 매장지에 건설하면 자동으로 금속을 채굴합니다.",
    ["legmext15"] = "에너지를 많이 소모하는 대신 금속을 더 많이 채굴합니다.",
    ["legmg"] = "대구경 개틀링포로 지상군과 항공기를 모두 공격합니다. (Cacophony)",
    ["legmh"] = "육지와 수면에서 로켓으로 원거리 공격을 지원합니다. (Salacia)",
    ["legmine1"] = "적이 접근하면 폭발하는 소형 지뢰입니다.",
    ["legmine2"] = "적이 접근하면 폭발하는 중형 지뢰입니다.",
    ["legmine3"] = "적이 접근하면 폭발하는 대형 지뢰입니다.",
    ["legmineb"] = "비행 경로를 따라 지뢰를 한 줄로 살포합니다. (Harbinger)",
    ["legministarfall"] = "플라스마탄을 쏘아 적의 진격을 저지합니다. (Mini Starfall)",
    ["legmlv"] = "적 레이더를 피해 지뢰를 설치하거나 제거합니다. (Sapper)",
    ["legmoho"] = "금속 채굴량과 저장 한도를 늘립니다.",
    ["legmohobp"] = "건설 드론 기지를 갖춘 고급 금속 채굴기입니다. (Fortifier)",
    ["legmohobpct"] = "건설 드론 기지를 갖춘 고급 금속 채굴기입니다. (Fortifier)",
    ["legmohocon"] = "건설 포탑을 갖춘 고급 금속 채굴기입니다.",
    ["legmohoconct"] = "건설 포탑을 갖춘 고급 금속 채굴기입니다.",
    ["legmohoconin"] = "원래는 보이지 않는 유닛입니다.",
    ["legmos"] = "로켓을 미리 비축해 공격하는 경량 건십입니다. (Mosquito)",
    ["legmost3"] = "비축한 로켓을 끊어 쏘는 중무장 건십입니다. (Epic Mosquito)",
    ["legmrv"] = "빠르게 접근해 플라스마포를 점사한 뒤 빠져나옵니다. (Quickshot)",
    ["legmstor"] = "금속 저장 한도를 3,000만큼 늘립니다.",
    ["legnanotc"] = "넓은 범위에서 건설과 공장 생산을 돕고 아군을 수리합니다.",
    ["legnanotcbase"] = "매우 넓은 범위에서 건설과 공장 생산을 돕고 아군을 수리합니다.",
    ["legnanotcplat"] = "넓은 범위에서 건설과 공장 생산을 돕고 아군을 수리합니다.",
    ["legnanotct2"] = "더 넓은 범위에서 건설과 공장 생산을 돕고 아군을 수리합니다.",
    ["legnanotct2plat"] = "더 넓은 범위에서 건설과 공장 생산을 돕고 아군을 수리합니다.",
    ["legnap"] = "네이팜탄을 투하해 넓은 지역에 불을 지릅니다. (Wildfire)",
    ["legnavaldefturret"] = "적 함정에 미사일을 한꺼번에 퍼붓습니다. (Phorcys)",
    ["legnavyaaship"] = "레이더로 주변을 살피고 대공 미사일로 적기를 요격하는 지원함입니다. (Iapetus)",
    ["legnavyartyship"] = "원거리에서 집속탄으로 넓은 지역을 포격합니다. (Octeres)",
    ["legnavyconship"] = "해상에 1단계 시설을 건설합니다.",
    ["legnavydestro"] = "열선으로 직접 교전하고 드론도 출격시키는 구축함입니다. (Syracusia)",
    ["legnavyfrigate"] = "갑판에서 어뢰를 발사해 적 함정을 공격하는 호위함입니다. (Argonaut)",
    ["legnavyrezsub"] = "가라앉은 잔해에서 유닛을 복구하는 잠수함입니다. (Dionysus)",
    ["legnavyscout"] = "기관총으로 적 함정을 기습하는 소형 초계함입니다. (Hippocampus)",
    ["legnavysub"] = "수중에서 어뢰로 적 함정을 공격하는 전투 잠수함입니다. (Ketea)",
    ["legner"] = "육지와 수면을 오가며 플라스마포로 공격하는 호버 전차입니다. (Nereus)",
    ["legotter"] = "육지와 물속을 오가며 건설을 지원합니다. (Otter)",
    ["legpede"] = "로켓과 기관총, 레일건으로 무장한 대형 돌격 메크입니다. (Mukade)",
    ["legperdition"] = "멀리서 네이팜탄을 발사해 불길로 접근을 막습니다. (Perdition)",
    ["legphoenix"] = "강력한 열선으로 지상 목표를 공격하는 대형 강습 폭격기입니다. (Phoenix)",
    ["legrad"] = "시야 밖에서 접근하는 적을 레이더로 탐지합니다.",
    ["legrail"] = "레일건으로 먼 거리의 적을 견제하고 항공기도 요격합니다. (Lance)",
    ["legrampart"] = "핵 요격, 레이더 탐지·교란, 드론 운용을 맡는 지열 기지입니다. (Rampart)",
    ["legrezbot"] = "적 레이더에 잡히지 않으며 아군을 수리하고 잔해를 복구하거나 회수합니다. (Zagreus)",
    ["legrhapsis"] = "접근하는 적기에 대공 미사일을 한꺼번에 발사합니다. (Rhapsis)",
    ["legrl"] = "대공 미사일로 적기를 요격하는 소형 방어탑입니다. (Bramble)",
    ["legrwall"] = "레일건으로 적을 공격하는 방벽입니다. (Dragon's Constitution)",
    ["legscout"] = "기관총을 점사할 수 있는 소형 정찰 차량입니다. (Wheelie)",
    ["legsd"] = "스텔스 유닛, 은폐 중인 유닛, 레이더 교란 유닛의 대략적인 위치를 탐지합니다. (Ichnaea)",
    ["legsh"] = "육지와 수면을 빠르게 오가며 열선으로 기습합니다. (Glaucus)",
    ["legshot"] = "방어막을 두르고 진압포로 적을 막는 방어용 봇입니다. (Phalanx)",
    ["legsilo"] = "대륙간 핵미사일을 비축해 멀리 있는 적 기지를 공격합니다. (Supernova)",
    ["legsnapper"] = "나선형 추진 장치로 물과 육지를 오가는 이동식 폭탄입니다. (Snapper)",
    ["legsolar"] = "풍속과 관계없이 초당 에너지 20을 생산합니다.",
    ["legspbomber"] = "수면에서 이착륙하며 적진에 폭탄을 투하합니다. (Pyrphoros)",
    ["legspcarrier"] = "대공 미사일을 갖춘 공중 드론 모함입니다. (Hecatoncheir)",
    ["legspcon"] = "수면에 착륙할 수 있으며 1단계 시설을 짓고 아군을 수리합니다.",
    ["legspfighter"] = "수면에서 이착륙하며 미사일을 일제 발사해 적기를 요격합니다. (Astrapios)",
    ["legsplab"] = "수면에서 이착륙하는 항공기를 생산합니다.",
    ["legspradarsonarplane"] = "레이더와 소나로 적을 탐지하는 수상기입니다. (Okeanos)",
    ["legspsurfacegunship"] = "수면에서 이착륙하며 진압포로 적을 제압합니다. (Enyo)",
    ["legsptorpgunship"] = "수면에서 이착륙하며 적 함정에 어뢰를 발사합니다. (Ladon)",
    ["legsrail"] = "험지를 넘나들며 대형 레일건을 발사합니다. (Arquebus)",
    ["legsrailt4"] = "험지와 물속을 오가며 대형 레일건으로 적을 저격합니다. (Epic Arquebus)",
    ["legstarfall"] = "초장거리 플라스마포로 한 번에 63발을 연사합니다. (일제 사격당 에너지 36만) (Starfall)",
    ["legstr"] = "쌍열 기관총으로 적의 후방을 기습하는 고속 봇입니다. (Hoplite)",
    ["legstronghold"] = "대형 수송기와 산탄포 건십의 역할을 겸합니다. (Stronghold)",
    ["legsy"] = "초계함과 건설선 등 1단계 함선을 건조합니다.",
    ["legtarg"] = "레이더 조준 오차를 줄입니다. 여러 기를 지으면 효과가 커집니다. (Pinpointer)",
    ["legtide"] = "초당 에너지 생산량은 지도의 조력 수치와 같습니다.",
    ["legtl"] = "어뢰로 접근하는 함선과 잠수함을 공격합니다. (Stheno)",
    ["leguwestore"] = "에너지 저장 한도를 6,000만큼 늘립니다.",
    ["leguwgeo"] = "지열 분출구에서 초당 에너지 300을 생산합니다.",
    ["leguwmstore"] = "금속 저장 한도를 3,000만큼 늘립니다.",
    ["legvcarry"] = "트럭에서 드론을 출격시킵니다. (대당 금속 15, 에너지 500) (Mantis)",
    ["legvenator"] = "빠르게 출격해 대공포로 적 항공기를 요격합니다. (Venator)",
    ["legvflak"] = "지상군을 따라 이동하며 미니건으로 적기를 요격합니다. (Charon)",
    ["legvision"] = "짧은 시간 동안 해당 지역의 시야를 확보합니다. (Vision)",
    ["legvp"] = "정찰차부터 전차까지 1단계 차량을 생산합니다.",
    ["legwhisper"] = "상공에서 레이더와 소나로 적을 탐지합니다. (Whisper)",
    ["legwin"] = "풍속에 따라 초당 에너지 생산량이 달라집니다.",
    ["legwint2"] = "풍속에 따라 초당 에너지 생산량이 달라집니다.",
    ["lootboxbronze"] = "노획한 뒤 수송 유닛으로 옮길 수 있습니다.",
    ["lootboxgold"] = "노획한 뒤 수송 유닛으로 옮길 수 있습니다.",
    ["lootboxnano_t1"] = "노획한 뒤 수송 유닛으로 옮길 수 있는 이동식 공장입니다.",
    ["lootboxnano_t2"] = "노획한 뒤 수송 유닛으로 옮길 수 있는 이동식 공장입니다.",
    ["lootboxnano_t3"] = "노획한 뒤 수송 유닛으로 옮길 수 있는 이동식 공장입니다.",
    ["lootboxnano_t4"] = "노획한 뒤 수송 유닛으로 옮길 수 있는 이동식 공장입니다.",
    ["lootboxplatinum"] = "노획한 뒤 수송 유닛으로 옮길 수 있습니다.",
    ["lootboxsilver"] = "노획한 뒤 수송 유닛으로 옮길 수 있습니다.",
    ["lootdroppod_gold"] = "전장에 전리품 상자를 투하합니다.",
    ["lootdroppod_printer"] = "전장에 유닛 생산기를 투하합니다.",
    ["meteor"] = "하늘에서 떨어져 맞은 대상을 파괴합니다.",
    ["mission_command_tower"] = "임무 테스트 유닛",
    ["nuketest"] = "신형 핵미사일 생성",
    ["nuketestcor"] = "신형 핵미사일 생성",
    ["nuketestcororg"] = "코텍스 구형 핵미사일 생성",
    ["nuketestorg"] = "아르마다 구형 핵미사일 생성",
    ["pbr_cube"] = "PBR 효과 시험",
    ["random"] = "사용할 수 있는 항목 중 하나를 무작위로 선택합니다.",
    ["raptor_air_bomber_acid_t2_v1"] = "상공에서 산성 폭탄을 떨어뜨리는 랩터입니다.",
    ["raptor_air_bomber_basic_t1_v1"] = "상공에서 폭탄을 떨어뜨리는 랩터입니다.",
    ["raptor_air_bomber_basic_t2_v1"] = "상공에서 폭탄을 떨어뜨리는 랩터입니다. (Bombardier)",
    ["raptor_air_bomber_basic_t2_v2"] = "상공에서 폭탄을 떨어뜨리는 랩터입니다. (Bombardier)",
    ["raptor_air_bomber_basic_t4_v1"] = "상공에서 폭탄을 떨어뜨리는 랩터입니다.",
    ["raptor_air_bomber_basic_t4_v2"] = "상공에서 폭탄을 떨어뜨리는 랩터입니다.",
    ["raptor_air_bomber_brood_t4_v2"] = "하늘에서 유생을 떨어뜨려 랩터의 수를 늘립니다.",
    ["raptor_air_bomber_brood_t4_v3"] = "하늘에서 유생을 떨어뜨려 랩터의 수를 늘립니다.",
    ["raptor_air_bomber_brood_t4_v4"] = "하늘에서 유생을 떨어뜨려 랩터의 수를 늘립니다.",
    ["raptor_air_bomber_emp_t2_v1"] = "상공에서 폭탄을 떨어뜨려 적을 마비시키는 랩터입니다.",
    ["raptor_air_fighter_basic_t1_v1"] = "공중에서 포자를 쏘아 항공기를 공격하는 랩터입니다.",
    ["raptor_air_fighter_basic_t2_v1"] = "공중에서 포자를 쏘아 항공기를 공격하는 랩터입니다.",
    ["raptor_air_fighter_basic_t2_v2"] = "공중에서 포자를 쏘아 항공기를 공격하는 랩터입니다.",
    ["raptor_air_fighter_basic_t2_v3"] = "공중에서 포자를 쏘아 항공기를 공격하는 랩터입니다.",
    ["raptor_air_fighter_basic_t2_v4"] = "공중에서 포자를 쏘아 항공기를 공격하는 랩터입니다.",
    ["raptor_air_fighter_basic_t4_v1"] = "공중에서 포자를 쏘아 항공기를 공격하는 랩터입니다.",
    ["raptor_air_kamikaze_basic_t2_v1"] = "날아들어 자폭하는 랩터입니다.",
    ["raptor_air_scout_basic_t2_v1"] = "상공을 날며 주변을 정찰하는 랩터입니다.",
    ["raptor_air_scout_basic_t3_v1"] = "상공을 날며 주변을 정찰하는 랩터입니다.",
    ["raptor_air_scout_basic_t4_v1"] = "상공을 날며 주변을 정찰하는 랩터입니다.",
    ["raptor_allterrain_arty_acid_t2_v1"] = "멀리서 산성 물질을 쏘아 포격하는 랩터입니다.",
    ["raptor_allterrain_arty_acid_t4_v1"] = "멀리서 산성 물질을 쏘아 포격하는 랩터입니다.",
    ["raptor_allterrain_arty_basic_t2_v1"] = "멀리서 점액을 쏘아 포격하는 랩터입니다.",
    ["raptor_allterrain_arty_basic_t4_v1"] = "멀리서 점액을 쏘아 포격하는 랩터입니다.",
    ["raptor_allterrain_arty_brood_t2_v1"] = "유생을 멀리 쏘아 보내 랩터의 수를 늘립니다.",
    ["raptor_allterrain_arty_brood_t4_v1"] = "유생을 멀리 쏘아 보내 랩터의 수를 늘립니다.",
    ["raptor_allterrain_arty_emp_t2_v1"] = "멀리서 포격을 가해 적을 마비시키는 랩터입니다.",
    ["raptor_allterrain_arty_emp_t4_v1"] = "멀리서 포격을 가해 적을 마비시키는 랩터입니다.",
    ["raptor_allterrain_assault_acid_t2_v1"] = "험지를 넘어 산성 물질을 뿜는 랩터입니다.",
    ["raptor_allterrain_assault_basic_t2_v1"] = "험지를 넘어 돌격해 발톱으로 공격하는 랩터입니다.",
    ["raptor_allterrain_assault_basic_t2_v2"] = "험지를 넘어 돌격해 발톱으로 공격하는 랩터입니다.",
    ["raptor_allterrain_assault_basic_t2_v3"] = "험지를 넘어 돌격해 발톱으로 공격하는 랩터입니다.",
    ["raptor_allterrain_assault_basic_t4_v1"] = "험지를 넘어 돌격해 발톱으로 공격하는 랩터입니다.",
    ["raptor_allterrain_assault_basic_t4_v2"] = "험지를 넘어 돌격해 발톱으로 공격하는 랩터입니다.",
    ["raptor_allterrain_assault_emp_t2_v1"] = "험지를 넘어 근거리에서 전격으로 적을 마비시킵니다.",
    ["raptor_allterrain_swarmer_acid_t2_v1"] = "험지를 넘어 산성 물질을 뿜는 랩터입니다.",
    ["raptor_allterrain_swarmer_basic_t2_v1"] = "무리를 지어 험지를 넘어오는 랩터입니다.",
    ["raptor_allterrain_swarmer_basic_t3_v1"] = "무리를 지어 험지를 넘어오는 랩터입니다.",
    ["raptor_allterrain_swarmer_basic_t4_v1"] = "무리를 지어 험지를 넘어오는 랩터입니다.",
    ["raptor_allterrain_swarmer_emp_t2_v1"] = "험지를 넘어 근거리에서 전격으로 적을 마비시킵니다.",
    ["raptor_allterrain_swarmer_fire_t2_v1"] = "험지를 넘어와 화염을 뿜는 랩터입니다.",
    ["raptor_antinuke"] = "핵미사일을 요격해 랩터를 보호합니다.",
    ["raptor_hive"] = "새로운 랩터가 태어나는 둥지입니다.",
    ["raptor_land_assault_acid_t2_v1"] = "산성 물질을 뿜어 공격하는 랩터입니다.",
    ["raptor_land_assault_basic_t2_v1"] = "가까이 돌진해 발톱으로 공격하는 랩터입니다.",
    ["raptor_land_assault_basic_t2_v2"] = "가까이 돌진해 발톱으로 공격하는 랩터입니다.",
    ["raptor_land_assault_basic_t2_v3"] = "가까이 돌진해 발톱으로 공격하는 랩터입니다.",
    ["raptor_land_assault_basic_t4_v1"] = "가까이 돌진해 발톱으로 공격하는 랩터입니다.",
    ["raptor_land_assault_basic_t4_v2"] = "가까이 돌진해 발톱으로 공격하는 랩터입니다.",
    ["raptor_land_assault_emp_t2_v1"] = "가까이 다가가 전격으로 적을 마비시키는 랩터입니다.",
    ["raptor_land_assault_spectre_t2_v1"] = "돌격해 발톱으로 공격하는 유령 계열 랩터입니다.",
    ["raptor_land_assault_spectre_t4_v1"] = "돌격해 발톱으로 공격하는 유령 계열 랩터입니다.",
    ["raptor_land_kamikaze_basic_t2_v1"] = "지상에서 적에게 접근해 자폭하는 랩터입니다.",
    ["raptor_land_kamikaze_basic_t4_v1"] = "지상에서 적에게 접근해 자폭하는 랩터입니다.",
    ["raptor_land_kamikaze_emp_t2_v1"] = "지상에서 자폭해 주변의 적을 마비시키는 랩터입니다.",
    ["raptor_land_kamikaze_emp_t4_v1"] = "지상에서 자폭해 주변의 적을 마비시키는 랩터입니다.",
    ["raptor_land_spiker_basic_t2_v1"] = "멀리서 가시를 쏘아 적을 저격하는 랩터입니다.",
    ["raptor_land_spiker_basic_t4_v1"] = "멀리서 가시를 쏘아 적을 저격하는 랩터입니다.",
    ["raptor_land_spiker_spectre_t4_v1"] = "가시로 적을 저격하는 유령 계열 랩터입니다.",
    ["raptor_land_swarmer_acids_t2_v1"] = "산성 물질을 뿜어 공격하는 랩터입니다.",
    ["raptor_land_swarmer_basic_t1_v1"] = "무리를 지어 달려들고 발톱으로 공격하는 랩터입니다.",
    ["raptor_land_swarmer_basic_t2_v1"] = "무리를 지어 달려들고 발톱으로 공격하는 랩터입니다.",
    ["raptor_land_swarmer_basic_t2_v2"] = "무리를 지어 달려들고 발톱으로 공격하는 랩터입니다.",
    ["raptor_land_swarmer_basic_t2_v3"] = "무리를 지어 달려들고 발톱으로 공격하는 랩터입니다.",
    ["raptor_land_swarmer_basic_t2_v4"] = "무리를 지어 달려들고 발톱으로 공격하는 랩터입니다.",
    ["raptor_land_swarmer_basic_t3_v1"] = "무리를 지어 달려들고 발톱으로 공격하는 랩터입니다.",
    ["raptor_land_swarmer_basic_t3_v2"] = "무리를 지어 달려들고 발톱으로 공격하는 랩터입니다.",
    ["raptor_land_swarmer_basic_t3_v3"] = "무리를 지어 달려들고 발톱으로 공격하는 랩터입니다.",
    ["raptor_land_swarmer_basic_t4_v1"] = "무리를 지어 달려들고 발톱으로 공격하는 랩터입니다.",
    ["raptor_land_swarmer_basic_t4_v2"] = "무리를 지어 달려들고 발톱으로 공격하는 랩터입니다.",
    ["raptor_land_swarmer_brood_t2_v1"] = "증식해 무리를 불리는 랩터 유생입니다.",
    ["raptor_land_swarmer_brood_t3_v1"] = "증식해 무리를 불리는 랩터 유생입니다.",
    ["raptor_land_swarmer_brood_t4_v1"] = "증식해 무리를 불리는 랩터 유생입니다.",
    ["raptor_land_swarmer_emp_t2_v1"] = "가까이 다가가 전격으로 적을 마비시키는 랩터입니다.",
    ["raptor_land_swarmer_fire_t2_v1"] = "화염을 뿜어 공격하는 랩터입니다.",
    ["raptor_land_swarmer_fire_t4_v1"] = "화염을 뿜어 공격하는 랩터입니다.",
    ["raptor_land_swarmer_heal_t1_v1"] = "다친 랩터를 치료합니다.",
    ["raptor_land_swarmer_heal_t2_v1"] = "다친 랩터를 치료합니다.",
    ["raptor_land_swarmer_heal_t3_v1"] = "다친 랩터를 치료합니다.",
    ["raptor_land_swarmer_heal_t4_v1"] = "다친 랩터를 치료합니다.",
    ["raptor_land_swarmer_spectre_t3_v1"] = "무리를 지어 몰려오는 유령 계열 랩터입니다.",
    ["raptor_land_swarmer_spectre_t4_v1"] = "무리를 지어 몰려오는 유령 계열 랩터입니다.",
    ["raptor_matriarch_acid"] = "산성 물질을 뿜는 랩터들의 어미입니다.",
    ["raptor_matriarch_basic"] = "기본 계열 랩터들의 어미입니다.",
    ["raptor_matriarch_electric"] = "전격으로 적을 마비시키는 랩터들의 어미입니다.",
    ["raptor_matriarch_fire"] = "화염을 뿜는 랩터들의 어미입니다.",
    ["raptor_matriarch_healer"] = "다른 개체를 치유하는 랩터들의 어미입니다.",
    ["raptor_matriarch_spectre"] = "유령 계열 랩터들의 어미입니다.",
    ["raptor_queen_easy"] = "모든 랩터의 어미!",
    ["raptor_queen_epic"] = "모든 랩터의 어미!",
    ["raptor_queen_hard"] = "모든 랩터의 어미!",
    ["raptor_queen_normal"] = "모든 랩터의 어미!",
    ["raptor_queen_veryeasy"] = "모든 랩터의 어미!",
    ["raptor_queen_veryhard"] = "모든 랩터의 어미!",
    ["raptor_turret_acid_t2_v1"] = "산성 물질을 뿜어 접근하는 적을 막습니다.",
    ["raptor_turret_acid_t3_v1"] = "산성 물질을 뿜어 적을 막거나 방어 시설을 공격합니다.",
    ["raptor_turret_acid_t4_v1"] = "산성 물질을 뿜어 방어 시설을 공격합니다.",
    ["raptor_turret_acid_t4_v2"] = "산성 물질을 뿜어 방어 시설을 공격합니다.",
    ["raptor_turret_antiair_t2_v1"] = "공중에 포자를 뿌려 적 항공기를 공격합니다.",
    ["raptor_turret_antiair_t3_v1"] = "공중에 포자를 뿌려 적 항공기를 공격합니다.",
    ["raptor_turret_antiair_t4_v1"] = "공중에 포자를 뿌려 적 항공기를 공격합니다.",
    ["raptor_turret_antinuke_t2_v1"] = "날아오는 핵미사일을 요격합니다.",
    ["raptor_turret_antinuke_t3_v1"] = "날아오는 핵미사일을 요격합니다.",
    ["raptor_turret_basic_t2_v1"] = "접근하는 적을 막는 방어용 촉수입니다.",
    ["raptor_turret_basic_t3_v1"] = "접근하는 적을 막거나 방어 시설을 공격합니다.",
    ["raptor_turret_basic_t4_v1"] = "방어 시설을 공격하는 공성용 촉수입니다.",
    ["raptor_turret_basic_t4_v2"] = "방어 시설을 공격하는 공성용 촉수입니다.",
    ["raptor_turret_brood_t2_v1"] = "랩터를 적진으로 쏘아 보냅니다.",
    ["raptor_turret_brood_t3_v1"] = "랩터를 적진으로 쏘아 보냅니다.",
    ["raptor_turret_brood_t4_v1"] = "랩터를 쏘아 보내 방어선을 공격합니다.",
    ["raptor_turret_brood_t4_v2"] = "랩터를 쏘아 보내 방어선을 공격합니다.",
    ["raptor_turret_burrow_t2_v1"] = "접근하는 적을 막는 방어용 촉수입니다.",
    ["raptor_turret_emp_t2_v1"] = "접근하는 적을 마비시켜 진격을 막습니다.",
    ["raptor_turret_emp_t3_v1"] = "적을 마비시키는 촉수로 방어와 공성을 겸합니다.",
    ["raptor_turret_emp_t4_v1"] = "적을 마비시키는 공성용 촉수입니다.",
    ["raptor_turret_emp_t4_v2"] = "적을 마비시키는 공성용 촉수입니다.",
    ["raptor_turret_meteor_t4_v1"] = "핵 포격으로 적진을 공격하는 촉수입니다.",
    ["raptorbasic"] = "흔히 보는 랩터",
    ["raptorc2"] = "험지를 넘어와 화염을 뿜는 랩터입니다.",
    ["raptorh1b"] = "버려진 잔해를 수거하는 랩터입니다.",
    ["raptorh5"] = "랩터 사령관 (Overseer)",
    ["raptormasterhive"] = "랩터 무리의 중심이 되는 둥지입니다.",
    ["raptors3"] = "공중에서 가시를 쏘아 공격하는 랩터입니다.",
    ["resourcecheat"] = "무한 자원",
    ["scavbeacon_t1"] = "스캐빈저 증원군을 불러오는 신호기입니다.",
    ["scavbeacon_t2"] = "스캐빈저 증원군을 불러오는 신호기입니다.",
    ["scavbeacon_t3"] = "스캐빈저 증원군을 불러오는 신호기입니다.",
    ["scavbeacon_t4"] = "스캐빈저 증원군을 불러오는 신호기입니다.",
    ["scavdtf"] = "화염방사 포탑",
    ["scavdtl"] = "전격 포탑",
    ["scavempspawner"] = "적을 마비시키는 EMP 미사일을 발사합니다.",
    ["scavengerbossv4"] = "스캐빈저의 거대 전쟁 병기이자 중간 보스입니다. (Colossus)",
    ["scavengerbossv5"] = "유닛을 포식하고 잔해에서 병력을 복구하는 최종 보스 ‘세계의 파괴자’입니다. (Devourer)",
    ["scavengerdroppod"] = "스캐빈저 투하정",
    ["scavengerdroppodfriendly"] = "증원군을 실은 투하정을 생성합니다.",
    ["scavmist"] = "스캐빈저의 나노 입자 구름입니다. (Mist)",
    ["scavmistxl"] = "스캐빈저의 나노 입자 구름입니다. (Mist)",
    ["scavmistxxl"] = "스캐빈저의 나노 입자 구름입니다. (Mist)",
    ["scavsafeareabeacon"] = "독성 구름을 만들어 퍼뜨립니다. (Spreader)",
    ["scavtacnukespawner"] = "전술핵 투하",
    ["scavwraith"] = "감염된 나노 잔해 구름에서 스캐빈저가 나타납니다. (Scav Wraith)",
    ["vision_grant"] = "지정한 지역의 시야를 확보합니다.",
    ["volcano_projectile_unit"] = "화산에서 분출된 물체",
    ["xmasball"] = "크리스마스 장식",
    ["xmasball1_1"] = "크리스마스 장식",
    ["xmasball1_2"] = "크리스마스 장식",
    ["xmasball1_3"] = "크리스마스 장식",
    ["xmasball1_4"] = "크리스마스 장식",
    ["xmasball1_5"] = "크리스마스 장식",
    ["xmasball1_6"] = "크리스마스 장식",
    ["xmasball2"] = "크리스마스 장식",
    ["xmasball2_1"] = "크리스마스 장식",
    ["xmasball2_2"] = "크리스마스 장식",
    ["xmasball2_3"] = "크리스마스 장식",
    ["xmasball2_4"] = "크리스마스 장식",
    ["xmasball2_5"] = "크리스마스 장식",
    ["xmasball2_6"] = "크리스마스 장식",
}
    unitLabel = function(d)
        local n = d.name
        if not n then return d.translatedHumanName or d.humanName or "", d.translatedTooltip or d.tooltip or "" end
        -- Auto preserves BAR's translations and its English unit-name preference.
        if not lang.ko and not lang.englishUnits then
            return d.translatedHumanName or d.humanName or n, d.translatedTooltip or d.tooltip or ""
        end
        local cached = lang.cache[n]
        if not cached then
            local p = d.customParams or {}
            local k = p.i18nfromunit or n
            local scav = p.isscavenger and p.fromunit
            if scav then
                local src = UnitDefNames and UnitDefNames[scav]
                k = src and src.customParams and src.customParams.i18nfromunit or scav
            end
            if lang.ko then
                local title = names[k]
                if title and scav then title = "스캐빈저 " .. title end
                cached = {title or names[n], (scav and descriptions[n]) or descriptions[k] or descriptions[n]}
            else
                -- A manual English override can be used even on, for example, a French client.
                local function english(path)
                    local api=BAR and BAR.I18N
                    if not api then return end
                    local ok,value=pcall(api,path,{locale="en",default=""})
                    if ok and type(value)=="string" and value~="" and value~=path then return value end
                end
                local title=english("units.names."..k)
                local tip=scav and english("units.descriptions."..n)
                if title and scav then title="Scavenger "..title end
                cached={title or d.humanName,tip or english("units.descriptions."..k) or d.tooltip}
            end
            lang.cache[n] = cached
        end
        return cached[1] or d.translatedHumanName or d.humanName or n, cached[2] or d.translatedTooltip or d.tooltip or ""
    end
end

local function snapshot(defID,id,mode,blocked)
    local d=UnitDefs[defID]
    if not d then return end
    local p=d.customParams or {}
    local theme,kind,symbol=classify(d,p)
    local name,desc=unitLabel(d)
    desc=desc:gsub("\255...",""):gsub("[\1-\31]"," ")
    if desc=="" then desc=kind end
    local tier=num(p.techlevel)
    if tier>1 then kind=kind.."  T"..floor(tier) end
    local hp,mhp,progress
    local m,u,e,v,cap,t,bp
    if id then
        local par,capture
        hp,mhp,par,capture,progress=S.GetUnitHealth(id)
        if not hp or hp<=0 or not mhp or mhp<=0 then return end
        m,u,e,v=liveRates(id)
    else
        mhp=d.health
        m,u,e,v,cap=baseRates(d,p)
        if mode=="plan" and not blocked then t,bp=workEstimate(defID,d) end
    end
    local status = blocked and L("생산 제한","Restricted") or id and L("실시간","Live") or (mode=="start" and L("시작 배치","Start") or L("미리보기","Preview"))
    local gauge,tag,htext=1,L("최대 체력","Max HP"),price(mhp)
    if hp then
        gauge,tag,htext=min(1,hp/mhp),L("체력","HP"),number(round(hp)).." / "..number(round(mhp))
        if progress and progress<1 then
            gauge,tag,htext=max(0,progress),L("완성도","Progress"),floor(progress*100).."%"
            status=L("건설 중","Building")
        end
    end
    local total=theme==building and L("총 건설비","Build cost") or L("총 제작비","Unit cost")
    if theme==commander and mode~="plan" then total=L("기준 가치","Value") end
    local headers={status,total}
    local function cells(cost,make,use)
        local row={{price(cost),ink}}
        if t then
            row[#row+1]={rate(cost and cost/t,-1)}
        end
        row[#row+1]={rate(make,1)}
        row[#row+1]={rate(use,-1)}
        if id then row[#row+1]={rate(make and use and (make-use),1)} end
        return row
    end
    if id then
        headers[3],headers[4],headers[5]=L("생산/초","Income/s"),L("소모/초","Use/s"),L("순증감/초","Net/s")
    else
        if t then headers[3]=theme==building and L("건설비/초","Build/s") or L("제작비/초","Build/s") end
        headers[#headers+1]=cap and L("최대 생산/초","Max in/s") or L("기본 생산/초","Base in/s")
        headers[#headers+1]=cap and L("최대 소모/초","Max use/s") or L("유지비/초","Upkeep/s")
    end
    return {defID=defID,id=id,mode=mode,work=t,power=bp,maxHP=mhp,progress=progress,
        income={m,e},expense={u,v},cap=cap,name=name,desc=desc,theme=theme,kind=kind,symbol=symbol,
        tag=tag,htext=htext,gauge=gauge,headers=headers,live=id~=nil,
        rows={cells(d.metalCost,m,u),cells(d.energyCost,e,v)},footer=stats(d,p,t,bp)}
end

-- Coordinates are in a 540 x 200 reference rectangle, top left origin.
-- Flat geometry, optional BAR pictures, then the two shared font batches.
local canvasH=200
local vertex,paint=gl.Vertex,gl.Color
local function tint(c) paint(c[1],c[2],c[3],1) end
local function point(x,y) vertex(x,canvasH-y,0) end
local function quad(c,x,y,x2,y2,x3,y3,x4,y4)
    tint(c)
    point(x,y); point(x4,y4); point(x3,y3)
    point(x3,y3); point(x2,y2); point(x,y)
end
local function rect(c,x,y,w,h)
    if w>0 and h>0 then quad(c,x,y,x+w,y,x+w,y+h,x,y+h) end
end
local function bolt(x,y,s,c)
    quad(c,x+10*s,y,x+18*s,y,x+8*s,y+13*s,x,y+13*s)
    quad(c,x+9*s,y+9*s,x+19*s,y+9*s,x+5*s,y+25*s,x+8*s,y+13*s)
end
local function ingot(x,y,s,c)
    quad(c,x,y+5*s,x+10*s,y,x+20*s,y+5*s,x+10*s,y+10*s)
    quad(c,x,y+7*s,x+9*s,y+11.5*s,x+9*s,y+20*s,x,y+15.5*s)
    quad(c,x+11*s,y+11.5*s,x+20*s,y+7*s,x+20*s,y+15.5*s,x+11*s,y+20*s)
end
local function emblem(kind,style)
    local c,bg,trim=style[1],style[2],style[3]
    -- Two clipped shoulders and registration marks.
    quad(trim,13,11,50,11,59,20,13,20)
    rect(trim,13,20,46,28)
    quad(trim,13,48,59,48,59,57,22,57)
    quad(bg,14,12,49.5,12,58,20.5,14,20.5)
    rect(bg,14,20.5,44,27)
    quad(bg,14,47.5,58,47.5,58,56,22.5,56)
    if kind=="power" then bolt(24,19,1.22,c)
    elseif kind=="metal" then ingot(23,21,1.3,c)
    elseif kind=="com" or kind=="bot" then
        quad(c,23,28,30,22,42,22,49,28)
        rect(c,23,28,26,10)
        quad(c,23,38,34,38,34,47,27,44)
        quad(c,38,38,49,38,45,44,38,47)
        quad(bg,26,30,46,30,43,35,29,35)
        rect(c,35,32,2,7)
        if kind=="com" then
            quad(c,20,19,27,26,27,35,20,30)
            quad(c,52,19,52,30,45,35,45,26)
            rect(bg,35,22,2,5)
        end
    elseif kind=="factory" then
        rect(c,22,31,28,14); rect(c,43,21,5,10)
        quad(c,22,31,31,24,31,32,22,32)
        quad(c,31,31,40,24,40,32,31,32)
        rect(bg,26,35,4,4); rect(bg,33,35,4,4); rect(bg,40,35,5,10)
    elseif kind=="tank" then
        quad(c,21,35,51,35,46,43,25,43)
        rect(c,27,27,14,6); rect(c,40,28,12,3)
        rect(c,30,24,7,3); rect(bg,26,37,20,2)
    elseif kind=="turret" then
        rect(c,23,42,26,4); rect(c,28,34,16,6)
        quad(c,25,34,29,27,43,27,47,34)
        quad(c,33,29,46,19,50,22,39,30)
        rect(bg,31,31,8,2)
    elseif kind=="air" then
        quad(c,34,23,36,17,38,23,39,44)
        quad(c,33,25,39,25,38,43,33,43)
        quad(c,33,27,33,36,20,39,20,35)
        quad(c,39,27,52,35,52,39,39,36)
        quad(c,34,40,38,40,45,47,27,47)
    elseif kind=="ship" then
        quad(c,20,33,52,33,45,42,26,42)
        rect(c,26,27,15,5); rect(c,31,22,5,5); rect(c,24,44,24,2)
    elseif kind=="builder" then
        quad(c,24,24,28,20,49,41,45,45)
        quad(c,39,19,44,24,26,42,21,37)
        quad(c,21,39,30,30,36,36,27,45)
    else
        rect(c,23,42,26,3); rect(c,27,35,18,6); rect(c,34,20,4,15)
        rect(c,27,24,18,3); rect(c,24,21,3,8); rect(c,45,21,3,8)
    end
end
local function geometry(data,hot)
    local theme=data.theme
    local c=theme[1]
    rect(panel,0,0,540,200)
    rect(edge,0,0,540,1); rect(edge,539,0,1,200); rect(edge,0,199,540,1)
    rect(c,0,0,126,3)
    for x=130,146,8 do quad(c,x,0,x+5,0,x+2,3,x-3,3) end
    rect(theme[2],0,4,4,57)
    local hp=data.gauge
    local hColor=(data.tag==L("완성도","Progress") and aqua) or (hp<0.28 and coral) or (hp<0.55 and gold) or (data.live and mint or muted)
    for i=0,11 do
        local x=358+i*14
        rect(groove,x,5,12,5)
        rect(hColor,x,5,12*min(1,max(0,hp*12-i)),5)
    end
    rect(line,12,63,514,1)
    rect(c,16,74,6,6)
    rect(row1,10,89,519,32); rect(row2,10,122,519,32)
    rect(steel,10,89,3,32); rect(gold,10,122,3,32)
    local n=#data.headers-1
    for i=0,n-1 do rect(line,95+i*434/n,94,1,55) end
    rect(line,12,162,514,1)
    rect(hot and theme[3] or row1,463,166,66,29)
    rect(c,463,173,2,15)
    local count=#data.footer
    for i=1,count-1 do rect(line,10+i*446/count,171,1,19) end
end

local regular,strong
local textScale=1
local function fitText(font,txt,size,width,minSize)
    txt=tostring(txt)
    size=size*textScale
    local extent=font:GetTextWidth(txt)
    if extent*size>width then
        -- Preserve every digit for large prices and fractional rates. Leave
        -- a small tolerance for rounding after fitting the text exactly.
        local numeric=txt:find("^%d") or txt:find("−",1,true) or txt:find("^%+%d")
        size=max(minSize and min(size,minSize) or size*(numeric and 0.6 or 0.80),width/extent)
        if extent*size>width+0.001 then
            local prefix=""
            for glyph in txt:gmatch("[^\128-\191][\128-\191]*") do
                if font:GetTextWidth(prefix..glyph.."…")*size>width then break end
                prefix=prefix..glyph
            end
            txt=prefix.."…"
        end
    end
    return txt,size
end
local weaponNames = {
    ["a2g heat ray"]="공대지 열선",
    ["aa2missile"]="대공 미사일",
    ["advanced d2a rapid missile launcher"]="고급 속사 대공 미사일 발사기",
    ["advanced g2a rapid missile launcher"]="고급 속사 지대공 미사일 발사기",
    ["advanced g2a salvo missile launcher"]="고급 지대공 다연장 미사일",
    ["advanced rapid-fire anti-air missile launcher"]="고급 속사 대공 미사일 발사기",
    ["advanced salvo anti-air missile launcher"]="고급 대공 다연장 미사일",
    ["advanced scatterfire warheads"]="고급 산탄 탄두",
    ["advtorpedo"]="개량형 어뢰",
    ["ak bomb"]="에이케이 폭탄",
    ["anti radar/minefield/jammer magnetic impulse bomb"]="레이더·지뢰·교란기 무력화 펄스 폭탄",
    ["anti radar/minefield/jammer magnetic impulse rocket"]="레이더·지뢰·교란기 무력화 펄스 로켓",
    ["anti-air flak cannon"]="대공 파편포",
    ["anti-air flak cannons"]="대공 파편포",
    ["anti-air missile launcher"]="대공 미사일 발사기",
    ["anti-air missiles"]="대공 미사일",
    ["anti-radar/jammer/mine electromagnetic payload"]="레이더·교란기·지뢰 무력화 탄두",
    ["anti-swarm aoe flamethrower"]="다수 표적용 광역 화염방사기",
    ["anti-swarm constant wave g2g laser"]="다수 표적용 지대지 연속 레이저",
    ["apollyon"]="아폴리온",
    ["arcing stun beam"]="연쇄 마비 광선",
    ["area control riot cannon"]="지역 제압용 진압포",
    ["arm heat ray"]="아르마다 열선",
    ["armageddon heat ray"]="아마겟돈 열선",
    ["asteroid"]="소행성",
    ["ballistic g2g aoe plasma cannon"]="지대지 광역 곡사 플라스마포",
    ["banisher"]="배니셔",
    ["banthstep"]="밴시의 발구르기",
    ["battleshipcannon"]="전함 주포",
    ["birdshot cannon"]="산탄포",
    ["blob"]="점액탄",
    ["boom"]="폭발",
    ["burst-fire a2a machine gun"]="공대공 점사 기관총",
    ["burst-fire machine gun"]="점사 기관총",
    ["caliburn s2g tachyon accelerator beam"]="칼리번 함대지 타키온 가속 광선",
    ["catapultrockets"]="캐터펄트 로켓",
    ["ceg test projectile"]="폭발 효과 시험탄",
    ["claws"]="발톱",
    ["close-quarters emp scattergun"]="근접 전자기 산탄포",
    ["close-quarters g2g gauss-cannon"]="근접 지대지 가우스포",
    ["close-quarters g2g lightning rifle"]="근접 지대지 전격소총",
    ["close-quarters g2g lightning tubes"]="근접 지대지 전격 발사관",
    ["close-quarters g2g lightning turret"]="근접 지대지 전격 포탑",
    ["close-quarters heatray"]="근접 열선",
    ["close-quarters impulsion blaster"]="근접 충격포",
    ["close-quarters light emp laser"]="경량 근접 전자기 레이저",
    ["close-quarters light g2g laser"]="경량 근접 지대지 레이저",
    ["close-quarters light heat ray"]="경량 근접 열선",
    ["close-quarters lightning turret"]="근접 전격 포탑",
    ["cluster munitions"]="집속탄",
    ["coconut.jpg"]="코코넛",
    ["commandoblaster"]="코만도 블래스터",
    ["compact railgun"]="소형 레일건",
    ["controlblob"]="점액 제어기",
    ["corseaadvancedbombs"]="코텍스 개량형 해상 폭탄",
    ["crawlingbomb dummy weapon"]="자폭 봇 모의 무장",
    ["daedalus"]="다이달로스",
    ["darkmatter photon-disruptor"]="암흑물질 광자 교란기",
    ["deadly defensive spores"]="방어용 맹독 포자",
    ["deck torpedo launcher"]="갑판 어뢰 발사기",
    ["decoy-disintegrator"]="미끼 분해포",
    ["demon's maw; heavy long range aoe flamethrower"]="악마의 아귀 · 장거리 중화염방사기",
    ["depth charge drones"]="폭뢰 드론",
    ["depthcharge launcher"]="폭뢰 발사기",
    ["devour disruptor"]="포식 교란기",
    ["devour line"]="포식 광선",
    ["disintegrator"]="분해포 (디건)",
    ["disruptor bolt"]="교란탄",
    ["double close-quarters gauss cannon"]="쌍열 근접 가우스포",
    ["dragon's maw: heavy medium range aoe flamethrower"]="용의 아귀 · 중거리 중화염방사기",
    ["drone targeting system"]="드론 조준 장치",
    ["droppod"]="강하 캡슐",
    ["dual ballistics drone control matrix"]="탄도 드론 2기 제어기",
    ["dual close-quarters g2g laser"]="쌍열 근접 지대지 레이저",
    ["dual experimental thermal ordnance generators"]="실험형 쌍열 열탄 생성기",
    ["dual heavy assault kinetic shotgun"]="쌍열 중형 돌격 산탄포",
    ["dual medium plasma gauss cannons"]="쌍열 중형 플라스마 가우스포",
    ["dual naval-series rail accelerators"]="함선용 쌍열 레일 가속포",
    ["dual quad-barrelled long-range cluster plasma cannon"]="4연장 장거리 집속 플라스마포 2문",
    ["dual rotary heavy-calibre machine guns"]="쌍열 대구경 회전 기관총",
    ["dual rotary machine guns"]="쌍열 회전 기관총",
    ["dual rotary microflak cannons"]="쌍열 회전 소형 파편포",
    ["dual-feed medium shotgun"]="이중 급탄식 중형 산탄포",
    ["dual-salvo medium rocket launcher"]="중형 2연발 로켓 발사기",
    ["dual-unit heatray-drone control matrix"]="열선 드론 2기 제어기",
    ["dummy weapon"]="모의 무장",
    ["eater beam"]="포식 광선",
    ["eater blast"]="포식 폭발",
    ["emp damage-mitigating flashbang"]="피해 경감 전자기 섬광탄",
    ["emp grenade"]="전자기 수류탄",
    ["experimental g2g eradicator heat ray"]="실험형 지대지 절멸 열선",
    ["experimental thermal ordnance generators"]="실험형 열탄 생성기",
    ["eye laser"]="안구 레이저",
    ["eyelaser"]="안구 레이저",
    ["far unit sensor"]="원거리 유닛 감지기",
    ["feeding shield"]="흡수 방어막",
    ["flakcannon"]="대공 파편포",
    ["flamethrower"]="화염방사기",
    ["footsteps"]="발구르기",
    ["forwards plasma cannon"]="전방 플라스마포",
    ["gattling"]="개틀링포",
    ["gauss volley"]="가우스 일제 사격",
    ["gauss volley finale"]="가우스 마무리 사격",
    ["gauss-impulse guns"]="가우스 충격포",
    ["gausscannon"]="가우스포",
    ["goobombs"]="점액 폭탄",
    ["goolauncher"]="점액 발사기",
    ["guided a2a missile launcher"]="공대공 유도 미사일 발사기",
    ["guided a2a/a2g missile launcher"]="공대공·공대지 유도 미사일 발사기",
    ["guided g2a missile launcher"]="지대공 유도 미사일 발사기",
    ["hades"]="하데스",
    ["hard-plasma mining tool"]="채광용 고밀도 플라스마 절단기",
    ["heatray"]="열선",
    ["heavy a2a gatling guns"]="대구경 공대공 개틀링포",
    ["heavy a2g armor-piercing sabot missile launcher"]="중량 공대지 관통 미사일 발사기",
    ["heavy a2g emp beam"]="고출력 공대지 전자기 광선",
    ["heavy a2g emp warheads"]="중량 공대지 전자기 탄두",
    ["heavy a2g impulse warheads"]="중량 공대지 충격 탄두",
    ["heavy a2g incinerating warheads"]="중량 공대지 소이탄",
    ["heavy a2g napalm warheads"]="중량 공대지 네이팜탄",
    ["heavy a2g phoenix flame heat ray"]="불사조의 불꽃 · 공대지 열선",
    ["heavy a2g shrapnel missiles"]="대형 공대지 파편 미사일",
    ["heavy anti-air railgun"]="대형 대공 레일건",
    ["heavy aoe g2g plasma cannon"]="대형 지대지 광역 플라스마포",
    ["heavy artillery cluster plasma cannon"]="중포병용 집속 플라스마포",
    ["heavy ballistic underwater cannon"]="대형 수중 탄도포",
    ["heavy burst-fire napalm artillery tri-cannons"]="3연장 네이팜 점사 중포",
    ["heavy g2a flak cannon"]="대구경 지대공 파편포",
    ["heavy g2g barrage plasma battery"]="지대지 탄막 플라스마 중포대",
    ["heavy g2g cleansing heat ray"]="고출력 지대지 정화 열선",
    ["heavy g2g dual-missile launcher"]="대형 지대지 쌍열 미사일 발사기",
    ["heavy g2g guided starburst missile launcher"]="대형 지대지 수직 유도 미사일",
    ["heavy g2g high energy laser"]="고출력 지대지 레이저",
    ["heavy g2g long range plasma cannon"]="장거리 지대지 플라스마 중포",
    ["heavy g2g plasma cannon"]="지대지 플라스마 중포",
    ["heavy g2g rocket launcher"]="대형 지대지 로켓 발사기",
    ["heavy g2g sabot rocket launcher"]="대형 지대지 관통 로켓 발사기",
    ["heavy g2g sustained heat ray"]="고출력 지대지 지속 열선",
    ["heavy g2g/g2a barrage missile launcher"]="지상·대공 중미사일 포대",
    ["heavy guided torpedo launcher"]="대형 유도 어뢰 발사기",
    ["heavy homing torpedo launcher"]="대형 추적 어뢰 발사기",
    ["heavy lighting cannon"]="대형 전격포",
    ["heavy long range aoe flamethrower"]="장거리 광역 중화염방사기",
    ["heavy long range g2g aoe plasma cannon"]="장거리 지대지 광역 플라스마 중포",
    ["heavy long-range cluster plasma cannon"]="장거리 집속 플라스마 중포",
    ["heavy long-range g2a guided missile launcher"]="장거리 지대공 유도 중미사일",
    ["heavy long-range g2g ballistic missile launcher"]="장거리 지대지 중탄도 미사일",
    ["heavy long-range g2g emp starburst rocket"]="장거리 지대지 전자기 중로켓",
    ["heavy long-range g2g high-trajectory starburst rocket launcher"]="장거리 지대지 고각 수직 중로켓",
    ["heavy long-range g2g plasma cannon"]="장거리 지대지 플라스마 중포",
    ["heavy long-range g2g starburst rocket launcher"]="장거리 지대지 수직 중로켓",
    ["heavy long-range g2g tachyon accelerator beam"]="장거리 지대지 타키온 가속 광선",
    ["heavy long-range g2g tachyon beam"]="장거리 지대지 타키온 광선",
    ["heavy long-range high-trajectory cluster plasma cannon"]="장거리 고각 집속 플라스마 중포",
    ["heavy long-range homing torpedo launcher"]="장거리 대형 추적 어뢰 발사기",
    ["heavy long-range plasma bombardment cannon"]="장거리 포격용 플라스마 중포",
    ["heavy long-range plasma cannon"]="장거리 플라스마 중포",
    ["heavy long-range vertical salvo rocket launcher"]="장거리 수직 다연장 중로켓",
    ["heavy napalm launcher"]="대형 네이팜 발사기",
    ["heavy plasma blast cannon"]="대구경 플라스마 폭발포",
    ["heavy plasma blaster"]="대형 플라스마 블래스터",
    ["heavy rapid-fire machine gun"]="속사 중기관총",
    ["heavy riot blast cannon"]="대형 폭발식 진압포",
    ["heavy riot cannon"]="대형 진압포",
    ["heavy rotary cannon"]="대구경 회전포",
    ["heavy rotary plasma cannon"]="회전식 플라스마 중포",
    ["heavy sustained sweepfire heat ray"]="고출력 연속 소사 열선",
    ["heavy sweepfire heatray"]="고출력 소사 열선",
    ["heavy vertical rocket pod"]="대형 수직 로켓 포드",
    ["heavyblaster"]="대형 블래스터",
    ["heavycannon"]="중포",
    ["heavyrockets"]="중로켓",
    ["hexaburst homing siege rockets"]="공성용 6연발 추적 로켓",
    ["high energy a2g laser"]="고에너지 공대지 레이저",
    ["high energy g2g laser"]="고에너지 지대지 레이저",
    ["high velocity a2a missile launcher"]="고속 공대공 미사일 발사기",
    ["high-energy long-range g2g/g2a lazor of deeeeeewwwwwwmmmmmm"]="장거리 지상·대공 파멸 레이저",
    ["highenergylaser"]="고에너지 레이저",
    ["homing depth charge launcher"]="추적 폭뢰 발사기",
    ["homing torpedo launcher"]="추적 어뢰 발사기",
    ["huge g2g plasma cannon"]="초대형 지대지 플라스마포",
    ["icbm intercepting missile launcher"]="대륙간 탄도탄 요격 미사일 발사기",
    ["icbm interceptor missile launcher"]="대륙간 탄도탄 요격 미사일 발사기",
    ["intercontinental ballistic nuclear warhead"]="대륙간 탄도 미사일 핵탄두",
    ["intercontinental thermonuclear ballistic missile"]="대륙간 열핵 탄도 미사일",
    ["j7laser"]="J7 지상·대공 레이저",
    ["j7nslaser"]="J7 수중 레이저",
    ["j8laser"]="J8 레이저",
    ["j8nslaser"]="J8 수중 레이저",
    ["juggstep"]="저거너트 발구르기",
    ["karganethmissiles"]="카르가네스 미사일",
    ["karkinos"]="카르키노스",
    ["keres"]="케레스",
    ["krogaim"]="크로그 조준기",
    ["krogcrush"]="크로그 분쇄",
    ["krogheatray"]="크로그 열선",
    ["krogrestore"]="크로그 복구",
    ["krogstep"]="크로그 발구르기",
    ["l2decklaser"]="2단계 갑판 레이저",
    ["laser"]="레이저",
    ["laserroar"]="포효 레이저",
    ["legionminebomb"]="리전 지뢰탄",
    ["level1torpedolauncher"]="1단계 어뢰 발사기",
    ["light a2a missile launcher"]="경량 공대공 미사일 발사기",
    ["light a2g discharge blaster"]="경량 공대지 방전포",
    ["light a2g impulse warheads"]="경량 공대지 충격 탄두",
    ["light aa rotary gun"]="경량 대공 회전포",
    ["light anti-air railgun"]="경량 대공 레일건",
    ["light close-quarters fast-firing g2g laser"]="경량 근접 지대지 속사 레이저",
    ["light close-quarters g2g heat ray"]="경량 근접 지대지 열선",
    ["light close-quarters g2g laser"]="경량 근접 지대지 레이저",
    ["light close-quarters g2g laser turret"]="경량 근접 지대지 레이저 포탑",
    ["light close-quarters g2g/g2a laser"]="경량 근접 레이저 (지상·대공)",
    ["light close-quarters gauss cannon"]="경량 근접 가우스포",
    ["light close-quarters laser"]="경량 근접 레이저",
    ["light close-quarters plasma cannon"]="경량 근접 플라스마포",
    ["light emp laser"]="경량 전자기 레이저",
    ["light g2a gatling gun"]="경량 지대공 개틀링포",
    ["light g2a missile launcher"]="경량 지대공 미사일 발사기",
    ["light g2g heat ray"]="경량 지대지 열선",
    ["light g2g laser"]="경량 지대지 레이저",
    ["light g2g laser turret"]="경량 지대지 레이저 포탑",
    ["light g2g missile launcher"]="경량 지대지 미사일 발사기",
    ["light g2g plasma cannon"]="경량 지대지 플라스마포",
    ["light g2g plasma cannon (low trajectory)"]="경량 지대지 저각 플라스마포",
    ["light guided a2a missile launcher"]="경량 공대공 유도 미사일",
    ["light homing torpedo launcher"]="경량 추적 어뢰 발사기",
    ["light long-range g2g starburst rocket launcher"]="경량 장거리 지대지 수직 로켓",
    ["light long-range plasma cannon"]="경량 장거리 플라스마포",
    ["light plasma blaster"]="경량 플라스마 블래스터",
    ["light salvo missile launcher"]="경량 다연장 미사일 발사기",
    ["light torpedo launcher"]="경량 어뢰 발사기",
    ["light underwater-combat laser"]="경량 수중 전투 레이저",
    ["lightartillery"]="경야포",
    ["lightcannon"]="경포",
    ["lightlaser"]="경량 레이저",
    ["long range aoe flamethrower"]="장거리 광역 화염방사기",
    ["long range bot cannon"]="장거리 봇 탑재포",
    ["long range emp laser"]="장거리 전자기 레이저",
    ["long range g2g plasma cannon"]="장거리 지대지 플라스마포",
    ["long range missile battery"]="장거리 미사일 포대",
    ["long range plasma cannon"]="장거리 플라스마포",
    ["long range tactical g2g nuclear warheads"]="장거리 지대지 전술 핵탄두",
    ["long-range advanced torpedo launcher"]="장거리 개량 어뢰 발사기",
    ["long-range anti-air missile launcher"]="장거리 대공 미사일 발사기",
    ["long-range g2a guided missile launcher"]="장거리 지대공 유도 미사일 발사기",
    ["long-range g2g armor-piercing rifle"]="장거리 지대지 대물 소총",
    ["long-range g2g cluster plasma cannon"]="장거리 지대지 집속 플라스마포",
    ["long-range g2g heavy cluster plasma cannon"]="장거리 지대지 집속 플라스마 중포",
    ["long-range g2g plasma cannon"]="장거리 지대지 플라스마포",
    ["long-range g2g tachyon accelerator"]="장거리 지대지 타키온 가속기",
    ["long-range heavy g2a missile launcher"]="장거리 지대공 중미사일 발사기",
    ["long-range heavy torpedo"]="장거리 중어뢰",
    ["long-range high-trajectory 63-salvo plasma launcher"]="장거리 고각 63연발 플라스마 발사기",
    ["long-range high-trajectory g2g plasma cannon"]="장거리 지대지 고각 플라스마포",
    ["long-range naval cluster artillery cannon"]="장거리 함포용 집속탄",
    ["long-range plasma bombardment cannons"]="장거리 포격용 플라스마포",
    ["long-range plasma cannon"]="장거리 플라스마포",
    ["long-range rapid-fire g2a missile launcher"]="장거리 속사 지대공 미사일",
    ["long-range tachyon emitter"]="장거리 타키온 방사기",
    ["long-range tactical hellfire napalm shell"]="장거리 전술 지옥불 네이팜탄",
    ["lootbox"]="전리품 상자",
    ["mantis"]="맨티스",
    ["martyr trigger"]="순교자 기폭 장치",
    ["medium a2g impulse warheads"]="중형 공대지 충격 탄두",
    ["medium a2g incinerating warheads"]="중형 공대지 소이탄",
    ["medium blast riot cannon"]="중형 폭발식 진압포",
    ["medium depthcharge launcher"]="중형 폭뢰 발사기",
    ["medium emp turret"]="중형 전자기 포탑",
    ["medium g2a flak blunderbuss"]="중형 지대공 산탄 파편포",
    ["medium g2g gauss cannon"]="중형 지대지 가우스포",
    ["medium g2g gauss-cannon"]="중형 지대지 가우스포",
    ["medium g2g heat ray"]="중형 지대지 열선",
    ["medium g2g plasma cannon"]="중형 지대지 플라스마포",
    ["medium g2g rocket launcher"]="중형 지대지 로켓 발사기",
    ["medium homing torpedo launcher"]="중형 추적 어뢰 발사기",
    ["medium lightning cannon"]="중형 전격포",
    ["medium long-range s2g missile launcher"]="중형 장거리 함대지 미사일 발사기",
    ["medium range g2a aa missiles"]="중거리 지대공 미사일",
    ["medium shotgun"]="중형 산탄포",
    ["medium sweepfire heatray"]="중형 소사 열선",
    ["medium-range anti-air missile launcher"]="중거리 대공 미사일 발사기",
    ["medium-range g2g plasma cannon"]="중거리 지대지 플라스마포",
    ["mediumplasmacannon"]="중형 플라스마포",
    ["meteorlauncher"]="운석 발사기",
    ["mine detonator"]="지뢰 기폭 장치",
    ["mini plasma volley energy charger (supplies energy to mini starfall cannon)"]="소형 스타폴 플라스마 충전기",
    ["mini rapid-fire long-range plasma cannon"]="소형 장거리 속사 플라스마포",
    ["missile launcher"]="미사일 발사기",
    ["missiles"]="미사일",
    ["mk-ii torpedo launcher"]="2형 어뢰 발사기",
    ["mk-iii torpedo launcher"]="3형 어뢰 발사기",
    ["mk-iv torpedo launcher"]="4형 어뢰 발사기",
    ["mk-ix torpedo launcher"]="9형 어뢰 발사기",
    ["mk-v torpedo launcher"]="5형 어뢰 발사기",
    ["mk-vi torpedo launcher"]="6형 어뢰 발사기",
    ["mk-vii torpedo launcher"]="7형 어뢰 발사기",
    ["mk-viii torpedo launcher"]="8형 어뢰 발사기",
    ["mk-x torpedo launcher"]="10형 어뢰 발사기",
    ["multi-drone control matrix"]="다중 드론 제어기",
    ["napalm breath"]="네이팜 화염 숨결",
    ["napalm launcher"]="네이팜 발사기",
    ["napalm shotgun"]="네이팜 산탄포",
    ["navalplasmarepulsor"]="함선용 플라스마 반발막",
    ["nearby ground unit sensor"]="근거리 지상 유닛 감지기",
    ["newest nuke"]="최신형 핵탄두",
    ["nuclear launch"]="핵미사일 발사",
    ["overcharged dreadshot ion accelerator"]="과충전 드레드샷 이온 가속기",
    ["packhound torpedo system"]="팩하운드 어뢰 체계",
    ["parabolic trajectory g2g multi-rocket launcher"]="지대지 곡사 다연장 로켓",
    ["parabolic trajectory multi-rocket launcher"]="곡사 다연장 로켓",
    ["phoenixblast"]="피닉스 폭발",
    ["pincercannon"]="핀서 주포",
    ["plasma burst"]="플라스마 점사",
    ["plasma cluster burst"]="집속 플라스마 점사",
    ["plasma repulsor"]="플라스마 반발막",
    ["plasma volley energy charger (supplies energy to starfall cannon)"]="스타폴 플라스마 충전기",
    ["plasmacannon"]="플라스마포",
    ["plasmarepulsor"]="플라스마 반발막",
    ["pod barrage"]="포드 일제 사격",
    ["pod rain"]="포드 폭격",
    ["pod stream"]="포드 연사",
    ["poisonarrowcannon"]="포이즌 애로우 주포",
    ["pop-up anti-swarm aoe flamethrower"]="매립식 광역 화염방사기",
    ["pop-up heavy  long range g2g plasma cannon"]="매립식 장거리 지대지 플라스마 중포",
    ["pop-up heavy  long range g2g plasna cannon"]="매립식 장거리 지대지 플라스마 중포",
    ["pop-up heavy g2g gauss cannon"]="매립식 지대지 가우스 중포",
    ["pop-up heavy g2g grenade launcher"]="매립식 지대지 중유탄 발사기",
    ["pop-up long-range g2g cluster plasma cannon"]="매립식 장거리 지대지 집속 플라스마포",
    ["pop-up long-range heavy g2g cluster plasma cannon"]="매립식 장거리 지대지 집속 플라스마 중포",
    ["pop-up long-range heavy g2g plasma cannon"]="매립식 장거리 지대지 플라스마 중포",
    ["pop-up rapid-fire g2a missile launcher"]="매립식 속사 지대공 미사일 발사기",
    ["primary rapid-fire heavy long-range plasma cannon"]="장거리 속사 플라스마 주포",
    ["quad medium plasma gauss cannons"]="4연장 중형 플라스마 가우스포",
    ["rail gun"]="레일건",
    ["rail gun rapid"]="속사 레일건",
    ["railgun"]="레일건",
    ["raise arc"]="고각 조정",
    ["rapid armor-piercing torpedoes"]="고속 관통 어뢰",
    ["rapid-fire a2g machine guns"]="속사 공대지 기관총",
    ["rapid-fire a2g plasma guns"]="속사 공대지 플라스마포",
    ["rapid-fire anti-air machine guns"]="속사 대공 기관총",
    ["rapid-fire close quarters g2g armor-piercing laser"]="근접 지대지 속사 관통 레이저",
    ["rapid-fire close quarters machine guns"]="근접 속사 기관총",
    ["rapid-fire close-quarters a2g plasma guns"]="근접 속사 공대지 플라스마포",
    ["rapid-fire close-quarters g2g plasma guns"]="근접 속사 지대지 플라스마포",
    ["rapid-fire close-quarters plasma gun"]="근접 속사 플라스마포",
    ["rapid-fire close-quarters plasma turret"]="근접 속사 플라스마 포탑",
    ["rapid-fire dual a2a machine guns"]="쌍열 속사 공대공 기관총",
    ["rapid-fire gatling gun"]="속사 개틀링포",
    ["rapid-fire gauss cannon"]="속사 가우스포",
    ["rapid-fire huge g2g plasma guns"]="초대형 속사 지대지 플라스마포",
    ["rapid-fire long-range g2a missile barrel"]="장거리 속사 지대공 미사일",
    ["rapid-fire long-range plasma cannon"]="장거리 속사 플라스마포",
    ["rapid-fire machine gun"]="속사 기관총",
    ["rapid-fire plasma cannon"]="속사 플라스마포",
    ["rapid-fire short range machine guns"]="단거리 속사 기관총",
    ["rapid-firing close-quarters g2g plasma guns"]="근접 속사 지대지 플라스마포",
    ["rapidartillery"]="속사 야포",
    ["rapidsammissile"]="속사 지대공 미사일",
    ["raptorclaws"]="랩터 발톱",
    ["riotcannon"]="진압포",
    ["rocket"]="로켓",
    ["rockets"]="로켓",
    ["rotary microflak cannon"]="회전식 소형 파편포",
    ["salvo anti-air missile launcher"]="다연장 대공 미사일 발사기",
    ["scatter beamer"]="산란 광선포",
    ["scav rapid fire plasma gun"]="스캐빈저 속사 플라스마포",
    ["secondary rapid-fire heavy plasma cannon"]="속사 플라스마 부포",
    ["seismic charge"]="지진 폭약",
    ["self-destruction"]="자폭",
    ["short-range lightning discharge"]="단거리 전격 방출기",
    ["shotgun"]="산탄포",
    ["shoulderrockets"]="어깨 장착 로켓",
    ["siege rail accelerator"]="공성 레일 가속포",
    ["smart artillery targeting system"]="지능형 포병 조준 장치",
    ["sniperweapon"]="저격총",
    ["snub-nose railgun"]="단축형 레일건",
    ["spam unit sensor"]="물량 감지기",
    ["special darkmatter photon-disruptor"]="특수 암흑물질 광자 교란기",
    ["special epic squad cannon"]="특수 정예 분대포",
    ["spike"]="가시",
    ["submerged torpedo launcher"]="수중 어뢰 발사기",
    ["tactical nuclear a2g homing missile"]="공대지 전술 핵 유도 미사일",
    ["tactical nuclear homing missile"]="전술 핵 유도 미사일",
    ["targeting system"]="조준 장치",
    ["teleporter"]="순간이동기",
    ["thermite heatray"]="테르밋 열선",
    ["thermite heavy medium range aoe flamethrower"]="테르밋 중거리 광역 중화염방사기",
    ["torpedo"]="어뢰",
    ["torpedo launcher"]="어뢰 발사기",
    ["triton"]="트리톤",
    ["turbo anti-air missiles"]="고속 대공 미사일",
    ["turbo gauss volley"]="고속 가우스 일제 사격",
    ["turbo long range plasma cannon"]="고속 장거리 플라스마포",
    ["turbo missile launcher"]="고속 미사일 발사기",
    ["turbo napalm shotgun"]="고속 네이팜 산탄포",
    ["turbo pod stream"]="고속 포드 연사",
    ["turbo rapid-fire close quarters g2g armor-piercing laser"]="고속 근접 지대지 관통 레이저",
    ["turboweapongapdelay"]="고속 무장 대기 시간",
    ["turret laser"]="포탑 레이저",
    ["twin rapid-fire machine guns"]="쌍열 속사 기관총",
    ["two-round burst fire plasma cannon"]="2연발 플라스마포",
    ["ultra heavy bombs"]="초중량 폭탄",
    ["ultra heavy juggernaut-spec heatray"]="저거너트 전용 초고출력 열선",
    ["ultra heavy riot autocannon"]="초대형 진압 기관포",
    ["ultra high energy a2g laser"]="초고에너지 공대지 레이저",
    ["ultra highenergylaser"]="초고에너지 레이저",
    ["ultravioletraybeam"]="자외선 광선",
    ["underwater torpedo launcher"]="수중 어뢰 발사기",
    ["uwsupernovabeam"]="수중 초신성 광선",
    ["very long-range high-trajectory 63-salvo plasma launcher"]="초장거리 고각 63연발 플라스마 발사기",
    ["volcano fireball"]="화산 화염탄",
    ["vtol sensor"]="항공기 감지기",
    ["vtol torpedo launcher"]="항공기 탑재 어뢰 발사기",
}

-- The English strings above are the mounted weapons' descriptions, not the
-- internal definition keys. An unknown description still has a useful class.
local armorNames, weaponClasses
lang.bind(function()
    armorNames={
        default=L("일반","Default"),standard=L("표준","Normal"),commanders=L("사령관","Commander"),scavboss=L("스캐빈저 보스","Scavenger boss"),
        indestructable=L("파괴 불가","Invulnerable"),crawlingbombs=L("자폭 봇","Bomb bot"),mines=L("지뢰","Mine"),nanos=L("건설 포탑","Build turret"),
        vtol=L("항공기","Aircraft"),shields=L("방어막","Shield"),lboats=L("소형 함선","Light ship"),hvyboats=L("대형 함선","Heavy ship"),subs=L("잠수함","Submarine"),
        raptor=L("랩터","Raptor"),raptorqueen=L("랩터 여왕","Raptor queen")
    }
    weaponClasses={
        Cannon=L("대포","Cannon"),BeamLaser=L("빔 레이저","Beam laser"),LaserCannon=L("레이저포","Laser cannon"),MissileLauncher=L("미사일 발사기","Missile launcher"),
        StarburstLauncher=L("수직 발사기","Vertical launcher"),TorpedoLauncher=L("어뢰 발사기","Torpedo launcher"),AircraftBomb=L("항공 폭탄","Bomb"),
        DGun=L("분해포 (디건)","Disintegrator"),Flame=L("화염방사기","Flamethrower"),LightningCannon=L("전격포","Lightning cannon"),EmgCannon=L("펄스포","Pulse cannon"),
        Melee=L("근접 공격","Melee"),Shield=L("방어막","Shield"),Rifle=L("소총","Rifle")
    }
end)
local armors=Game.armorTypes or {}
local function armorName(key) return armorNames[key] or L("기타","Other") end
local function weaponName(w)
    if not lang.ko then
        local name=(w.description or ""):gsub("\255...",""):gsub("[%z\1-\31]"," "):match("^%s*(.-)%s*$")
        if name and name~="" then return name end
        return weaponClasses[w.type] or "Special"
    end
    local raw=(w.description or ""):lower():gsub("^%s+",""):gsub("%s+$","")
    return weaponNames[raw] or weaponClasses[w.type] or L("특수 무기","Special")
end
local firingCycle
if VFS and VFS.Include then
    -- Use the same frame/beam, salvo and stockpile calculations as BAR.
    local ok,w=pcall(VFS.Include,"common/weapons.lua",{Game=Game,math=math,tonumber=tonumber},VFS.ZIP)
    if ok and type(w)=="table" then firingCycle=w.GetFiringCycle end
end
local function collectWeapons(d,id)
    local list,seen={},{}
    for index,mount in ipairs(d.weapons or {}) do
        local key=mount.weaponDef
        local w=WeaponDefs[key]
        local cp=w and w.customParams or {}
        if w and not positiveFlag(cp.bogus) and (tonumber(cp.weapons_group) or 0)>=0
            and (positive(w.range)>0 or w.type=="Shield" or positive(w.coverageRange)>0) then
            if seen[key] then
                seen[key].count=seen[key].count+1
            else
                local function state(field,base)
                    if id and S.GetUnitWeaponState then return S.GetUnitWeaponState(id,index,field) or base end
                    return base
                end
                local e={name=weaponName(w),count=1,group=num(cp.weapons_group),order=index,
                    range=state("range",w.range),reload=state("reloadTimeXP",w.reload),aoe=w.damageAreaOfEffect,
                    energy=positive(w.energyCost),metal=positive(w.metalCost),mods={}}
                list[#list+1]=e
                seen[key]=e
                local damages=w.damages or {}
                local base=positive(damages[armors.default or 0])
                local air=positive(damages[armors.vtol])
                local idx=air>base and armors.vtol or (armors.default or 0)
                local ref=max(base,air)
                if (w.name or ""):find("disintegrator",1,true) or (w.description or ""):lower()=="disintegrator" then
                    e.special=L("분해 공격","Disintegrate")
                elseif w.type=="Shield" then
                    e.special=L("방어막","Shield")
                    e.range=w.shieldRadius
                    e.metal,e.energy=0,0
                elseif positive(w.interceptor)>0 then
                    e.special=L("미사일 요격","Interceptor")
                    e.range=w.coverageRange or e.range
                elseif ref>0 then
                    local damage=ref
                    if id and S.GetUnitWeaponDamages then damage=S.GetUnitWeaponDamages(id,index,idx) or ref end
                    local volley,cycle
                    if firingCycle then
                        local ok,a,b=pcall(firingCycle,w,e.reload)
                        if ok then volley,cycle=a,b end
                    end
                    if not volley then
                        local n=(w.type=="BeamLaser" and not w.beamburst) and 1 or max(1,num(w.salvoSize))
                        volley=n*max(1,num(w.projectiles))
                        cycle=max(num(e.reload),n*positive(w.salvoDelay),positive(w.stockpileTime)/(Game.gameSpeed or 30))
                    end
                    e.burst=damage*volley
                    if positive(cycle)>0 then e.dps=e.burst/cycle end
                    if w.paralyzer then e.effect=L("마비","EMP") end
                    if cfg.mods==1 then
                        for i=0,#armors do
                            local keyName=armors[i]
                            local amt=damages[i]
                            if keyName and amt and keyName~="indestructable" and keyName~="shields" and
                                (i==(armors.default or 0) or amt~=base) then
                                e.mods[#e.mods+1]=armorName(keyName).." "..number(100*amt/ref).."%"
                            end
                        end
                    end
                else
                    e.special=L("특수 효과","Special effect")
                end
                if w.stockpile then e.stock=positive(w.stockpileTime)/(Game.gameSpeed or 30) end
                if cp.sweepfire_reloadtime then e.reload=num(cp.sweepfire_reloadtime) end
            end
        end
    end
    table.sort(list,function(a,b)
        if a.group==b.group then return a.order<b.order end
        return a.group<b.group
    end)
    return list
end

-- Retain the geometry and text for a snapshot.
local function sheet(width,style)
    return {w=width,style=style,shapes={},words={{},{}},buttons={}}
end
local function shape(c,fn,...)
    local a=c.shapes
    a[#a+1]={fn,...}
end
local function box(c,shade,x,y,w,h) shape(c,rect,shade,x,y,w,h) end

-- Use the same engine-owned build pictures as Grid Menu. Def IDs come from
-- the displayed snapshot, never a live object's ID or an inferred unit name.
local icons={}
do
    local paths={":l:LuaUI/Images/metal.png",":l:LuaUI/Images/energy.png"}
    local retryAt,now={},0
    function icons.tick(dt) now=now+dt end
    local function add(c,slot,key,x,y,size,fn,...)
        if cfg.icons~=1 or not gl.TexRect or not key then
            shape(c,fn,...)
            return
        end
        if not c.icons then c.icons={} end
        local batch=c.icons[slot]
        if not batch then
            batch={key=key}
            c.icons[slot]=batch
        end
        batch[#batch+1]={x=x,y=y,size=size,backup={fn,...}}
    end
    function icons.unit(c,data,x,y,size,fn,...)
        local def=UnitDefs[data.defID]
        local key=def and def.buildPic~="" and def.buildPic~=false and "#"..data.defID
        add(c,3,key,x,y,size,fn,...)
    end
    function icons.badge(c,data)
        icons.unit(c,data,13,11,46,emblem,data.symbol,data.theme)
    end
    function icons.resource(c,i,x,y,s,hue)
        -- x,y is the original vector's upper left. Center the square PNG
        -- at the same point as the taller lightning bolt.
        add(c,i,paths[i],x,y+(i==2 and 2*s or 0),20*s,i==1 and ingot or bolt,x,y,s,hue)
    end
    local function fallback(batch)
        for i=1,#batch do
            local a=batch[i].backup
            a[1](unpack(a,2))
        end
    end
    -- A 12-slot grid needs just two resource binds, not one per price.
    local function quads(batch)
        for i=1,#batch do
            local p=batch[i]
            local x,y,s=p.x,canvasH-p.y,p.size
            gl.TexCoord(0,1);vertex(x,y-s,0)
            gl.TexCoord(1,1);vertex(x+s,y-s,0)
            gl.TexCoord(1,0);vertex(x+s,y,0)
            gl.TexCoord(0,0);vertex(x,y,0)
        end
    end
    local function drawBatch(slot,batch)
        local key=batch.key
        if not retryAt[key] or now>=retryAt[key] then
            local ok,bound=pcall(gl.Texture,key)
            if ok and bound then
                retryAt[key]=nil
                paint(1,1,1,1)
                if slot~=3 and #batch>1 and GL.QUADS and gl.TexCoord then
                    gl.BeginEnd(GL.QUADS,quads,batch)
                else
                    -- BAR FlowUI uses the upper left as UV origin. Its normal
                    -- grid zoom is .025 * 1.5, plus .02 inside Draw.Unit.
                    local uv=slot==3 and .02875 or 0
                    for i=1,#batch do
                        local p=batch[i]
                        local top=canvasH-p.y
                        gl.TexRect(p.x,top-p.size,p.x+p.size,top,uv,1-uv,1-uv,uv)
                    end
                end
                gl.Texture(false)
                return true
            end
            gl.Texture(false)
            retryAt[key]=now+1
        end
        gl.BeginEnd(GL.TRIANGLES,fallback,batch)
    end
    function icons.draw(c)
        if not c.icons then return end
        c.missingIcon=false
        for slot=1,3 do
            local batch=c.icons[slot]
            if batch and not drawBatch(slot,batch) then c.missingIcon=true end
        end
    end
end
local function word(c,s,x,y,size,width,shade,bold,right,minSize)
    local a=c.words[bold and 2 or 1]
    a[#a+1]={s,x,y,size,width,shade or ink,right and "r" or "n",minSize}
end
local function group(c,y,title,subtitle)
    box(c,c.style[1],16,y-4,4,9)
    word(c,title,28,y,15,192,c.style[1],true)
    if subtitle then word(c,subtitle,c.w-18,y,13.5,c.w-248,dim,false,true) end
end
local function button(c,x,y,w,h,txt,key,value,active)
    local shade=active and accent or dim
    local i=#c.buttons+1
    c.buttons[i]={x=x,y=y,w=w,h=h,key=key,value=value}
    box(c,active and accent or edge,x,y,w,h)
    box(c,active and panel or row1,x+1,y+1,w-2,h-2)
    if active then box(c,shade,x+2,y+6,3,h-12) end
    local size=15.5
    word(c,txt,x+max(7,(w-strong:GetTextWidth(txt)*size)/2),y+h/2,size,w-11,shade,true)
end
local function finish(c,h)
    c.h=h
    return c
end
local function drawShapes(c)
    for i=1,#c.shapes do
        local a=c.shapes[i]
        a[1](unpack(a,2))
    end
end
local function drawSheet(c,hot)
    if c.legacy then
        geometry(c.legacy,hot)
    elseif c.overlay then
        -- The native map and unit portraits remain visible.
    elseif c.bg then
        rect(c.rule,0,0,c.w,c.h)
        rect(c.bg,1,1,c.w-2,c.h-2)
    else
        rect(edge,0,0,c.w,c.h)
        rect(panel,1,1,c.w-2,c.h-2)
        local stripe=c.style[1]
        rect(stripe,0,0,105,3)
        for x=110,126,8 do quad(stripe,x,0,x+5,0,x+2,3,x-3,3) end
    end
    drawShapes(c)
    local b=c.buttons[hot]
    if b then rect(c.mark and (b.selected and c.bg or c.mark) or accent,b.x+1,b.y+b.h-3,b.w-2,2) end
end
local function drawBox(c,x,y,k,hot,ky,fontScale)
    canvasH,textScale=c.h,fontScale or 1
    gl.PushMatrix()
    gl.Translate(x,y,0)
    gl.Scale(k,ky or k,1)
    gl.Texture(false)
    gl.BeginEnd(GL.TRIANGLES,drawSheet,c,hot)
    icons.draw(c)
    paint(1,1,1,1)
    for i=1,2 do
        local ft=i==1 and regular or strong
        local a=c.words[i]
        if #a>0 then
            ft:Begin()
            for j=1,#a do
                -- A sheet owns its labels until the snapshot or font changes.
                -- Reuse measured strings without retaining names from past frames.
                local item=a[j]
                if item.scale~=textScale then
                    item.text,item.size=fitText(ft,item[1],item[4],item[5],item[8])
                    item.scale=textScale
                end
                local shade=item[6]
                ft:SetTextColor(shade[1],shade[2],shade[3],1)
                ft:Print(item.text,item[2],canvasH-item[3]-item.size*.334,item.size,item[7])
            end
            ft:End()
        end
    end
    paint(1,1,1,1)
    gl.PopMatrix()
    canvasH,textScale=200,1
end
local function wordWrap(txt,width,size)
    local parts,buf={},""
    for t in txt:gmatch("%S+") do
        local candidate=buf=="" and t or buf.." "..t
        if buf~="" and regular:GetTextWidth(candidate)*size>width then
            parts[#parts+1]=buf
            buf=t
        else buf=candidate end
    end
    if buf~="" then parts[#parts+1]=buf end
    return parts
end
-- The quick view and the original view read the same snapshot. No extra
-- polling or issuing commands when the player holds the game's Shift key.
local function simpleRole(data)
    if not lang.ko then return data.desc end
    local d=UnitDefs[data.defID]
    if d.name=="armmex" or d.name=="cormex" or d.name=="legmex" then return "매장지에서 금속을 채굴합니다." end
    -- Preserve specialist commander roles. Only omit the English nickname in this view.
    local desc=data.desc:gsub("%s+%([A-Z][a-z][%a '%-]+%)$","")
    if desc=="" then return data.desc end
    return desc
end
-- Balance two lines without separating a resource from its amount.
local function wrapRole(text,limit,size)
    size=size or 16.5
    local total=regular:GetTextWidth(text)*size
    if total<=limit then return text,nil,size end
    if total<=limit*1.08 then return text,nil,size*limit/total end
    local first,second,best
    for pos in text:gmatch("() ") do
        local left,right=text:sub(1,pos-1),text:sub(pos+1)
        local a,b=regular:GetTextWidth(left)*size,regular:GetTextWidth(right)*size
        local cost=abs(a-b)
        if right:find("^%d") or right:find("^·") or left:find("·$") then cost=cost+limit end
        if left:find("%.$") or (lang.ko and left:find("합니다$")) then cost=cost-42 end
        if max(a,b)<=limit and (not best or cost<best) then first,second,best=left,right,cost end
    end
    if first then return first,second,size end
    size=min(size,15)
    local parts=wordWrap(text,limit,size)
    return parts[1] or "",parts[2] and (parts[2]..(#parts>2 and "…" or "")),size
end
-- Build the legacy table once per snapshot, including its measured labels.
-- Reserve both lines underneath the unit and health header for Korean prose.
local function legacyBase(data,fs)
    local c=sheet(540,data.theme)
    c.legacy,c.legacyScale=data,fs
    icons.badge(c,data)
    icons.resource(c,1,21,96,0.88,steel)
    icons.resource(c,2,22,127,0.86,gold)
    local fg=data.theme[1]
    word(c,data.name,70,18,22,275,ink,true,false,14)
    word(c,L("설정","Setup"),481,180,15.5,42,fg,true)
    local k=min(97,strong:GetTextWidth(data.kind)*15*fs)
    word(c,data.kind,70,46,15,97,fg,true)
    word(c,data.headers[1],29,77,14,63,fg,true)
    word(c,L("금속","Metal"),46,105,16,46,steel,true,false,12.5)
    word(c,L("에너지","Energy"),46,138,16,46,gold,true,false,12.5)
    local a,b,sz=wrapRole(simpleRole(data),444-k,14.5)
    if b then
        word(c,a,80+k,37.5,14.5/fs,444-k,dim)
        word(c,b,80+k,53.5,14.5/fs,444-k,dim)
    else
        word(c,a,80+k,46,sz,444-k,dim)
    end
    word(c,data.tag,358,21,14,50,dim)
    word(c,data.htext,524,21,16,114,ink,false,true)
    local w=434/(#data.headers-1)
    for i=2,#data.headers do
        local x=95+(i-1)*w-11
        word(c,data.headers[i],x,77,14.5,w-15,dim,false,true)
        for j=1,2 do
            local v=data.rows[j][i-1]
            word(c,v[1],x,105+(j-1)*33,18,w-19,v[2],false,true)
        end
    end
    local count=#data.footer
    for i=1,count do
        local item=data.footer[i]
        local col=446/count
        local right=10+i*col-12
        local limit=min(0.57*col,regular:GetTextWidth(item[1])*14.5*fs)
        word(c,item[1],right-col+24,180,14.5,limit,dim)
        word(c,item[2],right,180,16.5,col-32-limit,item[3],false,true)
    end
    return finish(c,200)
end
local function values(c,y,d,tip)
    local w=(c.w-32)/3
    local colors={steel,gold,c.style[1]}
    local a=UnitDefs[d.defID]
    local val={price(a.metalCost),price(a.energyCost),d.work and number(d.work)..L("초","s") or price(a.buildTime)}
    local titles={L("금속","Metal"),L("에너지","Energy"),d.work and L("예상 시간","Build time") or L("필요 작업량","Work")}
    local h=tip and 57 or 64
    for i=1,3 do
        local x=14+(i-1)*(w+2)
        local shift=i==3 and 10 or 29
        box(c,i==2 and row2 or row1,x,y,w,h)
        box(c,colors[i],x,y+4,2,h-8)
        if i==1 then icons.resource(c,1,x+10,y+9,0.73,steel)
        elseif i==2 then icons.resource(c,2,x+11,y+8,0.69,gold) end
        word(c,titles[i],x+shift,y+16,tip and 14.5 or 15,w-shift-6,colors[i],true)
        word(c,val[i],x+w-11,y+(tip and 40 or 44),tip and 21 or 23,w-18,ink,true,true)
    end
    return y+h
end
local function rateLine(c,y,title,m,e,sign)
    local width=(c.w-132)/2
    word(c,title,17,y,15,103,dim)
    for i=1,2 do
        local x=113+width*(i-1)
        if i==2 then box(c,line,x-9,y-7,1,14) end
        icons.resource(c,i,x,y-7,0.66,i==1 and steel or gold)
        local n=m
        if i==2 then n=e end
        local txt,col=rate(n,sign)
        word(c,txt,x+width-(i==1 and 20 or 3),y,16,width-(i==1 and 38 or 21),col,false,true)
    end
    return y+24
end
local function cursorCard(data,restricted)
    local d=UnitDefs[data.defID]
    local pic=cfg.icons==1
    local c=sheet((pic and 424 or 370)+(lang.ko and 0 or min(94,max(0,math.ceil(strong:GetTextWidth(data.name)*16-226)))),data.theme)
    local tintColor=data.theme[1]
    local status=restricted and L("생산 제한","Restricted") or data.kind
    local sw=min(100,strong:GetTextWidth(status)*14+20)
    local tx,ty=pic and 69 or 15,pic and 34 or 25
    if pic then icons.badge(c,data) end
    box(c,restricted and row2 or data.theme[2],c.w-sw-14,ty-13,sw,26)
    word(c,status,c.w-sw-4,ty,14,sw-14,restricted and coral or tintColor,true)
    word(c,data.name,tx,ty,21,c.w-sw-tx-23,ink,true,false,14)
    local y=pic and 74 or 51
    local lines=wordWrap(data.desc,c.w-32,15.5)
    for i=1,min(#lines,3) do
        local t=lines[i]
        if i==3 and #lines>3 then t=t.."…" end
        word(c,t,16,y,15.5,c.w-32,dim)
        y=y+20
    end
    local caption=data.theme==commander and L("기준 가치","Value") or data.headers[2]
    box(c,line,14,y+1,c.w-28,1)
    word(c,caption,16,y+17,14,95,tintColor,true)
    local note=restricted and L("현재 생산할 수 없습니다","Unavailable") or data.work and L("건설력 "..number(data.power).." 기준 · 자원 부족 시 지연","BP "..number(data.power).." · Stalls slow builds") or
        (data.live and data.headers[1] or L("기본 제원","Base stats"))
    word(c,note,c.w-16,y+17,13.5,c.w-125,muted,false,true)
    y=values(c,y+32,data,true)+18
    if data.work and not restricted then
        y=rateLine(c,y,data.theme==building and L("건설 소모/초","Build cost/s") or L("제작 소모/초","Unit cost/s"),num(d.metalCost)/data.work,num(d.energyCost)/data.work,-1)
    elseif data.progress and data.progress<1 then
        y=rateLine(c,y,L("남은 비용","Cost left"),num(d.metalCost)*(1-data.progress),num(d.energyCost)*(1-data.progress),-1)
    end
    local m,e=data.income[1],data.income[2]
    local u,v=data.expense[1],data.expense[2]
    if data.live or (m and m~=0) or (e and e~=0) then
        y=rateLine(c,y,data.live and L("현재 생산/초","Income/s") or (data.cap and L("최대 생산/초","Max in/s") or L("기본 생산/초","Base in/s")),m,e,1)
    end
    if data.live or positive(u)+positive(v)>0 then
        y=rateLine(c,y,data.live and L("현재 소모/초","Use/s") or (data.cap and L("최대 소모/초","Max use/s") or L("유지비/초","Upkeep/s")),u,v,-1)
    end
    box(c,line,14,y-7,c.w-28,1)
    word(c,data.tag,16,y+10,14.5,62,dim)
    word(c,data.htext,191,y+10,15.5,114,mint,true,true)
    local stat=data.footer[1]
    if data.work then stat=data.footer[3] end
    if data.theme==commander and d.buildSpeed then stat={L("건설력","Build power"),number(d.buildSpeed),ink} end
    if stat then word(c,stat[1].."  "..stat[2],c.w-16,y+10,14.5,150,stat[3],false,true)
    elseif positive(d.maxWeaponRange)>16 then word(c,L("사거리  ","Range  ")..number(d.maxWeaponRange),c.w-16,y+10,15,144,ink,false,true)
    elseif data.work then word(c,L("필요 작업량  ","Work  ")..price(d.buildTime),c.w-16,y+10,14.5,144,dim,false,true) end
    if data.mode=="plan" and positive(d.extractsMetal)>0 then
        y=y+22
        word(c,L("두 번 선택 후 드래그하면 여러 매장지에 건설합니다.","Select twice, then drag to build on multiple spots."),16,y+10,13.5,c.w-32,muted)
    end
    return finish(c,y+29)
end
local abilityFlags
lang.bind(function()
    abilityFlags={
        {"canAssist",L("건설 지원","Assist")},{"canRepair",L("수리","Repair")},{"canReclaim",L("회수","Reclaim")},{"canResurrect",L("잔해 복구","Resurrect")},
        {"canCapture",L("노획","Capture")},{"canCloak",L("은폐","Cloak")},{"stealth",L("스텔스","Stealth")},{"canAttackWater",L("수중 공격","Underwater attack")},
        {"canManualFire",L("수동 사격","Manual fire")},{"canStockpile",L("비축","Stockpile")},{"canParalyze",L("마비","EMP")},{"canKamikaze",L("자폭 공격","Suicide attack")}
    }
end)
local function traits(c,y,data,d)
    local nums,abilities={},{}
    local more=cfg.depth==2
    local function add(k,n,suffix)
        if positive(n)>0 then nums[#nums+1]={k,number(n)..(suffix or "")} end
    end
    local function sensor(k,n)
        if data.id and S.GetUnitSensorRadius then return S.GetUnitSensorRadius(data.id,k) or n end
        return n
    end
    local los=sensor("los",d.sightDistance)
    local sky=sensor("airLos",d.airSightDistance)
    add(L("최대 체력","Max HP"),data.maxHP)
    if d.isBuilder or d.isFactory or d.canAssist then add(L("건설력","Build power"),d.buildSpeed) end
    add(L("이동 속도","Speed"),d.speed)
    add(L("시야","Sight"),los)
    add(L("레이더","Radar"),sensor("radar",d.radarDistance))
    add(L("소나","Sonar"),sensor("sonar",d.sonarDistance))
    add(L("레이더 교란","Radar jam"),sensor("radarJammer",d.radarDistanceJam))
    add(L("소나 교란","Sonar jam"),sensor("sonarJammer",d.sonarDistanceJam))
    if positive(d.seismicDistance)>0 then add(L("진동 탐지","Seismic"),sensor("seismic",d.seismicDistance)) end
    if more then
        if num(sky)>num(los) then add(L("대공 시야","Air sight"),sky) end
        if positive(d.speed)>0 then
            add(L("가속도","Accel."),900*num(d.maxAcc))
            add(L("회전 속도","Turn rate"),round(num(d.turnRate)*(Game.gameSpeed or 30)*180/32767),L("°/초","°/s"))
        end
        add(L("금속 저장","M storage"),d.metalStorage)
        add(L("에너지 저장","E storage"),d.energyStorage)
        if d.isBuilder then add(L("건설 거리","Build range"),d.buildDistance) end
        if num(d.armoredMultiple)>0 and num(d.armoredMultiple)<1 then add(L("방어 시 경감","Armor bonus"),100*(1-d.armoredMultiple),"%") end
        for _,item in ipairs(abilityFlags) do
            if d[item[1]] then abilities[#abilities+1]=item[2] end
        end
    end
    local col=(c.w-32)/3
    for i,item in ipairs(nums) do
        local x=16+((i-1)%3)*col
        local top=y+floor((i-1)/3)*25
        if (i-1)%3>0 then box(c,line,x,top-8,1,16) end
        word(c,item[1],x+8,top,15,80,dim)
        word(c,item[2],x+col-10,top,16,col-97,ink,true,true)
    end
    y=y+math.ceil(#nums/3)*25
    if more and not d.cantBeTransported and positive(d.mass)>0 and positive(d.xsize)>0 then
        if WG.TransportAPI and WG.TransportAPI.GetPassengerSizeForDef then
            local seats=WG.TransportAPI.GetPassengerSizeForDef(data.defID)
            if positive(seats)>0 then abilities[#abilities+1]=L("수송 "..number(seats).."칸","Cargo slots "..number(seats)) end
        elseif d.mass<751 and d.xsize<8 then abilities[#abilities+1]=L("경량 수송","Light transport")
        elseif d.mass<100000 and d.xsize<10 then abilities[#abilities+1]=L("중량 수송","Heavy transport") end
    end
    if #abilities>0 then
        for _,s in ipairs(wordWrap(table.concat(abilities," · "),c.w-44,14)) do
            word(c,s,23,y,14,c.w-44,data.theme[1]);y=y+20
        end
    end
    return y
end
local function weaponCard(c,y,v,i)
    local cost={}
    if v.metal>0 then cost[#cost+1]=L("금속 ","Metal ")..number(v.metal) end
    if v.energy>0 then cost[#cost+1]=L("에너지 ","Energy ")..number(v.energy) end
    local subtitle={}
    if #cost>0 then subtitle[#subtitle+1]=(v.stock and L("비축 1회  ","Per round  ") or L("발사 1회  ","Per shot  "))..table.concat(cost,"  ·  ") end
    if v.stock then subtitle[#subtitle+1]=L("비축 시간 ","Stockpile ")..number(v.stock)..L("초","s") end
    if #v.mods>1 then subtitle[#subtitle+1]=L("피해 배율   ","Damage vs.   ")..table.concat(v.mods,"  ·  ") end
    local extra=wordWrap(table.concat(subtitle,"     /     "),c.w-66,14.5)
    local h=65+21*#extra
    local hue=v.special and gold or c.style[1]
    box(c,i%2==1 and row1 or row2,14,y,c.w-28,h)
    box(c,hue,14,y+8,2,17)
    word(c,fmt("%02d",i),26,y+18,14,23,hue,true)
    word(c,v.name..(v.count>1 and " ×"..v.count or ""),56,y+18,18,c.w-242,ink,true,false,12.5)
    if v.dps then
        word(c,v.effect and L("초당 마비","EMP/s") or L("초당 피해","DPS"),c.w-114,y+18,14,67,dim,false,true)
        word(c,number(v.dps),c.w-28,y+18,19,79,mint,true,true)
    else word(c,v.special or L("특수 무기","Special"),c.w-28,y+18,16,145,gold,true,true) end
    local fields={{v.special==L("미사일 요격","Interceptor") and L("요격 거리","Intercept") or (v.special==L("방어막","Shield") and L("반경","Radius") or L("사거리","Range")),price(v.range)}}
    if positive(v.reload)>0 and v.special~=L("방어막","Shield") then fields[#fields+1]={L("재장전","Reload"),number(v.reload)..L("초","s")} end
    if v.burst then fields[#fields+1]={v.effect and L("마비","EMP") or L("일제 피해","Volley"),price(v.burst)} end
    if positive(v.aoe)>0 and v.special~=L("방어막","Shield") then fields[#fields+1]={L("범위","AoE"),price(v.aoe)} end
    local slot=(c.w-44)/#fields
    for j,f in ipairs(fields) do
        local x=22+(j-1)*slot
        local tw=min(60,regular:GetTextWidth(f[1])*14.5)
        if j>1 then box(c,line,x,y+36,1,16) end
        word(c,f[1],x+7,y+45,14.5,tw+1,dim)
        word(c,f[2],x+slot-8,y+45,16,slot-tw-20,ink,false,true)
    end
    for j,s in ipairs(extra) do word(c,s,29,y+47+j*21,14.5,c.w-58,#cost>0 and j==1 and gold or muted) end
    return y+h+5
end
local function details(data,page)
    local d=UnitDefs[data.defID]
    local c=sheet(568,data.theme)
    local p=d.customParams or {}
    local pi=tonumber(p.paralyzemultiplier)
    local defense=data.kind..L("    ·    장갑  ","    ·    Armor  ")..armorName(armors[d.armorType or 0] or "default")
    if pi and pi<1 then defense=defense..(pi==0 and L("    ·    EMP 면역","    ·    EMP immune") or L("    ·    EMP 저항 ","    ·    EMP resist ")..number(100*(1-pi)).."%") end
    icons.badge(c,data)
    word(c,data.name,71,24,23,c.w-218,ink,true,false,14)
    word(c,defense,71,48,15,c.w-100,c.style[1])
    word(c,data.headers[2]..L("  /  상세 제원","  /  Stats"),c.w-16,24,14,140,dim,false,true)
    local y=values(c,68,data,false)+22
    y=traits(c,y,data,d)
    box(c,line,16,y-4,c.w-32,1)
    local list=collectWeapons(d,data.id)
    local pages=max(1,math.ceil(#list/3))
    page=min(page,pages)
    if #list>0 then
        group(c,y+15,L("무장  ","Weapons  ")..#list,L("무기 1문 기준  ·  최대 직격 피해","Peak direct damage per weapon"))
        y=y+35
        for i=(page-1)*3+1,min(#list,page*3) do y=weaponCard(c,y,list[i],i) end
    else
        local m,u,e,v,cap=baseRates(d,p)
        group(c,y+16,L("자원 흐름","Economy"),cap and L("최대 가동 기준","At full output") or L("기본 제원 기준","Base rates"))
        box(c,row1,14,y+33,c.w-28,60)
        y=rateLine(c,y+51,L("생산/초","Income/s"),m,e,1)
        y=rateLine(c,y,L("소모/초","Use/s"),u,v,-1)+9
        if data.progress and data.progress<1 then
            y=rateLine(c,y+8,L("완공까지 필요","Cost left"),num(d.metalCost)*(1-data.progress),num(d.energyCost)*(1-data.progress),-1)
        end
    end
    c.pages=pages
    word(c,pages>1 and L("하단 정보창 위에서 휠로 무기 전환","Scroll over the info panel for more weapons") or L("Alt를 누르면 기본 정보가 표시됩니다","Hold Alt for BAR's info panel"),18,y+15,14,353,muted)
    word(c,pages>1 and (L("무장  ","Weapons  ")..page.." / "..pages) or L("상세 정보","Details"),c.w-18,y+15,14,144,c.style[1],true,true)
    return finish(c,y+34)
end
local function clockIcon(x,y,s,c)
    for n=0,19 do
        local a=n*math.pi/10
        local b=(n+1)*math.pi/10
        local x1,y1,x2,y2=math.cos(a)*s,math.sin(a)*s,math.cos(b)*s,math.sin(b)*s
        quad(c,x+x1*10,y+y1*10,x+x2*10,y+y2*10,x+x2*8,y+y2*8,x+x1*8,y+y1*8)
    end
    rect(c,x-s,y-5.7*s,2*s,6*s)
    quad(c,x-.5*s,y+.9*s,x+.6*s,y-.9*s,x+5*s,y+1.6*s,x+4*s,y+3.3*s)
end
local function cross(x,y,s,c)
    rect(c,x-9*s,y-3*s,18*s,6*s)
    rect(c,x-3*s,y-9*s,6*s,18*s)
end
local function gaugeColor(data)
    if data.tag==L("완성도","Progress") then return aqua end
    if data.gauge<0.28 then return coral end
    if data.gauge<0.55 then return gold end
    return data.live and mint or dim
end
local function meter(c,x,y,w,data)
    box(c,groove,x,y,w,5)
    box(c,gaugeColor(data),x,y,w*min(1,max(0,data.gauge)),5)
end
local function panelTone(i)
    return i==1 and steel or gold
end
local function resourceSymbol(c,i,x,y,s)
    icons.resource(c,i,x-10*s,y-(i==1 and 10 or 12)*s,s,panelTone(i))
end
local function resourceLabel(data,i)
    local name=i==1 and L("금속","Metal") or L("에너지","Energy")
    if data.theme==commander and data.mode~="plan" then return name..L(" 가치"," value") end
    return name..L(" 비용"," cost")
end
local function active(n)
    return type(n)=="string" or n and abs(n)>0.0000001
end
-- Split uses into build draw, upkeep, current flow and remaining total.
-- A zero-rate unit needs no empty grids. Values always keep a resource icon.
local function summaryRows(data,d,planning,blocked)
    local rows={}
    local function append(title,m,e,sign)
        if active(m) or active(e) then rows[#rows+1]={title,m,e,sign} end
    end
    local m,e=data.income[1],data.income[2]
    local u,v=data.expense[1],data.expense[2]
    if data.live then
        if data.progress and data.progress<1 then
            append(L("남은 비용","Cost left"),num(d.metalCost)*(1-data.progress),num(d.energyCost)*(1-data.progress),0)
        end
        append(L("초당 생산","Income/s"),m,e,1)
        append(L("초당 소모","Use/s"),u,v,-1)
    elseif data.cap then
        if planning and data.work and not blocked then
            append(L("건설비/초","Build/s"),num(d.metalCost)/data.work,num(d.energyCost)/data.work,-1)
        end
        -- Both sides of conversion must fit after the build cost, even in the
        -- two-row compact panel. The signs distinguish metal gained from energy spent.
        append(L("최대 변환/초","Max conv./s"),m-u,e-v,1)
    elseif planning then
        if data.work and not blocked then
            append(data.theme==building and L("건설비/초","Build/s") or L("제작비/초","Build/s"),num(d.metalCost)/data.work,num(d.energyCost)/data.work,-1)
        end
        append(L("유지비/초","Upkeep/s"),u,v,-1)
        append(L("기본 생산/초","Base in/s"),m,e,1)
    else
        append(L("초당 유지비","Upkeep/s"),u,v,-1)
        if type(m)~="string" and type(e)~="string" and not (lang.ko and data.desc:find("초당",1,true)) then
            append(L("기본 생산/초","Base in/s"),m,e,1)
        end
    end
    return rows
end
local function summaryRow(c,y,row,w,sz)
    local first=w>=440 and 169 or 132
    local right=w-19
    local both=active(row[2]) and active(row[3])
    word(c,row[1],18,y,sz-1,first-27,dim)
    for i=1,2 do
        local v=row[i+1]
        if active(v) then
            local val,shade
            if row[4]==0 then val,shade=price(v),ink else val,shade=rate(v,row[4]) end
            if both then
                local cell=(right-first)/2
                local x=first+cell*(i-1)
                resourceSymbol(c,i,x+10,y,0.88)
                word(c,val,x+29,y,sz,cell-34,shade,true)
            else
                local space=min(right-first-92,max(72,strong:GetTextWidth(val)*sz*1.16))
                local x=right-89-space
                resourceSymbol(c,i,x+10,y,0.86)
                word(c,i==1 and L("금속","Metal") or L("에너지","Energy"),x+26,y,sz-1,58,panelTone(i),false,false,13.5)
                word(c,val,right,y,sz,space,shade,true,true)
            end
        end
    end
end
local function shortTime(t)
    if t<0.1 then return L("<0.1초","<0.1s") end
    return number(round(t*10)/10)..L("초","s")
end
local function quickTip(data,blocked)
    local d=UnitDefs[data.defID]
    local kind=blocked and L("생산 제한","Restricted") or (data.mode=="visible" and L("기본 제원","Base stats") or data.kind)
    local tagWidth=min(99,strong:GetTextWidth(kind)*15)
    -- Long Korean names share the line with a variable-width class and tier.
    -- Allow the card to grow at the minimum title size before abbreviating it.
    local titleWidth=strong:GetTextWidth(data.name)*20
    local c=sheet(min(lang.ko and 444 or 510,max(376,math.ceil(98+tagWidth+titleWidth))),data.theme)
    icons.badge(c,data)
    word(c,data.name,71,24,25,c.w-98-tagWidth,ink,true,false,14)
    word(c,kind,c.w-15,24,15,tagWidth+1,blocked and coral or data.theme[1],true,true)
    local lines=wordWrap(simpleRole(data),c.w-86,17.5)
    local y=51
    for i=1,min(3,#lines) do
        word(c,lines[i]..(i==3 and #lines>3 and "…" or ""),71,y,17.5,c.w-86,dim)
        y=y+22
    end
    if #lines==0 then y=73 end
    local estimated=data.work and not blocked
    local gauge=gaugeColor(data)
    local label=estimated and L("예상 시간","Build time") or data.tag
    local value=estimated and shortTime(data.work) or data.htext
    if data.tag==L("체력","HP") then value=data.htext:match("^([^ ]+)") or data.htext end
    local a=(c.w-25)/3
    box(c,row1,12,y,c.w-24,72)
    for i=1,3 do
        local x=12+a*(i-1)
        local color=i==3 and (estimated and ink or gauge) or panelTone(i)
        if i>1 then box(c,line,x,y+11,1,50) end
        if i<3 then resourceSymbol(c,i,x+22,y+19,.88)
        else
            shape(c,(estimated or data.tag==L("완성도","Progress")) and clockIcon or cross,x+22,y+19,.88,color)
        end
        local title=i==3 and label or resourceLabel(data,i)
        local val=i==3 and value or data.rows[i][1][1]
        word(c,title,x+37,y+19,16,a-43,color,true,false,12.5)
        word(c,val,x+13,y+49,27.5,a-23,ink,true)
        if i==3 and data.live then meter(c,x+12,y+64,a-23,data) end
    end
    y=y+72
    if blocked then
        word(c,L("현재 생산할 수 없습니다.","This unit is unavailable."),18,y+23,17,c.w-36,coral,true)
        y=y+33
    else
        local rows=summaryRows(data,d,false,false)
        for i,row in ipairs(rows) do
            summaryRow(c,y+23,row,c.w,18)
            y=y+30
        end
        if #rows>0 then y=y+4 end
    end
    return finish(c,y+12)
end

-- A steady, large two-column price strip. The lower two lines change with
-- the unit, leaving all high-frequency numbers in predictable places.
local function quickBase(data,blocked,fs)
    local d=UnitDefs[data.defID]
    local c=sheet(540,data.theme)
    local hue=data.theme[1]
    icons.badge(c,data)
    word(c,data.name,72,23,24,246,ink,true,false,14)
    local status=blocked and L("생산 제한","Restricted") or data.kind
    if data.progress and data.progress<1 then status=status..L("   ·   건설 중","   ·   Building") end
    word(c,status,72,52,16.5,231,blocked and coral or hue,true)
    if data.work and not blocked then
        shape(c,clockIcon,359,32,1,hue)
        word(c,L("예상 시간","ETA"),373,32,17,71,dim)
        word(c,shortTime(data.work),521,32,21,70,ink,true,true)
    else
        word(c,data.tag,326,23,16,71,dim)
        word(c,data.htext,521,23,19,132,ink,true,true)
        meter(c,326,42,195,data)
    end
    for i=1,2 do
        local x=12+(i-1)*261
        box(c,row1,x,68,255,49)
        resourceSymbol(c,i,x+24,92,1.02)
        word(c,resourceLabel(data,i),x+43,92,18,90,panelTone(i),true,false,12.5)
        word(c,data.rows[i][1][1],x+241,92,25.5,100,ink,true,true)
    end
    local rows=summaryRows(data,d,true,blocked)
    local n=min(2,#rows)
    for i=1,n do summaryRow(c,141+(i-1)*35,rows[i],450,19) end
    if n<2 then
        local first,second,sz=wrapRole(simpleRole(data),423,17.5)
        -- Reserve enough room even with enlarged bottom labels. When one
        -- resource row is present both lines fit below it, beside Settings.
        sz=min(17.5,sz*1.25/fs)
        if second then
            if n==1 then sz=min(sz,16.5/fs) end
            word(c,first,18,n==1 and 166 or 141,sz,423,dim)
            word(c,second,18,n==1 and 185 or 171,sz,423,dim)
        else
            word(c,first,18,n==1 and 176 or 156,sz,423,dim)
        end
    end
    button(c,458,155,70,36,L("설정","Setup"),"menu",nil,true)
    return finish(c,200)
end

local function quickDetails(data,page)
    local d=UnitDefs[data.defID]
    local p=d.customParams or {}
    local c=sheet(526,data.theme)
    local hue=data.theme[1]
    icons.badge(c,data)
    word(c,data.name,71,24,25,c.w-225,ink,true,false,14)
    word(c,simpleRole(data),71,50,16.5,c.w-90,dim)
    local armor=armorName(armors[d.armorType or 0] or "default")..L(" 장갑"," armor")
    word(c,armor,c.w-18,24,16,131,hue,true,true)
    local items={}
    local function add(title,n)
        if #items<3 and positive(n)>0 then items[#items+1]={title,number(n)} end
    end
    add(L("최대 체력","Max HP"),data.maxHP)
    if d.isBuilder or d.isFactory or d.canAssist then add(L("건설력","Build power"),d.buildSpeed) end
    add(L("이동 속도","Speed"),d.speed)
    add(L("레이더","Radar"),d.radarDistance)
    add(L("금속 저장","M storage"),d.metalStorage)
    add(L("에너지 저장","E storage"),d.energyStorage)
    add(L("소나","Sonar"),d.sonarDistance)
    add(L("시야","Sight"),d.sightDistance)
    local w=(c.w-24)/max(#items,1)
    if #items>0 then box(c,row1,12,73,c.w-24,49) end
    for i,v in ipairs(items) do
        local x=12+(i-1)*w
        if i>1 then box(c,line,x,84,1,27) end
        word(c,v[1],x+12,97,16,73,dim)
        word(c,v[2],x+w-13,97,20,w-102,ink,true,true)
    end
    local y=#items>0 and 134 or 72
    local list=collectWeapons(d,data.id)
    local pages=max(1,math.ceil(#list/3))
    page=min(page,pages)
    if #list>0 then
        word(c,L("무장","Weapons"),20,y+14,16,220,dim,true)
        word(c,L("사거리","Range"),c.w-148,y+14,16,76,dim,true,true)
        word(c,L("최대 피해/초","Peak DPS"),c.w-21,y+14,16,107,dim,true,true)
        y=y+33
        for i=(page-1)*3+1,min(#list,page*3) do
            local v=list[i]
            local bullets={}
            if v.metal>0 then bullets[#bullets+1]=L("금속 ","Metal ")..price(v.metal) end
            if v.energy>0 then bullets[#bullets+1]=L("에너지 ","Energy ")..price(v.energy) end
            local notes={}
            if #bullets>0 then notes[1]=(v.stock and L("비축 1회  ","Per round  ") or L("발당 ","Per shot "))..table.concat(bullets," · ") end
            if cfg.depth==2 and positive(v.reload)>0 and v.special~=L("방어막","Shield") then
                notes[#notes+1]=L("재장전 ","Reload ")..price(v.reload)..L("초","s")
            end
            local h=#notes>0 and 65 or 43
            box(c,(i%2==1 and row1 or row2),12,y,c.w-24,h-3)
            word(c,v.name..(v.count>1 and " × "..v.count or ""),21,y+20,18.5,264,ink,true,false,12.5)
            local specialRange=v.special==L("방어막","Shield") and L("반경 ","Radius ") or v.special==L("미사일 요격","Interceptor") and L("요격 ","Intercept ") or ""
            word(c,specialRange..price(v.range),c.w-148,y+20,19,83,ink,false,true)
            local damage=v.dps and ((v.effect and L("마비 ","EMP ") or "")..price(v.dps)) or v.special or "–"
            word(c,damage,c.w-21,y+20,19.5,116,v.dps and mint or gold,true,true)
            if #notes>0 then word(c,table.concat(notes,"     ·     "),21,y+45,16,c.w-42,#bullets>0 and gold or dim) end
            y=y+h
        end
    else
        local m,u,e,v,cap=baseRates(d,p)
        local rows=summaryRows({live=false,cap=cap,expense={u,v},income={m,e}},d,true,false)
        if #rows>0 then
            for _,r in ipairs(rows) do summaryRow(c,y+18,r,c.w,18.5);y=y+36 end
        else
            word(c,L("기본 유지비 없음","No base upkeep"),20,y+16,17,c.w-40,dim)
            y=y+37
        end
    end
    box(c,line,13,y+7,c.w-26,1)
    word(c,L("Shift를 누르면 전체 제원이 보입니다.","Hold Shift for full stats"),18,y+29,15,290,dim)
    if pages>1 then word(c,L("휠로 무기 전환   ","Scroll weapons   ")..page.." / "..pages,c.w-18,y+29,15,186,hue,true,true)
    elseif tonumber(p.paralyzemultiplier)==0 then word(c,L("EMP 면역","EMP immune"),c.w-18,y+29,15,186,hue,true,true) end
    c.pages=pages
    return finish(c,y+51)
end

-- Tactical view. Retain the role illustrations as a selectable fallback.
local tactical={}
do
local orange=color("FF893C")
local paper,black,lead = color("F4F1E6"),color("161D20"),color("445054")
local night,smoke,rule = color("161D21"),color("222C31"),color("414A4D")
local bone,soft = color("F4F4EE"),color("BAC5C8")
local schemes={
    {paper,black,lead,night,smoke,rule,orange},
    {color("2C373D"),bone,color("CFD9D9"),color("10171B"),color("1B252A"),rule,color("6CEDCA")},
    {color("FFFFFF"),color("020609"),color("1E252A"),color("040608"),color("101418"),color("818B90"),color("FFDC59")},
}
local function card(w)
    local t=schemes[cfg.tint]
    local c=sheet(w,{t[7]})
    c.plate,c.title,c.sub,c.bg,c.fill,c.rule,c.mark=unpack(t)
    return c
end
local art={}
local function illustration(symbol)
    local out={}
    local function q(hue,...)
        out[#out+1]={hue,...}
    end
    local function tri(a,x,y,u,v,w,z) q(a,x,y,u,v,w,z,w,z) end
    local function r(a,x,y,w,h) q(a,x,y,x+w,y,x+w,y+h,x,y+h) end
    local function stroke(c,x,y,u,v,w)
        local dx,dy=u-x,v-y
        local k=w*0.5/math.sqrt(dx*dx+dy*dy)
        dx,dy=dy*k,-dx*k
        q(c,x+dx,y+dy,u+dx,v+dy,u-dx,v-dy,x-dx,y-dy)
    end
    local function disk(a,x,y,radius,n)
        for i=1,n do
            local u,v=2*math.pi*i/n,2*math.pi*(i+1)/n
            tri(a,x,y,x+math.cos(u)*radius,y+math.sin(u)*radius,x+math.cos(v)*radius,y+math.sin(v)*radius)
        end
    end
    local hi,lit,mid,sh,deep=color("FFFBEB"),color("D1D9D3"),color("879C9E"),color("4D6268"),color("172329")
    local glow,hot=color("FFBC63"),color("FF702B")
    local grid=color("304045")
    r(deep,0,0,100,100)
    for i=10,90,10 do r(grid,0,i,100,.45);r(grid,i,0,.45,100) end
    for i=0,39 do
        local u,v=i*math.pi/20,(i+1)*math.pi/20
        stroke(grid,50+39*math.cos(u),50+39*math.sin(u),50+39*math.cos(v),50+39*math.sin(v),.95)
    end
    for _,x in ipairs({6,94}) do
        for _,y in ipairs({6,94}) do
            stroke(mid,x,y,x+(x==6 and 6 or -6),y,1)
            stroke(mid,x,y,x,y+(y==6 and 6 or -6),1)
        end
    end
    local function slab(x,y,w,h,z,a,b,c)
        q(b,x-w,y,x,y+h,x,y+h+z,x-w,y+z)
        q(c,x,y+h,x+w,y,x+w,y+z,x,y+h+z)
        q(a,x-w,y,x,y-h,x+w,y,x,y+h)
    end
    if symbol=="com" or symbol=="bot" then
        -- Armoured torso with two differently lit pauldrons.
        q(sh,23,54,77,54,71,75,50,87)
        tri(mid,23,54,50,87,29,75)
        for _,dir in ipairs({-1,1}) do
            local function a(c,x,y,u,v,w,z,p,t)
                q(c,50+dir*x,y,50+dir*u,v,50+dir*w,z,50+dir*p,t)
            end
            if symbol=="com" then
                a(mid,29,38,30,16,32,12,32,38)
                a(hot,30,19,30,16,32,12,32,19)
            end
            a(sh,14,38,30,30,42,49,18,57)
            a(dir<0 and hi or lit,17,38,32,33,43,40,26,45)
            a(dir<0 and lit or mid,26,45,43,40,39,56,26,62)
            a(sh,26,45,26,62,19,53,17,38)
            a(deep,29,51,41,46,40,49,29,54)
            a(hot,30,56,39,52,38,55,30,59)
            a(dir<0 and hi or lit,0,55,21,45,25,52,0,69)
            a(dir<0 and mid or sh,0,69,25,52,19,68,0,80)
            a(deep,4,70,17,62,16,65,4,73)
            a(sh,0,20,14,27,12,49,0,56)
            a(dir<0 and lit or mid,0,20,11,24,16,35,0,32)
            a(deep,0,32,15,34,11,45,0,49)
            a(dir<0 and glow or hot,0,36,11,36,9,40,0,42)
            a(dir<0 and hi or mid,0,47,6,44,5,53,0,56)
        end
        r(hi,48,22,4,10)
        r(hot,46,59,8,5)
    elseif symbol=="tank" then
        -- Three-quarter view of a tracked hull and gun.
        q(sh,13,51,54,34,88,52,46,73)
        q(mid,13,51,46,68,46,83,16,69)
        q(sh,46,68,89,51,84,67,46,83)
        stroke(deep,49,76,84,60,9)
        for i=0,4 do disk(mid,51+7*i,75-i*3.2,3,8) end
        for i=0,3 do stroke(deep,16+i*2,58+i*4,20+i*2,60+i*4,2) end
        slab(50,49,35,16,7,lit,mid,sh)
        q(hi,16,49,27,44,60,60,50,65)
        q(hot,26,49,31,46,60,60,55,63)
        slab(52,43,21,10,7,sh,mid,deep)
        slab(52,36,17,8,9,hi,lit,mid)
        r(deep,48,34,8,3)
        stroke(sh,43,41,13,25,7)
        stroke(lit,43,39,13,23,3)
        stroke(hot,20,27,11,22,8)
        stroke(glow,20,25,11,20,3)
    elseif symbol=="air" or symbol=="ship" then
        if symbol=="air" then
            for _,d in ipairs({1,-1}) do
                tri(d<0 and hi or lit,50,28,50+42*d,65,50,56)
                tri(mid,50,50,50+42*d,65,50+9*d,61)
                tri(lit,50,58,50+22*d,81,50,75)
                stroke(hot,50+21*d,47,50+21*d,57,3)
                stroke(sh,50+11*d,37,50+11*d,67,5)
            end
            q(hi,50,9,50,78,43,69,44,31)
            q(mid,50,9,56,31,57,69,50,78)
            q(sh,50,25,54,39,50,48,46,39)
            r(hot,47,77,6,7)
        else
            for i=1,3 do stroke(mid,12,64+5*i,54,80+4*i,1);stroke(mid,54,80+4*i,89,57+5*i,1) end
            q(lit,10,53,55,42,89,54,41,73)
            q(mid,10,53,41,73,41,84,17,69)
            q(sh,41,73,89,54,84,66,41,84)
            stroke(hot,16,65,41,79,3);stroke(hot,41,79,84,62,3)
            slab(56,45,20,9,10,hi,mid,sh)
            slab(58,34,12,6,9,hi,lit,mid)
            stroke(sh,58,33,58,14,3);stroke(lit,49,19,67,19,2)
            slab(33,54,9,4,5,lit,mid,sh)
            stroke(sh,31,54,13,45,3)
        end
    else
        slab(50,63,40,17,9,mid,sh,deep)
        slab(50,59,40,17,5,lit,mid,sh)
        slab(50,57,30,13,3,sh,deep,deep)
        if symbol=="metal" then
            for i=0,2 do
                local x,y=16+10*i,62+4.25*i
                stroke(deep,x,y,x+4,y+1.7,2.8)
            end
            slab(50,52,20,9,6,mid,lit,sh)
            for i=0,3 do slab(50,49-5*i,9,4,3,sh,glow,hot) end
            for _,x in ipairs({29,71}) do
                slab(x,36,5,2.5,22,mid,lit,sh)
                slab(x,51,7,3,6,hi,mid,sh)
            end
            slab(50,29,26,11,8,lit,mid,sh)
            slab(50,25,25,10,4,hi,lit,mid)
            slab(50,20,12,5,5,mid,sh,deep)
            slab(50,18,8,3,3,glow,hot,hot)
        elseif symbol=="solar" then
            slab(50,54,13,6,7,lit,mid,sh)
            disk(glow,76,22,9,12)
            q(hi,13,40,62,21,86,49,37,68)
            q(sh,13,40,37,68,37,73,13,45)
            q(mid,37,68,86,49,86,54,37,73)
            for i=0,4 do
                for j=0,2 do
                    local x,y=16+i*9.25+j*7.6,41-i*3.6+j*8.6
                    q(j==0 and mid or sh,x,y,x+8,y-3.1,x+14.5,y+4.3,x+6.5,y+7.4)
                end
            end
        elseif symbol=="converter" then
            for i=0,1 do
                local x=33+i*34
                slab(x,50,13,6,9,lit,mid,sh)
                for j=0,3 do
                    slab(x,43-j*6,10,5,5,deep,i==0 and glow or hi,i==0 and hot or mid)
                end
                slab(x,20,12,6,6,hi,lit,sh)
            end
            stroke(hot,32,60,44,65,3)
            q(hot,44,60,54,64,44,70,44,65)
            slab(50,38,13,6,10,hi,lit,mid)
        elseif symbol=="power" then
            slab(50,44,24,11,13,sh,mid,sh)
            slab(50,41,22,10,9,mid,lit,deep)
            slab(50,38,24,10,5,lit,mid,sh)
            slab(50,28,17,8,11,hi,glow,hot)
            slab(50,23,20,9,6,lit,mid,sh)
            slab(50,20,15,7,3,hi,lit,mid)
            slab(50,19,8,4,1,sh,deep,deep)
            for i=0,3 do
                stroke(deep,31+i*4,48+i*1.8,31+i*4,55+i*1.8,2)
            end
        elseif symbol=="wind" then
            slab(50,53,16,7,7,lit,mid,sh)
            q(mid,49,34,52,34,56,57,44,57)
            tri(hi,49,33,50,57,44,57)
            for i=0,2 do
                local a=i*2*math.pi/3-1.09
                local u,v=math.cos(a),math.sin(a)
                q(lit,50,35,50+u*29,35+v*29,50+u*29-v*4,35+v*29+u*4,50+u*8-v*6,35+v*8+u*6)
                stroke(hot,50+u*24-v*2,35+v*24+u*2,50+u*29-v*2,35+v*29+u*2,4.4)
            end
            disk(sh,50,35,7,10);disk(glow,50,35,4,8)
        elseif symbol=="factory" then
            slab(65,34,17,8,20,hi,lit,mid)
            slab(42,43,22,10,16,lit,mid,sh)
            q(deep,24,49,38,55,38,66,24,60)
            for i=0,2 do stroke(hot,24,48+i*4,38,54+i*4,1.6) end
            for i=1,2 do
                slab(37+i*10,15+i*5,6,3,19,lit,mid,sh)
                slab(37+i*10,15+i*5,6,3,4,hi,glow,hot)
            end
            stroke(hot,66,47,79,41,3)
        elseif symbol=="builder" then
            slab(50,50,15,7,9,hi,mid,sh)
            stroke(lit,48,51,38,22,7);stroke(hot,38,22,73,37,7)
            stroke(mid,73,37,73,49,2);r(glow,70,48,6,6)
            disk(sh,38,22,6,8);disk(hi,38,22,3,8)
        elseif symbol=="turret" then
            slab(50,43,15,7,14,mid,lit,sh)
            slab(50,33,22,11,10,hi,mid,sh)
            for i=0,1 do
                stroke(deep,40+i*8,39-i*4,12+i*8,25-i*4,6)
                stroke(lit,40+i*8,37-i*4,12+i*8,23-i*4,3)
                stroke(hot,18+i*8,26-i*4,12+i*8,23-i*4,5)
            end
        else
            slab(50,47,12,6,11,lit,mid,sh)
            stroke(mid,50,50,50,32,5)
            q(lit,26,28,68,15,62,38,44,44)
            tri(mid,26,28,62,38,44,44)
            stroke(sh,50,34,44,16,2);disk(hot,44,16,4,8)
        end
    end
    return out
end
local function tile(a,x,y,w)
    local k=w/100
    for _,v in ipairs(a) do
        quad(v[1],x+v[2]*k,y+v[3]*k,x+v[4]*k,y+v[5]*k,x+v[6]*k,y+v[7]*k,x+v[8]*k,y+v[9]*k)
    end
end
local function portrait(c,data,x,y,size)
    local s=data.symbol
    local d=UnitDefs[data.defID]
    if s=="power" and positive(d.windGenerator)>0 then s="wind"
    elseif s=="power" and d.name:find("sol",1,true) then s="solar"
    elseif s=="metal" and positive(d.customParams and d.customParams.energyconv_capacity)>0 then s="converter" end
    if not art[s] then art[s]=illustration(s) end
    icons.unit(c,data,x,y,size,tile,art[s],x,y,size)
end
local function action(c,x,y,w,h,txt,key,value,selected)
    c.buttons[#c.buttons+1]={x=x,y=y,w=w,h=h,key=key,value=value,selected=selected}
    box(c,selected and c.mark or c.fill,x,y,w,h)
    local sz=16
    word(c,txt,x+max(5,(w-strong:GetTextWidth(txt)*sz)/2),y+h/2,sz,w-10,selected and black or bone,true)
end
local function header(c,data,blocked,mode,fs)
    local base=mode=="bar"
    local detailed=mode=="details"
    local h=base and 92 or (detailed and 100 or 112)
    local x=h+15
    local last=c.w-17
    local kind=lang.ko and data.kind:gsub(" 건물"," 시설"):gsub("^지휘$","지휘 유닛") or data.kind
    local t=blocked and L("생산 제한","Restricted") or data.mode=="visible" and L("기본 제원","Base stats") or kind
    local caption,value=data.tag,data.htext
    local estimate=data.work and not blocked
    if estimate then
        caption=L("예상","ETA")
        value=shortTime(data.work)
    elseif detailed then
        caption=L("장갑","Armor")
        value=armorName(armors[UnitDefs[data.defID].armorType or 0] or "default")
    end
    box(c,c.plate,1,1,c.w-2,h-1)
    portrait(c,data,1,1,h-1)
    box(c,c.mark,x,15,9,9)
    local a=last-min(114,strong:GetTextWidth(value)*16.5)
    local b=a-8-min(67,regular:GetTextWidth(caption)*14.5)
    word(c,t,x+16,20,15,b-x-38,c.sub,true)
    if estimate then shape(c,clockIcon,b-14,19,.78,c.sub) end
    word(c,caption,b,20,14.5,a-b-6,c.sub)
    word(c,value,last,20,16.5,last-a+.3,c.title,true,true)
    if data.live and not detailed then
        local start=last-119
        box(c,cfg.tint==2 and c.bg or color("D3D7CE"),start,33,119,4)
        local hue=cfg.tint==2 and gaugeColor(data) or
            (data.tag==L("완성도","Progress") and color("1F739C") or (data.gauge<.28 and color("C4391C") or color("158765")))
        box(c,hue,start,33,119*max(0,min(1,data.gauge)),4)
    end
    local desc=simpleRole(data)
    local nameY=base and 46 or 52
    if base and regular:GetTextWidth(desc)*17.5*fs*.8>last-x then
        local first,second=wrapRole(desc,last-x,16)
        word(c,data.name,x-1,42,23/fs,last-x+1-(data.live and 123 or 0),c.title,true,false,14)
        word(c,first,x,second and 64 or 73,16/fs,last-x,c.sub)
        if second then word(c,second,x,81,16/fs,last-x,c.sub) end
        return h
    end
    word(c,data.name,x-1,nameY,base and 26 or 27,last-x+1,c.title,true,false,14)
    if mode=="tip" then
        local a,b,sz=wrapRole(desc,last-x)
        word(c,a,x,b and 79 or 83,sz,last-x,c.sub)
        if b then word(c,b,x,99,sz,last-x,c.sub) end
    else
        word(c,desc,x,base and 74 or 83,base and 17.5 or 16.5,last-x,c.sub)
    end
    return h
end
local function costs(c,y,data,bank,base)
    local w=floor(c.w/2)
    local h=base and 43 or (bank and 90 or 55)
    box(c,c.fill,1,y,c.w-2,h)
    box(c,c.rule,w,y+10,1,h-20)
    for i=1,2 do
        local x=(i-1)*w+17
        local endX=i*w-16
        local cy=y+(base and 22 or 27)
        resourceSymbol(c,i,x+10,cy,.94)
        word(c,resourceLabel(data,i),x+27,cy,base and 17.5 or 15.5,base and 90 or 72,panelTone(i),true,false,12.5)
        word(c,data.rows[i][1][1],endX,cy,base and 26 or 24,endX-x-(base and 125 or 103),bone,true,true)
        if bank then
            local d=UnitDefs[data.defID]
            local cost=positive(i==1 and d.metalCost or d.energyCost)
            local held=bank[i]
            box(c,c.rule,x,y+48,endX-x,4)
            box(c,panelTone(i),x,y+48,(endX-x)*(cost>0 and min(1,held/cost) or 1),4)
            word(c,L("보유","Stock"),x,y+69,15,48,soft)
            word(c,number(held),endX,y+69,17,endX-x-55,bone,true,true)
        end
    end
    return y+h
end
-- Current balance is a comparison, never an affordability check. In BAR a
-- factory can start building with only part of the full price in storage.
function tactical.tip(data,blocked,more)
    local c=card(444)
    local d=UnitDefs[data.defID]
    local bank
    if cfg.balance==1 and data.mode=="plan" and S.GetTeamResources and S.GetGameFrame()>0 and not blocked then
        local team=S.GetMyTeamID()
        bank=tactical.balance(team)
        if not bank then
            local m=S.GetTeamResources(team,"metal")
            local e=S.GetTeamResources(team,"energy")
            if type(m)=="number" and type(e)=="number" then bank={positive(m),positive(e)} end
        end
    end
    local y=costs(c,header(c,data,blocked,"tip"),data,bank)
    if blocked then
        word(c,L("이 대전에서는 생산할 수 없습니다.","Disabled in this match."),18,y+22,17,c.w-34,coral,true)
        y=y+43
    else
        local rows=summaryRows(data,d,more and data.mode=="plan",false)
        if #rows>0 then
            y=y+5
            for _,row in ipairs(rows) do
                summaryRow(c,y+16,row,c.w,18)
                y=y+31
            end
            y=y+6
        end
    end
    if more then
        box(c,c.rule,15,y,c.w-30,1)
        local add={}
        if data.mode=="plan" and data.power and not blocked then add[#add+1]=L("건설력 "..number(data.power).." 기준","Build power "..number(data.power)) end
        if positive(data.maxHP)>0 then add[#add+1]=L("최대 체력 ","Max HP ")..price(data.maxHP) end
        if positive(d.maxWeaponRange)>16 then add[#add+1]=L("사거리 ","Range ")..price(d.maxWeaponRange) end
        if positive(d.speed)>0 then add[#add+1]=L("속도 ","Speed ")..price(d.speed) end
        if #add>0 then
            word(c,table.concat(add,"    ·    "),18,y+20,15,c.w-36,soft)
            y=y+39
        end
        if #wordWrap(simpleRole(data),300,15)>2 then
            for _,line in ipairs(wordWrap(simpleRole(data),c.w-40,16)) do
                word(c,line,18,y+11,16,c.w-36,bone)
                y=y+21
            end
            y=y+8
        end
    end
    return finish(c,y+2)
end
function tactical.base(data,blocked,more,fs)
    local c=card(540)
    local d=UnitDefs[data.defID]
    costs(c,header(c,data,blocked,"bar",fs),data,nil,true)
    local netOnly=more and data.live and not (data.progress and data.progress<1)
        and data.income[1] and data.income[2] and data.expense[1] and data.expense[2]
    local rows
    if netOnly then
        rows={{L("순증감/초","Net/s"),data.income[1]-data.expense[1],data.income[2]-data.expense[2],1}}
    else
        rows=summaryRows(data,d,true,blocked)
    end
    if blocked then word(c,L("이 대전에서는 생산할 수 없습니다.","Disabled in this match."),18,168,18,412,coral,true)
    elseif #rows==0 then
        local stat=data.live and (data.income[1] and L("현재 생산·소모 없음","No resource flow") or L("자원 정보 없음","Rates unavailable")) or L("기본 유지비 없음","No base upkeep")
        word(c,stat,18,168,17,225,soft)
        if positive(d.maxWeaponRange)>16 then
            word(c,L("사거리   ","Range   ")..price(d.maxWeaponRange),426,168,18,175,bone,true,true)
        end
    else
        for i=1,min(2,#rows) do
            local a=rows[i]
            local cy=#rows==1 and 168 or 153+(i-1)*29
            word(c,a[1],18,cy,17.5,131,soft)
            for n=1,2 do
                local v=a[n+1]
                if netOnly or active(v) then
                    local value,hue
                    if a[4]==0 then value,hue=price(v),bone else value,hue=rate(v,a[4]) end
                    local right=270+(n-1)*164
                    resourceSymbol(c,n,right-101,cy,.86)
                    word(c,value,right,cy,19,82,hue,true,true)
                end
            end
        end
    end
    action(c,458,150,71,36,L("설정","Setup"),"menu",nil,true)
    return finish(c,200)
end
function tactical.details(data,page,more)
    local d=UnitDefs[data.defID]
    local p=d.customParams or {}
    local c=card(540)
    local y=header(c,data,false,"details")
    local items={}
    local function add(k,v)
        if positive(v)>0 and (#items<4 or more) then items[#items+1]={k,number(v)} end
    end
    add(L("최대 체력","Max HP"),data.maxHP)
    if d.isBuilder or d.isFactory or d.canAssist then add(L("건설력","Build power"),d.buildSpeed) end
    add(L("이동 속도","Speed"),d.speed)
    local function sense(key,base)
        if data.id and S.GetUnitSensorRadius then return S.GetUnitSensorRadius(data.id,key) or base end
        return base
    end
    add(L("레이더","Radar"),sense("radar",d.radarDistance))
    add(L("소나","Sonar"),sense("sonar",d.sonarDistance))
    add(L("시야","Sight"),sense("los",d.sightDistance))
    add(L("레이더 교란","Radar jam"),sense("radarJammer",d.radarDistanceJam))
    add(L("소나 교란","Sonar jam"),sense("sonarJammer",d.sonarDistanceJam))
    if positive(d.seismicDistance)>0 then add(L("진동 탐지","Seismic"),sense("seismic",d.seismicDistance)) end
    add(L("금속 저장","M storage"),d.metalStorage)
    add(L("에너지 저장","E storage"),d.energyStorage)
    if d.isBuilder then add(L("건설 거리","Build range"),d.buildDistance) end
    if d.canCloak then
        add(L("정지 은폐/초","Cloak/s"),d.cloakCost)
        add(L("이동 은폐/초","Move cloak/s"),d.cloakCostMoving)
    end
    if more then
        if num(d.airSightDistance)>num(d.sightDistance) then add(L("대공 시야","Air sight"),sense("airLos",d.airSightDistance)) end
        if positive(d.speed)>0 then
            add(L("가속도","Accel."),900*num(d.maxAcc))
            add(L("회전 속도 (°/초)","Turn (°/s)"),round(num(d.turnRate)*(Game.gameSpeed or 30)*180/32767))
        end
    end
    for i=1,#items,4 do
        local n=min(4,#items-i+1)
        local w=(c.w-16)/n
        box(c,c.fill,1,y,c.w-2,67)
        for j=1,n do
            local left=8+(j-1)*w
            if j>1 then box(c,c.rule,left,y+11,1,45) end
            word(c,items[i+j-1][1],left+12,y+19,15,w-19,soft)
            word(c,items[i+j-1][2],left+12,y+45,21,w-20,bone,true)
        end
        y=y+67
    end
    if more then
        local abilities={}
        for _,item in ipairs(abilityFlags) do
            if d[item[1]] then abilities[#abilities+1]=item[2] end
        end
        if #abilities>0 then
            y=y+10
            for _,line in ipairs(wordWrap(table.concat(abilities," · "),c.w-41,15.5)) do
                word(c,line,18,y+10,15.5,c.w-37,soft)
                y=y+22
            end
            y=y+9
            box(c,c.rule,18,y,c.w-36,1)
        end
    end
    local list=collectWeapons(d,data.id)
    c.pages=max(1,math.ceil(#list/3))
    page=min(page,c.pages)
    if #list>0 then
        word(c,L("무장","Weapons"),18,y+23,16,110,c.mark,true)
        word(c,L("사거리","Range"),382,y+23,15.5,85,soft,true,true)
        word(c,L("최대 피해/초","Peak DPS"),522,y+23,15.5,121,soft,true,true)
        y=y+41
        for i=(page-1)*3+1,min(#list,page*3) do
            local v=list[i]
            box(c,c.rule,18,y,c.w-36,1)
            box(c,v.special and gold or c.mark,18,y+14,4,15)
            word(c,v.name..(v.count>1 and " × "..v.count or ""),31,y+21,18.5,257,bone,true,false,12.5)
            local suffix=v.special==L("방어막","Shield") and L("반경 ","Radius ") or v.special==L("미사일 요격","Interceptor") and L("요격 ","Intercept ") or ""
            word(c,suffix..price(v.range),382,y+21,19,88,bone,false,true)
            local damage=v.dps and ((v.effect and L("마비 ","EMP ") or "")..price(v.dps)) or v.special or "–"
            word(c,damage,522,y+21,20,132,v.dps and mint or gold,true,true)
            y=y+39
            local shots,notes={},{}
            if v.metal>0 then shots[#shots+1]=L("금속 ","Metal ")..price(v.metal) end
            if v.energy>0 then shots[#shots+1]=L("에너지 ","Energy ")..price(v.energy) end
            if #shots>0 then notes[1]=(v.stock and L("비축 1회  ","Per round  ") or L("발당 ","Per shot "))..table.concat(shots," · ") end
            if cfg.depth==2 or more then
                if positive(v.reload)>0 and v.special~=L("방어막","Shield") then notes[#notes+1]=L("재장전 ","Reload ")..number(v.reload)..L("초","s") end
                if v.stock then notes[#notes+1]=L("비축 ","Stockpile ")..number(v.stock)..L("초","s") end
                if v.burst then notes[#notes+1]=(v.effect and L("일제 마비 ","EMP volley ") or L("일제 피해 ","Volley "))..price(v.burst) end
                if positive(v.aoe)>0 and not v.special then notes[#notes+1]=L("범위 ","AoE ")..price(v.aoe) end
            end
            for _,line in ipairs(wordWrap(table.concat(notes,"    ·    "),484,15.5)) do
                word(c,line,31,y+8,15.5,488,#shots>0 and gold or soft)
                y=y+22
            end
            if more and #v.mods>1 then
                for _,line in ipairs(wordWrap(L("피해 배율    ","Damage vs.    ")..table.concat(v.mods,"    ·    "),484,15.5)) do
                    word(c,line,31,y+8,15.5,488,soft)
                    y=y+22
                end
            end
            if #notes>0 then y=y+5 end
        end
    else
        local m,u,e,v,cap=baseRates(d,p)
        local rows=summaryRows({live=false,cap=cap,expense={u,v},income={m,e}},d,true,false)
        y=y+9
        for _,row in ipairs(rows) do summaryRow(c,y+19,row,c.w,18.5);y=y+37 end
        if #rows==0 then word(c,L("기본 유지비 없음","No base upkeep"),18,y+19,17,c.w-36,soft);y=y+37 end
        y=y+9
    end
    box(c,c.rule,18,y,c.w-36,1)
    word(c,more and L("Shift를 놓으면 요약으로 돌아갑니다.","Release Shift for summary") or L("Shift  ·  더 자세히 보기","Shift  ·  More details"),18,y+23,15.5,270,soft)
    local emp=tonumber(p.paralyzemultiplier)
    if c.pages>1 then word(c,L("휠로 무기 전환    ","Scroll weapons    ")..page.." / "..c.pages,522,y+23,15,218,c.mark,true,true)
    elseif emp and emp<1 then
        word(c,emp==0 and L("EMP 면역","EMP immune") or L("EMP 저항 ","EMP resist ")..number((1-emp)*100).."%",522,y+23,15,202,c.mark,true,true)
    end
    return finish(c,y+46)
end
-- Integrated HUD for the stock BAR top bar, PIP/standard map and Grid Menu.
-- No widget states, view settings, game orders or key bindings are changed.
do
    local state,clock={},0
    local function between(x,a,b) return valid(x) and x>=a and x<=b end
    local function fits(x,y,w,h,vx,vy)
        return between(x,0,vx) and between(y,0,vy) and between(w,3,vx-x) and between(h,3,vy-y)
    end
    local function outline(c,x,y,w,h,a,t)
        box(c,a,x,y,w,t);box(c,a,x,y+h-t,w,t)
        box(c,a,x,y+t,t,h-2*t);box(c,a,x+w-t,y+t,t,h-2*t)
    end
    local function brackets(c,x,y,w,h,a,k)
        local len,t=round(15*k),max(2,round(3*k))
        box(c,a,x,y,len,t);box(c,a,x,y+t,t,len-t)
        box(c,a,x+w-len,y,len,t);box(c,a,x+w-t,y+t,t,len-t)
        box(c,a,x,y+h-t,len,t);box(c,a,x,y+h-len,t,len-t)
        box(c,a,x+w-len,y+h-t,len,t);box(c,a,x+w-t,y+h-len,t,len-t)
    end
    local function framed(w,h)
        local c=card(w)
        c.overlay=true
        outline(c,0,0,w,h,c.bg,2)
        outline(c,1,1,w-2,h-2,c.rule,1)
        return finish(c,h)
    end
    -- A single optional display list for the unchanged grid. Screen positions
    -- and input still follow BAR on every frame. The direct path is equivalent.
    local function release()
        if state.list then gl.DeleteList(state.list);state.list=nil end
    end
    function tactical.reset()
        if state.orderList then gl.DeleteList(state.orderList) end
        release()
        state={}
    end
    function tactical.tick(dt) clock=clock+dt end

    local function readBank(team,kind)
        local api=BAR and BAR.Utilities
        local read=api and api.GetTeamRealResources or S.GetTeamResources
        if not read then return end
        local cur,cap,demand,gain,used,share=read(team,kind)
        if not (valid(cur) and valid(cap) and cap>=0 and valid(gain) and valid(used)) then return end
        return {cur=max(0,cur),cap=cap,gain=gain,used=used,share=share,demand=valid(demand) and demand or used}
    end
    local function short(n)
        if n>=1000000 then return number(round(n/100000)/10).."M" end
        if n>=10000 then return number(round(n/100)/10).."k" end
        return number(round(n))
    end
    local function speed(n)
        if n==0 then return "0",soft end
        if abs(n)<0.05 then
            if n>0 then return "+<0.1",mint end
            return "−<0.1",coral
        end
        local v=abs(n)<100 and number(round(abs(n)*10)/10) or short(abs(n))
        if n>0 then return "+"..v,mint end
        return "−"..v,coral
    end
    -- Forecast from the same per-game-second balance as the rate on this
    -- bar. Pull includes unfulfilled requests, so it cannot drain a stockpile.
    -- Never count down on wall time (pause, slow motion, missed frames).
    local function timeToEmpty(b)
        if b.cap<=0 then return end
        local loss=b.used-b.gain
        if loss>0 then
            if b.cur==0 then return 0 end
            if loss<=b.cur/6000 then return 6000 end
            return max(1,math.ceil(b.cur/loss))
        end
        if b.cur==0 and b.demand>b.gain and loss==0 then return 0 end
    end
    local calm,watch,danger=color("173A37"),color("493719"),color("FF927C")
    local function statusCell(c,x,w,h,s,seconds,low,full)
        local mid=x+w*.5
        local urgent=seconds and seconds<=10
        local soon=seconds and seconds<=30
        local tone=urgent and black or soon and gold or seconds and bone or low and coral or mint
        local bg=urgent and danger or soon and watch or (seconds or low) and c.fill or calm
        local top=h*.265
        box(c,bg,x,1,w-1,h-2)
        local function centered(txt,size)
            local len=strong:GetTextWidth(txt)
            size=min(size,(w-5)/max(.1,len))
            word(c,txt,mid-len*size*.5,h*.685,size,w-4,tone,true)
        end
        if seconds then
            local capSize=min(max(9,13.2*s),(w-19*s-4)/max(.1,strong:GetTextWidth(L("고갈","Stall"))))
            local len=strong:GetTextWidth(L("고갈","Stall"))*capSize
            local cx=mid-len*.5-3*s
            -- Small hourglass, made of two triangles and two strokes.
            local a=5.2*s
            shape(c,quad,tone,cx-a,top-a,cx+a,top-a,cx,top,cx,top)
            shape(c,quad,tone,cx,top,cx+a,top+a,cx-a,top+a,cx,top)
            box(c,tone,cx-a-s,top-a-2*s,2*(a+s),1.5*s)
            box(c,tone,cx-a-s,top+a+.5*s,2*(a+s),1.5*s)
            word(c,L("고갈","Stall"),cx+10*s,top,capSize,len+1,tone,true)
            centered(seconds>=6000 and L("99분+","99m+") or fmt("%d:%02d",floor(seconds/60),seconds%60),max(12,20*s))
        else
            if low then
                box(c,tone,mid-1.5*s,top-6*s,3*s,8*s)
                box(c,tone,mid-1.5*s,top+4*s,3*s,3*s)
            else
                shape(c,quad,tone,mid-8*s,top,mid-6*s,top-2*s,mid-1*s,top+3*s,mid-3*s,top+5*s)
                shape(c,quad,tone,mid-3*s,top+5*s,mid+7*s,top-5*s,mid+9*s,top-3*s,mid-1*s,top+7*s)
            end
            centered(low and L("부족","Low") or full and L("가득","Full") or L("안정","Stable"),max(10.5,16.5*s))
        end
    end
    local function gauge(i,b,w,h,level,playing)
        local c=card(w)
        local tint=i==1 and steel or gold
        local show=cfg.teamBars==1 and w>=255 and h>=36
        local s=min(h/50,w/320)
        local seconds=playing and timeToEmpty(b)
        local status=parts.timers and playing and b.cap>0 and (cfg.depletion==1 or (cfg.depletion==2 and seconds))
        local badge=status and round(min(w*.235,max(43,71*s))) or 0
        local labelW=round(min(w*0.185,(status and 48 or 62)*s))
        local l=labelW+(status and 7 or 9)*s
        local r=w-badge-(status and 7 or 10)*s
        local net,col=speed(b.gain-b.used)
        local low=b.cap>0 and b.demand>b.gain and b.cur<min(b.cap*.15,(b.demand-b.gain)*5)
        local full=b.cap>0 and b.cur>=b.cap*.995 and b.gain>b.used
        local pressure=low and coral or full and gold
        if status then statusCell(c,w-badge,badge,h,s,seconds,low,full) end
        box(c,c.plate,1,1,labelW-1,h-2)
        box(c,pressure or tint,0,0,4*s,h)
        box(c,black,labelW/2-10*s,h*.30-10*s,23*s,21*s)
        resourceSymbol(c,i,labelW/2+1.5*s,h*.30,.72*s)
        local name=i==1 and L("금속","Metal") or L("에너지","Energy")
        local em=strong:GetTextWidth(name)
        local size=min(max(9.5,13.2*s),(labelW-4)/max(.1,em))
        word(c,name,labelW*.5-em*size*.5+1,h*.755,size,labelW-2,c.title,true)
        local y=h*.39
        local stored=(b.cur>0 and b.cur<1) and "<1" or (status and short(floor(b.cur)) or number(floor(b.cur)))
        if show then
            local p=status and r-min(w*.273,92*s) or w*.67
            local income,up=speed(b.gain)
            local burn,down=speed(-b.used)
            word(c,stored,l,y,21*s,(p-l)*.50,bone,true)
            word(c,"/ "..short(b.cap),l+(p-l)*.52,y+1*s,14*s,(p-l)*.44,soft,true)
            box(c,c.rule,p,6*s,1,h-12*s)
            word(c,L("초당","Net"),p+6*s,h*.28,12.4*s,34*s,soft)
            word(c,net,r,h*.28,16*s,r-p-37*s,col,true,true)
            local half=(r-p-9*s)/2
            word(c,income,p+5*s,h*.72,13.5*s,half,up,true)
            word(c,burn,r,h*.72,13.5*s,half,down,true,true)
            r=p-10*s
        else
            local span=r-l
            word(c,stored,l,y,22*s,span*.33,bone,true)
            word(c,"/ "..short(b.cap),l+span*.35,y+1*s,16*s,span*.30,soft,true)
            word(c,net..L("/초","/s"),r,y,17*s,span*.33,col,true,true)
        end
        local gy,gh=round(h*.70),max(3,round(7*s))
        local ratio=b.cap>0 and min(1,b.cur/b.cap) or 0
        box(c,c.rule,l,gy,r-l,gh)
        box(c,tint,l,gy,round((r-l)*ratio),gh)
        for j=1,9 do box(c,c.bg,l+floor((r-l)*j/10),gy,1,gh) end
        if between(b.share,0,1) then box(c,bone,l+round((r-l)*b.share)-1,gy-2,2,gh+4) end
        if between(level,0,1) then box(c,c.mark,l+round((r-l)*level)-1,gy-2,2,gh+4) end
        if pressure then
            box(c,pressure,labelW,h-2,w-labelW-badge,2)
            word(c,"!",labelW-9*s,h*.32,14*s,8*s,c.title,true)
        end
        return finish(c,h)
    end
    local function stocks(vx,vy,team,x,y,down,due)
        state.barLeft=nil
        local api,ui=WG.topbar,WG.FlowUI
        if (cfg.teamBars==3 and parts.bars) or not (api and api.GetPosition and ui and valid(ui.elementMargin)) then return end
        if api.getResourceBarsVisible and not api.getResourceBarsVisible() then return end
        local p=api.GetPosition()
        if not validBounds(p) or p[3]~=vx or p[4]~=vy then return end
        local gap,h=ui.elementMargin,vy-p[2]
        local x0=barEdge(api,p,gap)
        if not x0 then return end
        local w=floor((vx-x0)/4.4)
        if w<180 or h<27 or not fits(x0,p[2],w*2+gap,h,vx,vy) then return end
        -- Keep the full skewed edge reserved while BAR handles slider input.
        state.barLeft,state.barBottom=x0-4,p[2]-6
        -- Always reveal the real sliders before a drag starts, including its release off the bar.
        if not down then state.drag=false end
        if x>=x0-4 and x<=x0+w*2+gap+4 and y>=p[2]-6 then
            state.drag=down
            return
        end
        if state.drag then return end
        if due or state.metal==nil or state.w~=w or state.h~=h or clock-state.read>(cfg.pace==2 and .35 or .14) then
            local m,e=readBank(team,"metal"),readBank(team,"energy")
            if not (m and e) then state.metal=nil;return end
            state.w,state.h=w,h
            state.read=clock
            state.balance={m.cur,e.cur}
            local playing=S.GetGameFrame()>0 and not WG.quickStart
            if not parts.bars then
                local function badge(bank)
                    if not playing or bank.cap<=0 or cfg.depletion==3 then return end
                    local sec=timeToEmpty(bank)
                    if not sec and cfg.depletion==2 then return end
                    local c=card(70)
                    statusCell(c,0,70,33,.84,sec,bank.demand>bank.gain and bank.cur<5,false)
                    return finish(c,33)
                end
                state.metal=badge(m) or false
                state.energy=badge(e) or false
            else
            state.metal=gauge(1,m,w,h,nil,playing)
            state.energy=gauge(2,e,w,h,S.GetTeamRulesParam(team,"mmLevel"),playing)
            end
        end
        if not parts.bars then
            if state.metal then drawBox(state.metal,x0+w-70,p[2]-35,1) end
            if state.energy then drawBox(state.energy,x0+2*w+gap-70,p[2]-35,1) end
            return
        end
        drawBox(state.metal,x0,p[2],1)
        drawBox(state.energy,x0+w+gap,p[2],1)
    end

    local function bounds(vx,vy)
        local api=WG.minimap
        if not api or (api.isMinimized and api.isMinimized()) then return end
        if api.getScreenBounds then
            local l,b,r,t=api.getScreenBounds()
            if not (valid(l) and valid(b) and valid(r) and valid(t)) then return end
            return l,b,r-l,t-b,api.getStripHeight and api.getStripHeight() or 0
        elseif S.GetMiniMapGeometry then
            local x,y,w,h,small,big=S.GetMiniMapGeometry()
            if not (small or big) then return x,y,w,h,0 end
        end
    end
    local function mapRibbon(w,h,k,sec,zoom)
        local c=card(w)
        local x,y=17*k,h*.50
        brackets(c,x-7*k,y-7*k,14*k,14*k,c.mark,.32*k)
        box(c,c.mark,x-1.5*k,y-1.5*k,3*k,3*k)
        word(c,L("전술 지도","Tactical"),33*k,y,14.5*k,70*k,bone,true)
        if zoom and w>=219*k then word(c,fmt("×%.1f",zoom),w-80*k,y,13*k,w-186*k,soft,true,true) end
        box(c,c.rule,w-71*k,6*k,1,h-12*k)
        word(c,fmt("%02d:%02d",floor(sec/60),sec%60),w-9*k,y,15*k,56*k,c.mark,true,true)
        return finish(c,h)
    end
    local function mapView(vx,vy)
        state.mapX=nil
        if cfg.mapFrame==3 then return end
        local x,b,w,h,strip=bounds(vx,vy)
        if not fits(x,b,w,h,vx,vy) or w<90 or h<90 or w>vx*.60 or h>vy*.70 or not between(strip,0,h*.5) then return end
        local k=min(1.55,max(.83,vy/1170),w/168)
        if not state.map or w~=state.map.w or h~=state.map.h or strip~=state.strip then
            local c=framed(w,h)
            brackets(c,0,0,w,h,c.mark,k)
            if strip>1 then box(c,c.rule,2,h-strip,w-4,1) end
            for i=1,7 do
                local n=i%2==0 and 5 or 3
                box(c,c.plate,floor(i*w/8),0,1,n)
                box(c,c.plate,w-n,floor(i*(h-strip)/8),n,1)
            end
            state.map,state.strip=c,strip
        end
        drawBox(state.map,x,b,1)
        state.mapX,state.mapRight,state.mapBottom,state.mapTop=x,x+w,b,b+h
        -- At 720p the stock portrait minimap is 138 px wide. The label
        -- and clock fit at this width without the optional zoom readout.
        if cfg.mapFrame~=1 or w<132 or not S.GetGameSeconds then return end
        local rh,space=round(31*k),0
        local grid=WG.buildmenu
        if grid and grid.getSize and grid.getIsShowing and grid.getIsShowing() then
            local _,top=grid.getSize()
            if valid(top) then space=top+round(70*k) end
        end
        local orders=WG.ordermenu
        if orders and orders.getPosition then
            local left,top,ow=orders.getPosition()
            if valid(left) and valid(top) and valid(ow) and left*vx<x+w and (left+ow)*vx>x then space=max(space,top*vy) end
        end
        if b-rh-3<max(space,vy*.16) then return end
        local sec=floor(positive(S.GetGameSeconds()))
        local zoom=WG.minimap.getZoomLevel and WG.minimap.getZoomLevel()
        zoom=between(zoom,0.01,999) and round(zoom*10)/10 or nil
        if not state.ribbon or state.ribbon.w~=w or state.ribbon.h~=rh or state.sec~=sec or state.zoom~=zoom then
            state.ribbon=mapRibbon(w,rh,k,sec,zoom)
            state.sec,state.zoom=sec,zoom
        end
        drawBox(state.ribbon,x,b-rh-2,1)
        state.mapBottom=b-rh-2
    end

    function tactical.overPanel(x,y)
        return cfg.layout==4 and ((state.barLeft and x>=state.barLeft and y>=state.barBottom)
            or (state.mapX and x>=state.mapX and x<=state.mapRight and y>=state.mapBottom and y<=state.mapTop))
    end

    -- Read-only legend for BAR's classic Order Menu. No mouse or key bindings.
    -- Keep it separate from the construction grid: either may be shown by itself.
    local ordersView
    do
        local amber,ice,red,green,purple=gold,steel,coral,mint,lilac
        local base=color("10191F")
        local bluegray=color("24353E")
        local downTone=color("33464F")
        local names, modes, shortMode
        lang.bind(function()
            names={
                stop={L("정지","Stop"),bone}, attack={L("공격","Attack"),red}, areaattack={L("범위","Area"),red},
                manualfire={L("분해포","D-Gun"),red}, manuallaunch={L("발사","Launch"),red}, move={L("이동","Move"),ice},
                fight={L("공격 이동","Fight"),red,L("진격","Fight")}, patrol={L("순찰","Patrol"),ice}, guard={L("호위","Guard"),ice},
                repair={L("수리","Repair"),green}, reclaim={L("회수","Reclaim"),green}, resurrect={L("복구","Resurrect"),green,L("복구","Rez")},
                restore={L("지형 복원","Restore"),green,L("복원","Restore")}, capture={L("노획","Capture"),purple},
                settarget={L("목표 지정","Set target"),red,L("조준","Target")}, canceltarget={L("목표 해제","Clear target"),red,L("해제","Clear")},
                areamex={L("일괄 채굴","Area mex"),amber,L("채굴","Mex")}, blueprint_place={L("설계도","Blueprint"),ice,L("설계도","Plan")},
                blueprint_create={L("설계 저장","Save plan"),ice,L("저장","Save")}, loadunits={L("태우기","Load"),ice},
                unloadunits={L("내리기","Unload"),ice}, stopproduction={L("대기열 비우기","Clear queue"),red,L("비우기","Clear")},
                wait={L("대기","Wait"),amber}, morph={L("개량","Morph"),purple}, quicksharetotarget={L("양도","Give"),purple},
                sellunit={L("판매","Sell"),amber}, stockpile={L("비축","Stockpile"),amber},
            }
            modes={
                ["Fire at will"]=L("자유 사격","Fire at will"),["Hold fire"]=L("명령 시 사격","Hold fire"),["Return fire"]=L("반격","Return fire"),
                Defend=L("방어","Defend"),["Fire at all"]=L("전면 사격","Fire at all"),["Hold pos"]=L("위치 사수","Hold pos"),
                Maneuver=L("제한 추격","Maneuver"),Roam=L("무제한 추격","Roam"),["Repeat on"]=L("반복 켜짐","Repeat on"),["Repeat off"]=L("반복 꺼짐","Repeat off"),
                ["Low Prio"]=L("낮은 우선도","Low priority"),["High Prio"]=L("높은 우선도","High priority"),Decloaked=L("은폐 해제","Decloaked"),Cloaked=L("은폐 중","Cloaked"),
                On=L("켜짐","On"),Off=L("꺼짐","Off"),Fly=L("비행","Fly"),Land=L("착륙","Land"),["Low traj"]=L("저각","Low arc"),["High traj"]=L("고각","High arc"),
                factoryqueuemode_normal=L("대기열","Queue"),factoryqueuemode_quota=L("수량 유지","Quota"),
                ["Not For Sale"]=L("판매 안 함","Not for sale"),["For Sale"]=L("판매 중","For sale"),["Spawning Disabled"]=L("생성 중지","Spawning off"),
                ["Spawning Enabled"]=L("생성 허용","Spawning on"),trajectory_low=L("저각","Low arc"),trajectory_high=L("고각","High arc"),trajectory_auto=L("자동","Auto"),
                hound_weapon_plasma=L("중포","Plasma"),hound_weapon_gauss=L("가우스포","Gauss"),
            }
            shortMode={
                ["Return fire"]="Return",
                [L("자유 사격","Fire at will")]=L("자유","At will"),[L("명령 시 사격","Hold fire")]=L("수동","Hold"),[L("전면 사격","Fire at all")]=L("전면","Fire all"),[L("위치 사수","Hold pos")]=L("사수","Stay"),
                [L("제한 추격","Maneuver")]=L("추격","Chase"),[L("무제한 추격","Roam")]=L("자율","Roam"),[L("반복 켜짐","Repeat on")]=L("반복","Repeat"),[L("반복 꺼짐","Repeat off")]=L("1회","Once"),
                [L("낮은 우선도","Low priority")]=L("낮음","Low"),[L("높은 우선도","High priority")]=L("높음","High"),[L("은폐 해제","Decloaked")]=L("노출","Visible"),[L("은폐 중","Cloaked")]=L("은폐","Cloak"),
                [L("수량 유지","Quota")]=L("정량","Quota"),[L("판매 안 함","Not for sale")]=L("미판매","Keep"),[L("판매 중","For sale")]=L("판매","Sell"),[L("생성 중지","Spawning off")]=L("중지","No spawn"),[L("생성 허용","Spawning on")]=L("생성","Spawn"),
            }
        end)
        -- Strokes in a 16-unit square. Triangles rather than icon-font codepoints,
        -- so the same arrows and reticles render even without a symbol font.
        local paths={
            move={{2,12,12,2},{4,2,14,2,14,12},{4,9,7,12}},
            patrol={{1,6,5,2,13,2,10,5},{15,10,11,14,3,14,6,11}},
            fight={{2,3,7,8,2,13},{9,3,14,8,9,13}},
            attack={{1,8,15,8},{8,1,8,15},{4,6,4,4,6,4},{10,4,12,4,12,6},{4,10,4,12,6,12},{10,12,12,12,12,10}},
            manualfire={{8,1,15,8,8,15,1,8,8,1},{8,5,8,11},{5,8,11,8}},
            settarget={{1,6,1,1,6,1},{10,1,15,1,15,6},{1,10,1,15,6,15},{10,15,15,15,15,10},{5,8,11,8},{8,5,8,11}},
            canceltarget={{2,6,2,2,6,2},{10,14,14,14,14,10},{4,4,12,12},{12,4,4,12}},
            guard={{2,3,8,1,14,3,13,10,8,15,3,10,2,3},{8,4,8,11}},
            repair={{8,1,8,15},{1,8,15,8}},
            reclaim={{8,2,2,5,2,11,8,14,14,11,14,5,8,2},{2,5,8,8,14,5},{8,8,8,14}},
            restore={{1,12,5,4,9,12},{8,9,11,5,15,12},{1,14,15,14}},
            resurrect={{2,11,2,5,8,1,14,5,14,11},{4,10,8,6,12,10},{8,6,8,15}},
            capture={{3,15,3,1,9,1,9,3,14,3,14,9,8,9,8,7,3,7}},
            areamex={{1,5,8,1,15,5,8,9,1,5},{1,8,8,12,15,8},{1,11,8,15,15,11}},
            blueprint_place={{2,2,14,2,14,14,2,14,2,2},{2,7,8,7,8,14},{11,2,11,6}},
            firestate={{8,1,14,9,12,14,4,14,2,9,3,5,6,8,8,1},{8,14,8,10}},
            movestate={{2,2,9,2,9,9,2,9,2,2},{9,9,14,14},{9,14,14,14,14,9}},
            ["repeat"]={{2,9,2,4,13,4,10,1},{14,7,14,12,3,12,6,15}},
            priority={{2,8,8,3,14,8},{2,14,8,9,14,14}},
            cloak={{1,8,5,4,11,4,15,8,11,12,5,12,1,8},{8,6,8,10}},
            onoff={{8,1,8,8},{5,3,2,6,2,11,5,14,11,14,14,11,14,6,11,3}},
            loadunits={{1,10,1,14,15,14,15,10},{8,10,8,1},{4,5,8,1,12,5}},
            unloadunits={{1,10,1,14,15,14,15,10},{8,10,8,1},{4,6,8,10,12,6}},
            stockpile={{4,14,4,6,8,1,12,6,12,14,4,14},{4,9,12,9}},
            factoryqueuemode={{1,3,4,3},{6,3,15,3},{1,8,4,8},{6,8,15,8},{1,13,4,13},{6,13,15,13}},
            generic={{8,1,15,8,8,15,1,8,8,1},{6,8,10,8}}
        }
        paths.wantcloak=paths.cloak
        paths.buildpriority=paths.priority
        paths.factoryguard=paths.guard
        paths.manuallaunch=paths.stockpile
        paths.areaattack=paths.attack
        paths.morph=paths.priority
        paths.blueprint_create=paths.blueprint_place
        local function glyph(c,key,a,x,y,n)
            local k=n/16
            if key=="stop" or key=="stopproduction" then
                box(c,a,x+2*k,y+2*k,n*.75,n*.75)
            elseif key=="wait" then
                box(c,a,x+2*k,y+k,4*k,14*k);box(c,a,x+10*k,y+k,4*k,14*k)
            else
                local thick=max(1.3,k*(key=="repair" and 4.6 or key=="attack" and 1.75 or 2.1))*.5
                for _,p in ipairs(paths[key] or paths.generic) do
                    for i=3,#p,2 do
                        local x1,y1,x2,y2=x+p[i-2]*k,y+p[i-1]*k,x+p[i]*k,y+p[i+1]*k
                        local dx,dy=x2-x1,y2-y1
                        local r=thick/math.sqrt(dx*dx+dy*dy)
                        local u,v=dx*r,dy*r
                        shape(c,quad,a,x1-u*.33-v,y1-v*.33+u,x2+u*.33-v,y2+v*.33+u,
                            x2+u*.33+v,y2+v*.33-u,x1-u*.33+v,y1-v*.33-u)
                    end
                end
            end
        end
        -- Ask BAR to resolve physical scancodes for the selected keyboard layout.
        -- Never guess the Grid/Legacy preset or invent a binding for a mouse action.
        local function readKeys()
            local keys,raw,build={}, {}, {}
            if not S.GetKeyBindings then return keys end
            if not state.triedLayout then
                state.triedLayout=true
                if VFS and require then
                    local ok,lib=pcall(require,"luaui/configs/keyboard_layouts",nil,VFS.ZIP)
                    if ok and type(lib)=="table" then state.sanitize=lib.sanitizeKey end
                end
            end
            local layout=S.GetConfigString and S.GetConfigString("KeyboardLayout","qwerty") or "qwerty"
            for _,b in ipairs(S.GetKeyBindings() or {}) do
                local a,k=b.command,b.boundWith
                if type(a)=="string" and type(k)=="string" and k~="" then
                    if not raw[a] or #k<#raw[a] then raw[a]=k end
                    if a:sub(1,10)=="buildunit_" then build[k]=true end
                end
            end
            for a,k in pairs(raw) do
                if names[a] or a=="firestate" or a=="movestate" or a=="repeat" or a=="cloak" or
                    a=="wantcloak" or a=="onoff" or a=="trajectory" or a=="priority" or a=="buildpriority"
                    or a=="factoryguard" or a=="factoryqueuemode" or a=="idleauto" or a=="unit_ai" then
                    local label
                    if state.sanitize then
                        label=state.sanitize(k,layout)
                    elseif layout=="qwerty" or not k:lower():find("sc_",1,true) then
                        label=k:upper():gsub("ANY%+",""):gsub("%*%+",""):gsub("SC_","")
                    end
                    if label and label~="" then
                        label=label:upper():gsub("CTRL%+","Ctrl+"):gsub("ALT%+","Alt+"):gsub("SHIFT%+","Shift+")
                        if a=="areamex" and build[k] then label=label.." "..label end
                        keys[a]=label
                    end
                end
            end
            return keys
        end

        local function fireMode(sel,params)
            local mode=tonumber(params[1])
            if S.FindUnitCmdDesc and S.GetUnitRulesParam and S.GetModOptions and (S.GetModOptions() or {}).experimental_defend_firestate then
                for _,id in ipairs(sel) do
                    if S.FindUnitCmdDesc(id,CMD.FIRE_STATE) then
                        local f=S.GetUnitRulesParam(id,"user_firestate")
                        if f~=nil then
                            return ({[0]="Hold fire","Defend","Return fire","Fire at will","Fire at all"})[f],
                                ({[0]=1,2,2,3,3})[f],3
                        end
                        break
                    end
                end
            end
            if mode then return ({[0]="Hold fire","Return fire","Fire at will","Fire at all"})[mode],min(mode+1,3),3 end
        end
        local function modeName(v,sel)
            local p=v.params or {}
            local m=tonumber(p[1])
            if not m then return end
            local en,i,n=p[m+2],m+1,#p-1
            if v.id==CMD.FIRE_STATE then en,i,n=fireMode(sel,p) end
            if type(en)~="string" or not i or i<1 or i>n or n>10 then return end
            if en=="factoryguard" then return m==0 and L("지원 끔","Assist off") or L("지원 켬","Assist on"),i,n end
            local label=modes[en:match("^%s*(.-)%s*$")]
            if not label then return end
            return label,i,n
        end
        local function waiting(id)
            if not (id and S.FindUnitCmdDesc and S.FindUnitCmdDesc(id,CMD.WAIT)) then return end
            local d=UnitDefs[S.GetUnitDefID(id)]
            if not d then return end
            local fn=d.isFactory and S.GetFactoryCommands or S.GetUnitCommands
            if fn then
                local q=fn(id,1)
                return type(q)=="table" and q[1] and q[1].id==CMD.WAIT or false
            end
        end

        -- BAR 452d1d6 refreshCommands: modes, wait, then the other commands in
        -- descriptor order. Unknown buttons remain native. Never replace an
        -- unfamiliar panel or cover BAR's mission highlights.
        local function collect(o,sel)
            local mode,normal,wait={},{}
            local hideBP=S.GetConfigInt and S.GetConfigInt("ShowBlueprintUI",1)==0
            local api,kind=CMD,CMDTYPE
            for _,v in ipairs(S.GetActiveCmdDescs() or {}) do
                if type(v)=="table" and not v.disabled and v.action and not o.getDisabledCmd(v.name) then
                    local id,t,a=v.id,v.type,v.action
                    if not valid(id) or not valid(t) or type(a)~="string" then return end
                    local hide=t==kind.ICON_BUILDING or t==kind.CUSTOM or t==kind.PREV or t==kind.NEXT
                        or a:sub(1,10)=="buildunit_" or id==api.LOAD_ONTO or id==api.SELFD or id==api.GATHERWAIT
                        or id==api.SQUADWAIT or id==api.DEATHWAIT or id==api.TIMEWAIT or id==api.AUTOREPAIRLEVEL
                        or id==39812 or id==34922 or (hideBP and (id==18200 or id==18201))
                    if id==34924 then
                        if not S.GetUnitRulesParam then return end
                        hide=true
                        for _,u in ipairs(sel) do
                            if S.GetUnitRulesParam(u,"hasPriorityTarget") then hide=false;break end
                        end
                    end
                    if not hide then
                        if o.hasHighlight and o.hasHighlight(id) then return end
                        if t==kind.ICON_MODE then
                            mode[#mode+1]=v
                        elseif id==api.WAIT then wait=v
                        else normal[#normal+1]=v end
                    end
                end
            end
            if wait then mode[#mode+1]=wait end
            for _,v in ipairs(normal) do mode[#mode+1]=v end
            return mode
        end
        local function cellData(v,sel)
            local a=v.action
            local info=names[a]
            local label,hue,abbr,i,n
            if v.type==CMDTYPE.ICON_MODE then
                label,i,n=modeName(v,sel)
                if not label then return end
                abbr=shortMode[label]
                hue=i==1 and (a=="repeat" and soft or red) or (i==n and green or amber)
            elseif info then
                label,hue,abbr=unpack(info)
                if a=="wait" then
                    local on=waiting(sel[1])
                    if on~=nil then i,n=on and 2 or 1,2 end
                    if on then label,hue=L("대기 중","Waiting"),red end
                elseif a=="stockpile" then
                    -- Preserve the live count and progress rendered by BAR.
                    return
                end
            else return end
            return {a=a,id=v.id,label=label,hue=hue,abbr=abbr,key=state.keys[a],i=i,n=n}
        end
        local function dimensions(count,scale)
            local fewer=scale<.85 and 1 or 0
            for _,s in ipairs({{4,4},{5,4},{5,5},{5,6},{6,6},{6,7},{7,7}}) do
                if count<=(s[1]-fewer)*s[2] then return s[1]-fewer,s[2] end
            end
        end
        local function labelWidth(label,size)
            return math.ceil(strong:GetTextWidth(label)*size)
        end
        local function drawCell(c,v,x,y,w,h,hot,chosen)
            local key=cfg.orders<=2 and v.key or nil
            -- Retain readable state words even in the icon-first view. Use only
            -- unambiguous silhouettes when omitting the normal command name.
            if cfg.orders==2 and not v.i and paths[v.a]~=paths.generic
                and ((paths[v.a] and v.a~="blueprint_create" and v.a~="areaattack") or v.a=="stop") then
                local ks=max(11,min(20,h*.46))
                local side=round(min(36,h*.68))
                local kw=key and labelWidth(key,ks)+6 or 0
                if key and kw+side+9>w then
                    ks=(w-side-11)/max(.1,strong:GetTextWidth(key))
                    kw=labelWidth(key,ks)+4
                end
                if ks>=8 and kw+side+5<=w then
                    local m=chosen and base or v.hue
                    box(c,base,x,y,w,h)
                    box(c,chosen and c.mark or hot and downTone or c.fill,x,y,w-1,h-1)
                    if hot and not chosen then outline(c,x,y,w-1,h-1,c.mark,1) end
                    local pad=round((w-kw-side)/(key and 3 or 2))
                    glyph(c,v.a,m,x+pad,y+floor((h-side)*.5),side)
                    if key then
                        local kh=round(min(ks+5,h-4))
                        local ky=y+floor((h-1-kh)*.5)
                        local kx=x+w-pad-kw
                        box(c,base,kx,ky,kw,kh)
                        box(c,c.mark,kx+1,ky+kh-1,kw-2,1)
                        word(c,key,kx+(kw-strong:GetTextWidth(key)*ks)*.5,ky+kh*.5,ks,kw,c.mark,true)
                    end
                    return
                end
            end
            -- Roomy mode: reserve the same top-right corner on every button.
            -- This also makes a quick scan down a column of keys possible.
            if h>=28 and w>=60 then
                local gutter=h>=38 and 2 or 1
                local ph=v.i and max(2,round(h*.066)) or 0
                local head=h-gutter-max(2,round(h*.066))
                local side=round(head*.50)
                local size=min(20,head*.404)
                local ks=min(17,head*.375)
                local pad=max(3,round(w*.045))
                local label=v.label
                if v.abbr and labelWidth(label,9)>w-2*pad then label=v.abbr end
                if labelWidth(label,size)>w-2*pad then size=min(size,(w-2*pad)/max(.1,strong:GetTextWidth(label))) end
                if size<9 then return end
                local capH=side-1
                local kw=0
                if key then
                    local limit=w-side-3*pad
                    ks=min(ks,(limit-5)/max(.1,strong:GetTextWidth(key)))
                    if ks<7.8 then return end
                    kw=max(capH+1,labelWidth(key,ks)+5)
                end
                local shade=chosen and c.mark or hot and downTone or v.i and bluegray or c.fill
                local fg=chosen and base or v.hue
                box(c,base,x,y,w,h)
                box(c,shade,x,y,w-gutter,h-gutter)
                if hot and not chosen then outline(c,x,y,w-gutter,h-gutter,c.mark,1) end
                local center=x+(w-gutter)*.5
                local sy=y+max(1,round(head*.056))
                local sx=round(center-side*.5)
                if key then
                    local kx=x+w-gutter-pad-kw
                    sx=min(sx,kx-side-max(2,pad-1))
                    box(c,base,kx,sy,kw,capH)
                    box(c,c.mark,kx+1,sy+capH-1,kw-2,1)
                    word(c,key,round(kx+(kw-strong:GetTextWidth(key)*ks)*.5),sy+capH*.48,ks,kw,c.mark,true)
                end
                glyph(c,v.a,fg,sx,sy,side)
                word(c,label,round(center-strong:GetTextWidth(label)*size*.5),y+head*.776,size,w-2*pad+.3,chosen and base or bone,true)
                if v.i then
                    local seg=(w-gutter-2*pad)/v.n
                    for j=1,v.n do
                        box(c,j==v.i and fg or base,x+pad+(j-1)*seg,y+h-gutter-ph,seg-1,ph)
                    end
                end
                return
            end
            local side=min(31,floor(h*.64),floor(w*.27))
            local pad=max(2,round(w*.05))
            local tx=x+side+pad+max(2,round(w*.035))
            local width=x+w-tx-pad
            local size=min(21,max(10.5,h*.435),w*.22)
            local ks=min(18,max(10.5,h*.40))
            local text=v.label
            local kw=key and labelWidth(key,ks)+max(4,round(w*.06)) or 0
            local gap=key and max(2,round(w*.04)) or 0
            if v.abbr and labelWidth(text,size)+kw+gap>width+2 then text=v.abbr end
            local stacked=key and (kw+gap+labelWidth(text,size)>width*1.13 or #key>2)
            if stacked then
                size=min(size,h*.46)
                ks=min(ks,h*.43)
                kw=labelWidth(key,ks)+3
                if kw>width then
                    ks=min(ks,(width-2)/max(.1,strong:GetTextWidth(key)))
                    if ks<7 then return end
                    kw=width
                end
            end
            local tw=stacked and width or width-kw-gap
            if tw<10 then return end
            if v.abbr and labelWidth(text,size) > tw*1.18 then text=v.abbr end
            size=min(size,tw/max(.1,strong:GetTextWidth(text)))
            if size<7.6 then return end
            -- One-pixel gutters separate the buttons without moving the native hitboxes.
            local shade=chosen and c.mark or hot and downTone or v.i and bluegray or c.fill
            local ink=chosen and base or bone
            local sym=chosen and base or v.hue
            box(c,base,x,y,w,h)
            w,h=w-1,h-1
            box(c,shade,x,y,w,h)
            if hot and not chosen then outline(c,x,y,w,h,c.mark,1) end
            local mid=round(y+(h-(v.i and 2 or 0))*.5)
            glyph(c,v.a,sym,x+pad,mid-side*.5,side)
            local ty=stacked and y+h*.262 or mid
            local left=tx+max(0,(tw-strong:GetTextWidth(text)*size)*.5)
            word(c,text,round(left),ty,size,tw+.4,ink,true)
            if key then
                local kx=stacked and tx+(width-kw)*.5 or x+w-pad-kw+1
                local ky=stacked and y+h*.737 or mid
                local kh=min(h-(v.i and 5 or 3),round(ks+max(2,w*.04)))
                if not stacked or h>=28 then
                    box(c,base,round(kx),round(ky-kh/2),kw,kh)
                    box(c,c.mark,round(kx)+1,round(ky-kh/2)+kh-1,kw-2,1)
                end
                word(c,key,kx+(kw-strong:GetTextWidth(key)*ks)*.5,ky,ks,kw+.2,
                    stacked and h<28 and chosen and base or c.mark,true)
            end
            if v.i then
                local seg=(w-4)/v.n
                for j=1,v.n do box(c,j==v.i and sym or base,x+2+(j-1)*seg,y+h-max(2,round(h*.08)),seg-1,max(2,round(h*.08))) end
            end
        end
        local function invalidate()
            state.commands=nil
            if state.orderList then gl.DeleteList(state.orderList);state.orderList=nil end
        end
        function tactical.invalidateOrders()
            state.orderRead=nil
        end
        local function refreshCommands(o,w,h,scale,pad,left,bottom)
            local sel=S.GetSelectedUnits()
            if not sel or #sel<1 then invalidate();return end
            local cells=collect(o,sel)
            if not cells or #cells==0 then invalidate();return end
            local cols,rows=dimensions(#cells,scale)
            if not cols then invalidate();return end
            local inset=round(pad*1.4)
            local ax=left>0 and inset or math.ceil(pad*.6)
            local aw=w-inset-ax
            local ah=h-inset-(bottom>0 and inset or floor(inset/3))
            local cw,ch=floor(aw/cols),floor(ah/rows)
            if cw<39 or ch<17 then invalidate();return end
            if not state.keys or clock>=state.nextKeys then
                state.keys=readKeys()
                state.nextKeys=clock+2
            end
            local old=state.commands
            local dirty=not old or old.w~=w or old.h~=h or old.ax~=ax or old.ah~=ah or old.inset~=inset
                or old.cols~=cols or old.rows~=rows or old.count~=#cells
            local data={}
            for j,v in ipairs(cells) do
                local cell=cellData(v,sel)
                data[j]=cell
                local a=old and old.data[j]
                if a~=cell and (not a or not cell or a.id~=cell.id or a.a~=cell.a or a.label~=cell.label
                    or a.key~=cell.key or a.i~=cell.i or a.n~=cell.n) then dirty=true end
            end
            if not dirty then return end
            invalidate()
            local dx,dy=aw-cw*cols-1,ah-ch*rows-(bottom==0 and 1 or 0)
            local rx,ry=0,0
            for r=1,rows do
                local y=inset+(r-1)*ch+floor(ry)
                ry=ry+dy/rows
                rx=0
                for col=1,cols do
                    local x=ax+(col-1)*cw+floor(rx)
                    rx=rx+dx/cols
                    local v=data[(r-1)*cols+col]
                    if v then v.x,v.y,v.w,v.h=x,y,ax+col*cw+floor(rx)-x,inset+r*ch+floor(ry)-y end
                end
            end
            state.commands={w=w,h=h,ax=ax,ah=ah,inset=inset,cols=cols,rows=rows,count=#cells,data=data}
        end
        local function renderCommands(m,l,t,mx,my)
            local _,cmd=S.GetActiveCommand()
            local hot
            for i=1,m.count do
                local v=m.data[i]
                if v and mx>=l+v.x and mx<l+v.x+v.w and my<=t-v.y and my>t-v.y-v.h then hot=i;break end
            end
            if not m.sheet or m.hot~=hot or m.cmd~=cmd then
                if state.orderList then gl.DeleteList(state.orderList);state.orderList=nil end
                local c=framed(m.w,m.h)
                for i=1,m.count do
                    local v=m.data[i]
                    if v then drawCell(c,v,v.x,v.y,v.w,v.h,i==hot,v.id==cmd) end
                end
                brackets(c,0,0,m.w,m.h,c.mark,min(1.1,m.h/200))
                m.sheet,m.hot,m.cmd,m.since=c,hot,cmd,clock
            end
            if not state.orderList and not state.noOrderList and clock-m.since>.24 and gl.CreateList and gl.CallList and gl.DeleteList then
                local ok,id=pcall(gl.CreateList,drawBox,m.sheet,0,0,1)
                if ok and id and id~=0 then state.orderList=id else state.noOrderList=true end
            end
            if state.orderList then
                gl.PushMatrix();gl.Translate(l,t-m.h,0);gl.CallList(state.orderList);gl.PopMatrix()
            else drawBox(m.sheet,l,t-m.h,1) end
        end
        ordersView=function(vx,vy,mx,my)
            local o=WG.ordermenu
            if cfg.orders==4 or not (o and o.getPosition and o.getIsShowing and o.getIsShowing()) then
                state.orderRead=nil
                return
            end
            local l,t,w,h=o.getPosition()
            if not (valid(l) and valid(t) and valid(w) and valid(h)) then return end
            l,t,w,h=round(l*vx),round(t*vy),round(w*vx),round(h*vy)
            if not fits(l,t-h,w,h,vx,vy) or w<100 or h<60 then return end
            local scale=S.GetConfigFloat and S.GetConfigFloat("ui_scale",1)
            local pad=WG.FlowUI and WG.FlowUI.elementPadding
            if CMD and CMDTYPE and CMDTYPE.ICON_MODE and S.GetActiveCmdDescs and S.GetSelectedUnits
                and o.getDisabledCmd and o.getBottomPosition and between(scale,.5,2.5) and between(pad,0,50)
                and abs(floor(vy*.14*scale)-h)<=1 and abs(floor(vy*.37825*scale)-w)<=1 then
                if not state.orderRead or clock>=state.orderRead or l~=state.ox or t~=state.ot or w~=state.ow or h~=state.oh then
                    state.ox,state.ot,state.ow,state.oh=l,t,w,h
                    state.orderRead=clock+(cfg.pace==2 and .25 or .12)
                    refreshCommands(o,w,h,scale,pad,l,t-h)
                end
                if state.commands then renderCommands(state.commands,l,t,mx,my);return end
            end
            if not state.orders or state.orders.w~=w or state.orders.h~=h then
                local c=framed(w,h)
                brackets(c,0,0,w,h,c.mark,min(1.1,h/160))
                state.orders=c
            end
            drawBox(state.orders,l,t-h,1)
        end
    end

    -- BAR 452d1d6, Grid Menu ViewResize + setupCells. getSize returns the
    -- bottom and top of the whole panel, in pixels. Reject unrelated layouts.
    local function layout(vx,vy,menu,ui,dock)
        local b,t=menu.getSize()
        local pad,gap,k=ui.elementPadding,ui.elementMargin,ui.scale
        if not (between(b,0,vy) and between(t,b+1,vy) and between(pad,0,50) and between(gap,0,50) and between(k,.4,3)) then return end
        local row=0.013*k*vy*k
        local left,width,n,gx,gy
        if dock then
            local o=WG.ordermenu
            if not (o and o.getPosition) or b~=0 or abs(t-floor(.14*k*vy))>1 then return end
            local x,_,w=o.getPosition()
            if not (valid(x) and valid(w)) then return end
            left=floor((x+w)*vx)+gap
            n=floor((t-pad)/2)
            gx,gy=10*row+pad,pad
            width=gx+n*6+pad
        else
            left=0
            width=floor(.2125*1.78*vy*k)
            n=floor((width-2*pad)/4)
            local y=pad+floor(2.3*row)*1.4
            if abs(t-floor(b+y+3*n+1.5*pad))>2 then return end
            gx,gy=pad,t-b-y-3*n
        end
        -- FlowUI computes floor(.003 * height * scale). The normal 720p
        -- left grid has a two-pixel inset. Only the dock draws left of gx.
        if n<38 or gy<0 or gx<(dock and 3 or 1) or not fits(left,b,width,t-b,vx,vy) then return end
        return left,b,width,t-b,gx,gy,n
    end
    -- Empty cells and category buttons don't publish hoverID. They still cover
    -- the battlefield, including when native grid prices or a bottom dock are used.
    function tactical.overGrid(x,y,vx,vy)
        local menu=WG.buildmenu
        if not (menu and menu.getIsShowing and menu.getIsShowing() and menu.getSize and menu.getBottomPosition) then return false end
        if cfg.layout==4 and state.left then
            return x>=state.left and x<=state.left+state.grid.w and y>=state.bottom and y<=state.top
        end
        local b,t=menu.getSize()
        if not (between(b,0,vy) and between(t,b,vy) and y>=b and y<=t) then return false end
        local dock=menu.getBottomPosition()
        if WG.FlowUI then
            local l,_,w=layout(vx,vy,menu,WG.FlowUI,dock)
            if l then return x>=l and x<=l+w end
        end
        return not dock and x<=2.71*b
    end
    local function titleOf(d)
        return (unitLabel(d)):gsub("\255...",""):gsub("[%z\1-\31]"," ")
    end
    -- Only abbreviate tight English grid cells. Keep the full unit name
    -- on the cursor card, in the production queue and on the detail sheet.
    local compactNames={
        ["Metal Extractor"]="Extractor", ["Advanced Metal Extractor"]="Adv. Mex",
        ["Solar Collector"]="Solar", ["Advanced Solar Collector"]="Adv. Solar",
        ["Energy Converter"]="Converter", ["Advanced Energy Converter"]="Adv. Conv.",
        ["Advanced Fusion Reactor"]="Adv. Fusion", ["Fusion Reactor"]="Fusion",
        ["Metal Storage"]="M Storage", ["Energy Storage"]="E Storage",
        ["Aircraft Plant"]="Air Plant", ["Vehicle Plant"]="Veh. Plant",
        ["Seaplane Platform"]="Sea Air", ["Construction Turret"]="Build Turret",
        ["Radar Tower"]="Radar", ["Wind Turbine"]="Wind",
        ["Dragon's Teeth"]="D. Teeth", ["Tidal Generator"]="Tidal",
    }
    local function gridLabel(d,w,size)
        local label=titleOf(d)
        if lang.ko or (not lang.englishUnits and lang.code~="en") then return label end
        if strong:GetTextWidth(label)*size*textScale*.8<=w then return label end
        if compactNames[label] then return compactNames[label] end
        return (label:gsub("^Advanced ","Adv. "):gsub("Construction ","Con. "):gsub("Amphibious ","Amph. "))
    end
    local function costText(n)
        if not valid(n) then return "–" end
        if n>=1000 then return short(n):gsub(",","") end
        return number(n)
    end
    local function plaque(c,x,y,n,d,active,blocked)
        local k=n/100
        local a=y+floor(n*.60)
        local h=y+n-a-1
        local hue=blocked and quiet or active and c.mark or c.rule
        box(c,c.bg,x+1,a,n-2,h)
        box(c,active and c.plate or c.fill,x+1,a,n-2,h*.50)
        box(c,hue,x+1,a,3*k,h*.5)
        local size=max(10.5,14.2*k)
        word(c,blocked and L("제한됨","Locked") or gridLabel(d,n-10*k,size),x+6*k,a+h*.24,size,n-10*k,blocked and dim or active and c.title or bone,true)
        local cy=a+h*.75
        local m,e=costText(d.metalCost),costText(d.energyCost)
        resourceSymbol(c,1,x+9*k,cy,.52*k)
        resourceSymbol(c,2,x+55*k,cy,.51*k)
        word(c,m,x+17*k,cy,size*.91,29*k,blocked and quiet or steel,true)
        word(c,e,x+62*k,cy,size*.91,34*k,blocked and quiet or gold,true)
    end
    local function menuSheet(w,h,gx,gy,n,dock,focus,cmd,hidePrices)
        local c=framed(w,h)
        local rows=dock and 2 or 3
        local k=n/100
        for i=1,12 do
            local id=state.ids[i]
            local d=id and UnitDefs[id]
            local r,col=floor((i-1)/4)+1,(i-1)%4+1
            if r==3 and dock then r,col=col<3 and 2 or 1,6-col%2 end
            local x,y=gx+(col-1)*n,gy+(rows-r)*n
            local active=d and (id==focus or id==cmd)
            if d and n>=58 and cfg.tileStyle==1 and not (hidePrices or state.quota[i]) then
                plaque(c,x,y,n,d,active,state.blocked[i])
            end
            outline(c,x,y,n,n,active and c.mark or c.rule,active and 2 or 1)
            if active then brackets(c,x,y,n,n,c.mark,k) end
        end
        if dock then
            box(c,c.mark,gx-3,gy,2,2*n)
        else
            box(c,c.mark,gx,gy+3*n,4*n,2)
        end
        brackets(c,0,0,w,h,c.mark,k)
        return c
    end
    local function menuTitle(builder,w,n)
        local d=UnitDefs[builder]
        local c=card(w)
        local k=min(n/98,1.5)
        local h=round(33*k)
        local a=round(100*k)
        box(c,c.plate,0,0,a,h)
        box(c,c.mark,0,0,5*k,h)
        word(c,d.isFactory and L("유닛 생산","Production") or L("건설","Build"),14*k,h/2,16*k,a-22*k,c.title,true)
        for j=0,2 do
            local x=w-(33-j*7)*k
            shape(c,quad,c.mark,x,10*k,x+4*k,10*k,x+1*k,h-10*k,x-3*k,h-10*k)
        end
        word(c,titleOf(d),a+11*k,h/2,15*k,w-a-55*k,bone,true)
        return finish(c,h)
    end
    local function gridView(vx,vy,due,restricted)
        state.left=nil
        local menu,grid,ui=WG.buildmenu,WG.gridmenu,WG.FlowUI
        if cfg.tileStyle==3 or not (menu and grid and ui and menu.getSize and menu.getBottomPosition
            and menu.getIsShowing and menu.getIsShowing() and grid.getActiveBuilder and grid.getUnitDefIDByRowCol) then return end
        local builder=grid.getActiveBuilder()
        if not (builder and UnitDefs[builder]) then return end
        local dock=menu.getBottomPosition()
        local l,b,w,h,gx,gy,n=layout(vx,vy,menu,ui,dock)
        if not l then return end
        state.left,state.bottom,state.top=l,b,b+h
        local _,cmd=S.GetActiveCommand()
        cmd=valid(cmd) and cmd<0 and -cmd or nil
        local focus=menu.hoverID
        local new=state.builder~=builder or not state.grid or state.grid.w~=w or state.grid.h~=h or state.gx~=gx or state.gy~=gy or state.n~=n or state.dock~=dock
        local changed=new or focus~=state.focus or cmd~=state.cmd
        local single=S.GetSelectedUnitsCount()==1
        local factory=UnitDefs[builder].isFactory
        if not state.ids then state.ids,state.quota,state.blocked={},{},{} end
        local quotas
        if factory and WG.Quotas and WG.Quotas.getQuotas and single then
            local all=WG.Quotas.getQuotas()
            if all and next(all) then
                local unit=S.GetSelectedUnits()[1]
                if unit and S.GetUnitTeam(unit)==state.team then quotas=all[unit] end
            end
        end
        local hidePrices=state.customCosts or (not not WG.quickStart) or (factory and not single and WG.Quotas~=nil)
        if hidePrices~=state.hidePrices then changed=true end
        for i=1,12 do
            local id=grid.getUnitDefIDByRowCol(floor((i-1)/4)+1,(i-1)%4+1)
            local quota=quotas and positive(quotas[id])>0 or false
            if id~=state.ids[i] or new or due or (id==focus and focus~=state.focus) or quota~=state.quota[i] then
                local blocked=id and restricted(id,builder) or false
                if id~=state.ids[i] or blocked~=state.blocked[i] or quota~=state.quota[i] then changed=true end
                state.ids[i],state.blocked[i],state.quota[i]=id,blocked,quota
            end
        end
        if changed then
            release()
            state.grid=menuSheet(w,h,gx,gy,n,dock,focus,cmd,hidePrices)
            state.focus,state.cmd,state.hidePrices=focus,cmd,hidePrices
            state.builder,state.gx,state.gy,state.n,state.dock=builder,gx,gy,n,dock
            if new then state.heading=menuTitle(builder,w,n) end
            state.since=clock
        end
        -- Never freeze a temporary resource fallback into a persistent grid.
        if not state.list and not state.grid.missingIcon and clock-state.since>.25 and gl.CreateList and gl.CallList and gl.DeleteList and not state.noList then
            local ok,list=pcall(gl.CreateList,drawBox,state.grid,0,0,1)
            if ok and list and list~=0 then
                if state.grid.missingIcon then gl.DeleteList(list) else state.list=list end
            else state.noList=true end
        end
        if state.list then
            gl.PushMatrix();gl.Translate(l,b,0);gl.CallList(state.list);gl.PopMatrix()
        else drawBox(state.grid,l,b,1) end
        if cfg.tileStyle==1 and single and n>=58 and b+h+state.heading.h+2<vy then
            local x,y,mw=bounds(vx,vy)
            local clear=not x or not (valid(y) and valid(mw)) or x+mw<=l or x>=l+w or y>b+h+state.heading.h+2
            local o=WG.ordermenu
            if o and o.getPosition then
                local ax,ay,aw,ah=o.getPosition()
                if valid(ax) and valid(ay) and valid(aw) and valid(ah) and ax*vx<l+w and (ax+aw)*vx>l and (ay-ah)*vy<b+h+state.heading.h+2 and ay*vy>b+h then clear=false end
            end
            if clear then
                drawBox(state.heading,l,b+h+1,1)
                state.top=b+h+1+state.heading.h
            end
        end
    end

    -- Optional edge placement tracks the cursor along the field side of the menu.
    function tactical.adjacent(x,y,w,h,gap,vx,vy)
        if not state.left or not state.grid then return end
        local right=state.left+state.grid.w
        if x<state.left or x>right or y<state.bottom or y>state.top then return end
        if state.dock and state.top+gap+h<=vy-7 then
            return min(vx-w-7,max(7,x-w/2)),state.top+gap
        end
        if right+gap+w<=vx-7 then return right+gap,y-h*.38 end
    end
    function tactical.balance(team)
        if cfg.layout==4 and state.team==team and state.metal and state.balance and state.read
            and clock-state.read<=(cfg.pace==2 and .35 or .14) then return state.balance end
    end
    function tactical.screen(vx,vy,team,x,y,down,restricted)
        if state.rev~=revision or state.team~=team or state.vx~=vx or state.vy~=vy then
            tactical.reset()
            state.rev,state.team,state.vx,state.vy=revision,team,vx,vy
            local opts=S.GetModOptions and S.GetModOptions()
            state.customCosts=opts and ((opts.scenariooptions or "")~="" or (opts.mission or "")~="") or false
        end
        local due=not state.nextRead or clock>=state.nextRead
        if due then state.nextRead=clock+(cfg.pace==2 and .35 or .14) end
        if parts.bars or parts.timers then stocks(vx,vy,team,x,y,down,due) end
        if parts.mapFrame then mapView(vx,vy) end
        if parts.orders then ordersView(vx,vy,x,y) end
        if parts.grid then gridView(vx,vy,due,restricted) end
    end
end

function tactical.preferences()
    local c=card(540)
    box(c,c.plate,1,1,c.w-2,76)
    box(c,c.mark,0,0,8,77)
    word(c,cfg.layout==4 and L("전술 화면 설정","BAR Tactical HUD") or L("정보창 설정","Info panel"),23,26,25,298,c.title,true)
    word(c,(cfg.layout==4 and not lang.ko) and "v1.24 B1" or "BAR Tactical HUD   /   1.24 B1",516,25,15,187,c.sub,true,true)
    word(c,cfg.layout==4 and L("자원바에 마우스를 올리면 공유·변환 기준을 조절할 수 있습니다.","Hover over the bars to adjust sharing and conversion.") or L("바꾸는 즉시 적용되며 다음 게임에도 유지됩니다.","Changes apply immediately and carry over to the next game."),24,55,15.5,491,c.sub)
    local y=89
    local rows=cfg.layout==4 and {21,1,18,11,13,14,20,15,19,16,12,2,17,3,4,5,6,7,8,9} or {21,1,18,11,12,2,3,4,5,6,7,8,9}
    for _,i in ipairs(rows) do
        local o=options[i]
        local n=#o-3
        if i==2 or i==5 then box(c,c.rule,20,y+4,500,1);y=y+17 end
        local title=i==8 and L("피해 배율 (Shift)","Damage (Shift)") or o[2]
        local w=(c.w-188)/n
        word(c,title,22,y+18,16.5,146,i==1 and c.mark or bone,true)
        for j=1,n do action(c,171+(j-1)*w,y,w-4,36,o[j+3],o[1],j,cfg[o[1]]==j) end
        y=y+44
    end
    box(c,c.rule,20,y+5,500,1)
    action(c,20,y+21,117,38,L("기본값 복원","Reset"),"reset")
    word(c,L("Esc로 닫기","Esc to close"),381,y+40,15,176,soft,false,true)
    action(c,401,y+21,118,38,L("완료","Done"),"close",nil,true)
    return finish(c,y+79)
end
end

local function preferences()
    if cfg.layout>=3 then return tactical.preferences() end
    local c=sheet(512,{accent})
    word(c,L("정보창 설정","Info panel"),19,28,24,235,ink,true)
    word(c,"BAR Tactical HUD   /   1.24 B1",c.w-18,27,14.5,216,accent,true,true)
    word(c,L("바꾸는 즉시 적용되며 다음 게임에도 유지됩니다.","Changes apply immediately and carry over to the next game."),20,57,15,465,dim)
    local y=78
    for _,i in ipairs({21,1,18,2,3,4,5,6,7,8,9,10}) do
        local o=options[i]
        if i==5 or i==9 then y=y+7 end
        local n=#o-3
        local w=(c.w-174)/n
        local title=(cfg.layout==1 and o[1]=="mods") and L("피해 배율 (Shift)","Damage (Shift)") or o[2]
        word(c,title,21,y+18,16,137,ink,true)
        for j=1,n do button(c,159+(j-1)*w,y,w-4,36,o[j+3],o[1],j,cfg[o[1]]==j) end
        y=y+44
        if i==1 then
            local note=cfg.layout==1 and L("Shift를 누르는 동안 커서 창과 하단 정보가 자세히 보입니다.","Hold Shift for more detail in tooltips and the info panel.") or L("1.5의 자원 표와 무기별 상세 제원을 그대로 표시합니다.","Classic resource table and detailed weapon stats.")
            word(c,note,21,y+7,14.5,c.w-41,dim)
            y=y+23
            box(c,line,16,y+1,c.w-32,1)
            y=y+7
        end
    end
    box(c,line,15,y+5,c.w-30,1)
    button(c,17,y+20,111,37,L("기본값 복원","Reset"),"reset")
    word(c,L("Esc로 닫기","Esc to close"),c.w-141,y+39,14,147,muted,false,true)
    button(c,c.w-125,y+20,106,37,L("완료","Done"),"close",nil,true)
    return finish(c,y+74)
end

local viewportX,viewportY=S.GetViewGeometry()
local current,lastDef,lastID,lastMode,lastTeam,lastBuilder,lastRevision
local baseSheet,wasQuick,wasBlocked
local card,profile,settings,configOpen,menuRect,buttonRect,baseRect
local elapsed,idle,page=1,0,1
local lastFrom
local function contains(r,x,y)
    return r and x>=r.x and y>=r.y and x<=r.x+r.w and y<=r.y+r.h
end
local function menuHit(x,y)
    if not configOpen or not settings or not contains(menuRect,x,y) then return end
    local mx=(x-menuRect.x)/menuRect.k
    local my=(menuRect.y+menuRect.h-y)/menuRect.k
    for i,b in ipairs(settings.buttons) do if contains(b,mx,my) then return i end end
end
local function clearTarget()
    current,card,profile,baseSheet=nil,nil,nil,nil
    buttonRect,baseRect=nil,nil
    page,idle=1,0
end
local function refresh()
    tactical.reset()
    clearTarget()
    menuRect,settings=nil,nil
    elapsed=1
end
function widget:ViewResize()
    viewportX,viewportY=S.GetViewGeometry()
    regular,strong=nil,nil
    refresh()
end
function widget:FontsChanged() regular,strong=nil,nil; refresh() end
function widget:LanguageChanged()
    -- BAR refreshed its unit definitions. Drop all translated labels and cached GL lists.
    lang.select(cfg.hudLanguage)
    refresh()
end
function widget:SetConfigData(data) configure(data); refresh() end
function widget:PlayerChanged(playerID)
    -- A remote player reconnecting should not dismiss the local preferences window.
    if playerID and S.GetMyPlayerID and playerID~=S.GetMyPlayerID() then return end
    configOpen=false
    refresh()
end
function widget:Update(dt) elapsed=elapsed+dt; idle=idle+dt; tactical.tick(dt); icons.tick(dt) end
function widget:CommandsChanged() tactical.invalidateOrders() end
function widget:SelectionChanged() tactical.invalidateOrders() end
function widget:Shutdown() tactical.reset() end
function widget:Initialize()
    lang.select(cfg.hudLanguage)
    S.Echo("[BAR Tactical HUD] 1.24 B1 ready | /barui | Alt: original Info")
end
local function available()
    if WG.barKoOptions and WG.barKoOptions.isOpen and WG.barKoOptions.isOpen() then return false end
    if S.GetSpectatingState() or S.IsGUIHidden() or S.GetModKeyState() then return false end
    if WG.topbar and WG.topbar.showingQuit and WG.topbar.showingQuit() then return false end
    if WG.chat and WG.chat.isInputActive and WG.chat.isInputActive() then return false end
    if WG.unitstats and WG.unitstats.isShowing and WG.unitstats.isShowing() then return false end
    return true
end
local function toggleConfig()
    configOpen=not configOpen
    menuRect=nil
    settings=nil
end
function widget:TextCommand(command)
    local value=({["barui auto"]=1,["barui en"]=2,["barui ko"]=3})[command]
    if value and not S.GetSpectatingState() then
        cfg.hudLanguage=value
        configure(cfg)
        refresh()
        return true
    end
    if command=="barui" and not S.GetSpectatingState() then toggleConfig();return true end
end
function widget:KeyPress(key)
    if configOpen and key==27 and available() then toggleConfig();return true end
end
function widget:IsAbove(x,y)
    if available() then return contains(buttonRect,x,y) or (configOpen and contains(menuRect,x,y)) or false end
    return false
end
function widget:MousePress(x,y,b)
    if not available() then return false end
    if contains(buttonRect,x,y) then
        if b==1 then toggleConfig() end
        return true
    end
    if configOpen and contains(menuRect,x,y) then
        local hit=menuHit(x,y)
        if b==1 and hit then
            local item=settings.buttons[hit]
            if item.key=="close" then toggleConfig()
            else
                if item.key=="reset" then configure() else cfg[item.key]=item.value;configure(cfg) end
                tactical.reset()
                settings=nil
            end
        end
        return true
    end
    return false
end
function widget:MouseWheel(up)
    if not available() then return false end
    local x,y=S.GetMouseState()
    if configOpen then return contains(menuRect,x,y) or false end
    if profile and profile.pages>1 and cfg.detail~=3 and contains(baseRect,x,y) then
        page=1+(page-1+(up and -1 or 1))%profile.pages
        profile=nil
        return true
    end
    return false
end
local function ownUnit(id)
    if id and S.ValidUnitID(id) and S.GetUnitTeam(id)==S.GetMyTeamID() then
        return S.GetUnitDefID(id),id,"live"
    end
end
-- TraceScreenRay can hit a unit underneath another interface element.
local function overInterface(x,y)
    if tactical.overPanel(x,y) then return true end
    if WG.guiPip and WG.guiPip.IsAbove and WG.guiPip.IsAbove(x,y) then return true end
    if S.IsAboveMiniMap and S.IsAboveMiniMap(x,y) then return true end
    local order=WG.ordermenu
    if order and order.getPosition and order.getIsShowing and order.getIsShowing() then
        local left,top,w,h=order.getPosition()
        if valid(left) and valid(top) and valid(w) and valid(h) and x>=left*viewportX and x<=(left+w)*viewportX
            and y>=(top-h)*viewportY and y<=top*viewportY then return true end
    end
    local top=WG.topbar and WG.topbar.GetPosition and WG.topbar.GetPosition()
    if validBounds(top) and x<=top[3] and y>=top[2] and y<=top[4] then
        if x>=top[1] then return true end
        local gap=WG.FlowUI and WG.FlowUI.elementMargin
        local left=barEdge(WG.topbar,top,valid(gap) and gap or 0)
        if left and x>=left then return true end
    end
    local list=WG.advplayerlist_api
    local side=list and list.GetPosition and list.GetPosition()
    if validBounds(side) and x>=side[2] and x<=side[4] and y>=side[3] and y<=side[1] then return true end
    return tactical.overGrid(x,y,viewportX,viewportY)
end
local function target(x,y,drag,pan,overBase,overMenu)
    local pre=S.GetGameFrame()<=0
    local menu,grid=WG.buildmenu,WG.gridmenu
    -- An always-visible grid may keep hoverID after the last builder is deselected.
    if not overMenu and not overBase and menu and menu.hoverID and (not menu.getIsShowing or menu.getIsShowing())
        and (pre or not grid or not grid.getActiveBuilder or grid.getActiveBuilder()) then
        return menu.hoverID,nil,"plan","grid"
    end
    if pre then
        local queue=WG["pregame-build"]
        local def=queue and queue.getPreGameDefID and queue.getPreGameDefID()
        if def and def>0 then return def,nil,"plan" end
    else
        local _,cmd=S.GetActiveCommand()
        if cmd and cmd<0 then return -cmd,nil,"plan" end
    end
    if not overBase and not overMenu and not drag and not pan and not overInterface(x,y) then
        local kind,object=S.TraceScreenRay(x,y)
        if kind=="unit" then
            local defID,id,mode=ownUnit(object)
            if defID then return defID,id,mode,"field" end
            -- Only public type information on a fully visible unit. The engine
            -- returns the presented (decoy) definition. No foreign live stats.
            if S.IsUnitInLos and object and S.IsUnitInLos(object) then
                return S.GetUnitDefID(object),nil,"visible","field"
            end
            return
        end
        if kind=="feature" then return end
    end
    if pre then return S.GetTeamRulesParam(S.GetMyTeamID(),"startUnit"),nil,"start" end
    if S.GetSelectedUnitsCount()==1 then return ownUnit(S.GetSelectedUnits()[1]) end
end
local function restricted(def,src)
    local team=S.GetMyTeamID()
    -- common/unitBlocking.lua uses comma-separated reasons, not a 0/1 flag.
    local reasons=S.GetTeamRulesParam(team,"unitdef_blocked_"..def)
    if (not reasons or reasons=="") and src then
        reasons=S.GetTeamRulesParam(team,"builder_blocked_"..src.."_"..def)
    end
    return reasons~=nil and reasons~=false and reasons~=""
end
local function baseSize()
    local info=WG.info
    if not (info and info.getPosition and info.getIsShowing and info.getIsShowing()) then return end
    local fw,fh=info.getPosition()
    if not (valid(fw) and valid(fh) and fw>0 and fh>0 and fw<=1 and fh<=1) then return end
    local w,h=round(viewportX*fw),round(viewportY*fh)
    if h<88 or w/h<2.55 or w/h>2.85 then return end
    return w,h
end
local function compact(data,w,h,x,y,quick,blocked,shift)
    baseRect={x=0,y=0,w=w,h=h}
    if quick or cfg.layout>=3 then
        local fs=min(1.15,max(1,180/h))*(cfg.font==2 and 1.10 or 1)
        if not baseSheet or baseSheet.fs~=fs then
            baseSheet=cfg.layout>=3 and tactical.base(data,blocked,shift,fs) or quickBase(data,blocked,fs)
            baseSheet.fs=fs
        end
        -- Sheet coordinates start at the top, while Spring mouse Y starts at the bottom.
        local btn=baseSheet.buttons[1]
        buttonRect={x=w*btn.x/baseSheet.w,y=h*(baseSheet.h-btn.y-btn.h)/baseSheet.h,
            w=w*btn.w/baseSheet.w,h=h*btn.h/baseSheet.h}
        local hot=configOpen or contains(buttonRect,x,y)
        drawBox(baseSheet,0,0,w/540,hot and 1 or nil,h/200,fs)
        return
    end
    buttonRect={x=w*463/540,y=h*5/200,w=w*66/540,h=h*29/200}
    local fs=min(1.18,max(cfg.font==2 and 1.12 or 1,180/h))
    if not baseSheet or baseSheet.legacyScale~=fs then baseSheet=legacyBase(data,fs) end
    local hot=configOpen or contains(buttonRect,x,y)
    drawBox(baseSheet,0,0,w/540,hot and 1 or nil,h/200,fs)
end
-- Keep the stock resource strip readable above tall weapon sheets and
-- preferences. Its geometry may be absent during UI reload or before spawn.
local function usableHeight()
    local api=WG.topbar
    if api and api.GetPosition and (not api.getResourceBarsVisible or api.getResourceBarsVisible()) then
        local p=api.GetPosition()
        if validBounds(p) and p[4]==viewportY and p[2]>=viewportY*.80 and p[2]<viewportY then
            return p[2]
        end
    end
    return viewportY
end
local function showNearMouse(c,x,y,k,grid)
    local margin=7
    local ceiling=usableHeight()
    local gap=round(22*k)+6
    local room=max(x,viewportX-x)-margin-gap
    k=min(k,room/c.w,(ceiling-2*margin)/c.h)
    if k<=0 then return end
    local w,h=c.w*k,c.h*k
    local left=x+gap
    if left+w>viewportX-margin then left=x-gap-w end
    -- On the build grid prefer the side facing the field. Never cover the cursor.
    local bottom=grid and y+gap or y-h*0.61
    if grid and cfg.layout==4 and cfg.tipDock==2 then
        local lx,by=tactical.adjacent(x,y,w,h,round(12*k),viewportX,ceiling)
        if lx then left,bottom=lx,by end
    end
    bottom=max(margin,min(ceiling-h-margin,bottom))
    drawBox(c,round(left),round(bottom),k)
    if grid and WG.tooltip and WG.tooltip.RemoveTooltip then
        -- The stock grid submits this one-frame tooltip via ShowTooltip every Update.
        -- Keep category, order and other tooltips intact.
        WG.tooltip.RemoveTooltip("buildmenu")
    end
end
function widget:DrawScreen()
    buttonRect,baseRect=nil,nil
    if not available() or not (WG.fonts and WG.fonts.getFont) then clearTarget();return end
    local team=S.GetMyTeamID()
    if not team or team<0 then clearTarget();return end
    if lastTeam~=team then clearTarget();lastTeam=team end
    local x,y,l,m,r,off,pan=S.GetMouseState()
    if off or viewportX<620 or viewportY<430 then clearTarget();return end
    if not regular then regular=WG.fonts.getFont("LuaUI/Widgets/gui_bar_tactical_hud/Pretendard-SemiBold.ttf",1,0.1,1.2) end
    if not strong then strong=WG.fonts.getFont("LuaUI/Widgets/gui_bar_tactical_hud/Pretendard-SemiBold.ttf",1,0.1,1.2) end
    if not (regular and strong) then return end
    if cfg.layout==4 then tactical.screen(viewportX,viewportY,team,x,y,l or m or r,restricted) end
    local w,h=baseSize()
    local k=min(1.65,max(0.81,(h or viewportY*0.14)/200))
    local over=w and x>=0 and y>=0 and x<=w and y<=h
    local def,id,mode,from
    if parts.info or parts.detail or parts.unitTip or parts.buildTip then
        def,id,mode,from=target(x,y,l or m or r,pan,over,configOpen and contains(menuRect,x,y))
    end
    -- Quick Start replaces the standard two-resource cost with its own budget.
    -- Leave the native tooltip and Info panel intact until planning ends.
    if not (def and UnitDefs[def]) or (mode=="plan" and WG.quickStart) then
        clearTarget()
    else
        local builder=mode=="plan" and WG.gridmenu and WG.gridmenu.getActiveBuilder and WG.gridmenu.getActiveBuilder()
        local changed=not current or def~=lastDef or id~=lastID or mode~=lastMode or builder~=lastBuilder
        if changed then page=1 end
        if changed or lastFrom~=from then idle=0 end
        lastFrom=from
        -- Read modifiers only. Queueing, selection and all native shortcuts are left alone.
        local _,_,_,shift=S.GetModKeyState()
        local quick=cfg.layout==1 and not shift
        local blocked=from=="grid" and restricted(def,builder) or false
        local view=cfg.layout>=3 and (shift and "more" or "tactical") or quick
        if blocked~=wasBlocked then changed=true end
        if view~=wasQuick or changed then
            card,profile,baseSheet=nil,nil,nil
            wasQuick,wasBlocked=view,blocked
        end
        if changed or elapsed>=(cfg.layout==4 and cfg.pace==2 and .35 or .14) or revision~=lastRevision then
            elapsed=0
            current=snapshot(def,id,mode,blocked)
            lastDef,lastID,lastMode,lastBuilder,lastRevision=def,id,mode,builder,revision
            card,profile,baseSheet=nil,nil,nil
        end
        if current then
            if parts.info and w and mode~="visible" then compact(current,w,h,x,y,quick,blocked,shift) end
            local grid=from=="grid"
            local tip=not configOpen and (grid and (cfg.tips==1 or cfg.tips==2)
                or from=="field" and (cfg.tips==1 or cfg.tips==3))
            tip=tip and ((from=="field" and parts.unitTip) or (from~="field" and parts.buildTip))
            if parts.detail and not configOpen and w and mode~="visible" and not tip and cfg.detail~=3
                and (over or cfg.detail==2) then
                if not profile then profile=(cfg.layout>=3 and tactical.details or quick and quickDetails or details)(current,page,shift) end
                local left,bottom=w+7,h+7
                local scale=min(k*scaleChoices[cfg.detailSize],(viewportX-left-8)/profile.w,(usableHeight()-bottom-8)/profile.h)
                if scale>0 then drawBox(profile,left,bottom,scale) end
            end
            if parts.detail and cfg.detail~=3 and over and id and WG.unitstats and WG.unitstats.showUnit and WG.unitstats.isShowing then
                -- Info requests a transient unit on hover; clearing this frame's
                -- request leaves the native stats key, Alt and all WG APIs intact.
                WG.unitstats.showUnit(nil)
            end
            if tip then
                if idle>=delays[cfg.delay] then
                    if not card then card=(cfg.layout>=3 and tactical.tip or quick and quickTip or cursorCard)(current,blocked,shift) end
                    showNearMouse(card,x,y,k*scaleChoices[cfg.tipSize],grid)
                elseif grid and WG.tooltip and WG.tooltip.RemoveTooltip then
                    WG.tooltip.RemoveTooltip("buildmenu")
                end
            end
        end
    end
    if configOpen then
        if not settings then settings=preferences() end
        local ceiling=usableHeight()
        local s=min(k,(viewportX-30)/settings.w,(ceiling-16)/settings.h)
        local left=round((viewportX-settings.w*s)/2)
        local bottom=round(min((viewportY-settings.h*s)/2,ceiling-8-settings.h*s))
        menuRect={x=left,y=bottom,w=settings.w*s,h=settings.h*s,k=s}
        drawBox(settings,left,bottom,s,menuHit(x,y))
    end
end
