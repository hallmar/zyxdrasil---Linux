-- the scales a track can keep its notes in (the Track screen), in norns' order: a project keeps the
-- choice by its number and by its name. Each is its steps above the root, in semitones.
local S={}

S.list={
  {name="major",steps={0,2,4,5,7,9,11}},
  {name="natural minor",steps={0,2,3,5,7,8,10}},
  {name="harmonic minor",steps={0,2,3,5,7,8,11}},
  {name="melodic minor",steps={0,2,3,5,7,9,11}},
  {name="dorian",steps={0,2,3,5,7,9,10}},
  {name="phrygian",steps={0,1,3,5,7,8,10}},
  {name="lydian",steps={0,2,4,6,7,9,11}},
  {name="mixolydian",steps={0,2,4,5,7,9,10}},
  {name="locrian",steps={0,1,3,5,6,8,10}},
  {name="whole tone",steps={0,2,4,6,8,10}},
  {name="major pentatonic",steps={0,2,4,7,9}},
  {name="minor pentatonic",steps={0,3,5,7,10}},
  {name="major bebop",steps={0,2,4,5,7,8,9,11}},
  {name="altered scale",steps={0,1,3,4,6,8,10}},
  {name="dorian bebop",steps={0,2,3,4,5,7,9,10}},
  {name="mixolydian bebop",steps={0,2,4,5,7,9,10,11}},
  {name="blues scale",steps={0,3,5,6,7,10}},
  {name="diminished whole half",steps={0,2,3,5,6,8,9,11}},
  {name="diminished half whole",steps={0,1,3,4,6,7,9,10}},
  {name="neapolitan major",steps={0,1,3,5,7,9,11}},
  {name="hungarian major",steps={0,3,4,6,7,9,10}},
  {name="harmonic major",steps={0,2,4,5,7,8,11}},
  {name="hungarian minor",steps={0,2,3,6,7,8,11}},
  {name="lydian minor",steps={0,2,4,6,7,8,10}},
  {name="neapolitan minor",steps={0,1,3,5,7,8,11}},
  {name="major locrian",steps={0,2,4,5,6,8,10}},
  {name="leading whole tone",steps={0,2,4,6,8,10,11}},
  {name="six tone symmetrical",steps={0,1,4,5,8,9,11}},
  {name="balinese",steps={0,1,3,7,8}},
  {name="persian",steps={0,1,4,5,6,8,11}},
  {name="east indian purvi",steps={0,1,4,6,7,8,11}},
  {name="oriental",steps={0,1,4,5,6,9,10}},
  {name="double harmonic",steps={0,1,4,5,7,8,11}},
  {name="enigmatic",steps={0,1,4,6,8,10,11}},
  {name="overtone",steps={0,2,4,6,7,9,10}},
  {name="eight tone spanish",steps={0,1,3,4,5,6,8,10}},
  {name="prometheus",steps={0,2,4,6,9,10}},
  {name="gagaku rittsu sen pou",steps={0,2,5,7,9,10}},
  {name="in sen pou",steps={0,1,5,2,8}},
  {name="okinawa",steps={0,4,5,7,11}},
  {name="chromatic",steps={0,1,2,3,4,5,6,7,8,9,10,11}},
}

-- the names as the Track screen lists them: chromatic (no scale) first
S.names={"chromatic"}
for _,s in ipairs(S.list) do
  S.names[#S.names+1]=s.name
end

local cache={}

-- the note of the scale nearest to `note` (the lower of two as near); mode 1 is chromatic
function S.snap(note,mode,root)
  local s=S.list[(mode or 1)-1]
  if s==nil then
    return note
  end
  root=(root or 0)%12
  local key=mode*100000+root*1000+note
  local got=cache[key]
  if got==nil then
    local best,dist=nil,math.huge
    for octave=-1,11 do
      for _,step in ipairs(s.steps) do
        local n=root+octave*12+step
        if n>=root and math.abs(n-note)<dist then
          best,dist=n,math.abs(n-note)
        end
      end
    end
    got=best
    cache[key]=got
  end
  return got
end

return S
