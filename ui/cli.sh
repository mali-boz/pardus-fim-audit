# shellcheck shell=bash
# ==============================================================================
# Pardus Paket Hijyeni ve Mini FIM Araci - CLI Arayuzu (ui/cli.sh)
# ==============================================================================
# Bu dosya pardus-fim-audit.sh tarafindan source edilir; tum is mantigini
# lib/core.sh fonksiyonlari uzerinden calistirir.

cli_usage() {
    cat <<'EOF'
CLI Kipi Kullanimi:
  pardus-fim-audit.sh --cli <ISLEM> [SECENEKLER]

Islemler:
  --scan [--all]         Kritik dizinlerde paket butunlugu (FIM) taramasi yapar
  --apt                  APT depo hijyeni kontrolu yapar (.list ve .sources)
  --report               Birlesik denetim raporu uretir ve dosya yolunu yazar
  --cron-install [ZMN]   Otomatik raporlamayi crontab'a ekler (varsayilan: settings.conf)
  --cron-remove          Otomatik raporlamayi crontab'tan kaldirir
  --cron-status          Aktif cron gorevinin durumunu gosterir
  -h, --help             CLI kullanim bilgisini gosterir
EOF
}

run_cli() {
    if [[ $# -eq 0 ]]; then
        log_error "CLI kipinde bir islem belirtilmedi (--scan, --apt, --report, --cron-install, --cron-remove, --cron-status)."
        cli_usage >&2
        return 2
    fi

    local action=""
    local scan_all=0
    local cron_schedule=""
    local has_cron_schedule=0

    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help)
                cli_usage
                return 0
                ;;
            --scan)
                if [[ -n "$action" ]]; then
                    log_error "Tek seferde yalnizca bir CLI islemi calistirilabilir ('--${action}' ve '--scan')."
                    return 2
                fi
                action="scan"
                shift
                ;;
            --all|-a)
                scan_all=1
                shift
                ;;
            --apt)
                if [[ -n "$action" ]]; then
                    log_error "Tek seferde yalnizca bir CLI islemi calistirilabilir ('--${action}' ve '--apt')."
                    return 2
                fi
                action="apt"
                shift
                ;;
            --report)
                if [[ -n "$action" ]]; then
                    log_error "Tek seferde yalnizca bir CLI islemi calistirilabilir ('--${action}' ve '--report')."
                    return 2
                fi
                action="report"
                shift
                ;;
            --cron-install)
                if [[ -n "$action" ]]; then
                    log_error "Tek seferde yalnizca bir CLI islemi calistirilabilir ('--${action}' ve '--cron-install')."
                    return 2
                fi
                action="cron-install"
                if [[ $# -ge 2 && "${2:-}" != -* ]]; then
                    cron_schedule="$2"
                    has_cron_schedule=1
                    shift 2
                else
                    shift
                fi
                ;;
            --cron-remove)
                if [[ -n "$action" ]]; then
                    log_error "Tek seferde yalnizca bir CLI islemi calistirilabilir ('--${action}' ve '--cron-remove')."
                    return 2
                fi
                action="cron-remove"
                shift
                ;;
            --cron-status)
                if [[ -n "$action" ]]; then
                    log_error "Tek seferde yalnizca bir CLI islemi calistirilabilir ('--${action}' ve '--cron-status')."
                    return 2
                fi
                action="cron-status"
                shift
                ;;
            *)
                log_error "Gecersiz CLI parametresi: '$1'"
                cli_usage >&2
                return 2
                ;;
        esac
    done

    if [[ -z "$action" ]]; then
        log_error "Gecerli bir CLI islemi belirtilmedi."
        cli_usage >&2
        return 2
    fi

    if [[ "$scan_all" -eq 1 && "$action" != "scan" ]]; then
        log_error "--all/-a secenegi yalnizca --scan islemiyle kullanilabilir."
        return 2
    fi

    local rc=0
    case "$action" in
        scan)
            if [[ "$scan_all" -eq 1 ]]; then
                if run_fim_scan --all; then
                    rc=0
                else
                    rc=$?
                fi
            else
                if run_fim_scan; then
                    rc=0
                else
                    rc=$?
                fi
            fi
            return "$rc"
            ;;
        apt)
            if check_apt_hygiene; then
                rc=0
            else
                rc=$?
            fi
            return "$rc"
            ;;
        report)
            local report_path=""
            if report_path="$(generate_report)"; then
                printf 'Denetim raporu olusturuldu: %s\n' "$report_path"
                return 0
            else
                rc=$?
                return "$rc"
            fi
            ;;
        cron-install)
            if [[ "$has_cron_schedule" -eq 1 ]]; then
                if cron_install "$cron_schedule"; then
                    rc=0
                else
                    rc=$?
                fi
            else
                if cron_install; then
                    rc=0
                else
                    rc=$?
                fi
            fi
            return "$rc"
            ;;
        cron-remove)
            if cron_remove; then
                rc=0
            else
                rc=$?
            fi
            return "$rc"
            ;;
        cron-status)
            if cron_status; then
                rc=0
            else
                rc=$?
                if [[ "$rc" -eq 1 ]]; then
                    printf 'Bilgi: Aktif Pardus FIM cron gorevi bulunamadi.\n'
                fi
            fi
            return "$rc"
            ;;
        *)
            log_error "Desteklenmeyen CLI islemi: '${action}'"
            return 2
            ;;
    esac
}
