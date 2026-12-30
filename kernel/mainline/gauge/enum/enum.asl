// SPDX-License-Identifier: GPL-2.0-only
// Diskless 1 GiB Q35 only. Virtual LPSS ranges, never load on hardware.
DefinitionBlock ("", "SSDT", 2, "LATTE", "GUEST", 1)
{
    External (\_SB.PCI0, DeviceObj)
    Scope (\_SB.PCI0)
    {
        Device (PWM1)
        {
            Name (_HID, "80862288")
            Name (_UID, One)
            Name (_CRS, ResourceTemplate () {
                Memory32Fixed (ReadWrite, 0x60000000, 0x1000)
            })
        }
        Device (PWM2)
        {
            Name (_HID, "80862289")
            Name (_UID, 2)
            Name (_CRS, ResourceTemplate () {
                Memory32Fixed (ReadWrite, 0x60001000, 0x1000)
            })
        }
        Device (I2C3)
        {
            Name (_HID, "LATX0003")
        }
        Device (I2C1)
        {
            Name (_HID, "LATX0002")
            Name (OSID, One)
            Device (ANF1)
            {
                Name (_HID, "TXN27520")
                Name (_CID, "TXN27520")
                Name (_CRS, ResourceTemplate () {
                    I2cSerialBus (0x0055, ControllerInitiated, 400000,
                        AddressingMode7Bit, "\\_SB.PCI0.I2C1", 0, ResourceConsumer, ,)
                    GpioInt (Level, ActiveLow, Shared, PullDefault, 0,
                        "\\_SB.GPO3", 0, ResourceConsumer, ,) { 0x0034 }
                })
                Method (_STA, 0, NotSerialized)
                {
                    If (OSID != One) { Return (0x0F) }
                    Return (Zero)
                }
            }
        }
    }
}
