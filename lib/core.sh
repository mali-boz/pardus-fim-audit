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
    # shellcheck disable=SC2034
    DPKG_INFO_DIR="${PARDUS_FIM_DPKG_INFO_DIR:-${DPKG_INFO_DIR:-/var/lib/dpkg/info}}"
    # shellcheck disable=SC2034
    ROOT_DIR="${PARDUS_FIM_ROOT_DIR:-${ROOT_DIR:-/}}"
    # shellcheck disable=SC2034
    APT_DIR="${PARDUS_FIM_APT_DIR:-${APT_DIR:-/etc/apt}}"
    SCANNER_BIN="${PARDUS_FIM_SCANNER_BIN:-${SCANNER_BIN:-${PROJECT_ROOT}/bin/fim-scanner}}"
    REPORT_DIR="${PARDUS_FIM_REPORT_DIR:-${REPORT_DIR:-${PROJECT_ROOT}/reports}}"
    LOG_FILE="${PARDUS_FIM_LOG_FILE:-${LOG_FILE:-${REPORT_DIR}/audit.log}}"
    ERR_LOG_FILE="${PARDUS_FIM_ERR_LOG_FILE:-${ERR_LOG_FILE:-${REPORT_DIR}/error.log}}"
    # shellcheck disable=SC2034
    CRON_SCHEDULE="${PARDUS_FIM_CRON_SCHEDULE:-${CRON_SCHEDULE:-0 3 * * *}}"
    # shellcheck disable=SC2034
    CRON_TAG="${PARDUS_FIM_CRON_TAG:-${CRON_TAG:-# PARDUS-FIM-AUDIT}}"

    # Dizi ayarlari icin istege bagli boslukla ayrilmis ortam degiskeni destegi
    if [[ -n "${PARDUS_FIM_CRITICAL_DIRS:-}" ]]; then
        # shellcheck disable=SC2034
        read -r -a CRITICAL_DIRS <<< "$PARDUS_FIM_CRITICAL_DIRS"
    fi
    if [[ -n "${PARDUS_FIM_OFFICIAL_REPOS:-}" ]]; then
        # shellcheck disable=SC2034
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
