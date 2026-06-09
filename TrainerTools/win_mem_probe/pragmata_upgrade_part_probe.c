#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <tlhelp32.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <stdlib.h>

static const char* RESOURCE_NAME = "upgrade_part";
static const uint32_t UPGRADE_PART_HASH = 701076331u;
static const int VALUE_OFFSET_INTS = -7;
static const int CONTEXT_RADIUS_INTS = 8;
static const int MAX_PRINTED_CANDIDATES = 16;

typedef struct {
    uintptr_t hash_addr;
    uintptr_t value_addr;
    int current_value;
} UpgradePartCandidate;

static int ieq_ascii_wide_ascii(const WCHAR* w, const char* a) {
    while (*w && *a) {
        char c = (char)(*w & 0xff);
        if (c >= 'A' && c <= 'Z') c += 32;
        char d = *a;
        if (d >= 'A' && d <= 'Z') d += 32;
        if (c != d) return 0;
        ++w;
        ++a;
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
    printf("usage: pragmata_upgrade_part_probe.exe --scan-upgrade-part | --patch-upgrade-part <target_value>\n");
}

static int read_int_at(const unsigned char* buf, SIZE_T total, SIZE_T center, int offset_ints, int* out_value) {
    long long byte_offset = (long long)center + (long long)offset_ints * (long long)sizeof(int);
    if (byte_offset < 0) return 0;
    if ((unsigned long long)byte_offset + sizeof(int) > (unsigned long long)total) return 0;
    memcpy(out_value, buf + byte_offset, sizeof(int));
    return 1;
}

static int matches_upgrade_part_signature(const unsigned char* buf, SIZE_T total, SIZE_T center, int* current_value) {
    int value = 0;
    if (!read_int_at(buf, total, center, VALUE_OFFSET_INTS, &value)) return 0;
    if (value < 0) return 0;

    int checks[][2] = {
        {-8, 187746965},
        {-6, 0},
        {-5, 0},
        {-4, 327538144},
        {-3, 0},
        {-2, 1},
        {-1, 1179648},
        {0, (int)UPGRADE_PART_HASH},
        {1, 0},
        {2, 0},
        {3, 0},
        {4, 327538144},
        {5, 0},
        {6, 1},
        {7, 1310720},
        {8, 2107318115}
    };

    for (SIZE_T i = 0; i < sizeof(checks) / sizeof(checks[0]); ++i) {
        int found = 0;
        if (!read_int_at(buf, total, center, checks[i][0], &found)) return 0;
        if (found != checks[i][1]) return 0;
    }

    *current_value = value;
    return 1;
}

static void print_context(const unsigned char* buf, SIZE_T total, SIZE_T center) {
    for (int offset = -CONTEXT_RADIUS_INTS; offset <= CONTEXT_RADIUS_INTS; ++offset) {
        int value = 0;
        if (offset != -CONTEXT_RADIUS_INTS) printf(",");
        if (offset == 0) printf("[");
        if (read_int_at(buf, total, center, offset, &value)) {
            printf("%d", value);
        } else {
            printf("?");
        }
        if (offset == 0) printf("]");
    }
}

static int scan_upgrade_part(HANDLE proc, int patch_mode, int target_value) {
    const SIZE_T chunk_size = 1024 * 1024;
    const SIZE_T overlap_bytes = 4096;
    unsigned char* buf = (unsigned char*)malloc(chunk_size + overlap_bytes);
    if (!buf) return 9;

    unsigned long long regions = 0;
    unsigned long long readable = 0;
    unsigned long long scanned_mb = 0;
    unsigned long long hash_hits = 0;
    unsigned long long candidate_count = 0;
    int printed = 0;
    UpgradePartCandidate first_candidate;
    ZeroMemory(&first_candidate, sizeof(first_candidate));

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
                    for (SIZE_T i = align; i + sizeof(uint32_t) <= total; i += 4) {
                        uint32_t hash = 0;
                        memcpy(&hash, buf + i, sizeof(uint32_t));
                        if (hash != UPGRADE_PART_HASH) continue;
                        hash_hits++;

                        int current_value = 0;
                        if (!matches_upgrade_part_signature(buf, total, i, &current_value)) continue;

                        uintptr_t hash_addr = chunk_addr + i;
                        uintptr_t value_addr = (uintptr_t)((intptr_t)hash_addr + (intptr_t)VALUE_OFFSET_INTS * (intptr_t)sizeof(int));
                        candidate_count++;
                        if (candidate_count == 1) {
                            first_candidate.hash_addr = hash_addr;
                            first_candidate.value_addr = value_addr;
                            first_candidate.current_value = current_value;
                        }

                        if (printed < MAX_PRINTED_CANDIDATES) {
                            printf("upgrade_part_candidate resource=%s hash_addr=0x%llx value_addr=0x%llx current_value=%d signature=matched value_offset_ints=%d context=",
                                RESOURCE_NAME,
                                (unsigned long long)hash_addr,
                                (unsigned long long)value_addr,
                                current_value,
                                VALUE_OFFSET_INTS);
                            print_context(buf, total, i);
                            printf("\n");
                            printed++;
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

    unsigned long long writes = 0;
    unsigned long long fails = 0;
    if (patch_mode && candidate_count == 1) {
        SIZE_T written = 0;
        BOOL ok = WriteProcessMemory(proc, (LPVOID)first_candidate.value_addr, &target_value, sizeof(int), &written);
        if (ok && written == sizeof(int)) {
            writes = 1;
            printf("upgrade_part_patch target_value=%d hash_addr=0x%llx value_addr=0x%llx old_value=%d writes=1\n",
                target_value,
                (unsigned long long)first_candidate.hash_addr,
                (unsigned long long)first_candidate.value_addr,
                first_candidate.current_value);
        } else {
            fails = 1;
            printf("upgrade_part_patch target_value=%d value_addr=0x%llx writes=0 fails=1 gle=%lu\n",
                target_value,
                (unsigned long long)first_candidate.value_addr,
                (unsigned long)GetLastError());
        }
    } else if (patch_mode) {
        fails = 1;
        printf("upgrade_part_patch skipped reason=candidate_count_not_one candidate_count=%llu target_value=%d writes=0\n",
            candidate_count,
            target_value);
    }

    if (patch_mode) {
        printf("upgrade_part_patch_summary resource=%s regions=%llu readable=%llu scanned_mb_approx=%llu hash_hits=%llu candidates=%llu printed=%d writes=%llu fails=%llu target_value=%d hash=%u value_offset_ints=%d\n",
            RESOURCE_NAME,
            regions,
            readable,
            scanned_mb,
            hash_hits,
            candidate_count,
            printed,
            writes,
            fails,
            target_value,
            UPGRADE_PART_HASH,
            VALUE_OFFSET_INTS);
    } else {
        printf("upgrade_part_summary resource=%s regions=%llu readable=%llu scanned_mb_approx=%llu hash_hits=%llu candidates=%llu printed=%d writes=0 hash=%u value_offset_ints=%d\n",
            RESOURCE_NAME,
            regions,
            readable,
            scanned_mb,
            hash_hits,
            candidate_count,
            printed,
            UPGRADE_PART_HASH,
            VALUE_OFFSET_INTS);
    }

    free(buf);
    if (patch_mode && writes != 1) return 6;
    return 0;
}

static int parse_nonnegative_int(const char* raw, int* out_value) {
    if (!raw || !*raw) return 0;
    char* end = NULL;
    long value = strtol(raw, &end, 10);
    if (!end || *end != 0) return 0;
    if (value < 0 || value > 2147483647L) return 0;
    *out_value = (int)value;
    return 1;
}

int main(int argc, char** argv) {
    int patch_mode = 0;
    int target_value = 0;
    if (argc == 2 && strcmp(argv[1], "--scan-upgrade-part") == 0) {
        patch_mode = 0;
    } else if (argc == 3 && strcmp(argv[1], "--patch-upgrade-part") == 0) {
        patch_mode = 1;
        if (!parse_nonnegative_int(argv[2], &target_value)) {
            print_usage();
            return 1;
        }
    } else {
        print_usage();
        return 1;
    }

    DWORD pid = find_process_id("PRAGMATA.exe");
    printf("pid=%lu\n", (unsigned long)pid);
    if (!pid) return 2;

    DWORD access = PROCESS_QUERY_INFORMATION | PROCESS_VM_READ;
    if (patch_mode) access |= PROCESS_VM_WRITE | PROCESS_VM_OPERATION;
    HANDLE proc = OpenProcess(access, FALSE, pid);
    printf("open_process=%s gle=%lu\n", proc ? "ok" : "fail", (unsigned long)GetLastError());
    if (!proc) return 3;

    int rc = scan_upgrade_part(proc, patch_mode, target_value);
    CloseHandle(proc);
    return rc;
}
