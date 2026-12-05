/*++

Module Name:

    axfb.c

Abstract:

    Video miniport for axfb, our own dumb PCI framebuffer (axpcore axfb.hh):
    PCI 4158:4642, BAR0 = linear framebuffer, BAR1 = registers.  No VGA, no
    BIOS, no engine : GDI draws everything through framebuf.dll.

    Structure follows the NT 4.0 DDK miniport samples (dell_dgx for the
    framebuffer IOCTLs, s3 for finding a PCI device).

Environment:

    Kernel mode

--*/

#include "dderror.h"
#include "devioctl.h"
#include "miniport.h"
#include "ntddvdeo.h"
#include "video.h"

#define AXFB_VENDOR     0x4158
#define AXFB_DEVICE     0x4642
#define AXFB_ID         0x41584642

#define AXFB_REG_ID       0x00
#define AXFB_REG_VRAMSIZE 0x04
#define AXFB_REG_WIDTH    0x08
#define AXFB_REG_HEIGHT   0x0c
#define AXFB_REG_BPP      0x10
#define AXFB_REG_STRIDE   0x14
#define AXFB_REG_ENABLE   0x18
#define AXFB_REG_PALIDX   0x1c
#define AXFB_REG_PALDATA  0x20

typedef struct _AXFB_MODE {
    ULONG Width;
    ULONG Height;
    ULONG Bpp;
} AXFB_MODE;

static AXFB_MODE AxfbModes[] = {
    {  640, 480,  8 }, {  800, 600,  8 }, { 1024, 768,  8 },
    {  640, 480, 16 }, {  800, 600, 16 }, { 1024, 768, 16 },
    {  640, 480, 32 }, {  800, 600, 32 }, { 1024, 768, 32 },
};

#define AXFB_NUM_MODES (sizeof(AxfbModes) / sizeof(AxfbModes[0]))

typedef struct _HW_DEVICE_EXTENSION {
    PHYSICAL_ADDRESS FbPhysical;
    ULONG FbLength;
    PUCHAR Regs;
    ULONG CurrentMode;
} HW_DEVICE_EXTENSION, *PHW_DEVICE_EXTENSION;

VP_STATUS AxfbFindAdapter(PVOID, PVOID, PWSTR, PVIDEO_PORT_CONFIG_INFO, PUCHAR);
BOOLEAN AxfbInitialize(PVOID);
BOOLEAN AxfbStartIO(PVOID, PVIDEO_REQUEST_PACKET);

static VOID
AxfbWrite(PHW_DEVICE_EXTENSION hw, ULONG off, ULONG v)
{
    VideoPortWriteRegisterUlong((PULONG)(hw->Regs + off), v);
}

static ULONG
AxfbRead(PHW_DEVICE_EXTENSION hw, ULONG off)
{
    return VideoPortReadRegisterUlong((PULONG)(hw->Regs + off));
}

static VOID
AxfbFillMode(ULONG i, PVIDEO_MODE_INFORMATION m)
{
    AXFB_MODE *a = &AxfbModes[i];

    VideoPortZeroMemory(m, sizeof(VIDEO_MODE_INFORMATION));
    m->Length = sizeof(VIDEO_MODE_INFORMATION);
    m->ModeIndex = i;
    m->VisScreenWidth = a->Width;
    m->VisScreenHeight = a->Height;
    m->ScreenStride = a->Width * (a->Bpp / 8);
    m->NumberOfPlanes = 1;
    m->BitsPerPlane = a->Bpp;
    m->Frequency = 60;
    m->XMillimeter = 320;
    m->YMillimeter = 240;
    m->VideoMemoryBitmapWidth = a->Width;
    m->VideoMemoryBitmapHeight = a->Height;
    m->AttributeFlags = VIDEO_MODE_COLOR | VIDEO_MODE_GRAPHICS;
    if (a->Bpp == 8) {
        m->NumberRedBits = 8;
        m->NumberGreenBits = 8;
        m->NumberBlueBits = 8;
        m->AttributeFlags |= VIDEO_MODE_PALETTE_DRIVEN | VIDEO_MODE_MANAGED_PALETTE;
    } else if (a->Bpp == 16) {
        m->NumberRedBits = 5;
        m->NumberGreenBits = 6;
        m->NumberBlueBits = 5;
        m->RedMask = 0xf800;
        m->GreenMask = 0x07e0;
        m->BlueMask = 0x001f;
    } else {
        m->NumberRedBits = 8;
        m->NumberGreenBits = 8;
        m->NumberBlueBits = 8;
        m->RedMask = 0xff0000;
        m->GreenMask = 0x00ff00;
        m->BlueMask = 0x0000ff;
    }
}

