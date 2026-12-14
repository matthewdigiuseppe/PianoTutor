#!/usr/bin/env python3
"""Generates the easy two-hand arrangements bundled with PianoTutor as MusicXML.

The tunes are traditional / public domain. The arrangements in this file were written for this
project and are dedicated to the public domain (CC0 1.0).

Notation for each hand in a bar: space-separated tokens "PITCH[:DURATION][~]".
  PITCH     C4, F#5, Bb3, r (rest), or a chord like C4+E4+G4
  DURATION  w h q e s (whole, half, quarter, eighth, sixteenth); add "." for dotted; default q
  ~         tie to the next note of the same pitch

Run from the repository root:  python3 scripts/make_arrangements.py
"""
import json
import os
import re
from xml.sax.saxutils import escape

DIVISIONS = 4
DURATIONS = {"w": (16, "whole"), "h": (8, "half"), "q": (4, "quarter"), "e": (2, "eighth"), "s": (1, "16th")}
KEY_SHARPS = ["F", "C", "G", "D", "A", "E", "B"]
OUT_DIR = os.path.join("App", "PianoTutor", "Scores")


def parse_token(token):
    tie = token.endswith("~")
    if tie:
        token = token[:-1]
    name, _, dur = token.partition(":")
    dur = dur or "q"
    dotted = dur.endswith(".")
    base = dur.rstrip(".")
    divisions, kind = DURATIONS[base]
    if dotted:
        divisions = divisions * 3 // 2
    pitches = []
    if name != "r":
        for p in name.split("+"):
            m = re.fullmatch(r"([A-G])([#b]?)(-?\d)", p)
            if not m:
                raise ValueError(f"bad pitch {p!r}")
            alter = {"#": 1, "b": -1, "": 0}[m.group(2)]
            pitches.append((m.group(1), alter, int(m.group(3))))
    return {"pitches": pitches, "divisions": divisions, "type": kind, "dotted": dotted, "tie": tie}


def key_alterations(fifths):
    table = {}
    if fifths > 0:
        for step in KEY_SHARPS[:fifths]:
            table[step] = 1
    elif fifths < 0:
        for step in list(reversed(KEY_SHARPS))[:-fifths]:
            table[step] = -1
    return table


def hand_xml(tokens, staff, voice, fifths, open_ties):
    """Returns (xml, total divisions) for one hand in one bar."""
    events = [parse_token(t) for t in tokens.split()]
    key = key_alterations(fifths)
    accidental_state = {}
    # Beam consecutive short notes that fall inside the same quarter-note beat.
    position = 0
    for e in events:
        e["position"] = position
        position += e["divisions"]
    for i, e in enumerate(events):
        e["beam"] = None
        short = lambda x: x["divisions"] < DIVISIONS and x["pitches"]
        if not short(e):
            continue
        beat = e["position"] // DIVISIONS
        prev_in = i > 0 and short(events[i - 1]) and events[i - 1]["position"] // DIVISIONS == beat
        next_in = i + 1 < len(events) and short(events[i + 1]) and events[i + 1]["position"] // DIVISIONS == beat
        if prev_in and next_in:
            e["beam"] = "continue"
        elif next_in:
            e["beam"] = "begin"
        elif prev_in:
            e["beam"] = "end"

    out = []
    for e in events:
        if not e["pitches"]:
            out.append(f"      <note><rest/><duration>{e['divisions']}</duration><voice>{voice}</voice>"
                       f"<type>{e['type']}</type>{'<dot/>' if e['dotted'] else ''}<staff>{staff}</staff></note>")
            continue
        for index, (step, alter, octave) in enumerate(e["pitches"]):
            pitch_key = (step, alter, octave)
            stop = pitch_key in open_ties
            if stop:
                open_ties.discard(pitch_key)
            start = e["tie"]
            if start:
                open_ties.add(pitch_key)
            expected = accidental_state.get((step, octave), key.get(step, 0))
            accidental = ""
            if alter != expected and not stop:
                accidental = "<accidental>%s</accidental>" % {1: "sharp", -1: "flat", 0: "natural"}[alter]
            accidental_state[(step, octave)] = alter
            parts = ["      <note>"]
            if index > 0:
                parts.append("<chord/>")
            parts.append(f"<pitch><step>{step}</step>")
            if alter:
                parts.append(f"<alter>{alter}</alter>")
            parts.append(f"<octave>{octave}</octave></pitch><duration>{e['divisions']}</duration>")
            if stop:
                parts.append('<tie type="stop"/>')
            if start:
                parts.append('<tie type="start"/>')
            parts.append(f"<voice>{voice}</voice><type>{e['type']}</type>")
            if e["dotted"]:
                parts.append("<dot/>")
            parts.append(accidental)
            parts.append(f"<staff>{staff}</staff>")
            if e["beam"] and index == 0:
                parts.append(f'<beam number="1">{e["beam"]}</beam>')
            if stop or start:
                parts.append("<notations>")
                if stop:
                    parts.append('<tied type="stop"/>')
                if start:
                    parts.append('<tied type="start"/>')
                parts.append("</notations>")
            parts.append("</note>")
            out.append("".join(parts))
    return "\n".join(out), position


