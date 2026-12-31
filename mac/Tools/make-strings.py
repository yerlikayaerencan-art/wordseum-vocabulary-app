"""Shared/Diller/ceviri.tsv dosyasından uygulamanın dil klasörlerini yazar. Kullanım: make-strings.py <Resources> [Resources…]"""
import pathlib, re, sys

root = pathlib.Path(__file__).resolve().parent.parent
codes = ["tr", "en", "fr", "zh-Hans", "de", "es", "it", "ar", "la"]
rows = [line.split("\t") for line in (root / "Shared/Diller/ceviri.tsv").read_text().splitlines() if line.strip()]
quote = lambda text: '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'
marks = lambda text: sorted(re.findall(r"%(?:\d+\$)?(?:@|lld)", text))
for row in rows:
    assert len(row) == len(codes) and all(marks(text) == marks(row[0]) for text in row), row
assert len({row[0] for row in rows}) == len(rows)
for target in sys.argv[1:]:
    for index, code in enumerate(codes):
        folder = pathlib.Path(target) / f"{code}.lproj"
        folder.mkdir(parents=True, exist_ok=True)
        (folder / "Localizable.strings").write_text("".join(f"{quote(row[0])} = {quote(row[index])};\n" for row in rows))
