import "CoreLibs/graphics"

local pd = playdate
local g = pd.graphics
local black, white = g.kColorBlack, g.kColorWhite
local SCREEN_WIDTH, SCREEN_HEIGHT = 400, 240
local cx, cy = 200, 130
local rad = math.pi / 180
local REFRESH_RATE, MAX_FRAME_TIME = 30, 0.08
local KEY_TURN_RATE, ATTRACT_TURN_RATE = 155, 30
local BEAM_HALF_WIDTH, BEAM_LENGTH = 12, 230
local RESCUE_CHARGE, SIGNAL_DURATION, LOSS_LIMIT = 1.15, 0.75, 3
local BOAT_START_RADIUS, REEF_RADIUS = 94, 37
local TITLE, WATCH, LOG = "title", "watch", "log"
local mode, bearing, elapsed, clock, nextBoat = TITLE, 0, 0, 0, 1
local boats, saved, lost = {}, 0, 0
local last = pd.getCurrentTimeMilliseconds()
local record = pd.datastore.read("logbook") or {}
local horn = pd.sound.synth.new(pd.sound.kWaveTriangle)
horn:setVolume(0.22)
pd.display.setRefreshRate(REFRESH_RATE)

-- Arrival time, compass bearing, drift in degrees per second, time to reef.
local arrivals = {
    {0, 0, 3, 10}, {4, 82, -3, 10}, {8, 245, 4, 10},
    {11, 300, -5, 9}, {15, 125, 4, 9}, {17, 52, -4, 9},
    {21, 210, 5, 8}, {23, 342, -6, 8}, {26, 87, 5, 8},
    {29, 170, -5, 8}, {31, 280, 6, 8}, {33, 20, 5, 8},
}

local function point(angle, radius)
    return cx + math.sin(angle * rad) * radius, cy - math.cos(angle * rad) * radius
end

local function centered(s, x, y)
    g.drawText(s, math.floor(x - g.getTextSize(s) / 2), y)
end

local function start()
    boats, saved, lost = {}, 0, 0
    bearing, elapsed, nextBoat, mode = 0, 0, 1, WATCH
end

local function finish()
    mode = LOG
    if record.best == nil or saved > record.best then
        record.best = saved
        pd.datastore.write(record, "logbook")
    end
end

local function spawnArrivals()
    local route = arrivals[nextBoat]
    while route and elapsed >= route[1] do
        boats[#boats + 1] = {
            angle = route[2], drift = route[3], age = 0,
            limit = route[4], charge = 0,
        }
        nextBoat = nextBoat + 1
        route = arrivals[nextBoat]
    end
end

local function advanceBoat(boat, dt)
    if boat.signal then
        boat.signal = boat.signal - dt
        return boat.signal <= 0
    end

    boat.age = boat.age + dt
    boat.angle = (boat.angle + boat.drift * dt) % 360
    local offset = math.abs((bearing - boat.angle + 180) % 360 - 180)
    if offset <= BEAM_HALF_WIDTH then
        boat.charge = boat.charge + dt
    end

    -- A completed rescue takes priority if both thresholds are crossed together.
    if boat.charge >= RESCUE_CHARGE then
        saved = saved + 1
        boat.signal, boat.guided = SIGNAL_DURATION, true
        horn:playNote(660, 0.6, 0.15)
    elseif boat.age >= boat.limit then
        lost = lost + 1
        boat.signal = SIGNAL_DURATION
        horn:playNote(100, 0.8, 0.3)
    end
    return false
end

