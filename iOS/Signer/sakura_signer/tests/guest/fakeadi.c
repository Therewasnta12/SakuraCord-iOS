// Stand-in for libstoreservicescore.so with the same exported names and calling conventions, so the anisette
// server can be tested without Apple's library.
#include <stdint.h>
#include <stddef.h>
void *malloc(size_t); void *memcpy(void *, const void *, size_t); char *strncpy(char *, const char *, size_t); size_t strlen(const char *);
int open(const char *, int, ...); int close(int); long read(int, void *, size_t); long write(int, const void *, size_t);
void *dlopen(const char *, int); void *dlsym(void *, const char *);
static char directory[512], identifier[16];

static void state_path(char *out) {
    size_t length = strlen(directory);
    memcpy(out, directory, length); memcpy(out + length, "/adi.pb", 8);
}
int kq56gsgHG6(const char *library_dir) {
    char path[600]; size_t length = strlen(library_dir);
    memcpy(path, library_dir, length); memcpy(path + length, "/libCoreADI.so", 15);
    void *handle = dlopen(path, 0);
    return handle && dlsym(handle, "twice") ? 0 : -45001;
}
int nf92ngaK92(const char *path) { strncpy(directory, path, sizeof directory - 1); return 0; }
int Sph98paBcz(const char *id, uint32_t length) { if (length != 16) return -45002; memcpy(identifier, id, 16); return 0; }
int rsegvyrt87(uint64_t dsid, const uint8_t *spim, uint32_t length, uint8_t **cpim, uint32_t *cpim_length, uint32_t *session) {
    if (dsid != (uint64_t)-2) return -45003;
    uint8_t *out = malloc(length + 16);
    memcpy(out, identifier, 16);
    for (uint32_t i = 0; i < length; i++) out[16 + i] = spim[length - 1 - i];
    *cpim = out; *cpim_length = length + 16; *session = 0x1234;
    return 0;
}
int uv5t6nhkui(uint32_t session, const uint8_t *ptm, uint32_t ptm_length, const uint8_t *tk, uint32_t tk_length) {
    if (session != 0x1234) return -45004;
    char path[600]; state_path(path);
    int fd = open(path, 1 | 0x40 | 0x200, 0600);
    if (fd < 0) return -45005;
    write(fd, ptm, ptm_length); write(fd, tk, tk_length); close(fd);
    return 0;
}
int qi864985u0(uint64_t dsid, uint8_t **mid, uint32_t *mid_length, uint8_t **otp, uint32_t *otp_length) {
    char path[600]; state_path(path);
    int fd = open(path, 0, 0);
    if (dsid != (uint64_t)-2 || fd < 0) return -45061;
    uint8_t *otp_data = malloc(256); long count = read(fd, otp_data, 256); close(fd);
    if (count <= 0) return -45061;
    for (long i = 0; i < count; i++) otp_data[i] ^= 0xff;
    uint8_t *machine = malloc(20); memcpy(machine, "MID:", 4); memcpy(machine + 4, identifier, 16);
    *mid = machine; *mid_length = 20; *otp = otp_data; *otp_length = (uint32_t)count;
    return 0;
}
