# shellcheck shell=bash
# ==============================================================================
# Pardus Paket Hijyeni ve Mini FIM Araci - TUI Arayuzu (ui/tui.sh)
# ==============================================================================
# Bu dosya pardus-fim-audit.sh tarafindan source edilir; whiptail uzerinden
# etkilesimli menu sunar ve yalnizca lib/core.sh fonksiyonlarini cagirir.

TUI_TITLE="Pardus Paket Hijyeni ve Mini FIM Araci"
_TUI_TMP_FILES=()

_tui_cleanup() {
    local f
    for f in "${_TUI_TMP_FILES[@]:-}"; do
        if [[ -n "$f" && -f "$f" ]]; then
            rm -f -- "$f"
        fi
    done
    _TUI_TMP_FILES=()
}

_tui_show_msg() {
    local title="$1"
    local message="$2"
    whiptail --title "$title" --msgbox "$message" 13 74 || true
}

_tui_show_file() {
    local title="$1"
    local file_path="$2"

    if [[ ! -f "$file_path" || ! -r "$file_path" ]]; then
        _tui_show_msg "Hata" "Goruntulenecek dosya okunamadi:\n${file_path}"
        return 1
    fi

    whiptail --title "$title" --scrolltext --textbox "$file_path" 22 78 || true
    return 0
}

_tui_show_text() {
    local title="$1"
    local content="$2"
    local tmp_file

    if ! tmp_file="$(mktemp /tmp/pardus-fim-tui.XXXXXX)"; then
        log_error "TUI gecici dosyasi olusturulamadi."
        _tui_show_msg "Hata" "Gecici dosya olusturulamadi."
        return 1
    fi
    _TUI_TMP_FILES+=("$tmp_file")

    printf '%s\n' "$content" > "$tmp_file"
    whiptail --title "$title" --scrolltext --textbox "$tmp_file" 22 78 || true
    rm -f -- "$tmp_file"
    return 0
}

_tui_action_fim_scan() {
    local yn_rc=0
    if whiptail --title "FIM Tarama Secenegi" --defaultno \
        --yesno "Eslesen (OK) dosyalari da ciktiya dahil etmek ister misiniz?\n\nHayir: Yalnizca bulgulari (MODIFIED / MISSING / UNREADABLE) goster\nEvet : Tum taranan dosyalari (OK dahil) goster" \
        12 74; then
        yn_rc=0
    else
        yn_rc=$?
    fi

    if [[ "$yn_rc" -eq 255 ]]; then
        return 0
    fi

    whiptail --title "$TUI_TITLE" \
        --infobox "Paket butunlugu (FIM) taramasi calistiriliyor, lutfen bekleyin..." 8 68 || true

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
    _tui_show_text "FIM Butunluk Tarama Sonucu" "$display_text"
}

_tui_action_apt_hygiene() {
    whiptail --title "$TUI_TITLE" \
        --infobox "APT depo yapilandirmalari (.list ve .sources) denetleniyor..." 8 68 || true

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
    _tui_show_text "APT Depo Hijyeni Sonucu" "$display_text"
}

_tui_action_generate_report() {
    whiptail --title "$TUI_TITLE" \
        --infobox "Tam denetim raporu olusturuluyor (FIM + APT), lutfen bekleyin..." 8 68 || true

    local err_tmp
    if ! err_tmp="$(mktemp /tmp/pardus-fim-tui-err.XXXXXX)"; then
        log_error "TUI hata gecici dosyasi olusturulamadi."
        _tui_show_msg "Hata" "Gecici dosya olusturulamadi."
        return 1
    fi
    _TUI_TMP_FILES+=("$err_tmp")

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
        _tui_show_msg "Rapor Hatasi" "Denetim raporu olusturulamadi (cikis=${rc}).\n\n${err_msg}"
        return 0
    fi

    local report_name
    report_name="$(basename -- "$report_path")"
    _tui_show_msg "Rapor Olusturuldu" "Denetim raporu basariyla olusturuldu:\n\n${report_path}\n\nIcerigi goruntulemek icin Tamam'a basin."
    _tui_show_file "Denetim Raporu: ${report_name}" "$report_path"
}