local function updateWatch(dt, movement)
    bearing = (bearing + movement) % 360
    elapsed = elapsed + dt
    spawnArrivals()

    -- Traverse backward so an expired signal can be removed in place.
    for i = #boats, 1, -1 do
        if advanceBoat(boats[i], dt) then table.remove(boats, i) end
    end
    if lost >= LOSS_LIMIT or (nextBoat > #arrivals and #boats == 0) then
        finish()
    end
end

local sea = g.image.new(SCREEN_WIDTH, SCREEN_HEIGHT, black)
g.pushContext(sea)
g.setColor(white)
for i = 0, 122 do
    local x, y = (i * 97 + i * i * 3) % 397, 26 + (i * 53) % 211
    g.drawLine(x, y, x + 2 + i % 6, y)
    if i % 4 == 0 then g.drawPixel(x + 9, y - 1) end
end
-- Broken reef line around the lantern.
for angle = 0, 350, 10 do
    local x, y = point(angle, REEF_RADIUS)
    local x2, y2 = point(angle + 4, REEF_RADIUS)
    g.drawLine(x, y, x2, y2)
end
g.popContext()

local function beacon(angle)
    local ax, ay = point(angle - BEAM_HALF_WIDTH, BEAM_LENGTH)
    local bx, by = point(angle + BEAM_HALF_WIDTH, BEAM_LENGTH)
    g.setColor(white)
    g.setDitherPattern(0.75, g.image.kDitherTypeBayer8x8)
    g.fillTriangle(cx, cy, ax, ay, bx, by)
    g.setColor(white)
    g.drawLine(cx, cy, ax, ay)
    g.drawLine(cx, cy, bx, by)
    -- Rock, tapered tower, gallery and lantern roof.
    g.fillTriangle(cx-17, cy+20, cx-7, cy+12, cx+16, cy+20)
    g.fillTriangle(cx-8, cy+16, cx-3, cy-3, cx+7, cy+16)
    g.fillTriangle(cx-3, cy-3, cx+3, cy-3, cx+7, cy+16)
    g.setColor(black)
    g.fillRect(cx-4, cy+6, 9, 3)
    g.setColor(white)
    g.fillRect(cx-6, cy-3, 13, 2)
    g.fillRect(cx-3, cy-9, 7, 5)
    g.fillTriangle(cx-6, cy-10, cx, cy-15, cx+6, cy-10)
end

local function vessel(b)
    local r = BOAT_START_RADIUS - (BOAT_START_RADIUS - REEF_RADIUS) * math.min(1, b.age / b.limit)
    local x, y = point(b.angle, r)
    x, y = math.floor(x), math.floor(y)
    g.setColor(black)
    g.fillRoundRect(x-13, y-12, 27, 23, 5)
    g.setColor(white)
    if b.signal then
        g.setImageDrawMode(g.kDrawModeFillWhite)
        centered(b.guided and "OK" or "X", x, y-9)
        g.setImageDrawMode(g.kDrawModeCopy)
        return
    end
    g.fillTriangle(x-9, y, x+9, y, x+4, y+5)
    g.drawLine(x-9, y, x-4, y+5)
    g.drawLine(x-4, y+5, x+4, y+5)
    g.fillRect(x-4, y-4, 8, 4)
    g.drawLine(x, y-7, x, y-4)
    g.drawRect(x-9, y+7, 19, 4)
    g.fillRect(x-8, y+8, math.floor(17 * b.charge / RESCUE_CHARGE), 2)
end

local function panel(x, y, w, h)
    g.setColor(white)
    g.fillRoundRect(x, y, w, h, 6)
    g.setColor(black)
    g.drawRoundRect(x+3, y+3, w-6, h-6, 4)
end

local function drawWatch()
    for _, boat in ipairs(boats) do vessel(boat) end
    g.setColor(white)
    g.fillRect(0, 0, SCREEN_WIDTH, 24)
    g.setColor(black)
    g.drawText("LAST LIGHT", 7, 3)
    centered("Guided " .. saved .. "/" .. #arrivals, 205, 3)
    g.drawText("Lost " .. lost .. "/" .. LOSS_LIMIT, 314, 3)
end

local function drawTitle()
    panel(64, 14, 272, 62)
    centered("*L A S T   L I G H T*", 200, 25)
    centered("A lighthouse night watch", 200, 48)
    panel(18, 167, 364, 68)
    centered("Crank or use Left/Right to aim.", 200, 174)
    centered("Hold the beam on each boat until OK.", 200, 193)
    centered("*A*   Take the watch", 200, 212)
end

local function drawLog()
    panel(42, 46, 316, 150)
    centered(lost >= LOSS_LIMIT and "*WATCH ENDED*" or "*DAYBREAK*", 200, 60)
    centered("Boats guided home   " .. saved .. " / " .. #arrivals, 200, 94)
    centered("Personal best   " .. (record.best or 0), 200, 119)
    centered("*A*   Sail another night", 200, 160)
end

local function drawFrame()
    sea:draw(0, 0)
    beacon(mode == WATCH and bearing or clock * ATTRACT_TURN_RATE)
    if mode == WATCH then
        drawWatch()
    elseif mode == TITLE then
        drawTitle()
    else
        drawLog()
    end
end

local function updateGame(dt)
    -- Consume crank movement even on menus so it cannot carry into a watch.
    local turn = pd.getCrankChange()
    if mode == WATCH then
        if pd.buttonIsPressed(pd.kButtonLeft) then turn = turn - KEY_TURN_RATE * dt end
        if pd.buttonIsPressed(pd.kButtonRight) then turn = turn + KEY_TURN_RATE * dt end
        updateWatch(dt, turn)
    elseif pd.buttonJustPressed(pd.kButtonA) then
        start()
    end
end

function pd.update()
    local now = pd.getCurrentTimeMilliseconds()
    local dt = math.min(MAX_FRAME_TIME, (now - last) / 1000)
    last, clock = now, clock + dt
    updateGame(dt)
    drawFrame()
end
