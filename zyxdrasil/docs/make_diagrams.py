#!/usr/bin/env python3
"""Draws the controller diagrams: docs/zyxdrasil-grid.{odg,pdf} and docs/zyxdrasil-launchpad.{odg,pdf}.

Run it from anywhere:   python3 docs/make_diagrams.py
It needs LibreOffice (soffice) to turn the drawings into .odg and .pdf. Every pad is an editable
shape, so the .odg files can also be changed by hand in LibreOffice Draw; this script overwrites them.

The layouts follow lib/ggrid.lua and lib/launchpad.lua. When a pad's job changes there, change the
page functions below (grid_* and lp_*) and run this again.
"""
import os
import shutil
import subprocess
import sys
import tempfile
from xml.sax.saxutils import escape

HERE = os.path.dirname(os.path.abspath(__file__))

# what a pad is for -> its fill. The same on both controllers.
C = dict(
    slot="#d9d9d9", row="#bfbfbf", mod="#f4b183", hold="#c5b0d5", page="#9dc3e6", active="#2e75b6",
    mute="#a9d18e", stop="#f8a5a5", solo="#ffe699", track="#ffe699", retrig="#e2a6d8", vel="#ffd966",
    note="#f2f2f2", root="#d0d0d0", knob="#8fd3c9", vol="#7fb3d5", repeat="#f8cbad",
    delay="#a6dbe4", reverb="#d9b8f0", flanger="#ffe699", digit="#f4b183",
)
WHITE_TEXT = {C["active"]}
NS = ('xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" '
      'xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0" '
      'xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" '
      'xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0" '
      'xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0" '
      'xmlns:svg="urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0"')