_tui_menu_cron() {
    while true; do
        local sub_choice=""
        if sub_choice="$(whiptail --title "Cron Gorevi Yonetimi" \
            --menu "Zamanlanmis denetim gorevi icin bir islem secin:" 16 74 4 \
            "1" "Aktif Cron Gorevi Durumunu Goruntule" \
            "2" "Cron Gorevi Ekle / Zamanlamayi Guncelle" \
            "3" "Cron Gorevini Kaldir" \
            "4" "Ana Menuye Don" \
            3>&1 1>&2 2>&3)"; then
            :
        else
            break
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
                    _tui_show_msg "Cron Durumu: AKTIF" "Tanimli Pardus FIM cron gorevi:\n\n${status_out}"
                elif [[ "$status_rc" -eq 1 ]]; then
                    _tui_show_msg "Cron Durumu: PASIF" "Aktif bir Pardus FIM cron gorevi bulunamadi."
                else
                    _tui_show_msg "Cron Durumu: HATA" "Cron durumu sorgulanamadi (cikis=${status_rc}):\n\n${status_out}"
                fi
                ;;
            2)
                local default_sched="${CRON_SCHEDULE:-0 3 * * *}"
                local new_sched=""
                if new_sched="$(whiptail --title "Cron Zamanlamasi" \
                    --inputbox "5 alanli cron zamanlama ifadesini girin (dk saat gun ay haftanin_gunu):\nOrnek: 0 3 * * * (her gun saat 03:00)" \
                    11 74 "$default_sched" \
                    3>&1 1>&2 2>&3)"; then
                    :
                else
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
                    _tui_show_msg "Cron Eklendi" "${inst_out}"
                else
                    _tui_show_msg "Cron Hatasi" "Cron gorevi eklenemedi (cikis=${inst_rc}):\n\n${inst_out}"
                fi
                ;;
            3)
                local confirm_rc=0
                if whiptail --title "Cron Kaldirma Onayi" --defaultno \
                    --yesno "Aktif Pardus FIM cron gorevi crontab'tan kaldirilsin mi?\n(Diger kullanici cron gorevlerine dokunulmaz.)" \
                    10 74; then
                    confirm_rc=0
                else
                    confirm_rc=$?
                fi

                if [[ "$confirm_rc" -ne 0 ]]; then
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
                    _tui_show_msg "Cron Kaldirildi" "${rem_out}"
                else
                    _tui_show_msg "Cron Hatasi" "Cron gorevi kaldirilamadi (cikis=${rem_rc}):\n\n${rem_out}"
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

run_tui() {
    if [[ $# -gt 0 ]]; then
        log_error "--tui kipi ek parametre kabul etmez: '$*'"
        return 2
    fi

    trap '_tui_cleanup' EXIT INT TERM
    log_info "TUI oturumu baslatildi."

    while true; do
        local choice=""
        if choice="$(whiptail --title "$TUI_TITLE" \
            --menu "Yapmak istediginiz islemi secin:" 17 74 5 \
            "1" "FIM Paket Butunlugu Taramasi (dpkg MD5)" \
            "2" "APT Depo Hijyeni Denetimi (.list / .sources)" \
            "3" "Tam Denetim Raporu Uret ve Goruntule" \
            "4" "Zamanlanmis Gorev (Cron) Yonetimi" \
            "5" "Cikis" \
            3>&1 1>&2 2>&3)"; then
            :
        else
            log_info "TUI oturumu kullanici tarafindan sonlandirildi (Cancel/ESC)."
            break
        fi

        case "$choice" in
            1) _tui_action_fim_scan ;;
            2) _tui_action_apt_hygiene ;;
            3) _tui_action_generate_report ;;
            4) _tui_menu_cron ;;
            5)
                log_info "TUI oturumu kapatildi."
                break
                ;;
            *)
                ;;
        esac
    done

    _tui_cleanup
    return 0
}
