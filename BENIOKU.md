# Fısıltılar (Whispers)

> English: [README.md](README.md).

World of Warcraft: Forever için Knight Online'daki gibi özel mesaj pencereleri veren küçük bir addon (oyunda **Fısıltılar**, İngilizcede **Whispers**). Her kişiye ayrı küçük pencere açılır, küçültünce yanıp sönen sekmeye döner. Tek başına çalışır; [AI Sohbet](https://github.com/berkegulec/wow-ai-bridge) yalnız çeviri için, isteğe bağlı.

## Neler yapar

- **Kişi başına pencere.** Biri fısıldayınca o kişinin küçük penceresi açılır (savaştayken yalnız sekmesi çıkar, klavye elinden alınmaz). Alttaki kutuya yazıp Enter'a basınca ona fısıltı gider. Normal sohbete `/w isim ...` yazınca da pencere açılır. Battle.net fısıltıları da aynı yoldan geçer.
- **WhatsApp gibi baloncuklar.** Karşının mesajları solda koyu gri, seninkiler sağda turuncu-kahve baloncukta, her birinin saati içinde; gün değişince ortada Bugün / Dün / tarih, AFK ve çevrimdışı bildirimleri ortada. Uzun mesaj genişliğin dörtte üçünde alt satıra geçer; az mesaj varken pencerenin altında durur.
- **Sekmeler.** Küçült düğmesi pencereyi sohbet kutusunun üstündeki şeritte bir sekmeye çevirir (sekmeyi sürükleyince şerit taşınır). Yeni mesaj gelince sekme yanıp söner ve okunmamış sayısını gösterir, fısıltı sesi çalar, ekranın üstünde kısa bir bildirim çıkar. Sekmeye tık açar, sağ tık kapatır.
- **Geçmiş ve yerler.** Kişi başına son 100 satır, pencerelerin yeri ve boyu, şerit ve hangi pencerenin açık ya da küçük olduğu karakter başına saklanır (`WhispersCharDB`), `/reload` ve yeniden girişten sonra geri gelir. Pencereyi kapatınca geçmiş kalır (ayardan kapatılabilir).
- **Konuşmalar listesi.** Şeridin başındaki **PM** düğmesi (ya da tek başına `/pm`) yazıştığın herkesi en yenisi üstte listeler: isim, okunmamış sayısı, saat ve son satır. İsimde ya da mesajda arar (büyük/küçük harf ve Türkçe harf fark etmez, "yardim" yazınca "Yardım" bulunur). Satıra tık o pencereyi açar, iki kez sağ tık o konuşmayı siler.
- **Normal sohbet.** Fısıltılar varsayılan olarak sol alttaki sohbet kutusunda görünmez (GM fısıltıları kalır; R tuşu yine son yazana cevap verir). AFK/meşgul cevapları ve "oyuncu bulunamadı" o kişinin penceresine yazılır.
- **İsteğe bağlı çeviri.** AI Sohbet yüklüyse gelen satırların yanında [Çevir] çıkar; çeviriyi AI Sohbet yapar, cevap pencereye de yazılır.
- **Türkçe ve İngilizce.** Dil oyuna göre seçilir (oyun Türkçeyse ya da WoWTR kuruluysa Türkçe), ayarlardan değişir.

## Komutlar ve ayarlar

`/pm <isim> [mesaj]` pencere açar (mesaj yazarsan gönderir), tek başına `/pm` konuşma listesini, `/pm ayarlar` (ya da listedeki Ayarlar düğmesi) ayarları açar: gelen fısıltı (pencere açılsın, savaşta sekme / hep açılsın / yalnız sekme), /w ile pencere, sohbette gizle, yanıp sönme, ses, bildirim, geçmiş kalsın, PM düğmesi, [Çevir], yazı boyutu, dil. `/fisilti` ve `/whispers` da `/pm` gibi çalışır. Oyunun Esc > Ayarlar > AddOns listesinde Fısıltılar sayfası var; düğmeleri ayarları ve konuşma listesini açar.

## Kurulum

`Whispers` klasörünü `World of Warcraft\_forever_\Interface\AddOns` içine kopyala, oyunu tamamen kapatıp aç (yeni addon'u oyun yalnız açılışta görür; ilk seferde `/reload` yetmez).

## Geliştirme

Kodda yazının anahtarı İngilizcesi, Türkçesi `Whispers/Locale_tr.lua`'da. Sınamalar (Python 3 ve Lua 5.1 DLL'i; ayrıntı [tools/lua/README.md](tools/lua/README.md)):

```powershell
foreach ($t in "luacompile","lualocals","luaupval","luacheck_lite","luaorder") { python tools\lua\$t.py Whispers\Whispers.lua }
python tools\lua\whisperstest.py Whispers\Whispers.lua
```

## Lisans

[MIT](LICENSE). Addon'la gelen Noto Sans fontu SIL Open Font License 1.1 ile: [Whispers/Fonts/OFL.txt](Whispers/Fonts/OFL.txt).