ULONG
DriverEntry(PVOID Context1, PVOID Context2)
{
    VIDEO_HW_INITIALIZATION_DATA hwInitData;

    VideoPortZeroMemory(&hwInitData, sizeof(VIDEO_HW_INITIALIZATION_DATA));
    hwInitData.HwInitDataSize = sizeof(VIDEO_HW_INITIALIZATION_DATA);
    hwInitData.HwFindAdapter = AxfbFindAdapter;
    hwInitData.HwInitialize = AxfbInitialize;
    hwInitData.HwInterrupt = NULL;
    hwInitData.HwStartIO = AxfbStartIO;
    hwInitData.HwDeviceExtensionSize = sizeof(HW_DEVICE_EXTENSION);
    hwInitData.AdapterInterfaceType = PCIBus;

    return VideoPortInitialize(Context1, Context2, &hwInitData, NULL);
}

VP_STATUS
AxfbFindAdapter(PVOID HwDeviceExtension, PVOID HwContext, PWSTR ArgumentString,
                PVIDEO_PORT_CONFIG_INFO ConfigInfo, PUCHAR Again)
{
    PHW_DEVICE_EXTENSION hw = HwDeviceExtension;
    VIDEO_ACCESS_RANGE ranges[2];
    USHORT vendor = AXFB_VENDOR;
    USHORT device = AXFB_DEVICE;
    ULONG slot = 0;
    ULONG i, fb = 0, regs = 1;
    VP_STATUS status;

    *Again = FALSE;
    if (ConfigInfo->Length < sizeof(VIDEO_PORT_CONFIG_INFO)) {
        return ERROR_INVALID_PARAMETER;
    }

    VideoPortZeroMemory(ranges, sizeof(ranges));
    status = VideoPortGetAccessRanges(hw, 0, NULL, 2, ranges, &vendor, &device, &slot);
    if (status != NO_ERROR) {
        VideoDebugPrint((0, "axfb: no device (%x)\n", status));
        return status;
    }

    /* the framebuffer is the big one */
    for (i = 0; i < 2; i++) {
        VideoDebugPrint((0, "axfb: range %d : %08x len %x io %d\n", i,
                         ranges[i].RangeStart.LowPart, ranges[i].RangeLength,
                         ranges[i].RangeInIoSpace));
    }
    if (ranges[1].RangeLength > ranges[0].RangeLength) {
        fb = 1;
        regs = 0;
    }

    hw->Regs = VideoPortGetDeviceBase(hw, ranges[regs].RangeStart,
                                      ranges[regs].RangeLength,
                                      ranges[regs].RangeInIoSpace);
    if (hw->Regs == NULL) {
        return ERROR_INVALID_PARAMETER;
    }
    if (AxfbRead(hw, AXFB_REG_ID) != AXFB_ID) {
        VideoDebugPrint((0, "axfb: bad ID %08x\n", AxfbRead(hw, AXFB_REG_ID)));
        VideoPortFreeDeviceBase(hw, hw->Regs);
        return ERROR_DEV_NOT_EXIST;
    }

    hw->FbPhysical = ranges[fb].RangeStart;
    hw->FbLength = AxfbRead(hw, AXFB_REG_VRAMSIZE);
    hw->CurrentMode = 0;

    /* no VGA, no VDM */
    ConfigInfo->VdmPhysicalVideoMemoryAddress.LowPart = 0;
    ConfigInfo->VdmPhysicalVideoMemoryAddress.HighPart = 0;
    ConfigInfo->VdmPhysicalVideoMemoryLength = 0;
    ConfigInfo->HardwareStateSize = 0;

    VideoDebugPrint((0, "axfb: slot %d fb %08x (%x bytes) regs %08x\n", slot,
                     hw->FbPhysical.LowPart, hw->FbLength,
                     ranges[regs].RangeStart.LowPart));
    return NO_ERROR;
}

