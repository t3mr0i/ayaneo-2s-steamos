/* Replaces syscall() so src/haptics.c can be tested without a controller.
 * fd 77 = built-in controller, fd 78 = some other controller. Records what would reach the driver. x86_64 only. */
#define RAW(n, a, b, c) ({ long r; __asm__ volatile("syscall" : "=a"(r) : "a"(n), "D"(a), "S"(b), "d"(c) : "rcx", "r11", "memory"); r; })
int g_count, g_kind[64], g_gain[64], g_error;
unsigned short g_effect[64][24];
extern int *__errno_location(void);
long syscall(long n, long a, long b, long c) {
    if (n == 16 && (a == 77 || a == 78)) {
        if ((unsigned)b == 0x80404507u) {
            const char *s = a == 77 ? "usb-0000:c4:00.3-4/input0" : "usb-0000:c4:00.3-3/input0";
            int i = 0; do ((char *)c)[i] = s[i]; while (s[i++]);
            return i;
        }
        g_kind[g_count] = 1;
        for (int i = 0; i < 24; i++) g_effect[g_count][i] = ((unsigned short *)c)[i];
        g_count++;
        if (g_error) { *__errno_location() = g_error; return -1; }
        if ((short)((unsigned short *)c)[1] == -1) ((unsigned short *)c)[1] = 5;
        return 0;
    }
    if (n == 1 && (a == 77 || a == 78)) { g_kind[g_count] = 2; g_gain[g_count] = *(int *)(b + 20); g_count++; return c; }
    long r = RAW(n, a, b, c);
    if (r < 0 && r > -4096) { *__errno_location() = -r; return -1; }
    return r;
}
