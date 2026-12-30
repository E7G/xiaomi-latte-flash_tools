// SPDX-License-Identifier: GPL-2.0-only
DefinitionBlock ("", "SSDT", 2, "LATTE", "PANELVM", 1)
{
    External (\_SB.PCI0, DeviceObj)
    Scope (\_SB.PCI0)
    {
        Device (I2C2)
        {
            Name (_HID, "LATX0003")
            Device (BL01)
            {
                Name (_HID, "LP855600")
                Name (_CID, "LP855600")
                Name (_UID, One)
                Name (_STA, Zero)
                Name (_CRS, ResourceTemplate ()
                {
                    I2cSerialBusV2 (0x002C, ControllerInitiated, 400000,
                        AddressingMode7Bit, "\\_SB.PCI0.I2C2", 0, ResourceConsumer, , Exclusive)
                })
            }
            Device (BL02)
            {
                Name (_HID, "LP855600")
                Name (_CID, "LP855600")
                Name (_UID, 2)
                Name (_STA, 0x0F)
                Name (_CRS, ResourceTemplate ()
                {
                    I2cSerialBusV2 (0x002C, ControllerInitiated, 400000,
                        AddressingMode7Bit, "\\_SB.PCI0.I2C2", 0, ResourceConsumer, , Exclusive)
                })
            }
        }
    }
}
