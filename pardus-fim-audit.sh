#!/usr/bin/env bash
# ==============================================================================
# Pardus Paket Hijyeni ve Mini FIM Araci - Ana Giris Betigi
# ==============================================================================

set -uo pipefail

# Betigin kendi mutlak yolunu ve proje kok dizinini guvenle coz
_resolve_project_root() {
    local script_path="${BASH_SOURCE[0]}"
    local resolved_path="$script_path"

    if command -v readlink >/dev/null 2>&1; then
        resolved_path="$(readlink -f -- "$script_path" 2>/dev/null || printf '%s' "$script_path")"
    fi

    cd -- "$(dirname -- "$resolved_path")" || return 1
    pwd
}

if ! PROJECT_ROOT="$(_resolve_project_root)"; then
    printf 'Hata: Proje kok dizini belirlenemedi.\n' >&2
    exit 1
fi
export PROJECT_ROOT

CORE_LIB="${PROJECT_ROOT}/lib/core.sh"
if [[ ! -f "$CORE_LIB" || ! -r "$CORE_LIB" ]]; then
    printf 'Hata: Cekirdek kutuphane bulunamadi veya okunamiyor: %s\n' "$CORE_LIB" >&2
    exit 1
fi

# shellcheck source=/dev/null
source "$CORE_LIB"

print_main_usage() {
    cat <<'EOF'
Pardus Paket Hijyeni ve Mini FIM Araci

Kullanim:
  pardus-fim-audit.sh <--cli | --tui | --gui> [--config <dosya>] [SECENEKLER]
  pardus-fim-audit.sh -h | --help

Calisma Kipleri:
  --cli                  Komut satiri kipi (arayuzsuz)
  --tui                  Terminal arayuzu kipi (whiptail)
  --gui                  Grafik arayuz kipi (yad / zenity)

Genel Secenekler:
  --config <dosya>       Ozel yapilandirma dosyasi yolu (varsayilan: config/settings.conf)
  -h, --help             Bu yardim mesajini goster ve cik

CLI Islemleri (--cli ile birlikte):
  --scan [--all]         Kritik dizinlerde dpkg MD5 butunluk taramasi (--all: OK dahil)
  --apt                  APT depo hijyeni denetimi (.list ve DEB822 .sources)
  --report               FIM + APT birlesik denetim raporu uret
  --cron-install [ZMN]   Otomatik raporlamayi crontab'a ekle (or. "0 3 * * *")
  --cron-remove          Otomatik raporlamayi crontab'tan kaldir
  --cron-status          Aktif cron gorevinin durumunu goster

Ornekler:
  ./pardus-fim-audit.sh --cli --scan
  ./pardus-fim-audit.sh --cli --apt
  ./pardus-fim-audit.sh --cli --report
  ./pardus-fim-audit.sh --cli --cron-install "0 3 * * *"
  ./pardus-fim-audit.sh --tui
  ./pardus-fim-audit.sh --gui
EOF
}

main() {
    if [[ $# -eq 0 ]]; then
        print_main_usage
        return 0
    fi

    local mode=""
    local selected=""
    local config_file=""
    local -a ui_args=()

    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help)
                print_main_usage
                return 0
                ;;
            --cli|--tui|--gui)
                selected="${1#--}"
                if [[ -n "$mode" && "$mode" != "$selected" ]]; then
                    printf 'Hata: Ayni anda birden fazla calisma kipi secilemez (--%s ve --%s).\n' "$mode" "$selected" >&2
                    return 2
                fi
                mode="$selected"
                shift
                ;;
            --config)
                if [[ $# -lt 2 || -z "${2:-}" ]]; then
                    printf 'Hata: --config secenegi bir dosya yolu gerektirir.\n' >&2
                    return 2
                fi
                config_file="$2"
                shift 2
                ;;
            --config=*)
                config_file="${1#--config=}"
                if [[ -z "$config_file" ]]; then
                    printf 'Hata: --config secenegi bos olamaz.\n' >&2
                    return 2
                fi
                shift
                ;;
            *)
                ui_args+=("$1")
                shift
                ;;
        esac
    done

    if [[ -z "$mode" ]]; then
        printf 'Hata: Calisma kipi belirtilmedi (--cli, --tui veya --gui).\n' >&2
        printf 'Yardim icin: %s --help\n' "$0" >&2
        return 2
    fi

    if [[ -n "$config_file" ]]; then
        if ! load_config "$config_file"; then
            return 1
        fi
    else
        if ! load_config; then
            return 1
        fi
    fi

    local dep_rc
    if check_dependencies "$mode"; then
        :
    else
        dep_rc=$?
        return "$dep_rc"
    fi

    check_privileges

    local ui_script="${PROJECT_ROOT}/ui/${mode}.sh"
    if [[ ! -f "$ui_script" || ! -r "$ui_script" ]]; then
        log_error "Secilen kip icin arayuz modulu bulunamadi: '${ui_script}' (--${mode} kipi mevcut degil)."
        return 1
    fi

    # shellcheck source=/dev/null
    if ! source "$ui_script"; then
        log_error "Arayuz modulu yuklenemedi: '${ui_script}'"
        return 1
    fi

    local ui_func="run_${mode}"
    if ! declare -F "$ui_func" >/dev/null 2>&1; then
        log_error "Arayuz modulunde beklenen giris fonksiyonu tanimli degil: '${ui_func}'"
        return 1
    fi

    local run_rc=0
    if [[ "${#ui_args[@]}" -gt 0 ]]; then
        if "$ui_func" "${ui_args[@]}"; then
            run_rc=0
        else
            run_rc=$?
        fi
    else
        if "$ui_func"; then
            run_rc=0
        else
            run_rc=$?
        fi
    fi

    return "$run_rc"
}

main "$@"
exit $?
