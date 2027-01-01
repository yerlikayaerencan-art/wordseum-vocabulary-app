# Wordseum: Mac Menü Çubuğu ve Windows İçin Kelime Uygulaması

[English](README.md)

**Öğrendiğin dillerden her gün birkaç kelime, tek tık uzağında.**

Wordseum küçük bir *kelime müzesidir*. Kelime kartlarını menü çubuğunda tutar. İki iş arasında bakarsın, sevdiğini yıldızlarsın, bildiğini çarpıyla kaldırırsın. Ertesi gün yenileri gelir. A1–C2 ve HSK listeleri hazırdır, kendi listeni de herhangi bir ekran görüntüsünden kurabilirsin.

**[Mac veya Windows için indir](https://github.com/yerlikayaerencan-art/wordseum-vocabulary-app/releases/latest)**

![Günün kelimeleri, her dil için bir kart](docs/today.png)

## Neler yapar

- **Dokuz dil.** Çince, İngilizce, Fransızca, Almanca, İspanyolca, İtalyanca, Mısır Arapçası, Latince ve Türkçe. Çalıştıklarını ekle, ötekiler görünmesin.
- **Hazır seviyeler.** A1’den C2’ye yaklaşık 40.700 kelime, Çincede HSK 2.0 ve HSK 3.0 listelerinin tamamı. Birkaç seviyeyi aynı anda seçebilirsin.
- **Kendi listelerin.** Her dilde istediğin kadar liste aç, kelimeleri aralarında taşı.
- **Artikel önde.** Almanca, Fransızca, İspanyolca ve İtalyanca isimler artikeliyle ve cinsiyetine göre renkli görünür.
- **Ekran görüntüsünden kelime.** Görüntüyü uygulamayla paylaş. Kelimeyi okur, dilini bulur, hangi listeye gireceğini sorar.
- **★ ve ✕.** Yıldızlı kelime daha sık gelir. Çarpı koyduğun kelime artık gelmez.
- **Aralıklı tekrar.** Hatırladığın kelime daha geç geri döner.
- **Çizgi sırası.** Çince karakterler adım adım çizilir.
- **Anlam dili sana kalmış.** Her dil için ayrı seçilir, İngilizce–İngilizce de olur.
- **Dokuz dilde arayüz.**

![Menü çubuğunda üç kart](docs/menu-bar.png)

![Almanca kelimeler, artikelleri ve listeleri](docs/list.png)

## Mac

Apple işlemcili Mac ve macOS 15 veya sonrası gerekir.

1. [Son sürümden](https://github.com/yerlikayaerencan-art/wordseum-vocabulary-app/releases/latest) `Wordseum-Mac.zip` dosyasını indir ve aç.
2. **Wordseum.app** dosyasını Uygulamalar klasörüne taşı.
3. Uygulama Apple sertifikasıyla imzalı değil, bu yüzden macOS ilk açılışta engeller. Bir kez açmayı dene, sonra **Sistem Ayarları → Gizlilik ve Güvenlik** bölümünde **Yine de Aç** de.
4. Simgesi menü çubuğundadır. Büyük bir masaüstü widget’ı da vardır.

Paylaş menüsünden kelime eklemek için uygulamayı **Sistem Ayarları → Genel → Oturum Açma Öğeleri ve Uzantılar → Paylaşma** bölümünden aç.

Uygulama, Uygulamalar klasöründen ilk açıldığında oturumla birlikte başlamayı açar. Ayarlarından kapatabilirsin.

Kendin derlemek için Apple komut satırı araçlarını kur (`xcode-select --install`) ve `mac/Tools/build-local.sh` çalıştır. Uygulama `mac/build` klasöründe çıkar. `mac/Tools/test-local.sh` sınamaları çalıştırır.

## Windows

Windows 10 (1903 veya sonrası) ve Windows 11 içindir. [Son sürümden](https://github.com/yerlikayaerencan-art/wordseum-vocabulary-app/releases/latest) `Wordseum-Windows.zip` dosyasını indir. Kurulumu [windows](windows/README.md) sayfasında yazar.

## Gizlilik

- Hesap, reklam, izleme ve çerez yoktur. Kelimelerin bilgisayarındaki bir dosyada durur.
- Ekran görüntüleri bilgisayarında okunur, hiçbir yere gönderilmez.
- Hazır kelimelerin anlamları uygulamayla gelir. Bir kelimenin senin dilinde anlamı yoksa ya da yeni kelime eklersen yalnız o kelime [Vikisözlük](https://www.wiktionary.org)’e sorulur. Sözlüğü her dil için ayrı ayrı kapatabilirsin.
- Mac’te sistemin kendi çevirisi dil paketi indirmeyi sorabilir.

## Kelime listeleri

Seviye listeleri üniversite çalışmalarından ve açık projelerden gelir. Resmi bir CEFR kelime listesi yoktur, Avrupa Konseyi yayımlamaz. Latince ve Türkçede hazır seviye, İspanyolcada C2 listesi yoktur. Arapça listesi ölçünlü Arapçadır, Mısır ağzı değildir.

Bütün kaynaklar, lisansları ve yapılan değişiklikler [SOURCES.md](SOURCES.md) dosyasındadır.

## Aynı elden

[Wallseum](https://github.com/yerlikayaerencan-art/wallseum-daily-art-wallpaper/blob/main/README.tr.md) ünlü tabloları hikâyeleriyle birlikte masaüstüne asar.

## Lisans

Kaynağı açıktır, ticari kullanımı yasaktır. Kod [PolyForm Noncommercial 1.0.0](LICENSE.md) ile paylaşılır: Kişisel ve ticari olmayan amaçlarla kullanabilir, değiştirebilir ve paylaşabilirsin; satamazsın.

Bu lisans yalnız kodu kapsar. Kelime listeleri, anlamlar ve çizgi verisi kendi lisanslarıyla gelir.
