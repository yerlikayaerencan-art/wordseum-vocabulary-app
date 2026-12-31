"""Convert local copies of the two upstream datasets to the app's offline format."""
import json
from pathlib import Path
import sys

vocab, graphics = map(Path, sys.argv[1:])
data = Path(__file__).resolve().parents[1] / "Data"
words = []
for item in json.loads(vocab.read_text(encoding="utf-8")):
    levels = [int(level[-1]) for level in item["level"] if level.startswith("old-")]
    if not levels:
        continue
    readings = []
    for form in item["forms"]:
        pinyin = form.get("transcriptions", {}).get("pinyin")
        meanings = form.get("meanings")
        if pinyin and meanings:
            meanings = list(dict.fromkeys(meanings))
            readings.append(dict(pinyin=pinyin, meanings=meanings))
    if not readings:
        raise ValueError(item["simplified"])
    words.append(dict(hanzi=item["simplified"], level=min(levels), readings=readings))

def write(name, value):
    (data / name).write_text(json.dumps(value, ensure_ascii=False, separators=(",", ":")) + "\n",
                             encoding="utf-8")

assert len({word["hanzi"] for word in words}) == len(words)
write("hsk2.json", words)
needed = set("".join(word["hanzi"] for word in words))
strokes = {}
with graphics.open(encoding="utf-8") as source:
    for line in source:
        item = json.loads(line)
        character = item["character"]
        if character in needed:
            assert len(item["strokes"]) == len(item["medians"]) and item["strokes"]
            strokes[character] = {key: item[key] for key in ("strokes", "medians")}
assert strokes.keys() == needed
write("strokes.json", dict(notice="2026-11-14: Make Me a Hanzi graphics.txt reduced to HSK 2.0 characters and repacked as JSON. © 1999 Arphic Technology Co., Ltd. Arphic Public License (ARPHICPL.TXT).", characters=strokes))
print(f"{len(words)} words, {len(strokes)} characters")
