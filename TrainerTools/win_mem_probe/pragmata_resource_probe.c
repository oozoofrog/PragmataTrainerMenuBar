
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <tlhelp32.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <stdlib.h>

#define CONTEXT_INTS 8
#define MAX_CANDIDATES 256

typedef struct {
    const char* name;
    int value;
} ResourceValue;

static const ResourceValue RESOURCE_VALUES[] = {
    {"lunum", 0},
    {"cabin_coin", 0},
    {"upgrade_part", 1},
    {"luna_filament", 10150},
};
static const SIZE_T RESOURCE_VALUE_COUNT = sizeof(RESOURCE_VALUES) / sizeof(RESOURCE_VALUES[0]);

static const int RESOURCE_VECTOR[] = { 0, 0, 1, 10150 };
static const SIZE_T RESOURCE_VECTOR_COUNT = sizeof(RESOURCE_VECTOR) / sizeof(RESOURCE_VECTOR[0]);

typedef struct {
    const char* name;
    uint32_t hash;
    int value;
} ResourceHash;

static const ResourceHash RESOURCE_HASHES[] = {
    {"lunum_candidate", 187746965u, 0},
    {"cabin_coin_candidate", 2107318115u, 0},
    {"upgrade_part_candidate", 701076331u, 1},
    {"luna_filament_candidate", 2227368435u, 10150},
};
static const SIZE_T RESOURCE_HASH_COUNT = sizeof(RESOURCE_HASHES) / sizeof(RESOURCE_HASHES[0]);

typedef struct {
    uintptr_t addr;
    int score;
    int zero_count;
    int small_count;
    int vector_hint;
    int context[CONTEXT_INTS * 2 + 1];
} Candidate;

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

static int has_nonzero_resource(void) {
    for (SIZE_T i = 0; i < RESOURCE_VALUE_COUNT; ++i) {
        if (RESOURCE_VALUES[i].value != 0) return 1;
    }
    return 0;
}

static int is_nonzero_target(int value) {
    for (SIZE_T i = 0; i < RESOURCE_VALUE_COUNT; ++i) {
        if (RESOURCE_VALUES[i].value != 0 && RESOURCE_VALUES[i].value == value) return 1;
    }
    return 0;
}

static int context_score(const int* ctx, int center_index, int* zero_count, int* small_count) {
    int zeros = 0;
    int small = 0;
    for (int i = 0; i < (CONTEXT_INTS * 2 + 1); ++i) {
        if (i == center_index) continue;
        if (ctx[i] == 0) zeros++;
        if (ctx[i] >= 0 && ctx[i] <= 10000) small++;
    }
    *zero_count = zeros;
    *small_count = small;
    return zeros * 10 + small;
}

static int vector_at(const int* values) {
    for (SIZE_T i = 0; i < RESOURCE_VECTOR_COUNT; ++i) {
        if (values[i] != RESOURCE_VECTOR[i]) return 0;
    }
    return 1;
}

static void remember_candidate(Candidate* candidates, int* count, Candidate cand) {
    if (*count < MAX_CANDIDATES) {
        candidates[*count] = cand;
        (*count)++;
        return;
    }
    int worst = 0;
    for (int i = 1; i < MAX_CANDIDATES; ++i) {
        if (candidates[i].score < candidates[worst].score) worst = i;
    }
    if (cand.score > candidates[worst].score) candidates[worst] = cand;
}

static int cmp_candidate_desc(const void* a, const void* b) {
    const Candidate* ca = (const Candidate*)a;
    const Candidate* cb = (const Candidate*)b;
    if (cb->score != ca->score) return cb->score - ca->score;
    if (ca->addr < cb->addr) return -1;
    if (ca->addr > cb->addr) return 1;
    return 0;
}

static void print_candidate(const Candidate* c, int idx) {
    printf("candidate[%d] addr=0x%llx score=%d zeros=%d small=%d vector_hint=%d context=",
        idx,
        (unsigned long long)c->addr,
        c->score,
        c->zero_count,
        c->small_count,
        c->vector_hint);
    for (int i = 0; i < (CONTEXT_INTS * 2 + 1); ++i) {
        if (i) printf(",");
        if (i == CONTEXT_INTS) printf("[");
        printf("%d", c->context[i]);
        if (i == CONTEXT_INTS) printf("]");
    }
    printf("\n");
}

