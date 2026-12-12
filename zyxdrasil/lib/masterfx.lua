-- the MASTER FX screen: CTRL+L on the Mixer; CTRL+L again goes back to the Mixer, ESC to the screen
-- the Mixer was opened from. Effects on the whole mix, after everything else. For now the DJ filter,
-- as on the M8: one knob from low-pass (below 0) through off (0) to high-pass (above 0).
-- The rows are params (PARAMETERS > DJ FILTER), saved with the project and MIDI-mappable.
-- Keys as on the FX screen (lib/fxview.lua), whose code this screen uses:
--   UP/DOWN, E2          select a row
--   LEFT/RIGHT, E3       change the value by one step (SHIFT: ten steps)
--   + / _                add / take off one step
--   BACKSPACE            back to the default (cutoff: off)
--   CTRL+SHIFT+LEFT/RIGHT  cutoff only: jump to the next of full low-pass (-100), off (0), full high-pass (100)
local MasterFx={}

MasterFx.ROWS={
  {heading="dj filter"},
  {id="djf",label="cutoff",bar="center"},
  {id="djres",label="resonance"},
  {id="djtype",label="type"},
}

-- the cutoff's jump points, low to high
MasterFx.STOPS={-100,0,100}

-- CTRL+SHIFT+LEFT/RIGHT on the cutoff: the next jump point that way (none past the ends)
function MasterFx.keys(r,k,v)
  if r.id~="djf" or (k~="CTRL+SHIFT+LEFT" and k~="CTRL+SHIFT+RIGHT") then
    return false
  end
  local cur=params:get("djf")
  local to=nil
  if k=="CTRL+SHIFT+RIGHT" then
    for _,s in ipairs(MasterFx.STOPS) do
      if s>cur then to=s break end
    end
  else
    for i=#MasterFx.STOPS,1,-1 do
      if MasterFx.STOPS[i]<cur then to=MasterFx.STOPS[i] break end
    end
  end
  if to~=nil then
    params:set("djf",to)
  end
  return true
end

function MasterFx.new()
  return fxview_:new({
    ROWS=MasterFx.ROWS,
    TITLE="MASTER FX",
    help=function() return help_.master_fx_rows(),"HELP master fx" end,
    keys=MasterFx.keys,
  })
end

return MasterFx
