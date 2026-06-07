
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <tlhelp32.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <stdlib.h>
#include <errno.h>

#define MODE_SCAN_AMMO 0
#define MODE_BOOST_AMMO 1
#define MODE_INFINITE_AMMO 2
#define MODE_RESTORE_AMMO 3
#define MODE_SCAN_REWARDS 4
#define MAX_CACHED_AMMO_ADDRESSES 64

typedef struct {
    const char* id;
    const int* original;
    const int* boosted;
    const int* infinite;
    SIZE_T count;
} Pattern3Entry;

typedef struct {
    const char* id;
    const int* original;
    const int* boosted;
    SIZE_T count;
} Pattern2Entry;

static const int ammo_00_orig[] = {18, 18, 18, 18, 20, 20, 20, 20, 20, 21, 21, 21, 21, 21, 22, 22, 22, 22, 22, 24};
static const int ammo_00_boosted[] = {54, 54, 54, 54, 60, 60, 60, 60, 60, 63, 63, 63, 63, 63, 66, 66, 66, 66, 66, 72};
static const int ammo_00_infinite[] = {9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999};
static const int ammo_01_orig[] = {3, 3, 4, 4, 4, 5, 5, 6};
static const int ammo_01_boosted[] = {9, 9, 12, 12, 12, 15, 15, 18};
static const int ammo_01_infinite[] = {9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999};
static const int ammo_02_orig[] = {6, 6, 6, 6, 7, 7, 7, 7, 7, 8, 8, 8, 8, 8, 9, 9, 9, 9, 9, 10};
static const int ammo_02_boosted[] = {18, 18, 18, 18, 21, 21, 21, 21, 21, 24, 24, 24, 24, 24, 27, 27, 27, 27, 27, 30};
static const int ammo_02_infinite[] = {9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999};
static const int ammo_03_orig[] = {4, 4, 4, 4, 5, 5, 6, 6};
static const int ammo_03_boosted[] = {12, 12, 12, 12, 15, 15, 18, 18};
static const int ammo_03_infinite[] = {9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999};
static const int ammo_04_orig[] = {50, 50, 60, 60, 60, 70, 70, 80};
static const int ammo_04_boosted[] = {150, 150, 180, 180, 180, 210, 210, 240};
static const int ammo_04_infinite[] = {9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999};
static const int ammo_05_orig[] = {4, 4, 5, 5, 5, 6, 6, 7};
static const int ammo_05_boosted[] = {12, 12, 15, 15, 15, 18, 18, 21};
static const int ammo_05_infinite[] = {9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999};
static const int ammo_06_orig[] = {8, 8, 8, 12, 12, 16, 18, 21};
static const int ammo_06_boosted[] = {24, 24, 24, 36, 36, 48, 54, 63};
static const int ammo_06_infinite[] = {9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999};
static const int ammo_07_orig[] = {3, 4, 4, 4, 4, 4, 4, 5};
static const int ammo_07_boosted[] = {9, 12, 12, 12, 12, 12, 12, 15};
static const int ammo_07_infinite[] = {9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999};
static const int ammo_08_orig[] = {3, 3, 3, 4, 4, 4, 5, 5};
static const int ammo_08_boosted[] = {9, 9, 9, 12, 12, 12, 15, 15};
static const int ammo_08_infinite[] = {9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999};
static const int ammo_09_orig[] = {12, 12, 12, 20, 20, 20, 28, 28};
static const int ammo_09_boosted[] = {36, 36, 36, 60, 60, 60, 84, 84};
static const int ammo_09_infinite[] = {9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999};
static const int ammo_10_orig[] = {4, 4, 4, 5, 5, 5, 6, 7};
static const int ammo_10_boosted[] = {12, 12, 12, 15, 15, 15, 18, 21};
static const int ammo_10_infinite[] = {9999, 9999, 9999, 9999, 9999, 9999, 9999, 9999};
static const int reward_00_orig[] = {2074518467, 10, 10};
static const int reward_00_boosted[] = {2074518467, 30, 30};
static const int reward_01_orig[] = {1179591319, 100, 100};
static const int reward_01_boosted[] = {1179591319, 300, 300};
static const int reward_02_orig[] = {1179591319, 1000, 1000};
static const int reward_02_boosted[] = {1179591319, 3000, 3000};
static const int reward_03_orig[] = {1852445624, 50, 50};
static const int reward_03_boosted[] = {1852445624, 150, 150};
static const int reward_04_orig[] = {1852445624, 500, 500};
static const int reward_04_boosted[] = {1852445624, 1500, 1500};
static const int reward_05_orig[] = {2074518467, 75, 100};
static const int reward_05_boosted[] = {2074518467, 225, 300};
static const int reward_06_orig[] = {1179591319, 200, 200};
static const int reward_06_boosted[] = {1179591319, 600, 600};
static const int reward_07_orig[] = {1179591319, 50, 50};
static const int reward_07_boosted[] = {1179591319, 150, 150};
static const int reward_08_orig[] = {1179591319, 300, 300};
static const int reward_08_boosted[] = {1179591319, 900, 900};
static const int reward_09_orig[] = {1179591319, 150, 150};
static const int reward_09_boosted[] = {1179591319, 450, 450};
static const int reward_10_orig[] = {1179591319, 500, 500};
static const int reward_10_boosted[] = {1179591319, 1500, 1500};
static const int reward_11_orig[] = {1179591319, 400, 400};
static const int reward_11_boosted[] = {1179591319, 1200, 1200};

