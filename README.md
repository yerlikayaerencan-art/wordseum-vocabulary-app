# Wordseum: Vocabulary App for the Mac Menu Bar and Windows Tray

[Türkçe](README.tr.md)

**A few words a day, in the languages you are learning, one click away.**

Wordseum, a small *museum of words*, keeps a small set of word cards in your menu bar. Glance at them between two emails, star the ones you like, cross out the ones you know, and come back tomorrow for the next. Ready-made A1–C2 and HSK lists are included, and you can build your own from any screenshot.

**[Download for Mac or Windows](https://github.com/yerlikayaerencan-art/wordseum-vocabulary-app/releases/latest)**

![Today's words, one card per language](docs/today.png)

## What it does

- **Nine languages.** Chinese, English, French, German, Spanish, Italian, Egyptian Arabic, Latin and Turkish. Add the ones you study, hide the rest.
- **Ready-made levels.** About 40,700 words sorted from A1 to C2, plus the full HSK 2.0 and HSK 3.0 lists for Chinese. Show several levels at once if you like.
- **Your own lists.** Create as many as you want for each language and move words between them.
- **Articles come first.** German, French, Spanish and Italian nouns are shown with their article and coloured by gender.
- **Words from screenshots.** Share an image with the app and it reads the word, finds the language and asks which list to use.
- **★ and ✕.** Starred words come up more often. Words you cross out stop appearing.
- **Spaced review.** A word you remember waits longer before it returns.
- **Stroke order** for Chinese characters, drawn step by step.
- **Meanings in your language.** Choose the language of the meanings separately for each deck, even English to English.
- **Interface in nine languages:** English, Turkish, French, German, Spanish, Italian, Chinese, Arabic and Latin.

![Three cards in the menu bar](docs/menu-bar.png)

![German words with their articles and lists](docs/list.png)

## Mac

Needs Apple silicon and macOS 15 or later.

1. Download `Wordseum-Mac.zip` from the [latest release](https://github.com/yerlikayaerencan-art/wordseum-vocabulary-app/releases/latest) and open it.
2. Move **Wordseum.app** to Applications.
3. The app is not signed with an Apple developer certificate, so macOS blocks it the first time. Open it once, then go to **System Settings → Privacy & Security** and choose **Open Anyway**.
4. Look for the icon in the menu bar. There is also a large desktop widget.

To add words from the Share menu, turn the app on under **System Settings → General → Login Items & Extensions → Sharing**.

The app sets itself to open at login the first time it runs from Applications. You can turn this off in its settings.

To build it yourself, install Apple's command line tools (`xcode-select --install`) and run `mac/Tools/build-local.sh`. The app appears in `mac/build`. `mac/Tools/test-local.sh` runs the checks.

## Windows

For Windows 10 (1903 or later) and Windows 11. Nothing else to install.

1. Download `Wordseum-Windows.zip` from the [latest release](https://github.com/yerlikayaerencan-art/wordseum-vocabulary-app/releases/latest), right-click it and choose **Extract All**.
2. Open **Wordseum.exe**. Keep the `Veri` folder next to it: the word lists are in there.
3. The app is not signed, so Windows may show a warning. Choose **More info → Run anyway**.
4. Look for the icon near the clock, or behind the **^** arrow.

To build it yourself, install the .NET 10 SDK and run `dotnet build windows/Wordseum.csproj -c Release -o out`.

The Windows version is new. Every change is built and checked automatically on a Windows machine at GitHub, but it has not been used daily yet. If something looks wrong, please open an issue with a screenshot.

## Privacy

- No account, no ads, no tracking and no cookies. Your words stay in a file on your computer.
- Screenshots are read on your computer and never uploaded.
- Meanings of the ready-made words come with the app. When a word has no meaning in your language there, or you add a new word, that word alone is looked up on [Wiktionary](https://www.wiktionary.org). You can turn the dictionary off for each language.
- On the Mac, the system's own translation may offer to download a language pack.

## Word lists

The level lists come from university research and open projects. There is no official CEFR word list: the Council of Europe does not publish one. Latin and Turkish have no ready-made levels, Spanish has no C2 list, and the Arabic list is Modern Standard Arabic rather than Egyptian.

[SOURCES.md](SOURCES.md) lists every source, its licence and what was changed.

## From the same maker

[Wallseum](https://github.com/yerlikayaerencan-art/wallseum-daily-art-wallpaper) hangs famous paintings on your desktop, each with its story.

## Licence

The source is open to read, use, change and share for any noncommercial purpose, under the [PolyForm Noncommercial License 1.0.0](LICENSE.md). Selling it or using it commercially is not allowed. Because of that limit, this is *source-available* software rather than open source in the strict sense.

The licence covers the code. The word lists, meanings and stroke drawings keep their own licences, listed in [SOURCES.md](SOURCES.md).
