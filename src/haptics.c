/* haptics.c: reshapes rumble commands for the HD linear motor of the AYANEO 2S.
 * Loaded with LD_PRELOAD into the InputPlumber service only, where it sits in front of the ioctl EVIOCSFF.
 * It touches the built-in controller only (USB port PHYS). Everything else passes through unchanged.
 * Setting: the file CONF holds five percentages "A B K M G" and is read again for every command:
 *   A, B = upper limit of channel A (strong) and B (weak)   K = strength of short clicks, 0 = reshape nothing
 *   M = share of B that also goes to A                      G = overall gain of the driver
 * If the file is missing or broken, nothing is reshaped.
 * Second job: motion control in the units of a Steam Deck, see the end of this file.
 * Written without libc headers because SteamOS does not ship them. x86_64 only. */
#ifndef PHYS
#define PHYS "usb-0000:c4:00.3-4/input0"
#endif
#ifndef CONF
#define CONF "/etc/ayaneo-haptics/level"
#endif
#define EVIOCSFF 0x40304580UL
#define EVIOCGPHYS64 0x80404507UL
#define FF_RUMBLE 0x50
#define FLOOR 18     /* percent, below this the motor does not start */
#define CLICK_MS 20
typedef unsigned short u16;
struct effect { u16 type; short id; u16 direction, button, interval, length, delay, pad, strong, weak; char rest[28]; };
struct event { long sec, usec; u16 type, code; int value; };
_Static_assert(sizeof(struct effect) == 48 && sizeof(struct event) == 24, "layout");
extern long syscall(long, ...);   /* 0 read, 1 write, 2 open, 3 close, 16 ioctl, 228 clock_gettime */

static int read_level(unsigned *w) {
    char b[64]; long fd = syscall(2L, CONF, 0x80000L, 0L), n;
    if (fd < 0) return 0;
    n = syscall(0L, fd, b, (long)sizeof b); syscall(3L, fd);
    int z = 0, in = 0; unsigned v = 0;
    for (long i = 0; i <= n && z < 5; i++) {
        char c = i < n ? b[i] : ' ';
        if (c >= '0' && c <= '9') { v = v * 10 + (unsigned)(c - '0'); in = 1; if (v > 100) return 0; }
        else if (in) { w[z++] = v; v = 0; in = 0; }
    }
    return z == 5;
}
static int built_in(int fd) {
    char p[64]; const char *s = PHYS; long n = syscall(16L, (long)fd, EVIOCGPHYS64, p);
    if (n <= 0) return 0;
    for (long i = 0; i < n; i++) { if (p[i] != s[i]) return 0; if (!p[i]) return 1; }
    return 0;
}
static u16 sustained(unsigned long x, unsigned long max) {
    if (x < 1311 || !max) return 0;                 /* below 2 % stays silent */
    unsigned long floor = max < FLOOR ? max : FLOOR;
    return (u16)((65535 * floor + x * (max - floor)) / 100);
}
static u16 click(unsigned long x, unsigned long k) {
    if (!x) return 0;
    unsigned long n = x * 250 / 65535; if (n > 100) n = 100;
    return (u16)(65535 * (k * (60 + n * 40 / 100) / 100) / 100);
}
static void set_gain(int fd, unsigned g, int fresh) {
    static long last; static unsigned old = 999; long t[2] = {0, 0};
    syscall(228L, 1L, t);
    if (!fresh && g == old && t[0] - last < 2) return;
    struct event e = {0, 0, 0x15, 0x60, (int)(65535 * g / 100)};
    if (syscall(1L, (long)fd, &e, (long)sizeof e) == (long)sizeof e) { old = g; last = t[0]; }
}
int ioctl(int fd, unsigned long req, void *arg) {
    unsigned w[5];
    struct effect *orig = arg, e;
    if ((req & 0xffffffffUL) != EVIOCSFF || !arg || orig->type != FF_RUMBLE || !read_level(w) || !built_in(fd))
        return (int)syscall(16L, (long)fd, req, arg);
    set_gain(fd, w[4], orig->id == -1);
    if (!w[2]) return (int)syscall(16L, (long)fd, req, arg);
    e = *orig;
    if (e.interval == 25 && (e.length == 50 || e.length == 150)) {   /* InputPlumber: tick 50 ms, click 150 ms */
        unsigned long k = e.length == 150 ? w[2] : w[2] * 75 / 100;
        e.strong = click(orig->strong, k); e.weak = click(orig->weak, k); e.length = CLICK_MS;
    } else {
        unsigned long s = orig->strong, l = orig->weak, to_b = s * 60 / 100, to_a = l * w[3] / 100;
        e.strong = sustained(s > to_a ? s : to_a, w[0]);
        e.weak = sustained(l > to_b ? l : to_b, w[1]);
    }
    int r = (int)syscall(16L, (long)fd, req, &e);
    orig->id = e.id;
    return r;
}

/* Motion. A Steam Deck reports acceleration as 16384 per g and rotation as 32768 per 2000 degrees a second. InputPlumber before
 * 0.82 writes m/s2 and 12 times the degrees a second into the same fields. So gravity arrives as 10 instead of 16384, and turning
 * comes out a quarter too slow. It asks libiio once at the start for the factor of each axis, and here the answer gets the right
 * unit. Version 0.82 converts by itself and no longer uses libiio, so nothing calls this any more. */
enum { ACCEL = 3, ROTATION = 4 };   /* enum iio_chan_type */
extern void *dlsym(void *, const char *);
int iio_channel_attr_read_double(const void *channel, const char *name, double *value) {
    int (*next)(const void *, const char *, double *) = dlsym((void *)-1L, "iio_channel_attr_read_double");
    int (*type)(const void *) = dlsym((void *)-1L, "iio_channel_get_type"), r;
    if (!next) return -38;   /* ENOSYS */
    r = next(channel, name, value);
    if (r < 0 || !type || !name) return r;
    for (int i = 0; i < 6; i++) if (name[i] != "scale"[i]) return r;
    switch (type(channel)) {
        case ACCEL: *value *= 16384 / 9.80665; break;
        case ROTATION: *value *= 32768 / (2000 * 12.0); break;
    }
    return r;
}
