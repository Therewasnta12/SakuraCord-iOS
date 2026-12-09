// Guest program for the interpreter: built once for Android (run in the interpreter) and once for the host
// (run natively). Both must return the same digest.
#include <stdint.h>
#include <stddef.h>
#ifdef __ANDROID__
void *malloc(size_t); void free(void *); char *strncpy(char *, const char *, size_t);
void *memcpy(void *, const void *, size_t); void *memset(void *, int, size_t); size_t strlen(const char *);
int open(const char *, int, ...); int close(int); long read(int, void *, size_t); long write(int, const void *, size_t);
int mkdir(const char *, unsigned); int *__errno(void); void *dlopen(const char *, int); void *dlsym(void *, const char *);
struct timeval { long tv_sec; long tv_usec; }; int gettimeofday(struct timeval *, void *);
struct stat { uint64_t dev, ino; uint32_t mode, nlink, uid, gid; uint64_t rdev, pad1; int64_t st_size; int32_t blksize, pad2; int64_t blocks; int64_t times[6]; uint32_t unused[2]; };
int fstat(int, struct stat *);
#define O_RDWR 2
#define O_CREAT 0x40
#define O_TRUNC 0x200
#define ERRNO (*__errno())
#else
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#include <sys/stat.h>
#include <sys/time.h>
#define ERRNO errno
#endif

static uint64_t digest = 0xcbf29ce484222325ull;
static void mix(uint64_t value) {
    for (int i = 0; i < 8; i++) { digest ^= (value >> (8 * i)) & 0xff; digest *= 0x100000001b3ull; }
}

static const uint32_t K[64] = {
    0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
    0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
    0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
    0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2 };
#define ROR(x, n) (((x) >> (n)) | ((x) << (32 - (n))))
static void sha256_block(uint32_t state[8], const uint8_t *p) {
    uint32_t w[64], a = state[0], b = state[1], c = state[2], d = state[3], e = state[4], f = state[5], g = state[6], h = state[7];
    for (int i = 0; i < 16; i++) w[i] = (uint32_t)p[4*i] << 24 | (uint32_t)p[4*i+1] << 16 | (uint32_t)p[4*i+2] << 8 | p[4*i+3];
    for (int i = 16; i < 64; i++) {
        uint32_t s0 = ROR(w[i-15], 7) ^ ROR(w[i-15], 18) ^ (w[i-15] >> 3), s1 = ROR(w[i-2], 17) ^ ROR(w[i-2], 19) ^ (w[i-2] >> 10);
        w[i] = w[i-16] + s0 + w[i-7] + s1;
    }
    for (int i = 0; i < 64; i++) {
        uint32_t t1 = h + (ROR(e, 6) ^ ROR(e, 11) ^ ROR(e, 25)) + ((e & f) ^ (~e & g)) + K[i] + w[i];
        uint32_t t2 = (ROR(a, 2) ^ ROR(a, 13) ^ ROR(a, 22)) + ((a & b) ^ (a & c) ^ (b & c));
        h = g; g = f; f = e; e = d + t1; d = c; c = b; b = a; a = t1 + t2;
    }
    state[0] += a; state[1] += b; state[2] += c; state[3] += d; state[4] += e; state[5] += f; state[6] += g; state[7] += h;
}

struct record { uint64_t key; uint32_t tag; uint16_t small; uint8_t bytes[86]; double weight; };
typedef int (*compare_fn)(const struct record *, const struct record *);
static int by_key(const struct record *a, const struct record *b) { return a->key < b->key ? -1 : a->key > b->key; }
static int by_tag(const struct record *a, const struct record *b) { return (int)(a->tag % 1000) - (int)(b->tag % 1000); }
static int by_weight(const struct record *a, const struct record *b) { return a->weight < b->weight ? -1 : a->weight > b->weight; }
static compare_fn const comparators[] = { by_key, by_tag, by_weight };
static const char *const names[] = { "alpha", "bravo-charlie", "delta", "" };

static void sort(struct record *items, int lo, int hi, compare_fn compare) {
    if (lo >= hi) return;
    struct record pivot = items[(lo + hi) / 2];
    int i = lo, j = hi;
    while (i <= j) {
        while (compare(&items[i], &pivot) < 0) i++;
        while (compare(&items[j], &pivot) > 0) j--;
        if (i <= j) { struct record t = items[i]; items[i] = items[j]; items[j] = t; i++; j--; }
    }
    sort(items, lo, j, compare); sort(items, i, hi, compare);
}

static uint64_t rng_state = 0x243f6a8885a308d3ull;
static uint64_t rng(void) { rng_state ^= rng_state << 13; rng_state ^= rng_state >> 7; rng_state ^= rng_state << 17; return rng_state; }

__attribute__((noinline)) static uint64_t dispatch(unsigned op, uint64_t a, uint64_t b) {
    switch (op) {
    case 0: return a + b;            case 1: return a - b;             case 2: return a * b;
    case 3: return b ? a / b : 7;    case 4: return b ? a % b : 9;     case 5: return a << (b & 63);
    case 6: return a >> (b & 63);    case 7: return (uint64_t)((int64_t)a >> (b & 63));
    case 8: return a & b;            case 9: return a | ~b;            case 10: return a ^ b;
    case 11: return (uint64_t)__builtin_popcountll(a) + __builtin_clzll(b | 1) + __builtin_ctzll(a | 1);
    case 12: return __builtin_bswap64(a) ^ __builtin_bswap32((uint32_t)b);
    case 13: return (a << (b & 31)) | (a >> ((64 - (b & 31)) & 63));
    case 14: return (uint64_t)(((unsigned __int128)a * b) >> 64);
    case 15: return (uint64_t)(((__int128)(int64_t)a * (int64_t)b) >> 64);
    case 16: return b ? (uint64_t)((int64_t)a / (int64_t)(b | 1)) : 3;
    case 17: return (uint32_t)a * (uint64_t)(uint32_t)b + (a >> 40);
    case 18: return (int64_t)(int32_t)a * (int32_t)b;
    case 19: return a > b ? a - b : b - a;
    case 20: return ((a & 0xffff) << 48) | ((b >> 7) & 0xffffffffffffull);
    case 21: return (uint64_t)(int64_t)(int8_t)a + (uint64_t)(int64_t)(int16_t)b;
    default: return a ^ (b * 0x9e3779b97f4a7c15ull);
    }
}

