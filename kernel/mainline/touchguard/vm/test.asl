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
        Device (I2C2) { Name (_HID, "LATX0004") }
        Device (I2C6)
        {
            Name (_HID, "LATX0001")
            Name (_UID, One)
            Device (TCSE)
            {
                Name (_HID, "ATML1000")
                Name (_CID, "PNP0C50")
                Name (_STA, Zero)
                Name (_CRS, ResourceTemplate ()
                {
                    I2cSerialBus (0x004B, ControllerInitiated, 0x0019F0A0,
                        AddressingMode7Bit, "\\_SB.PCI0.I2C6", 0, ResourceConsumer)
                    GpioInt (Level, ActiveLow, Shared, PullDefault, 0,
                        "\\_SB.GPO3", 0, ResourceConsumer, ,) { 77 }
                    GpioIo (Exclusive, PullDefault, 0, 0, IoRestrictionOutputOnly,
                        "\\_SB.GPO1", 0, ResourceConsumer, ,) { 20 }
                })
            }
            Device (TCSC)
            {
                Name (_HID, "FTSC0001")
                Name (_STA, Zero)
            }
            Device (TCSD)
            {
                Name (_HID, "FTSC1000")
                Name (_CID, "PNP0C50")
                Name (_STA, Zero)
                Name (_CRS, ResourceTemplate ()
                {
                    I2cSerialBus (0x0038, ControllerInitiated, 400000,
                        AddressingMode7Bit, "\\_SB.PCI0.I2C6", 0, ResourceConsumer)
                    GpioInt (Level, ActiveLow, Shared, PullDefault, 0,
                        "\\_SB.GPO3", 0, ResourceConsumer, ,) { 77 }
                    GpioIo (Shared, PullDefault, 0, 0, IoRestrictionOutputOnly,
                        "\\_SB.GPO1", 0, ResourceConsumer, ,) { 20 }
                })
            }
        }
    }
    Scope (\_SB) {
        Device (GPO0) { Name (_HID, "INT33FF") Name (_UID, 1) }
        Device (GPO1) { Name (_HID, "INT33FF") Name (_UID, 2) }
        Device (GPO2) { Name (_HID, "INT33FF") Name (_UID, 3) }
        Device (GPO3) { Name (_HID, "INT33FF") Name (_UID, 4) }
    }
}