class Doc:
    """A drawing of several pages, written as a flat OpenDocument drawing."""

    def __init__(self):
        self.fills = {}
        self.pages = []

    def fill_style(self, fill):
        if fill not in self.fills:
            self.fills[fill] = "pad%d" % (len(self.fills) + 1)
        return self.fills[fill]

    def page(self, name):
        self.pages.append((name, []))

    def add(self, xml):
        self.pages[-1][1].append(xml)

    def shape(self, kind, name, x, y, w, h, lines, fill=None, size="pt75"):
        """A pad (kind "rect") or a round button (kind "ellipse"). fill None: a pad with no job, dashed."""
        st = "none" if fill is None else self.fill_style(fill)
        tx = size + ("w" if fill in WHITE_TEXT else "")
        ps = "".join('<text:p text:style-name="c"><text:span text:style-name="%s">%s</text:span></text:p>' % (tx, escape(l))
                     for l in lines)
        extra = ' draw:corner-radius="0.18cm"' if kind == "rect" else ""
        self.add('<draw:%s draw:name="%s" draw:style-name="%s" svg:width="%.2fcm" svg:height="%.2fcm" svg:x="%.2fcm" svg:y="%.2fcm"%s>%s</draw:%s>'
                 % (kind, escape(name), st, w, h, x, y, extra, ps, kind))

    def text(self, x, y, w, h, lines, style, para="l"):
        ps = "".join('<text:p text:style-name="%s"><text:span text:style-name="%s">%s</text:span></text:p>' % (para, style, escape(l))
                     for l in lines)
        self.add('<draw:frame draw:style-name="txt" svg:width="%.2fcm" svg:height="%.2fcm" svg:x="%.2fcm" svg:y="%.2fcm"><draw:text-box>%s</draw:text-box></draw:frame>'
                 % (w, h, x, y, ps))

    def xml(self):
        pad = ('draw:textarea-horizontal-align="center" draw:textarea-vertical-align="middle" draw:auto-grow-height="false" '
               'draw:auto-grow-width="false" fo:wrap-option="no-wrap" fo:padding-top="0.02cm" fo:padding-bottom="0.02cm" '
               'fo:padding-left="0.02cm" fo:padding-right="0.02cm"')
        auto = ['<style:style style:name="dp" style:family="drawing-page"/>',
                '<style:style style:name="txt" style:family="graphic" style:parent-style-name="standard"><style:graphic-properties '
                'draw:stroke="none" draw:fill="none" draw:textarea-vertical-align="top" draw:auto-grow-height="false" fo:wrap-option="wrap" '
                'fo:padding-top="0cm" fo:padding-bottom="0cm" fo:padding-left="0cm" fo:padding-right="0cm"/></style:style>',
                '<style:style style:name="none" style:family="graphic" style:parent-style-name="standard"><style:graphic-properties '
                'draw:stroke="dash" draw:stroke-dash="dash1" svg:stroke-width="0.03cm" svg:stroke-color="#7f7f7f" draw:fill="solid" '
                'draw:fill-color="#ffffff" %s/></style:style>' % pad]
        for fill, name in self.fills.items():
            auto.append('<style:style style:name="%s" style:family="graphic" style:parent-style-name="standard"><style:graphic-properties '
                        'draw:stroke="solid" svg:stroke-width="0.03cm" svg:stroke-color="#7f7f7f" draw:fill="solid" draw:fill-color="%s" %s/></style:style>'
                        % (name, fill, pad))
        auto.append('<style:style style:name="c" style:family="paragraph"><style:paragraph-properties fo:text-align="center"/></style:style>')
        auto.append('<style:style style:name="l" style:family="paragraph"><style:paragraph-properties fo:margin-top="0cm" fo:margin-bottom="0.1cm" fo:text-align="start"/></style:style>')

        def tstyle(name, size, color, bold=False):
            auto.append('<style:style style:name="%s" style:family="text"><style:text-properties fo:color="%s" style:font-name="Liberation Sans" '
                        'fo:font-family="\'Liberation Sans\'" fo:font-size="%spt"%s/></style:style>'
                        % (name, color, size, ' fo:font-weight="bold"' if bold else ""))
        tstyle("title", 18, "#000000", True)
        tstyle("sub", 9, "#595959")
        tstyle("num", 8, "#7f7f7f")
        tstyle("legend", 9, "#000000")
        tstyle("pt75", 7.5, "#222222", True)
        tstyle("pt75w", 7.5, "#ffffff", True)
        tstyle("pt65", 6.5, "#222222", True)
        tstyle("pt65w", 6.5, "#ffffff", True)
        pages = "".join('<draw:page draw:name="%s" draw:style-name="dp" draw:master-page-name="Default">%s</draw:page>' % (escape(n), "".join(e))
                        for n, e in self.pages)
        return ('<?xml version="1.0" encoding="UTF-8"?>\n<office:document %s office:version="1.3" office:mimetype="application/vnd.oasis.opendocument.graphics">'
                '<office:font-face-decls><style:font-face style:name="Liberation Sans" svg:font-family="\'Liberation Sans\'" style:font-family-generic="swiss"/></office:font-face-decls>'
                '<office:styles><draw:stroke-dash draw:name="dash1" draw:style="rect" draw:dots1="1" draw:dots1-length="0.1cm" draw:distance="0.08cm"/>'
                '<style:style style:name="standard" style:family="graphic"><style:graphic-properties draw:stroke="none" draw:fill="none"/></style:style></office:styles>'
                '<office:automatic-styles><style:page-layout style:name="PM0"><style:page-layout-properties fo:margin-top="0cm" fo:margin-bottom="0cm" '
                'fo:margin-left="0cm" fo:margin-right="0cm" fo:page-width="29.7cm" fo:page-height="21cm" style:print-orientation="landscape"/></style:page-layout>%s</office:automatic-styles>'
                '<office:master-styles><style:master-page style:name="Default" style:page-layout-name="PM0" draw:style-name="dp"/></office:master-styles>'
                '<office:body><office:drawing>%s</office:drawing></office:body></office:document>\n') % (NS, "".join(auto), pages)

    def write(self, base):
        """base: the path without an extension. Writes base.odg and base.pdf."""
        soffice = shutil.which("soffice") or shutil.which("libreoffice")
        if soffice is None:
            sys.exit("LibreOffice (soffice) is needed to write the .odg and .pdf files")
        with tempfile.TemporaryDirectory() as tmp:
            src = os.path.join(tmp, os.path.basename(base) + ".fodg")
            with open(src, "w", encoding="utf-8") as f:
                f.write(self.xml())
            profile = "-env:UserInstallation=file://" + os.path.join(tmp, "profile")
            for ext in ("odg", "pdf"):
                subprocess.run([soffice, profile, "--headless", "--convert-to", ext, "--outdir", tmp, src],
                               check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                shutil.move(os.path.join(tmp, os.path.basename(base) + "." + ext), base + "." + ext)
                print("wrote", base + "." + ext)


# ------------------------------------------------------------------------------------------
# the grid: 16 by 8 pads, the legend under them (lib/ggrid.lua)

GX, GY, GP, GS = 1.85, 2.55, 1.66, 1.5  # left, top, pitch, pad size (cm)
GRID_SUB = "Columns 15-16, rows 1 and 4-6 are the same on every page: SHIFT, PLAY and the page buttons (KNOB, MIXER, NOTE)."


def grid_page(doc, title, pads, legend, sub=GRID_SUB):
    """pads: (column, row) -> (lines, fill). Pads not named are drawn as having no job."""
    doc.page(title)
    doc.text(GX, 0.75, 24, 1, ["zyxdrasil grid: " + title], "title")
    doc.text(GX, 1.55, 26, 0.6, [sub], "sub")
    for x in range(1, 17):
        doc.text(GX + (x - 1) * GP, 2.1, GS, 0.4, [str(x)], "num", "c")
    for y in range(1, 9):
        doc.text(1.1, GY + (y - 1) * GP + 0.55, 0.6, 0.4, [str(y)], "num", "c")
        for x in range(1, 17):
            lines, fill = pads.get((x, y), ([], None))
            doc.shape("rect", "pad %d,%d" % (x, y), GX + (x - 1) * GP, GY + (y - 1) * GP, GS, GS, lines, fill)
    doc.text(GX, 16.18, 26.4, 4.4, legend, "legend")


def grid_common(pads, active=None):
    """SHIFT, PLAY and the page buttons: the same on every page. active: the page (or held key) shown dark."""
    pads[(15, 1)] = (["SHIFT"], C["active"] if active == "SHIFT" else C["mod"])
    pads[(16, 1)] = (["PLAY"], C["mod"])
    for row, name in ((4, "KNOB"), (5, "MIXER"), (6, "NOTE")):
        pads[(15, row)] = ([name], C["active"] if active == name else C["page"])


def grid_launcher(slot, active=None):
    """The launcher's pads. slot(t, r): the lines and fill of the slot pad of track t, row r."""
    pads = {}
    for r in range(1, 7):
        for t in range(1, 9):
            pads[(t, r)] = slot(t, r)
        pads[(9, r)] = (["row", "launch"], C["row"])
    for t in range(1, 9):
        pads[(t, 7)] = (["mute", "T%d" % t], C["mute"])
        pads[(t, 8)] = (["solo", "T%d" % t], C["solo"])
        pads[(8 + t, 7)] = (["stop", "T%d" % t], C["stop"])
        pads[(8 + t, 8)] = (["retrig", "T%d" % t], C["retrig"])
    grid_common(pads, active)
    pads[(15, 2)] = (["MARK"], C["hold"])
    pads[(15, 3)] = (["THROW"], C["active"] if active == "THROW" else C["hold"])
    pads[(16, 2)] = (["GO"], C["hold"])
    pads[(16, 3)] = (["UP"], C["hold"])
    pads[(16, 4)] = (["DOWN"], C["hold"])
    return pads


def grid_doc():
    doc = Doc()

    grid_page(doc, "Launcher", grid_launcher(lambda t, r: (["T%d" % t, "slot"], C["slot"])), [
        "slot: tap to queue it (an empty slot queues a stop); a tap on a slot whose launch still waits takes it back. Hold MARK + tap: mark it; GO queues the marks.",
        "Rows 1-6 are the rows the Project screen shows; UP / DOWN scroll them (held: keep scrolling).",
        "row launch (column 9): queue that row on all 8 tracks.",
        "SHIFT held: the slots are beat repeats (next page). THROW held: the slots are FX throws and knob punches (the page after).",
        "mute / solo: toggle. stop: only with SHIFT held (a tap alone shows a hint). retrig: held = retrig hold (drum tracks).",
        "PLAY: play / stop, only with SHIFT held (a tap alone shows a hint).",
        "KNOB / MIXER / NOTE: go to that page; the lit one goes back here. A hold ends when let go, whatever page is shown.",
    ])

    grid_page(doc, "Launcher, SHIFT held", grid_launcher(lambda t, r: (["T%d" % t, "repeat %d" % r], C["repeat"]), "SHIFT"), [
        "While SHIFT is held the slot pads are beat repeats: column = track, row = that track's repeat 1-6.",
        "Hold a pad: the track repeats a slice of that length. Let go: it is back where it would have been by then.",
        "The lengths are the track's repeat 1-6 on the Track screen (at first 1, 1/2, 1/3, 1/4, 1/6 and 1/8 of a beat), with its repeat decay and repeat pitch.",
        "The repeat pads stay while one is held, so letting go of SHIFT does not end a repeat. Two held on one track: the last pressed plays.",
        "Lit: dim while the track plays, bright while held.",
        "stop T1-T8 and PLAY work only now, with SHIFT held. The other pads are as on the Launcher.",
    ])

    def throw_slot(t, r):
        if r == 1:
            return (["T%d" % t, "delay"], C["delay"])
        if r == 2:
            return (["T%d" % t, "reverb"], C["reverb"])
        return (["T%d" % t, "punch K%d" % (r - 2)], C["knob"])
    grid_page(doc, "Launcher, THROW held", grid_launcher(throw_slot, "THROW"), [
        "While THROW is held the slot pads are FX throws and knob punches: column = track.",
        "Row 1 delay throw, row 2 reverb throw: while the pad is held the track's send opens to the throw level (FX screen: delay throw, reverb throw). Let go: back to the instrument's send.",
        "Rows 3-6 punch knobs 1-4: while the pad is held the knob's field jumps to the instrument's punch value (the knob's punch row on the Instrument screen).",
        "The throw pads stay while one is held, so letting go of THROW does not end a throw or a punch.",
        "Lit: dim while the track plays, bright while held.",
        "The other pads are as on the Launcher.",
    ])

    names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    pads = {}
    velocities = [127, 111, 95, 79, 63, 31, 15, 1]
    for y in range(1, 9):
        for x in range(1, 13):
            pads[(x, y)] = (["%s%d" % (names[x - 1], 9 - y)], C["root"] if x == 1 else C["note"])
        pads[(13, y)] = (["vel", str(velocities[y - 1])], C["vel"])
        pads[(14, y)] = (["track", str(y)], C["track"])
    grid_common(pads, "NOTE")
    pads[(15, 7)] = (["STAG"], C["hold"])
    pads[(15, 8)] = (["ORTH"], C["hold"])
    pads[(16, 3)] = (["OCT", "up"], C["hold"])
    pads[(16, 4)] = (["OCT", "down"], C["hold"])
    grid_page(doc, "Note page", pads, [
        "notes (columns 1-12) play the selected track live, with its instrument, transpose and scale. A note lasts while the pad is held (drum, oilcan and a few others play their length).",
        "ORTH (shown): each row an octave C-B, the top row highest. STAG: like a piano, a row of sharps over a row of naturals.",
        "Drum, oilcan and kit tracks: rows 1-2, columns 1-8 are the pattern digits 0-F (oilcan 0-6).",
        "vel (column 13): the pads' velocity, 127 at the top to 1 at the bottom. track (column 14): the track played (CTRL+1-8).",
        "OCT up / down: move every row an octave (-3 to +3). Layout, velocity and octave are saved with the project.",
        "Lit: C bright, notes in the track's scale dim, notes outside it faint, held pads full.",
        "SHIFT + PLAY: play / stop. KNOB / MIXER: that page; NOTE (lit): back to the launcher.",
    ])

    volumes = ["-48", "-36", "-27", "-21", "-16", "-12", "-9", "-6", "-3", "0 dB", "+3", "+6"]
    pads = {}
    for k in range(1, 5):
        for x in range(1, 13):
            pads[(x, k)] = (["K%d" % k, "%d%%" % round((x - 1) / 11 * 100)], C["knob"])
    for x in range(1, 13):
        pads[(x, 5)] = (["vol", volumes[x - 1]], C["vol"])
    for y in range(1, 9):
        pads[(14, y)] = (["track", str(y)], C["track"])
    grid_common(pads, "KNOB")
    grid_page(doc, "Knob page", pads, [
        "K1-K4: knobs 1-4 of the selected track (the same knobs as the arc, the Mixer and MIDI). A tap sets the knob there.",
        "vol: the track's volume in dB. The screen shows what each tap did.",
        "SHIFT held: the two end pads (columns 1 and 12) move a knob 1 % or the volume 0.5 dB down / up.",
        "Lit up to the live value, the pad at the value bright; a knob with nothing to do on this instrument is dark.",
        "track (column 14): the track the page sets (CTRL+1-8).",
        "SHIFT + PLAY: play / stop. MIXER / NOTE: that page; KNOB (lit): back to the launcher.",
    ])

    pads = {}
    for t in range(1, 9):
        for x in range(1, 13):
            pads[(x, t)] = (["T%d" % t, volumes[x - 1]], C["vol"])
    grid_common(pads, "MIXER")
    grid_page(doc, "Mixer page", pads, [
        "Rows 1-8: the volumes of tracks 1-8, in dB. A tap sets the track's volume there.",
        "SHIFT held: the two end pads (columns 1 and 12) move that track's volume 0.5 dB down / up.",
        "Lit up to the track's volume, the pad at the value bright; a muted track's row is dim.",
        "SHIFT + PLAY: play / stop. KNOB / NOTE: that page; MIXER (lit): back to the launcher.",
    ])
    return doc


# ------------------------------------------------------------------------------------------
# the Launchpad Pro: 8 by 8 pads with round buttons on all four sides, the legend beside it
# (lib/launchpad.lua)

LX, LY, LP, LS, LB = 1.3, 2.35, 1.5, 1.38, 1.24  # left, top, pitch, pad size, button size (cm)
LP_SUB = "Novation Launchpad Pro (the first one), Programmer layout. Round buttons: the name printed on the Launchpad, and under it what it does here."


def lp_buttons(page, held=None, right=None, up_down=("scroll", "scroll")):
    """The round buttons. page: the page button shown dark. held: a button shown dark because it is held.
    right: the eight buttons beside the rows, from the top, as (lines, fill), None for one with no job."""
    def fill(name, colour):
        return C["active"] if name in (page, held) else colour
    top = [(["▲", up_down[0]], C["hold"]), (["▼", up_down[1]], C["hold"]), (["◄"], None), (["►", "PLAY"], C["mod"]),
           (["Session"], fill("Session", C["page"])), (["Note"], fill("Note", C["page"])),
           (["Device"], fill("Device", C["page"])), (["User"], fill("User", C["page"]))]
    left = [(["Shift"], fill("Shift", C["mod"])), (["Click", "go"], C["hold"]), (["Undo", "unqueue"], C["hold"]), (["Delete"], None),
            (["Quantise", "quant"], C["hold"]), (["Duplicate"], None), (["Double", "repeats"], fill("Double", C["hold"])), (["Record"], None)]
    bottom = [(["Rec Arm", "retrig"], C["retrig"]), (["Track", "select"], C["track"]), (["Mute"], C["mute"]), (["Solo"], C["solo"]),
              (["Volume"], fill("Volume", C["page"])), (["Pan"], None), (["Sends", "throws"], fill("Sends", C["hold"])), (["Stop"], C["stop"])]
    return top, left, bottom, right or [None] * 8


def lp_page(doc, title, pads, buttons, legend):
    """pads: (column, row from the top) -> (lines, fill)."""
    doc.page(title)
    doc.text(LX, 0.75, 27, 1, ["zyxdrasil Launchpad: " + title], "title")
    doc.text(LX, 1.55, 27, 0.6, [LP_SUB], "sub")
    top, left, bottom, right = buttons
    off = (LP - LB) / 2

    def button(name, cx, cy, spec):
        lines, fill = spec if spec is not None else ([], None)
        doc.shape("ellipse", name, LX + cx * LP + off, LY + cy * LP + off, LB, LB, lines, fill, "pt65")
    for i in range(8):
        button("top %d" % (i + 1), i + 1, 0, top[i])
        button("left %d" % (i + 1), 0, i + 1, left[i])
        button("right %d" % (i + 1), 9, i + 1, right[i])
        button("bottom %d" % (i + 1), i + 1, 9, bottom[i])
    padoff = (LP - LS) / 2
    for y in range(1, 9):
        for x in range(1, 9):
            lines, fill = pads.get((x, y), ([], None))
            doc.shape("rect", "pad %d,%d" % (x, y), LX + x * LP + padoff, LY + y * LP + padoff, LS, LS, lines, fill)
    doc.text(LX + 10 * LP + 0.6, LY + 0.1, 29.7 - (LX + 10 * LP + 0.6) - 0.9, 17.5, legend, "legend")


LP_ROW_LAUNCH = [(["►", "row"], C["row"])] * 6 + [None, None]
LP_TRACKS = [(["►", "track %d" % t], C["track"]) for t in range(1, 9)]
LP_EVERY_PAGE = ("Rec Arm, Track, Mute, Solo or Stop held, with any pad of a column: retrig hold (drum tracks, while the pad is held), "
                 "select, mute, solo, stop that track. This works on every page.")


def lp_session(slot):
    pads = {}
    for r in range(1, 7):
        for t in range(1, 9):
            pads[(t, r)] = slot(t, r)
    if slot(1, 1)[1] == C["slot"]:  # the mute and solo rows work only with neither Double nor Sends held
        for t in range(1, 9):
            pads[(t, 7)] = (["mute", "T%d" % t], C["mute"])
            pads[(t, 8)] = (["solo", "T%d" % t], C["solo"])
    return pads


def launchpad_doc():
    doc = Doc()

    lp_page(doc, "Session", lp_session(lambda t, r: (["T%d" % t, "slot"], C["slot"])), lp_buttons("Session", right=LP_ROW_LAUNCH), [
        "slot: launch it (an empty slot stops the track; a slot whose launch still waits: it is taken back). The screen's cursor goes there.",
        "Rows 1-6 are the rows the Project screen shows; ▲ ▼ scroll them.",
        "► beside a row: launch that row on all 8 tracks.",
        "mute row, solo row: toggle that track.",
        "Shift held + slot: mark it (one a track). Click: launch the marked slots together; with none marked, the slot under the cursor.",
        "Undo: the launches that still wait are taken back. Quantise: the next launch quantize (with Shift: the one before).",
        "Shift + PLAY: start / stop. Shift + Stop: stop all (the transport and every sound).",
        "Double held: the slots are beat repeats (next page). Sends held: FX throws and knob punches (the page after).",
        LP_EVERY_PAGE,
        "Session, Note, Device, User, Volume: that page (Device, User, Volume again: back to Session).",
        "Lights. Slot: white holds a pattern (grey: its track is muted), green pulsing plays, white blinking waits or is marked, "
        "red blinking a stop waits. Stopped: the slot each track starts from blinks. Mute row: orange sounds, grey muted. Solo row: bright yellow soloed.",
        "◄, Pan, Delete, Duplicate, Record: nothing yet.",
    ])

    lp_page(doc, "Session, Double held", lp_session(lambda t, r: (["T%d" % t, "repeat %d" % r], C["repeat"])),
            lp_buttons("Session", "Double", LP_ROW_LAUNCH), [
        "While Double is held, rows 1-6 are beat repeats: column = track, row = that track's repeat 1-6.",
        "Hold a pad: the track repeats a slice of that length. Let go: it is back where it would have been by then.",
        "The lengths are the track's repeat 1-6 on the Track screen (at first 1, 1/2, 1/3, 1/4, 1/6 and 1/8 of a beat), with its repeat decay and repeat pitch.",
        "A repeat lasts until its pad is let go, whatever happens to Double. Two held on one track, here or on a grid: the last pressed plays.",
        "Lights: dim orange while the track plays, orange while held.",
        "The mute and solo rows do nothing while Double is held. The round buttons are as on the Session page.",
    ])

    def sends_slot(t, r):
        if r == 1:
            return (["T%d" % t, "delay"], C["delay"])
        if r == 2:
            return (["T%d" % t, "reverb"], C["reverb"])
        return (["T%d" % t, "punch K%d" % (r - 2)], C["knob"])
    lp_page(doc, "Session, Sends held", lp_session(sends_slot), lp_buttons("Session", "Sends", LP_ROW_LAUNCH), [
        "While Sends is held, rows 1-6 are FX throws and knob punches: column = track.",
        "Row 1 delay throw, row 2 reverb throw: while the pad is held the track's send opens toward the throw level (FX screen: delay throw, reverb throw). Let go: back to the instrument's send.",
        "Rows 3-6 punch knobs 1-4: while the pad is held the knob's field moves toward the instrument's punch value (the knob's punch row on the Instrument screen).",
        "A harder hit throws more and punches further: a hit of 100 or more is all of it. PARAMETERS > LAUNCHPAD > throw velocity off: always all of it.",
        "A throw or punch lasts until its pad is let go, whatever happens to Sends.",
        "Lights: delay cyan, reverb purple, punches orange (dark where the knob does nothing on that track's instrument); bright while held.",
        "The mute and solo rows do nothing while Sends is held. The round buttons are as on the Session page.",
    ])

    names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    pads = {}
    for y in range(1, 9):
        for x in range(1, 9):
            n = 36 + (8 - y) * 5 + (x - 1)
            pads[(x, y)] = (["%s%d" % (names[n % 12], n // 12 - 1)], C["root"] if n % 12 == 0 else C["note"])
    lp_page(doc, "Note", pads, lp_buttons("Note", right=LP_TRACKS, up_down=("oct up", "oct down")), [
        "The pads play the selected track live, with its instrument, transpose and scale. A note lasts while the pad is held (drum, oilcan and a few others play their length).",
        "Each row is a fourth above the one under it. Shown with no octave shift: the lowest pad is C2, as the grid's note page names it. ▲ ▼: every pad an octave up, down (-3 to +4).",
        "A harder hit is louder. PARAMETERS > LAUNCHPAD > note velocity off: every hit plays the note as written.",
        "► beside a row: the track played, track 1 at the top.",
        "Drum, oilcan and kit tracks: the lower left 4 by 4 pads are the pattern digits 0-F, the lowest row first (oilcan 0-6, a kit 0-7). The other pads do nothing.",
        "Lights. A track with a scale: its root pink, the scale's notes white, the rest dark. No scale: every C pink, the rest grey. Digits orange. A held pad green.",
        LP_EVERY_PAGE,
        "Click, Undo, Quantise, Shift + PLAY and Shift + Stop work as on the Session page.",
    ])

    lp_volumes = ["+3", "0 dB", "-3", "-6", "-9", "-16", "-27", "-48"]  # from the top
    cols = [("K1", "knob"), ("K2", "knob"), ("K3", "knob"), ("K4", "knob"), ("vol", "vol"), ("delay", "delay"), ("reverb", "reverb"), ("flanger", "flanger")]
    pads = {}
    for y in range(1, 9):
        for x, (name, colour) in enumerate(cols, 1):
            value = lp_volumes[y - 1] if name == "vol" else "%d%%" % round((8 - y) / 7 * 100)
            pads[(x, y)] = ([name, value], C[colour])
    lp_page(doc, "Device", pads, lp_buttons("Device", right=LP_TRACKS), [
        "One track at a time: a column a setting, a pad sets it there. The bottom pad is the least, the top pad the most.",
        "K1-K4 (columns 1-4): knobs 1-4 of the selected track, the same knobs as the arc, the Mixer and MIDI. Dark: the knob does nothing on this instrument.",
        "vol (column 5): the track's volume in dB.",
        "delay, reverb, flanger (columns 6-8): the sends of the instrument the track plays. They are written into the instrument, so they stay, and every track that plays the instrument has them. Dark: the instrument has no such send.",
        "► beside a row: the track the page sets, track 1 at the top.",
        "Lit from the bottom up to the value, the pad at the value bright: knobs orange, volume green, delay cyan, reverb purple, flanger yellow.",
        "▲ ▼ scroll the Project screen's rows, as on the Session page. Device again: back to Session.",
        LP_EVERY_PAGE,
    ])

    djf = ["HP 100", "HP 67", "HP 33", "off", "off", "LP 33", "LP 67", "LP 100"]  # from the top
    times = ["1/1", "1/2.", "1/2", "1/4.", "1/4", "1/8.", "1/8", "1/16"]
    decay = ["60 s", "29 s", "14 s", "7 s", "3.4 s", "1.7 s", "0.8 s", "0.4 s"]

    def pct(lo, hi):
        return ["%d%%" % round(lo + (7 - i) / 7 * (hi - lo)) for i in range(8)]
    feedback = ["%.1f s" % ((7 - i) / 7 * 12) for i in range(8)]
    fx = [("dj filter", djf, "vol"), ("dj res", pct(0, 100), "vol"), ("dly time", times, "mute"), ("dly fb", feedback, "mute"),
          ("dly tone", pct(0, 100), "mute"), ("rev decay", decay, "reverb"), ("shimmer", pct(0, 100), "reverb"), ("flanger", pct(0, 200), "mod")]
    pads = {}
    for y in range(1, 9):
        for x, (name, values, colour) in enumerate(fx, 1):
            pads[(x, y)] = ([name, values[y - 1]], C[colour])
    lp_page(doc, "User", pads, lp_buttons("User"), [
        "The effects on the whole mix, a column each. A pad sets it there. With Shift held: only while the pad is down, then back to what it was.",
        "Column 1, DJ filter (shown as PARAMETERS > LAUNCHPAD > dj filter: both): the two middle pads are off, the three above cut more and more of the lows, the three below more and more of the highs. "
        "low-pass: all eight pads the low-pass, open at the top. high-pass: all eight the high-pass, off at the bottom.",
        "Column 2: the DJ filter's resonance.",
        "Column 3, delay time: a note length at the song's tempo, a sixteenth at the bottom to a whole note at the top (never past 4 s). Column 4: the delay's feedback time. Column 5: its repeat tone.",
        "Column 6, reverb decay: each pad about twice the one under it. Column 7: shimmer.",
        "Column 8: the flanger's level.",
        "Lit up to the value, the pad at the value bright: the DJ filter blue (lit from the middle), the delay green, the reverb purple, the flanger orange.",
        "The ► buttons do nothing here. ▲ ▼ scroll the Project screen's rows. User again: back to Session.",
        LP_EVERY_PAGE,
    ])

    pads = {}
    for y in range(1, 9):
        for t in range(1, 9):
            pads[(t, y)] = (["T%d" % t, lp_volumes[y - 1]], C["vol"])
    lp_page(doc, "Volume", pads, lp_buttons("Volume"), [
        "The volumes of tracks 1-8, a column each, in dB. A pad sets the track's volume there.",
        "Lit from the bottom up to the track's volume, the pad at the value bright: green, or white for a muted track.",
        "The ► buttons do nothing here. ▲ ▼ scroll the Project screen's rows. Volume again: back to Session.",
        LP_EVERY_PAGE,
        "Click, Undo, Quantise, Shift + PLAY and Shift + Stop work as on the Session page.",
    ])
    return doc


if __name__ == "__main__":
    grid_doc().write(os.path.join(HERE, "zyxdrasil-grid"))
    launchpad_doc().write(os.path.join(HERE, "zyxdrasil-launchpad"))
