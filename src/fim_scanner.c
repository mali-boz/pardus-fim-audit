#include "md5.h"

#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <limits.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#ifndef PATH_MAX
#define PATH_MAX 4096
#endif

#define DEFAULT_DPKG_INFO_DIR "/var/lib/dpkg/info"
#define DEFAULT_ROOT_DIR      "/"
#define MD5SUMS_SUFFIX        ".md5sums"
#define LINE_BUF_SIZE         (PATH_MAX + 128)

/* Cikis kodlari */
#define EXIT_SCAN_OK          0
#define EXIT_SCAN_VIOLATIONS  1
#define EXIT_SCAN_USAGE       2
#define EXIT_SCAN_RUNTIME_ERR 3
#define EXIT_SCAN_UNREADABLE  4

typedef struct {
    const char  *dpkg_info_dir;
    const char  *root_dir;
    const char **prefixes;
    size_t       prefix_count;
    size_t       prefix_cap;
    bool         show_all;
} scan_config_t;

typedef struct {
    unsigned long ok_count;
    unsigned long modified_count;
    unsigned long missing_count;
    unsigned long unreadable_count;
} scan_stats_t;

static void print_usage(FILE *stream, const char *prog_name)
{
    fprintf(stream,
            "Kullanim: %s [SECENEKLER]\n"
            "Secenekler:\n"
            "  -d <dizin>  dpkg info dizini (varsayilan: %s)\n"
            "  -r <kok>    Dosya sistemi kok yolu (varsayilan: %s)\n"
            "  -p <onek>   Taranacak yol oneki (birden fazla verilebilir)\n"
            "  -a          Eslesen (OK) dosyalari da yazdir\n"
            "  -h          Bu yardim mesajini goster\n",
            prog_name, DEFAULT_DPKG_INFO_DIR, DEFAULT_ROOT_DIR);
}

static bool has_suffix(const char *str, const char *suffix)
{
    size_t str_len = strlen(str);
    size_t suf_len = strlen(suffix);
    if (str_len <= suf_len) {
        return false;
    }
    return strcmp(str + (str_len - suf_len), suffix) == 0;
}

static int add_prefix(scan_config_t *cfg, const char *raw_prefix)
{
    while (*raw_prefix == '/') {
        ++raw_prefix;
    }
    if (*raw_prefix == '\0') {
        return 0;
    }

    if (cfg->prefix_count == cfg->prefix_cap) {
        size_t new_cap = (cfg->prefix_cap == 0U) ? 8U : (cfg->prefix_cap * 2U);
        const char **grown = realloc(cfg->prefixes, new_cap * sizeof(*grown));
        if (grown == NULL) {
            fprintf(stderr, "Hata: Bellek ayrilamadi\n");
            return -1;
        }
        cfg->prefixes = grown;
        cfg->prefix_cap = new_cap;
    }

    cfg->prefixes[cfg->prefix_count++] = raw_prefix;
    return 0;
}

static bool matches_prefixes(const scan_config_t *cfg, const char *rel_path)
{
    if (cfg->prefix_count == 0U) {
        return true;
    }

    for (size_t i = 0; i < cfg->prefix_count; ++i) {
        const char *pfx = cfg->prefixes[i];
        size_t len = strlen(pfx);
        if (strncmp(rel_path, pfx, len) == 0) {
            if (pfx[len - 1U] == '/' || rel_path[len] == '/' || rel_path[len] == '\0') {
                return true;
            }
        }
    }
    return false;
}

static int build_joined_path(char *out, size_t out_size,
                             const char *base, const char *rel)
{
    size_t base_len = strlen(base);
    while (base_len > 0U && base[base_len - 1U] == '/') {
        --base_len;
    }
    while (*rel == '/') {
        ++rel;
    }

    int written;
    if (base_len == 0U) {
        written = snprintf(out, out_size, "/%s", rel);
    } else {
        written = snprintf(out, out_size, "%.*s/%s", (int)base_len, base, rel);
    }

    if (written < 0 || (size_t)written >= out_size) {
        return -1;
    }
    return 0;
}

static bool parse_md5sums_line(char *line, char expected_out[MD5_HEX_LEN],
                               const char **rel_path_out)
{
    size_t len = strlen(line);
    while (len > 0U && (line[len - 1U] == '\n' || line[len - 1U] == '\r')) {
        line[--len] = '\0';
    }

    if (len == 0U) {
        return false;
    }

    if (len < 34U) {
        return false;
    }

    for (size_t i = 0; i < 32U; ++i) {
        unsigned char ch = (unsigned char)line[i];
        if (!isxdigit(ch)) {
            return false;
        }
        expected_out[i] = (char)tolower(ch);
    }
    expected_out[32] = '\0';

    if (line[32] != ' ' && line[32] != '\t') {
        return false;
    }

    const char *path = line + 33;
    if (*path == ' ' || *path == '\t') {
        ++path;
    }

    while (*path == '/') {
        ++path;
    }

    if (*path == '\0') {
        return false;
    }

    *rel_path_out = path;
    return true;
}

static void emit_record(const char *status, const char *package,
                        const char *rel_path, const char *expected_md5,
                        const char *actual_md5)
{
    printf("%s|%s|/%s|%s|%s\n",
           status, package, rel_path, expected_md5, actual_md5);
}