static int scan_resources(HANDLE proc, int vector_only) {
    if (!has_nonzero_resource()) {
        printf("no_nonzero_resource_value=1\n");
    }

    const SIZE_T chunk_size = 1024 * 1024;
    const SIZE_T overlap_bytes = 4096;
    unsigned char* buf = (unsigned char*)malloc(chunk_size + overlap_bytes);
    if (!buf) return 9;

    Candidate candidates[MAX_CANDIDATES];
    int candidate_count = 0;
    unsigned long long total_nonzero_hits = 0;
    unsigned long long total_vector_hits = 0;
    unsigned long long regions = 0, readable = 0, scanned_mb = 0;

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
                    for (SIZE_T i = align; i + sizeof(int) <= total; i += 4) {
                        int current = 0;
                        memcpy(&current, buf + i, sizeof(int));
                        uintptr_t hit_addr = chunk_addr + i;

                        if (i + RESOURCE_VECTOR_COUNT * sizeof(int) <= total) {
                            int vec[8];
                            if (RESOURCE_VECTOR_COUNT <= 8) {
                                for (SIZE_T v = 0; v < RESOURCE_VECTOR_COUNT; ++v) memcpy(&vec[v], buf + i + v * sizeof(int), sizeof(int));
                                if (vector_at(vec)) {
                                    total_vector_hits++;
                                    if (i >= CONTEXT_INTS * sizeof(int) && i + (CONTEXT_INTS + 1) * sizeof(int) <= total) {
                                        Candidate cand;
                                        ZeroMemory(&cand, sizeof(cand));
                                        cand.addr = hit_addr;
                                        cand.vector_hint = 1;
                                        for (int c = -CONTEXT_INTS; c <= CONTEXT_INTS; ++c) {
                                            memcpy(&cand.context[c + CONTEXT_INTS], buf + i + c * (int)sizeof(int), sizeof(int));
                                        }
                                        cand.score = context_score(cand.context, CONTEXT_INTS, &cand.zero_count, &cand.small_count) + 1000;
                                        remember_candidate(candidates, &candidate_count, cand);
                                    }
                                }
                            }
                        }

                        if (!vector_only && is_nonzero_target(current)) {
                            total_nonzero_hits++;
                            if (i >= CONTEXT_INTS * sizeof(int) && i + (CONTEXT_INTS + 1) * sizeof(int) <= total) {
                                Candidate cand;
                                ZeroMemory(&cand, sizeof(cand));
                                cand.addr = hit_addr;
                                for (int c = -CONTEXT_INTS; c <= CONTEXT_INTS; ++c) {
                                    memcpy(&cand.context[c + CONTEXT_INTS], buf + i + c * (int)sizeof(int), sizeof(int));
                                }
                                cand.score = context_score(cand.context, CONTEXT_INTS, &cand.zero_count, &cand.small_count);
                                if (cand.zero_count >= 3 || cand.score >= 40) {
                                    remember_candidate(candidates, &candidate_count, cand);
                                }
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

    qsort(candidates, candidate_count, sizeof(Candidate), cmp_candidate_desc);
    printf("resource_values=");
    for (SIZE_T i = 0; i < RESOURCE_VALUE_COUNT; ++i) {
        if (i) printf(",");
        printf("%s:%d", RESOURCE_VALUES[i].name, RESOURCE_VALUES[i].value);
    }
    printf("\n");
    printf("resource_summary regions=%llu readable=%llu scanned_mb_approx=%llu nonzero_hits=%llu vector_hits=%llu kept_candidates=%d\n",
        regions, readable, scanned_mb, total_nonzero_hits, total_vector_hits, candidate_count);
    int limit = candidate_count < 80 ? candidate_count : 80;
    for (int i = 0; i < limit; ++i) print_candidate(&candidates[i], i);
    free(buf);
    return 0;
}


static void print_pair_context(const unsigned char* buf, SIZE_T pos, SIZE_T total, uintptr_t chunk_addr, const ResourceHash* res, const char* relation, int offset_ints) {
    printf("pair_hit name=%s hash=%u value=%d relation=%s offset_ints=%d addr=0x%llx context=",
        res->name,
        (unsigned)res->hash,
        res->value,
        relation,
        offset_ints,
        (unsigned long long)(chunk_addr + pos));
    for (int c = -CONTEXT_INTS; c <= CONTEXT_INTS; ++c) {
        SIZE_T at = pos + c * (int)sizeof(int);
        if (c) printf(",");
        if (c == 0) printf("[");
        if (at + sizeof(int) <= total) {
            int v = 0;
            memcpy(&v, buf + at, sizeof(int));
            printf("%d", v);
        } else {
            printf("NA");
        }
        if (c == 0) printf("]");
    }
    printf("\n");
}

static int scan_resource_pairs(HANDLE proc, int nonzero_only) {
    const SIZE_T chunk_size = 1024 * 1024;
    const SIZE_T overlap_bytes = 4096;
    unsigned char* buf = (unsigned char*)malloc(chunk_size + overlap_bytes);
    if (!buf) return 9;
    unsigned long long regions = 0, readable = 0, scanned_mb = 0, hash_hits = 0, pair_hits = 0;
    int printed = 0;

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
                        uint32_t h = 0;
                        memcpy(&h, buf + i, sizeof(uint32_t));
                        for (SIZE_T r = 0; r < RESOURCE_HASH_COUNT; ++r) {
                            const ResourceHash* res = &RESOURCE_HASHES[r];
                            if (nonzero_only && res->value == 0) continue;
                            if (h != res->hash) continue;
                            hash_hits++;
                            for (int off = -8; off <= 8; ++off) {
                                if (off == 0) continue;
                                long long at_signed = (long long)i + (long long)off * (long long)sizeof(int);
                                if (at_signed < 0) continue;
                                SIZE_T at = (SIZE_T)at_signed;
                                if (at + sizeof(int) > total) continue;
                                int v = 0;
                                memcpy(&v, buf + at, sizeof(int));
                                if (v == res->value) {
                                    pair_hits++;
                                    if (printed < 160) {
                                        const char* relation = off > 0 ? "hash_before_value" : "value_before_hash";
                                        print_pair_context(buf, i, total, chunk_addr, res, relation, off);
                                        printed++;
                                    }
                                }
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

    printf("resource_hashes=");
    for (SIZE_T i = 0; i < RESOURCE_HASH_COUNT; ++i) {
        if (i) printf(",");
        printf("%s:%u:%d", RESOURCE_HASHES[i].name, (unsigned)RESOURCE_HASHES[i].hash, RESOURCE_HASHES[i].value);
    }
    printf("\n");
    printf("pair_summary regions=%llu readable=%llu scanned_mb_approx=%llu hash_hits=%llu pair_hits=%llu printed=%d\n",
        regions, readable, scanned_mb, hash_hits, pair_hits, printed);
    free(buf);
    return 0;
}

static void print_usage(void) {
    printf("usage: pragmata_resource_probe.exe --scan-resources | --scan-resource-vector | --scan-resource-pairs | --scan-resource-pairs-nonzero\n");
}

int main(int argc, char** argv) {
    if (argc < 2) { print_usage(); return 1; }
    int mode = 0;
    if (strcmp(argv[1], "--scan-resources") == 0) mode = 0;
    else if (strcmp(argv[1], "--scan-resource-vector") == 0) mode = 1;
    else if (strcmp(argv[1], "--scan-resource-pairs") == 0) mode = 2;
    else if (strcmp(argv[1], "--scan-resource-pairs-nonzero") == 0) mode = 3;
    else { print_usage(); return 1; }

    DWORD pid = find_process_id("PRAGMATA.exe");
    printf("pid=%lu\n", (unsigned long)pid);
    if (!pid) return 2;
    HANDLE proc = OpenProcess(PROCESS_QUERY_INFORMATION | PROCESS_VM_READ, FALSE, pid);
    printf("open_process=%s gle=%lu\n", proc ? "ok" : "fail", (unsigned long)GetLastError());
    if (!proc) return 3;
    int rc = (mode == 2 || mode == 3) ? scan_resource_pairs(proc, mode == 3) : scan_resources(proc, mode == 1);
    CloseHandle(proc);
    return rc;
}
