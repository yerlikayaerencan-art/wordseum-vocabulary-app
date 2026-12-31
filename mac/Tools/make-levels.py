#!/usr/bin/env python3
"""A1-C2 listelerini Data/levels-<dil>.tsv olarak yazar. Kullanım: make-levels.py <kaynak klasörü>

Kaynaklar (README'deki "Seviye listeleri" bölümüne bak):
  cefrj-vocabulary-profile-1.5.csv, octanove-vocabulary-profile-c1c2-1.0.csv, FleLex_TT_Beacco.tsv,
  ELELex.tsv, DAFlex.tsv, it_m3.xls, ar_m3.xls ve Vikisözlük'ten alınan <dil>-<m|f|n>.txt isim listeleri
  ile <dil>-asil.json (maddedeki ilk ismin cinsiyeti) ve <dil>-hepsi.json (maddedeki bütün isimlerin cinsiyetleri).
"""
import collections, csv, json, pathlib, re, struct, sys, unicodedata

root = pathlib.Path(__file__).resolve().parent.parent
src = pathlib.Path(sys.argv[1])
LEVELS = ["A1", "A2", "B1", "B2", "C1", "C2"]
swift = (root / "Shared/Articles.swift").read_text()


def words_in(name):
    block = re.search("let " + name + r"[^=]*= \[(.*?)\]", swift, re.S).group(1)
    return re.findall(r'"([^"]+)"', block)


ASPIRATED, STRESSED = words_in("aspirated"), set(words_in("stressedA"))


def fold(text):
    return "".join(c for c in unicodedata.normalize("NFD", text.lower()) if not unicodedata.combining(c))


# Her cinsiyetinin yaygın bir anlamı olan kelimeler (der / die See, le / la vase). Elle seçildi.
BOTH = {
    "de": set("Band Erbe Flur Gefallen Golf Kiefer Kunde Leiter Mark Maß Model Moment Paprika Partikel Poster Schild See Service Single Steuer Stift Teil Tor Verdienst".split()),
    "fr": set("aide aigle aune basket casse critique crêpe enseigne espace faune livre manche mi-temps mode merci mort moule mousse mémoire orange page parallèle "
              "pendule physique pique plastique politique poste poêle pub rose solde somme tour vague vapeur vase voile".split()),
    "it": set("caccia capitale componente console finale fine fronte lama morale portavoce radio rosa vocale".split()),
}
# Kaynağın öğreneni yanıltacağı kelimeler.
FIXED = {"it": {"coma": "m"}, "es": {"arte": "m"}}


def genders(code):
    found = collections.defaultdict(set)
    for g in "mfn":
        path = src / f"{code}-{g}.txt"
        if path.exists():
            for word in path.read_text().splitlines():
                found[word].add(g)
    # Soyadları da isim sayılır ("Apfel": eril / dişil). Maddedeki ilk isim geçerlidir, BOTH içindekilerde hepsi.
    for name in ("asil", "hepsi"):
        path = src / f"{code}-{name}.json"
        if path.exists():
            for word, kinds in json.loads(path.read_text()).items():
                if name == "asil" or word in BOTH[code]:
                    found[word] = set(kinds)
    for word, kinds in FIXED.get(code, {}).items():
        found[word] = set(kinds)
    return found


NAMES = {"m": "eril", "f": "dişil", "n": "nötr"}
ARTICLES = {"de": {"m": "der", "f": "die", "n": "das"}, "fr": {"m": "le", "f": "la"}, "es": {"m": "el", "f": "la"}, "it": {"m": "il", "f": "la"}}


def noun(word, kinds, code):
    """Artikelli yazım ve dil bilgisi. Birden çok cinsiyet varsa artikel ekranda eklenir."""
    kinds = [g for g in "mfn" if g in kinds]
    if len(kinds) != 1:
        return word, "isim" + (", " + " / ".join(NAMES[g] for g in kinds) if kinds else "")
    g, plain = kinds[0], fold(word)
    vowel, article = plain[:1] in tuple("aeiouœæ"), ARTICLES[code][g] + " "
    if code == "fr" and (vowel or plain.startswith("h") and not plain.startswith(tuple(ASPIRATED))):
        article = "l’"
    if code == "it":
        if vowel:
            article = "l’"
        elif g == "m" and re.match("s[^aeiou]|z|gn|ps|pn|x|y", plain):
            article = "lo "
    if code == "es" and g == "f" and plain in STRESSED:
        article = "el "
    return article + word, "isim, " + NAMES[g]


def rows(name, tab=True):
    with open(src / name, encoding="utf-8-sig", newline="") as file:
        return list(csv.DictReader(file, delimiter="\t" if tab else ","))


