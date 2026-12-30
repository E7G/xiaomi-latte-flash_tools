// SPDX-License-Identifier: GPL-2.0-only
DefinitionBlock ("", "SSDT", 2, "LATTE", "TESTONLY", 1)
{
    External (\_SB.PCI0, DeviceObj)
    Scope (\_SB.PCI0)
    {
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
}
