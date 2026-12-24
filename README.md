# Codex Panel

Beş ChatGPT oturumunu aynı Mac penceresinden kullanabileceğin bağımsız Türkçe istemci. Yerel Codex CLI üzerinden çalışır. API anahtarı veya panel için ek bir sunucu gerekmez.

## İlk açılış

1. Spotlight’ta **Codex Panel** yazıp uygulamayı aç.
2. **Hesap 1** normalde Mac’teki mevcut Codex girişini kullanır. E-postayı ve planı kontrol et. Beş farklı hesap eklemek istiyorsan sağ üstteki **01** düğmesini aç ve **Ana oturumu koru, burada ayrı hesap kullan** seçeneğini seç. Aynı yerden ana oturuma dönebilirsin.
3. Soldaki boş profilleri sırayla seç. **ChatGPT ile giriş yap** düğmesini kullan. Tarayıcıda doğru e-postayı ve gerekiyorsa Business çalışma alanını seç. Yanlış hesap açılıyorsa paneldeki giriş bağlantısını kopyalayıp gizli bir tarayıcı penceresinde aç. Bağlantıyı ve cihaz kodlarını kimseyle paylaşma.
4. **Proje seç** ile çalışma klasörünü belirle. Proje seçmezsen panel, ilgili hesaba özel bir çalışma klasörü kullanır. Üstteki klasör menüsünden Finder’da açabilirsin.
5. Görevini yazıp gönder. Bir hesap çalışırken başka birine geçebilir ve ayrı görev başlatabilirsin. Her hesapta aynı anda bir görev çalışır. Düzenleme yapılan aynı veya iç içe klasörlerde panel uyarır. Paralel değişikliklerde ayrı Git worktree kullanmak dosya çakışmalarını önlemeye yardımcı olur.

| Kısayol | İşlem |
| --- | --- |
| ⌘1 – ⌘5 | Hesap değiştir |
| ⌘0 | Beş hesabın durumu ve kullanım bilgisi |
| ⌘N | Yeni sohbet |
| ⌘O | Klasör seç |
| ⌘, | Profil adı, plan, kullanım ve bağlantı ayarları |
| ⌘↩ | Gönder |
| ⌃⌘S | Kenar çubuğunu göster veya gizle |

**Kullanımı yenile** yalnızca Codex’in bildirdiği pencereleri gösterir. Oran yoksa panel tahmin üretmez. Hesapların hakları ve kuruluş izinleri ayrı kalır.

## Devret

1. Görevin bitmesini bekle veya durdur. Sohbetin üstündeki **Devret** düğmesini seç.
2. Hedef hesabı, proje yolunu, düzenlenebilir özeti ve yeni isteği kontrol et. Paylaşma iznin olmayan içerikleri çıkar. Bir projeyi devretmek hedef hesaba o klasörde çalışma olanağı verir.
3. **Aktar ve devam et** düğmesiyle hedef hesapta aynı klasörde yeni bir sohbet başlat. Sohbet çubuğundaki bağlantı simgesinden eski ve yeni konuşma arasında gezinebilirsin.

Özet yerel olarak seçilen alıntılardan oluşur. İlk istek, önceki yönlendirmeler, son mesajlar, Codex’in dosya değişikliği olarak bildirdiği yollar ve tanınan test komutları önceliklidir. Uzun içerik kısaltılır. Taslak özet 36.000 karakterle sınırlıdır. Görsellerin kendisi, araçların ham çıktısı, yetki onayları ve gizli model durumu aktarılmaz. Bazı kimlik bilgisi kalıpları otomatik gizlenir. Özeti göndermeden önce mutlaka incele.

Bu özellik bir hesaptaki dahili model belleğini diğerine taşıyamaz. Özet hazırlamak için kaynak hesapta yeni model isteği yapılmaz. Hedefe gönderilen mesaj o hesabın normal kullanımına dahildir. Otomatik hesap değişimi veya ortak kota yoktur. Yalnızca kullanmaya ve aralarında veri aktarmaya yetkili olduğun hesapları kullan.

## Veriler ve izinler

- Ana profil varsayılan olarak `~/.codex` dizinini ve mevcut giriş yöntemini kullanır. Panel ana profilden çıkış yaptırmaz.
- Bağımsız profiller `~/Library/Application Support/Codex Panel/Profiles/` altında ayrı `CODEX_HOME` ve `CODEX_SQLITE_HOME` dizinleri kullanır. Klasörler kullanıcıya özel 0700 izinleriyle oluşturulur. Yönetici zorunlulukları önceliklidir. CLI, dosya tabanlı girişte hassas belirteçleri düz metin `auth.json` içinde tutar. Bu dosyaları, profil klasörlerini ve giriş bağlantılarını paylaşma veya sürüm kontrolüne ekleme.
- Hesap ayrımı aynı macOS kullanıcısı içinde uygulanır. Bu, bağımsız işletim sistemi kullanıcıları kadar dosya yalıtımı sağlamaz. Yalnızca güvendiğin projelerde çalış. İlk aşamada **Salt okunur** seçebilirsin.
- Hesaba özel çalışma klasörleri `~/Library/Application Support/Codex Panel/Projects/` altındadır. Ek hesap bağlantısını kaldırmak ilgili Codex oturumunu kapatır. Eski dosyalar ve yerel geçmiş silinmez. Yeni giriş ayrı klasörle başlar.
- Mac ayarlarında profil adları, son proje yolları, izin tercihi ve son 500 devir bağlantısına ait kimlikler tutulur. Sohbet geçmişini Codex yönetir. Taslaklar bellektedir. Yeni sohbete veya başka bir projeye geçmeden önce taslağını sakla.
- Panel yerel Codex sohbetlerini gösterir. ChatGPT web geçmişinin tümünü, her eklentiyi ve resmî uygulamanın bütün özelliklerini kapsamaz. Desteklenmeyen araç izinlerine otomatik onay verilmez.

## Geliştirme

macOS 14 veya üstü, Swift 5.10 veya üstü ve uyumlu Codex CLI gerekir. Panel önce ChatGPT masaüstü uygulamasındaki Codex’i arar. O bulunamazsa kurulu CLI’ı kullanır. Bu Mac’te masaüstü uygulamasındaki Codex ile test edildi. Uygulama paketi yerel kullanım için ad hoc imzalanır.

```sh
swift test
./scripts/build.sh
open "dist/Codex Panel.app"
```

Testler geçici profiller kullanır. Uçtan uca test, macOS Python 3 ile yalnızca 127.0.0.1 üzerinde çalışan bir deneme servisine bağlanır. Gerçek model isteği göndermez. Arayüz testleri örnek verilerle ekran görüntülerini `.build/screens` dizinine yazar.

### Resmî teknik kaynaklar

[Codex App Server](https://learn.chatgpt.com/docs/app-server) · [Ortam değişkenleri](https://learn.chatgpt.com/docs/config-file/environment-variables) · [Giriş ve yerel saklama](https://learn.chatgpt.com/docs/auth?surface=cli)