static const Pattern3Entry AMMO_PATTERNS[] = {
    {"ammo_00_app_Wp7000WeaponParameter", ammo_00_orig, ammo_00_boosted, ammo_00_infinite, sizeof(ammo_00_orig) / sizeof(ammo_00_orig[0])},
    {"ammo_01_app_Wp7800WeaponParameter", ammo_01_orig, ammo_01_boosted, ammo_01_infinite, sizeof(ammo_01_orig) / sizeof(ammo_01_orig[0])},
    {"ammo_02_app_Wp7900WeaponParameter", ammo_02_orig, ammo_02_boosted, ammo_02_infinite, sizeof(ammo_02_orig) / sizeof(ammo_02_orig[0])},
    {"ammo_03_app_Wp8000WeaponParameter", ammo_03_orig, ammo_03_boosted, ammo_03_infinite, sizeof(ammo_03_orig) / sizeof(ammo_03_orig[0])},
    {"ammo_04_app_Wp8100WeaponParameter", ammo_04_orig, ammo_04_boosted, ammo_04_infinite, sizeof(ammo_04_orig) / sizeof(ammo_04_orig[0])},
    {"ammo_05_app_Wp8200WeaponParameter", ammo_05_orig, ammo_05_boosted, ammo_05_infinite, sizeof(ammo_05_orig) / sizeof(ammo_05_orig[0])},
    {"ammo_06_app_Wp8300WeaponParameter", ammo_06_orig, ammo_06_boosted, ammo_06_infinite, sizeof(ammo_06_orig) / sizeof(ammo_06_orig[0])},
    {"ammo_07_app_Wp8600WeaponParameter", ammo_07_orig, ammo_07_boosted, ammo_07_infinite, sizeof(ammo_07_orig) / sizeof(ammo_07_orig[0])},
    {"ammo_08_app_Wp8900WeaponParameter", ammo_08_orig, ammo_08_boosted, ammo_08_infinite, sizeof(ammo_08_orig) / sizeof(ammo_08_orig[0])},
    {"ammo_09_app_Wp9000WeaponParameter", ammo_09_orig, ammo_09_boosted, ammo_09_infinite, sizeof(ammo_09_orig) / sizeof(ammo_09_orig[0])},
    {"ammo_10_app_Wp10100WeaponParameter", ammo_10_orig, ammo_10_boosted, ammo_10_infinite, sizeof(ammo_10_orig) / sizeof(ammo_10_orig[0])},
};
static const SIZE_T AMMO_PATTERN_COUNT = sizeof(AMMO_PATTERNS) / sizeof(AMMO_PATTERNS[0]);

