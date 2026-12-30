-- the screen levels (0-15) every page shares: change a role here and every page follows.
-- Levels that move (fades, blinks, meters, waveforms, the CPU readout) are set where they're drawn.
look={
  bar=7,             -- title bars (and the Pattern screen's side strip)
  bar_text=0,        -- text on a title bar
  bar_text_muted=3,  -- text on a title bar when the shown track is muted
  selected=15,       -- the selected item
  content=15,        -- what a screen is about: the Pattern text, the Project grid, help keys
  header=12,         -- column headers: the Project screen's track numbers
  text=5,            -- other items and values
  label=3,           -- headings, notes, summaries
  graph=7,           -- value bars and curves that aren't selected (Mixer, FX, LFO shape)
  row_bg=2,          -- the selected row's background
  off=2,             -- muted or unavailable things, separators, scroll bars
  off_selected=6,    -- the selected item when it's unavailable (Project menu)
}

-- text that fits in room pixels: as it is, or cut with ".." in its place. keep_end: cut at the start
-- (a file or project name: its end tells them apart), else at the end. width: screen.text_extents
function look.fit(text,room,keep_end,width)
  width=width or screen.text_extents
  text=tostring(text)
  if width(text)<=room then
    return text
  end
  local n=#text-1
  while n>0 do
    local cut=keep_end and (".."..text:sub(#text-n+1)) or (text:sub(1,n)..".." )
    if width(cut)<=room then
      return cut
    end
    n=n-1
  end
  return ""
end

-- a row's value beside its label (the label drawn from x, the value right-aligned at 127), cut at its
-- start when it would come nearer than GAP pixels to the label: no value runs into its label
look.GAP=6
function look.value(x,label,value,width)
  width=width or screen.text_extents
  return look.fit(value,127-x-width(tostring(label))-look.GAP,true,width)
end

-- the text on the left of a line (a title with a name in it, a list's row) with something right-aligned
-- at 127 on the same line: cut at its end when it would come nearer than GAP pixels to it
function look.left(x,text,right,width)
  width=width or screen.text_extents
  local taken=(right~=nil and right~="") and (width(tostring(right))+look.GAP) or 0
  return look.fit(text,127-x-taken,false,width)
end
return look
