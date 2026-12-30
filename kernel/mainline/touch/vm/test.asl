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
            Device (TCH0)
            {
                Name (_HID, "FTSC1000")
                Name (_CID, "PNP0C50")
                Name (_STA, Zero)
            }
        }
    }
}
