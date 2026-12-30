-- the AUDIO IN and AUDIO OUT screens: ENTER on the Mixer's "in" or "out" strip (AUDIO OUT also CTRL+L
-- on the Mixer); ENTER, ESC or CTRL+L go back to the Mixer (zyxdrasil.lua). AUDIO OUT has everything on
-- the whole mix, as in Zyxi: the DJ filter (CTRL+SHIFT+LEFT/RIGHT on its cutoff jump to full low-pass,
-- off, full high-pass), the limiter, the sidechain and the EQ. Keys as on the FX screen (lib/fxview.lua), whose code these use.
-- The rows are params (PARAMETERS > AUDIO IN, AUDIO OUT), saved with the project and MIDI-mappable;
-- only the output level is the system param output_level (SYSTEM > LEVELS > output), not saved.
-- Levels are in dB and step as on the Mixer: 0.5 dB (SHIFT: 3 dB), -60 to +6 dB, below -60 is off.
-- AUDIO IN is stereo: one set for both sides (R follows L, its pan mirrored: "width").
local AudioPages={}

local DB_MIN,DB_MAX=-60,6
local DB_STEP={0.5,3}

-- a level row's change: d from fxview is +-1 a step, +-10 with SHIFT (big step), or an encoder's delta
local function db_change(get,set,d)
  local db=get()
  if db<DB_MIN then
    if d>0 then
      set(DB_MIN) -- from off: the first step up lands on -60
    end
    return
  end
  local step=math.abs(d)>=10 and DB_STEP[2]*(d>0 and 1 or -1) or DB_STEP[1]*d
  set(util.clamp(db+step,DB_MIN,DB_MAX))
end

local function db_text(db)
  return db<=-math.huge and "off" or string.format("%.1f dB",db)
end

local function amp_db(id)
  local amp=params:get(id)
  return amp>0 and 20*math.log(amp,10) or -math.huge
end

local function pct(v)
  return string.format("%d%%",util.round(v*100))
end

local function pan_text(v)
  if math.abs(v)<0.005 then
    return "center"
  end
  return string.format("%s %d",v<0 and "L" or "R",util.round(math.abs(v)*100))
end

-- one side's rows (lr "L" or "R"); stereo: L's params, which R follows
local function in_rows(rows,lr,stereo)
  local id=function(name) return "audioin"..name..lr end
  table.insert(rows,{id=id("amp"),key="amp",label="level",
    fmt=function() return db_text(amp_db(id("amp"))) end,
    change=function(d)
      db_change(function() return amp_db(id("amp")) end,
        function(db) params:set(id("amp"),util.clamp(10^(db/20),0,2)) end,d)
    end,
  })
  if stereo then
    -- L's pan, the other way round: -1 (L hard left, R hard right) is full width
    table.insert(rows,{id=id("pan"),key="pan",label="width",
      fmt=function(v) return string.format("%d%%",util.round(-v*100)) end,
      change=function(d) params:delta(id("pan"),-d) end,
    })
  else
    table.insert(rows,{id=id("pan"),key="pan",label="pan",fmt=pan_text})
  end
  table.insert(rows,{id=id("compressing"),key="compressing",label="ducks the mix"})
  table.insert(rows,{id=id("compressible"),key="compressible",label="ducked by sidechain"})
  table.insert(rows,{id=id("sendreverb"),key="sendreverb",label="reverb send",fmt=pct})
  table.insert(rows,{id=id("senddelay"),key="senddelay",label="delay send",fmt=pct})
  table.insert(rows,{id=id("sendflanger"),key="sendflanger",label="flanger send",fmt=pct})
end

function AudioPages.in_rows()
  local rows={{heading="stereo input"}}
  in_rows(rows,"L",true)
  return rows
end

local function ms(v)
  return string.format("%d ms",util.round(v*1000))
end

AudioPages.OUT_ROWS={
  {heading="output"},
  {id="output_level",label="level",
    fmt=function(v) return db_text(v<-99 and -math.huge or v) end,
    change=function(d)
      db_change(function() local v=params:get("output_level") return v<-99 and -math.huge or v end,
        function(db) params:set("output_level",db) end,d)
    end,
    reset=function() params:set("output_level",0) end,
  },
  {heading="dj filter"},
  {id="djf",label="cutoff",bar="center"},
  {id="djres",label="resonance"},
  {id="djtype",label="type"},
  {heading="limiter"},
  {id="limiter",label="limiter"},
  {id="limiter_ceiling",label="ceiling"},
  {id="limiter_release",label="release"},
  {heading="sidechain"},
  {id="sidechain_mult",label="amount"},
  {id="compress_thresh",label="threshold"},
  {id="compress_level",label="level"},
  {id="compress_attack",label="attack",fmt=ms},
  {id="compress_release",label="release",fmt=ms},
  {heading="eq"},
  {id="eq_low",label="low",bar="center"},
  {id="eq_mid",label="mid",bar="center"},
  {id="eq_mid_freq",label="mid freq"},
  {id="eq_high",label="high",bar="center"},
  {heading="low boost"},
  {id="lpshelf",label="frequency"},
  {id="lpgain",label="gain"},
  {heading="tape"},
  {id="tape_slow",label="slow"},
}

-- the cutoff's jump points, low to high
AudioPages.STOPS={-100,0,100}

-- CTRL+SHIFT+LEFT/RIGHT on the cutoff: the next jump point that way (none past the ends)
function AudioPages.keys(r,k,v)
  if r.id~="djf" or (k~="CTRL+SHIFT+LEFT" and k~="CTRL+SHIFT+RIGHT") then
    return false
  end
  local cur=params:get("djf")
  local to=nil
  if k=="CTRL+SHIFT+RIGHT" then
    for _,s in ipairs(AudioPages.STOPS) do
      if s>cur then to=s break end
    end
  else
    for i=#AudioPages.STOPS,1,-1 do
      if AudioPages.STOPS[i]<cur then to=AudioPages.STOPS[i] break end
    end
  end
  if to~=nil then
    params:set("djf",to)
  end
  return true
end


function AudioPages.new_in()
  return fxview_:new({
    build=AudioPages.in_rows,
    ROWS={}, -- made on first use (build)
    TITLE="AUDIO IN",
    help=function() return help_.audio_in_rows(),"HELP audio in" end,
  })
end

function AudioPages.new_out()
  return fxview_:new({
    ROWS=AudioPages.OUT_ROWS,
    TITLE="AUDIO OUT",
    help=function() return help_.audio_out_rows(),"HELP audio out" end,
    keys=AudioPages.keys,
  })
end

return AudioPages
