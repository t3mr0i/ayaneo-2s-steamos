# Driver sources

Unchanged copies, so that building needs no other server than Valve's. Both are GPL-2.0-or-later, not MIT like the rest of this project.

| File | From | SHA-256 |
|---|---|---|
| `ayaneo-platform.c` | [ShadowBlip/ayaneo-platform](https://github.com/ShadowBlip/ayaneo-platform/blob/eb849d5deabe70fde004f67349fa281af322a499/ayaneo-platform.c), commit `eb849d5` | `86da6d57233eeb7e415645c047c0b4a7b96db9b7645812b149d67e4e68f8c9c7` |
| `ayaneo-ec.c` | [Linux 7.2.15](https://github.com/gregkh/linux/blob/v7.2.15/drivers/platform/x86/ayaneo-ec.c), the version in SteamOS 3.9 | `aa534eecedab93bd0e9f7c79fd85985f9c2e1d6bb531bf1dc647d6f6b016068d` |

`../ayaneo-ec-2s.patch` adds the charge limit for the 2S to the second one while it is built. The third driver, `acpi_call`, comes as source from Valve's own package.
