#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <tlhelp32.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <stdlib.h>
#include <errno.h>
#include <limits.h>

static const uint32_t LUNA_FILAMENT_HASH = 2227368435u;

typedef enum {
    MODE_SCAN = 0,
    MODE_PATCH = 1,
    MODE_RESTORE = 2
} LunaMode;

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

static int read_int_at(const unsigned char* buf, SIZE_T total, SIZE_T index, int offset_ints, int* out) {
    long long at = (long long)index + (long long)offset_ints * (long long)sizeof(int);
    if (at < 0 || (SIZE_T)at + sizeof(int) > total) return 0;
    memcpy(out, buf + (SIZE_T)at, sizeof(int));
    return 1;
}

static int has_luna_filament_signature(const unsigned char* buf, SIZE_T total, SIZE_T index) {
    int m8 = 0, m7 = 0, m6 = 0, m5 = 0, m3 = 0, m2 = 0;
    int p2 = 0, p3 = 0, p5 = 0, p6 = 0;
    if (!read_int_at(buf, total, index, -8, &m8)) return 0;
    if (!read_int_at(buf, total, index, -7, &m7)) return 0;
    if (!read_int_at(buf, total, index, -6, &m6)) return 0;
    if (!read_int_at(buf, total, index, -5, &m5)) return 0;
    if (!read_int_at(buf, total, index, -3, &m3)) return 0;
    if (!read_int_at(buf, total, index, -2, &m2)) return 0;
    if (!read_int_at(buf, total, index, 2, &p2)) return 0;
    if (!read_int_at(buf, total, index, 3, &p3)) return 0;
    if (!read_int_at(buf, total, index, 5, &p5)) return 0;
    if (!read_int_at(buf, total, index, 6, &p6)) return 0;

    return m8 == 2074518467 &&
           m7 == 0 &&
           m6 == 0 &&
           m5 == 0 &&
           m3 == 0 &&
           m2 == 1 &&
           p2 == 0 &&
           p3 == 0 &&
           p5 == 0 &&
           p6 == 1;
}

static void print_context(const unsigned char* buf, SIZE_T total, SIZE_T index) {
    printf("context=");
    for (int offset = -8; offset <= 8; ++offset) {
        int value = 0;
        if (offset != -8) printf(",");
        if (offset == 0) printf("[");
        if (read_int_at(buf, total, index, offset, &value)) {
            printf("%d", value);
        } else {
            printf("NA");
        }
        if (offset == 0) printf("]");
    }
}

static int parse_target_value(const char* text, int* out) {
    errno = 0;
    char* end = NULL;
    long value = strtol(text, &end, 10);
    if (errno || end == text || *end != '\0' || value < 0 || value > INT_MAX) return 0;
    *out = (int)value;
    return 1;
}

static int parse_address(const char* text, uintptr_t* out) {
    errno = 0;
    char* end = NULL;
    unsigned long long value = strtoull(text, &end, 0);
    if (errno || end == text || *end != '\0' || value == 0) return 0;
    *out = (uintptr_t)value;
    return 1;
}

static void print_usage(void) {
    printf("usage: pragmata_luna_patch.exe --scan-luna-filament | --patch-luna-filament <target_value> [--cached-luna-value-address <addr>] | --restore-luna-filament <target_value> [--cached-luna-value-address <addr>]\n");
}

static int try_cached_luna_value_address(HANDLE proc, LunaMode mode, int target_value, int has_target, uintptr_t value_addr) {
    const SIZE_T context_ints = 17;
    const SIZE_T context_bytes = context_ints * sizeof(int);
    if (value_addr < sizeof(uint32_t) + 8 * sizeof(int)) return 0;

    uintptr_t hash_addr = value_addr - sizeof(uint32_t);
    uintptr_t context_addr = hash_addr - 8 * sizeof(int);
    unsigned char context[17 * sizeof(int)];
    SIZE_T got = 0;
    BOOL ok = ReadProcessMemory(proc, (LPCVOID)context_addr, context, context_bytes, &got);
    if (!ok || got != context_bytes) {
        printf("luna_cached_candidate value_addr=0x%llx valid=no reason=read_failed\n", (unsigned long long)value_addr);
        return 0;
    }

    SIZE_T index = 8 * sizeof(int);
    uint32_t hash = 0;
    memcpy(&hash, context + index, sizeof(uint32_t));
    if (hash != LUNA_FILAMENT_HASH || !has_luna_filament_signature(context, context_bytes, index)) {
        printf("luna_cached_candidate value_addr=0x%llx valid=no reason=signature_mismatch\n", (unsigned long long)value_addr);
        return 0;
    }

    int current_value = 0;
    memcpy(&current_value, context + index + sizeof(uint32_t), sizeof(int));
    printf(
        "luna_cached_candidate hash_addr=0x%llx value_addr=0x%llx current_value=%d valid=yes\n",
        (unsigned long long)hash_addr,
        (unsigned long long)value_addr,
        current_value
    );

    if (mode == MODE_SCAN) return 1;
    if (!has_target || current_value == 0) return 0;

    SIZE_T written = 0;
    BOOL wok = WriteProcessMemory(proc, (LPVOID)value_addr, &target_value, sizeof(int), &written);
    unsigned long long writes = (wok && written == sizeof(int)) ? 1 : 0;
    unsigned long long fails = writes ? 0 : 1;
    printf("luna_scan_summary regions=0 readable=0 scanned_mb_approx=0 candidates=1 nonzero_candidates=%u writes=%llu fails=%llu target_value=%d fast_path=cache\n",
        current_value != 0 ? 1 : 0,
        writes,
        fails,
        target_value);
    return writes == 1;
}

