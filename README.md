# Pardus Paket Hijyeni ve Mini FIM Aracı

Pardus (Debian tabanlı) sistemlerde `dpkg` paket bütünlüğünü saf C tabanlı tarayıcı ile denetleyen, klasik `.list` ve DEB822 `.sources` biçimlerinde APT depo hijyenini kontrol eden; **CLI**, **TUI (`whiptail`)** ve **GUI (`yad`/`zenity`)** kiplerini tek çekirdek üzerinden sunan sistem denetim aracı.

---

## 1. Mimari ve Klasör Yapısı

- **C Katmanı (`bin/fim-scanner`)**: `/var/lib/dpkg/info/*.md5sums` kayıtlarını doğrudan `opendir`/`readdir`/`fopen` ve saf C RFC 1321 MD5 (`src/md5.c`) ile doğrular (`system()`/`popen()` ve harici `-dev` bağımlılığı yoktur). `stdout`'a `DURUM|PAKET|DOSYA|BEKLENEN_MD5|MEVCUT_MD5` basar.
- **Bash Çekirdeği (`lib/core.sh`)**: Yapılandırma/env yükleme, ISO-8601 loglama (`>>`, `2>>`), bağımlılık/yetki denetimi, FIM tarama özeti, APT depo hijyeni, birleşik rapor üretimi ve idempotent `crontab` yönetimi.
- **Arayüz Katmanı (`pardus-fim-audit.sh`, `ui/*.sh`)**: İş mantığı tekrarı olmadan yalnızca `lib/core.sh` fonksiyonlarını çağırır.

```text
pardus-fim-audit/
├── Makefile                # -Wall -Wextra -O2 ile derleme (all, clean)
├── pardus-fim-audit.sh     # Ana giriş betiği (--cli | --tui | --gui | --config)
├── config/settings.conf    # CRITICAL_DIRS, OFFICIAL_REPOS, log/rapor ve cron ayarları
├── src/                    # md5.h, md5.c (RFC 1321), fim_scanner.c
├── lib/core.sh             # Tüm ortak iş mantığı
├── ui/                     # cli.sh, tui.sh (whiptail), gui.sh (yad / zenity)
└── docs/screenshots/       # Pardus VM doğrulama ekran görüntüleri
```

---

## 2. Ekran Görüntüleri

| Yardım Çıktısı (`--help`) | Komut Satırı Kipi (`--cli`) |
| :---: | :---: |
| ![Yardım Çıktısı](docs/screenshots/pardus-help.png) | ![CLI Kipi](docs/screenshots/pardus-cli.png) |
| **Terminal Arayüzü (`--tui` / `whiptail`)** | **Grafik Arayüz (`--gui` / `yad`)** |
| ![TUI Kipi](docs/screenshots/pardus-tui.png) | ![GUI Kipi](docs/screenshots/pardus-gui.png) |

---

## 3. Kurulum ve Kullanım

### Bağımlılıklar ve Derleme (Pardus)
```bash
sudo apt update && sudo apt install -y gcc make whiptail yad cron shellcheck
make && chmod +x pardus-fim-audit.sh
```

### Temel Kullanım Örnekleri
```bash
# CLI kipi (root ile tam kapsama önerilir)
sudo ./pardus-fim-audit.sh --cli --scan            # Sadece bulgular (MODIFIED/MISSING/UNREADABLE)
sudo ./pardus-fim-audit.sh --cli --scan --all      # OK kayıtları dahil
./pardus-fim-audit.sh --cli --apt                  # .list ve DEB822 .sources depo hijyeni
sudo ./pardus-fim-audit.sh --cli --report          # Birleşik denetim raporu üret (reports/)

# Cron yönetimi
./pardus-fim-audit.sh --cli --cron-install "0 3 * * *"
./pardus-fim-audit.sh --cli --cron-status
./pardus-fim-audit.sh --cli --cron-remove

# Etkileşimli kipler
sudo ./pardus-fim-audit.sh --tui
./pardus-fim-audit.sh --gui

# Özel ayar dosyası veya PARDUS_FIM_* ortam değişkeniyle ezme (override)
./pardus-fim-audit.sh --cli --config /etc/pardus-fim.conf --report
PARDUS_FIM_REPORT_DIR=/tmp/fim-out PARDUS_FIM_CRON_SCHEDULE="30 2 * * *" \
  ./pardus-fim-audit.sh --cli --report
```

---

## 4. C Tarayıcı Çıkış Kodları ve Teknik Kriterler

### `bin/fim-scanner` Çıkış Kodları
| Kod | Anlam |
| :-: | :--- |
| `0` | Tarama temiz, bütünlük ihlali yok |
| `1` | En az bir `MODIFIED` veya `MISSING` bulgu var |
| `2` | Hatalı komut satırı argümanı |
| `3` | Kritik çalışma hatası (`dpkg` info dizini açılamadı, bellek hatası vb.) |
| `4` | İhlal yok fakat okunamayan (`UNREADABLE`) dosya var (genellikle eksik `root` yetkisi) |

### Teknik Kriterler Eşleştirme Tablosu
| # | Kriter | Dosya(lar) | Uygulama |
| :-: | :--- | :--- | :--- |
| 1 | 3 kip (`--cli`, `--tui`, `--gui`) + ortak çekirdek | `pardus-fim-audit.sh`, `ui/*.sh`, `lib/core.sh` | Tüm kipler yalnızca `lib/core.sh` fonksiyonlarını çağırır |
| 2 | Cron yönetimi (ekle / kaldır / durum) | `lib/core.sh` | `cron_install`, `cron_remove`, `cron_status` (`# PARDUS-FIM-AUDIT`) |
| 3 | Tarih damgalı loglama (`>>`, `2>>`) | `lib/core.sh` | `log_info` (`>> "$LOG_FILE"`) ve `log_error` (`2>> "$ERR_LOG_FILE"`) |
| 4 | Modüler Bash fonksiyonları | `lib/core.sh`, `ui/*.sh` | 10+ tek sorumluluklu fonksiyon |
| 5 | `if`, `case` ve döngüler (`for`, `while`) | `pardus-fim-audit.sh`, `lib/core.sh`, `ui/*.sh` | Argüman ayrıştırma, çıkış kodu denetimi, dizin/menü döngüleri |
| 6 | Bash dizileri | `config/settings.conf`, `lib/core.sh` | `CRITICAL_DIRS`, `OFFICIAL_REPOS`, `scanner_args`, `_TUI_TMP_FILES` |
| 7 | 3+ komutlu pipe zinciri | `lib/core.sh` | `awk -F'\|' '{print $1}' \| sort \| uniq -c \| awk ...` ve APT ayıklama hattı |
| 8 | `grep`/`sed`/`awk` regex | `lib/core.sh` | `.list` (`grep -E`/`sed -E`) ve DEB822 `.sources` (`awk`) URL/host ayrıştırma |
| 9 | Ayar dosyası ve ortam değişkeni | `config/settings.conf`, `lib/core.sh` | `settings.conf` + `PARDUS_FIM_*` override desteği |
| 10 | Hata, bağımlılık ve yetki kontrolü | `lib/core.sh`, `pardus-fim-audit.sh` | Çıkış kodu kontrolü, `command -v`/`-x`, `EUID` uyarısı, girdi doğrulama |

---

## 5. Doğrulama

```bash
make clean && make
shellcheck pardus-fim-audit.sh config/settings.conf lib/core.sh ui/*.sh
```
