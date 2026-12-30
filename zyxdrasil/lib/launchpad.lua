-- a Novation Launchpad Pro (the first one), in its Programmer layout on its Standalone port, from
-- Zyxi's lua/launchpad.lua. It does what the monome grid does (lib/ggrid.lua), laid out for 8 by 8
-- pads with round buttons on all four sides, and runs beside a grid: marks, cursor and launches are
-- the same ones.
--
-- The norns lists each USB port of the Launchpad as a MIDI device of its own ("Launchpad Pro 1", "2",
-- "3"). The Standalone port is the second; PARAMETERS > LAUNCHPAD > port says another. It is found
-- by its name among the devices and needs none of the 16 MIDI slots; when it is in one, what it
-- sends is kept from the notes and the MIDI map (P.slot).
--
--            ▲     ▼     ◄     PLAY  Session Note  Device User
--   Shift    slots: tracks 1-8 across, the six rows of the Project screen down    ► launch the row
--   Click    slots                                                                 ►
--   Undo     slots                                                                 ►
--   Delete   slots                                                                 ►
--   Quantise slots                                                                 ►
--   Duplicate slots                                                                ►
--   Double   mute T1-T8 (as the grid's row 7)                                      .
--   Record   solo T1-T8 (as the grid's row 8)                                      .
--            RecArm Track Mute  Solo  Volume Pan   Sends  Stop
--
--   a slot pad   launch it (an empty slot stops the track; a slot that waits: its launch is taken
--                back); the screen's cursor goes there
--   ► (right)    launch that row on all 8 tracks; on the Note and Device pages: pick track 1-8, from the top
--   mute row     a pad mutes, unmutes its track: orange it sounds, grey it is muted
--   solo row     a pad solos its track, again ends it: yellow the soloed one
--   ▲ ▼          Session: scroll the rows, the Project screen with them (its six rows are the upper
--                six rows of pads); Note: an octave up, down
--   PLAY         with Shift held: start, stop (the button the Launchpad calls ►, left of Session)
--   Session, Note, Device, User, Volume   that page (Device, User, Volume again: back to Session)
--   Shift held   a slot pad marks its slot (one a track); Click launches the marked slots together
--   Click        go: the marked slots; with none marked, the slot under the cursor
--   Undo         the launches that still wait are taken back
--   Quantise     the next launch quantize (with Shift: the one before)
--   Double held  rows 1-6 are beat repeats 1-6 of the pad's track, while the pad is held
--   Sends held   row 1 delay throws, row 2 reverb throws, rows 3-6 punch knobs 1-4, while the pad is
--                held; a harder hit throws more and punches further (unless "throw velocity" is off)
--   Record Arm, Track Select, Mute, Solo, Stop held   any pad of a column: retrig hold (while held,
--                drum tracks), pick, mute, solo, stop that track. Shift + Stop: stop every track
--   User         the effects on the whole mix, a column each: the DJ filter, its resonance, the
--                delay's time, feedback and repeat tone, the reverb's decay and shimmer, the
--                flanger's level. A pad sets it; with Shift held, only while the pad is down
--   ◄, Pan, Delete, Duplicate, Record   nothing yet
--
-- Note plays the selected track, a harder hit louder (unless "note velocity" is off): each row a
-- fourth above the one under it, the root lit pink and the track's scale white; drum and oilcan
-- tracks: the lower left 4 by 4 are the digits 0-F, the lowest row first. Device: columns 1-4 are the
-- selected track's knobs, column 5 its volume, columns 6-8 the delay, reverb and flanger sends of the
-- instrument it plays. Volume: the volumes of tracks 1-8, a column each.
--
-- The lights are colours of the Launchpad's own palette. What blinks (a slot that waits, a mark, the
-- slot that plays) is blinked from here on the beat, so the Launchpad needs no MIDI clock.
local P={}

local OFF,GREY,WHITE,RED,ORANGE,YELLOW,GREEN,CYAN,BLUE,PURPLE,PINK=0,1,3,5,9,13,21,37,45,49,53
local DIM={[WHITE]=1,[RED]=7,[ORANGE]=11,[YELLOW]=15,[GREEN]=23,[CYAN]=39,[BLUE]=47,[PURPLE]=51,[PINK]=55}
local STEADY,FLASH,PULSE=0,1,2
-- the round buttons, by the controller each sends
local UP,DOWN,LEFT,PLAY,SESSION,NOTE,DEVICE,USER=91,92,93,94,95,96,97,98
local SHIFT,CLICK,UNDO,DELETE,QUANTISE,DUPLICATE,DOUBLE,RECORD=80,70,60,50,40,30,20,10
local ARM,SELECT,MUTE,SOLO,VOLUME,PAN,SENDS,STOP=1,2,3,4,5,6,7,8
local VOLUME_STEPS={-48,-27,-16,-9,-6,-3,0,3} -- a column of pads, from the bottom
local ROWS=255
local SLOT_ROWS=6 -- the Session page's rows of slots: the Project screen's
local ROW_MUTE,ROW_SOLO=7,8 -- under them
local SYSEX={0xF0,0x00,0x20,0x29,0x02,0x10} -- Novation, Launchpad Pro

P.page="session"
P.dev=nil           -- the Launchpad's port (a norns MIDI device), nil: not there
P.slot=nil          -- the MIDI slot (1-16) that port is also in, if any
local top=1         -- the Project row on the first row of pads
local held={}       -- button -> true while it is down
local pads={}       -- pad -> what it holds until it is let go: {throw=}, {punch=}, {rep=}, {retrig=}, {note=}, {fx=}
local octave=0
local leds={}       -- pad or button -> {colour, mode}, as drawn this frame
local sent={}       -- pad or button -> the colour it was last sent
local taken=nil     -- when the Launchpad was last set up
local again=0       -- how often it was sent it all again since
local RESEND={1,2,4,6}

-- the Launchpad's settings are this norns', not a project's: kept in data/zyxdrasil/meta/launchpad
-- (a line "id value" each), written when one changes
local SETTINGS={"launchpad_velocity","launchpad_throw_velocity","launchpad_dj","launchpad_port"}
local function settings_file()
  return _path.data.."zyxdrasil/meta/launchpad"
end

local function settings_write()
  os.execute("mkdir -p ".._path.data.."zyxdrasil/meta")
  local f=io.open(settings_file(),"w")
  if f==nil then
    return
  end
  for _,id in ipairs(SETTINGS) do
    f:write(id.." "..params:get(id).."\n")
  end
  f:close()
end

function P.add_params()
  params:add_group("LAUNCHPAD",4)
  params:add_option("launchpad_velocity","note velocity",{"on","off"},1)
  params:add_option("launchpad_throw_velocity","throw velocity",{"on","off"},1)
  params:add_option("launchpad_dj","dj filter",{"both","low-pass","high-pass"},1)
  params:add_option("launchpad_port","port",{"1","2","3"},2)
  local f=io.open(settings_file(),"r")
  if f~=nil then
    for line in f:lines() do
      local id,v=line:match("^(%S+) (%d+)$")
      if id~=nil and params.lookup[id]~=nil then
        params:set(id,tonumber(v),true)
      end
    end
    f:close()
  end
  for _,id in ipairs(SETTINGS) do
    if params.set_save~=nil then
      params:set_save(id,false)
    end
    params:set_action(id,settings_write)
  end
end

local function setting(id)
  return params.lookup[id]~=nil and params:get(id) or 1
end

-- the device ----------------------------------------------------------------------------

-- the Launchpad's Standalone port among the norns' MIDI devices: "launchpad pro" and the port's
-- number at the end of its name; a Launchpad listed as one device only, whatever its name ends in.
-- It needs no MIDI slot: its pads come in by the device's own event, and the lights go out to it.
local function find_device()
  local want=tostring(setting("launchpad_port"))
  local only,count=nil,0
  for _,d in pairs(midi.devices) do
    local name=string.lower(d.name or "")
    if name:find("launchpad pro",1,true) then
      count=count+1
      only=d
      if name:match("(%d+)$")==want then
        return d
      end
    end
  end
  return count==1 and only or nil
end

local function send(bytes)
  if P.dev~=nil and midi.devices[P.dev.id]==P.dev then
    P.dev:send(bytes)
  end
end

local function sysex(...)
  local m={}
  for _,b in ipairs(SYSEX) do
    m[#m+1]=b
  end
  for _,b in ipairs({...}) do
    m[#m+1]=b
  end
  m[#m+1]=0xF7
  send(m)
end

-- the layout: 3 Programmer (every pad and button is ours), 0 Note (as it starts)
local function layout(n)
  sysex(0x2C,n)
end

local function take()
  layout(3)
  sent={}
  taken=util.time()
  again=0
end

-- the script ends: the Launchpad is its own again
function P.cleanup()
  if P.dev~=nil then
    layout(0)
    P.dev.event=nil
  end
end

-- pad x (1-8 from the left), y (1-8 from the top) is note (9-y)*10+x
local function at(n)
  local x,row=n%10,n//10
  if x>=1 and x<=8 and row>=1 and row<=8 then
    return x,9-row
  end
  return nil
end

local function pad(n,colour,mode)
  leds[n]={colour or OFF,mode or STEADY}
end

local function light(x,y,colour,mode)
  pad((9-y)*10+x,colour,mode)
end

-- what plays ----------------------------------------------------------------------------

local function playing()
  return params:get("play")==1
end

local function filled(t,row)
  local n=track_patterns[t][row]
  return n~=nil and n~=0 and patterns[n]~=nil
end

local function track_playing(t)
  local tr=tracks[t]
  return playing() and tr.CurrentPtn~=nil and filled(t,tr.CurrentPtn)
end

-- the instrument a track plays (stopped: the one of its highlighted slot)
local function track_inst(t)
  local i=tracks[t]:live_inst() or tracks[t].loaded_inst
  return i~=nil and instruments[i] or nil
end

-- the Device page's columns 6 to 8: the sends of the instrument the track plays
local DEVICE_SENDS={{"send_delay",CYAN},{"send_reverb",PURPLE},{"send_flanger",YELLOW}}
local function device_send(t,k)
  local inst=track_inst(t)
  local field=DEVICE_SENDS[k][1]
  if inst==nil then
    return nil
  end
  local has=false
  for _,name in ipairs(schema.field_names(inst.type)) do
    has=has or name==field
  end
  if not has or schema.unused(inst.type,function(f) return instrument_.value(inst,f) end,field) then
    return nil
  end
  return inst,field
end

-- the first row of pads is the first row of the Project screen: the screen's six rows are the
-- Launchpad's upper six (SLOT_ROWS); under them a row of mutes and a row of solos, as on the grid
local function follow_screen()
  top=project_.view_shift()+1
end

local function scroll(d)
  project_.grid_scroll(d) -- the screen scrolls, the cursor stays on it
  follow_screen()
end

local function hex_type(t)
  local ty=tracks[t]:live_type()
  if ty==TYPE_DRUM then
    return true,15
  elseif ty==TYPE_OILCAN then
    return true,6
  elseif tracks[t]:live_kit() then
    return true,ANNAD_SLOTS-1
  end
  return false
end

-- the note a pad of the Note page plays: nil for none
local function note_at(x,y)
  local hex,last=hex_type(TP_x)
  if hex then
    local digit=(8-y)*4+(x-1)
    if x<=4 and y>=5 and digit<=last then
      return digit+1 -- digit d is note d+1
    end
    return nil
  end
  local n=36+octave*12+(8-y)*5+(x-1)
  return (n>=0 and n<=127) and n or nil
end

-- the User page: the effects on the whole mix, a column each, set by a pad (k: 1 at the bottom to 8
-- at the top). at(k): the value of pad k; level(v): the pad a value lights up to (0: none), or
-- span(v): the pads lit, from and to, and the bright one of them (the DJ filter, from the middle).
local function linear(id,lo,hi,colour)
  return {id=id,colour=colour,at=function(k) return lo+(k-1)/7*(hi-lo) end,
    level=function(v) return math.floor((v-lo)/(hi-lo)*7+0.5)+1 end}
end
local DELAY_BEATS={0.25,0.5,0.75,1,1.5,2,3,4}
-- an effect a colour: the DJ filter blue, the delay green, the reverb purple, the flanger orange
local FX={
  -- the DJ filter, as PARAMETERS > LAUNCHPAD > dj filter says:
  --   both       from the middle: the two middle pads are off, the three above cut more and more of
  --              the lows (high-pass), the three below more and more of the highs (low-pass)
  --   low-pass   the low-pass alone, all eight pads: open at the top, each pad down closes it further
  --   high-pass  the high-pass alone: off at the bottom, each pad up cuts more
  {id="djf",colour=BLUE,
    at=function(k)
      local mode=setting("launchpad_dj")
      if mode==2 then
        return -(8-k)/7*100
      elseif mode==3 then
        return (k-1)/7*100
      end
      return k<=3 and -(4-k)/3*100 or (k>=6 and (k-5)/3*100 or 0)
    end,
    span=function(v)
      local mode=setting("launchpad_dj")
      if mode==2 then
        local k=v<0 and math.max(1,math.floor(8+v/100*7+0.5)) or 8
        return 1,k,k
      elseif mode==3 then
        local k=v>0 and math.min(8,math.floor(v/100*7+0.5)+1) or 1
        return 1,k,k
      end
      if v>100/6 then
        local k=math.min(8,5+math.floor(v/100*3+0.5))
        return 4,k,k
      elseif v<-100/6 then
        local k=math.max(1,4-math.floor(-v/100*3+0.5))
        return k,5,k
      end
      return 4,5,nil -- off: the two middle pads, both bright
    end},
  linear("djres",0,100,BLUE),
  -- the delay's time, in notes at the song's tempo: a sixteenth at the bottom, an eighth, a dotted
  -- eighth, a quarter, a dotted quarter, a half, a dotted half, a whole note at the top (never past
  -- the delay's 4 s)
  {id="delay_time",colour=GREEN,at=function(k) return math.min(4,DELAY_BEATS[k]*clock.get_beat_sec()) end,
    level=function(v)
      local best,far=1,math.huge
      for k,b in ipairs(DELAY_BEATS) do
        local d=math.abs(v-math.min(4,b*clock.get_beat_sec()))
        if d<far then best,far=k,d end
      end
      return best
    end},
  linear("delay_feedback",0.001,12,GREEN),
  linear("delay_tone",0,100,GREEN),
  -- the reverb's decay: 0.4 s at the bottom, each pad about twice the one under it, 60 s at the top
  {id="decay",colour=PURPLE,at=function(k) return 0.4*(150^((k-1)/7)) end,
    level=function(v) return math.floor(math.log(math.max(v,0.4)/0.4)/math.log(150)*7+0.5)+1 end},
  linear("shimmer",0,1,PURPLE),
  linear("flanger_level",0,200,ORANGE),
}

local function fx_get(f)
  return params.lookup[f.id]~=nil and params:get(f.id) or 0
end

-- how hard a pad was hit as a depth 0-1 (a hit of 100 or more is all of it), for throws and punches
local function depth_of(velocity)
  if setting("launchpad_throw_velocity")==2 then
    return 1
  end
  return math.min(1,velocity/100)
end

-- the pads ---------------------------------------------------------------------------

local function pad_down(n,x,y,velocity)
  -- a button held with a pad of a column: that track
  if held[MUTE] then
    params:set(x.."mute",1-params:get(x.."mute"))
    return
  elseif held[SOLO] then
    toggle_solo(x)
    return
  elseif held[SELECT] then
    params:set("track",x)
    return
  elseif held[STOP] then
    tracks[x]:queue_stop()
    return
  elseif held[ARM] then
    if tracks[x]:type()==TYPE_DRUM then
      params:set(x.."activate_dnr",1)
      pads[n]={retrig=x}
    end
    return
  end
  if P.page=="session" then
    if held[DOUBLE] and y<=6 then
      pads[n]={rep=x,row=y}
      g_:repeat_key(x,y,1) -- the grid's list of held repeats: the last pressed plays, on either
    elseif held[SENDS] and y<=2 then
      local kind=y==1 and "delay" or "reverb"
      tracks[x]:throw(kind,"lp"..n,true,depth_of(velocity))
      pads[n]={throw=x,kind=kind}
    elseif held[SENDS] and y<=6 then
      tracks[x]:punch(y-2,"lp"..n,true,depth_of(velocity))
      pads[n]={punch=x,knob=y-2}
    elseif not held[DOUBLE] and not held[SENDS] then
      if y==ROW_MUTE then
        params:set(x.."mute",1-params:get(x.."mute"))
        show_message((params:get(x.."mute")==1 and "muted" or "unmuted").." track "..x)
        return
      elseif y==ROW_SOLO then
        toggle_solo(x)
        return
      end
      local row=top+y-1
      if row>ROWS then
        return -- below the last row
      end
      screens[2]:goto_slot(x,row)
      if held[SHIFT] then
        toggle_queue_mark(x,row)
      else
        queue_slot(x,row,true)
      end
    end
  elseif P.page=="note" then
    local note=note_at(x,y)
    if note~=nil then
      -- the hit's strength is the note's level: 100 plays it as written, as every hit does with
      -- "note velocity" off
      local vel=setting("launchpad_velocity")==1 and util.clamp(math.floor(velocity*1.27+0.5),1,127) or 127
      pads[n]={note=note,track=TP_x,h=tracks[TP_x]:live_on(note,vel)}
    end
  elseif P.page=="device" then
    if x<=4 then
      params:set(TP_x.."knob"..x,(8-y)/7)
    elseif x==5 then
      params:set(TP_x.."db",VOLUME_STEPS[9-y])
    else
      -- a send of the track's instrument: none at the bottom, all of it at the top. It is the
      -- instrument's own row, so it stays, and every track that plays the instrument has it
      local inst,field=device_send(TP_x,x-5)
      if inst~=nil then
        instrument_.set_value(inst,field,(8-y)/7)
      end
    end
  elseif P.page=="volume" then
    params:set(x.."db",VOLUME_STEPS[9-y])
  elseif P.page=="user" then
    -- a column an effect of the whole mix: the pad sets it; with Shift held only while the pad is down
    local f=FX[x]
    if f and params.lookup[f.id]~=nil then
      if held[SHIFT] then
        pads[n]={fx=f.id,was=params:get(f.id)}
      end
      params:set(f.id,f.at(9-y))
    end
  end
end

-- what a pad held is let go, whatever page it is by now and whatever button is still down
local function pad_up(n)
  local h=pads[n]
  if h==nil then
    return
  end
  pads[n]=nil
  if h.fx~=nil then
    params:set(h.fx,h.was)
  elseif h.note~=nil then
    tracks[h.track]:live_off(h.h)
  elseif h.punch~=nil then
    tracks[h.punch]:punch(h.knob,"lp"..n,false)
  elseif h.throw~=nil then
    tracks[h.throw]:throw(h.kind,"lp"..n,false)
  elseif h.retrig~=nil then
    params:set(h.retrig.."activate_dnr",0)
  elseif h.rep~=nil then
    g_:repeat_key(h.rep,h.row,0)
  end
end

local function button(cc,down)
  held[cc]=down or nil
  if not down then
    return
  end
  if cc%10==9 and cc>=19 and cc<=89 then
    -- the ► beside a row of pads
    if P.page=="session" then
      local row=top+(9-cc//10)-1
      if row<=ROWS and 9-cc//10<=SLOT_ROWS then
        for t=1,8 do
          tracks[t]:playPtn(row)
        end
      end
    elseif P.page=="note" or P.page=="device" then
      params:set("track",9-cc//10) -- the pages of one track: the buttons pick it, track 1 at the top
    end
  elseif cc==UP or cc==DOWN then
    if P.page=="note" then
      octave=util.clamp(octave+(cc==UP and 1 or -1),-3,4)
    else
      scroll(cc==UP and -1 or 1)
    end
  elseif cc==PLAY then
    if held[SHIFT] then
      if playing() then
        stop()
      else
        play()
      end
    end
  elseif cc==SESSION then
    P.page="session"
  elseif cc==NOTE then
    P.page="note"
  elseif cc==DEVICE then
    P.page=P.page=="device" and "session" or "device"
  elseif cc==USER then
    P.page=P.page=="user" and "session" or "user"
  elseif cc==VOLUME then
    P.page=P.page=="volume" and "session" or "volume"
  elseif cc==CLICK then
    if next(queue_marks)~=nil then
      queue_marked()
    else
      queue_slot(TP_x,TP_y,true)
    end
  elseif cc==UNDO then
    local n=0
    for t=1,8 do
      if playing() and tracks[t]:unqueue() then
        n=n+1
      end
    end
    show_message(n>0 and (n.." launch"..(n==1 and "" or "es").." taken back") or "no launch waits")
  elseif cc==QUANTISE then
    params:delta("launch_quant",held[SHIFT] and -1 or 1)
    show_message("launch quantize: "..params:string("launch_quant"))
  elseif cc==STOP and held[SHIFT] then
    stop_all()
  end
end

-- what the Launchpad sent: a pad (a note, its velocity 0 when let go) or a round button (a controller)
function P.input(data)
  if autosave_busy~=nil then
    autosave_busy() -- no recovery copy is written while the pads are played
  end
  local status,d1,d2=data[1] or 0,data[2] or 0,data[3] or 0
  local kind=status&0xF0
  if kind==0x90 or kind==0x80 then
    local x,y=at(d1)
    if x==nil then
      return
    end
    if kind==0x90 and d2>0 then
      pad_down(d1,x,y,d2)
    else
      pad_up(d1)
    end
  elseif kind==0xB0 then
    button(d1,d2>0)
  end
end

-- the lights -------------------------------------------------------------------

local function column(x,level,colour)
  for y=1,8 do
    local on=(9-y)<=level
    light(x,y,on and ((9-y)==level and colour or DIM[colour]) or OFF)
  end
end

local function volume_level(t)
  local db=params:get(t.."db")
  local level=0
  for k=1,8 do
    if db>=VOLUME_STEPS[k]-0.01 then
      level=k
    end
  end
  return level
end

local function session_draw()
  for y=1,8 do
    local row=top+y-1
    local any=false
    for t=1,8 do
      local tr=tracks[t]
      local has=y<=SLOT_ROWS and row<=ROWS and filled(t,row)
      any=any or has
      local n=(9-y)*10+t
      local c,mode=OFF,STEADY
      if held[DOUBLE] and y<=6 then
        c=pads[n]~=nil and ORANGE or (track_playing(t) and DIM[ORANGE] or OFF)
      elseif held[SENDS] and y<=2 then
        local base=y==1 and CYAN or PURPLE
        c=pads[n]~=nil and base or DIM[base]
      elseif held[SENDS] and y<=6 then
        c=pads[n]~=nil and ORANGE or (tr:knob_position(y-2)~=nil and DIM[ORANGE] or OFF)
      elseif held[MUTE] then
        c=params:get(t.."mute")==1 and OFF or WHITE
      elseif held[SOLO] then
        c=solo_track==t and YELLOW or GREY
      elseif held[SELECT] then
        c=TP_x==t and WHITE or GREY
      elseif held[STOP] then
        c=track_playing(t) and RED or OFF
      elseif held[ARM] then
        c=tr:type()==TYPE_DRUM and (params:get(t.."activate_dnr")==1 and ORANGE or GREY) or OFF
      elseif y==ROW_MUTE then
        c=params:get(t.."mute")==1 and GREY or ORANGE
      elseif y==ROW_SOLO then
        c=solo_track==t and YELLOW or DIM[YELLOW]
      elseif queue_marks[t]==row then
        c,mode=WHITE,FLASH
      elseif tr.queuedRow==row or (not playing() and tr.CurrentPtn==row and has) then
        -- it waits, or (stopped) it is where the track starts from: blinks, like on the screen
        c,mode=has and WHITE or RED,FLASH
      elseif playing() and tr.CurrentPtn==row and has then
        c,mode=GREEN,PULSE
      elseif has then
        c=params:get(t.."mute")==1 and GREY or WHITE
      end
      light(t,y,c,mode)
    end
    pad((9-y)*10+9,any and WHITE or OFF)
  end
end

local function note_draw()
  local mode=params:get(TP_x.."scale_mode")
  local root=params:get(TP_x.."root_note")
  local hex=hex_type(TP_x)
  for y=1,8 do
    for x=1,8 do
      local n=note_at(x,y)
      local c=OFF
      if pads[(9-y)*10+x]~=nil then
        c=GREEN
      elseif n~=nil and hex then
        c=ORANGE
      elseif n~=nil and mode>1 then
        c=(n%12==root%12) and PINK or (scales_.snap(n,mode,root)==n and WHITE or OFF)
      elseif n~=nil then
        c=(n%12==0) and PINK or GREY -- no scale: every C
      end
      light(x,y,c)
    end
  end
end

local function device_draw()
  for k=1,4 do
    local pos=tracks[TP_x]:knob_position(k)
    if pos~=nil then
      column(k,math.floor(params:get(TP_x.."knob"..k)*7+0.5)+1,ORANGE)
    else
      column(k,0,ORANGE)
    end
  end
  column(5,volume_level(TP_x),GREEN)
  for k=1,3 do
    local inst,field=device_send(TP_x,k)
    if inst~=nil then
      column(5+k,math.floor(instrument_.value(inst,field)*7+0.5)+1,DEVICE_SENDS[k][2])
    else
      column(5+k,0,GREY)
    end
  end
end

local function volume_draw()
  for t=1,8 do
    column(t,volume_level(t),params:get(t.."mute")==1 and WHITE or GREEN)
  end
end

local function user_draw()
  for x=1,8 do
    local f=FX[x]
    -- lit from the bottom up to the value, its pad bright; the DJ filter from the middle (span)
    local lo,hi,tip=1,0,nil
    if f and params.lookup[f.id]~=nil then
      if f.span~=nil then
        lo,hi,tip=f.span(fx_get(f))
      else
        hi=util.clamp(f.level(fx_get(f)),0,8)
        lo,tip=1,hi
      end
    end
    for y=1,8 do
      local k=9-y
      light(x,y,(f and k>=lo and k<=hi) and ((tip==nil or k==tip) and f.colour or DIM[f.colour]) or OFF)
    end
  end
end

local DRAWS={session=session_draw,note=note_draw,device=device_draw,volume=volume_draw,user=user_draw}

local function draw()
  follow_screen()
  leds={}
  DRAWS[P.page]()
  if P.page=="note" or P.page=="device" then
    for t=1,8 do
      pad((9-t)*10+9,t==TP_x and WHITE or GREY)
    end
  elseif P.page~="session" then
    for t=1,8 do
      pad((9-t)*10+9,OFF)
    end
  end
  local blink=clock.get_beats()%1<0.5
  pad(UP,GREY)
  pad(DOWN,GREY)
  pad(PLAY,playing() and (blink and GREEN or DIM[GREEN]) or (held[SHIFT] and WHITE or GREY))
  pad(SESSION,P.page=="session" and WHITE or GREY)
  pad(NOTE,P.page=="note" and WHITE or GREY)
  pad(DEVICE,P.page=="device" and WHITE or GREY)
  pad(USER,P.page=="user" and WHITE or GREY)
  pad(VOLUME,P.page=="volume" and WHITE or GREY)
  pad(SHIFT,held[SHIFT] and WHITE or GREY)
  pad(CLICK,next(queue_marks)~=nil and WHITE or GREY,next(queue_marks)~=nil and FLASH or STEADY)
  local waits=false
  for t=1,8 do
    waits=waits or (playing() and tracks[t].queuedRow~=nil)
  end
  pad(UNDO,waits and WHITE or GREY)
  pad(QUANTISE,GREY)
  for _,b in ipairs({DOUBLE,SENDS,ARM,SELECT,MUTE,SOLO,STOP}) do
    pad(b,held[b] and WHITE or GREY)
  end
end

-- the colour a light has right now: flashing is on and off on the beat, pulsing bright and dim
local function colour_now(l)
  if l==nil then
    return OFF
  end
  local c,mode=l[1],l[2]
  if mode==STEADY or c==OFF then
    return c
  end
  local first=clock.get_beats()%1<0.5
  if mode==FLASH then
    return first and c or OFF
  end
  return first and c or (DIM[c] or c)
end

-- 30 times a second: find the Launchpad, draw, and send the lights that changed (all of them in one
-- message: 0Ah takes pairs of light and colour)
function P.tick()
  local dev=find_device()
  if dev~=P.dev then
    -- unplugged: what it held is let go
    for n in pairs(pads) do
      pad_up(n)
    end
    held={}
    if P.dev~=nil then
      P.dev.event=nil
    end
    P.dev=dev
    if dev~=nil then
      dev.event=function(data)
        local ok,err=pcall(P.input,data)
        if not ok then
          print("launchpad: "..tostring(err))
        end
      end
      take()
    end
  end
  P.slot=P.dev~=nil and P.dev.port or nil
  if P.dev==nil or tracks==nil or screens==nil or screens[2]==nil then
    return
  end
  -- a Launchpad that was just plugged in is still starting (its own lights run for a few seconds)
  -- and loses what it is sent meanwhile: the layout and every light go to it again 1, 2, 4 and 6
  -- seconds on
  if again<#RESEND and util.time()-taken>=RESEND[again+1] then
    again=again+1
    layout(3)
    sent={}
  end
  draw()
  local m={}
  for n=1,98 do
    local col,row=n%10,n//10
    local is_pad=row>=1 and row<=8 and col>=1 and col<=8
    local is_button=not is_pad and not ((row==0 or row==9) and (col==0 or col==9))
    if is_pad or is_button then
      local c=colour_now(leds[n])
      if sent[n]~=c then
        sent[n]=c
        m[#m+1]=n
        m[#m+1]=c
      end
    end
  end
  if #m>0 then
    sysex(0x0A,table.unpack(m))
  end
end

-- the Project rows on its pads, first and last, while a Launchpad is there; else nil
function P.window()
  if P.dev==nil then
    return nil
  end
  return top,top+SLOT_ROWS-1
end

function P.init()
  clock.run(function()
    while true do
      clock.sleep(1/30)
      local ok,err=pcall(P.tick)
      if not ok then
        print("launchpad: "..tostring(err))
      end
    end
  end)
end

return P