static const Pattern2Entry REWARD_PATTERNS[] = {
    {"reward_00_hash_2074518467_10_10", reward_00_orig, reward_00_boosted, sizeof(reward_00_orig) / sizeof(reward_00_orig[0])},
    {"reward_01_hash_1179591319_100_100", reward_01_orig, reward_01_boosted, sizeof(reward_01_orig) / sizeof(reward_01_orig[0])},
    {"reward_02_hash_1179591319_1000_1000", reward_02_orig, reward_02_boosted, sizeof(reward_02_orig) / sizeof(reward_02_orig[0])},
    {"reward_03_hash_1852445624_50_50", reward_03_orig, reward_03_boosted, sizeof(reward_03_orig) / sizeof(reward_03_orig[0])},
    {"reward_04_hash_1852445624_500_500", reward_04_orig, reward_04_boosted, sizeof(reward_04_orig) / sizeof(reward_04_orig[0])},
    {"reward_05_hash_2074518467_75_100", reward_05_orig, reward_05_boosted, sizeof(reward_05_orig) / sizeof(reward_05_orig[0])},
    {"reward_06_hash_1179591319_200_200", reward_06_orig, reward_06_boosted, sizeof(reward_06_orig) / sizeof(reward_06_orig[0])},
    {"reward_07_hash_1179591319_50_50", reward_07_orig, reward_07_boosted, sizeof(reward_07_orig) / sizeof(reward_07_orig[0])},
    {"reward_08_hash_1179591319_300_300", reward_08_orig, reward_08_boosted, sizeof(reward_08_orig) / sizeof(reward_08_orig[0])},
    {"reward_09_hash_1179591319_150_150", reward_09_orig, reward_09_boosted, sizeof(reward_09_orig) / sizeof(reward_09_orig[0])},
    {"reward_10_hash_1179591319_500_500", reward_10_orig, reward_10_boosted, sizeof(reward_10_orig) / sizeof(reward_10_orig[0])},
    {"reward_11_hash_1179591319_400_400", reward_11_orig, reward_11_boosted, sizeof(reward_11_orig) / sizeof(reward_11_orig[0])},
};
static const SIZE_T REWARD_PATTERN_COUNT = sizeof(REWARD_PATTERNS) / sizeof(REWARD_PATTERNS[0]);

static int ieq_ascii_wide_ascii(const WCHAR* w, const char* a) {
    while (*w && *a) {
        char c = (char)(*w & 0xff);
        if (c >= 'A' && c <= 'Z') c += 32;
        char d = *a;
        if (d >= 'A' && d <= 'Z') d += 32;
        if (c != d) return 0;
        ++w; ++a;
    }
    return *w == 0 && *a == 0;
}

static DWORD find_process_id(const char* exe_name) {
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snap == INVALID_HANDLE_VALUE) return 0;
    PROCESSENTRY32W pe;
    ZeroMemory(&pe, sizeof(pe));
    pe.dwSize = sizeof(pe);
    DWORD found = 0;
    if (Process32FirstW(snap, &pe)) {
        do {
            if (ieq_ascii_wide_ascii(pe.szExeFile, exe_name)) {
                found = pe.th32ProcessID;
                break;
            }
        } while (Process32NextW(snap, &pe));
    }
    CloseHandle(snap);
    return found;
}

static int is_readable_protect(DWORD protect) {
    if (protect & PAGE_GUARD) return 0;
    protect &= 0xff;
    return protect == PAGE_READONLY || protect == PAGE_READWRITE || protect == PAGE_WRITECOPY ||
           protect == PAGE_EXECUTE_READ || protect == PAGE_EXECUTE_READWRITE || protect == PAGE_EXECUTE_WRITECOPY;
}

static void print_usage(void) {
    printf("usage: pragmata_win_trainer.exe --scan-ammo | --patch-ammo [--cached-ammo-addresses <addr,...>] | --patch-ammo-infinite [--cached-ammo-addresses <addr,...>] | --infinite-ammo [--cached-ammo-addresses <addr,...>] | --restore-ammo [--cached-ammo-addresses <addr,...>] | --scan-rewards\n");
    printf("  --patch-ammo           original max-ammo arrays -> boosted arrays\n");
    printf("  --patch-ammo-infinite  original/boosted max-ammo arrays -> 9999 arrays\n");
    printf("  --infinite-ammo        alias for --patch-ammo-infinite\n");
    printf("  --scan-rewards         read-only filament reward triplet scan\n");
}