def build(piece):
    beats, beat_type = piece["time"]
    full = beats * DIVISIONS * 4 // beat_type
    bars = list(piece["bars"])
    lines = ['<?xml version="1.0" encoding="UTF-8"?>',
             '<!DOCTYPE score-partwise PUBLIC "-//Recordare//DTD MusicXML 4.0 Partwise//EN" "http://www.musicxml.org/dtds/partwise.dtd">',
             '<score-partwise version="4.0">',
             f"  <work><work-title>{escape(piece['title'])}</work-title></work>",
             "  <identification>",
             f"    <creator type=\"composer\">{escape(piece['composer'])}</creator>",
             "    <creator type=\"arranger\">Easy arrangement for PianoTutor</creator>",
             "    <rights>Arrangement dedicated to the public domain (CC0 1.0)</rights>",
             "    <encoding><software>PianoTutor scripts/make_arrangements.py</software></encoding>",
             "  </identification>",
             '  <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>',
             '  <part id="P1">']
    ties = {1: set(), 2: set()}
    pickup = piece.get("pickup")
    for i, (right, left) in enumerate(bars):
        is_pickup = pickup is not None and i == 0
        number = i if pickup is not None else i + 1
        lines.append(f'    <measure number="{number}"' + (' implicit="yes"' if is_pickup else "") + ">")
        if i == 0:
            lines.append(f"      <attributes><divisions>{DIVISIONS}</divisions><key><fifths>{piece['fifths']}</fifths>"
                         f"<mode>{piece.get('mode', 'major')}</mode></key>"
                         f"<time><beats>{beats}</beats><beat-type>{beat_type}</beat-type></time><staves>2</staves>"
                         "<clef number=\"1\"><sign>G</sign><line>2</line></clef>"
                         "<clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes>")
            # Tempo as a playback instruction only. (A printed metronome mark needs a glyph that
            # Verovio's text font lacks; the app shows the tempo in its own controls.)
            lines.append(f"      <sound tempo=\"{piece['tempo']}\"/>")
        right_xml, right_len = hand_xml(right, 1, 1, piece["fifths"], ties[1])
        left_xml, left_len = hand_xml(left, 2, 2, piece["fifths"], ties[2])
        if right_len != left_len:
            raise ValueError(f"{piece['title']} bar {number}: right hand {right_len} vs left hand {left_len} divisions")
        last = i == len(bars) - 1
        if not is_pickup and not (last and pickup is not None) and right_len != full:
            raise ValueError(f"{piece['title']} bar {number}: {right_len} divisions, expected {full}")
        if pickup is not None and last and right_len + pickup * DIVISIONS != full:
            raise ValueError(f"{piece['title']}: last bar plus pickup must make one full bar")
        if is_pickup and right_len != pickup * DIVISIONS:
            raise ValueError(f"{piece['title']}: pickup bar has {right_len} divisions")
        lines.append(right_xml)
        lines.append(f"      <backup><duration>{right_len}</duration></backup>")
        lines.append(left_xml)
        if last:
            lines.append('      <barline location="right"><bar-style>light-heavy</bar-style></barline>')
        lines.append("    </measure>")
    if ties[1] or ties[2]:
        raise ValueError(f"{piece['title']}: unterminated tie")
    lines += ["  </part>", "</score-partwise>", ""]
    return "\n".join(lines)


