# Pardus Paket Hijyeni ve Mini FIM Aracı

Pardus (Debian tabanlı) sistemlerde `dpkg` paket bütünlüğünü saf C tabanlı tarayıcı ile denetleyen, klasik `.list` ve DEB822 `.sources` biçimlerinde APT depo hijyenini kontrol eden; **CLI**, **TUI (`whiptail`)** ve **GUI (`yad`/`zenity`)** kiplerini tek çekirdek üzerinden sunan sistem denetim aracı.

## Tanıtım Videosu

Kurulum, derleme ve CLI / TUI / GUI kiplerinin Pardus 25 üzerindeki çalışmasını gösteren tanıtım videosu:

- **YouTube:** https://youtu.be/j_MuRrTzJi4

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
| # | Kriter | Dosya ve Satır Numaraları | Uygulama |
| :-: | :--- | :--- | :--- |
| 1 | Üç çalışma kipi (`--cli`, `--tui`, `--gui`) | `pardus-fim-audit.sh:88-96, 146-177`; `ui/cli.sh:24-195`; `ui/tui.sh:261-302`; `ui/gui.sh:495-555` | Kip seçimi ve yönlendirme; tüm kipler yalnızca `lib/core.sh` fonksiyonlarını çağırır |
| 2 | Cron ile zamanlama | `lib/core.sh:579-636` (`cron_install`), `638-676` (`cron_remove`), `678-704` (`cron_status`); `ui/cli.sh:155-189`; `ui/tui.sh:165-259`; `ui/gui.sh:390-493` | `# PARDUS-FIM-AUDIT` etiketiyle idempotent `crontab` ekleme, kaldırma ve durum sorgulama |
| 3 | Günlük (log) tutma (`>>`, `2>>`) | `lib/core.sh:10-18` (`>> "$LOG_FILE"`, satır `16`), `20-29` (`2>> "$ERR_LOG_FILE"`, satır `26`) | ISO-8601 tarih damgalı işlem ve hata logları (`log_info`, `log_error`) |
| 4 | Fonksiyonlar (en az 3) | `lib/core.sh:10, 20, 32, 100, 170, 188, 333, 411, 579, 638, 678`; `ui/cli.sh:8, 24`; `ui/tui.sh:11-302`; `ui/gui.sh:12-555` | Tek sorumluluklu, modüler Bash fonksiyonları |
| 5 | Koşul ve döngüler (`if`, `case`, `for`/`while`) | `pardus-fim-audit.sh:82-118`; `lib/core.sh:123-160, 198-241, 371-395`; `ui/cli.sh:36-106`; `ui/tui.sh:270-298`; `ui/gui.sh:520-551` | Argüman ayrıştırma, çıkış kodu denetimi, dizin/dosya ve menü döngüleri |
| 6 | Bash dizisi | `config/settings.conf:8-13, 16-19`; `lib/core.sh:105, 196, 341-342, 519`; `pardus-fim-audit.sh:80`; `ui/tui.sh:9`; `ui/gui.sh:10` | `CRITICAL_DIRS`, `OFFICIAL_REPOS`, `base_cmds`, `scanner_args`, `ui_args`, `_TUI_TMP_FILES`, `_GUI_TMP_FILES` |
| 7 | Pipe zinciri (en az 3 komut) | `lib/core.sh:246` (5 komut), `lib/core.sh:267-270` (4 komut) | `printf \| awk \| sort \| uniq -c \| awk` bulgu özeti ve `grep \| sed \| grep \| grep` APT ayıklama hattı |
| 8 | Düzenli ifade (`grep`, `sed`, `awk`) | `lib/core.sh:267-270` (`.list`), `278-318` (DEB822 `.sources`), `386` (alan adı), `530-538` (cron formatı) | `grep -E`, `sed -E` ve `awk` ile aktif depo URL/host ayıklama ve cron doğrulama |
| 9 | Ayarlar (dosya / ortam değişkeni) | `config/settings.conf:1-36`; `lib/core.sh:32-98` (`PARDUS_FIM_*` satır `64-80`); `pardus-fim-audit.sh:97-112, 126-134` | `settings.conf`, `--config <dosya>` ve `PARDUS_FIM_*` ortam değişkeni desteği |
| 10 | Hata kontrolü | `lib/core.sh:100-167` (bağımlılık), `170-183` (yetki/`EUID`), `213-241, 428-450` (çıkış kodu); `pardus-fim-audit.sh:88-124`; `ui/cli.sh:25-117`; `ui/gui.sh:496-504` | Çıkış kodu kontrolü, eksik bağımlılık paket önerisi, `root` uyarısı ve hatalı girdi mesajları |

---

## 5. Doğrulama

```bash
make clean && make
shellcheck -x pardus-fim-audit.sh config/settings.conf lib/core.sh ui/*.sh
```
