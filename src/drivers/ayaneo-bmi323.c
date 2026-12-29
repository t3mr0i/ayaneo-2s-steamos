// SPDX-License-Identifier: GPL-2.0
/*
 * Motion sensor of a SuiPlay0X1 that runs the firmware of the AYANEO 2S.
 *
 * The two devices are nearly the same, but the SuiPlay0X1 has a Bosch BMI323. Its own firmware announces it as BOSC0200, which
 * Linux' driver for that chip knows. The firmware of the 2S announces a BMI0160 in the same place. The drivers for that name
 * cannot talk to a BMI323 and read only zeros.
 *
 * This connects that name with the chip driver Linux already has (bmi323_core), after asking the chip who it is. A chip that
 * is no BMI323 is only read from, never written to.
 *
 * Derived from drivers/iio/imu/bmi323/bmi323_i2c.c in Linux 7.2.15, Copyright (C) 2023 Jagath Jog J <jagathjog1996@gmail.com>
 */

#include <linux/acpi.h>
#include <linux/delay.h>
#include <linux/i2c.h>
#include <linux/ktime.h>
#include <linux/module.h>
#include <linux/regmap.h>

#define DUMMY		2	/* the chip puts two empty bytes in front of every answer */
#define REG_CHIP_ID	0x00
#define CHIP_ID		0x43
#define REG_ERROR	0x01	/* the core reads it before every value */
#define LASTING		0x61	/* its flags that stay: out of order, acceleration or rotation set up wrong */
#define REG_ACCEL_X	0x03	/* acceleration x y z, then rotation x y z */
#define REG_GYRO_X	0x06
#define REG_GYRO_Z	0x08
#define REG_FEATURE	0x42	/* counts its address up with every access */
#define REG_MAX		0x7f
#define LONGEST		2048	/* the chip's whole buffer */
#define HOLD_US		4000
#define TRIES		3
#define SLOWEST		8	/* the pause between questions doubles up to 2^8 times HOLD_US, about a second */
#define GIVE_UP		64	/* that many questions without an answer, about a minute */

int bmi323_core_probe(struct device *dev);	/* its header is not among the installed kernel headers */

struct aya_imu {
	struct i2c_client *i2c;
	ktime_t hold_until;
	int failed;		/* questions in a row without an answer */
	u8 values[2 * (REG_GYRO_Z - REG_ERROR + 1)];
	u8 answer[DUMMY + LONGEST];
};

/*
 * Sometimes a single transfer fails, seen shortly after sleep as "lost arbitration" and "spurious STOP detected". So this asks
 * again. The chip's buffer is the exception, because what was read from it is gone.
 */
static int aya_imu_ask(struct aya_imu *imu, u8 reg, void *to, size_t size)
{
	struct i2c_msg msgs[2] = {
		{ .addr = imu->i2c->addr, .flags = imu->i2c->flags, .len = 1, .buf = &reg },
		{ .addr = imu->i2c->addr, .flags = imu->i2c->flags | I2C_M_RD, .len = DUMMY + size, .buf = imu->answer },
	};
	int tries = size > sizeof(imu->values) ? 1 : TRIES;

	if (size > LONGEST)
		return -EINVAL;
	while (i2c_transfer(imu->i2c->adapter, msgs, ARRAY_SIZE(msgs)) != ARRAY_SIZE(msgs)) {
		if (!--tries)
			return -EIO;
		usleep_range(500, 1000);
	}
	memcpy(to, imu->answer + DUMMY, size);
	return 0;
}

/*
 * InputPlumber asks for each of the six values 400 times a second, and the core looks at the error register every time. As single
 * questions that is 4800 transfers a second. So one transfer fetches all of them, and the answer holds for 4 ms. The chip has
 * new values every 5 ms. The lock of the regmap protects all of this.
 *
 * InputPlumber gives up on a sensor after one error, and motion control is gone until the next restart. So a longer disturbance
 * looks like a device that is held still: the last acceleration, and no rotation, because the last one would turn the picture for
 * ever. The chip is asked again after 8 ms, then ever more slowly. After about a minute the error gets through, and nobody
 * keeps asking a chip that is gone.
 *
 * The core makes an error of every flag in the error register. Those of the feature engine, which nobody uses here, and of the bus
 * (I3C, which a disturbed transfer can look like) are gone after one look and say nothing about the values, so they stay in here.
 */
