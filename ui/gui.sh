# shellcheck shell=bash
# ==============================================================================
# Pardus Paket Hijyeni ve Mini FIM Araci - GUI Arayuzu (ui/gui.sh)
# ==============================================================================
# Bu dosya pardus-fim-audit.sh tarafindan source edilir; birincil olarak yad,
# yoksa zenity uzerinden grafik arayuz sunar ve yalnizca lib/core.sh
# fonksiyonlarini cagirir.

GUI_TITLE="Pardus Paket Hijyeni ve Mini FIM Araci"
_GUI_TMP_FILES=()

_gui_cleanup() {
    local f
    for f in "${_GUI_TMP_FILES[@]:-}"; do
        if [[ -n "$f" && -f "$f" ]]; then
            rm -f -- "$f"
        fi
    done
    _GUI_TMP_FILES=()
}

# ------------------------------------------------------------------------------
# Ortak Diyalog Yardimcilari (yad birincil, zenity fallback)
# ------------------------------------------------------------------------------
_gui_info() {
    local title="$1"
    local message="$2"

    case "$GUI_TOOL" in
        yad)
            yad --info \
                --title="$title" \
                --text="$message" \
                --no-markup \
                --width=540 \
                --button="Tamam:0" \
                2>/dev/null || true
            ;;
        zenity)
            zenity --info \
                --title="$title" \
                --text="$message" \
                --no-markup \
                --width=540 \
                2>/dev/null || true
            ;;
    esac
}

_gui_error() {
    local title="$1"
    local message="$2"

    case "$GUI_TOOL" in
        yad)
            yad --error \
                --title="$title" \
                --text="$message" \
                --no-markup \
                --width=540 \
                --button="Tamam:0" \
                2>/dev/null || true
            ;;
        zenity)
            zenity --error \
                --title="$title" \
                --text="$message" \
                --no-markup \
                --width=540 \
                2>/dev/null || true
            ;;
    esac
}

# Donus kodlari: 0 = Evet, 1 = Hayir, 2 = Pencere kapatildi / ESC
_gui_confirm() {
    local title="$1"
    local prompt="$2"
    local rc=0

    case "$GUI_TOOL" in
        yad)
            if yad --question \
                --title="$title" \
                --text="$prompt" \
                --no-markup \
                --width=540 \
                --button="Hayir:1" \
                --button="Evet:0" \
                2>/dev/null; then
                return 0
            else
                rc=$?
                if [[ "$rc" -eq 1 ]]; then
                    return 1
                fi
                return 2
            fi
            ;;
        zenity)
            if zenity --question \
                --title="$title" \
                --text="$prompt" \
                --no-markup \
                --width=540 \
                --ok-label="Evet" \
                --cancel-label="Hayir" \
                2>/dev/null; then
                return 0
            else
                return 1
            fi
            ;;
    esac
    return 2
}

_gui_show_file() {
    local title="$1"
    local file_path="$2"

    if [[ ! -f "$file_path" || ! -r "$file_path" ]]; then
        _gui_error "Dosya Hatasi" "Goruntulenecek dosya okunamadi: ${file_path}"
        return 1
    fi

    case "$GUI_TOOL" in
        yad)
            yad --text-info \
                --title="$title" \
                --filename="$file_path" \
                --width=820 \
                --height=540 \
                --fontname="Monospace 10" \
                --button="Kapat:0" \
                2>/dev/null || true
            ;;
        zenity)
            zenity --text-info \
                --title="$title" \
                --filename="$file_path" \
                --width=820 \
                --height=540 \
                --font="Monospace 10" \
                2>/dev/null || true
            ;;
    esac
    return 0
}