typedef struct {
    unsigned long long original_matches;
    unsigned long long boosted_matches;
    unsigned long long infinite_matches;
    unsigned long long writes;
    unsigned long long write_failures;
    unsigned long long first_original;
    unsigned long long first_boosted;
    unsigned long long first_infinite;
} PatternStats;

static SIZE_T max_pattern_bytes(void) {
    SIZE_T max_pat_bytes = 0;
    for (SIZE_T p = 0; p < AMMO_PATTERN_COUNT; ++p) {
        SIZE_T n = AMMO_PATTERNS[p].count * sizeof(int);
        if (n > max_pat_bytes) max_pat_bytes = n;
    }
    for (SIZE_T p = 0; p < REWARD_PATTERN_COUNT; ++p) {
        SIZE_T n = REWARD_PATTERNS[p].count * sizeof(int);
        if (n > max_pat_bytes) max_pat_bytes = n;
    }
    if (max_pat_bytes < sizeof(int)) max_pat_bytes = sizeof(int);
    return max_pat_bytes;
}

static int parse_address(const char* text, uintptr_t* out) {
    errno = 0;
    char* end = NULL;
    unsigned long long value = strtoull(text, &end, 0);
    if (errno || end == text || *end != '\0' || value == 0) return 0;
    *out = (uintptr_t)value;
    return 1;
}

static SIZE_T parse_address_list(const char* text, uintptr_t* out, SIZE_T max_count) {
    SIZE_T count = 0;
    const char* start = text;
    while (*start && count < max_count) {
        const char* comma = strchr(start, ',');
        SIZE_T len = comma ? (SIZE_T)(comma - start) : strlen(start);
        if (len > 0 && len < 64) {
            char token[64];
            memcpy(token, start, len);
            token[len] = '\0';
            uintptr_t value = 0;
            if (parse_address(token, &value)) {
                int duplicate = 0;
                for (SIZE_T i = 0; i < count; ++i) {
                    if (out[i] == value) {
                        duplicate = 1;
                        break;
                    }
                }
                if (!duplicate) out[count++] = value;
            }
        }
        if (!comma) break;
        start = comma + 1;
    }
    return count;
}

static const char* state_name(int state) {
    switch (state) {
    case 1: return "original";
    case 2: return "boosted";
    case 3: return "infinite";
    default: return "unknown";
    }
}

static int try_cached_ammo_addresses(HANDLE proc, int mode, const uintptr_t* addresses, SIZE_T address_count) {
    if (address_count < AMMO_PATTERN_COUNT) return 0;

    SIZE_T max_bytes = max_pattern_bytes();
    unsigned char* buf = (unsigned char*)malloc(max_bytes);
    if (!buf) return 0;

    unsigned long long valid = 0, writes = 0, fails = 0;
    for (SIZE_T a = 0; a < address_count; ++a) {
        int matched = 0;
        for (SIZE_T p = 0; p < AMMO_PATTERN_COUNT; ++p) {
            const Pattern3Entry* pat = &AMMO_PATTERNS[p];
            SIZE_T bytes = pat->count * sizeof(int);
            SIZE_T got = 0;
            BOOL ok = ReadProcessMemory(proc, (LPCVOID)addresses[a], buf, bytes, &got);
            if (!ok || got != bytes) continue;

            int state = 0;
            const int* replacement = NULL;
            if (memcmp(buf, pat->original, bytes) == 0) {
                state = 1;
                if (mode == MODE_BOOST_AMMO) replacement = pat->boosted;
                else if (mode == MODE_INFINITE_AMMO) replacement = pat->infinite;
            } else if (memcmp(buf, pat->boosted, bytes) == 0) {
                state = 2;
                if (mode == MODE_INFINITE_AMMO) replacement = pat->infinite;
                else if (mode == MODE_RESTORE_AMMO) replacement = pat->original;
            } else if (memcmp(buf, pat->infinite, bytes) == 0) {
                state = 3;
                if (mode == MODE_RESTORE_AMMO) replacement = pat->original;
            }

            if (!state) continue;

            matched = 1;
            valid++;
            printf("ammo_cached_target addr=0x%llx pattern=%s state=%s\n",
                (unsigned long long)addresses[a],
                pat->id,
                state_name(state));

            if (replacement) {
                SIZE_T written = 0;
                BOOL wok = WriteProcessMemory(proc, (LPVOID)addresses[a], replacement, bytes, &written);
                if (wok && written == bytes) writes++; else fails++;
            }
            break;
        }

        if (!matched) {
            printf("ammo_cached_target addr=0x%llx valid=no\n", (unsigned long long)addresses[a]);
        }
    }

    printf("ammo_cached_summary addresses=%llu required=%llu valid=%llu writes=%llu fails=%llu fast_path=cache\n",
        (unsigned long long)address_count,
        (unsigned long long)AMMO_PATTERN_COUNT,
        valid,
        writes,
        fails);

    free(buf);
    return valid >= (unsigned long long)AMMO_PATTERN_COUNT && fails == 0;
}

