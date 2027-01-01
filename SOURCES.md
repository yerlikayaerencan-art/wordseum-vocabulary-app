# Sources and licences

The code is under the [PolyForm Noncommercial License 1.0.0](LICENSE.md). The data below is not: each set keeps its own licence. Full texts and Turkish notes are in [mac/Data/Lisanslar](mac/Data/Lisanslar).

| Data | Source | Licence |
|---|---|---|
| HSK 2.0 and 3.0 words (`hsk2.json`, `hsk3.json`) | [Complete HSK Vocabulary](https://github.com/drkameleon/complete-hsk-vocabulary), Yanis Zafirópulos | MIT |
| English meanings of Chinese words | [CC-CEDICT](https://www.mdbg.net/chinese/dictionary?page=cc-cedict) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) |
| Stroke order (`strokes.json`) | [Make Me a Hanzi](https://github.com/skishore/makemeahanzi), Shaunak Kishore; © 1999 Arphic Technology | [Arphic Public License](mac/Data/Lisanslar/ARPHICPL.TXT) |
| English A1–B2 | [The CEFR-J Wordlist Version 1.5](https://github.com/openlanguageprofiles/olp-en-cefrj). Compiled by Yukio Tono, Tokyo University of Foreign Studies | Free use with this citation |
| English C1–C2 | [Octanove Vocabulary Profile C1/C2](https://github.com/openlanguageprofiles/olp-en-cefrj), Octanove Labs | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) |
| French, Spanish, German | FLELex, ELELex, DAFlex: [CEFRLex](https://cental.uclouvain.be/cefrlex/), CENTAL, UCLouvain | [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/) |
| Italian, Arabic | [Kelly Project](https://ssharoff.github.io/kelly/), University of Leeds | [CC BY-NC-SA 2.0](https://creativecommons.org/licenses/by-nc-sa/2.0/) |
| Noun genders, built-in meanings (`meanings-*.tsv`) and online lookups | [Wiktionary](https://www.wiktionary.org) contributors; the built-in meanings come from the [kaikki.org](https://kaikki.org/dictionary/) extracts of the English, French and Turkish editions | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) |
| 68 advanced English and French words with Turkish notes (`advanced.json`) | Written for this project | PolyForm Noncommercial 1.0.0 |

## What was changed

- Only the word, level and part of speech were kept from the level lists. Duplicates were removed and genders were added to nouns.
- French uses the Beacco column of FLELex. For Spanish and German, a word's level is the first one at which it has been seen in at least three texts in total. That rule is ours, not the researchers'.
- For HSK, entries with the same spelling were merged, repeated meanings were removed and surnames were moved behind the main meanings.
- For the built-in meanings, only the words in the level lists were taken, with up to three short translations or the first definition. Where a language had no direct translation, it was found through the English meaning of the word, so some of these are approximate. The script is `mac/Tools/make-meanings.py`.
- The stroke file was reduced to the characters in the HSK lists. Paths and stroke order were not changed.

The adapted lists are shared under the same licences as their originals.
