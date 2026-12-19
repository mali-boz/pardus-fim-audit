# shellcheck shell=bash
# Bu dosya dogrudan calistirilmaz; ana betik ve arayuz modulleri tarafindan
# source edilerek ortak altyapi ve is mantigi fonksiyonlarini saglar.

# Arayuz modullerinin kullanacagi ortak durum degiskeni
# shellcheck disable=SC2034
GUI_TOOL=""

# 1. Loglama Fonksiyonlari (ISO-8601 tarih damgali, >> ve 2>>)
log_info() {
    local message="$*"
    local ts
    ts="$(date '+%Y-%m-%dT%H:%M:%S%z')"

    if [[ -n "${LOG_FILE:-}" ]] && [[ -d "$(dirname -- "$LOG_FILE")" ]]; then
        printf '[%s] [INFO] %s\n' "$ts" "$message" >> "$LOG_FILE"
    fi
}

log_error() {
    local message="$*"
    local ts
    ts="$(date '+%Y-%m-%dT%H:%M:%S%z')"

    if [[ -n "${ERR_LOG_FILE:-}" ]] && [[ -d "$(dirname -- "$ERR_LOG_FILE")" ]]; then
        { printf '[%s] [ERROR] %s\n' "$ts" "$message" >&2; } 2>> "$ERR_LOG_FILE"
    fi
    printf 'Hata: %s\n' "$message" >&2
}