static void scan_md5sums_file(const scan_config_t *cfg,
                              const char *md5sums_path,
                              const char *package_name,
                              scan_stats_t *stats)
{
    FILE *fp = fopen(md5sums_path, "r");
    if (fp == NULL) {
        fprintf(stderr, "Uyari: '%s' acilamadi: %s\n",
                md5sums_path, strerror(errno));
        ++stats->unreadable_count;
        return;
    }

    char line[LINE_BUF_SIZE];
    unsigned long line_no = 0U;

    while (fgets(line, sizeof(line), fp) != NULL) {
        ++line_no;

        size_t len = strlen(line);
        if (len == sizeof(line) - 1U && line[len - 1U] != '\n') {
            fprintf(stderr, "Uyari: '%s':%lu satiri cok uzun, atlaniyor\n",
                    md5sums_path, line_no);
            int ch;
            while ((ch = fgetc(fp)) != '\n' && ch != EOF) {
                /* uzun satirin kalanini atla */
            }
            continue;
        }

        char expected_md5[MD5_HEX_LEN];
        const char *rel_path = NULL;
        if (!parse_md5sums_line(line, expected_md5, &rel_path)) {
            continue;
        }

        if (!matches_prefixes(cfg, rel_path)) {
            continue;
        }

        char full_path[PATH_MAX];
        if (build_joined_path(full_path, sizeof(full_path),
                              cfg->root_dir, rel_path) != 0) {
            fprintf(stderr, "Uyari: Yol cok uzun, atlaniyor: /%s\n", rel_path);
            ++stats->unreadable_count;
            continue;
        }

        char actual_md5[MD5_HEX_LEN];
        if (md5_file(full_path, actual_md5) != 0) {
            int err = errno;
            if (err == ENOENT || err == ENOTDIR) {
                ++stats->missing_count;
                emit_record("MISSING", package_name, rel_path, expected_md5, "-");
            } else {
                ++stats->unreadable_count;
                emit_record("UNREADABLE", package_name, rel_path, expected_md5, "-");
                fprintf(stderr, "Uyari: '%s' okunamadi: %s\n",
                        full_path, strerror(err));
            }
            continue;
        }

        if (strcmp(expected_md5, actual_md5) == 0) {
            ++stats->ok_count;
            if (cfg->show_all) {
                emit_record("OK", package_name, rel_path, expected_md5, actual_md5);
            }
        } else {
            ++stats->modified_count;
            emit_record("MODIFIED", package_name, rel_path, expected_md5, actual_md5);
        }
    }

    if (ferror(fp)) {
        fprintf(stderr, "Uyari: '%s' okunurken hata olustu\n", md5sums_path);
        ++stats->unreadable_count;
    }

    fclose(fp);
}

static int run_scan(const scan_config_t *cfg, scan_stats_t *stats)
{
    DIR *dir = opendir(cfg->dpkg_info_dir);
    if (dir == NULL) {
        fprintf(stderr, "Hata: dpkg info dizini '%s' acilamadi: %s\n",
                cfg->dpkg_info_dir, strerror(errno));
        return -1;
    }

    const size_t suffix_len = strlen(MD5SUMS_SUFFIX);
    struct dirent *entry;

    while ((entry = readdir(dir)) != NULL) {
        const char *name = entry->d_name;
        if (!has_suffix(name, MD5SUMS_SUFFIX)) {
            continue;
        }

        size_t pkg_len = strlen(name) - suffix_len;
        if (pkg_len >= 256U) {
            pkg_len = 255U;
        }
        char package_name[256];
        memcpy(package_name, name, pkg_len);
        package_name[pkg_len] = '\0';

        char md5sums_path[PATH_MAX];
        if (build_joined_path(md5sums_path, sizeof(md5sums_path),
                              cfg->dpkg_info_dir, name) != 0) {
            fprintf(stderr, "Uyari: md5sums yolu cok uzun, atlaniyor: %s\n", name);
            ++stats->unreadable_count;
            continue;
        }

        scan_md5sums_file(cfg, md5sums_path, package_name, stats);
    }

    closedir(dir);
    return 0;
}

int main(int argc, char *argv[])
{
    scan_config_t cfg = {
        .dpkg_info_dir = DEFAULT_DPKG_INFO_DIR,
        .root_dir      = DEFAULT_ROOT_DIR,
        .prefixes      = NULL,
        .prefix_count  = 0U,
        .prefix_cap    = 0U,
        .show_all      = false
    };

    int opt;
    while ((opt = getopt(argc, argv, "d:r:p:ah")) != -1) {
        switch (opt) {
        case 'd':
            cfg.dpkg_info_dir = optarg;
            break;
        case 'r':
            cfg.root_dir = optarg;
            break;
        case 'p':
            if (add_prefix(&cfg, optarg) != 0) {
                free(cfg.prefixes);
                return EXIT_SCAN_RUNTIME_ERR;
            }
            break;
        case 'a':
            cfg.show_all = true;
            break;
        case 'h':
            print_usage(stdout, argv[0]);
            free(cfg.prefixes);
            return EXIT_SCAN_OK;
        default:
            print_usage(stderr, argv[0]);
            free(cfg.prefixes);
            return EXIT_SCAN_USAGE;
        }
    }

    if (optind < argc) {
        fprintf(stderr, "Hata: Beklenmeyen arguman: %s\n", argv[optind]);
        print_usage(stderr, argv[0]);
        free(cfg.prefixes);
        return EXIT_SCAN_USAGE;
    }

    scan_stats_t stats = {0U, 0U, 0U, 0U};
    if (run_scan(&cfg, &stats) != 0) {
        free(cfg.prefixes);
        return EXIT_SCAN_RUNTIME_ERR;
    }

    free(cfg.prefixes);

    if (stats.modified_count > 0U || stats.missing_count > 0U) {
        return EXIT_SCAN_VIOLATIONS;
    }
    if (stats.unreadable_count > 0U) {
        return EXIT_SCAN_UNREADABLE;
    }
    return EXIT_SCAN_OK;
}
