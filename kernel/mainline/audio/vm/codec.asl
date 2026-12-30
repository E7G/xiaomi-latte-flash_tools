// SPDX-License-Identifier: GPL-2.0-only
DefinitionBlock ("", "SSDT", 2, "LATTE", "CODECTST", 1)
{
    External (\_SB.PCI0, DeviceObj)
    Scope (\_SB.PCI0)
    {
        Device (LPEA)
        {
            Name (_HID, "808622A8")
            Name (_STA, 15)
        }
        Device (I2C2)
        {
            Name (_HID, "LATX0004")
            Device (RTK1)
            {
                Name (_HID, "10EC5659")
                Name (_CID, "10EC5659")
                Name (_UID, One)
                Name (_STA, Zero)
            }
            Device (RTK3)
            {
                Name (_HID, "10EC5659")
                Name (_CID, "10EC5659")
                Name (_UID, 2)
                Name (_STA, 0x0F)
                Name (_CRS, ResourceTemplate ()
                {
                    I2cSerialBus (0x001B, ControllerInitiated, 400000,
                        AddressingMode7Bit, "\\_SB.PCI0.I2C2", 0, ResourceConsumer)
                })
            }
        }
    }
}
