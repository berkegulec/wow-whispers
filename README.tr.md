# Fısıltılar (Whispers)

> English: [README.md](README.md).

World of Warcraft: Forever için Knight Online'daki gibi özel mesaj pencereleri veren küçük bir addon (oyunda **Fısıltılar**, İngilizcede **Whispers**). Her kişiye ayrı küçük pencere açılır, küçültünce yanıp sönen sekmeye döner. Tek başına çalışır; [AI Sohbet](https://github.com/berkegulec/wow-ai-bridge) yalnız çeviri için, isteğe bağlı.

## Neler yapar

- **Kişi başına pencere, savaşta güvenli.** Biri fısıldayınca o kişinin küçük penceresi açılır; savaştayken yalnız sekmesi çıkar ki klavye elinden alınmasın, açık PM pencereleri de savaş başlayınca gizlenip savaş biter bitmez geri gelir. Fare uzaktayken ve yazmıyorken pencereler %55 opaklığa iner, üzerine gelince ya da yazarken %100 netleşir. İsteğe bağlı süzgeçle yabancılar (arkadaş, Battle.net, lonca, grup, sabitlenenler ve eski giden yazışmaların dışındakiler) pencere açmak yerine yalnız sekmeye düşer. Normal sohbete `/w isim ...` yazınca da pencere açılır; Battle.net fısıltıları da aynı yoldan geçer.
- **WhatsApp gibi baloncuklar, bağlantılar ve kopyalama.** Karşının mesajları solda koyu gri, seninkiler sağda turuncu-kahve baloncukta, her birinin saati içinde; gün değişince ortada Bugün / Dün / tarih, AFK ve çevrimdışı bildirimleri ortada. Uzun mesaj genişliğin dörtte üçünde alt satıra geçer; az mesaj varken pencerenin altında durur. Web ve Discord bağlantıları (`https://`, `www.`, `discord.gg/`) tıklanabilir olur ve kopyalama kutusunu (`Ctrl+C`, kapatmak için `Esc`) açar; oyunun eşya ve büyü bağlantılarını bozmaz. Baloncuğa sağ tık o mesajı, `Shift`+sağ tık tüm konuşma geçmişini kopyalar.
- **Durum noktası, notlar, sabitleme ve oyuncu menüsü.** Pencere başlığında, küçültülmüş sekmelerde ve konuşma satırlarında canlı durum noktası (çevrimiçi, uzakta, çevrimdışı), başlıkta ve listede ismin yanında kısa notun ya da oyuncunun oyunu/bölgesi görünür; başlığın üzerine gelince durum, seviye ve sınıf, lonca, bölge ya da oyun, BattleTag ve not kutucuğu çıkar. Başlıktaki `...` düğmesi, başlığa sağ tık ya da `/pm` listesinde satıra sağ tık hızlı oyuncu menüsünü açar: Gruba davet et, `/who`, Not ekle/düzenle, Sabitle/kaldır, Arkadaş ekle, İsmi kopyala, Engelle ve 2 tıkla Konuşmayı sil. Sabitlenen konuşmalar (`*`) `/pm` listesinin en üstünde kalır ve 60 kişi sınırında hiç silinmez.
- **Sekmeler.** Küçült düğmesi pencereyi sohbet kutusunun üstündeki şeritte bir sekmeye çevirir (sekmeyi sürükleyince şerit taşınır); sekmede canlı durum noktası, üzerine gelince de durum ve son mesaj ipucu görünür. Yeni mesaj gelince sekme yanıp söner ve okunmamış sayısını gösterir, fısıltı sesi çalar, ekranın üstünde kısa bir bildirim çıkar. Sekmeye tık açar, sağ tık kapatır.
- **Ortak geçmiş, karakter başına düzen.** Konuşmalar (kişi başına son 100 satır), sabitlemeler ve kişi notları varsayılan olarak hesaptaki tüm karakterlerde ortaktır (`WhispersDB`); diğer karakterlerinden kalan satırlarda `KarakterAdı · SS:DD` yazar. Açık ya da küçük pencere durumları, okunmamış sayıları, pencere yerleri/boyutları ve sekme şeridi karakter başına saklanır (`WhispersCharDB`), `/reload` ve yeniden girişten sonra geri gelir. Pencereyi kapatınca geçmiş kalır (ayardan kapatılabilir).
- **Konuşmalar listesi.** Şeridin başındaki **PM** düğmesi (ya da tek başına `/pm`) yazıştığın herkesi sabitlenenler en üstte ve en yenisi önde listeler: durum noktası, isim, not ya da oyun/bölge, okunmamış sayısı, saat ve son satır. İsimde, notta ya da mesajda arar (büyük/küçük harf ve Türkçe harf fark etmez, "yardim" yazınca "Yardım" bulunur). Satıra tık o pencereyi, sağ tık oyuncu menüsünü açar.
- **Klavye akışı ve normal sohbet.** Fısıltılar varsayılan olarak sol alttaki sohbet kutusunda görünmez (GM fısıltıları kalır), AFK/meşgul cevapları ve "oyuncu bulunamadı" o kişinin penceresine yazılır. `R` tuşu varsayılan olarak son yazan kişinin PM penceresini açıp odaklanır. PM yazı kutusundayken `Tab` önce okunmamış sekmeyi açar, yoksa açık PM pencereleri arasında gezer (`Shift+Tab` ters yönde); `Yukarı`/`Aşağı` ok tuşları gönderdiğin mesajları geri getirir.
- **İsteğe bağlı çeviri.** AI Sohbet yüklüyse gelen satırların yanında [Çevir] çıkar; çeviriyi AI Sohbet yapar, cevap pencereye de yazılır.
- **Türkçe ve İngilizce.** Dil oyuna göre seçilir (oyun Türkçeyse ya da WoWTR kuruluysa Türkçe), ayarlardan değişir.

