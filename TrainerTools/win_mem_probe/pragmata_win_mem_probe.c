#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <tlhelp32.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <stdlib.h>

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

static const int basic_ammo_pattern[] = {6,6,6,6,7,7,7,7,7,8,8,8,8,8,9,9,9,9,9,10};
static const int basic_ammo_patch_pattern[] = {18,18,18,18,21,21,21,21,21,24,24,24,24,24,27,27,27,27,27,30};

static void print_protect(DWORD protect) {
    if (protect & PAGE_GUARD) printf("GUARD|");
    switch (protect & 0xff) {
        case PAGE_READONLY: printf("R"); break;
        case PAGE_READWRITE: printf("RW"); break;
        case PAGE_WRITECOPY: printf("WC"); break;
        case PAGE_EXECUTE: printf("X"); break;
        case PAGE_EXECUTE_READ: printf("XR"); break;
        case PAGE_EXECUTE_READWRITE: printf("XRW"); break;
        case PAGE_EXECUTE_WRITECOPY: printf("XWC"); break;
        case PAGE_NOACCESS: printf("NO"); break;
        default: printf("0x%lx", (unsigned long)protect); break;
    }
}

static int scan_basic_ammo(HANDLE proc, int do_patch, int restore) {
    const unsigned char* pat = (const unsigned char*)(restore ? basic_ammo_patch_pattern : basic_ammo_pattern);
    const unsigned char* replacement = (const unsigned char*)(restore ? basic_ammo_pattern : basic_ammo_patch_pattern);
    const SIZE_T pat_len = sizeof(basic_ammo_pattern);
    const SIZE_T chunk_size = 1024 * 1024;
    unsigned char* buf = (unsigned char*)malloc(chunk_size + pat_len);
    if (!buf) return 9;
    uintptr_t addr = 0;
    MEMORY_BASIC_INFORMATION mbi;
    unsigned long long regions = 0, readable = 0, scanned_mb = 0, matches = 0;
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
                if (overlap && overlap < pat_len) memmove(buf, buf + chunk_size, overlap);
                SIZE_T got = 0;
                BOOL ok = ReadProcessMemory(proc, (LPCVOID)pos, buf + overlap, want, &got);
                if (ok && got > 0) {
                    SIZE_T total = overlap + got;
                    scanned_mb += got / (1024 * 1024);
                    for (SIZE_T i = 0; i + pat_len <= total; ++i) {
                        if (memcmp(buf + i, pat, pat_len) == 0) {
                            uintptr_t hit = pos - overlap + i;
                            printf("match[%llu]=0x%llx region=0x%llx-0x%llx protect=", matches, (unsigned long long)hit, (unsigned long long)base, (unsigned long long)end);
                            print_protect(mbi.Protect);
                            if (do_patch) {
                                SIZE_T written = 0;
                                BOOL wok = WriteProcessMemory(proc, (LPVOID)hit, replacement, pat_len, &written);
                                printf(" write=%s written=%llu gle=%lu", wok ? "ok" : "fail", (unsigned long long)written, (unsigned long)GetLastError());
                                if (wok && written == pat_len) {
                                    unsigned char verify[sizeof(basic_ammo_pattern)];
                                    SIZE_T vgot = 0;
                                    BOOL vok = ReadProcessMemory(proc, (LPCVOID)hit, verify, pat_len, &vgot);
                                    printf(" verify=%s", (vok && vgot == pat_len && memcmp(verify, replacement, pat_len) == 0) ? "ok" : "fail");
                                }
                            }
                            printf("\n");
                            matches++;
                            if (matches >= 100) {
                                printf("match_limit_reached=100\n");
                                free(buf);
                                return 0;
                            }
                        }
                    }
                    overlap = total < pat_len - 1 ? total : pat_len - 1;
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
    printf("scan_regions=%llu readable_regions=%llu scanned_mb_approx=%llu matches=%llu\n", regions, readable, scanned_mb, matches);
    free(buf);
    return matches ? 0 : 5;
}

static int self_test(void) {
    printf("self_test=ok\n");
    return 0;
}

int main(int argc, char** argv) {
    if (argc > 1 && strcmp(argv[1], "--self-test") == 0) return self_test();
    int do_scan_basic_ammo = (argc > 1 && strcmp(argv[1], "--scan-basic-ammo") == 0);
    int do_patch_basic_ammo = (argc > 1 && strcmp(argv[1], "--patch-basic-ammo") == 0);
    int do_restore_basic_ammo = (argc > 1 && strcmp(argv[1], "--restore-basic-ammo") == 0);
    const char* target = "PRAGMATA.exe";
    DWORD pid = find_process_id(target);
    printf("target=%s\n", target);
    printf("pid=%lu\n", (unsigned long)pid);
    if (!pid) return 2;

    DWORD access = PROCESS_QUERY_INFORMATION | PROCESS_VM_READ;
    if (do_patch_basic_ammo || do_restore_basic_ammo) access |= PROCESS_VM_WRITE | PROCESS_VM_OPERATION;
    HANDLE proc = OpenProcess(access, FALSE, pid);
    printf("open_process=%s gle=%lu\n", proc ? "ok" : "fail", (unsigned long)GetLastError());
    if (!proc) return 3;

    unsigned char buf[64];
    SIZE_T got = 0;
    uintptr_t addr = (uintptr_t)0x140000000ULL;
    BOOL ok = ReadProcessMemory(proc, (LPCVOID)addr, buf, sizeof(buf), &got);
    printf("read_0x140000000=%s got=%llu gle=%lu\n", ok ? "ok" : "fail", (unsigned long long)got, (unsigned long)GetLastError());
    if (ok && got > 0) {
        printf("head_hex=");
        for (SIZE_T i = 0; i < got && i < 32; ++i) printf("%02X", buf[i]);
        printf("\nhead_ascii=");
        for (SIZE_T i = 0; i < got && i < 32; ++i) putchar((buf[i] >= 32 && buf[i] <= 126) ? buf[i] : '.');
        printf("\nis_mz=%s\n", (got >= 2 && buf[0] == 'M' && buf[1] == 'Z') ? "yes" : "no");
    }
    if (do_scan_basic_ammo || do_patch_basic_ammo || do_restore_basic_ammo) {
        int scan_rc = scan_basic_ammo(proc, do_patch_basic_ammo || do_restore_basic_ammo, do_restore_basic_ammo);
        CloseHandle(proc);
        return scan_rc;
    }
    CloseHandle(proc);
    return ok ? 0 : 4;
}
