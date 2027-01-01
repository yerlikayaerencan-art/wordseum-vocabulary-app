"""Hazır listelerdeki kelimelerin dokuz dildeki anlamlarını Vikisözlük verisinden ayırır (kaikki.org, CC BY-SA 4.0).

Kullanım: make-meanings.py <indirilen klasör>
Klasörde tr.gz, fr.gz (o dildeki sürümler) ve en-<dil>.gz (İngilizce sürüm) bulunur.
Çıktı: Data/meanings-<dil>.tsv → kelime ve aşağıdaki sırayla dokuz dilde anlam. Bulunmayan boş kalır.
"""
import collections, gzip, itertools, json, multiprocessing, os, pathlib, pickle, re, sys

targets = ["tr", "en", "fr", "de", "es", "it", "zh", "arz", "la"]
source = pathlib.Path(sys.argv[1])
data = pathlib.Path(__file__).resolve().parent.parent / "Data"
decks = ["en", "fr", "de", "es", "it", "arz", "zh"]
# Vikisözlük kodu → uygulamanın kodu
known = {**{c: c for c in targets}, "ar": "arz", "cmn": "zh"}
articles = {
    "fr": r"^(?:(?:le|la|un|une)(?: / (?:le|la|un|une))* |les |des |l['’])",
    "de": r"^(?:der|die|das)(?: / (?:der|die|das))* ",
    "es": r"^(?:el|la)(?: / (?:el|la))* |^(?:los|las) ",
    "it": r"^(?:il|lo|la|i|gli|le)(?: / (?:il|lo|la))* |^l['’]",
}
# Listedeki tür adı → sözlükteki tür
kinds = {
    "isim": {"noun", "name"}, "fiil": {"verb"}, "sıfat": {"adj", "adj_noun", "participle"}, "zarf": {"adv"},
    "edat": {"prep", "postp", "prep_phrase", "particle"}, "bağlaç": {"conj"}, "zamir": {"pron"}, "ünlem": {"intj"},
    "sayı": {"num"}, "belirleyici": {"det", "article"},
}
skip_tags = {"form-of", "alt-of", "no-gloss", "misspelling"}
old_tags = {"obsolete", "archaic", "dated", "historical", "rare", "uncommon", "nonstandard", "proscribed", "dialectal", "regional"}
# "truffer sözcüğünün çekimi:" gibi satırlar anlam değildir.
not_meaning = re.compile(
    r"sözcüğünün|kelimesinin (?:çoğul|çekim)|çekimi\b|çoğulu\b|Bu tanımın|şimdilik Vikisözlük|eksik veya hatalı|^(?:Définition|Sens) (?:manquante?|à préciser|à compléter)|à compléter\b|\{\{|\[\[|\]\]|^Bir soyadı|^Bir (?:kadın|erkek|kız) adı|\(Ajouter"
    r"|^(?:\([^)]*\) )?(?:plural|inflection|feminine|masculine|past participle|present participle|gerund|alternative (?:form|spelling)|misspelling|obsolete (?:form|spelling)|synonym) of\b"
    r"|^(?:Pluriel|Féminin|Masculin|Participe|Variante|Première personne|Deuxième personne|Troisième personne)\b.* (?:de|du|d’)\b", re.I)


# En sık fiil çeviri tablolarında dağınık durur, elle yazıldı.
by_hand = {("fr", "être"): "olmak, -dir", ("de", "sein"): "olmak, -dir", ("es", "ser"): "olmak, -dir", ("es", "estar"): "olmak, bulunmak",
           ("it", "essere"): "olmak, -dir", ("zh", "是"): "olmak, -dir", ("en", "be"): "olmak, -dir"}


def levels(code):
    if code == "zh":
        seen = {}
        for name in ["hsk2", "hsk3"]:
            for word in json.loads((data / f"{name}.json").read_text()):
                seen.setdefault(word["hanzi"], [m for r in word["readings"][:1] for m in r["meanings"][:2]])
        return [(term, term, "", english) for term, english in seen.items()]
    rows = []
    for line in (data / f"levels-{code}.tsv").read_text().splitlines():
        _, term, grammar = line.split("\t")
        plain = re.sub(articles[code], "", term, flags=re.I).strip() if code in articles else term
        rows.append((term, plain, grammar, []))
    return rows


def clean(text):
    text = re.sub(r"\s+", " ", text).strip().rstrip(".;, ")
    return text if len(text) <= 160 else text[:157].rsplit(" ", 1)[0] + "…"


def bare(text, code):
    """Arapça harekeler ve Latince uzatmalar yazımı değiştirmez."""
    return re.sub("[\u064b-\u0652\u0670\u0640]", "", text) if code == "arz" else text


def firm(text):
    """Şedde anlamı değiştirir: خمن gizlenmek, خمّن tahmin etmek."""
    return re.sub("[\u064b-\u0650\u0652\u0670\u0640]", "", text)