static int scan_or_patch(HANDLE proc, LunaMode mode, int target_value, int has_target) {
    const SIZE_T chunk_size = 1024 * 1024;
    const SIZE_T overlap_bytes = 4096;
    unsigned char* buf = (unsigned char*)malloc(chunk_size + overlap_bytes);
    if (!buf) return 9;

    unsigned long long regions = 0, readable = 0, scanned_mb = 0;
    unsigned long long candidates = 0, nonzero_candidates = 0, writes = 0, fails = 0;
    int printed = 0;
    const int max_writes = 8;

    uintptr_t addr = 0;
    MEMORY_BASIC_INFORMATION mbi;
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
                    for (SIZE_T i = align; i + sizeof(uint32_t) + sizeof(int) <= total; i += 4) {
                        uint32_t hash = 0;
                        memcpy(&hash, buf + i, sizeof(uint32_t));
                        if (hash != LUNA_FILAMENT_HASH) continue;
                        if (!has_luna_filament_signature(buf, total, i)) continue;

                        int current_value = 0;
                        memcpy(&current_value, buf + i + sizeof(uint32_t), sizeof(int));
                        uintptr_t hash_addr = chunk_addr + i;
                        uintptr_t value_addr = hash_addr + sizeof(uint32_t);
                        candidates++;
                        if (current_value != 0) nonzero_candidates++;

                        if (printed < 40) {
                            printf(
                                "luna_candidate hash_addr=0x%llx value_addr=0x%llx current_value=%d ",
                                (unsigned long long)hash_addr,
                                (unsigned long long)value_addr,
                                current_value
                            );
                            print_context(buf, total, i);
                            printf("\n");
                            printed++;
                        }

                        if (mode != MODE_SCAN && current_value != 0 && writes < (unsigned long long)max_writes) {
                            SIZE_T written = 0;
                            BOOL wok = WriteProcessMemory(proc, (LPVOID)value_addr, &target_value, sizeof(int), &written);
                            if (wok && written == sizeof(int)) writes++; else fails++;
                        }
                    }
                    overlap = total < overlap_bytes ? total : overlap_bytes;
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

    if (has_target) {
        printf("luna_scan_summary regions=%llu readable=%llu scanned_mb_approx=%llu candidates=%llu nonzero_candidates=%llu writes=%llu fails=%llu target_value=%d\n",
            regions, readable, scanned_mb, candidates, nonzero_candidates, writes, fails, target_value);
    } else {
        printf("luna_scan_summary regions=%llu readable=%llu scanned_mb_approx=%llu candidates=%llu nonzero_candidates=%llu writes=%llu fails=%llu target_value=unset\n",
            regions, readable, scanned_mb, candidates, nonzero_candidates, writes, fails);
    }
    free(buf);

    if (fails) return 6;
    if (mode != MODE_SCAN && writes == 0) return 7;
    return 0;
}

int main(int argc, char** argv) {
    if (argc < 2) { print_usage(); return 1; }

    LunaMode mode = MODE_SCAN;
    int target_value = 0;
    int has_target = 0;
    uintptr_t cached_luna_value_address = 0;
    if (strcmp(argv[1], "--scan-luna-filament") == 0) {
        mode = MODE_SCAN;
    } else if (strcmp(argv[1], "--patch-luna-filament") == 0) {
        mode = MODE_PATCH;
        if (argc < 3 || !parse_target_value(argv[2], &target_value)) { print_usage(); return 1; }
        has_target = 1;
    } else if (strcmp(argv[1], "--restore-luna-filament") == 0) {
        mode = MODE_RESTORE;
        if (argc < 3 || !parse_target_value(argv[2], &target_value)) { print_usage(); return 1; }
        has_target = 1;
    } else {
        print_usage();
        return 1;
    }

    for (int i = 2; i < argc; ++i) {
        if (strcmp(argv[i], "--cached-luna-value-address") == 0) {
            if (i + 1 >= argc || !parse_address(argv[i + 1], &cached_luna_value_address)) {
                print_usage();
                return 1;
            }
            ++i;
        }
    }

    DWORD pid = find_process_id("PRAGMATA.exe");
    printf("pid=%lu\n", (unsigned long)pid);
    if (!pid) return 2;
    DWORD access = PROCESS_QUERY_INFORMATION | PROCESS_VM_READ;
    if (mode != MODE_SCAN) access |= PROCESS_VM_WRITE | PROCESS_VM_OPERATION;
    HANDLE proc = OpenProcess(access, FALSE, pid);
    printf("open_process=%s gle=%lu\n", proc ? "ok" : "fail", (unsigned long)GetLastError());
    if (!proc) return 3;
    if (cached_luna_value_address && mode != MODE_SCAN) {
        if (try_cached_luna_value_address(proc, mode, target_value, has_target, cached_luna_value_address)) {
            CloseHandle(proc);
            return 0;
        }
        printf("luna_cached_fallback reason=cache_miss\n");
    }
    int rc = scan_or_patch(proc, mode, target_value, has_target);
    CloseHandle(proc);
    return rc;
}