# 2. Yapilandirma ve Ortam Degiskeni Yukleme
load_config() {
    local lib_dir
    if [[ -z "${PROJECT_ROOT:-}" ]]; then
        lib_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)" || {
            printf 'Hata: Kutuphane dizini belirlenemedi.\n' >&2
            return 1
        }
        PROJECT_ROOT="$(cd -- "${lib_dir}/.." && pwd)" || {
            printf 'Hata: Proje kok dizini belirlenemedi.\n' >&2
            return 1
        }
    fi

    local config_file="${1:-${PARDUS_FIM_CONFIG:-${PROJECT_ROOT}/config/settings.conf}}"

    if [[ ! -f "$config_file" ]]; then
        printf 'Hata: Yapilandirma dosyasi bulunamadi: %s\n' "$config_file" >&2
        return 1
    fi

    if [[ ! -r "$config_file" ]]; then
        printf 'Hata: Yapilandirma dosyasi okunamiyor: %s\n' "$config_file" >&2
        return 1
    fi

    # shellcheck source=/dev/null
    if ! source "$config_file"; then
        printf 'Hata: Yapilandirma dosyasi yuklenemedi: %s\n' "$config_file" >&2
        return 1
    fi

    # Ortam degiskenleri (PARDUS_FIM_*) ozel yapilandirma dosyasini da ezebilir
    DPKG_INFO_DIR="${PARDUS_FIM_DPKG_INFO_DIR:-${DPKG_INFO_DIR:-/var/lib/dpkg/info}}"
    ROOT_DIR="${PARDUS_FIM_ROOT_DIR:-${ROOT_DIR:-/}}"
    APT_DIR="${PARDUS_FIM_APT_DIR:-${APT_DIR:-/etc/apt}}"
    SCANNER_BIN="${PARDUS_FIM_SCANNER_BIN:-${SCANNER_BIN:-${PROJECT_ROOT}/bin/fim-scanner}}"
    REPORT_DIR="${PARDUS_FIM_REPORT_DIR:-${REPORT_DIR:-${PROJECT_ROOT}/reports}}"
    LOG_FILE="${PARDUS_FIM_LOG_FILE:-${LOG_FILE:-${REPORT_DIR}/audit.log}}"
    ERR_LOG_FILE="${PARDUS_FIM_ERR_LOG_FILE:-${ERR_LOG_FILE:-${REPORT_DIR}/error.log}}"
    CRON_SCHEDULE="${PARDUS_FIM_CRON_SCHEDULE:-${CRON_SCHEDULE:-0 3 * * *}}"
    CRON_TAG="${PARDUS_FIM_CRON_TAG:-${CRON_TAG:-# PARDUS-FIM-AUDIT}}"

    # Dizi ayarlari icin istege bagli boslukla ayrilmis ortam degiskeni destegi
    if [[ -n "${PARDUS_FIM_CRITICAL_DIRS:-}" ]]; then
        read -r -a CRITICAL_DIRS <<< "$PARDUS_FIM_CRITICAL_DIRS"
    fi
    if [[ -n "${PARDUS_FIM_OFFICIAL_REPOS:-}" ]]; then
        read -r -a OFFICIAL_REPOS <<< "$PARDUS_FIM_OFFICIAL_REPOS"
    fi

    # Gerekli rapor ve log dizinlerini hazirla
    local dir
    local log_dir
    local err_log_dir
    log_dir="$(dirname -- "$LOG_FILE")"
    err_log_dir="$(dirname -- "$ERR_LOG_FILE")"

    for dir in "$REPORT_DIR" "$log_dir" "$err_log_dir"; do
        if ! mkdir -p -- "$dir"; then
            printf 'Hata: Dizin olusturulamadi: %s\n' "$dir" >&2
            return 1
        fi
    done

    log_info "Yapilandirma yuklendi: ${config_file}"
    return 0
}
# 3. Bagimlilik Kontrolu
check_dependencies() {
    local mode="${1:-cli}"
    local missing=0
    local cmd
    local pkg_hint
    local -a base_cmds=("awk" "sed" "grep" "sort" "uniq" "crontab")

    case "$mode" in
        cli|tui|gui)
            ;;
        *)
            log_error "Gecersiz calisma kipi: '${mode}' (beklenen: cli, tui veya gui)"
            return 2
            ;;
    esac

    # C tarayici ikilisinin kontrolu
    if [[ -z "${SCANNER_BIN:-}" ]] || [[ ! -x "$SCANNER_BIN" ]]; then
        log_error "C tarayici ikilisi bulunamadi veya calistirilabilir degil: '${SCANNER_BIN:-tanimsiz}'. Derlemek icin 'make' calistirin (gerekli paketler: gcc, make)."
        missing=1
    fi

    # Temel sistem komutlarinin kontrolu
    for cmd in "${base_cmds[@]}"; do
        if ! command -v "$cmd" >/dev/null 2>&1; then
            case "$cmd" in
                awk)       pkg_hint="gawk (veya mawk)" ;;
                sed)       pkg_hint="sed" ;;
                grep)      pkg_hint="grep" ;;
                sort|uniq) pkg_hint="coreutils" ;;
                crontab)   pkg_hint="cron" ;;
                *)         pkg_hint="$cmd" ;;
            esac
            log_error "Eksik bagimlilik: '${cmd}' bulunamadi. Kurulum: sudo apt install ${pkg_hint}"
            missing=1
        fi
    done

    # Kipe ozel arayuz bagimliliklari
    case "$mode" in
        tui)
            if ! command -v whiptail >/dev/null 2>&1; then
                log_error "TUI kipi icin 'whiptail' gerekli. Kurulum: sudo apt install whiptail"
                missing=1
            fi
            ;;
        gui)
            if command -v yad >/dev/null 2>&1; then
                GUI_TOOL="yad"
            elif command -v zenity >/dev/null 2>&1; then
                GUI_TOOL="zenity"
            else
                GUI_TOOL=""
                log_error "GUI kipi icin 'yad' veya 'zenity' gerekli. Kurulum: sudo apt install yad (veya sudo apt install zenity)"
                missing=1
            fi
            ;;
        cli)
            ;;
    esac

    if [[ "$missing" -ne 0 ]]; then
        return 1
    fi

    log_info "Bagimlilik kontrolu basarili (kip=${mode})."
    return 0
}