def spellings(plain, code):
    """Listedeki yazımın sözlükte aranacak biçimleri, en yakını önce."""
    found = [plain, plain.lower()]
    if code == "fr":
        found += [w.replace("oe", "œ") for w in found]
    if code == "arz":
        found = [firm(plain), bare(plain, code)] + ([bare(plain, code)[2:]] if plain.startswith("ال") and len(plain) > 4 else [])
    return list(dict.fromkeys(found))


def gloss(entry):
    """İlk yaşayan anlam, yoksa ilk eskimiş anlam."""
    spare = ""
    for sense in entry.get("senses", []):
        texts, tags = sense.get("glosses") or [], set(sense.get("tags", []))
        if not texts or tags & skip_tags or sense.get("form_of"):
            continue
        # "table (…); specific uses include:" → table (…)
        text = clean(re.sub(r"[;,(]?\s*(?:especially|specifically|specific uses include|including|such as)?\s*:$", "", texts[0].strip()))
        if not any(c.isalpha() for c in text) or not_meaning.search(texts[0].split("\n")[0].strip()) or not_meaning.search(text):
            continue
        if not tags & old_tags:
            return text
        spare = spare or text
    return spare


def table(entry):
    """Çeviri tablosu: her anlam için dil → karşılıklar, sayfadaki sırayla."""
    rows = {}
    for item in itertools.chain(entry.get("translations") or [], *[s.get("translations") or [] for s in entry.get("senses", [])]):
        code = known.get(item.get("lang_code") or item.get("code"))
        text = re.sub(r"\s*\b[mfn]?\|.*$", "", clean(item.get("word") or ""))
        tags = item.get("tags") or []
        if not code or not text or len(text) > 60 or "..." in text or "…" in text or old_tags & set(tags):
            continue
        if code == "zh":
            # Lehçeler ve geleneksel yazım alınmaz: "確定 /确定" → 确定
            if any(t not in ("Mandarin", "Simplified-Chinese") and t[:1].isupper() for t in tags):
                continue
            text = text.split("/")[-1].strip()
            if not re.search("[\u4e00-\u9fff]", text):
                continue
        if code == "arz" and any(t.endswith("-Arabic") and t != "Egyptian-Arabic" for t in tags):
            continue
        found = rows.setdefault(str(item.get("sense") or ""), {}).setdefault(code, [])
        if bare(text, code) not in [bare(w, code) for w in found]:
            # Mısır ağzındaki karşılık öne geçer.
            found.insert(0 if "Egyptian-Arabic" in tags else len(found), text)
    return list(rows.values())


def parse(job):
    name, lines, wanted = job[0], job[1], parse.wanted
    found = []
    for line in lines:
        entry = json.loads(line)
        code, word = known.get(entry.get("lang_code")), entry.get("word")
        if code not in wanted or not word:
            continue
        rows = table(entry) if (name, code) in [("en-en", "en"), ("fr", "fr")] else []
        if code == "arz":
            full = {firm(f.get("form") or "") for f in entry.get("forms") or [] if "canonical" in (f.get("tags") or [])}
            word = next((f for f in full if "\u0651" in f and f in wanted[code]), bare(word, code))
        listed = word in wanted[code]
        # Listede olmayan İngilizce madde, tablosunda aranan bir kelime varsa köprü olur.
        bridge = name == "en-en" and any(bare(w, c) in wanted.get(c, ()) for row in rows for c, words in row.items() for w in words)
        text = gloss(entry) if listed else ""
        weight = sum(len(words) for row in rows for words in row.values())
        if text or (rows and (listed or bridge)):
            found.append((name.split("-")[0], code, word, entry.get("pos"), text, rows, weight))
        # Çekimli biçimler: toute → tout, يرى → رأى. Kendi maddesi yoksa kullanılır.
        if name.startswith("en-"):
            forms = {bare(f.get("form") or "", code) for f in entry.get("forms") or []} - {word}
            for form in forms & wanted[code]:
                text = text or gloss(entry)
                if text:
                    found.append(("çekim", code, form, entry.get("pos"), text, rows if listed or bridge else [], weight))
    return found


def start(wanted):
    parse.wanted = wanted


def jobs():
    for name in ["tr", "fr", "en-en", "en-fr", "en-de", "en-es", "en-it", "en-arz"]:
        with gzip.open(source / f"{name}.gz", "rb") as lines:
            while chunk := list(itertools.islice(lines, 4000)):
                yield name, chunk


def extract(lists):
    wanted = {code: {w for _, plain, _, _ in rows for w in spellings(plain, code)} for code, rows in lists.items()}
    with multiprocessing.Pool(max(2, (os.cpu_count() or 4) - 2), start, (wanted,)) as pool:
        # Bellek dolmasın diye işler sırayla beslenir.
        gate = multiprocessing.Semaphore(40)
        def feed():
            for job in jobs():
                gate.acquire()
                yield job
        found = []
        for part in pool.imap_unordered(parse, feed()):
            gate.release()
            found += part
    return found


