-- the lap timer of the Project screen, for playing live (from Zyxi's lua/lap.lua): a lap is the time
-- since a slot of a named row (CTRL+N) last started to play. When a slot of another named row starts
-- (at its launch point, not when it is queued), the lap is done and the next one is timed. The total
-- is all of it together. The clocks run while the song plays and wait while it is stopped; only stop
-- all (CTRL+SHIFT+ENTER) sets them to zero.
-- Shown when the Project settings' "lap timer" is on: the lap's time in the Project screen's top
-- right corner (in place of the CPU load, which comes back, blinking, from 80 %), the lap that ended
-- as a message, and the total as the Project settings row's value.
local L={}

L.total=0 -- seconds played since the last stop all
L.lap=nil -- {row=,name=,time=}: the lap that runs
L.last=nil -- the one before it, done
local seen={} -- track -> the row that was last seen playing there
local last_time=nil

function L.on()
  return params.lookup["lap_timer"]~=nil and params:get("lap_timer")==2
end

function L.reset()
  L.total=0
  L.lap=nil
  L.last=nil
  seen={}
end

-- 15 times a second (the redraw clock)
function L.tick()
  local now=util.time()
  local dt=last_time~=nil and now-last_time or 0
  last_time=now
  if tracks==nil or params:get("play")==0 then
    seen={} -- what plays when the song starts again counts as starting then
    return
  end
  L.total=L.total+dt
  if L.lap~=nil then
    L.lap.time=L.lap.time+dt
  end
  for t=1,8 do
    local row=tracks[t].CurrentPtn
    if row~=nil and patterns[track_patterns[t][row]]==nil then
      row=nil
    end
    if row~=seen[t] then
      seen[t]=row
      local name=row~=nil and row_names[row] or nil
      if name~=nil and (L.lap==nil or L.lap.row~=row) then
        L.last=L.lap
        L.lap={row=row,name=name,time=0}
        if L.last~=nil and L.on() then
          show_message(L.last.name.." "..L.text(L.last.time).." > "..name)
        end
      end
    end
  end
end

-- rows changed places on the Project screen (INSERT, CTRL+DELETE, ALT+UP/DOWN): the lap stays with
-- its row
function L.rows_moved(map)
  for t,row in pairs(seen) do
    seen[t]=map[row] or row
  end
  for _,l in ipairs({L.lap,L.last}) do
    l.row=map[l.row] or l.row
  end
end

-- 83 -> "1:23"; an hour and more: the minutes go on, "62:03"
function L.text(seconds)
  local s=math.floor(seconds or 0)
  return string.format("%d:%02d",s//60,s%60)
end

return L
