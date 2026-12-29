/* Stands in for libiio in test_haptics.py. The "channel" is simply its type: 3 acceleration, 4 rotation, 9 temperature, 5 broken.
 * The factors are those of a BMI323 at 8 g and 2000 degrees a second. Without libc headers, SteamOS has none. */
extern int strcmp(const char *, const char *);
int iio_channel_get_type(const void *channel) { return (int)(long)channel; }
int iio_channel_attr_read_double(const void *channel, const char *name, double *value) {
    if ((long)channel == 5) return -22;
    *value = strcmp(name, "scale") ? 200 : (long)channel == 3 ? 0.002394 : (long)channel == 4 ? 0.001065 : 0.5;
    return 0;
}