_gui_show_text() {
    local title="$1"
    local content="$2"
    local tmp_file

    if ! tmp_file="$(mktemp /tmp/pardus-fim-gui.XXXXXX)"; then
        log_error "GUI gecici dosyasi olusturulamadi."
        _gui_error "Hata" "Gecici dosya olusturulamadi."
        return 1
    fi
    _GUI_TMP_FILES+=("$tmp_file")

    printf '%s\n' "$content" > "$tmp_file"
    _gui_show_file "$title" "$tmp_file"
    rm -f -- "$tmp_file"
    return 0
}

_gui_menu() {
    local title="$1"
    local prompt="$2"
    shift 2

    local choice=""
    local rc=0

    case "$GUI_TOOL" in
        yad)
            if choice="$(yad --list \
                --title="$title" \
                --text="$prompt" \
                --no-markup \
                --width=640 \
                --height=360 \
                --column="No" \
                --column="Islem" \
                --print-column=1 \
                --separator="" \
                --button="Cikis:1" \
                --button="Sec:0" \
                "$@" 2>/dev/null)"; then
                rc=0
            else
                rc=$?
            fi
            ;;
        zenity)
            if choice="$(zenity --list \
                --title="$title" \
                --text="$prompt" \
                --width=640 \
                --height=360 \
                --column="No" \
                --column="Islem" \
                --print-column=1 \
                --ok-label="Sec" \
                --cancel-label="Cikis" \
                "$@" 2>/dev/null)"; then
                rc=0
            else
                rc=$?
            fi
            ;;
        *)
            return 1
            ;;
    esac

    if [[ "$rc" -ne 0 ]]; then
        return 1
    fi

    # yad surum farklarinda olasi ayirici/yeni satir kalintilarini temizle
    choice="${choice%%|*}"
    choice="${choice%%$'\n'*}"
    printf '%s\n' "$choice"
    return 0
}

_gui_entry() {
    local title="$1"
    local prompt="$2"
    local default_val="${3:-}"

    local value=""
    local rc=0

    case "$GUI_TOOL" in
        yad)
            if value="$(yad --entry \
                --title="$title" \
                --text="$prompt" \
                --no-markup \
                --entry-text="$default_val" \
                --width=560 \
                --button="Iptal:1" \
                --button="Tamam:0" \
                2>/dev/null)"; then
                rc=0
            else
                rc=$?
            fi
            ;;
        zenity)
            if value="$(zenity --entry \
                --title="$title" \
                --text="$prompt" \
                --entry-text="$default_val" \
                --width=560 \
                --ok-label="Tamam" \
                --cancel-label="Iptal" \
                2>/dev/null)"; then
                rc=0
            else
                rc=$?
            fi
            ;;
        *)
            return 1
            ;;
    esac

    if [[ "$rc" -ne 0 ]]; then
        return 1
    fi

    printf '%s\n' "$value"
    return 0
}

# ------------------------------------------------------------------------------
# Menu Islemleri (yalnizca lib/core.sh fonksiyonlarini cagirir)
# ------------------------------------------------------------------------------
_gui_action_fim_scan() {
    local yn_rc=0
    if _gui_confirm "FIM Tarama Secenegi" \
        "Eslesen (OK) dosyalari da ciktiya dahil etmek ister misiniz?

Hayir: Yalnizca bulgulari (MODIFIED / MISSING / UNREADABLE) goster
Evet : Tum taranan dosyalari (OK dahil) goster"; then
        yn_rc=0
    else
        yn_rc=$?
    fi

    if [[ "$yn_rc" -eq 2 ]]; then
        return 0
    fi

    local output=""
    local rc=0
    if [[ "$yn_rc" -eq 0 ]]; then
        if output="$(run_fim_scan --all 2>&1)"; then
            rc=0
        else
            rc=$?
        fi
    else
        if output="$(run_fim_scan 2>&1)"; then
            rc=0
        else
            rc=$?
        fi
    fi

    local status_text
    case "$rc" in
        0) status_text="TEMIZ - Butunluk ihlali bulunamadi (cikis=0)" ;;
        1) status_text="IHLAL TESPIT EDILDI - MODIFIED/MISSING kayitlari var (cikis=1)" ;;
        4) status_text="KISMI OKUMA - Ihlal yok ancak UNREADABLE dosyalar var (cikis=4)" ;;
        *) status_text="HATA - Tarama tamamlanamadi (cikis=${rc})" ;;
    esac

    local display_text
    display_text="$(printf 'Durum: %s\n----------------------------------------------------------------------\n%s' "$status_text" "$output")"
    _gui_show_text "FIM Butunluk Tarama Sonucu" "$display_text"
}

