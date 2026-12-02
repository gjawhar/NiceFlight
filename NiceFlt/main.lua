-- Nice Flight! -- celebrates and records good DLG flights. Widget-only, the
-- same shape as Throw Trainer: thin glue, every entry point pcall-wrapped so
-- a failure surfaces as text instead of silently stopping flight detection.

-- The four modules load on the first create or menu call, not when this
-- file runs. Ethos runs every installed script's main.lua at power-up, so
-- loading them here kept ~250 KB of compiled code in Lua RAM on every model,
-- including the ones with no Nice Flight! screen. On an X20 Pro (26.2.0)
-- with Throw Trainer, Wingman and Nice Flight! installed, Ethos killed Lua
-- for "too much RAM" (2026-12-01). Loading costs ~700 VM instructions, well
-- inside create's budget.
local core, draw, config, screen
local loadError, loadTriedAt = nil, nil
local DIRS = { "", "/scripts/NiceFlt/", "SCRIPTS:/NiceFlt/" }   -- relative first, as before

local function loadModules()
  if screen then return true end
  local now = os.time()
  if loadTriedAt and now >= loadTriedAt and now - loadTriedAt < 5 then return false end
  loadTriedAt = now
  local ok, err = pcall(function()
    local base, chunk, firstErr
    for _, d in ipairs(DIRS) do
      local f, e = loadfile(d .. "core.lua")
      if f then base, chunk = d, f break end
      firstErr = firstErr or e
    end
    if not chunk then error(firstErr or "core.lua not found") end
    local c = chunk()
    local d = assert(loadfile(base .. "draw.lua"))(c)
    local cf = assert(loadfile(base .. "config.lua"))(c, d)
    local sc = assert(loadfile(base .. "screen.lua"))(c, d, cf)
    core, draw, config, screen = c, d, cf, sc
  end)
  if not ok then loadError = tostring(err) return false end
  loadError = nil
  return true
end

-- What a cell shows when the modules could not be loaded.
local function paintLoadError(w, h)
  lcd.color(lcd.RGB(30, 10, 10))
  lcd.drawFilledRectangle(0, 0, w, h)
  lcd.color(lcd.RGB(240, 90, 70))
  lcd.drawText(4, 4, "Nice Flight! failed to load:")
  lcd.drawText(4, 22, string.sub(loadError or "loading", 1, 60))
end

local APP_OPTS = { needsFocus = true }

local function widgetCreate()
  if not loadModules() then return {} end
  local ok, err = pcall(core.init)
  if not ok then core.setStatus("init error: " .. tostring(err)) end
  return { app = screen.new(APP_OPTS) }
end

local function widgetPaint(widget)
  local w, h = lcd.getWindowSize()
  if not screen then paintLoadError(w, h) return end
  local ok, err = pcall(function()
    if widget and widget.app then widget.app.paint(w, h) else draw.tooSmall(w, h) end
  end)
  if not ok then
    lcd.color(lcd.RGB(30, 10, 10))
    lcd.drawFilledRectangle(0, 0, w, h)
    lcd.color(lcd.RGB(240, 90, 70))
    lcd.drawText(4, 4, "Nice Flight! error (paint):")
    lcd.drawText(4, 22, tostring(err))
    -- once per distinct message, so a radio's diag.csv tells the story
    -- ("Max instructions count reached" never showed in a friend's log)
    if widget and widget.lastPaintErr ~= tostring(err) then
      widget.lastPaintErr = tostring(err)
      pcall(core.diag, "painterr", tostring(err))
    end
  end
end

-- wakeup runs on every screen page of this model, which is what lets flights
-- be detected and logged while another page is showing.
local function widgetWakeup(widget)
  if not screen then
    -- create could not load the modules (a bad copy, a busy card): retry
    -- every few seconds, and build the app once they are in
    if loadModules() and widget then
      local okI, errI = pcall(core.init)
      if not okI then core.setStatus("init error: " .. tostring(errI)) end
      local okA, app = pcall(screen.new, APP_OPTS)
      if okA then widget.app = app end
    end
    lcd.invalidate()
    return
  end
  if widget and not widget.app then
    local okA, app = pcall(screen.new, APP_OPTS)
    if okA then widget.app = app end
  end
  local ok, err = pcall(core.wakeup)
  if not ok then core.setStatus("wakeup error: " .. tostring(err)) end

  -- Hardware FS1-FS4 mirror the on-screen key row and act whenever this
  -- widget's page is the one on screen (screen.visible), NOT only while it
  -- holds focus: Ethos takes focus away on every RTN and after ten idle
  -- seconds, which left the keys dead. A hidden page still ignores them.
  local ok2, fs = pcall(core.pollFS)
  if ok2 and fs and widget and widget.app and widget.app.visible() then
    local ok3, err3 = pcall(widget.app.pressKey, fs)
    if not ok3 then core.setStatus("FS error: " .. tostring(err3)) end
  end
  pcall(core.timing)
  -- geometry a paint asked for (the recap graph): built here, where Ethos
  -- does not cap the instruction count, then shown on the next paint
  local okG, prepared = pcall(draw.graphPrepare)
  if okG and prepared then lcd.invalidate() end

  if widget and widget.app then
    -- Reading a list is idle time to Ethos, which drops focus after ten
    -- seconds; hold it on the scrolling screens so the wheel keeps working.
    -- Once every 5 s is plenty for a 10 s timeout.
    local now = os.time()
    if widget.app.scrolls() and lcd.hasFocus and lcd.resetFocusTimeout and lcd.hasFocus()
       and (not widget.focusHeldAt or now - widget.focusHeldAt >= 5) then
      widget.focusHeldAt = now
      pcall(lcd.resetFocusTimeout)
    end
    local ok4, need = pcall(widget.app.needsPaint)
    if not ok4 or need then lcd.invalidate() end
  else
    lcd.invalidate()
  end
end

local function widgetEvent(widget, category, value, x, y)
  if not widget or not widget.app then return false end
  if not widget.app.fits(lcd.getWindowSize()) then return false end
  if lcd.isSwiping and lcd.isSwiping() then return false end
  if lcd.hasFocus and not lcd.hasFocus() then return false end
  local ok, handled = pcall(widget.app.event, value, x, y, category)
  if not ok then
    core.setStatus("event error: " .. tostring(handled))
    return true
  end
  if handled and lcd.resetFocusTimeout then pcall(lcd.resetFocusTimeout) end
  return handled
end

local function widgetConfigure(widget)
  if not loadModules() then lcd.invalidate() return end
  local ok, err = pcall(function()
    core.init()
    config.build(screen.confirmErase)
  end)
  if not ok then
    core.setStatus("config error: " .. tostring(err))
    lcd.invalidate()
  end
end

local function widgetMenu(widget)
  return {
    { "Stats", function() if widget and widget.app then widget.app.open("stats"); lcd.invalidate() end end },
    { "Nice Flight! settings", function() widgetConfigure(widget) end },
  }
end

-- No `configure` entry on purpose (pilot feedback #1): Ethos opens a widget's
-- configure page the moment the widget is added to a screen, so the app
-- appeared to "launch on the CFG screen". Settings are one press away on the
-- CFG key and in the long-press menu below.
local function init()
  system.registerWidget({
    key       = "niceflt",
    name      = "Nice Flight!",
    create    = widgetCreate,
    paint     = widgetPaint,
    wakeup    = widgetWakeup,
    event     = widgetEvent,
    menu      = widgetMenu,
    title     = false,
  })
end

return { init = init }
