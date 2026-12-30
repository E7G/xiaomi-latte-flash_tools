// SPDX-License-Identifier: GPL-2.0-only
DefinitionBlock ("", "SSDT", 2, "LATTE", "UARTTEST", 1)
{
    External (\_SB.PCI0, DeviceObj)
    Scope (\_SB.PCI0)
    {
        Device (URT1)
        {
            Name (_HID, "LATX0002")
            Device (BTH1)
            {
                Name (_HID, "BCM2E9C")
                Name (_STA, Zero)
                Name (_CRS, ResourceTemplate ()
                {
                    UartSerialBusV2 (115200, DataBitsEight, StopBitsOne,
                        0x00, LittleEndian, ParityTypeNone, FlowControlHardware,
                        64, 64, "\\_SB.PCI0.URT1", 0, ResourceConsumer, , Exclusive)
                })
            }
        }
    }
}