## Komutlar ve ayarlar

`/pm <isim> [mesaj]` pencere açar (mesaj yazarsan gönderir), tek başına `/pm` konuşma listesini, `/pm ayarlar` (ya da listedeki Ayarlar düğmesi) 3 sekmeli ayar penceresini açar:

- **Genel:** dil, karakterler arası ortak geçmiş, kapatınca geçmiş kalsın, PM düğmesi, `[Çevir]`.
- **Pencere ve savaş:** gelen fısıltı (pencere açılsın / savaşta sekme, hep açılsın, yalnız sekme), yabancılar yalnız sekmeye düşsün, savaşta açık pencereleri gizle, `/w` ile pencere, boştayken pencere opaklığı, yazı boyutu.
- **Bildirim ve sohbet:** fısıltıları sohbette gizle, cevap tuşu (`R`) PM penceresini açsın, sekme yanıp sönsün, fısıltı sesi, üstte bildirim.

`/fisilti` ve `/whispers` da `/pm` gibi çalışır. Oyunun Esc > Ayarlar > AddOns listesinde Fısıltılar sayfası var; düğmeleri ayarları ve konuşma listesini açar.

## Kurulum

`Whispers` klasörünü `World of Warcraft\_forever_\Interface\AddOns` içine kopyala, oyunu tamamen kapatıp aç (yeni addon'u oyun yalnız açılışta görür; ilk seferde `/reload` yetmez).

## Geliştirme

Kodda yazının anahtarı İngilizcesi, Türkçesi `Whispers/Locale_tr.lua`'da. Sınamalar (Python 3 ve Lua 5.1 DLL'i; ayrıntı [tools/lua/README.md](tools/lua/README.md)):

```powershell
foreach ($t in "luacompile","lualocals","luaupval","luacheck_lite","luaorder") { python tools\lua\$t.py Whispers\Whispers.lua }
python tools\lua\luacompile.py Whispers\Locale_tr.lua
python tools\lua\whisperstest.py Whispers\Whispers.lua
```

## Lisans

[MIT](LICENSE). Addon'la gelen Noto Sans fontu SIL Open Font License 1.1 ile: [Whispers/Fonts/OFL.txt](Whispers/Fonts/OFL.txt).
