# Ubuntu Auto Cleaner

Güvenli ve kapsamlı Ubuntu/Debian sistem temizlik aracı.

## Özellikler

### Temizlik İşlemleri
- **APT Paketleri**: Gereksiz paketleri ve önbelleği temizler
- **Sistem Logları**: Journal loglarını 100MB ile sınırlandırır
- **Snap**: Eski snap sürümlerini temizler
- **Docker**: 2 mod - Safe (sadece dangling) veya Aggressive (durdurulmuş container'ları da siler)
- **Flatpak**: Kullanılmayan flatpak uygulamalarını temizler
- **Kullanıcı Önbelleği**: Çöp kutusu ve thumbnail cache'i temizler
- **Temp Dosyalar**: /tmp ve /var/tmp dizinlerini temizler

### Güvenlik
- Root yetkisi kontrolü
- İşletim sistemi doğrulama
- APT veritabanı kilidi kontrolü
- Hata durumunda otomatik durma
- Detaylı loglama
- Docker için varsayılan "safe" mod (çalışan container'lara dokunmaz)

## Kurulum

```bash
# Scripti indirin
git clone https://github.com/OsmanYavuz-web/ubuntu-auto-cleaner.git
cd ubuntu-auto-cleaner

# Çalıştırma izni verin
sudo chmod +x auto-cleaner.sh

# İsteğe bağlı: Sistem genelinde kullanım için
sudo cp auto-cleaner.sh /usr/local/bin/auto-cleaner
```

## Kullanım

### Normal Mod (Onay İster)
```bash
sudo ./auto-cleaner.sh
```

### Dry-Run Modu (Sadece Gösterir)
```bash
sudo ./auto-cleaner.sh --dry-run
# Hiçbir şey silmez, sadece ne yapılacağını gösterir
```

### Otomatik Mod (Onay İstemeden)
```bash
sudo ./auto-cleaner.sh --auto
```

### Docker Agresif Mod
```bash
sudo ./auto-cleaner.sh --docker-aggressive
# Durdurulmuş container'lar ve onların imajları da silinir
# Normalde sadece "dangling" imajlar silinir (güvenli mod)
```

**Docker Modları Karşılaştırması:**

| Mod | Ne Siler? | Risk |
|-----|-----------|------|
| `safe` (varsayılan) | Sadece dangling imajlar | ✅ Güvenli |
| `aggressive` | Durdurulmuş container + dangling imajlar | ⚠️ Durdurulmuş container'ları tekrar başlatamazsınız |

### Cron Job Kurulumu
```bash
sudo ./auto-cleaner.sh --cron
# İnteraktif mod - sıklığı siz seçin:
#   1) Her gün
#   2) Her hafta (Pazar)
#   3) Her ay (1'in)
#   4) Özel (örn: her 6 saatte bir) - 0 */6 * * *
```

### Yardım
```bash
./auto-cleaner.sh --help
```

## Ayarlar

Script başında aşağıdaki ayarları değiştirebilirsiniz:

| Ayar | Varsayılan | Açıklama |
|------|-----------|----------|
| `JOURNAL_MAX_SIZE` | 100M | Journal log maksimum boyut |
| `TRASH_MAX_AGE` | 30 | Çöp kutusu dosya yaşı (gün) |
| `THUMBNAIL_MAX_AGE` | 30 | Thumbnail cache yaşı (gün) |
| `TEMP_MAX_AGE` | 7 | Temp dosya yaşı (gün) |
| `MAX_LOG_AGE` | 30 | Log dosyası saklama süresi (gün) |
| `DOCKER_CLEAN_MODE` | safe | Docker temizlik modu (safe/aggressive) |

## Log Dosyaları

Tüm işlemler log dosyasına kaydedilir:

```bash
/var/log/auto-cleaner/cleaner_YYYYMMDD_HHMMSS.log
```

Eski loglar otomatik olarak temizlenir (30 gün).

## Çıktı Örneği

```
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  Ubuntu Auto Cleaner v1.0.0
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
ℹ Sistem sağlığı kontrol ediliyor...
✓ Boş disk alanı: 15G
✓ İnternet bağlantısı aktif

[1/7] APT paket önbelleği temizleniyor...
✓ Paket temizliği tamamlandı
[2/7] Sistem logları temizleniyor...
✓ Log temizliği tamamlandı
...

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  TEMİZLİK RAPORU
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  Tarih:     2025-01-15 14:30:00
  Disk Alanı: 15G → 18G
  Log Dosyası: /var/log/auto-cleaner/cleaner_20250115_143000.log
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
```

## Cron Job Yönetimi

### İnteraktif Kurulum
```bash
sudo ./auto-cleaner.sh --cron
```
Size 4 seçenek sunulacak:
1. Her gün
2. Her hafta (Pazar)
3. Her ay (1'in)
4. Özel (manuel cron formatı)

### Manuel Cron Job Kurulumu
İsterseniz manuel olarak da ekleyebilirsiniz:
```bash
crontab -e
```

Örnek cron satırları:
```bash
# Her gün saat 02:00
0 2 * * * /path/to/auto-cleaner.sh --auto

# Her 6 saatte bir
0 */6 * * * /path/to/auto-cleaner.sh --auto

# Her Pazar saat 03:00
0 3 * * 0 /path/to/auto-cleaner.sh --auto

# Hafta içi her gün 04:30
30 4 * * 1-5 /path/to/auto-cleaner.sh --auto

# Her gün 02:00 - Docker agresif mod ile
0 2 * * * /path/to/auto-cleaner.sh --auto --docker-aggressive
```

### Mevcut Cron Job'ı Görüntüle
```bash
crontab -l
```

### Cron Job'ı Sil
```bash
crontab -e
# İlgili satırı silin ve kaydedin
```

## Gereksinimler

- Ubuntu 20.04+ veya Debian 11+
- Root yetkisi (sudo)
- Bash 4.0+

### İsteğe Bağlı (Sadece yüklü ise çalışır)
- Snap
- Docker
- Flatpak

## Sorun Giderme

### "Root yetkisi gerektiriyor" Hatası
```bash
sudo ./auto-cleaner.sh
```

### "Başka bir paket yönetim işlemi çalışıyor" Hatası
Bekleyen işlemi tamamlayın veya yeniden başlatın:
```bash
sudo rm /var/lib/dpkg/lock-frontend
sudo rm /var/lib/dpkg/lock
```

### Log Dosyasına Yazma Hatası
Log dizinini manuel oluşturun:
```bash
sudo mkdir -p /var/log/auto-cleaner
sudo chmod 755 /var/log/auto-cleaner
```

## Güvenlik Notları

- Script herhangi bir sistem dosyasını silmez
- Kullanıcı verilerine dokunmaz (sadece cache ve trash)
- Tüm işlemler loglanır
- Dry-run modu ile önce test edin
- **Docker**: Varsayılan "safe" mod çalışan container'lara dokunmaz. Aggresif mod kullanmadan önce durdurulmuş container'ları kontrol edin:
  ```bash
  sudo docker ps -a --filter "status=exited"
  ```

## İletişim

Geliştirici: Osman Yavuz

📧 Email: omnyvz.yazilim@gmail.com

## Katkıda Bulunma

Hata raporları ve öneriler için Issues açabilirsiniz.

---

⚠️ **Önemli**: Betiği çalıştırmadan önce `--dry-run` ile test etmeniz önerilir.
