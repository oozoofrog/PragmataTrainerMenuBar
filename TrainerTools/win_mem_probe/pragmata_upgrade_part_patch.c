
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <tlhelp32.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <stdlib.h>

static const char* RESOURCE_NAME = "upgrade_part";
static const uint32_t RESOURCE_HASH = 701076331u;
static const int OLD_VALUE = 1;
static const int NEW_VALUE = 9999;
static const int RESTORE_VALUE = 1;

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
    printf("usage: pragmata_resource_patch.exe --scan-upgrade-part | --patch-upgrade-part | --restore-upgrade-part\n");
}

static int scan_or_patch(HANDLE proc, int mode) {
    const SIZE_T chunk_size = 1024 * 1024;
    const SIZE_T overlap_bytes = 4096;
    unsigned char* buf = (unsigned char*)malloc(chunk_size + overlap_bytes);
    if (!buf) return 9;
    unsigned long long regions = 0, readable = 0, scanned_mb = 0, direct_old = 0, direct_new = 0, writes = 0, fails = 0;
    int printed = 0;
    int max_writes = 8;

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
                        uint32_t h = 0;
                        int v = 0;
                        memcpy(&h, buf + i, sizeof(uint32_t));
                        if (h != RESOURCE_HASH) continue;
                        memcpy(&v, buf + i + sizeof(uint32_t), sizeof(int));
                        uintptr_t hash_addr = chunk_addr + i;
                        uintptr_t value_addr = hash_addr + sizeof(uint32_t);
                        if (v == OLD_VALUE) {
                            direct_old++;
                            if (printed < 40) {
                                printf("direct_pair old resource=%s hash_addr=0x%llx value_addr=0x%llx value=%d\n", RESOURCE_NAME, (unsigned long long)hash_addr, (unsigned long long)value_addr, v);
                                printed++;
                            }
                            if (mode == 1 && writes < (unsigned long long)max_writes) {
                                SIZE_T written = 0;
                                BOOL wok = WriteProcessMemory(proc, (LPVOID)value_addr, &NEW_VALUE, sizeof(int), &written);
                                if (wok && written == sizeof(int)) writes++; else fails++;
                            }
                        } else if (v == NEW_VALUE) {
                            direct_new++;
                            if (printed < 40) {
                                printf("direct_pair new resource=%s hash_addr=0x%llx value_addr=0x%llx value=%d\n", RESOURCE_NAME, (unsigned long long)hash_addr, (unsigned long long)value_addr, v);
                                printed++;
                            }
                            if (mode == 2 && writes < (unsigned long long)max_writes) {
                                SIZE_T written = 0;
                                BOOL wok = WriteProcessMemory(proc, (LPVOID)value_addr, &RESTORE_VALUE, sizeof(int), &written);
                                if (wok && written == sizeof(int)) writes++; else fails++;
                            }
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

    printf("resource_patch_summary resource=%s regions=%llu readable=%llu scanned_mb_approx=%llu direct_old=%llu direct_new=%llu writes=%llu fails=%llu old_value=%d new_value=%d restore_value=%d\n",
        RESOURCE_NAME, regions, readable, scanned_mb, direct_old, direct_new, writes, fails, OLD_VALUE, NEW_VALUE, RESTORE_VALUE);
    free(buf);
    return fails ? 6 : 0;
}

int main(int argc, char** argv) {
    if (argc < 2) { print_usage(); return 1; }
    int mode = -1;
    if (strcmp(argv[1], "--scan-upgrade-part") == 0) mode = 0;
    else if (strcmp(argv[1], "--patch-upgrade-part") == 0) mode = 1;
    else if (strcmp(argv[1], "--restore-upgrade-part") == 0) mode = 2;
    else { print_usage(); return 1; }

    DWORD pid = find_process_id("PRAGMATA.exe");
    printf("pid=%lu\n", (unsigned long)pid);
    if (!pid) return 2;
    DWORD access = PROCESS_QUERY_INFORMATION | PROCESS_VM_READ;
    if (mode == 1 || mode == 2) access |= PROCESS_VM_WRITE | PROCESS_VM_OPERATION;
    HANDLE proc = OpenProcess(access, FALSE, pid);
    printf("open_process=%s gle=%lu\n", proc ? "ok" : "fail", (unsigned long)GetLastError());
    if (!proc) return 3;
    int rc = scan_or_patch(proc, mode);
    CloseHandle(proc);
    return rc;
}