static int aya_imu_read(void *context, const void *reg_buf, size_t reg_size, void *val_buf, size_t val_size)
{
	struct aya_imu *imu = context;
	u8 reg = *(const u8 *)reg_buf;
	int ret;

	if (val_size != 2 || !(reg == REG_ERROR || (reg >= REG_ACCEL_X && reg <= REG_GYRO_Z)))
		return aya_imu_ask(imu, reg, val_buf, val_size);

	if (ktime_after(ktime_get(), imu->hold_until)) {
		ret = aya_imu_ask(imu, REG_ERROR, imu->values, sizeof(imu->values));
		if (!ret) {
			imu->failed = 0;
			imu->values[0] &= LASTING;
			imu->values[1] = 0;
		} else if (imu->failed == GIVE_UP) {
			return ret;
		} else {
			if (!imu->failed++)
				dev_warn_ratelimited(&imu->i2c->dev, "the motion sensor does not answer, motion pauses\n");
			memset(imu->values + 2 * (REG_GYRO_X - REG_ERROR), 0, 6);
		}
		imu->hold_until = ktime_add_us(ktime_get(), HOLD_US << min(imu->failed, SLOWEST));
	}
	memcpy(val_buf, imu->values + 2 * (reg - REG_ERROR), 2);
	return 0;
}

static int aya_imu_write(void *context, const void *data, size_t count)
{
	struct aya_imu *imu = context;
	const u8 *bytes = data;
	int ret, tries = bytes[0] == REG_FEATURE ? 1 : TRIES;

	imu->hold_until = 0;
	while ((ret = i2c_smbus_write_i2c_block_data(imu->i2c, bytes[0], count - 1, bytes + 1)) && --tries)
		usleep_range(500, 1000);
	return ret;
}

static const struct regmap_bus aya_imu_bus = {
	.read = aya_imu_read,
	.write = aya_imu_write,
};

static const struct regmap_config aya_imu_regmap = {
	.reg_bits = 8,
	.val_bits = 16,
	.max_register = REG_MAX,
	.val_format_endian = REGMAP_ENDIAN_LITTLE,
};

static int aya_imu_probe(struct i2c_client *i2c)
{
	struct device *dev = &i2c->dev;
	struct regmap *regmap;
	struct aya_imu *imu;
	u8 id[2];
	int ret;

	imu = devm_kzalloc(dev, sizeof(*imu), GFP_KERNEL);
	if (!imu)
		return -ENOMEM;
	imu->i2c = i2c;
	imu->failed = GIVE_UP;	/* before the first answer there is nothing to show instead */

	ret = aya_imu_ask(imu, REG_CHIP_ID, id, sizeof(id));
	if (ret)
		return dev_err_probe(dev, ret, "the motion sensor does not answer\n");
	if (id[0] != CHIP_ID)
		return dev_err_probe(dev, -ENODEV, "the motion sensor is no BMI323, it answers 0x%02x\n", id[0]);

	regmap = devm_regmap_init(dev, &aya_imu_bus, imu, &aya_imu_regmap);
	if (IS_ERR(regmap))
		return dev_err_probe(dev, PTR_ERR(regmap), "no regmap\n");

	return bmi323_core_probe(dev);
}

static const struct acpi_device_id aya_imu_acpi[] = {
	{ "BMI0160" },
	{ }
};
MODULE_DEVICE_TABLE(acpi, aya_imu_acpi);

static struct i2c_driver aya_imu_driver = {
	.driver = {
		.name = "ayaneo-bmi323",
		.acpi_match_table = aya_imu_acpi,
	},
	.probe = aya_imu_probe,
};
module_i2c_driver(aya_imu_driver);

MODULE_DESCRIPTION("Bosch BMI323 motion sensor behind the firmware of the AYANEO 2S");
MODULE_AUTHOR("ayaneo-2s-steamos");
MODULE_LICENSE("GPL");
MODULE_VERSION("3");	/* a new number has it built again where an older one is installed */
MODULE_IMPORT_NS("IIO_BMI323");