def bars(right, left):
    if len(right) != len(left):
        raise ValueError(f"hands differ in bar count: {len(right)} vs {len(left)}")
    return list(zip(right, left))


ODE_A = ["E4 E4 F4 G4", "G4 F4 E4 D4", "C4 C4 D4 E4"]
JINGLE_A = ["E4 E4 E4:h", "E4 E4 E4:h", "E4 G4 C4:q. D4:e"]
SILENT_1 = "G4:q. A4:e G4"
DECK_A = ["G4:q. F4:e E4 D4", "C4 D4 E4 C4", "D4:e E4:e F4:e D4:e E4:q. D4:e", "C4 B3 C4:h"]
DECK_A_LEFT = ["C3:w", "C3:w", "G3:h C3:h", "G3:h C3:h"]
GREEN_V1 = ["C5:h D5", "E5:q. F#5:e E5", "D5:h B4", "G4:q. A4:e B4"]
GREEN_C1 = ["G5:h.", "G5:q. F#5:e E5", "D5:h B4", "G4:q. A4:e B4"]
GREEN_END = ["C5:q. B4:e A4", "G#4:q. F#4:e G#4", "A4:h.~"]

PIECES = [
    {
        "id": "ode-to-joy-easy", "emoji": "🎉", "title": "Ode to Joy (easy)", "composer": "Ludwig van Beethoven",
        "fifths": 0, "time": (4, 4), "tempo": 100, "difficulty": 1, "tags": ["classical", "beginner"],
        "bars": bars(
            ODE_A + ["E4:q. D4:e D4:h"] + ODE_A + ["D4:q. C4:e C4:h"]
            + ["D4 D4 E4 C4", "D4 E4:e F4:e E4 C4", "D4 E4:e F4:e E4 D4", "C4 D4 G3:h"]
            + ODE_A + ["D4:q. C4:e C4:h"],
            ["C3:w", "G3:w", "C3:w", "C3:h G3:h", "C3:w", "G3:w", "C3:w", "G3:h C3:h",
             "G3:h C3:h", "G3:h C3:h", "G3:h C3:h", "C3:h r:h",
             "C3:w", "G3:w", "C3:w", "G3:h C3:h"]),
    },
    {
        "id": "jingle-bells-easy", "emoji": "🔔", "title": "Jingle Bells (easy)", "composer": "James Lord Pierpont",
        "fifths": 0, "time": (4, 4), "tempo": 120, "difficulty": 1, "tags": ["christmas", "beginner"],
        "bars": bars(
            JINGLE_A + ["E4:w", "F4 F4 F4:q. F4:e", "F4 E4 E4 E4:e E4:e", "E4 D4 D4 E4", "D4:h G4:h"]
            + JINGLE_A + ["E4:w", "F4 F4 F4:q. F4:e", "F4 E4 E4 E4:e E4:e", "G4 G4 F4 D4", "C4:w"],
            ["C3:w", "C3:w", "C3:w", "C3:h G3:h", "F3:w", "C3:w", "G3:w", "G3:w",
             "C3:w", "C3:w", "C3:w", "C3:w", "F3:w", "C3:w", "G3:w", "C3:w"]),
    },
    {
        "id": "silent-night-easy", "emoji": "🌙", "title": "Silent Night (easy)", "composer": "Franz Xaver Gruber",
        "fifths": 0, "time": (3, 4), "tempo": 90, "difficulty": 1, "tags": ["christmas", "beginner"],
        "bars": bars(
            [SILENT_1, "E4:h.", SILENT_1, "E4:h.", "D5:h D5", "B4:h.", "C5:h C5", "G4:h.",
             "A4:h A4", "C5:q. B4:e A4", SILENT_1, "E4:h.", "A4:h A4", "C5:q. B4:e A4", SILENT_1, "E4:h.",
             "D5:h D5", "F5:q. D5:e B4", "C5:h.", "E5:h.", "C5 G4 E4", "G4:q. F4:e D4", "C4:h.~", "C4:h."],
            ["C3:h."] * 4 + ["G3:h."] * 2 + ["C3:h."] * 2 + ["F3:h."] * 2 + ["C3:h."] * 2
            + ["F3:h."] * 2 + ["C3:h."] * 2 + ["G3:h."] * 2 + ["C3:h."] * 2 + ["C3:h.", "G3:h.", "C3:h.~", "C3:h."]),
    },
    {
        "id": "joy-to-the-world-easy", "emoji": "🌍", "title": "Joy to the World (easy)", "composer": "Lowell Mason, after G. F. Handel",
        "fifths": 0, "time": (4, 4), "tempo": 100, "difficulty": 2, "tags": ["christmas", "beginner"],
        "bars": bars(
            ["C5:h B4:q. A4:e", "G4:h. F4", "E4:h D4:h", "C4:h. G4", "A4:h. A4", "B4:h. B4", "C5:h. C5",
             "C5 B4 A4 G4", "G4:q. F4:e E4 C5", "C5 B4 A4 G4", "G4:q. F4:e E4 E4",
             "E4 E4 E4 E4:e F4:e", "G4:h. F4:e E4:e", "D4 D4 D4 D4:e E4:e", "F4:h. E4:e D4:e",
             "C4 C5:h A4", "G4:q. F4:e E4 F4", "E4:h D4:h", "C4:w"],
            ["C3:w", "C3:w", "C3:h G3:h", "C3:w", "F3:w", "G3:w", "C3:w", "C3:w", "C3:w", "C3:w", "C3:w",
             "C3:w", "C3:w", "G3:w", "G3:w", "C3:h F3:h", "C3:w", "C3:h G3:h", "C3:w"]),
    },
    {
        "id": "deck-the-halls-easy", "emoji": "🎄", "title": "Deck the Halls (easy)", "composer": "Traditional Welsh",
        "fifths": 0, "time": (4, 4), "tempo": 120, "difficulty": 2, "tags": ["christmas", "beginner"],
        "bars": bars(
            DECK_A + DECK_A
            + ["D4:q. E4:e F4 D4", "E4:q. F4:e G4 D4", "E4:e F#4:e G4 A4:e B4:e C5", "B4 A4 G4:h"]
            + ["G4:q. F4:e E4 D4", "C4 D4 E4 C4", "A4:e A4:e A4:e A4:e G4:q. F4:e", "E4 D4 C4:h"],
            DECK_A_LEFT + DECK_A_LEFT + ["G3:w", "C3:h G3:h", "C3:h D3:h", "G3:w"]
            + ["C3:w", "C3:w", "F3:h C3:h", "G3:h C3:h"]),
    },
    {
        "id": "we-wish-you-a-merry-christmas-easy", "emoji": "🎁", "title": "We Wish You a Merry Christmas (easy)",
        "composer": "Traditional English", "fifths": 0, "time": (3, 4), "tempo": 120, "pickup": 1,
        "difficulty": 2, "tags": ["christmas", "beginner"],
        "bars": bars(
            ["G4", "C5 C5:e D5:e C5:e B4:e", "A4 A4 A4", "D5 D5:e E5:e D5:e C5:e", "B4 G4 G4",
             "E5 E5:e F5:e E5:e D5:e", "C5 A4 G4:e G4:e", "A4 D5 B4", "C5:h"],
            ["r", "C3:h.", "F3:h.", "G3:h.", "G3:h.", "C3:h.", "F3:h.", "F3 G3:h", "C3:h"]),
    },
    {
        "id": "amazing-grace-easy", "emoji": "🕊️", "title": "Amazing Grace (easy)", "composer": "Traditional (New Britain)",
        "fifths": 1, "time": (3, 4), "tempo": 80, "pickup": 1, "difficulty": 2, "tags": ["hymn", "beginner"],
        "bars": bars(
            ["D4", "G4:h B4:e G4:e", "B4:h A4", "G4:h E4", "D4:h D4", "G4:h B4:e G4:e", "B4:h A4", "D5:h.~", "D5:h B4",
             "D5:q. B4:e D5:e B4:e", "G4:h D4", "E4:q. G4:e G4:e E4:e", "D4:h D4",
             "G4:h B4:e G4:e", "B4:h A4", "G4:h.~", "G4:h"],
            ["r", "G3:h.", "G3:h.", "C3:h.", "G3:h.", "G3:h.", "G3:h D3", "D3:h.", "D3:h.",
             "G3:h.", "G3:h.", "C3:h.", "G3:h.", "G3:h.", "G3:h D3", "G3:h.~", "G3:h"]),
    },
    {
        "id": "greensleeves-easy", "emoji": "🍃", "title": "Greensleeves (easy)", "composer": "Traditional English",
        "fifths": 0, "mode": "minor", "time": (3, 4), "tempo": 100, "pickup": 1, "difficulty": 3,
        "tags": ["traditional", "christmas"],
        "bars": bars(
            ["A4"] + GREEN_V1 + ["C5:h A4", "A4:q. G#4:e A4", "B4:h G#4", "E4:h A4"]
            + GREEN_V1 + GREEN_END + ["A4:h."]
            + GREEN_C1 + ["C5:h A4", "A4:q. G#4:e A4", "B4:h G#4", "E4:h."]
            + GREEN_C1 + GREEN_END + ["A4:h"],
            ["r"] + ["A3:h.", "A3:h.", "G3:h.", "G3:h.", "F3:h.", "E3:h.", "E3:h.", "E3:h."]
            + ["A3:h.", "A3:h.", "G3:h.", "G3:h.", "A3:h.", "E3:h.", "A3:h.~", "A3:h."]
            + ["C4:h.", "C4:h.", "G3:h.", "G3:h.", "A3:h.", "E3:h.", "E3:h.", "E3:h."]
            + ["C4:h.", "C4:h.", "G3:h.", "G3:h.", "A3:h.", "E3:h.", "A3:h.~", "A3:h"]),
    },
]


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    entries = []
    for piece in PIECES:
        filename = piece["id"] + ".musicxml"
        with open(os.path.join(OUT_DIR, filename), "w", encoding="utf-8") as handle:
            handle.write(build(piece))
        entries.append({
            "id": piece["id"], "file": filename, "title": piece["title"], "composer": piece["composer"],
            "arranger": "PianoTutor project (easy arrangement)",
            "sourceURL": "scripts/make_arrangements.py (generated in this repository)",
            "licence": "CC0 1.0 (arrangement); tune in the public domain",
            "difficulty": piece["difficulty"], "tags": piece["tags"], "emoji": piece["emoji"],
        })
        print(f"wrote {filename}: {len(piece['bars'])} bars")
    path = os.path.join(OUT_DIR, "generated.json")
    with open(path, "w", encoding="utf-8") as handle:
        json.dump(entries, handle, indent=2, ensure_ascii=False)
        handle.write("\n")


if __name__ == "__main__":
    main()