def sheet(name):
    """Excel 97 dosyasının ilk sayfası: satır → sütun → metin."""
    data = (src / name).read_bytes()
    size = 1 << struct.unpack_from("<H", data, 30)[0]
    sector = lambda n: data[(n + 1) * size:(n + 2) * size]
    directory, = struct.unpack_from("<I", data, 48)
    extra, _ = struct.unpack_from("<II", data, 68)
    table = list(struct.unpack_from("<109I", data, 76))
    while extra < 0xFFFFFFFC:
        more = struct.unpack(f"<{size // 4}I", sector(extra))
        table += more[:-1]
        extra = more[-1]
    fat = [x for s in table if s < 0xFFFFFFFC for x in struct.unpack(f"<{size // 4}I", sector(s))]

    def chain(s):
        parts = []
        while s < 0xFFFFFFFC:
            parts.append(sector(s))
            s = fat[s]
        return b"".join(parts)

    entries, book = chain(directory), b""
    for i in range(0, len(entries), 128):
        length, = struct.unpack_from("<H", entries, i + 64)
        if entries[i:i + max(0, length - 2)].decode("utf-16le", "ignore") == "Workbook":
            start, total = struct.unpack_from("<II", entries, i + 116)
            book = chain(start)[:total]
    records, p = [], 0
    while p + 4 <= len(book):
        kind, n = struct.unpack_from("<HH", book, p)
        records.append((p, kind, book[p + 4:p + 4 + n]))
        p += 4 + n
    first = next(struct.unpack_from("<I", x)[0] for _, kind, x in records if kind == 0x85)
    strings = []
    at = next(i for i, r in enumerate(records) if r[1] == 0xFC)
    parts = [records[at][2]]
    while records[at + len(parts)][1] == 0x3C:
        parts.append(records[at + len(parts)][2])
    k, q = 0, 8

    def need(n):
        nonlocal k, q
        out = b""
        while n:
            if q >= len(parts[k]):
                k, q = k + 1, 0
            piece = parts[k][q:q + n]
            out, q, n = out + piece, q + len(piece), n - len(piece)
        return out

    for _ in range(struct.unpack_from("<I", parts[0], 4)[0]):
        left, flags = struct.unpack("<HB", need(3))
        runs = struct.unpack("<H", need(2))[0] if flags & 8 else 0
        tail = struct.unpack("<I", need(4))[0] if flags & 4 else 0
        text, wide = "", flags & 1
        while left:
            if q >= len(parts[k]):
                k, q = k + 1, 1
                wide = parts[k][0] & 1
            width = 2 if wide else 1
            take = min(left, (len(parts[k]) - q) // width)
            text += parts[k][q:q + take * width].decode("utf-16le" if wide else "latin1")
            q, left = q + take * width, left - take
        need(4 * runs + tail)
        strings.append(text)
    grid, inside = collections.defaultdict(dict), False
    for p, kind, x in records:
        if p == first:
            inside = True
        elif inside and kind == 0x0A:
            break
        elif inside and kind == 0xFD:
            r, c, _, s = struct.unpack_from("<HHHI", x)
            grid[r][c] = strings[s].strip()
    return [grid[r] for r in sorted(grid)][1:]


def first_level(row, levels):
    """Kelimenin toplam üç metinde görüldüğü ilk seviye. Bir kez geçenler listeye girmez."""
    seen = 0
    for level in levels:
        seen += float(row["nb_doc@" + level.lower()])
        if seen >= 3:
            return level


def english():
    kinds = {"noun": "isim", "verb": "fiil", "adjective": "sıfat", "adverb": "zarf", "pronoun": "zamir", "preposition": "edat",
             "determiner": "belirleyici", "conjunction": "bağlaç", "number": "sayı", "interjection": "ünlem", "modal auxiliary": "fiil",
             "be-verb": "fiil", "do-verb": "fiil", "have-verb": "fiil", "vern": "fiil"}
    for row in rows("cefrj-vocabulary-profile-1.5.csv", False) + rows("octanove-vocabulary-profile-c1c2-1.0.csv", False):
        yield row["CEFR"], row["headword"].split("/")[0], kinds.get(row["pos"], ""), 0


def french():
    kinds, gender = {"VER": "fiil", "ADJ": "sıfat", "ADV": "zarf", "INT": "ünlem", "PRO": "zamir", "PRP": "edat", "KON": "bağlaç", "DET:ART": "belirleyici", "DET:POS": "belirleyici"}, genders("fr")
    for row in rows("FleLex_TT_Beacco.tsv"):
        word, total = row["word"], float(row["freq_total"])
        if total < 0.1 or not re.fullmatch(r"[^\W\d_]([^\W\d_]|[-' ’])*", word) or (len(word) == 1 and word not in "àyô"):
            continue
        if row["tag"] == "NOM":
            if word not in gender and total < 5:
                continue
            yield (row["level"],) + noun(word, gender.get(word, ()), "fr") + (total,)
        elif row["tag"] in kinds:
            yield row["level"], word, kinds[row["tag"]], total


def german():
    kinds, gender = {"V": "fiil", "VM": "fiil", "ADJA": "sıfat", "ADJD": "sıfat", "ADV": "zarf", "PAV": "zarf", "PWAV": "zarf", "APPR": "edat", "APPO": "edat",
                     "KOUS": "bağlaç", "KON": "bağlaç", "ITJ": "ünlem", "CARD": "sayı"}, genders("de")
    for row in rows("DAFlex.tsv"):
        word, level = row["word"], first_level(row, LEVELS)
        if not level or not re.fullmatch(r"[^\W\d_]([^\W\d_]|-)*", word) or len(word) == 1:
            continue
        if row["tag"] == "NN":
            if word in gender:
                yield (level,) + noun(word, gender[word], "de") + (float(row["nb_doc@total"]),)
            elif float(row["nb_doc@total"]) >= 40:
                yield level, word, "isim", float(row["nb_doc@total"])
        elif row["tag"] in kinds and word[0].islower():
            yield level, word, kinds[row["tag"]], float(row["nb_doc@total"])


def spanish():
    kinds, gender = {"VM": "fiil", "VA": "fiil", "AQ0": "sıfat", "AQS": "sıfat", "RG": "zarf", "SP": "edat", "CS": "bağlaç", "CC": "bağlaç", "I": "ünlem"}, genders("es")
    for row in rows("ELELex.tsv"):
        word, tag, level = row["word"].replace("_", " "), row["tag"], first_level(row, LEVELS[:5])
        if not level or not re.fullmatch(r"[^\W\d_]([^\W\d_]|[- ])*", word) or (len(word) == 1 and word not in "aoyeu"):
            continue
        total = float(row["nb_doc@total"])
        if tag in ("NCM", "NCF", "NCC"):
            known = gender.get(word)
            if not known and total < 10:
                continue
            yield (level,) + noun(word, "f" if word in STRESSED else known or {"NCM": "m", "NCF": "f", "NCC": "mf"}[tag], "es") + (total,)
        elif tag in kinds:
            yield level, word, kinds[tag], total


def italian():
    kinds, gender = {"v": "fiil", "adj": "sıfat", "adv": "zarf", "prep": "edat", "conj": "bağlaç", "pron": "zamir", "det": "belirleyici", "interj": "ünlem", "num": "sayı"}, genders("it")
    for row in sheet("it_m3.xls"):
        word, kind, level = row.get(0, ""), row.get(1, "").lower(), row.get(2, "")
        if kind.startswith("n") and kind != "num":
            yield (level,) + noun(word, gender.get(word, ()), "it") + (0,)
        else:
            yield level, word, kinds.get(kind, ""), 0


def arabic():
    kinds = {"اسم": "isim", "فعل": "fiil", "صفة": "sıfat", "ظرف": "zarf", "ظرف زمان": "zarf", "ظرف مكان": "zarf", "حال": "zarf", "حرف": "edat", "ضمير": "zamir"}
    for row in sheet("ar_m3.xls"):
        kind = " ".join(row.get(2, "").split())
        if kind != "اسم علم":
            yield row.get(5, ""), row.get(4, "").replace("\u200c", "").strip(), kinds.get(kind.split("/")[0].strip(), ""), 0


for code, source in {"en": english, "fr": french, "de": german, "es": spanish, "it": italian, "arz": arabic}.items():
    best = {}
    for level, term, grammar, weight in source():
        term = unicodedata.normalize("NFC", " ".join(term.split()))
        if level not in LEVELS or not term:
            continue
        old = best.get(term)
        if old:
            # Aynı yazılan kelime tek satırdır: en düşük seviye, bütün türler.
            level = min(level, old[0])
            grammar = old[1] if grammar in old[1].split(" · ") or not grammar else (old[1] + " · " + grammar if old[1] else grammar)
        best[term] = (level, grammar)
    lines = [f"{level}\t{term}\t{grammar}" for term, (level, grammar) in sorted(best.items(), key=lambda x: (x[1][0], fold(x[0])))]
    (root / f"Data/levels-{code}.tsv").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(code, len(lines), dict(sorted(collections.Counter(x.split("\t")[0] for x in lines).items())))