def main():
    lists = {code: levels(code) for code in decks}
    saved = source / "ara.pickle"
    if saved.exists():
        found = pickle.loads(saved.read_bytes())
    else:
        found = extract(lists)
        saved.write_bytes(pickle.dumps(found))

    glosses, tables, bridges = collections.defaultdict(list), collections.defaultdict(list), collections.defaultdict(list)
    # Aynı yazımlı maddelerden çok kullanılanı öne geçer: truck → kamyon, küçük tekerlek değil.
    found.sort(key=lambda f: -f[6])
    for edition, code, word, pos, text, rows, _ in found:
        if text and not not_meaning.search(text):
            glosses[edition, code, word].append((pos, text))
        if edition == "çekim":
            continue
        if rows:
            tables[code, word].append((pos, rows))
        if code == "en":
            for row in rows:
                for c, words in row.items():
                    for w in words:
                        bridges[c, bare(w, c)].append((word, pos, row))

    # Karşılığın kaç maddede geçtiği. Çok nadir eş anlamlılar atılır: mesa kalır, expremijo çıkar.
    common = collections.Counter((c, w) for *_, rows, _ in found for row in rows for c, words in row.items() for w in words)

    def suits(pos, grammar):
        """0 en iyi. Tür listede yazmıyorsa hepsi eşittir, yazıp tutmuyorsa alınmaz."""
        wanted = [kinds[g] for g in re.split(r" · |, ", grammar) if g in kinds]
        return next((i for i, k in enumerate(wanted) if pos in k), None if wanted else 0)

    def best(rows, grammar):
        ranked = [(rank, i, value) for i, (pos, value) in enumerate(rows) if (rank := suits(pos, grammar)) is not None]
        return min(ranked, key=lambda r: r[:2])[2] if ranked else None

    def heads(text):
        """Anlamın başındaki İngilizce karşılıklar: "to determine; to fix" → determine, fix"""
        text = re.sub(r"\([^)]*\)", "", text)
        return [re.sub(r"^(?:to|a|an|the) ", "", part.strip().lower()) for part in re.split(r"[;,/·]", text) if part.strip()]

    for deck in decks:
        out, count = [], collections.Counter()
        for term, plain, grammar, english in lists[deck]:
            names = spellings(plain, deck)
            def own(edition):
                return next((t for s in names if (t := best(glosses[edition, deck, s], grammar))), "")
            # Tür tutmuyorsa son çare başka türdeki anlam: "allesamt" listede zarf, sözlükte zamir.
            loose = next((g[0][1] for s in names if (g := glosses["en", deck, s] or glosses["çekim", deck, s])), "")
            row = {"en": "" if deck == "zh" else own("en") or own("çekim") or loose, "tr": own("tr"), "fr": own("fr")}
            # Kelimenin kendi maddesindeki çeviri tablosu: karşılığı olan ilk anlam.
            direct = next((t for s in names if (t := best(tables[deck, s], grammar))), None) or []
            shared = []
            if deck != "en":
                # Köprü: aynı anlamın satırında hem bu kelime hem hedef dil bulunan İngilizce madde.
                hints = [h for text in (english or [row["en"]]) for h in heads(text)]
                near = [(hints.index(head.lower()), -sum(map(len, r.values())), i, r) for i, (head, pos, r) in enumerate(b for s in names for b in bridges[deck, s])
                        if head.lower() in hints and suits(pos, grammar) is not None]
                # Aynı karşılığın satırlarından en yaygın anlam, yani en çok dile çevrilen önce gelir.
                shared = [r for *_, r in sorted(near, key=lambda n: n[:3])]
            for target in targets:
                if target == deck:
                    continue
                words = next((r[target] for r in itertools.chain(direct[:1], shared, direct[1:]) if r.get(target)), None)
                # Kelimenin kendi maddesi dolaylı karşılıktan, kendi çeviri tablosu uzun açıklamadan önce gelir.
                if words and target != "en" and (direct or not row.get(target)):
                    top = max(common[target, w] for w in words)
                    row[target] = ", ".join([w for w in words if common[target, w] * 4 >= top][:3])
            # Kalıp artığı kalan hücre boş bırakılır.
            row = {t: "" if re.search(r"\{\{|\[\[|\]\]|\}\}", w or "") else w for t, w in row.items()}
            if (deck, term) in by_hand and grammar in ("", "fiil"):
                row["tr"] = by_hand[deck, term]
            count.update(t for t in targets if row.get(t)); count["hiç"] += not any(row.values())
            if any(row.values()):
                out.append("\t".join([term] + [row.get(t, "").replace("\t", " ") for t in targets]))
        (data / f"meanings-{deck}.tsv").write_text("\n".join(out) + "\n")
        size = len(lists[deck])
        print(f"{deck:4}{size:6}", " ".join(f"{t} %{100 * count[t] // size}" for t in targets), "hiç", count["hiç"])


if __name__ == "__main__":
    main()