static int scan_memory(HANDLE proc, int mode) {
    const SIZE_T chunk_size = 1024 * 1024;
    const SIZE_T max_pat_bytes = max_pattern_bytes();
    unsigned char* buf = (unsigned char*)malloc(chunk_size + max_pat_bytes);
    PatternStats* ammo_stats = (PatternStats*)calloc(AMMO_PATTERN_COUNT ? AMMO_PATTERN_COUNT : 1, sizeof(PatternStats));
    PatternStats* reward_stats = (PatternStats*)calloc(REWARD_PATTERN_COUNT ? REWARD_PATTERN_COUNT : 1, sizeof(PatternStats));
    if (!buf || !ammo_stats || !reward_stats) return 9;

    uintptr_t addr = 0;
    MEMORY_BASIC_INFORMATION mbi;
    unsigned long long regions = 0, readable = 0, scanned_mb = 0;
    while (VirtualQueryEx(proc, (LPCVOID)addr, &mbi, sizeof(mbi)) == sizeof(mbi)) {
        uintptr_t base = (uintptr_t)mbi.BaseAddress;
        uintptr_t end = base + (uintptr_t)mbi.RegionSize;
        if (end <= base) break;
        regions++;
        if (mbi.State == MEM_COMMIT && is_readable_protect(mbi.Protect)) {
            readable++;
            uintptr_t pos = base;
            SIZE_T overlap = 0;
            while (pos < end) {
                SIZE_T want = (SIZE_T)(end - pos);
                if (want > chunk_size) want = chunk_size;
                if (overlap) memmove(buf, buf + chunk_size, overlap);
                SIZE_T got = 0;
                BOOL ok = ReadProcessMemory(proc, (LPCVOID)pos, buf + overlap, want, &got);
                if (ok && got > 0) {
                    SIZE_T total = overlap + got;
                    scanned_mb += got / (1024 * 1024);
                    uintptr_t chunk_addr = pos - overlap;
                    SIZE_T align = (SIZE_T)((4 - (chunk_addr & 3)) & 3);
                    for (SIZE_T i = align; i + sizeof(int) <= total; i += 4) {
                        int first = 0;
                        memcpy(&first, buf + i, sizeof(int));

                        if (mode != MODE_SCAN_REWARDS) {
                            for (SIZE_T p = 0; p < AMMO_PATTERN_COUNT; ++p) {
                                const Pattern3Entry* pat = &AMMO_PATTERNS[p];
                                SIZE_T bytes = pat->count * sizeof(int);
                                if (i + bytes > total) continue;
                                uintptr_t hit = chunk_addr + i;
                                if (first == pat->original[0] && memcmp(buf + i, pat->original, bytes) == 0) {
                                    ammo_stats[p].original_matches++;
                                    if (!ammo_stats[p].first_original) ammo_stats[p].first_original = hit;
                                    if (mode == MODE_BOOST_AMMO || mode == MODE_INFINITE_AMMO) {
                                        const int* replacement = (mode == MODE_BOOST_AMMO) ? pat->boosted : pat->infinite;
                                        SIZE_T written = 0;
                                        BOOL wok = WriteProcessMemory(proc, (LPVOID)hit, replacement, bytes, &written);
                                        if (wok && written == bytes) ammo_stats[p].writes++;
                                        else ammo_stats[p].write_failures++;
                                    }
                                } else if (first == pat->boosted[0] && memcmp(buf + i, pat->boosted, bytes) == 0) {
                                    ammo_stats[p].boosted_matches++;
                                    if (!ammo_stats[p].first_boosted) ammo_stats[p].first_boosted = hit;
                                    if (mode == MODE_INFINITE_AMMO || mode == MODE_RESTORE_AMMO) {
                                        const int* replacement = (mode == MODE_INFINITE_AMMO) ? pat->infinite : pat->original;
                                        SIZE_T written = 0;
                                        BOOL wok = WriteProcessMemory(proc, (LPVOID)hit, replacement, bytes, &written);
                                        if (wok && written == bytes) ammo_stats[p].writes++;
                                        else ammo_stats[p].write_failures++;
                                    }
                                } else if (first == pat->infinite[0] && memcmp(buf + i, pat->infinite, bytes) == 0) {
                                    ammo_stats[p].infinite_matches++;
                                    if (!ammo_stats[p].first_infinite) ammo_stats[p].first_infinite = hit;
                                    if (mode == MODE_RESTORE_AMMO) {
                                        SIZE_T written = 0;
                                        BOOL wok = WriteProcessMemory(proc, (LPVOID)hit, pat->original, bytes, &written);
                                        if (wok && written == bytes) ammo_stats[p].writes++;
                                        else ammo_stats[p].write_failures++;
                                    }
                                }
                            }
                        } else {
                            for (SIZE_T p = 0; p < REWARD_PATTERN_COUNT; ++p) {
                                const Pattern2Entry* pat = &REWARD_PATTERNS[p];
                                SIZE_T bytes = pat->count * sizeof(int);
                                if (i + bytes > total) continue;
                                uintptr_t hit = chunk_addr + i;
                                if (first == pat->original[0] && memcmp(buf + i, pat->original, bytes) == 0) {
                                    reward_stats[p].original_matches++;
                                    if (!reward_stats[p].first_original) reward_stats[p].first_original = hit;
                                } else if (first == pat->boosted[0] && memcmp(buf + i, pat->boosted, bytes) == 0) {
                                    reward_stats[p].boosted_matches++;
                                    if (!reward_stats[p].first_boosted) reward_stats[p].first_boosted = hit;
                                }
                            }
                        }
                    }
                    overlap = total < max_pat_bytes - 1 ? total : max_pat_bytes - 1;
                    if (overlap) memcpy(buf + chunk_size, buf + total - overlap, overlap);
                } else {
                    overlap = 0;
                }
                pos += want;
            }
        }
        addr = end;
        if (addr == 0 || addr >= 0x0000800000000000ULL) break;
    }

    unsigned long long total_orig = 0, total_boost = 0, total_inf = 0, total_writes = 0, total_fail = 0;
    if (mode != MODE_SCAN_REWARDS) {
        for (SIZE_T p = 0; p < AMMO_PATTERN_COUNT; ++p) {
            total_orig += ammo_stats[p].original_matches;
            total_boost += ammo_stats[p].boosted_matches;
            total_inf += ammo_stats[p].infinite_matches;
            total_writes += ammo_stats[p].writes;
            total_fail += ammo_stats[p].write_failures;
            printf("ammo_pattern=%s count=%llu orig=%llu boosted=%llu infinite=%llu writes=%llu fails=%llu first_orig=0x%llx first_boosted=0x%llx first_infinite=0x%llx\n",
                AMMO_PATTERNS[p].id,
                (unsigned long long)AMMO_PATTERNS[p].count,
                ammo_stats[p].original_matches,
                ammo_stats[p].boosted_matches,
                ammo_stats[p].infinite_matches,
                ammo_stats[p].writes,
                ammo_stats[p].write_failures,
                ammo_stats[p].first_original,
                ammo_stats[p].first_boosted,
                ammo_stats[p].first_infinite);
        }
        printf("ammo_summary regions=%llu readable=%llu scanned_mb_approx=%llu original_matches=%llu boosted_matches=%llu infinite_matches=%llu writes=%llu write_failures=%llu\n",
            regions, readable, scanned_mb, total_orig, total_boost, total_inf, total_writes, total_fail);
    } else {
        for (SIZE_T p = 0; p < REWARD_PATTERN_COUNT; ++p) {
            total_orig += reward_stats[p].original_matches;
            total_boost += reward_stats[p].boosted_matches;
            printf("reward_pattern=%s count=%llu orig=%llu boosted=%llu first_orig=0x%llx first_boosted=0x%llx\n",
                REWARD_PATTERNS[p].id,
                (unsigned long long)REWARD_PATTERNS[p].count,
                reward_stats[p].original_matches,
                reward_stats[p].boosted_matches,
                reward_stats[p].first_original,
                reward_stats[p].first_boosted);
        }
        printf("reward_summary regions=%llu readable=%llu scanned_mb_approx=%llu original_matches=%llu boosted_matches=%llu\n",
            regions, readable, scanned_mb, total_orig, total_boost);
    }

    free(reward_stats);
    free(ammo_stats);
    free(buf);
    return total_fail ? 6 : 0;
}