_gui_action_apt_hygiene() {
    local output=""
    local rc=0
    if output="$(check_apt_hygiene 2>&1)"; then
        rc=0
    else
        rc=$?
    fi

    local status_text
    case "$rc" in
        0) status_text="TEMIZ - Yalnizca resmi Pardus depolari aktif (cikis=0)" ;;
        1) status_text="UYARI - Ucuncu parti depo tespit edildi (cikis=1)" ;;
        *) status_text="HATA - APT denetimi tamamlanamadi (cikis=${rc})" ;;
    esac

    local display_text
    display_text="$(printf 'Durum: %s\n----------------------------------------------------------------------\n%s' "$status_text" "$output")"
    _gui_show_text "APT Depo Hijyeni Sonucu" "$display_text"
}

_gui_action_generate_report() {
    local err_tmp
    if ! err_tmp="$(mktemp /tmp/pardus-fim-gui-err.XXXXXX)"; then
        log_error "GUI hata gecici dosyasi olusturulamadi."
        _gui_error "Hata" "Gecici dosya olusturulamadi."
        return 1
    fi
    _GUI_TMP_FILES+=("$err_tmp")

    local report_path=""
    local rc=0
    if report_path="$(generate_report 2>"$err_tmp")"; then
        rc=0
    else
        rc=$?
    fi

    local err_msg=""
    if [[ -s "$err_tmp" ]]; then
        err_msg="$(cat -- "$err_tmp")"
    fi
    rm -f -- "$err_tmp"

    if [[ "$rc" -ne 0 || -z "$report_path" || ! -f "$report_path" ]]; then
        _gui_error "Rapor Hatasi" "Denetim raporu olusturulamadi (cikis=${rc}).

${err_msg}"
        return 0
    fi

    local report_name
    report_name="$(basename -- "$report_path")"
    _gui_info "Rapor Olusturuldu" "Denetim raporu basariyla olusturuldu:

${report_path}

Icerigi goruntulemek icin Tamam'a basin."
    _gui_show_file "Denetim Raporu: ${report_name}" "$report_path"
}

_gui_menu_cron() {
    while true; do
        local sub_choice=""
        if sub_choice="$(_gui_menu "Cron Gorevi Yonetimi (${GUI_TOOL})" \
            "Zamanlanmis denetim gorevi icin bir islem secin:" \
            "1" "Aktif Cron Gorevi Durumunu Goruntule" \
            "2" "Cron Gorevi Ekle / Zamanlamayi Guncelle" \
            "3" "Cron Gorevini Kaldir" \
            "4" "Ana Menuye Don")"; then
            :
        else
            break
        fi

        if [[ -z "$sub_choice" ]]; then
            continue
        fi

        case "$sub_choice" in
            1)
                local status_out=""
                local status_rc=0
                if status_out="$(cron_status 2>&1)"; then
                    status_rc=0
                else
                    status_rc=$?
                fi

                if [[ "$status_rc" -eq 0 ]]; then
                    _gui_info "Cron Durumu: AKTIF" "Tanimli Pardus FIM cron gorevi:

${status_out}"
                elif [[ "$status_rc" -eq 1 ]]; then
                    _gui_info "Cron Durumu: PASIF" "Aktif bir Pardus FIM cron gorevi bulunamadi."
                else
                    _gui_error "Cron Durumu: HATA" "Cron durumu sorgulanamadi (cikis=${status_rc}):