BOOLEAN
AxfbInitialize(PVOID HwDeviceExtension)
{
    return TRUE;
}

BOOLEAN
AxfbStartIO(PVOID HwDeviceExtension, PVIDEO_REQUEST_PACKET RequestPacket)
{
    PHW_DEVICE_EXTENSION hw = HwDeviceExtension;
    VP_STATUS status = NO_ERROR;
    ULONG i;

    switch (RequestPacket->IoControlCode) {

    case IOCTL_VIDEO_MAP_VIDEO_MEMORY: {
        PVIDEO_MEMORY_INFORMATION mi;
        /* GDI (framebuf.dll) touches the frame buffer with plain loads and
         * stores, so on Alpha it must be mapped dense (the DDK s3 sample
         * does the same : PhysicalFrameIoSpace = 4) */
#if defined(_ALPHA_)
        ULONG inIo = VIDEO_MEMORY_SPACE_DENSE;
#else
        ULONG inIo = 0;
#endif
        ULONG len = hw->FbLength;

        if (RequestPacket->OutputBufferLength < sizeof(VIDEO_MEMORY_INFORMATION) ||
            RequestPacket->InputBufferLength < sizeof(VIDEO_MEMORY)) {
            status = ERROR_INSUFFICIENT_BUFFER;
            break;
        }
        RequestPacket->StatusBlock->Information = sizeof(VIDEO_MEMORY_INFORMATION);
        mi = RequestPacket->OutputBuffer;
        mi->VideoRamBase = ((PVIDEO_MEMORY)(RequestPacket->InputBuffer))->RequestedVirtualAddress;
        status = VideoPortMapMemory(hw, hw->FbPhysical, &len, &inIo, &(mi->VideoRamBase));
        mi->VideoRamLength = hw->FbLength;
        mi->FrameBufferBase = mi->VideoRamBase;
        mi->FrameBufferLength = AxfbModes[hw->CurrentMode].Height *
            AxfbModes[hw->CurrentMode].Width * (AxfbModes[hw->CurrentMode].Bpp / 8);
        break;
    }

    case IOCTL_VIDEO_UNMAP_VIDEO_MEMORY:
        if (RequestPacket->InputBufferLength < sizeof(VIDEO_MEMORY)) {
            status = ERROR_INSUFFICIENT_BUFFER;
            break;
        }
        status = VideoPortUnmapMemory(hw,
                    ((PVIDEO_MEMORY)(RequestPacket->InputBuffer))->RequestedVirtualAddress, 0);
        break;

    case IOCTL_VIDEO_QUERY_NUM_AVAIL_MODES: {
        PVIDEO_NUM_MODES nm = RequestPacket->OutputBuffer;

        if (RequestPacket->OutputBufferLength < sizeof(VIDEO_NUM_MODES)) {
            status = ERROR_INSUFFICIENT_BUFFER;
            break;
        }
        RequestPacket->StatusBlock->Information = sizeof(VIDEO_NUM_MODES);
        nm->NumModes = AXFB_NUM_MODES;
        nm->ModeInformationLength = sizeof(VIDEO_MODE_INFORMATION);
        break;
    }

    case IOCTL_VIDEO_QUERY_AVAIL_MODES: {
        PVIDEO_MODE_INFORMATION m = RequestPacket->OutputBuffer;

        if (RequestPacket->OutputBufferLength < AXFB_NUM_MODES * sizeof(VIDEO_MODE_INFORMATION)) {
            status = ERROR_INSUFFICIENT_BUFFER;
            break;
        }
        RequestPacket->StatusBlock->Information = AXFB_NUM_MODES * sizeof(VIDEO_MODE_INFORMATION);
        for (i = 0; i < AXFB_NUM_MODES; i++) {
            AxfbFillMode(i, m + i);
        }
        break;
    }

    case IOCTL_VIDEO_QUERY_CURRENT_MODE:
        if (RequestPacket->OutputBufferLength < sizeof(VIDEO_MODE_INFORMATION)) {
            status = ERROR_INSUFFICIENT_BUFFER;
            break;
        }
        RequestPacket->StatusBlock->Information = sizeof(VIDEO_MODE_INFORMATION);
        AxfbFillMode(hw->CurrentMode, RequestPacket->OutputBuffer);
        break;

    case IOCTL_VIDEO_SET_CURRENT_MODE: {
        ULONG mode;

        if (RequestPacket->InputBufferLength < sizeof(VIDEO_MODE)) {
            status = ERROR_INSUFFICIENT_BUFFER;
            break;
        }
        mode = ((PVIDEO_MODE)(RequestPacket->InputBuffer))->RequestedMode & ~VIDEO_MODE_NO_ZERO_MEMORY;
        if (mode >= AXFB_NUM_MODES) {
            status = ERROR_INVALID_PARAMETER;
            break;
        }
        hw->CurrentMode = mode;
        AxfbWrite(hw, AXFB_REG_ENABLE, 0);
        AxfbWrite(hw, AXFB_REG_WIDTH, AxfbModes[mode].Width);
        AxfbWrite(hw, AXFB_REG_HEIGHT, AxfbModes[mode].Height);
        AxfbWrite(hw, AXFB_REG_BPP, AxfbModes[mode].Bpp);
        AxfbWrite(hw, AXFB_REG_STRIDE, AxfbModes[mode].Width * (AxfbModes[mode].Bpp / 8));
        AxfbWrite(hw, AXFB_REG_ENABLE, 1);
        VideoDebugPrint((0, "axfb: mode %d : %dx%dx%d\n", mode, AxfbModes[mode].Width,
                         AxfbModes[mode].Height, AxfbModes[mode].Bpp));
        break;
    }

    case IOCTL_VIDEO_SET_COLOR_REGISTERS: {
        PVIDEO_CLUT clut = RequestPacket->InputBuffer;

        if (RequestPacket->InputBufferLength < sizeof(VIDEO_CLUT) ||
            RequestPacket->InputBufferLength < sizeof(VIDEO_CLUT) +
                sizeof(ULONG) * (clut->NumEntries - 1) ||
            clut->FirstEntry + clut->NumEntries > 256) {
            status = ERROR_INVALID_PARAMETER;
            break;
        }
        AxfbWrite(hw, AXFB_REG_PALIDX, clut->FirstEntry);
        for (i = 0; i < clut->NumEntries; i++) {
            AxfbWrite(hw, AXFB_REG_PALDATA,
                      ((ULONG)clut->LookupTable[i].RgbArray.Red << 16) |
                      ((ULONG)clut->LookupTable[i].RgbArray.Green << 8) |
                      (ULONG)clut->LookupTable[i].RgbArray.Blue);
        }
        break;
    }

    case IOCTL_VIDEO_RESET_DEVICE:
        AxfbWrite(hw, AXFB_REG_ENABLE, 0);
        break;

    default:
        status = ERROR_INVALID_FUNCTION;
        break;
    }

    RequestPacket->StatusBlock->Status = status;
    return TRUE;
}