# 4. Yetki Kontrolu (root / EUID)
check_privileges() {
    local current_uid
    current_uid="${EUID:-$(id -u)}"

    if [[ "$current_uid" -ne 0 ]]; then
        local warn_msg="Root yetkisi olmadan calisiliyor (EUID=${current_uid}). Bazi korumali sistem dosyalari UNREADABLE olarak raporlanabilir; tam tarama icin 'sudo' ile calistirmaniz onerilir."
        log_info "UYARI: ${warn_msg}"
        printf 'Uyari: %s\n' "$warn_msg" >&2
        return 0
    fi

    log_info "Yetki kontrolu: root yetkisiyle calisiliyor."
    return 0
}

# 5. Paket Butunlugu (FIM) Taramasi
# Opsiyonel --all parametresi ui/*.sh modulleri tarafindan iletilir
# shellcheck disable=SC2120
run_fim_scan() {
    local mode_flag="${1:-}"

    if [[ -z "${SCANNER_BIN:-}" ]] || [[ ! -x "$SCANNER_BIN" ]]; then
        log_error "FIM tarayici ikilisi calistirilamiyor: '${SCANNER_BIN:-tanimsiz}'"
        return 3
    fi

    local -a scanner_args=("-d" "$DPKG_INFO_DIR" "-r" "$ROOT_DIR")
    local dir
    for dir in "${CRITICAL_DIRS[@]:-}"; do
        if [[ -n "$dir" ]]; then
            scanner_args+=("-p" "$dir")
        fi
    done

    if [[ "$mode_flag" == "--all" || "$mode_flag" == "-a" ]]; then
        scanner_args+=("-a")
    fi

    log_info "FIM taramasi baslatiliyor (dpkg=${DPKG_INFO_DIR}, kok=${ROOT_DIR})."

    local err_target="${ERR_LOG_FILE:-/dev/null}"
    local scan_output=""
    local scan_rc=0
    if scan_output="$("$SCANNER_BIN" "${scanner_args[@]}" 2>> "$err_target")"; then
        scan_rc=0
    else
        scan_rc=$?
    fi

    case "$scan_rc" in
        0)
            log_info "FIM taramasi tamamlandi: butunluk ihlali bulunamadi (cikis=0)."
            ;;
        1)
            log_info "FIM taramasi tamamlandi: butunluk ihlali tespit edildi (cikis=1)."
            ;;
        2)
            log_error "fim-scanner gecersiz arguman hatasi verdi (cikis=2)."
            return 2
            ;;
        3)
            log_error "fim-scanner kritik calisma hatasi verdi (cikis=3). Ayrintilar: ${ERR_LOG_FILE}"
            return 3
            ;;
        4)
            log_info "FIM taramasi tamamlandi: ihlal yok ancak okunamayan dosyalar var (cikis=4)."
            ;;
        *)
            log_error "fim-scanner beklenmeyen cikis kodu dondurdu (cikis=${scan_rc})."
            return "$scan_rc"
            ;;
    esac

    # En az 3 komuttan olusan pipe zinciri ile bulgu ozeti
    local summary=""
    if [[ -n "$scan_output" ]]; then
        summary="$(printf '%s\n' "$scan_output" | awk -F'|' '{print $1}' | sort | uniq -c | awk '{printf "%s=%s ", $2, $1}')"
        summary="${summary% }"
    else
        summary="BULGU_YOK"
    fi

    log_info "FIM tarama ozeti (cikis=${scan_rc}): ${summary}"

    printf '# FIM_OZET|CIKIS=%d|%s\n' "$scan_rc" "$summary"
    if [[ -n "$scan_output" ]]; then
        printf '%s\n' "$scan_output"
    fi

    return "$scan_rc"
}

# 6. APT Depo Hijyeni Denetimi (.list ve DEB822 .sources)
_extract_list_uris() {
    local src_file="$1"
    local err_target="${ERR_LOG_FILE:-/dev/null}"
    # Aktif deb/deb-src satirlarindan [secenek] bloklarini ve yorumlari temizleyip URL ayikla
    grep -Ev '^[[:space:]]*(#|$)' "$src_file" 2>> "$err_target" \
        | sed -E 's/#.*$//; s/\[[^]]*\]//g' \
        | grep -E '^[[:space:]]*deb(-src)?[[:space:]]+' \
        | grep -Eo '(https?|ftp)://[^[:space:]]+' \
        || true
}