${status_out}"
                fi
                ;;
            2)
                local default_sched="${CRON_SCHEDULE:-0 3 * * *}"
                local new_sched=""
                if new_sched="$(_gui_entry "Cron Zamanlamasi" \
                    "5 alanli cron zamanlama ifadesini girin (dk saat gun ay haftanin_gunu):
Ornek: 0 3 * * * (her gun saat 03:00)" \
                    "$default_sched")"; then
                    :
                else
                    continue
                fi

                if [[ -z "${new_sched//[[:space:]]/}" ]]; then
                    continue
                fi

                local inst_out=""
                local inst_rc=0
                if inst_out="$(cron_install "$new_sched" 2>&1)"; then
                    inst_rc=0
                else
                    inst_rc=$?
                fi

                if [[ "$inst_rc" -eq 0 ]]; then
                    _gui_info "Cron Eklendi" "${inst_out}"
                else
                    _gui_error "Cron Hatasi" "Cron gorevi eklenemedi (cikis=${inst_rc}):

${inst_out}"
                fi
                ;;
            3)
                if ! _gui_confirm "Cron Kaldirma Onayi" \
                    "Aktif Pardus FIM cron gorevi crontab'tan kaldirilsin mi?

(Diger kullanici cron gorevlerine dokunulmaz.)"; then
                    continue
                fi

                local rem_out=""
                local rem_rc=0
                if rem_out="$(cron_remove 2>&1)"; then
                    rem_rc=0
                else
                    rem_rc=$?
                fi

                if [[ "$rem_rc" -eq 0 ]]; then
                    _gui_info "Cron Kaldirildi" "${rem_out}"
                else
                    _gui_error "Cron Hatasi" "Cron gorevi kaldirilamadi (cikis=${rem_rc}):

${rem_out}"
                fi
                ;;
            4)
                break
                ;;
            *)
                ;;
        esac
    done
}

run_gui() {
    if [[ $# -gt 0 ]]; then
        log_error "--gui kipi ek parametre kabul etmez: '$*'"
        return 2
    fi

    if [[ -z "${DISPLAY:-}" && -z "${WAYLAND_DISPLAY:-}" ]]; then
        log_error "Grafik ortami bulunamadi (DISPLAY veya WAYLAND_DISPLAY tanimli degil). Terminal ortaminda '--tui' veya '--cli' kipini kullanin."
        return 1
    fi

    if [[ -z "${GUI_TOOL:-}" ]]; then
        if command -v yad >/dev/null 2>&1; then
            GUI_TOOL="yad"
        elif command -v zenity >/dev/null 2>&1; then
            GUI_TOOL="zenity"
        else
            log_error "GUI kipi icin 'yad' veya 'zenity' bulunamadi."
            return 1
        fi
    fi

    trap '_gui_cleanup' EXIT INT TERM
    log_info "GUI oturumu baslatildi (arac=${GUI_TOOL})."

    while true; do
        local choice=""
        if choice="$(_gui_menu "$GUI_TITLE (${GUI_TOOL})" \
            "Yapmak istediginiz islemi secin:" \
            "1" "FIM Paket Butunlugu Taramasi (dpkg MD5)" \
            "2" "APT Depo Hijyeni Denetimi (.list / .sources)" \
            "3" "Tam Denetim Raporu Uret ve Goruntule" \
            "4" "Zamanlanmis Gorev (Cron) Yonetimi" \
            "5" "Cikis")"; then
            :
        else
            log_info "GUI oturumu kullanici tarafindan sonlandirildi (Cancel/ESC)."
            break
        fi

        if [[ -z "$choice" ]]; then
            continue
        fi

        case "$choice" in
            1) _gui_action_fim_scan ;;
            2) _gui_action_apt_hygiene ;;
            3) _gui_action_generate_report ;;
            4) _gui_menu_cron ;;
            5)
                log_info "GUI oturumu kapatildi."
                break
                ;;
            *)
                ;;
        esac
    done

    _gui_cleanup
    return 0
}
