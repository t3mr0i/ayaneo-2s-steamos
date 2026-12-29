/* Just enough of the kernel to run src/drivers/ayaneo-bmi323.c as a normal program, with a fake chip behind the bus.
 * Without libc headers, SteamOS has none. */
#include <stddef.h>
extern void *calloc(size_t, size_t);
extern void *memcpy(void *, const void *, size_t);
extern void *memset(void *, int, size_t);
typedef unsigned char u8;
typedef unsigned short u16;
typedef long long ktime_t;
#define ENODEV 19
#define EIO 5
#define ENOMEM 12
#define EINVAL 22
#define GFP_KERNEL 0
#define I2C_M_RD 1
#define min(a, b) ((a) < (b) ? (a) : (b))
#define ARRAY_SIZE(a) ((int)(sizeof(a) / sizeof((a)[0])))
#define IS_ERR(p) ((unsigned long)(p) > -4096UL)
#define PTR_ERR(p) ((long)(p))
#define MODULE_DEVICE_TABLE(a, b)
#define MODULE_DESCRIPTION(a)
#define MODULE_AUTHOR(a)
#define MODULE_LICENSE(a)
#define MODULE_VERSION(a)
#define MODULE_IMPORT_NS(a)
#define dev_err_probe(dev, err, ...) ((void)(dev), (int)(err))
#define dev_warn_ratelimited(dev, ...) ((void)(dev), g_warned++)
struct device { int x; };
struct i2c_adapter { int x; };
struct i2c_client { struct device dev; u16 addr, flags; struct i2c_adapter *adapter; };
struct i2c_msg { u16 addr, flags, len; u8 *buf; };
struct acpi_device_id { const char *id; };
struct i2c_driver { struct { const char *name; const struct acpi_device_id *acpi_match_table; } driver; int (*probe)(struct i2c_client *); };
struct regmap { int x; };
enum { REGMAP_ENDIAN_LITTLE = 2 };
struct regmap_bus { int (*read)(void *, const void *, size_t, void *, size_t); int (*write)(void *, const void *, size_t); };
struct regmap_config { int reg_bits, val_bits, max_register, val_format_endian; };

int g_asked, g_written, g_core, g_broken, g_failed, g_warned, g_us;   /* g_broken: that many transfers fail */
u16 g_regs[128];
static struct i2c_adapter adapter;
static struct i2c_client client = { .addr = 0x68, .adapter = &adapter };
static const struct regmap_bus *bus;
static void *bus_context;

static inline ktime_t ktime_get(void) { return g_us * 1000LL; }
static inline ktime_t ktime_add_us(ktime_t t, long us) { return t + us * 1000; }
static inline void usleep_range(int from, int to) { g_us += to; }
static inline int ktime_after(ktime_t a, ktime_t b) { return a > b; }
static inline void *devm_kzalloc(struct device *dev, size_t size, int flags) { return calloc(1, size); }
static int i2c_transfer(struct i2c_adapter *a, struct i2c_msg *m, int n) {
    if (g_broken) { g_broken--; g_failed++; return -121; }
    if (n != 2 || m[0].len != 1 || m[0].flags & I2C_M_RD || !(m[1].flags & I2C_M_RD)) return -22;
    g_asked++;
    for (int i = 0; i < m[1].len; i++) m[1].buf[i] = i < 2 ? 0 : ((u8 *)g_regs)[(m[0].buf[0] * 2 + i - 2) % 256];
    return n;
}
static int i2c_smbus_write_i2c_block_data(struct i2c_client *c, u8 reg, u8 len, const u8 *v) {
    if (g_broken) { g_broken--; g_failed++; return -121; }
    g_written++; g_regs[reg] = v[0] | v[1] << 8; return 0;
}
static struct regmap *devm_regmap_init(struct device *dev, const struct regmap_bus *b, void *context, const struct regmap_config *c) {
    static struct regmap map; bus = b; bus_context = context; return &map;
}
int bmi323_core_probe(struct device *dev) { g_core++; return 0; }
int mock_read(u8 reg, void *to, size_t size) { return bus->read(bus_context, &reg, 1, to, size); }
int mock_write(u8 reg, u16 v) { u8 b[3] = { reg, v & 255, v >> 8 }; return bus->write(bus_context, b, 3); }
#define module_i2c_driver(d) int mock_start(void) { return d.probe(&client); }
