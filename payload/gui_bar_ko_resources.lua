-- SPDX-License-Identifier: GPL-2.0-or-later
-- @installed-components
-- BAR-KO 1.24 | Tactical map, resources, grid, command icons and hotkeys, resource panel, cursor cards, unit details and preferences. Local display only. No gameplay commands.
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

function widget:GetInfo()
    return {
        name = "BAR Tactical HUD",
        desc = "상단에서 금속과 에너지의 고갈 예상 시간을 확인하세요. 건설 목록과 전장에서는 커서 옆에 비용과 설명이 표시됩니다. /barui로 설정을 열고 Shift로 상세 정보, Alt로 기본 정보를 보세요.",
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
local options={
    {"layout","화면 구성",4,"간편형","기존형","전술형","통합형"},
    {"tips","커서 정보",1,"모두","목록만","전장만","끔"},
    {"tipSize","커서 정보 크기",2,"90%","100%","115%"},
    {"delay","표시 지연",1,"즉시","0.2초","0.5초"},
    {"detail","상세창",1,"커서 올릴 때","항상","끔"},
    {"detailSize","상세창 크기",2,"90%","100%","115%"},
    {"depth","세부 제원",2,"간단히","자세히"},
    {"mods","무기별 피해 배율",1,"표시","숨김"},
    {"font","하단 글자",1,"기본","크게"},
    {"theme","색상",1,"남색","청록","고대비"},
    {"tint","전술형 색상",1,"주간","야간","고대비"},
    {"balance","보유량 비교",1,"표시","숨김"},
    {"mapFrame","미니맵",1,"전술 지도","테두리","기본"},
    {"teamBars","상단 자원바",1,"상세","간결","기본"},
    {"tileStyle","건설·생산",1,"이름과 비용","테두리","기본","종류와 비용"},
    {"pace","정보 갱신",1,"표준","절전"},
    {"tipDock","목록 설명 위치",1,"커서 옆","목록 밖"},
    {"icons","유닛 아이콘",1,"게임 원본","역할 기호"},
    {"orders","명령 메뉴",1,"모두 표시","아이콘+키","키 숨김","기본"},
    {"depletion","고갈 예상 시간",1,"항상","감소 시","끔"},
    {"forecast","완공 후 수지",1,"표시","숨김"},
    {"advice","강점·약점·추천",1,"항상","Shift","끔"},
    {"combat","전투·수리 정보",1,"표시","숨김"},
    {"opacity","커서·상세창 불투명도",1,"100%","90%","80%"},
    {"typeface","정보창 글꼴",1,"기본","굵게"},
}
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
    if positiveFlag(p.iscommander) then return commander,"지휘","com" end
    if d.isFactory then return building,"생산 건물","factory" end
    if d.isBuilding or (num(d.speed)==0 and not d.canFly) then
        if num(p.energyconv_capacity)>0 then return building,"변환 건물","metal" end
        if num(d.extractsMetal)>0 or num(p.metal_extractor)>0 then return building,"채굴 건물","metal" end
        if group=="energy" or num(d.energyMake)>0 or num(d.energyUpkeep)<0 then return building,"에너지 건물","power" end
        if group=="metal" then return building,"자원 건물","metal" end
        if group=="weapon" or num(d.maxWeaponRange)>16 then return building,"방어 건물","turret" end
        if d.isBuilder then return building,"건설 지원","builder" end
        return building,"지원 건물","station"
    end
    if d.isBuilder then return mobile,"건설 유닛","builder" end
    if d.canFly then return mobile,"항공 유닛","air" end
    if folder:find("ship") or folder:find("naval") then return mobile,"해상 유닛","ship" end
    if folder:find("bot") then return mobile,"봇 유닛","bot" end
    if folder:find("vehicle") then return mobile,"차량 유닛","tank" end
    return mobile,"기동 유닛","tank"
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
    if num(d.extractsMetal)>0 or num(p.metal_extractor)>0 then m="매장지별" end
    if num(d.windGenerator)>0 then e="풍속에 따라" end
    if num(d.tidalGenerator)>0 then e="조력에 따라" end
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
-- Assume the current builders work at rated speed with no assistance or stalls.
local function workEstimate(defID, d)
    local src = WG.gridmenu and WG.gridmenu.getActiveBuilder and WG.gridmenu.getActiveBuilder()
    if not src then
        if S.GetGameFrame()<=0 then src=S.GetTeamRulesParam(S.GetMyTeamID(),"startUnit")
        elseif S.GetSelectedUnitsCount()==1 then
            local id=S.GetSelectedUnits()[1]
            if id and S.GetUnitTeam(id)==S.GetMyTeamID() then src=S.GetUnitDefID(id) end
        end
    end
    if positive(d.buildTime)==0 then return end
    -- Only builders offering the blueprint are counted. Parallel factories
    -- each produce a separate unit. A production queue is timed per item.
    local function power(id)
        local b=id and UnitDefs[id]
        if b and positive(b.buildSpeed)>0 then
            for _,opt in ipairs(b.buildOptions or {}) do
                if opt==defID then return b.buildSpeed,b.isFactory end
            end
        end
    end
    local bp,factory=power(src)
    if factory then return d.buildTime/bp,bp,"공장 1곳" end
    if S.GetGameFrame()>0 and S.GetSelectedUnitsCount()>1 then
        local total,n,cache,team=0,0,{},S.GetMyTeamID()
        for _,id in ipairs(S.GetSelectedUnits()) do
            if S.GetUnitTeam(id)==team then
                local def=S.GetUnitDefID(id)
                if def and cache[def]==nil then
                    local amount,parallel=power(def)
                    cache[def]=not parallel and amount or 0
                end
                if def and cache[def]>0 then total=total+cache[def];n=n+1 end
            end
        end
        if total>0 then return d.buildTime/total,total,"건설 유닛 "..n.."기" end
    end
    if bp then return d.buildTime/bp,bp,S.GetGameFrame()<=0 and "시작 유닛" or "건설 유닛 1기" end
end

local function stats(d,p,t,bp)
    local out={}
    local function add(name,value,c)
        if #out<3 and value and value~=0 then
            out[#out+1]={name,type(value)=="number" and number(value) or value,c or ink}
        end
    end
    if t then add("예상 시간",number(t).."초",aqua); add("기준 건설력",bp) end
    if d.canCloak and positiveFlag(p.iscommander) then
        add("정지 은폐/초",positive(d.cloakCost),gold)
        add("이동 은폐/초",positive(d.cloakCostMoving),gold)
    end
    local shot=0
    if #out<3 and not positiveFlag(p.iscommander) then
        for _, w in ipairs(d.weapons or {}) do
            local def=WeaponDefs[w.weaponDef]
            if def then shot=max(shot,positive(def.energyCost)) end
        end
        if shot>0 then add("발당 에너지",shot,gold) end
    end
    if d.isFactory or d.isBuilder or d.canAssist then add("건설력",positive(d.buildSpeed)) end
    if num(d.maxWeaponRange)>16 then add("최대 사거리",d.maxWeaponRange) end
    if d.canCloak and not positiveFlag(p.iscommander) then add("정지 은폐/초",positive(d.cloakCost),gold) end
    add("이동 속도",positive(d.speed))
    add("레이더",positive(d.radarDistance))
    add("레이더 교란",positive(d.radarDistanceJam))
    add("소나",positive(d.sonarDistance))
    add("금속 저장",positive(d.metalStorage),steel)
    add("에너지 저장",positive(d.energyStorage),gold)
    add("시야",positive(d.sightDistance))
    add("작업량",positive(d.buildTime))
    return out
end

-- Look up the gameplay role separately from the proper name. Scavenger
-- variants and scenario proxies can borrow a stock unit's translations.
-- Keep the index local: no disk or language API lookups during drawing.
local unitType
do
    local classes={
        ["armaak"]="중무장 대공 봇",
        ["armaap"]="고급 항공 공장",
        ["armaas"]="방공함",
        ["armaca"]="고급 건설기",
        ["armack"]="고급 건설 봇",
        ["armacsub"]="건설 잠수함",
        ["armacv"]="고급 건설 차량",
        ["armadvsol"]="태양광 발전기",
        ["armafus"]="고급 핵융합로",
        ["armafust3"]="초대형 핵융합로",
        ["armageo"]="지열 발전소",
        ["armah"]="대공 호버",
        ["armalab"]="고급 봇 공장",
        ["armamb"]="위장 곡사포",
        ["armamd"]="핵 요격 시설",
        ["armamex"]="은폐 채굴기",
        ["armamph"]="수륙양용 봇",
        ["armamsub"]="수륙양용 공장",
        ["armanac"]="호버 전차",
        ["armanavaldefturret"]="해상 대함 포대",
        ["armanni"]="타키온 포탑",
        ["armannit3"]="고출력 타키온포",
        ["armantiship"]="핵 요격 지원함",
        ["armap"]="항공기 공장",
        ["armapt3"]="실험기 공장",
        ["armarad"]="장거리 레이더",
        ["armart"]="경자주포",
        ["armaser"]="교란 봇",
        ["armason"]="장거리 소나",
        ["armassimilator"]="수륙양용 메크",
        ["armassistdrone"]="지원 드론",
        ["armassistdrone_land"]="지원 차량",
        ["armasy"]="고급 조선소",
        ["armatl"]="중어뢰 발사기",
        ["armatlas"]="경수송기",
        ["armavp"]="고급 차량 공장",
        ["armawac"]="조기경보기",
        ["armbanth"]="돌격 메크",
        ["armbats"]="전함",
        ["armbeamer"]="빔 레이저탑",
        ["armbeaver"]="수륙양용 건설차",
        ["armblade"]="돌격 건십",
        ["armbotrail"]="보병 발사포",
        ["armbrawl"]="건십",
        ["armbrtha"]="장거리 포대",
        ["armbull"]="중돌격전차",
        ["armca"]="건설기",
        ["armcarry"]="항공모함",
        ["armch"]="건설 호버",
        ["armcir"]="대공 포대",
        ["armck"]="건설 봇",
        ["armckfus"]="핵융합로",
        ["armclaw"]="위장 전격 포탑",
        ["armcom"]="사령관",
        ["armcomboss"]="보스 사령관",
        ["armcomlvl10"]="진화 사령관",
        ["armcomlvl2"]="진화 사령관",
        ["armcomlvl3"]="진화 사령관",
        ["armcomlvl4"]="진화 사령관",
        ["armcomlvl5"]="진화 사령관",
        ["armcomlvl6"]="진화 사령관",
        ["armcomlvl7"]="진화 사령관",
        ["armcomlvl8"]="진화 사령관",
        ["armcomlvl9"]="진화 사령관",
        ["armcomnew"]="사령관",
        ["armconsul"]="전투 공병",
        ["armcroc"]="수륙양용 중전차",
        ["armcrus"]="순양함",
        ["armcs"]="건설선",
        ["armcsa"]="건설 수상기",
        ["armcv"]="건설 차량",
        ["armdecade"]="고속 초계함",
        ["armdecadet3"]="포격함",
        ["armdecom"]="미끼 사령관",
        ["armdf"]="미끼 핵융합로",
        ["armdfly"]="스텔스 수송기",
        ["armdl"]="폭뢰 발사기",
        ["armdrag"]="방벽",
        ["armdrone"]="공격 드론",
        ["armdronecarry"]="드론 모함",
        ["armdronecarryland"]="드론 운용차",
        ["armdroneold"]="공격 드론",
        ["armemp"]="EMP 발사대",
        ["armepoch"]="기함",
        ["armestor"]="에너지 저장소",
        ["armexcalibur"]="연안 잠수함",
        ["armeyes"]="감시 카메라",
        ["armfark"]="건설 지원 봇",
        ["armfast"]="고속 기습 봇",
        ["armfatf"]="해상 조준기",
        ["armfav"]="정찰 차량",
        ["armfboy"]="중포 봇",
        ["armfdrag"]="해상 방벽",
        ["armfepocht4"]="비행 기함",
        ["armferret"]="매복 대공 포대",
        ["armfflak"]="해상 대공포",
        ["armfgate"]="해상 방어막",
        ["armfhlt"]="해상 레이저탑",
        ["armfhp"]="해상 호버 공장",
        ["armfido"]="곡사포 봇",
        ["armfify"]="복구 지원기",
        ["armfig"]="전투기",
        ["armflak"]="대공포",
        ["armflash"]="고속 돌격전차",
        ["armflea"]="정찰 봇",
        ["armfmine3"]="대형 기뢰",
        ["armfmkr"]="해상 변환기",
        ["armfort"]="강화 방벽",
        ["armfrad"]="해상 조기경보소",
        ["armfrock"]="해상 대공 포대",
        ["armfrt"]="해상 대공탑",
        ["armfus"]="핵융합로",
        ["armgate"]="플라스마 방어막",
        ["armgatet3"]="강화 방어막",
        ["armgeo"]="지열 발전소",
        ["armgmm"]="지열 발전소",
        ["armgplat"]="해상 포대",
        ["armgremlin"]="스텔스 전차",
        ["armguard"]="플라스마 포대",
        ["armham"]="플라스마 봇",
        ["armhawk"]="스텔스 전투기",
        ["armhlt"]="중레이저탑",
        ["armhp"]="호버 공장",
        ["armhvytrans"]="대형 수송기",
        ["armjam"]="교란 차량",
        ["armjamt"]="레이더 교란탑",
        ["armjanus"]="쌍열 로켓포",
        ["armjeth"]="대공 봇",
        ["armjuno"]="주노 발사기",
        ["armkam"]="경건십",
        ["armkraken"]="해상 속사포",
        ["armlab"]="봇 공장",
        ["armlance"]="어뢰 폭격기",
        ["armlatnk"]="전격 전차",
        ["armliche"]="핵폭격기",
        ["armlichet4"]="핵폭격기",
        ["armllt"]="경레이저탑",
        ["armlship"]="고속 기습함",
        ["armlun"]="중호버 전차",
        ["armlunchbox"]="험지 자주포",
        ["armlwall"]="매복 전격 포탑",
        ["armmakr"]="에너지 변환기",
        ["armmanni"]="자주 타키온포",
        ["armmar"]="수륙양용 메크",
        ["armmark"]="레이더 봇",
        ["armmart"]="자주포",
        ["armmav"]="견제 봇",
        ["armmeatball"]="수륙양용 메크",
        ["armmercury"]="장거리 대공탑",
        ["armmerl"]="로켓 발사차",
        ["armmex"]="금속 채굴기",
        ["armmh"]="로켓 호버",
        ["armmine1"]="소형 지뢰",
        ["armmine2"]="중형 지뢰",
        ["armmine3"]="대형 지뢰",
        ["armminivulc"]="플라스마 속사포",
        ["armmls"]="해상 공병",
        ["armmlv"]="지뢰 매설차",
        ["armmmkr"]="고급 변환기",
        ["armmmkrt3"]="초대형 변환기",
        ["armmoho"]="고급 채굴기",
        ["armmship"]="미사일 순양함",
        ["armmstor"]="금속 저장소",
        ["armmygalomorph"]="기습 봇",
        ["armnanotc"]="건설 포탑",
        ["armnanotc2plat"]="해상 건설 포탑",
        ["armnanotcplat"]="해상 건설 포탑",
        ["armnanotct2"]="고급 건설 포탑",
        ["armnavaldefturret"]="대함 가우스포",
        ["armobli"]="타키온 포탑",
        ["armpb"]="매복 가우스포",
        ["armpeep"]="정찰기",
        ["armpincer"]="수륙양용 경전차",
        ["armplat"]="수상기 기지",
        ["armpnix"]="전략 폭격기",
        ["armprowl"]="수륙양용 전차",
        ["armpship"]="돌격 호위함",
        ["armpshipt3"]="돌격함",
        ["armpt"]="스텔스 초계정",
        ["armptt2"]="대잠 지원함",
        ["armpw"]="고속 보병 봇",
        ["armpw_wings"]="착륙 장비",
        ["armpwt4"]="수륙양용 봇",
        ["armrad"]="레이더탑",
        ["armrattet4"]="초중전차",
        ["armraz"]="전투 메크",
        ["armrecl"]="복구 잠수함",
        ["armrectr"]="복구 봇",
        ["armrespawn"]="기지 건설 포탑",
        ["armrl"]="경대공탑",
        ["armrock"]="로켓 봇",
        ["armroy"]="구축함",
        ["armsaber"]="수상 건십",
        ["armsam"]="미사일 차량",
        ["armsat"]="정찰 위성",
        ["armsb"]="수상 폭격기",
        ["armscab"]="핵 요격 봇",
        ["armscavengerbossv2"]="스캐빈저 보스",
        ["armsd"]="진동 탐지기",
        ["armseadragon"]="핵미사일 잠수함",
        ["armseap"]="어뢰 건십",
        ["armseer"]="레이더 차량",
        ["armsehak"]="수상 조기경보기",
        ["armserp"]="장거리 잠수함",
        ["armserpt3"]="전투 잠수함",
        ["armsfig"]="수상 전투기",
        ["armsfig2"]="수상 전투기",
        ["armsh"]="기습 호버",
        ["armshltx"]="실험형 공장",
        ["armshltxuw"]="수중 실험 공장",
        ["armshockwave"]="EMP 채굴기",
        ["armsilo"]="핵미사일 사일로",
        ["armsjam"]="교란함",
        ["armsnipe"]="저격 봇",
        ["armsolar"]="태양광 발전기",
        ["armsonar"]="소나 기지",
        ["armspid"]="마비 거미 봇",
        ["armsptk"]="로켓 거미 봇",
        ["armsptkt4"]="로켓 거미 봇",
        ["armspy"]="첩보 봇",
        ["armstil"]="EMP 폭격기",
        ["armstump"]="중형 돌격전차",
        ["armsub"]="잠수함",
        ["armsubk"]="고속 잠수함",
        ["armsy"]="조선소",
        ["armtarg"]="정밀 조준기",
        ["armtdrone"]="폭뢰 드론",
        ["armthor"]="실험형 전차",
        ["armthund"]="전술 폭격기",
        ["armthundt4"]="융단폭격기",
        ["armtide"]="조력 발전기",
        ["armtl"]="어뢰 발사기",
        ["armtorps"]="어뢰정",
        ["armtrident"]="폭뢰 드론 모함",
        ["armuwadves"]="에너지 저장소",
        ["armuwadvms"]="금속 저장소",
        ["armuwageo"]="지열 발전소",
        ["armuwes"]="에너지 저장소",
        ["armuwfus"]="해상 핵융합로",
        ["armuwgeo"]="지열 발전소",
        ["armuwmme"]="수중 채굴기",
        ["armuwmmm"]="해상 변환기",
        ["armuwms"]="금속 저장소",
        ["armvader"]="수륙양용 폭탄",
        ["armvadert4"]="자폭 핵폭탄",
        ["armvang"]="험지 자주포",
        ["armveil"]="장거리 교란탑",
        ["armvp"]="차량 공장",
        ["armvulc"]="장거리 속사포",
        ["armwar"]="진압 봇",
        ["armwin"]="풍력 발전기",
        ["armwint2"]="풍력 발전기",
        ["armyork"]="대공 차량",
        ["armzapper"]="EMP 차량",
        ["armzeus"]="돌격 봇",
        ["ceg_test_projectile_unit"]="시험용 유닛",
        ["chip"]="소품",
        ["comeffigy"]="사령관 분신상",
        ["coraak"]="중무장 대공 봇",
        ["coraap"]="고급 항공 공장",
        ["coraca"]="고급 건설기",
        ["corack"]="고급 건설 봇",
        ["coracsub"]="건설 잠수함",
        ["coracv"]="고급 건설 차량",
        ["coradvsol"]="태양광 발전기",
        ["corafus"]="고급 핵융합로",
        ["corafust3"]="초대형 핵융합로",
        ["corageo"]="지열 발전소",
        ["corah"]="대공 호버",
        ["corak"]="고속 보병 봇",
        ["corakt4"]="수륙양용 봇",
        ["coralab"]="고급 봇 공장",
        ["coramph"]="수륙양용 봇",
        ["coramsub"]="수륙양용 공장",
        ["coranavaldefturret"]="해상 대함 포대",
        ["corantiship"]="핵 요격 지원함",
        ["corap"]="항공기 공장",
        ["corape"]="건십",
        ["corapt3"]="실험기 공장",
        ["corarad"]="장거리 레이더",
        ["corarch"]="방공함",
        ["corarmag"]="에너지 포탑",
        ["corason"]="장거리 소나",
        ["corassistdrone"]="지원 드론",
        ["corassistdrone_land"]="지원 차량",
        ["corasy"]="고급 조선소",
        ["coratl"]="중어뢰 발사기",
        ["coravp"]="고급 차량 공장",
        ["corawac"]="조기경보기",
        ["corban"]="미사일 중전차",
        ["corbats"]="전함",
        ["corbhmth"]="지열 포대",
        ["corblackhy"]="기함",
        ["corbuzz"]="장거리 속사포",
        ["corbw"]="마비 드론",
        ["corca"]="건설기",
        ["corcan"]="장갑 돌격 봇",
        ["corcarry"]="항공모함",
        ["corcat"]="중로켓 봇",
        ["corch"]="건설 호버",
        ["corck"]="건설 봇",
        ["corcom"]="사령관",
        ["corcomboss"]="보스 사령관",
        ["corcomlvl10"]="진화 사령관",
        ["corcomlvl2"]="진화 사령관",
        ["corcomlvl3"]="진화 사령관",
        ["corcomlvl4"]="진화 사령관",
        ["corcomlvl5"]="진화 사령관",
        ["corcomlvl6"]="진화 사령관",
        ["corcomlvl7"]="진화 사령관",
        ["corcomlvl8"]="진화 사령관",
        ["corcomlvl9"]="진화 사령관",
        ["corcrash"]="대공 봇",
        ["corcrus"]="순양함",
        ["corcrw"]="공중 요새",
        ["corcrwh"]="공중 요새",
        ["corcrwt4"]="공중 요새",
        ["corcs"]="건설선",
        ["corcsa"]="건설 수상기",
        ["corcut"]="수상 건십",
        ["corcv"]="건설 차량",
        ["cordeadeye"]="중화기 봇",
        ["cordecom"]="미끼 사령관",
        ["cordemon"]="화염방사 메크",
        ["cordesolator"]="핵미사일 잠수함",
        ["cordl"]="폭뢰 발사기",
        ["cordoom"]="에너지 포탑",
        ["cordoomt3"]="대형 열선 포탑",
        ["cordrag"]="방벽",
        ["cordrone"]="공격 드론",
        ["cordronecarry"]="드론 모함",
        ["cordronecarryair"]="공중 드론 모함",
        ["cordroneold"]="공격 드론",
        ["cords"]="폭격기",
        ["corenaa"]="해상 대공포",
        ["corerad"]="대공 포대",
        ["corestor"]="에너지 저장소",
        ["coresupp"]="레이저정",
        ["coresuppt3"]="돌격 전함",
        ["coreter"]="교란 차량",
        ["corexp"]="무장 채굴기",
        ["coreyes"]="감시 카메라",
        ["corfast"]="전투 공병",
        ["corfatf"]="해상 조준기",
        ["corfav"]="정찰 차량",
        ["corfblackhyt4"]="비행 기함",
        ["corfdoom"]="해상 복합 포대",
        ["corfdrag"]="해상 방벽",
        ["corfgate"]="해상 방어막",
        ["corfhlt"]="해상 레이저탑",
        ["corfhp"]="해상 호버 공장",
        ["corfink"]="정찰기",
        ["corflak"]="대공포",
        ["corfmd"]="핵 요격 시설",
        ["corfmine3"]="대형 기뢰",
        ["corfmkr"]="해상 변환기",
        ["corforge"]="전투 공병",
        ["corfort"]="강화 방벽",
        ["corfrad"]="해상 조기경보소",
        ["corfrock"]="해상 대공 포대",
        ["corfrt"]="해상 대공탑",
        ["corfship"]="진압함",
        ["corftiger"]="주력 전차",
        ["corfus"]="핵융합로",
        ["corgant"]="실험형 공장",
        ["corgantuw"]="수중 실험 공장",
        ["corgarp"]="수륙양용 경전차",
        ["corgate"]="플라스마 방어막",
        ["corgatet3"]="강화 방어막",
        ["corgator"]="경전차",
        ["corgatreap"]="중돌격전차",
        ["corgeo"]="지열 발전소",
        ["corgol"]="초중돌격전차",
        ["corgolt4"]="초중전차",
        ["corgplat"]="해상 포대",
        ["corhal"]="돌격 호버 전차",
        ["corhllllt"]="다연장 레이저탑",
        ["corhllt"]="다연장 레이저탑",
        ["corhlt"]="중레이저탑",
        ["corhltfus"]="무장 핵융합로",
        ["corhp"]="호버 공장",
        ["corhrk"]="중로켓 봇",
        ["corhunt"]="수상 조기경보기",
        ["corhurc"]="전략 폭격기",
        ["corhvytrans"]="대형 수송기",
        ["corint"]="장거리 포대",
        ["corjamt"]="레이더 교란탑",
        ["corjugg"]="이동식 중포탑",
        ["corjuno"]="주노 발사기",
        ["corkarg"]="험지 돌격 메크",
        ["corkarganetht4"]="험지 돌격 메크",
        ["corkark"]="보병 봇",
        ["corkorg"]="실험형 돌격 봇",
        ["corlab"]="봇 공장",
        ["corlevlr"]="진압 전차",
        ["corllt"]="경레이저탑",
        ["cormabm"]="핵 요격 차량",
        ["cormadsam"]="장갑 대공 포대",
        ["cormakr"]="에너지 변환기",
        ["cormando"]="공수 봇",
        ["cormandot4"]="공수 봇",
        ["cormart"]="자주포",
        ["cormaw"]="위장 화염 포탑",
        ["cormex"]="금속 채굴기",
        ["cormexp"]="무장 채굴기",
        ["cormh"]="로켓 호버",
        ["cormine1"]="소형 지뢰",
        ["cormine2"]="중형 지뢰",
        ["cormine3"]="대형 지뢰",
        ["cormine4"]="중형 지뢰",
        ["corminibuzz"]="플라스마 속사포",
        ["cormist"]="미사일 차량",
        ["cormls"]="해상 공병",
        ["cormlv"]="지뢰 매설차",
        ["cormmkr"]="고급 변환기",
        ["cormmkrt3"]="초대형 변환기",
        ["cormoho"]="고급 채굴기",
        ["cormort"]="박격포 봇",
        ["cormship"]="미사일함",
        ["cormstor"]="금속 저장소",
        ["cormuskrat"]="수륙양용 건설차",
        ["cormwall"]="매복 다연장포",
        ["cornanotc"]="건설 포탑",
        ["cornanotc2plat"]="해상 건설 포탑",
        ["cornanotcplat"]="해상 건설 포탑",
        ["cornanotct2"]="고급 건설 포탑",
        ["cornavaldefturret"]="대함 플라스마포",
        ["cornecro"]="복구 봇",
        ["corobligator"]="미사일 포대",
        ["coronager"]="연안 잠수함",
        ["corparrow"]="수륙양용 중전차",
        ["corphantom"]="스텔스 정찰차",
        ["corplat"]="수상기 기지",
        ["corprince"]="장거리 포격함",
        ["corprinter"]="야전 공병",
        ["corpship"]="돌격 호위함",
        ["corpt"]="미사일 초계함",
        ["corpun"]="플라스마 포대",
        ["corpyro"]="고속 돌격 봇",
        ["corrad"]="레이더탑",
        ["corraid"]="중형 돌격전차",
        ["correap"]="중돌격전차",
        ["correcl"]="복구 잠수함",
        ["correspawn"]="기지 건설 포탑",
        ["corrl"]="경대공탑",
        ["corroach"]="자폭 봇",
        ["corroy"]="구축함",
        ["corsala"]="수륙양용 전차",
        ["corsat"]="정찰 위성",
        ["corsb"]="수상 폭격기",
        ["corscavdrag"]="방벽",
        ["corscavdtf"]="위장 화염 포탑",
        ["corscavdtl"]="위장 전격 포탑",
        ["corscavdtm"]="위장 로켓 포탑",
        ["corscavfort"]="강화 방벽",
        ["corscreamer"]="장거리 대공탑",
        ["corsd"]="진동 탐지기",
        ["corseah"]="돌격 수송기",
        ["corseal"]="수륙양용 전차",
        ["corseap"]="어뢰 건십",
        ["corsent"]="대공 차량",
        ["corsentinel"]="폭뢰 드론 모함",
        ["corsfig"]="수상 전투기",
        ["corsfig2"]="수상 전투기",
        ["corsh"]="기습 호버",
        ["corshad"]="전술 폭격기",
        ["corshark"]="고속 잠수함",
        ["corshiva"]="수륙양용 메크",
        ["corshroud"]="장거리 교란탑",
        ["corsiegebreaker"]="중구축전차",
        ["corsilo"]="핵미사일 사일로",
        ["corsjam"]="교란함",
        ["corsktl"]="자폭 봇",
        ["corslrpc"]="장거리 포격함",
        ["corsnap"]="호버 전차",
        ["corsok"]="중호버 전차",
        ["corsolar"]="태양광 발전기",
        ["corsonar"]="소나 기지",
        ["corspec"]="교란 봇",
        ["corspy"]="첩보 봇",
        ["corssub"]="장거리 잠수함",
        ["corstorm"]="로켓 봇",
        ["corsub"]="잠수함",
        ["corsumo"]="중돌격 봇",
        ["corsy"]="조선소",
        ["cortarg"]="정밀 조준기",
        ["cortdrone"]="폭뢰 드론",
        ["cortermite"]="돌격 거미 봇",
        ["corthermite"]="화염 거미 봇",
        ["corthud"]="플라스마 봇",
        ["cortide"]="조력 발전기",
        ["cortitan"]="어뢰 폭격기",
        ["cortl"]="어뢰 발사기",
        ["cortoast"]="위장 곡사포",
        ["cortorch"]="화염 전차",
        ["cortrem"]="중자주포",
        ["cortron"]="전술핵 발사대",
        ["coruwadves"]="에너지 저장소",
        ["coruwadvms"]="금속 저장소",
        ["coruwageo"]="지열 발전소",
        ["coruwes"]="에너지 저장소",
        ["coruwfus"]="해상 핵융합로",
        ["coruwgeo"]="지열 발전소",
        ["coruwmme"]="수중 채굴기",
        ["coruwmmm"]="해상 변환기",
        ["coruwms"]="금속 저장소",
        ["corvac"]="야전 공병",
        ["corvacct"]="건설 포탑",
        ["corvalk"]="경수송기",
        ["corvamp"]="스텔스 전투기",
        ["corveng"]="전투기",
        ["corves"]="초중전차",
        ["corvipe"]="매복 포대",
        ["corvoyr"]="레이더 봇",
        ["corvp"]="차량 공장",
        ["corvrad"]="레이더 차량",
        ["corvroc"]="로켓 발사차",
        ["corwin"]="풍력 발전기",
        ["corwint2"]="풍력 발전기",
        ["corwolv"]="경자주포",
        ["cosmeticitem"]="장식품",
        ["critter_ant"]="야생 동물",
        ["critter_crab"]="야생 동물",
        ["critter_duck"]="야생 동물",
        ["critter_goldfish"]="야생 동물",
        ["critter_gull"]="야생 동물",
        ["critter_penguin"]="야생 동물",
        ["critter_penguinbro"]="야생 동물",
        ["critter_penguinking"]="야생 동물",
        ["dbg_sphere"]="시험용 유닛",
        ["dbg_sphere_fullmetal"]="시험용 유닛",
        ["dice"]="소품",
        ["freefusion"]="핵융합로",
        ["leegmech"]="장갑 돌격 메크",
        ["legaabot"]="대공 봇",
        ["legaap"]="고급 항공 공장",
        ["legabm"]="핵 요격 시설",
        ["legaca"]="고급 건설기",
        ["legaceb"]="험지 전투 공병",
        ["legack"]="고급 건설 봇",
        ["legacluster"]="매복 집속포",
        ["legacv"]="고급 건설 차량",
        ["legadvaabot"]="중무장 대공 봇",
        ["legadveconv"]="고급 변환기",
        ["legadveconvt3"]="초대형 변환기",
        ["legadvestore"]="에너지 저장소",
        ["legadvshipyard"]="고급 조선소",
        ["legadvsol"]="태양광 발전기",
        ["legafcv"]="경건설 차량",
        ["legafigdef"]="방공 전투기",
        ["legafus"]="고급 핵융합로",
        ["legafust3"]="초대형 핵융합로",
        ["legageo"]="지열 발전소",
        ["legah"]="대공 호버",
        ["legaheattank"]="열선 중전차",
        ["legajam"]="장거리 교란탑",
        ["legajamk"]="교란 봇",
        ["legalab"]="고급 봇 공장",
        ["legamcluster"]="집속 자주포",
        ["legamph"]="수륙양용 봇",
        ["legamphlab"]="수륙양용 공장",
        ["legamphtank"]="수륙양용 경전차",
        ["legamstor"]="금속 저장소",
        ["leganavalaaturret"]="해상 대공포",
        ["leganavaladvgeo"]="지열 발전소",
        ["leganavaldefturret"]="해상 대함 포대",
        ["leganavaleconv"]="해상 변환기",
        ["leganavalfusion"]="해상 핵융합로",
        ["leganavalmex"]="수중 채굴기",
        ["leganavalpinpointer"]="해상 조준기",
        ["leganavalsonarstation"]="장거리 소나",
        ["leganavaltorpturret"]="중어뢰 발사기",
        ["leganavyaaship"]="방공함",
        ["leganavyantinukecarrier"]="핵 요격 지원함",
        ["leganavyantiswarm"]="진압함",
        ["leganavyartyship"]="장거리 포격함",
        ["leganavybattleship"]="수륙양용 전함",
        ["leganavybattlesub"]="고속 잠수함",
        ["leganavyconsub"]="건설 잠수함",
        ["leganavycruiser"]="순양함",
        ["leganavyengineer"]="해상 공병",
        ["leganavyflagship"]="기함",
        ["leganavyheavysub"]="장거리 잠수함",
        ["leganavymissileship"]="미사일 순양함",
        ["leganavyradjamship"]="교란함",
        ["legap"]="드론 공장",
        ["legapollyon"]="화력 지원 차량",
        ["legapopupdef"]="매복 복합 포탑",
        ["legapt3"]="실험기 공장",
        ["legarad"]="장거리 레이더",
        ["legaradk"]="레이더 봇",
        ["legaskirmtank"]="견제 전차",
        ["legaspy"]="첩보 봇",
        ["legassistdrone"]="지원 드론",
        ["legassistdrone_land"]="지원 차량",
        ["legatorpbomber"]="어뢰 폭격기",
        ["legatrans"]="대형 수송기",
        ["legavantinuke"]="핵 요격 차량",
        ["legavjam"]="교란 차량",
        ["legavp"]="고급 차량 공장",
        ["legavrad"]="레이더 차량",
        ["legavroc"]="로켓 발사차",
        ["legbal"]="로켓 봇",
        ["legbar"]="네이팜 자주포",
        ["legbart"]="네이팜 봇",
        ["legbastion"]="에너지 포탑",
        ["legbombard"]="유탄 포탑",
        ["legbunk"]="고속 돌격 메크",
        ["legca"]="건설기",
        ["legcar"]="산탄 호버 전차",
        ["legcen"]="고속 돌격 봇",
        ["legch"]="건설 호버",
        ["legcib"]="주노 폭격기",
        ["legck"]="건설 봇",
        ["legcluster"]="집속 포대",
        ["legcom"]="사령관",
        ["legcomecon"]="경제형 사령관",
        ["legcomlvl10"]="진화 사령관",
        ["legcomlvl2"]="진화 사령관",
        ["legcomlvl3"]="진화 사령관",
        ["legcomlvl4"]="진화 사령관",
        ["legcomlvl5"]="진화 사령관",
        ["legcomlvl6"]="진화 사령관",
        ["legcomlvl7"]="진화 사령관",
        ["legcomlvl8"]="진화 사령관",
        ["legcomlvl9"]="진화 사령관",
        ["legcomoff"]="공격형 사령관",
        ["legcomt2com"]="중무장 사령관",
        ["legcomt2def"]="방어형 사령관",
        ["legcomt2off"]="공격형 사령관",
        ["legctl"]="해안 어뢰포",
        ["legcv"]="건설 차량",
        ["legdecom"]="미끼 사령관",
        ["legdeflector"]="플라스마 방어막",
        ["legdrag"]="방벽",
        ["legdrone"]="공격 드론",
        ["legdtf"]="위장 화염 포탑",
        ["legdtl"]="위장 전격 포탑",
        ["legdtm"]="위장 로켓 포탑",
        ["legdtr"]="위장 진압 포탑",
        ["legeallterrainmech"]="드론 운용 메크",
        ["legeconv"]="에너지 변환기",
        ["legeheatraymech"]="열선 메크",
        ["legeheatraymech_old"]="열선 메크",
        ["legehovertank"]="중호버 전차",
        ["legelrpcmech"]="공성 메크",
        ["legerailtank"]="레일건 전차",
        ["legeshotgunmech"]="산탄 돌격 메크",
        ["legestor"]="에너지 저장소",
        ["legeyes"]="감시 카메라",
        ["legfdrag"]="해상 방벽",
        ["legfeconv"]="해상 변환기",
        ["legfhive"]="해상 드론 기지",
        ["legfhp"]="해상 호버 공장",
        ["legfig"]="전투 드론",
        ["legflak"]="대공포",
        ["legfloat"]="가변형 전차",
        ["legfmg"]="해상 개틀링포",
        ["legfort"]="공중 요새",
        ["legforti"]="강화 방벽",
        ["legfortt4"]="공중 요새",
        ["legfrad"]="해상 조기경보소",
        ["legfrl"]="해상 대공탑",
        ["legfus"]="핵융합로",
        ["leggant"]="실험형 공장",
        ["leggantuw"]="수중 실험 공장",
        ["leggat"]="장갑 돌격전차",
        ["leggatet3"]="강화 방어막",
        ["leggeo"]="지열 발전소",
        ["leggob"]="견제 봇",
        ["leggobt3"]="견제 봇",
        ["leghades"]="고속 돌격전차",
        ["legheavydrone"]="방어 드론",
        ["legheavydronesmall"]="방어 드론",
        ["leghelios"]="견제 전차",
        ["leghive"]="드론 기지",
        ["leghp"]="호버 공장",
        ["leghrk"]="로켓 봇",
        ["leginc"]="열선 봇",
        ["leginf"]="네이팜 자주포",
        ["leginfestor"]="돌격 거미 봇",
        ["legionnaire"]="방공 전투기",
        ["legjam"]="레이더 교란탑",
        ["legjav"]="수륙양용 메크",
        ["legjuno"]="주노 발사기",
        ["legkam"]="자폭기",
        ["legkark"]="보병 봇",
        ["legkeres"]="중돌격전차",
        ["leglab"]="봇 공장",
        ["leglht"]="열선 포탑",
        ["leglob"]="플라스마 봇",
        ["leglraa"]="대공 레일건",
        ["leglrpc"]="장거리 집속포",
        ["leglts"]="경수송기",
        ["leglupara"]="장갑 대공포",
        ["legmed"]="로켓 중전차",
        ["legmex"]="금속 채굴기",
        ["legmext15"]="과충전 채굴기",
        ["legmg"]="개틀링 포탑",
        ["legmh"]="로켓 호버",
        ["legmine1"]="소형 지뢰",
        ["legmine2"]="중형 지뢰",
        ["legmine3"]="대형 지뢰",
        ["legmineb"]="지뢰 살포기",
        ["legministarfall"]="플라스마 포대",
        ["legmlv"]="지뢰 매설차",
        ["legmoho"]="고급 채굴기",
        ["legmohobp"]="건설형 채굴기",
        ["legmohobpct"]="건설 포탑",
        ["legmohocon"]="건설형 채굴기",
        ["legmohoconct"]="건설 포탑",
        ["legmohoconin"]="채굴기 부품",
        ["legmos"]="로켓 건십",
        ["legmost3"]="로켓 건십",
        ["legmrv"]="고속 기습 차량",
        ["legmstor"]="금속 저장소",
        ["legnanotc"]="건설 포탑",
        ["legnanotcbase"]="건설 포탑",
        ["legnanotcplat"]="해상 건설 포탑",
        ["legnanotct2"]="고급 건설 포탑",
        ["legnanotct2plat"]="해상 건설 포탑",
        ["legnap"]="네이팜 폭격기",
        ["legnavaldefturret"]="대함 로켓 포대",
        ["legnavyaaship"]="방공함",
        ["legnavyartyship"]="포격함",
        ["legnavyconship"]="건설선",
        ["legnavydestro"]="구축함",
        ["legnavyfrigate"]="호위함",
        ["legnavyrezsub"]="복구 잠수함",
        ["legnavyscout"]="경초계함",
        ["legnavysub"]="잠수함",
        ["legner"]="호버 전차",
        ["legotter"]="수륙양용 건설차",
        ["legpede"]="중돌격 메크",
        ["legperdition"]="네이팜 포대",
        ["legphoenix"]="열선 폭격기",
        ["legrad"]="레이더탑",
        ["legrail"]="레일건 차량",
        ["legrampart"]="지열 방어 기지",
        ["legrezbot"]="복구 봇",
        ["legrhapsis"]="대공 포대",
        ["legrl"]="경대공탑",
        ["legrwall"]="레일건 방벽",
        ["legscout"]="정찰 차량",
        ["legsd"]="진동 탐지기",
        ["legsh"]="기습 호버",
        ["legshot"]="장갑 진압 봇",
        ["legsilo"]="핵미사일 사일로",
        ["legsnapper"]="수륙양용 폭탄",
        ["legsolar"]="태양광 발전기",
        ["legspbomber"]="수상 폭격기",
        ["legspcarrier"]="공중 드론 모함",
        ["legspcon"]="건설 수상기",
        ["legspfighter"]="수상 전투기",
        ["legsplab"]="수상기 기지",
        ["legspradarsonarplane"]="수상 조기경보기",
        ["legspsurfacegunship"]="수상 건십",
        ["legsptorpgunship"]="어뢰 건십",
        ["legsrail"]="레일건 봇",
        ["legsrailt4"]="레일건 봇",
        ["legstarfall"]="장거리 속사포",
        ["legstr"]="고속 기습 봇",
        ["legstronghold"]="무장 수송기",
        ["legsy"]="조선소",
        ["legtarg"]="정밀 조준기",
        ["legtide"]="조력 발전기",
        ["legtl"]="어뢰 발사기",
        ["leguwestore"]="에너지 저장소",
        ["leguwgeo"]="지열 발전소",
        ["leguwmstore"]="금속 저장소",
        ["legvcarry"]="드론 운용차",
        ["legvenator"]="요격기",
        ["legvflak"]="대공 차량",
        ["legvision"]="시야 확보 장치",
        ["legvp"]="차량 공장",
        ["legwhisper"]="조기경보기",
        ["legwin"]="풍력 발전기",
        ["legwint2"]="풍력 발전기",
        ["lootboxbronze"]="자원 상자",
        ["lootboxgold"]="자원 상자",
        ["lootboxnano_t1"]="이동식 공장",
        ["lootboxnano_t2"]="이동식 공장",
        ["lootboxnano_t3"]="이동식 공장",
        ["lootboxnano_t4"]="이동식 공장",
        ["lootboxplatinum"]="자원 상자",
        ["lootboxsilver"]="자원 상자",
        ["lootdroppod_gold"]="보급 투하정",
        ["lootdroppod_printer"]="보급 투하정",
        ["meteor"]="운석",
        ["mission_command_tower"]="임무 지휘탑",
        ["nuketest"]="핵실험 장치",
        ["nuketestcor"]="핵실험 장치",
        ["nuketestcororg"]="핵실험 장치",
        ["nuketestorg"]="핵실험 장치",
        ["pbr_cube"]="시험용 유닛",
        ["random"]="무작위 선택",
        ["raptor_6legged_l"]="험지 군집 랩터",
        ["raptor_air_bomber_acid_t2_v1"]="산성 폭격 랩터",
        ["raptor_air_bomber_basic_t1_v1"]="폭격 랩터",
        ["raptor_air_bomber_basic_t2_v1"]="폭격 랩터",
        ["raptor_air_bomber_basic_t2_v2"]="폭격 랩터",
        ["raptor_air_bomber_basic_t4_v1"]="폭격 랩터",
        ["raptor_air_bomber_basic_t4_v2"]="폭격 랩터",
        ["raptor_air_bomber_brood_t4_v2"]="유생 폭격 랩터",
        ["raptor_air_bomber_brood_t4_v3"]="유생 폭격 랩터",
        ["raptor_air_bomber_brood_t4_v4"]="유생 폭격 랩터",
        ["raptor_air_bomber_emp_t2_v1"]="마비 폭격 랩터",
        ["raptor_air_fighter_basic_t1_v1"]="공중 전투 랩터",
        ["raptor_air_fighter_basic_t2_v1"]="공중 전투 랩터",
        ["raptor_air_fighter_basic_t2_v2"]="공중 전투 랩터",
        ["raptor_air_fighter_basic_t2_v3"]="공중 전투 랩터",
        ["raptor_air_fighter_basic_t2_v4"]="공중 전투 랩터",
        ["raptor_air_fighter_basic_t4_v1"]="공중 전투 랩터",
        ["raptor_air_gunship_acid_t2_v1"]="산성 비행 랩터",
        ["raptor_air_gunship_antiair_t2_v1"]="대공 비행 랩터",
        ["raptor_air_gunship_basic_t2_v1"]="가시 비행 랩터",
        ["raptor_air_gunship_emp_t2_v1"]="마비 비행 랩터",
        ["raptor_air_gunship_fire_t2_v1"]="화염 비행 랩터",
        ["raptor_air_kamikaze_basic_t2_v1"]="비행 자폭 랩터",
        ["raptor_air_scout_basic_t2_v1"]="정찰 랩터",
        ["raptor_air_scout_basic_t3_v1"]="정찰 랩터",
        ["raptor_air_scout_basic_t4_v1"]="정찰 랩터",
        ["raptor_allterrain_arty_acid_t2_v1"]="산성 포격 랩터",
        ["raptor_allterrain_arty_acid_t4_v1"]="산성 포격 랩터",
        ["raptor_allterrain_arty_basic_t2_v1"]="포격 랩터",
        ["raptor_allterrain_arty_basic_t4_v1"]="포격 랩터",
        ["raptor_allterrain_arty_brood_t2_v1"]="유생 포격 랩터",
        ["raptor_allterrain_arty_brood_t4_v1"]="유생 포격 랩터",
        ["raptor_allterrain_arty_emp_t2_v1"]="마비 포격 랩터",
        ["raptor_allterrain_arty_emp_t4_v1"]="마비 포격 랩터",
        ["raptor_allterrain_assault_acid_t2_v1"]="산성 돌격 랩터",
        ["raptor_allterrain_assault_basic_t2_v1"]="돌격 랩터",
        ["raptor_allterrain_assault_basic_t2_v2"]="돌격 랩터",
        ["raptor_allterrain_assault_basic_t2_v3"]="돌격 랩터",
        ["raptor_allterrain_assault_basic_t4_v1"]="돌격 랩터",
        ["raptor_allterrain_assault_basic_t4_v2"]="돌격 랩터",
        ["raptor_allterrain_assault_emp_t2_v1"]="마비 돌격 랩터",
        ["raptor_allterrain_swarmer_acid_t2_v1"]="산성 군집 랩터",
        ["raptor_allterrain_swarmer_basic_t2_v1"]="군집 랩터",
        ["raptor_allterrain_swarmer_basic_t3_v1"]="군집 랩터",
        ["raptor_allterrain_swarmer_basic_t4_v1"]="군집 랩터",
        ["raptor_allterrain_swarmer_emp_t2_v1"]="마비 군집 랩터",
        ["raptor_allterrain_swarmer_fire_t2_v1"]="화염 랩터",
        ["raptor_antinuke"]="핵 요격 시설",
        ["raptor_hive"]="랩터 둥지",
        ["raptor_land_assault_acid_t2_v1"]="산성 돌격 랩터",
        ["raptor_land_assault_basic_t2_v1"]="돌격 랩터",
        ["raptor_land_assault_basic_t2_v2"]="돌격 랩터",
        ["raptor_land_assault_basic_t2_v3"]="돌격 랩터",
        ["raptor_land_assault_basic_t4_v1"]="돌격 랩터",
        ["raptor_land_assault_basic_t4_v2"]="돌격 랩터",
        ["raptor_land_assault_emp_t2_v1"]="마비 돌격 랩터",
        ["raptor_land_assault_spectre_t2_v1"]="은폐 돌격 랩터",
        ["raptor_land_assault_spectre_t4_v1"]="은폐 돌격 랩터",
        ["raptor_land_kamikaze_basic_t2_v1"]="자폭 랩터",
        ["raptor_land_kamikaze_basic_t4_v1"]="자폭 랩터",
        ["raptor_land_kamikaze_emp_t2_v1"]="마비 자폭 랩터",
        ["raptor_land_kamikaze_emp_t4_v1"]="마비 자폭 랩터",
        ["raptor_land_spiker_basic_t2_v1"]="저격 랩터",
        ["raptor_land_spiker_basic_t4_v1"]="저격 랩터",
        ["raptor_land_spiker_spectre_t4_v1"]="은폐 저격 랩터",
        ["raptor_land_swarmer_acids_t2_v1"]="산성 군집 랩터",
        ["raptor_land_swarmer_basic_t1_v1"]="군집 랩터",
        ["raptor_land_swarmer_basic_t2_v1"]="군집 랩터",
        ["raptor_land_swarmer_basic_t2_v2"]="군집 랩터",
        ["raptor_land_swarmer_basic_t2_v3"]="군집 랩터",
        ["raptor_land_swarmer_basic_t2_v4"]="군집 랩터",
        ["raptor_land_swarmer_basic_t3_v1"]="군집 랩터",
        ["raptor_land_swarmer_basic_t3_v2"]="군집 랩터",
        ["raptor_land_swarmer_basic_t3_v3"]="군집 랩터",
        ["raptor_land_swarmer_basic_t4_v1"]="군집 랩터",
        ["raptor_land_swarmer_basic_t4_v2"]="군집 랩터",
        ["raptor_land_swarmer_brood_t2_v1"]="랩터 유생",
        ["raptor_land_swarmer_brood_t3_v1"]="랩터 유생",
        ["raptor_land_swarmer_brood_t4_v1"]="랩터 유생",
        ["raptor_land_swarmer_emp_t2_v1"]="마비 군집 랩터",
        ["raptor_land_swarmer_fire_t2_v1"]="화염 랩터",
        ["raptor_land_swarmer_fire_t4_v1"]="화염 랩터",
        ["raptor_land_swarmer_heal_t1_v1"]="치유 랩터",
        ["raptor_land_swarmer_heal_t2_v1"]="치유 랩터",
        ["raptor_land_swarmer_heal_t3_v1"]="치유 랩터",
        ["raptor_land_swarmer_heal_t4_v1"]="치유 랩터",
        ["raptor_land_swarmer_spectre_t3_v1"]="은폐 군집 랩터",
        ["raptor_land_swarmer_spectre_t4_v1"]="은폐 군집 랩터",
        ["raptor_matriarch_acid"]="랩터 우두머리",
        ["raptor_matriarch_basic"]="랩터 우두머리",
        ["raptor_matriarch_electric"]="랩터 우두머리",
        ["raptor_matriarch_fire"]="랩터 우두머리",
        ["raptor_matriarch_healer"]="랩터 우두머리",
        ["raptor_matriarch_spectre"]="랩터 우두머리",
        ["raptor_queen_easy"]="랩터 여왕",
        ["raptor_queen_epic"]="랩터 여왕",
        ["raptor_queen_hard"]="랩터 여왕",
        ["raptor_queen_normal"]="랩터 여왕",
        ["raptor_queen_veryeasy"]="랩터 여왕",
        ["raptor_queen_veryhard"]="랩터 여왕",
        ["raptor_turret_acid_t2_v1"]="산성 촉수",
        ["raptor_turret_acid_t3_v1"]="산성 촉수",
        ["raptor_turret_acid_t4_v1"]="산성 촉수",
        ["raptor_turret_acid_t4_v2"]="산성 촉수",
        ["raptor_turret_antiair_t2_v1"]="대공 촉수",
        ["raptor_turret_antiair_t3_v1"]="대공 촉수",
        ["raptor_turret_antiair_t4_v1"]="대공 촉수",
        ["raptor_turret_antinuke_t2_v1"]="핵 요격 촉수",
        ["raptor_turret_antinuke_t3_v1"]="핵 요격 촉수",
        ["raptor_turret_basic_t2_v1"]="방어 촉수",
        ["raptor_turret_basic_t3_v1"]="방어 촉수",
        ["raptor_turret_basic_t4_v1"]="공성 촉수",
        ["raptor_turret_basic_t4_v2"]="공성 촉수",
        ["raptor_turret_brood_t2_v1"]="유생 발사 촉수",
        ["raptor_turret_brood_t3_v1"]="유생 발사 촉수",
        ["raptor_turret_brood_t4_v1"]="유생 발사 촉수",
        ["raptor_turret_brood_t4_v2"]="유생 발사 촉수",
        ["raptor_turret_burrow_t2_v1"]="방어 촉수",
        ["raptor_turret_emp_t2_v1"]="마비 촉수",
        ["raptor_turret_emp_t3_v1"]="마비 촉수",
        ["raptor_turret_emp_t4_v1"]="마비 촉수",
        ["raptor_turret_emp_t4_v2"]="마비 촉수",
        ["raptor_turret_meteor_t4_v1"]="핵 포격 촉수",
        ["raptor_worm_green"]="산성 촉수",
        ["raptorartillery"]="포격 랩터",
        ["raptorbasic"]="군집 랩터",
        ["raptorc2"]="화염 랩터",
        ["raptorh1b"]="청소 랩터",
        ["raptorh5"]="랩터 사령관",
        ["raptormasterhive"]="중앙 둥지",
        ["raptors3"]="비행 랩터",
        ["resourcecheat"]="자원 생성기",
        ["scavbeacon_t1"]="순간이동 신호기",
        ["scavbeacon_t2"]="순간이동 신호기",
        ["scavbeacon_t3"]="순간이동 신호기",
        ["scavbeacon_t4"]="순간이동 신호기",
        ["scavdtf"]="위장 화염 포탑",
        ["scavdtl"]="위장 전격 포탑",
        ["scavempspawner"]="EMP 발사대",
        ["scavengerbossv4"]="스캐빈저 보스",
        ["scavengerbossv5"]="스캐빈저 보스",
        ["scavengerdroppod"]="병력 투하정",
        ["scavengerdroppodfriendly"]="병력 투하정",
        ["scavmist"]="나노 입자 구름",
        ["scavmistxl"]="나노 입자 구름",
        ["scavmistxxl"]="나노 입자 구름",
        ["scavsafeareabeacon"]="독가스 발생기",
        ["scavtacnukespawner"]="전술핵 투하기",
        ["scavwraith"]="감염 구름",
        ["vision_grant"]="시야 확보 장치",
        ["volcano_projectile_unit"]="화산 분출물",
        ["xmasball"]="장식품",
        ["xmasball1_1"]="장식품",
        ["xmasball1_2"]="장식품",
        ["xmasball1_3"]="장식품",
        ["xmasball1_4"]="장식품",
        ["xmasball1_5"]="장식품",
        ["xmasball1_6"]="장식품",
        ["xmasball2"]="장식품",
        ["xmasball2_1"]="장식품",
        ["xmasball2_2"]="장식품",
        ["xmasball2_3"]="장식품",
        ["xmasball2_4"]="장식품",
        ["xmasball2_5"]="장식품",
        ["xmasball2_6"]="장식품",
    }
    function unitType(d, fallback)
        local p=d.customParams or {}
        local n=d.name or ""
        local proxy=p.i18nfromunit or ""
        local label=classes[n] or classes[proxy] or classes[(n:gsub("_scav$",""))]
        if not label then return fallback end
        return label
    end
end
local function snapshot(defID,id,mode,blocked)
    local d=UnitDefs[defID]
    if not d then return end
    local p=d.customParams or {}
    local theme,kind,symbol=classify(d,p)
    local name=d.translatedHumanName or d.humanName or d.name
    local desc=(d.translatedTooltip or d.tooltip or ""):gsub("\255...",""):gsub("[\1-\31]"," ")
    local specific=unitType(d,kind)
    -- When name and class coincide, show the complementary broad category.
    if name==specific then
        if d.isFactory then
            kind=({["차량 공장"]="차량 생산",["봇 공장"]="봇 생산",["항공기 공장"]="항공기 생산",["조선소"]="함선 건조"})[specific] or kind
        end
    else
        kind=specific
    end
    if desc=="" then desc=kind end
    local tier=num(p.techlevel)
    if tier>1 then kind=kind.."  T"..number(tier) end
    local hp,mhp,progress
    local m,u,e,v,cap,t,bp,basis
    if id then
        local par,capture
        hp,mhp,par,capture,progress=S.GetUnitHealth(id)
        if not hp or hp<=0 or not mhp or mhp<=0 then return end
        m,u,e,v=liveRates(id)
    else
        mhp=d.health
        m,u,e,v,cap=baseRates(d,p)
        if mode=="plan" and not blocked then t,bp,basis=workEstimate(defID,d) end
    end
    local status = blocked and "생산 제한" or id and "실시간" or (mode=="start" and "시작 배치" or "미리보기")
    local gauge,tag,htext=1,"최대 체력",price(mhp)
    if hp then
        gauge,tag,htext=min(1,hp/mhp),"체력",number(round(hp)).." / "..number(round(mhp))
        if progress and progress<1 then
            gauge,tag,htext=max(0,progress),"완성도",floor(progress*100).."%"
            status="건설 중"
        end
    end
    local total=theme==building and "총 건설비" or "총 제작비"
    if theme==commander and mode~="plan" then total="기준 가치" end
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
        headers[3],headers[4],headers[5]="생산/초","소모/초","순증감/초"
    else
        if t then headers[3]=theme==building and "건설비/초" or "제작비/초" end
        headers[#headers+1]=cap and "최대 생산/초" or "기본 생산/초"
        headers[#headers+1]=cap and "최대 소모/초" or "유지비/초"
    end
    return {defID=defID,id=id,mode=mode,work=t,power=bp,basis=basis,hp=hp,maxHP=mhp,progress=progress,
        income={m,e},expense={u,v},cap=cap,name=name,desc=desc,theme=theme,kind=kind,symbol=symbol,
        tag=tag,htext=htext,gauge=gauge,headers=headers,live=id~=nil,
        rows={cells(d.metalCost,m,u),cells(d.energyCost,e,v)},footer=stats(d,p,t,bp)}
end

-- Coordinates are in a 540 x 200 reference rectangle, top left origin.
-- Flat geometry, optional BAR pictures, then the two shared font batches.
local canvasH=200
local vertex,paint=gl.Vertex,gl.Color
local fillAlpha=1
local function tint(c) paint(c[1],c[2],c[3],fillAlpha) end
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
    if kind=="power" then bolt(24,19,1.23,c)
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
    local hColor=(data.tag=="완성도" and aqua) or (hp<0.28 and coral) or (hp<0.55 and gold) or (data.live and mint or muted)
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
local function fitText(font,txt,size,width)
    txt=tostring(txt)
    size=size*textScale
    local extent=font:GetTextWidth(txt)
    if extent*size>width then
        -- Preserve every digit for large prices and fractional rates. Leave
        -- a small tolerance for rounding after fitting the text exactly.
        local numeric=txt:find("^%d") or txt:find("−",1,true) or txt:find("^%+%d")
        size=max(size*(numeric and 0.6 or 0.80),width/extent)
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
    ["dual experimental thermal ordnance generators"]="실험형 쌍열 열선포",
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
    ["experimental thermal ordnance generators"]="실험형 열선포",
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
    ["long range bot cannon"]="장거리 봇 발사포",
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
local armorNames={
    default="일반",standard="표준",commanders="사령관",scavboss="스캐빈저 보스",
    indestructable="파괴 불가",crawlingbombs="자폭 봇",mines="지뢰",nanos="건설 포탑",
    vtol="항공기",shields="방어막",lboats="소형 함선",hvyboats="대형 함선",subs="잠수함",
    raptor="랩터",raptorqueen="랩터 여왕"
}
local weaponClasses={
    Cannon="대포",BeamLaser="빔 레이저",LaserCannon="레이저포",MissileLauncher="미사일 발사기",
    StarburstLauncher="수직 발사기",TorpedoLauncher="어뢰 발사기",AircraftBomb="항공 폭탄",
    DGun="분해포 (디건)",Flame="화염방사기",LightningCannon="전격포",EmgCannon="펄스포",
    Melee="근접 공격",Shield="방어막",Rifle="소총"
}
local armors=Game.armorTypes or {}
local function armorName(key) return armorNames[key] or "기타" end
local function weaponName(w)
    local raw=(w.description or ""):lower():gsub("^%s+",""):gsub("%s+$","")
    return weaponNames[raw] or weaponClasses[w.type] or "특수 무기"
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
                e.air=air>base
                local ref=max(base,air)
                if (w.name or ""):find("disintegrator",1,true) or (w.description or ""):lower()=="disintegrator" then
                    e.special="분해 공격"
                elseif w.type=="Shield" then
                    e.special="방어막"
                    e.range=w.shieldRadius
                    e.metal,e.energy=0,0
                elseif positive(w.interceptor)>0 then
                    e.special="미사일 요격"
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
                    if w.paralyzer then e.effect="마비" end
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
                    e.special="특수 효과"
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
local function word(c,s,x,y,size,width,shade,bold,right)
    local a=c.words[bold and 2 or 1]
    a[#a+1]={s,x,y,size,width,shade or ink,right and "r" or "n"}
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
    fillAlpha=c.floating and (1-(cfg.opacity-1)*.1) or 1
    gl.BeginEnd(GL.TRIANGLES,drawSheet,c,hot)
    fillAlpha=1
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
                    item.text,item.size=fitText(ft,item[1],item[4],item[5])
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
        if left:find("%.$") or left:find("합니다$") then cost=cost-42 end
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
    word(c,data.name,70,18,22,275,ink,true)
    word(c,"설정",481,180,15.5,42,fg,true)
    local k=min(147,strong:GetTextWidth(data.kind)*15*fs)
    word(c,data.kind,70,46,15,147,fg,true)
    word(c,data.headers[1],29,77,14,63,fg,true)
    word(c,"금속",46,105,16,46,steel,true)
    word(c,"에너지",46,138,16,46,gold,true)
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
    local val={price(a.metalCost),price(a.energyCost),d.work and number(d.work).."초" or price(a.buildTime)}
    local titles={"금속","에너지",d.work and "예상 시간" or "필요 작업량"}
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
    local c=sheet(pic and 424 or 370,data.theme)
    local tintColor=data.theme[1]
    local status=restricted and "생산 제한" or data.kind
    local sw=min(148,strong:GetTextWidth(status)*14+20)
    local tx,ty=pic and 69 or 15,pic and 34 or 25
    if pic then icons.badge(c,data) end
    box(c,restricted and row2 or data.theme[2],c.w-sw-14,ty-13,sw,26)
    word(c,status,c.w-sw-4,ty,14,sw-14,restricted and coral or tintColor,true)
    word(c,data.name,tx,ty,21,c.w-sw-tx-23,ink,true)
    local y=pic and 74 or 51
    local lines=wordWrap(simpleRole(data),c.w-32,15.5)
    for i=1,min(#lines,3) do
        local t=lines[i]
        if i==3 and #lines>3 then t=t.."…" end
        word(c,t,16,y,15.5,c.w-32,dim)
        y=y+20
    end
    local caption=data.theme==commander and "기준 가치" or data.headers[2]
    box(c,line,14,y+1,c.w-28,1)
    word(c,caption,16,y+17,14,95,tintColor,true)
    local note=restricted and "현재 생산할 수 없습니다" or data.work and "건설력 "..number(data.power).." 기준 · 자원 부족 시 지연" or
        (data.live and data.headers[1] or "기본 제원")
    word(c,note,c.w-16,y+17,13.5,c.w-125,muted,false,true)
    y=values(c,y+32,data,true)+18
    if data.work and not restricted then
        y=rateLine(c,y,data.theme==building and "건설 소모/초" or "제작 소모/초",num(d.metalCost)/data.work,num(d.energyCost)/data.work,-1)
    elseif data.progress and data.progress<1 then
        y=rateLine(c,y,"남은 비용",num(d.metalCost)*(1-data.progress),num(d.energyCost)*(1-data.progress),-1)
    end
    local m,e=data.income[1],data.income[2]
    local u,v=data.expense[1],data.expense[2]
    if data.live or (m and m~=0) or (e and e~=0) then
        y=rateLine(c,y,data.live and "현재 생산/초" or (data.cap and "최대 생산/초" or "기본 생산/초"),m,e,1)
    end
    if data.live or positive(u)+positive(v)>0 then
        y=rateLine(c,y,data.live and "현재 소모/초" or (data.cap and "최대 소모/초" or "유지비/초"),u,v,-1)
    end
    box(c,line,14,y-7,c.w-28,1)
    word(c,data.tag,16,y+10,14.5,62,dim)
    word(c,data.htext,191,y+10,15.5,114,mint,true,true)
    local stat=data.footer[1]
    if data.work then stat=data.footer[3] end
    if data.theme==commander and d.buildSpeed then stat={"건설력",number(d.buildSpeed),ink} end
    if stat then word(c,stat[1].."  "..stat[2],c.w-16,y+10,14.5,150,stat[3],false,true)
    elseif positive(d.maxWeaponRange)>16 then word(c,"사거리  "..number(d.maxWeaponRange),c.w-16,y+10,15,144,ink,false,true)
    elseif data.work then word(c,"필요 작업량  "..price(d.buildTime),c.w-16,y+10,14.5,144,dim,false,true) end
    if data.mode=="plan" and positive(d.extractsMetal)>0 then
        y=y+22
        word(c,"두 번 선택 후 드래그하면 여러 매장지에 건설합니다.",16,y+10,13.5,c.w-32,muted)
    end
    return finish(c,y+29)
end
local abilityFlags={
    {"canAssist","건설 지원"},{"canRepair","수리"},{"canReclaim","회수"},{"canResurrect","잔해 복구"},
    {"canCapture","노획"},{"canCloak","은폐"},{"stealth","스텔스"},{"canAttackWater","수중 공격"},
    {"canManualFire","수동 사격"},{"canStockpile","비축"},{"canParalyze","마비"},{"canKamikaze","자폭 공격"}
}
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
    add("최대 체력",data.maxHP)
    if d.isBuilder or d.isFactory or d.canAssist then add("건설력",d.buildSpeed) end
    add("이동 속도",d.speed)
    add("시야",los)
    add("레이더",sensor("radar",d.radarDistance))
    add("소나",sensor("sonar",d.sonarDistance))
    add("레이더 교란",sensor("radarJammer",d.radarDistanceJam))
    add("소나 교란",sensor("sonarJammer",d.sonarDistanceJam))
    if positive(d.seismicDistance)>0 then add("진동 탐지",sensor("seismic",d.seismicDistance)) end
    if more then
        if num(sky)>num(los) then add("대공 시야",sky) end
        if positive(d.speed)>0 then
            add("가속도",900*num(d.maxAcc))
            add("회전 속도",round(num(d.turnRate)*(Game.gameSpeed or 30)*180/32767),"°/초")
        end
        add("금속 저장",d.metalStorage)
        add("에너지 저장",d.energyStorage)
        if d.isBuilder then add("건설 거리",d.buildDistance) end
        if num(d.armoredMultiple)>0 and num(d.armoredMultiple)<1 then add("방어 시 경감",100*(1-d.armoredMultiple),"%") end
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
            if positive(seats)>0 then abilities[#abilities+1]="수송 "..number(seats).."칸" end
        elseif d.mass<751 and d.xsize<8 then abilities[#abilities+1]="경량 수송"
        elseif d.mass<100000 and d.xsize<10 then abilities[#abilities+1]="중량 수송" end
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
    if v.metal>0 then cost[#cost+1]="금속 "..number(v.metal) end
    if v.energy>0 then cost[#cost+1]="에너지 "..number(v.energy) end
    local subtitle={}
    if #cost>0 then subtitle[#subtitle+1]=(v.stock and "비축 1회  " or "발사 1회  ")..table.concat(cost,"  ·  ") end
    if v.stock then subtitle[#subtitle+1]="비축 시간 "..number(v.stock).."초" end
    if #v.mods>1 then subtitle[#subtitle+1]="피해 배율   "..table.concat(v.mods,"  ·  ") end
    local extra=wordWrap(table.concat(subtitle,"     /     "),c.w-66,14.5)
    local h=65+21*#extra
    local hue=v.special and gold or c.style[1]
    box(c,i%2==1 and row1 or row2,14,y,c.w-28,h)
    box(c,hue,14,y+8,2,17)
    word(c,fmt("%02d",i),26,y+18,14,23,hue,true)
    word(c,v.name..(v.count>1 and " ×"..v.count or ""),56,y+18,18,c.w-242,ink,true)
    if v.dps then
        word(c,v.effect and "초당 마비" or "초당 피해",c.w-114,y+18,14,67,dim,false,true)
        word(c,number(v.dps),c.w-28,y+18,19,79,mint,true,true)
    else word(c,v.special or "특수 무기",c.w-28,y+18,16,145,gold,true,true) end
    local fields={{v.special=="미사일 요격" and "요격 거리" or (v.special=="방어막" and "반경" or "사거리"),price(v.range)}}
    if positive(v.reload)>0 and v.special~="방어막" then fields[#fields+1]={"재장전",number(v.reload).."초"} end
    if v.burst then fields[#fields+1]={v.effect and "마비" or "일제 피해",price(v.burst)} end
    if positive(v.aoe)>0 and v.special~="방어막" then fields[#fields+1]={"범위",price(v.aoe)} end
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
    local defense=data.kind.."    ·    장갑  "..armorName(armors[d.armorType or 0] or "default")
    if pi and pi<1 then defense=defense..(pi==0 and "    ·    EMP 면역" or "    ·    EMP 저항 "..number(100*(1-pi)).."%") end
    icons.badge(c,data)
    word(c,data.name,71,24,23,c.w-218,ink,true)
    word(c,defense,71,48,15,c.w-100,c.style[1])
    word(c,data.headers[2].."  /  상세 제원",c.w-16,24,14,140,dim,false,true)
    local y=values(c,68,data,false)+22
    y=traits(c,y,data,d)
    box(c,line,16,y-4,c.w-32,1)
    local list=collectWeapons(d,data.id)
    local pages=max(1,math.ceil(#list/3))
    page=min(page,pages)
    if #list>0 then
        group(c,y+15,"무장  "..#list,"무기 1문 기준  ·  최대 직격 피해")
        y=y+35
        for i=(page-1)*3+1,min(#list,page*3) do y=weaponCard(c,y,list[i],i) end
    else
        local m,u,e,v,cap=baseRates(d,p)
        group(c,y+16,"자원 흐름",cap and "최대 가동 기준" or "기본 제원 기준")
        box(c,row1,14,y+33,c.w-28,60)
        y=rateLine(c,y+51,"생산/초",m,e,1)
        y=rateLine(c,y,"소모/초",u,v,-1)+9
        if data.progress and data.progress<1 then
            y=rateLine(c,y+8,"완공까지 필요",num(d.metalCost)*(1-data.progress),num(d.energyCost)*(1-data.progress),-1)
        end
    end
    c.pages=pages
    word(c,pages>1 and "하단 정보창 위에서 휠로 무기 전환" or "Alt를 누르면 기본 정보가 표시됩니다",18,y+15,14,353,muted)
    word(c,pages>1 and ("무장  "..page.." / "..pages) or "상세 정보",c.w-18,y+15,14,144,c.style[1],true,true)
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
    if data.tag=="완성도" then return aqua end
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
    local name=i==1 and "금속" or "에너지"
    if data.theme==commander and data.mode~="plan" then return name.." 가치" end
    return name.." 비용"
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
            append("남은 비용",num(d.metalCost)*(1-data.progress),num(d.energyCost)*(1-data.progress),0)
        end
        append("초당 생산",m,e,1)
        append("초당 소모",u,v,-1)
    elseif data.cap then
        if planning and data.work and not blocked then
            append("건설비/초",num(d.metalCost)/data.work,num(d.energyCost)/data.work,-1)
        end
        -- Both sides of conversion must fit after the build cost, even in the
        -- two-row compact panel. The signs distinguish metal gained from energy spent.
        append("최대 변환/초",m-u,e-v,1)
    elseif planning then
        if data.work and not blocked then
            append(data.theme==building and "건설비/초" or "제작비/초",num(d.metalCost)/data.work,num(d.energyCost)/data.work,-1)
        end
        append("유지비/초",u,v,-1)
        append("기본 생산/초",m,e,1)
    else
        append("초당 유지비",u,v,-1)
        if type(m)~="string" and type(e)~="string" and not data.desc:find("초당",1,true) then
            append("기본 생산/초",m,e,1)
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
                word(c,i==1 and "금속" or "에너지",x+26,y,sz-1,58,panelTone(i))
                word(c,val,right,y,sz,space,shade,true,true)
            end
        end
    end
end
local function shortTime(t)
    if t<0.1 then return "<0.1초" end
    return number(round(t*10)/10).."초"
end
local function quickTip(data,blocked)
    local d=UnitDefs[data.defID]
    local kind=blocked and "생산 제한" or data.kind
    local tagWidth=min(144,strong:GetTextWidth(kind)*15)
    -- Long Korean names share the line with a variable-width class and tier.
    -- Allow the card to grow at the minimum title size before abbreviating it.
    local titleWidth=strong:GetTextWidth(data.name)*20
    local c=sheet(min(444,max(376,math.ceil(98+tagWidth+titleWidth))),data.theme)
    icons.badge(c,data)
    word(c,data.name,71,24,25,c.w-98-tagWidth,ink,true)
    box(c,blocked and row2 or data.theme[2],c.w-26-tagWidth,10,tagWidth+16,27)
    word(c,kind,c.w-18,24,15,tagWidth+1,blocked and coral or data.theme[1],true,true)
    local lines=wordWrap(simpleRole(data),c.w-86,17.5)
    local y=51
    for i=1,min(3,#lines) do
        word(c,lines[i]..(i==3 and #lines>3 and "…" or ""),71,y,17.5,c.w-86,dim)
        y=y+22
    end
    if #lines==0 then y=73 end
    local estimated=data.work and not blocked
    local gauge=gaugeColor(data)
    local label=estimated and "예상 시간" or data.tag
    local value=estimated and shortTime(data.work) or data.htext
    if data.tag=="체력" then value=data.htext:match("^([^ ]+)") or data.htext end
    local a=(c.w-25)/3
    box(c,row1,12,y,c.w-24,72)
    for i=1,3 do
        local x=12+a*(i-1)
        local color=i==3 and (estimated and ink or gauge) or panelTone(i)
        if i>1 then box(c,line,x,y+11,1,50) end
        if i<3 then resourceSymbol(c,i,x+22,y+19,.88)
        else
            shape(c,(estimated or data.tag=="완성도") and clockIcon or cross,x+22,y+19,.88,color)
        end
        local title=i==3 and label or resourceLabel(data,i)
        local val=i==3 and value or data.rows[i][1][1]
        word(c,title,x+37,y+19,16,a-43,color,true)
        word(c,val,x+13,y+49,27.5,a-23,ink,true)
        if i==3 and data.live then meter(c,x+12,y+64,a-23,data) end
    end
    y=y+72
    if blocked then
        word(c,"현재 생산할 수 없습니다.",18,y+23,17,c.w-36,coral,true)
        y=y+33
    else
        local rows=data.mode=="plan" and cfg.forecast==1 and {} or summaryRows(data,d,false,false)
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
    word(c,data.name,72,23,24,246,ink,true)
    local status=blocked and "생산 제한" or data.kind
    if data.progress and data.progress<1 then status=status.."   ·   건설 중" end
    word(c,status,72,52,16.5,231,blocked and coral or hue,true)
    if data.work and not blocked then
        shape(c,clockIcon,359,32,1,hue)
        word(c,"예상 시간",373,32,17,71,dim)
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
        word(c,resourceLabel(data,i),x+43,92,18,90,panelTone(i),true)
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
    button(c,458,155,70,36,"설정","menu",nil,true)
    return finish(c,200)
end

local function quickDetails(data,page)
    local d=UnitDefs[data.defID]
    local p=d.customParams or {}
    local c=sheet(526,data.theme)
    local hue=data.theme[1]
    icons.badge(c,data)
    word(c,data.name,71,24,25,c.w-303,ink,true)
    word(c,simpleRole(data),71,50,16.5,c.w-90,dim)
    local armor=data.kind.." · "..armorName(armors[d.armorType or 0] or "default").." 장갑"
    word(c,armor,c.w-18,24,15,202,hue,true,true)
    local items={}
    local function add(title,n)
        if #items<3 and positive(n)>0 then items[#items+1]={title,number(n)} end
    end
    add("최대 체력",data.maxHP)
    if d.isBuilder or d.isFactory or d.canAssist then add("건설력",d.buildSpeed) end
    add("이동 속도",d.speed)
    add("레이더",d.radarDistance)
    add("금속 저장",d.metalStorage)
    add("에너지 저장",d.energyStorage)
    add("소나",d.sonarDistance)
    add("시야",d.sightDistance)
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
        word(c,"무장",20,y+14,16,220,dim,true)
        word(c,"사거리",c.w-148,y+14,16,76,dim,true,true)
        word(c,"최대 피해/초",c.w-21,y+14,16,107,dim,true,true)
        y=y+33
        for i=(page-1)*3+1,min(#list,page*3) do
            local v=list[i]
            local bullets={}
            if v.metal>0 then bullets[#bullets+1]="금속 "..price(v.metal) end
            if v.energy>0 then bullets[#bullets+1]="에너지 "..price(v.energy) end
            local notes={}
            if #bullets>0 then notes[1]=(v.stock and "비축 1회  " or "발당 ")..table.concat(bullets," · ") end
            if cfg.depth==2 and positive(v.reload)>0 and v.special~="방어막" then
                notes[#notes+1]="재장전 "..price(v.reload).."초"
            end
            local h=#notes>0 and 65 or 43
            box(c,(i%2==1 and row1 or row2),12,y,c.w-24,h-3)
            word(c,v.name..(v.count>1 and " × "..v.count or ""),21,y+20,18.5,264,ink,true)
            local specialRange=v.special=="방어막" and "반경 " or v.special=="미사일 요격" and "요격 " or ""
            word(c,specialRange..price(v.range),c.w-148,y+20,19,83,ink,false,true)
            local damage=v.dps and ((v.effect and "마비 " or "")..price(v.dps)) or v.special or "–"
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
            word(c,"기본 유지비 없음",20,y+16,17,c.w-40,dim)
            y=y+37
        end
    end
    box(c,line,13,y+7,c.w-26,1)
    word(c,"Shift를 누르면 전체 제원이 보입니다.",18,y+29,15,290,dim)
    if pages>1 then word(c,"휠로 무기 전환   "..page.." / "..pages,c.w-18,y+29,15,186,hue,true,true)
    elseif tonumber(p.paralyzemultiplier)==0 then word(c,"EMP 면역",c.w-18,y+29,15,186,hue,true,true) end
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
    fs=fs or 1
    local base=mode=="bar"
    local detailed=mode=="details"
    local h=base and 92 or (detailed and 100 or 112)
    local x=h+15
    local last=c.w-17
    local kind=data.kind:gsub(" 건물"," 시설"):gsub("^지휘$","지휘 유닛")
    local t=blocked and "생산 제한" or kind
    local caption,value=data.tag,data.htext
    local estimate=data.work and not blocked
    if estimate then
        caption="예상"
        value=shortTime(data.work)
    elseif detailed then
        caption="장갑"
        value=armorName(armors[UnitDefs[data.defID].armorType or 0] or "default")
    end
    box(c,c.plate,1,1,c.w-2,h-1)
    portrait(c,data,1,1,h-1)
    local a=last-min(114,strong:GetTextWidth(value)*16.5)
    local b=a-8-min(67,regular:GetTextWidth(caption)*14.5)
    -- A compact high-contrast tab stays clear of the health/time column.
    local available=max(1,b-x-(estimate and 26 or 10))
    local w=min(available,math.ceil(strong:GetTextWidth(t)*15*fs)+22)
    local accentColor=blocked and coral or data.theme[1]
    box(c,c.bg,x,7,w,25)
    box(c,accentColor,x,7,3,25)
    word(c,t,x+11,20,15,max(1,w-18),accentColor,true)
    if estimate then shape(c,clockIcon,b-14,19,.78,c.sub) end
    word(c,caption,b,20,14.5,a-b-6,c.sub)
    word(c,value,last,20,16.5,last-a+.3,c.title,true,true)
    if data.live and not detailed then
        local start=last-119
        box(c,cfg.tint==2 and c.bg or color("D3D7CE"),start,33,119,4)
        local hue=cfg.tint==2 and gaugeColor(data) or
            (data.tag=="완성도" and color("1F739C") or (data.gauge<.28 and color("C4391C") or color("158765")))
        box(c,hue,start,33,119*max(0,min(1,data.gauge)),4)
    end
    local desc=simpleRole(data)
    local nameY=base and 46 or 52
    if base and regular:GetTextWidth(desc)*17.5*fs*.8>last-x then
        local first,second=wrapRole(desc,last-x,16)
        word(c,data.name,x-1,42,23/fs,last-x+1-(data.live and 123 or 0),c.title,true)
        word(c,first,x,second and 64 or 73,16/fs,last-x,c.sub)
        if second then word(c,second,x,81,16/fs,last-x,c.sub) end
        return h
    end
    word(c,data.name,x-1,nameY,base and 26 or 27,last-x+1,c.title,true)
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
        word(c,resourceLabel(data,i),x+27,cy,base and 17.5 or 15.5,base and 90 or 72,panelTone(i),true)
        word(c,data.rows[i][1][1],endX,cy,base and 26 or 24,endX-x-(base and 125 or 103),bone,true,true)
        if bank then
            local d=UnitDefs[data.defID]
            local cost=positive(i==1 and d.metalCost or d.energyCost)
            local held=bank[i]
            box(c,c.rule,x,y+48,endX-x,4)
            box(c,panelTone(i),x,y+48,(endX-x)*(cost>0 and min(1,held/cost) or 1),4)
            word(c,"보유",x,y+69,15,48,soft)
            word(c,number(held),endX,y+69,17,endX-x-55,bone,true,true)
        end
    end
    return y+h
end
-- Matchups are guidance for a role, never live claims about an enemy.
-- Use the separate role index: a proper name can equal the Korean class.
local function doctrine(data,d,weapon)
    local p=d.customParams or {}
    local role=unitType(d,"")
    local function is(term) return role:find(term,1,true) end
    if is("미끼 사령관") or positiveFlag(p.isdecoycommander) then
        return "적의 공격 유도","정체 노출","실제 사령관과 떨어져서 적의 주의를 끄세요."
    elseif is("미끼 핵융합로") then
        return "적의 공격 유도","에너지 생산 불가","실제 발전 시설과 떨어진 곳에 미끼를 배치하세요."
    elseif positiveFlag(p.iscommander) then
        return "건설과 전선 지원","집중 포화","초반 기지를 세우고 아군 뒤에서 전선을 지원하세요."
    elseif d.isFactory then
        if is("실험") then
            return "전선 돌파","높은 자원 소모","자원을 확보한 뒤 건설 유닛을 붙여 생산을 앞당기세요."
        elseif is("수륙양용") then
            return "수중 우회","상륙 지점 봉쇄","물가를 정찰하고 방어가 약한 해안에 상륙하세요."
        elseif is("호버") then
            return "얕은 수역 기동","가파른 경사","갯벌과 완만한 해안을 따라 방어선을 우회하세요."
        elseif is("조선소") then
            return "해상 장악","어뢰 공격","초계함을 앞세우고 함대에 대잠 전력을 섞으세요."
        elseif is("수상기") then
            return "해상 정찰","적 전투기","수상기로 항로를 정찰하고 함대에 시야를 제공하세요."
        elseif is("항공") or is("드론") then
            return "신속한 전장 지원","대공망","정찰로 대공망을 찾고 공격 편대에 호위를 붙이세요."
        elseif is("봇") then
            return "험지 기동","개활지의 전차","언덕길을 타고 적의 측면을 노리세요."
        elseif is("차량") then
            return "평지 돌파","좁은 길목","평지에 집결지를 찍고 전차에 대공 차량을 붙이세요."
        end
        return "병력 충원","출구 봉쇄","출구를 비워 두고 자원이 남으면 생산을 지원하세요."
    elseif data.cap then
        return "여유 에너지 활용","전력 부족","에너지가 부족하면 변환 기준을 높이세요."
    elseif positive(d.extractsMetal)>0 or positive(p.metal_extractor)>0 then
        return "지속적인 금속 공급","기습 부대","매장지를 확보하고 외곽 채굴기에 호위를 붙이세요."
    elseif positive(d.windGenerator)>0 then
        return "강풍 시 발전량 증가","약한 바람","풍속이 낮을 때를 대비해 다른 발전기도 지으세요."
    elseif positive(d.tidalGenerator)>0 then
        return "꾸준한 해상 발전","해상 기습","지도의 조력을 확인하고 안전한 연안에 지으세요."
    elseif is("저장소") then
        return "비축량 증가","직접 생산 불가","자원이 자주 가득 찰 때 짓고 생산에도 투자하세요."
    elseif is("지열 발전소") then
        return "꾸준한 에너지 공급","지열 지점에만 건설","지열 지점을 먼저 확보하고 주변을 방어하세요."
    elseif data.theme==building and (positive(d.energyMake)>0 or num(d.energyUpkeep)<0) and not weapon then
        return "꾸준한 에너지 공급","발전 시설 집중 공격","발전기를 분산 배치해 한꺼번에 잃지 않도록 하세요."
    elseif is("복구") and d.canResurrect then
        return "잔해에서 병력 복구","전투 중 노출","교전이 끝나면 가치가 큰 잔해부터 복구하세요."
    elseif is("첩보 봇") then
        return "은밀한 침투","근접 탐지","감시가 느슨한 측면을 따라 적 후방을 정찰하세요."
    elseif is("지뢰 매설") then
        return "진입로 차단","지뢰 제거","적이 지나는 좁은 길목에 지뢰를 매설하세요."
    elseif is("건설") or is("공병") or is("지원 드론") or is("지원 차량") then
        return "건설 지원","기습 부대","아군의 엄호 아래 자원 수지에 맞춰 건설하세요."
    elseif is("조준기") then
        return "레이더 조준 보정","레이더 교란","레이더와 함께 지어 장거리 포격의 오차를 줄이세요."
    elseif is("진동 탐지기") then
        return "적의 이동 감지","정지한 목표","지상군이 접근하는 길목의 진동을 살피세요."
    elseif is("감시 카메라") then
        return "은밀한 감시","근접 정찰","적이 자주 지나는 길목의 시야를 확보하세요."
    elseif is("시야 확보") then
        return "목표 지점 정찰","짧은 지속 시간","포격 직전에 사용해 적의 위치를 확인하세요."
    elseif is("주노") then
        return "레이더·지뢰 제거","일반 전투 부대","적 정찰망이 밀집한 곳에 발사하세요."
    elseif is("핵 요격") then
        return "핵미사일 방어","요격탄 소진","방어 범위를 확인하고 요격탄을 비축하세요."
    elseif is("핵미사일") or is("전술핵") then
        return "밀집한 기지 공격","핵 요격망","발사 전에 요격 시설의 위치를 정찰하세요."
    elseif (is("레이더") and not is("교란")) or is("조기경보") then
        return "시야 밖 접근 탐지","레이더 교란","정찰로 적의 위치를 확인해 장거리 포격을 도우세요."
    elseif is("소나") then
        return "수중 접근 탐지","원거리 포격","함대가 지나는 길목에 배치하고 호위하세요."
    elseif is("교란") then
        return "레이더 탐지 방해","직접 정찰","교란 범위 안에 부대를 모으고 정찰기를 차단하세요."
    elseif is("방어막") then
        return "포격 방어","지속적인 집중 포화","주요 시설을 보호하고 에너지 여유를 확보하세요."
    elseif is("방벽") then
        return "지상 진입 차단","공중 우회","좁은 길목에 지어 적을 방어탑 앞으로 유도하세요."
    elseif is("수송") then
        return "병력 우회 투입","적의 대공망","비행 경로와 하차 지점을 먼저 정찰하세요."
    elseif is("정찰") then
        return "적 위치 파악",d.canFly and "대공 사격" or "방어선 정면 돌파","측면으로 돌아 적의 확장 위치와 빈틈을 찾으세요."
    elseif is("항공모함") then
        return "함대 핵 방어","적 잠수함","요격탄을 비축하고 대잠 호위함을 붙이세요."
    elseif is("어뢰 폭격기") or is("어뢰 건십") then
        return "함선 공격","대공 호위함","해상 대공망의 빈틈으로 진입해 함선을 노리세요."
    elseif is("대공") or is("방공") or is("전투기") or is("요격기") or weapon and weapon.air then
        if d.canFly then return "적 항공기 요격","지상 대공망","아군 상공을 순찰하며 폭격기부터 차단하세요." end
        return "적 항공기 견제","지상군의 접근","전방 병력 뒤에서 폭격기와 건십을 막으세요."
    elseif is("폭격기") then
        return "밀집 목표 타격","전투기·대공망","대공망의 빈틈으로 진입하고 투하 후 이탈하세요."
    elseif is("건십") then
        return "고립된 목표 추격","전투기·대공망","대공 호위가 없는 부대부터 공격하세요."
    elseif is("잠수함") then
        return "수중 기습","소나·대잠 무기","대잠 호위가 부족한 함대를 노리세요."
    elseif is("어뢰") or is("대함") or is("폭뢰") then
        return "해상 목표 공격","원거리 견제","소나와 정찰로 접근 경로를 미리 파악하세요."
    elseif is("자폭") or is("지뢰") or is("기뢰") or is("수륙양용 폭탄") then
        return "밀집 대형 타격","원거리 제거","적이 몰리는 길목에서 기습을 노리세요."
    elseif is("저격") then
        return "고가 유닛 저격","다수의 경량 유닛","시야를 확보하고 전열 뒤에서 고가 유닛을 노리세요."
    elseif is("마비") or is("EMP") or weapon and weapon.effect then
        return "적의 행동 차단","마비 저항 유닛","공격 부대와 함께 움직이며 마비된 적을 집중 공격하세요."
    elseif is("자주포") or is("포격") or is("곡사포") or is("로켓") or is("박격포") or is("장거리 포대") then
        return "고정 목표 타격","빠른 측면 기습","정찰로 시야를 확보하고 방어 시설부터 공격하세요."
    elseif is("기습") or is("고속 보병") or is("견제") or is("고속 돌격전차") then
        return "외곽 기습","밀집 방어선","정면을 피해 적 채굴기와 건설 유닛을 노리세요."
    elseif is("화염") or is("진압") or is("산탄") or is("네이팜") then
        return "밀집한 경량 부대","장거리 견제","엄폐물을 이용해 접근한 뒤 모인 적을 공격하세요."
    elseif is("돌격") or is("중전차") then
        return "전선 돌파","집중 포화","다른 부대와 함께 전진하고 손상되면 교대하세요."
    elseif weapon and data.theme==building then
        return "길목 방어","사거리 밖 포격","사격 범위를 겹치고 측면 접근로를 감시하세요."
    elseif weapon and data.symbol=="ship" then
        return "해상 화력 지원","다방향 기습","정찰함을 앞세우고 함대와 함께 움직이세요."
    elseif d.isBuilder and not weapon then
        return "건설 지원","기습 부대","아군의 엄호 아래 자원 수지에 맞춰 건설하세요."
    elseif weapon then
        return positive(weapon.aoe)>=64 and "모인 적 타격" or "집중 사격","사거리 밖 공격","사거리 안의 적을 하나씩 집중 공격하세요."
    end
end

-- One mount, one target class and one range. Combining the best damage
-- and the longest range of different weapons would overstate the loadout.
local function combatInfo(data)
    if not data.arms then data.arms=collectWeapons(UnitDefs[data.defID],data.id) end
    for _,v in ipairs(data.arms) do
        if v.burst and v.burst>0 and positive(v.range)>0 then return v end
    end
end
local function repairInfo(data)
    if not data.live or data.progress and data.progress<1 or not data.hp then return end
    if data.hp>=data.maxHP then return "수리 불필요",mint end
    if UnitDefs[data.defID].repairable==false then return "수리 불가",soft end
    if data.gauge<.35 then return "긴급 수리",coral end
    return "수리 필요",gold
end
function tactical.planBank(data,blocked)
    if blocked or data.mode~="plan" or S.GetGameFrame()<=0 then return end
    local team=S.GetMyTeamID()
    local b=tactical.balance(team)
    if b then return b end
    if not S.GetTeamResources then return end
    local m=S.GetTeamResources(team,"metal")
    local e,_,_,gain,used=S.GetTeamResources(team,"energy")
    if valid(m) and valid(e) then
        return {positive(m),positive(e),energyNet=valid(gain) and valid(used) and gain-used or nil}
    end
end
local function net(make,use)
    if valid(make) then return make-num(use) end
    return make
end
-- The new unit changes the team's flow by its own operating delta.
-- Never deduct construction again after completion. A forecast holds
-- other income and spending fixed and treats a converter at maximum load.
local function planning(c,data,y,bank)
    local d=UnitDefs[data.defID]
    local function row(title,m,e)
        word(c,title,17,y+15,16,128,soft)
        local w=(c.w-153)/2
        for i=1,2 do
            local x=142+(i-1)*w
            local val,hue=rate(i==1 and m or e,1)
            resourceSymbol(c,i,x+9,y+15,.76)
            word(c,val,x+w-9,y+15,17.5,w-33,hue,true,true)
        end
        y=y+29
    end
    if data.work then
        if data.legacy then
            word(c,"예상 시간   약 "..shortTime(data.work),17,y+14,17,c.w-34,bone,true)
            y=y+27
        end
        local basis=data.basis.."  ·  건설력 "..number(data.power).."  ·  자원이 충분할 때"
        word(c,basis,17,y+14,15.5,c.w-34,soft)
        y=y+29
        if cfg.layout~=2 and not data.legacy then
            row(data.theme==building and "건설 중/초" or "생산 중/초",-num(d.metalCost)/data.work,-num(d.energyCost)/data.work)
        end
    end
    if cfg.forecast==1 then
        local m,e=net(data.income[1],data.expense[1]),net(data.income[2],data.expense[2])
        local built=data.theme==building
        if not built and m==0 and e==0 then return y end
        row(data.cap and "최대 가동/초" or built and "완공 효과/초" or "가동 효과/초",m,e)
        if bank and valid(bank.energyNet) and valid(e) then
            local prior=bank.energyNet
            local now=rate(prior,1)
            local after,hue=rate(prior+e,1)
            box(c,c.fill or row1,1,y+1,c.w-2,33)
            word(c,"팀 에너지/초",17,y+18,16,116,gold,true)
            local middle=(c.w+121)*.5
            word(c,"현재 "..now,middle-9,y+18,16,middle-145,bone,false,true)
            word(c,"›",middle,y+18,19,14,soft,true)
            word(c,"예상 "..after,c.w-17,y+18,17,c.w-middle-34,hue,true,true)
            y=y+36
        end
    end
    return y
end
function tactical.enrich(c,data,blocked,more,bank)
    if blocked then return c end
    local y=c.h
    if data.mode=="plan" then
        y=planning(c,data,y,bank)
    end
    local advice=cfg.advice==1 or cfg.advice==2 and more
    local d=UnitDefs[data.defID]
    local weapon=(cfg.combat==1 or advice) and combatInfo(data)
    if cfg.combat==1 then
        if weapon then
            local name=weapon.name..(weapon.count>1 and "  ·  1문 기준" or "")..(weapon.air and "  ·  항공기 대상" or "")
            box(c,c.rule or line,16,y+3,c.w-32,1)
            word(c,name,17,y+22,16,c.w-34,c.mark or data.theme[1],true)
            local w=(c.w-12)/3
            local labels=weapon.effect and {"일제 마비","최대 마비/초","사거리"} or {"일제 피해","최대 피해/초","사거리"}
            local vals={weapon.burst,weapon.dps,weapon.range}
            box(c,c.fill or row1,1,y+38,c.w-2,58)
            for i=1,3 do
                local x=6+(i-1)*w
                if i>1 then box(c,c.rule or line,x,y+46,1,41) end
                word(c,labels[i],x+12,y+54,15,w-21,soft)
                word(c,price(vals[i]),x+12,y+79,21,w-21,i==3 and steel or bone,true)
            end
            y=y+98
            if advice and more and #weapon.mods>1 then
                local text=table.concat(weapon.mods,"   ·   ",1,min(3,#weapon.mods))
                word(c,"피해 상성",17,y+16,16,71,c.mark or data.theme[1],true)
                word(c,text,94,y+16,15.5,c.w-110,bone)
                y=y+31
            end
        end
        local repair,hue=repairInfo(data)
        if repair then
            shape(c,cross,27,y+18,.75,hue)
            word(c,repair,46,y+18,17,119,hue,true)
            local loss=math.ceil(max(0,data.maxHP-data.hp))
            word(c,loss>0 and "잃은 체력  "..number(loss) or "체력 100%",c.w-17,y+18,16,c.w-177,bone,false,true)
            y=y+36
        end
    end
    if advice then
        local good,bad,tip=doctrine(data,d,weapon)
        if good then
            box(c,c.rule or line,16,y+4,c.w-32,1)
            local w=c.w/2
            word(c,"강점",17,y+26,16,38,mint,true)
            word(c,good,57,y+26,16,w-64,bone)
            word(c,"약점",w+5,y+26,16,38,coral,true)
            word(c,bad,w+45,y+26,16,w-60,bone)
            word(c,"추천",17,y+54,16,38,c.mark or data.theme[1],true)
            word(c,tip,57,y+54,16,c.w-71,bone)
            y=y+70
        end
    end
    return finish(c,y+5)
end
-- Current balance is a comparison, never an affordability check. In BAR a
-- factory can start building with only part of the full price in storage.
function tactical.tip(data,blocked,more)
    local c=card(444)
    local d=UnitDefs[data.defID]
    local bank=tactical.planBank(data,blocked)
    local y=costs(c,header(c,data,blocked,"tip"),data,cfg.balance==1 and bank)
    if blocked then
        word(c,"이 대전에서는 생산할 수 없습니다.",18,y+22,17,c.w-34,coral,true)
        y=y+43
    else
        local rows=data.mode=="plan" and cfg.forecast==1 and {} or summaryRows(data,d,false,false)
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
        if positive(data.maxHP)>0 then add[#add+1]="최대 체력 "..price(data.maxHP) end
        if positive(d.maxWeaponRange)>16 then add[#add+1]="사거리 "..price(d.maxWeaponRange) end
        if positive(d.speed)>0 then add[#add+1]="속도 "..price(d.speed) end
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
    return tactical.enrich(finish(c,y+2),data,blocked,more,bank)
end
function tactical.base(data,blocked,more,fs)
    local c=card(540)
    local d=UnitDefs[data.defID]
    costs(c,header(c,data,blocked,"bar",fs),data,nil,true)
    local netOnly=more and data.live and not (data.progress and data.progress<1)
        and data.income[1] and data.income[2] and data.expense[1] and data.expense[2]
    local rows
    if netOnly then
        rows={{"순증감/초",data.income[1]-data.expense[1],data.income[2]-data.expense[2],1}}
    else
        rows=summaryRows(data,d,true,blocked)
    end
    local repair,hue=repairInfo(data)
    local weapon=not more and cfg.combat==1 and data.live and repair and combatInfo(data)
    if blocked then word(c,"이 대전에서는 생산할 수 없습니다.",18,168,18,412,coral,true)
    elseif not more and cfg.combat==1 and repair and (weapon or data.hp<data.maxHP) then
        shape(c,cross,28,168,.85,hue)
        word(c,repair,47,168,17,108,hue,true)
        if weapon then
            word(c,weapon.effect and "마비/초" or "피해/초",163,168,16,62,soft)
            word(c,price(weapon.dps),291,168,19,66,bone,true,true)
            word(c,"사거리",311,168,16,56,soft)
            word(c,price(weapon.range),434,168,19,72,steel,true,true)
        else
            word(c,"잃은 체력  "..number(math.ceil(data.maxHP-data.hp)),434,168,19,254,bone,true,true)
        end
    elseif #rows==0 then
        local stat=data.live and (data.income[1] and "현재 생산·소모 없음" or "자원 정보 없음") or "기본 유지비 없음"
        word(c,stat,18,168,17,225,soft)
        if positive(d.maxWeaponRange)>16 then
            word(c,"사거리   "..price(d.maxWeaponRange),426,168,18,175,bone,true,true)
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
    action(c,458,150,71,36,"설정","menu",nil,true)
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
    add("최대 체력",data.maxHP)
    if d.isBuilder or d.isFactory or d.canAssist then add("건설력",d.buildSpeed) end
    add("이동 속도",d.speed)
    local function sense(key,base)
        if data.id and S.GetUnitSensorRadius then return S.GetUnitSensorRadius(data.id,key) or base end
        return base
    end
    add("레이더",sense("radar",d.radarDistance))
    add("소나",sense("sonar",d.sonarDistance))
    add("시야",sense("los",d.sightDistance))
    add("레이더 교란",sense("radarJammer",d.radarDistanceJam))
    add("소나 교란",sense("sonarJammer",d.sonarDistanceJam))
    if positive(d.seismicDistance)>0 then add("진동 탐지",sense("seismic",d.seismicDistance)) end
    add("금속 저장",d.metalStorage)
    add("에너지 저장",d.energyStorage)
    if d.isBuilder then add("건설 거리",d.buildDistance) end
    if d.canCloak then
        add("정지 은폐/초",d.cloakCost)
        add("이동 은폐/초",d.cloakCostMoving)
    end
    if more then
        if num(d.airSightDistance)>num(d.sightDistance) then add("대공 시야",sense("airLos",d.airSightDistance)) end
        if positive(d.speed)>0 then
            add("가속도",900*num(d.maxAcc))
            add("회전 속도 (°/초)",round(num(d.turnRate)*(Game.gameSpeed or 30)*180/32767))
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
    local list=data.arms or collectWeapons(d,data.id)
    c.pages=max(1,math.ceil(#list/3))
    page=min(page,c.pages)
    if #list>0 then
        word(c,"무장",18,y+23,16,110,c.mark,true)
        word(c,"사거리",382,y+23,15.5,85,soft,true,true)
        word(c,"최대 피해/초",522,y+23,15.5,121,soft,true,true)
        y=y+41
        for i=(page-1)*3+1,min(#list,page*3) do
            local v=list[i]
            box(c,c.rule,18,y,c.w-36,1)
            box(c,v.special and gold or c.mark,18,y+14,4,15)
            word(c,v.name..(v.count>1 and " × "..v.count or ""),31,y+21,18.5,257,bone,true)
            local suffix=v.special=="방어막" and "반경 " or v.special=="미사일 요격" and "요격 " or ""
            word(c,suffix..price(v.range),382,y+21,19,88,bone,false,true)
            local damage=v.dps and ((v.effect and "마비 " or "")..price(v.dps)) or v.special or "–"
            word(c,damage,522,y+21,20,132,v.dps and mint or gold,true,true)
            y=y+39
            local shots,notes={},{}
            if v.metal>0 then shots[#shots+1]="금속 "..price(v.metal) end
            if v.energy>0 then shots[#shots+1]="에너지 "..price(v.energy) end
            if #shots>0 then notes[1]=(v.stock and "비축 1회  " or "발당 ")..table.concat(shots," · ") end
            if cfg.depth==2 or more then
                if positive(v.reload)>0 and v.special~="방어막" then notes[#notes+1]="재장전 "..number(v.reload).."초" end
                if v.stock then notes[#notes+1]="비축 "..number(v.stock).."초" end
                if v.burst then notes[#notes+1]=(v.effect and "일제 마비 " or "일제 피해 ")..price(v.burst) end
                if positive(v.aoe)>0 and not v.special then notes[#notes+1]="범위 "..price(v.aoe) end
            end
            for _,line in ipairs(wordWrap(table.concat(notes,"    ·    "),484,15.5)) do
                word(c,line,31,y+8,15.5,488,#shots>0 and gold or soft)
                y=y+22
            end
            if more and #v.mods>1 then
                for _,line in ipairs(wordWrap("피해 배율    "..table.concat(v.mods,"    ·    "),484,15.5)) do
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
        if #rows==0 then word(c,"기본 유지비 없음",18,y+19,17,c.w-36,soft);y=y+37 end
        y=y+9
    end
    box(c,c.rule,18,y,c.w-36,1)
    word(c,more and "Shift를 놓으면 요약으로 돌아갑니다." or "Shift  ·  더 자세히 보기",18,y+23,15.5,270,soft)
    local emp=tonumber(p.paralyzemultiplier)
    if c.pages>1 then word(c,"휠로 무기 전환    "..page.." / "..c.pages,522,y+23,15,218,c.mark,true,true)
    elseif emp and emp<1 then
        word(c,emp==0 and "EMP 면역" or "EMP 저항 "..number((1-emp)*100).."%",522,y+23,15,202,c.mark,true,true)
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
            local capSize=max(9,13.2*s)
            local len=strong:GetTextWidth("고갈")*capSize
            local cx=mid-len*.5-3*s
            -- Small hourglass, made of two triangles and two strokes.
            local a=5.2*s
            shape(c,quad,tone,cx-a,top-a,cx+a,top-a,cx,top,cx,top)
            shape(c,quad,tone,cx,top,cx+a,top+a,cx-a,top+a,cx,top)
            box(c,tone,cx-a-s,top-a-2*s,2*(a+s),1.5*s)
            box(c,tone,cx-a-s,top+a+.5*s,2*(a+s),1.5*s)
            word(c,"고갈",cx+10*s,top,capSize,len+1,tone,true)
            centered(seconds>=6000 and "99분+" or fmt("%d:%02d",floor(seconds/60),seconds%60),max(12,20*s))
        else
            if low then
                box(c,tone,mid-1.5*s,top-6*s,3*s,8*s)
                box(c,tone,mid-1.5*s,top+4*s,3*s,3*s)
            else
                shape(c,quad,tone,mid-8*s,top,mid-6*s,top-2*s,mid-1*s,top+3*s,mid-3*s,top+5*s)
                shape(c,quad,tone,mid-3*s,top+5*s,mid+7*s,top-5*s,mid+9*s,top-3*s,mid-1*s,top+7*s)
            end
            centered(low and "부족" or full and "가득" or "안정",max(10.5,16.5*s))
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
        local name=i==1 and "금속" or "에너지"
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
            word(c,"초당",p+6*s,h*.28,12.4*s,34*s,soft)
            word(c,net,r,h*.28,16*s,r-p-37*s,col,true,true)
            local half=(r-p-9*s)/2
            word(c,income,p+5*s,h*.72,13.5*s,half,up,true)
            word(c,burn,r,h*.72,13.5*s,half,down,true,true)
            r=p-10*s
        else
            local span=r-l
            word(c,stored,l,y,22*s,span*.33,bone,true)
            word(c,"/ "..short(b.cap),l+span*.35,y+1*s,16*s,span*.30,soft,true)
            word(c,net.."/초",r,y,17*s,span*.33,col,true,true)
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
            state.balance={m.cur,e.cur,energyNet=e.gain-e.used}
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
        word(c,"전술 지도",33*k,y,14.5*k,70*k,bone,true)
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
        local names={
            stop={"정지",bone}, attack={"공격",red}, areaattack={"범위",red},
            manualfire={"분해포",red}, manuallaunch={"발사",red}, move={"이동",ice},
            fight={"공격 이동",red,"진격"}, patrol={"순찰",ice}, guard={"호위",ice},
            repair={"수리",green}, reclaim={"회수",green}, resurrect={"복구",green},
            restore={"지형 복원",green,"복원"}, capture={"노획",purple},
            settarget={"목표 지정",red,"조준"}, canceltarget={"목표 해제",red,"해제"},
            areamex={"일괄 채굴",amber,"채굴"}, blueprint_place={"설계도",ice},
            blueprint_create={"설계 저장",ice,"저장"}, loadunits={"태우기",ice},
            unloadunits={"내리기",ice}, stopproduction={"대기열 비우기",red,"비우기"},
            wait={"대기",amber}, morph={"개량",purple}, quicksharetotarget={"양도",purple},
            sellunit={"판매",amber}, stockpile={"비축",amber},
        }
        local modes={
            ["Fire at will"]="자유 사격",["Hold fire"]="명령 시 사격",["Return fire"]="반격",
            Defend="방어",["Fire at all"]="전면 사격",["Hold pos"]="위치 사수",
            Maneuver="제한 추격",Roam="무제한 추격",["Repeat on"]="반복 켜짐",["Repeat off"]="반복 꺼짐",
            ["Low Prio"]="낮은 우선도",["High Prio"]="높은 우선도",Decloaked="은폐 해제",Cloaked="은폐 중",
            On="켜짐",Off="꺼짐",Fly="비행",Land="착륙",["Low traj"]="저각",["High traj"]="고각",
            factoryqueuemode_normal="대기열",factoryqueuemode_quota="수량 유지",
            ["Not For Sale"]="판매 안 함",["For Sale"]="판매 중",["Spawning Disabled"]="생성 중지",
            ["Spawning Enabled"]="생성 허용",trajectory_low="저각",trajectory_high="고각",trajectory_auto="자동",
            hound_weapon_plasma="중포",hound_weapon_gauss="가우스포",
        }
        local shortMode={
            ["자유 사격"]="자유",["명령 시 사격"]="수동",["전면 사격"]="전면",["위치 사수"]="사수",
            ["제한 추격"]="추격",["무제한 추격"]="자율",["반복 켜짐"]="반복",["반복 꺼짐"]="1회",
            ["낮은 우선도"]="낮음",["높은 우선도"]="높음",["은폐 해제"]="노출",["은폐 중"]="은폐",
            ["수량 유지"]="정량",["판매 안 함"]="미판매",["판매 중"]="판매",["생성 중지"]="중지",["생성 허용"]="생성",
        }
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
            if en=="factoryguard" then return m==0 and "지원 끔" or "지원 켬",i,n end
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
                    if on then label,hue="대기 중",red end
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
        return (d.translatedHumanName or d.humanName or d.name or ""):gsub("\255...",""):gsub("[%z\1-\31]"," ")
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
        word(c,blocked and "제한됨" or (cfg.tileStyle==4 and unitType(d) or titleOf(d)),x+6*k,a+h*.24,size,n-10*k,blocked and dim or active and c.title or bone,true)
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
            if d and n>=58 and (cfg.tileStyle==1 or cfg.tileStyle==4) and not (hidePrices or state.quota[i]) then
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
        word(c,d.isFactory and "유닛 생산" or "건설",14*k,h/2,16*k,a-22*k,c.title,true)
        for j=0,2 do
            local x=w-(33-j*7)*k
            shape(c,quad,c.mark,x,10*k,x+4*k,10*k,x+1*k,h-10*k,x-3*k,h-10*k)
        end
        local name=titleOf(d)
        local category=unitType(d)
        local title=category and not name:find(category,1,true) and (name.."  ·  "..category) or name
        if strong:GetTextWidth(title)*13*k>w-a-55*k then title=name end
        word(c,title,a+11*k,h/2,15*k,w-a-55*k,bone,true)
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
        if (cfg.tileStyle==1 or cfg.tileStyle==4) and single and n>=58 and b+h+state.heading.h+2<vy then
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
    word(c,cfg.layout==4 and "전술 화면 설정" or "정보창 설정",23,26,25,298,c.title,true)
    word(c,"Tactical HUD   /   1.24",516,25,15,173,c.sub,true,true)
    word(c,cfg.layout==4 and "자원바에 마우스를 올리면 공유·변환 기준을 조절할 수 있습니다." or "바꾸는 즉시 적용되며 다음 게임에도 유지됩니다.",24,55,15.5,491,c.sub)
    local y=89
    local rows=cfg.layout==4 and {1,18,11,13,14,20,15,19,16,12,2,17,3,4,5,6,7,8,9} or {1,18,11,12,2,3,4,5,6,7,8,9}
    for _,i in ipairs(rows) do
        local o=options[i]
        local n=#o-3
        if i==2 or i==5 then box(c,c.rule,20,y+4,500,1);y=y+17 end
        local title=i==8 and "피해 배율 (Shift)" or o[2]
        local w=(c.w-188)/n
        word(c,title,22,y+18,16.5,146,i==1 and c.mark or bone,true)
        for j=1,n do action(c,171+(j-1)*w,y,w-4,36,o[j+3],o[1],j,cfg[o[1]]==j) end
        y=y+44
    end
    box(c,c.rule,20,y+5,500,1)
    action(c,20,y+21,117,38,"기본값 복원","reset")
    word(c,"Esc로 닫기",381,y+40,15,176,soft,false,true)
    action(c,401,y+21,118,38,"완료","close",nil,true)
    return finish(c,y+79)
end
end

local function preferences()
    if cfg.layout>=3 then return tactical.preferences() end
    local c=sheet(512,{accent})
    word(c,"정보창 설정",19,28,24,235,ink,true)
    word(c,"Tactical HUD   /   1.24",c.w-18,27,14.5,200,accent,true,true)
    word(c,"바꾸는 즉시 적용되며 다음 게임에도 유지됩니다.",20,57,15,465,dim)
    local y=78
    for _,i in ipairs({1,18,2,3,4,5,6,7,8,9,10}) do
        local o=options[i]
        if i==5 or i==9 then y=y+7 end
        local n=#o-3
        local w=(c.w-174)/n
        local title=(cfg.layout==1 and o[1]=="mods") and "피해 배율 (Shift)" or o[2]
        word(c,title,21,y+18,16,137,ink,true)
        for j=1,n do button(c,159+(j-1)*w,y,w-4,36,o[j+3],o[1],j,cfg[o[1]]==j) end
        y=y+44
        if i==1 then
            local note=cfg.layout==1 and "Shift를 누르는 동안 커서 창과 하단 정보가 자세히 보입니다." or "1.5의 자원 표와 무기별 상세 제원을 그대로 표시합니다."
            word(c,note,21,y+7,14.5,c.w-41,dim)
            y=y+23
            box(c,line,16,y+1,c.w-32,1)
            y=y+7
        end
    end
    box(c,line,15,y+5,c.w-30,1)
    button(c,17,y+20,111,37,"기본값 복원","reset")
    word(c,"Esc로 닫기",c.w-141,y+39,14,147,muted,false,true)
    button(c,c.w-125,y+20,106,37,"완료","close",nil,true)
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
    regular,strong=nil,nil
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
function widget:LanguageChanged() refresh() end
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
function widget:Shutdown()
    WG.barKoHud=nil
    tactical.reset()
end
local function toggleConfig()
    if WG.barKoOptions and WG.barKoOptions.toggle then
        configOpen=false
        WG.barKoOptions.toggle()
    else
        configOpen=not configOpen
    end
    menuRect,settings=nil,nil
end
function widget:Initialize()
    WG.barKoHud={
        get=function() return widget:GetConfigData() end,
        options=function()
            local copy={}
            for i,v in ipairs(options) do copy[i]={unpack(v)} end
            return copy
        end,
        set=function(key,index)
            for _,opt in ipairs(options) do
                if key==opt[1] and valid(index) and index==floor(index) and index>=1 and index<=#opt-3 then
                    cfg[key]=index
                    configure(cfg)
                    refresh()
                    return true
                end
            end
            return false
        end,
        reset=function() configure();refresh() end,
        open=toggleConfig
    }
    S.Echo("[BAR Tactical HUD] Korean 1.24 ready | /barui | Alt: original Info")
end
local function available()
    if S.GetSpectatingState() or S.IsGUIHidden() or S.GetModKeyState() then return false end
    if WG.scavengerinfo and WG.scavengerinfo.isvisible and WG.scavengerinfo.isvisible() then return false end
    if WG.missioninfo and WG.missioninfo.isvisible and WG.missioninfo.isvisible() then return false end
    if WG.barKoOptions and WG.barKoOptions.isOpen and WG.barKoOptions.isOpen() then return false end
    if WG.topbar and WG.topbar.showingQuit and WG.topbar.showingQuit() then return false end
    if WG.chat and WG.chat.isInputActive and WG.chat.isInputActive() then return false end
    if WG.unitstats and WG.unitstats.isShowing and WG.unitstats.isShowing() then return false end
    return true
end
function widget:TextCommand(command)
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
        if def and def>0 then return def,nil,"plan",not (overMenu or overBase or drag or pan or overInterface(x,y)) and "placement" or nil end
    else
        local _,cmd=S.GetActiveCommand()
        if cmd and cmd<0 then return -cmd,nil,"plan",not (overMenu or overBase or drag or pan or overInterface(x,y)) and "placement" or nil end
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
    local safeBottom=margin
    local ox,oy=0,0
    local orders=WG.ordermenu
    if orders and orders.getPosition and orders.getIsShowing and orders.getIsShowing() then
        local a,b,u,v=orders.getPosition()
        if valid(a) and valid(b) and valid(u) and valid(v) and b<=.32 and abs(b-v)<.02 then
            ox,oy=(a+u)*viewportX,b*viewportY
        end
    end
    if baseRect then ox,oy=max(ox,baseRect.w),max(oy,baseRect.h) end
    local lmin,rmax=margin,viewportX-margin
    local list=WG.advplayerlist_api
    local roster=list and list.GetPosition and list.GetPosition()
    if validBounds(roster) and roster[2]>.64*viewportX and roster[2]<viewportX then rmax=roster[2]-margin end
    local menu=WG.buildmenu
    local dock=menu and menu.getBottomPosition and menu.getBottomPosition()
    if menu and menu.getSize and menu.getIsShowing and menu.getIsShowing() then
        local b,t=menu.getSize()
        if valid(t) and valid(b) then
            if dock and t<.32*viewportY then safeBottom=max(safeBottom,t+margin)
            elseif not dock and b>0 and b*2.71<viewportX*.4 then lmin=max(lmin,round(2.71*b)+margin) end
        end
    end
    local map=WG.minimap
    if map and map.getScreenBounds and not (map.isMinimized and map.isMinimized()) then
        local ax,_,mw=map.getScreenBounds()
        if valid(ax) and valid(mw) and ax==0 and mw<.35*viewportX then lmin=max(lmin,mw+margin) end
    end
    local room=max(x-lmin,rmax-max(x,lmin))-gap
    if room<.66*c.w then lmin,rmax=margin,viewportX-margin;room=max(x,viewportX-x)-margin-gap end
    if min(x+gap,lmin)<ox then safeBottom=max(safeBottom,oy+margin) end
    k=min(k,room/c.w,(ceiling-margin-safeBottom)/c.h)
    if k<=0 then return end
    local w,h=c.w*k,c.h*k
    local left=max(lmin,x+gap)
    if left+w>rmax then left=min(x-gap-w,rmax-w) end
    -- On the build grid prefer the side facing the field. Never cover the cursor.
    local bottom=grid and y+gap or y-h*0.61
    if grid and cfg.layout==4 and cfg.tipDock==2 then
        local lx,by=tactical.adjacent(x,y,w,h,round(12*k),viewportX,ceiling)
        if lx and lx>=lmin and lx+w<=rmax then left,bottom=lx,by end
    end
    bottom=max(safeBottom,min(ceiling-h-margin,bottom))
    if WG.barKoCaptionBounds then
        local ax,ay,bx,by=WG.barKoCaptionBounds()
        if ax and left+w>ax and left<bx and bottom+h>ay and bottom<by then
            if by+h+margin*2<=ceiling then bottom=by+margin
            elseif bx+margin+w<=rmax and x+gap<=bx+margin then left=bx+margin
            elseif ax-margin-w>=lmin and x-gap>=ax-margin then left=ax-margin-w
            elseif ay-margin-h>=safeBottom then bottom=ay-margin-h end
        end
    end
    c.floating=true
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
    if not regular then regular=WG.fonts.getFont("LuaUI/Widgets/gui_bar_tactical_hud/HangulTactics-Medium.ttf",1,0.1,1.2) end
    if not strong then strong=WG.fonts.getFont("LuaUI/Widgets/gui_bar_tactical_hud/Pretendard-SemiBold.ttf",1,0.1,1.2) end
    if not (regular and strong) then return end
    if cfg.typeface==2 then regular=strong end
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
        local blocked=mode=="plan" and restricted(def,builder) or false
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
            local tip=not configOpen and ((grid or from=="placement") and (cfg.tips==1 or cfg.tips==2)
                or from=="field" and (cfg.tips==1 or cfg.tips==3))
            tip=tip and ((from=="field" and parts.unitTip) or (from~="field" and parts.buildTip))
            if parts.detail and not configOpen and w and mode~="visible" and not tip and cfg.detail~=3
                and (over or cfg.detail==2) then
                if not profile then profile=(cfg.layout>=3 and tactical.details or quick and quickDetails or details)(current,page,shift) end
                local left,bottom=w+7,h+7
                local scale=min(k*scaleChoices[cfg.detailSize],(viewportX-left-8)/profile.w,(usableHeight()-bottom-8)/profile.h)
                if scale>0 then profile.floating=true;drawBox(profile,left,bottom,scale) end
            end
            if parts.detail and cfg.detail~=3 and over and id and WG.unitstats and WG.unitstats.showUnit and WG.unitstats.isShowing then
                -- Info requests a transient unit on hover; clearing this frame's
                -- request leaves the native stats key, Alt and all WG APIs intact.
                WG.unitstats.showUnit(nil)
            end
            if tip then
                if idle>=delays[cfg.delay] then
                    if not card then
                        if cfg.layout>=3 then card=tactical.tip(current,blocked,shift)
                        else
                            current.legacy=not quick
                            card=tactical.enrich((quick and quickTip or cursorCard)(current,blocked),current,blocked,shift,tactical.planBank(current,blocked))
                        end
                    end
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
