# Wordseum · Windows

Windows 10 (1903 ve sonrası) ve Windows 11 içindir. Ek kurulum istemez, Windows’la gelen .NET Framework 4.8’i kullanır.

1. ZIP’i sağ tıkla, **Tümünü ayıkla** de. Klasörü kalıcı bir yere koy (örneğin Belgeler).
2. **Wordseum.exe** dosyasını aç. `Veri` klasörü programın yanında kalmalı.
3. Program imzalı değil, Windows uyarı gösterebilir. Dosyayı güvendiğin yerden aldıysan **Ek bilgi → Yine de çalıştır** de.

Simgesi saatin yanındadır. Görünmüyorsa **^** okuna bak.

- Her dilin listeleri, anlam dili ve sözlük ayarı kendi yanındadır.
- Kelimeleri tek tek ya da topluca başka listeye taşıyabilirsin.
- Görüntüye sağ tıklama menüsü ve ekran görüntüsü klasörünü izleme Ayarlar’dan açılır.
- Görüntüden yazı okuma ve seslendirme, Windows’ta kurulu dil paketlerine bağlıdır.
- Yedek dosyası Mac sürümüyle aynıdır.

Kelimelerin `%LOCALAPPDATA%\Wordseum` klasöründedir. Kaldırmak için ayarlardan oturumla başlatmayı ve sağ tık menüsünü kapat, uygulamadan çık, sonra program klasörünü ve bu klasörü sil.

## Kaynaktan derleme

.NET SDK 10 gerekir: bu klasörde `dotnet build -c Release`. Kelime listeleri yandaki `mac` klasöründen kendiliğinden kopyalanır. Denetim derlemesi: `dotnet build -c Release -p:Checks=true`.