_extract_deb822_uris() {
    local src_file="$1"
    local err_target="${ERR_LOG_FILE:-/dev/null}"
    # DEB822 bloklarini ayir; Enabled: no/false/0 bloklarini atla, coklu/devam eden URIs satirlarini coz
    awk '
        function flush_stanza(    n, i, arr) {
            if (!disabled && uris != "") {
                n = split(uris, arr, /[ \t]+/)
                for (i = 1; i <= n; i++) {
                    if (arr[i] ~ /^(https?|ftp):\/\/[^ \t]+$/) {
                        print arr[i]
                    }
                }
            }
            disabled = 0
            uris = ""
            in_uris = 0
        }
        { sub(/\r$/, "") }
        /^[ \t]*#/ { next }
        /^[ \t]*$/ { flush_stanza(); next }
        /^[ \t]+/ {
            if (in_uris) {
                uris = uris " " $0
            }
            next
        }
        {
            in_uris = 0
            if ($0 ~ /^[Ee][Nn][Aa][Bb][Ll][Ee][Dd][ \t]*:/) {
                val = $0
                sub(/^[^:]*:[ \t]*/, "", val)
                sub(/[ \t]*$/, "", val)
                if (tolower(val) == "no" || tolower(val) == "false" || val == "0") {
                    disabled = 1
                }
            } else if ($0 ~ /^[Uu][Rr][Ii][Ss][ \t]*:/) {
                val = $0
                sub(/^[^:]*:[ \t]*/, "", val)
                uris = uris " " val
                in_uris = 1
            }
        }
        END { flush_stanza() }
    ' "$src_file" 2>> "$err_target" || true
}

_classify_repo_host() {
    local host="$1"
    local repo
    for repo in "${OFFICIAL_REPOS[@]:-}"; do
        if [[ -n "$repo" ]] && [[ "${host,,}" == "${repo,,}" ]]; then
            printf 'OFFICIAL\n'
            return 0
        fi
    done
    printf 'THIRD_PARTY\n'
}