static volatile int counter;
uint64_t twice(uint64_t value);

uint64_t selftest(const char *dir) {
    digest = 0xcbf29ce484222325ull; rng_state = 0x243f6a8885a308d3ull;
    // Hashing: rotates, byte loads, a long basic block.
    uint32_t state[8] = { 0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19 };
    uint8_t *buffer = malloc(4096);
    for (int i = 0; i < 4096; i++) buffer[i] = (uint8_t)(rng() >> 23);
    for (int i = 0; i < 4096; i += 64) sha256_block(state, buffer + i);
    for (int i = 0; i < 8; i++) mix(state[i]);
    // Integer operations through a jump table.
    for (unsigned i = 0; i < 20000; i++) mix(dispatch(i % 24, rng(), i % 7 == 0 ? rng() & 0xff : rng()));
    // Struct copies, function pointers, recursion, doubles.
    enum { N = 300 };
    struct record *items = malloc(sizeof(struct record) * N);
    for (int i = 0; i < N; i++) {
        items[i].key = rng(); items[i].tag = (uint32_t)rng(); items[i].small = (uint16_t)i;
        memset(items[i].bytes, i, sizeof items[i].bytes);
        items[i].weight = (double)(int64_t)(rng() >> 11) / 3.0 - (double)(uint32_t)i * 1.5e9;
    }
    for (int pass = 0; pass < 3; pass++) {
        sort(items, 0, N - 1, comparators[pass]);
        for (int i = 0; i < N; i += 17) { mix(items[i].key); mix(items[i].small); mix((uint64_t)(int64_t)items[i].weight); mix(items[i].bytes[pass + 3]); }
    }
    double total = 0; float narrow = 0;
    for (int i = 0; i < N; i++) { total += items[i].weight * 0.25; narrow += (float)items[i].small / 7.0f; }
    mix((uint64_t)total); mix((uint64_t)(int64_t)(narrow * 1000.0f)); mix(total > 0); mix((uint64_t)(unsigned)(total / 1e12));
    // Loops the optimiser vectorises.
    uint32_t sum32 = 0; uint16_t sum16 = 0; uint64_t sum64 = 0; uint8_t folded = 0;
    uint16_t *halves = (uint16_t *)buffer; uint32_t *words = (uint32_t *)buffer; uint64_t *quads = (uint64_t *)buffer;
    for (int i = 0; i < 2048; i++) sum16 += halves[i] ^ (uint16_t)(halves[i] >> 3);
    for (int i = 0; i < 1024; i++) sum32 += words[i] * 3 + (words[i] >> 5);
    for (int i = 0; i < 512; i++) sum64 += quads[i] & 0x00ff00ff00ff00ffull;
    for (int i = 0; i < 4096; i++) folded ^= buffer[i];
    for (int i = 0; i < 4000; i++) buffer[i] = buffer[i + 96] ^ buffer[i] ^ 0x5a;
    mix(sum16); mix(sum32); mix(sum64); mix(folded); mix(buffer[1234]); mix(buffer[3999]);
    // Relocated pointer tables and string functions.
    char text[32];
    for (int i = 0; i < 4; i++) { strncpy(text, names[i], sizeof text); mix(strlen(text)); mix((uint8_t)text[0]); mix((uint8_t)text[31]); }
    // Atomics (exclusive load/store).
    for (int i = 0; i < 100; i++) __sync_fetch_and_add(&counter, i);
    mix((uint64_t)__sync_lock_test_and_set(&counter, 5)); mix((uint64_t)counter);
    // Files.
    char path[512]; size_t length = strlen(dir);
    memcpy(path, dir, length); memcpy(path + length, "/sub", 5);
    mix((uint64_t)(mkdir(path, 0700) == 0 || ERRNO == 17));
    memcpy(path + length + 4, "/data.bin", 10);
    int fd = open(path, O_RDWR | O_CREAT | O_TRUNC, 0600);
    mix(fd >= 0); mix((uint64_t)write(fd, buffer, 3000)); close(fd);
    fd = open(path, O_RDWR, 0);
    struct stat info; mix((uint64_t)fstat(fd, &info)); mix((uint64_t)info.st_size);
    uint8_t *again = malloc(3000); mix((uint64_t)read(fd, again, 3000)); close(fd);
    for (int i = 0; i < 3000; i += 111) mix(again[i]);
    memcpy(path + length, "/missing", 9);
    mix((uint64_t)(open(path, O_RDWR, 0) < 0)); mix((uint64_t)ERRNO);
    struct timeval now; gettimeofday(&now, 0); mix(now.tv_sec > 1700000000);
#ifdef __ANDROID__
    void *other = dlopen("libselftest2.so", 0);
    uint64_t (*function)(uint64_t) = (uint64_t (*)(uint64_t))dlsym(other, "twice");
    mix(function ? function(21) : 0);
#else
    mix(42);
#endif
    free(again); free(items); free(buffer);
    return digest;
}