int main(int argc, char** argv) {
    if (argc < 2) { print_usage(); return 1; }
    int mode = -1;
    uintptr_t cached_ammo_addresses[MAX_CACHED_AMMO_ADDRESSES];
    SIZE_T cached_ammo_address_count = 0;
    if (strcmp(argv[1], "--scan-ammo") == 0) mode = MODE_SCAN_AMMO;
    else if (strcmp(argv[1], "--patch-ammo") == 0) mode = MODE_BOOST_AMMO;
    else if (strcmp(argv[1], "--patch-ammo-infinite") == 0) mode = MODE_INFINITE_AMMO;
    else if (strcmp(argv[1], "--infinite-ammo") == 0) mode = MODE_INFINITE_AMMO;
    else if (strcmp(argv[1], "--restore-ammo") == 0) mode = MODE_RESTORE_AMMO;
    else if (strcmp(argv[1], "--scan-rewards") == 0) mode = MODE_SCAN_REWARDS;
    else { print_usage(); return 1; }

    for (int i = 2; i < argc; ++i) {
        if (strcmp(argv[i], "--cached-ammo-addresses") == 0) {
            if (i + 1 >= argc) {
                print_usage();
                return 1;
            }
            cached_ammo_address_count = parse_address_list(
                argv[i + 1],
                cached_ammo_addresses,
                MAX_CACHED_AMMO_ADDRESSES
            );
            ++i;
        }
    }

    DWORD pid = find_process_id("PRAGMATA.exe");
    printf("pid=%lu\n", (unsigned long)pid);
    if (!pid) return 2;
    DWORD access = PROCESS_QUERY_INFORMATION | PROCESS_VM_READ;
    if (mode == MODE_BOOST_AMMO || mode == MODE_INFINITE_AMMO || mode == MODE_RESTORE_AMMO) {
        access |= PROCESS_VM_WRITE | PROCESS_VM_OPERATION;
    }
    HANDLE proc = OpenProcess(access, FALSE, pid);
    printf("open_process=%s gle=%lu\n", proc ? "ok" : "fail", (unsigned long)GetLastError());
    if (!proc) return 3;
    if (cached_ammo_address_count > 0 && (mode == MODE_BOOST_AMMO || mode == MODE_INFINITE_AMMO || mode == MODE_RESTORE_AMMO)) {
        if (try_cached_ammo_addresses(proc, mode, cached_ammo_addresses, cached_ammo_address_count)) {
            CloseHandle(proc);
            return 0;
        }
        printf("ammo_cached_fallback reason=cache_miss\n");
    }
    int rc = scan_memory(proc, mode);
    CloseHandle(proc);
    return rc;
}
