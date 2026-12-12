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
return look