check_apt_hygiene() {
    if [[ ! -d "$APT_DIR" ]]; then
        log_error "APT yapilandirma dizini bulunamadi: '${APT_DIR}'"
        return 2
    fi

    log_info "APT depo hijyeni taramasi baslatiliyor (dizin=${APT_DIR})."

    local -a list_files=()
    local -a sources_files=()
    local candidate

    if [[ -f "${APT_DIR}/sources.list" ]]; then
        list_files+=("${APT_DIR}/sources.list")
    fi

    if [[ -d "${APT_DIR}/sources.list.d" ]]; then
        for candidate in "${APT_DIR}/sources.list.d"/*.list; do
            if [[ -f "$candidate" ]]; then
                list_files+=("$candidate")
            fi
        done
        for candidate in "${APT_DIR}/sources.list.d"/*.sources; do
            if [[ -f "$candidate" ]]; then
                sources_files+=("$candidate")
            fi
        done
    fi

    local official_count=0
    local third_party_count=0
    local results=""
    local file
    local extracted
    local url
    local host
    local classification

    for file in "${list_files[@]:-}" "${sources_files[@]:-}"; do
        [[ -n "$file" ]] || continue
        if [[ ! -r "$file" ]]; then
            log_error "APT kaynak dosyasi okunamiyor: '${file}'"
            continue
        fi

        if [[ "$file" == *.sources ]]; then
            extracted="$(_extract_deb822_uris "$file" | sort -u)"
        else
            extracted="$(_extract_list_uris "$file" | sort -u)"
        fi

        while IFS= read -r url; do
            [[ -n "$url" ]] || continue
            host="$(printf '%s\n' "$url" | sed -E 's#^[a-zA-Z]+://([^/@]+@)?([^/:]+).*#\2#')"
            classification="$(_classify_repo_host "$host")"
            if [[ "$classification" == "OFFICIAL" ]]; then
                official_count=$((official_count + 1))
            else
                third_party_count=$((third_party_count + 1))
            fi
            results+="${classification}|${file}|${host}|${url}"$'\n'
        done <<< "$extracted"
    done

    log_info "APT depo hijyeni tamamlandi: OFFICIAL=${official_count} THIRD_PARTY=${third_party_count}"

    printf '# APT_OZET|OFFICIAL=%d|THIRD_PARTY=%d\n' "$official_count" "$third_party_count"
    if [[ -n "$results" ]]; then
        printf '%s' "$results"
    fi

    if [[ "$third_party_count" -gt 0 ]]; then
        return 1
    fi
    return 0
}

# 7. Birlesik Denetim Raporu Uretimi
generate_report() {
    local ts_iso
    local ts_file
    local host_name
    ts_iso="$(date '+%Y-%m-%dT%H:%M:%S%z')"
    ts_file="$(date '+%Y%m%d-%H%M%S')"
    host_name="$(hostname 2>/dev/null || printf 'bilinmiyor')"

    if ! mkdir -p -- "$REPORT_DIR"; then
        log_error "Rapor dizini olusturulamadi: '${REPORT_DIR}'"
        return 1
    fi

    local fim_output=""
    local fim_rc=0
    # Rapor yalnizca bulgulari icerdigi icin --all olmadan cagirilir
    # shellcheck disable=SC2119
    if fim_output="$(run_fim_scan)"; then
        fim_rc=0
    else
        fim_rc=$?
    fi

    if [[ "$fim_rc" -eq 2 || "$fim_rc" -eq 3 ]]; then
        log_error "FIM taramasi kritik hata verdigi icin rapor olusturulamadi (cikis=${fim_rc})."
        return 1
    fi

    local apt_output=""
    local apt_rc=0
    if apt_output="$(check_apt_hygiene)"; then
        apt_rc=0
    else
        apt_rc=$?
    fi

    if [[ "$apt_rc" -eq 2 ]]; then
        log_error "APT hijyen taramasi kritik hata verdigi icin rapor olusturulamadi (cikis=${apt_rc})."
        return 1
    fi

    local fim_status_label
    case "$fim_rc" in
        0) fim_status_label="TEMIZ (butunluk ihlali yok)" ;;
        1) fim_status_label="IHLAL TESPIT EDILDI (MODIFIED/MISSING kayitlari var)" ;;
        4) fim_status_label="KISMI OKUMA (ihlal yok ancak UNREADABLE dosyalar var)" ;;
        *) fim_status_label="BILINMEYEN (cikis=${fim_rc})" ;;
    esac

    local apt_status_label
    case "$apt_rc" in
        0) apt_status_label="TEMIZ (yalnizca resmi Pardus depolari)" ;;
        1) apt_status_label="UYARI (ucuncu parti depo tespit edildi)" ;;
        *) apt_status_label="BILINMEYEN (cikis=${apt_rc})" ;;
    esac

    local overall_status="TEMIZ"
    if [[ "$fim_rc" -eq 1 ]]; then
        overall_status="KRITIK - PAKET BUTUNLUGU IHLALI"
    elif [[ "$fim_rc" -eq 4 || "$apt_rc" -eq 1 ]]; then
        overall_status="UYARI - INCELEME ONERILIR"
    fi

    local report_file="${REPORT_DIR}/audit-report-${ts_file}.txt"

    if ! {
        printf '========================================================================\n'
        printf ' PARDUS PAKET HIJYENI VE MINI FIM DENETIM RAPORU\n'
        printf '========================================================================\n'
        printf 'Tarih            : %s\n' "$ts_iso"
        printf 'Sunucu           : %s\n' "$host_name"
        printf 'Kok Dizin        : %s\n' "$ROOT_DIR"
        printf 'dpkg Bilgi Dizini: %s\n' "$DPKG_INFO_DIR"
        printf 'APT Dizini       : %s\n' "$APT_DIR"
        printf 'Kritik Dizinler  : %s\n' "${CRITICAL_DIRS[*]:-tumu}"
        printf 'Resmi Depolar    : %s\n' "${OFFICIAL_REPOS[*]:-tanimsiz}"
        printf 'Genel Durum      : %s\n' "$overall_status"
        printf '\n'
        printf -- '------------------------------------------------------------------------\n'
        printf ' 1. PAKET BUTUNLUGU (FIM) TARAMA SONUCLARI\n'
        printf -- '------------------------------------------------------------------------\n'
        printf 'Durum: %s\n\n' "$fim_status_label"
        printf '%s\n' "$fim_output"
        printf '\n'
        printf -- '------------------------------------------------------------------------\n'
        printf ' 2. APT DEPO HIJYENI SONUCLARI\n'
        printf -- '------------------------------------------------------------------------\n'
        printf 'Durum: %s\n\n' "$apt_status_label"
        printf '%s\n' "$apt_output"
        printf '========================================================================\n'
    } > "$report_file"; then
        log_error "Denetim raporu yazilamadi: '${report_file}'"
        return 1
    fi

    log_info "Denetim raporu olusturuldu: ${report_file}"
    printf '%s\n' "$report_file"
    return 0
}

# 8. Zamanlanmis Gorev (Cron) Yonetimi
_validate_cron_schedule() {
    local schedule="$1"

    if [[ -z "$schedule" ]] || [[ "$schedule" == *$'\n'* ]] || [[ "$schedule" == *$'\r'* ]]; then
        return 1
    fi

    local -a fields=()
    read -r -a fields <<< "$schedule"
    if [[ "${#fields[@]}" -ne 5 ]]; then
        return 1
    fi

    local idx
    local field
    for idx in 0 1 2 3 4; do
        field="${fields[idx]}"
        if [[ "$idx" -le 2 ]]; then
            if [[ ! "$field" =~ ^[0-9*,/-]+$ ]]; then
                return 1
            fi
        else
            if [[ ! "$field" =~ ^[0-9A-Za-z*,/-]+$ ]]; then
                return 1
            fi
        fi
        if [[ "$field" =~ ^[-/,]|[-/,]$|//|,,|-- ]]; then
            return 1
        fi
    done

    return 0
}

_read_current_crontab() {
    local content=""
    local err_out=""
    local rc=0

    if content="$(LC_ALL=C crontab -l 2>/dev/null)"; then
        if [[ -n "$content" ]]; then
            printf '%s\n' "$content"
        fi
        return 0
    else
        rc=$?
        err_out="$(LC_ALL=C crontab -l 2>&1 || true)"
        if [[ "$rc" -eq 1 ]] && printf '%s\n' "$err_out" | grep -qi 'no crontab for'; then
            return 0
        fi
        log_error "Mevcut crontab okunamadi (cikis=${rc}): ${err_out}"
        return 1
    fi
}

_resolve_project_root_abs() {
    local base="${PROJECT_ROOT:-}"
    if [[ -z "$base" ]]; then
        local lib_dir
        lib_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)" || return 1
        base="$(cd -- "${lib_dir}/.." && pwd)" || return 1
    else
        base="$(cd -- "$base" && pwd)" || return 1
    fi
    printf '%s\n' "$base"
}

cron_install() {
    local schedule="${1:-${CRON_SCHEDULE:-0 3 * * *}}"
    local tag="${CRON_TAG:-# PARDUS-FIM-AUDIT}"

    if ! command -v crontab >/dev/null 2>&1; then
        log_error "Cron yonetimi icin 'crontab' bulunamadi. Kurulum: sudo apt install cron"
        return 1
    fi

    if ! _validate_cron_schedule "$schedule"; then
        log_error "Gecersiz cron zamanlama formati: '${schedule}' (5 alanli format beklenir, or. '0 3 * * *')"
        return 2
    fi

    local proj_root
    if ! proj_root="$(_resolve_project_root_abs)"; then
        log_error "Proje kok dizininin mutlak yolu cozulemedi."
        return 1
    fi

    local main_script="${proj_root}/pardus-fim-audit.sh"
    if [[ ! -x "$main_script" ]]; then
        log_info "UYARI: Ana betik henuz mevcut veya calistirilabilir degil: '${main_script}'"
    fi

    local err_log_abs="${ERR_LOG_FILE:-${proj_root}/reports/error.log}"
    if [[ "$err_log_abs" != /* ]]; then
        err_log_abs="${proj_root}/${err_log_abs#./}"
    fi

    local current_cron=""
    if ! current_cron="$(_read_current_crontab)"; then
        return 1
    fi

    local cleaned_cron=""
    if [[ -n "$current_cron" ]]; then
        cleaned_cron="$(printf '%s\n' "$current_cron" | grep -Fv -- "$tag" || true)"
    fi

    local cron_entry="${schedule} \"${main_script}\" --cli --report >/dev/null 2>> \"${err_log_abs}\" ${tag}"
    local new_cron=""
    if [[ -n "$cleaned_cron" ]]; then
        new_cron="${cleaned_cron}"$'\n'"${cron_entry}"
    else
        new_cron="${cron_entry}"
    fi

    local err_target="${ERR_LOG_FILE:-/dev/null}"
    if ! printf '%s\n' "$new_cron" | crontab - 2>> "$err_target"; then
        log_error "Crontab guncellenemedi."
        return 1
    fi

    log_info "Cron gorevi eklendi/guncellendi: ${cron_entry}"
    printf 'Cron gorevi etkinlestirildi: %s\n' "$cron_entry"
    return 0
}

cron_remove() {
    local tag="${CRON_TAG:-# PARDUS-FIM-AUDIT}"

    if ! command -v crontab >/dev/null 2>&1; then
        log_error "Cron yonetimi icin 'crontab' bulunamadi. Kurulum: sudo apt install cron"
        return 1
    fi

    local current_cron=""
    if ! current_cron="$(_read_current_crontab)"; then
        return 1
    fi

    if [[ -z "$current_cron" ]] || ! printf '%s\n' "$current_cron" | grep -Fq -- "$tag"; then
        log_info "Kaldirilacak cron gorevi bulunamadi (${tag})."
        printf 'Bilgi: Kaldirilacak aktif Pardus FIM cron gorevi bulunamadi.\n'
        return 0
    fi

    local filtered_cron=""
    filtered_cron="$(printf '%s\n' "$current_cron" | grep -Fv -- "$tag" || true)"

    local err_target="${ERR_LOG_FILE:-/dev/null}"
    if [[ -n "$filtered_cron" ]]; then
        if ! printf '%s\n' "$filtered_cron" | crontab - 2>> "$err_target"; then
            log_error "Crontab guncellenemedi (gorev kaldirilamadi)."
            return 1
        fi
    else
        if ! crontab -r 2>> "$err_target"; then
            log_error "Bos crontab kaldirilamadi."
            return 1
        fi
    fi

    log_info "Cron gorevi kaldirildi (${tag})."
    printf 'Pardus FIM cron gorevi kaldirildi.\n'
    return 0
}

cron_status() {
    local tag="${CRON_TAG:-# PARDUS-FIM-AUDIT}"

    if ! command -v crontab >/dev/null 2>&1; then
        log_error "Cron yonetimi icin 'crontab' bulunamadi. Kurulum: sudo apt install cron"
        return 2
    fi

    local current_cron=""
    if ! current_cron="$(_read_current_crontab)"; then
        return 2
    fi

    local matched=""
    if [[ -n "$current_cron" ]]; then
        matched="$(printf '%s\n' "$current_cron" | grep -F -- "$tag" || true)"
    fi

    if [[ -n "$matched" ]]; then
        printf '%s\n' "$matched"
        log_info "Cron durumu aktif: ${matched}"
        return 0
    fi

    log_info "Cron durumu pasif (${tag} bulunamadi)."
    return 1
}
