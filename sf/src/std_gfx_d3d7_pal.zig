// std_gfx_d3d7_pal.zig — Z98 std-side D3D7 device/atlas core leaf.
//
// Isolated D3D7 device bring-up and glyph atlas for the conditional D3D7
// presenter. One static D3D7 state per process matches the existing Gfx
// singletons. The device path uses capability-based dynamic ddraw.dll
// acquisition: prefer DirectDrawCreateEx(IID_IDirectDraw7) + QI IDirect3D7,
// else DirectDrawCreate -> QI IID_IDirectDraw7 -> QI IDirect3D7, then
// SetCooperativeLevel(DDSCL_NORMAL), actual HAL CreateDevice
// (IID_IDirect3DHALDevice, 16bpp 565 offscreen render target), GetCaps
// (MaxTexture/RenderBitDepth/texture caps), and SetRenderTarget; present is a
// DD7 Blt offscreen->primary (no Flip, no back buffer, no CoInitialize). The
// glyph atlas is a runtime-selected 1024x32 texture (A8R8G8B8 preferred 128 KiB;
// verified A4R4G4B4/A1R5G5B5 64 KiB fallbacks, 256 8x16 slots, 95 ASCII used)
// baked once through a GDI 1bpp mask, then per-open candidate CreateSurface +
// desc validation + format fixup upload + actual alpha-render self-test;
// actual cw/ch metrics (1..8 x 1..16) select the active atlas subrect/cell
// quads/scroll geometry. Pixel textures allocate POT
// dimensions when caps require POW2 and map UVs by actual texture dims.
// Caller-owned ddraw7/primary may be borrowed from the cell Gfx; null config
// fields create and own them dynamically.
//
// The COM vtables are hand-written with the exact ddraw.h/d3d.h slot order and
// `extern "stdcall"` function-pointer TYPES, matching std_gfx_core_pal and
// std_ddraw_pal. GUID bytes are local so no dxguid data library is needed.
// Every body that touches Windows is @isWindows-guarded; on other targets
// d3d7Open returns Unavailable and the accessors are inert.

const std_present = @import("std_present.zig");
const std_cell = @import("std_cell.zig");
const win = if (@isWindows()) @import("std_gfx_core_pal.zig") else std_present;

pub const D3d7Error = error{ Unavailable, DeviceFailed, SurfaceFailed, OutOfMemory };

pub const D3d7Config = struct {
    hwnd: *void,
    ddraw7: *void,
    primary: *void,
    client_w: u32,
    client_h: u32,
    atlas_w: u16,
    atlas_h: u16,
    cell_w: u16,
    cell_h: u16,
};

pub const D3d7State = struct {
    hwnd: *void,
    dd_lib: *void,
    dd_create_proc: *void,
    dd_create_ex_proc: *void,
    dd_v1: *void,
    dd7: *void,
    owned_dd7: bool,
    d3d: *void,
    device: *void,
    primary: *void,
    owned_primary: bool,
    clipper: *void,
    target: *void,
    present_stage: *void,
    target_rgb32: bool,
    max_tex_w: u32,
    max_tex_h: u32,
    tex_requires_pow2: bool,
    render_bit_depth: u32,
    cell_w: u32,
    cell_h: u32,
    atlas: *void,
    atlas_format: std_present.D3d7AtlasFormat,
    pix_tex: *void,
    pix_w: u32,
    pix_h: u32,
    pix_tex_w: u32,
    pix_tex_h: u32,
    pix_format: u8,
    pix_need_clear: bool,
    pix_stage_ready: bool,
    scroll_tex: *void,
    scroll_stage: *void,
    scroll_w: u32,
    scroll_h: u32,
    scroll_disabled: bool,
    mask: [4096]u8,
    mask_ok: bool,
    client_w: u32,
    client_h: u32,
    atlas_w: u32,
    atlas_h: u32,
    theme: u8,
    need_clear: bool,
    state_dirty: bool,
    in_cell_scene: bool,
    cell_frame_valid: bool,
    open: bool,
    lost: bool,
};

pub const D3d7 = struct { opaque: *D3d7State };

var g_state: D3d7State = undefined;
var g_handle: D3d7 = undefined;
var g_opened: bool = false;
var g_cell_verts: [std_present.D3D7_BATCH_MAX_VERTS]std_present.D3d7Vertex = undefined;

// --- constants (ddraw.h / d3dtypes.h numeric values) -----------------------
const S_OK: u32 = 0;
const E_INVALIDARG: u32 = 0x80070057;
const D3DENUMRET_CANCEL: u32 = 0;
const D3DENUMRET_OK: u32 = 1;
const DDERR_SURFACELOST: u32 = 0x887601C2;
const DDSCL_NORMAL: u32 = 0x00000008;
const DDSD_CAPS: u32 = 0x00000001;
const DDSD_HEIGHT: u32 = 0x00000002;
const DDSD_WIDTH: u32 = 0x00000004;
const DDSD_PIXELFORMAT: u32 = 0x00001000;
const DDSCAPS_PRIMARYSURFACE: u32 = 0x00000200;
const DDSCAPS_OFFSCREENPLAIN: u32 = 0x00000040;
const DDSCAPS_SYSTEMMEMORY: u32 = 0x00000800;
const DDSCAPS_TEXTURE: u32 = 0x00001000;
const DDSCAPS_3DDEVICE: u32 = 0x00002000;
const DDSCAPS_VIDEOMEMORY: u32 = 0x00004000;
const DDSCAPS2_TEXTUREMANAGE: u32 = 0x00000010;
const DDPF_ALPHAPIXELS: u32 = 0x00000001;
const DDPF_RGB: u32 = 0x00000040;
const DDBLT_WAIT: u32 = 0x01000000;
const DDLOCK_WAIT: u32 = 0x00000001;
const DDLOCK_READONLY: u32 = 0x00000010;
const DDLOCK_WRITEONLY: u32 = 0x00000020;
const BLACK_BRUSH: i32 = 4;
const SYSTEM_FIXED_FONT: i32 = 16;
const TRANSPARENT: i32 = 1;
const BI_RGB: u32 = 0;
const DIB_RGB_COLORS: u32 = 0;
const GLYPH_FIRST: u32 = 32;
const GLYPH_COUNT: u32 = 95;
const ATLAS_W: u32 = 1024;
const ATLAS_H: u32 = 32;
const ATLAS_MASK_BYTES: usize = 4096;
const ATLAS_MASK_STRIDE: u32 = 128;
const ATLAS_ROW_BYTES: usize = 128;

// D3D7 render/texture states (D3DRENDERSTATE_* / D3DTSS_* numeric values).
const D3DRS_TEXTUREPERSPECTIVE: u32 = 4;
const D3DRS_ZENABLE: u32 = 7;
const D3DRS_SHADEMODE: u32 = 9;
const D3DRS_ZWRITEENABLE: u32 = 14;
const D3DRS_ALPHATESTENABLE: u32 = 15;
const D3DRS_LASTPIXEL: u32 = 16;
const D3DRS_SRCBLEND: u32 = 19;
const D3DRS_DESTBLEND: u32 = 20;
const D3DRS_CULLMODE: u32 = 22;
const D3DRS_ALPHAREF: u32 = 24;
const D3DRS_ALPHAFUNC: u32 = 25;
const D3DRS_DITHERENABLE: u32 = 26;
const D3DRS_ALPHABLENDENABLE: u32 = 27;
const D3DRS_FOGENABLE: u32 = 28;
const D3DRS_SPECULARENABLE: u32 = 29;
const D3DRS_LIGHTING: u32 = 137;
const D3DZB_FALSE: u32 = 0;
const D3DSHADE_FLAT: u32 = 1;
const D3DCULL_NONE: u32 = 1;
const D3DCMP_GREATER: u32 = 5;
const D3DBLEND_SRCALPHA: u32 = 5;
const D3DBLEND_INVSRCALPHA: u32 = 6;
const D3DTSS_COLOROP: u32 = 1;
const D3DTSS_COLORARG1: u32 = 2;
const D3DTSS_COLORARG2: u32 = 3;
const D3DTSS_ALPHAOP: u32 = 4;
const D3DTSS_ALPHAARG1: u32 = 5;
const D3DTSS_ALPHAARG2: u32 = 6;
const D3DTSS_ADDRESSU: u32 = 13;
const D3DTSS_ADDRESSV: u32 = 14;
const D3DTSS_MAGFILTER: u32 = 16;
const D3DTSS_MINFILTER: u32 = 17;
const D3DTSS_MIPFILTER: u32 = 18;
const D3DTOP_SELECTARG1: u32 = 2;
const D3DTOP_SELECTARG2: u32 = 3;
const D3DTOP_MODULATE: u32 = 4;
const D3DTA_DIFFUSE: u32 = 0;
const D3DTA_TEXTURE: u32 = 2;
const D3DTADDRESS_CLAMP: u32 = 3;
const D3DTFG_POINT: u32 = 1;
const D3DTFN_POINT: u32 = 1;
const D3DTFP_NONE: u32 = 1;
const D3DPT_TRIANGLELIST: u32 = 4;
const D3DCLEAR_TARGET: u32 = 1;

// --- Win32 / COM struct mirrors (i386, natural layout) ---------------------
const Guid = struct {
    data1: u32,
    data2: u16,
    data3: u16,
    data4: [8]u8,
};

// IID_IDirectDraw7 = {15e65ec0-3b9c-11d2-b92f-00609797ea5b}
const IID_DD7: Guid = Guid{
    .data1 = 0x15e65ec0,
    .data2 = 0x3b9c,
    .data3 = 0x11d2,
    .data4 = [8]u8{ 0xb9, 0x2f, 0x00, 0x60, 0x97, 0x97, 0xea, 0x5b },
};

// IID_IDirect3D7 = {f5049e77-4861-11d2-a407-00a0c90629a8}
const IID_D3D7: Guid = Guid{
    .data1 = 0xf5049e77,
    .data2 = 0x4861,
    .data3 = 0x11d2,
    .data4 = [8]u8{ 0xa4, 0x07, 0x00, 0xa0, 0xc9, 0x06, 0x29, 0xa8 },
};

// IID_IDirect3DHALDevice = {84e63de0-46aa-11cf-816f-0000c020156e}
const IID_HAL: Guid = Guid{
    .data1 = 0x84e63de0,
    .data2 = 0x46aa,
    .data3 = 0x11cf,
    .data4 = [8]u8{ 0x81, 0x6f, 0x00, 0x00, 0xc0, 0x20, 0x15, 0x6e },
};

const D3dPrimCaps = struct {
    dwSize: u32,
    dwMiscCaps: u32,
    dwRasterCaps: u32,
    dwZCmpCaps: u32,
    dwSrcBlendCaps: u32,
    dwDestBlendCaps: u32,
    dwAlphaCmpCaps: u32,
    dwShadeCaps: u32,
    dwTextureCaps: u32,
    dwTextureFilterCaps: u32,
    dwTextureBlendCaps: u32,
    dwTextureAddressCaps: u32,
    dwStippleWidth: u32,
    dwStippleHeight: u32,
};

// D3DDEVICEDESC7 (i386 pack4 layout, matching d3dcaps.h/d3d.h).
const D3dDeviceDesc7 = struct {
    dwDevCaps: u32,
    dpcLineCaps: D3dPrimCaps,
    dpcTriCaps: D3dPrimCaps,
    dwDeviceRenderBitDepth: u32,
    dwDeviceZBufferBitDepth: u32,
    dwMinTextureWidth: u32,
    dwMinTextureHeight: u32,
    dwMaxTextureWidth: u32,
    dwMaxTextureHeight: u32,
    dwMaxTextureRepeat: u32,
    dwMaxTextureAspectRatio: u32,
    dwMaxAnisotropy: u32,
    dvGuardBandLeft: f32,
    dvGuardBandTop: f32,
    dvGuardBandRight: f32,
    dvGuardBandBottom: f32,
    dvExtentsAdjust: f32,
    dwStencilCaps: u32,
    dwFVFCaps: u32,
    dwTextureOpCaps: u32,
    wMaxTextureBlendStages: u16,
    wMaxSimultaneousTextures: u16,
    dwMaxActiveLights: u32,
    dvMaxVertexW: f32,
    deviceGUID: Guid,
    wMaxUserClipPlanes: u16,
    wMaxVertexBlendMatrices: u16,
    dwVertexProcessingCaps: u32,
    dwReserved1: u32,
    dwReserved2: u32,
    dwReserved3: u32,
    dwReserved4: u32,
};

fn zeroPrimCaps() D3dPrimCaps {
    return D3dPrimCaps{
        .dwSize = 0,
        .dwMiscCaps = 0,
        .dwRasterCaps = 0,
        .dwZCmpCaps = 0,
        .dwSrcBlendCaps = 0,
        .dwDestBlendCaps = 0,
        .dwAlphaCmpCaps = 0,
        .dwShadeCaps = 0,
        .dwTextureCaps = 0,
        .dwTextureFilterCaps = 0,
        .dwTextureBlendCaps = 0,
        .dwTextureAddressCaps = 0,
        .dwStippleWidth = 0,
        .dwStippleHeight = 0,
    };
}

fn zeroDeviceDesc7() D3dDeviceDesc7 {
    return D3dDeviceDesc7{
        .dwDevCaps = 0,
        .dpcLineCaps = zeroPrimCaps(),
        .dpcTriCaps = zeroPrimCaps(),
        .dwDeviceRenderBitDepth = 0,
        .dwDeviceZBufferBitDepth = 0,
        .dwMinTextureWidth = 0,
        .dwMinTextureHeight = 0,
        .dwMaxTextureWidth = 0,
        .dwMaxTextureHeight = 0,
        .dwMaxTextureRepeat = 0,
        .dwMaxTextureAspectRatio = 0,
        .dwMaxAnisotropy = 0,
        .dvGuardBandLeft = 0.0,
        .dvGuardBandTop = 0.0,
        .dvGuardBandRight = 0.0,
        .dvGuardBandBottom = 0.0,
        .dvExtentsAdjust = 0.0,
        .dwStencilCaps = 0,
        .dwFVFCaps = 0,
        .dwTextureOpCaps = 0,
        .wMaxTextureBlendStages = 0,
        .wMaxSimultaneousTextures = 0,
        .dwMaxActiveLights = 0,
        .dvMaxVertexW = 0.0,
        .deviceGUID = Guid{ .data1 = 0, .data2 = 0, .data3 = 0,
            .data4 = [8]u8{ 0, 0, 0, 0, 0, 0, 0, 0 } },
        .wMaxUserClipPlanes = 0,
        .wMaxVertexBlendMatrices = 0,
        .dwVertexProcessingCaps = 0,
        .dwReserved1 = 0,
        .dwReserved2 = 0,
        .dwReserved3 = 0,
        .dwReserved4 = 0,
    };
}

const Point = struct { x: i32, y: i32 };
const Rect = struct { left: i32, top: i32, right: i32, bottom: i32 };

const DdCaps2 = struct {
    dwCaps: u32,
    dwCaps2: u32,
    dwCaps3: u32,
    dwCaps4: u32,
};

const DdPixelFormat = struct {
    dwSize: u32,
    dwFlags: u32,
    dwFourCC: u32,
    dwRGBBitCount: u32,
    dwRBitMask: u32,
    dwGBitMask: u32,
    dwBBitMask: u32,
    dwABitMask: u32,
};

const DdSurfaceDesc2 = struct {
    dwSize: u32,
    dwFlags: u32,
    dwHeight: u32,
    dwWidth: u32,
    lPitch: u32,
    dwBackBufferCount: u32,
    dwMipMapCount: u32,
    dwAlphaBitDepth: u32,
    dwReserved: u32,
    lpSurface: *void,
    ckDestOverlayLow: u32,
    ckDestOverlayHigh: u32,
    ckDestBltLow: u32,
    ckDestBltHigh: u32,
    ckSrcOverlayLow: u32,
    ckSrcOverlayHigh: u32,
    ckSrcBltLow: u32,
    ckSrcBltHigh: u32,
    pfSize: u32,
    pfFlags: u32,
    pfFourCC: u32,
    pfBitCount: u32,
    pfRMask: u32,
    pfGMask: u32,
    pfBMask: u32,
    pfAMask: u32,
    ddsCaps: DdCaps2,
    dwTextureStage: u32,
};

const BitmapInfoHeader = struct {
    biSize: u32,
    biWidth: i32,
    biHeight: i32,
    biPlanes: u16,
    biBitCount: u16,
    biCompression: u32,
    biSizeImage: u32,
    biXPelsPerMeter: i32,
    biYPelsPerMeter: i32,
    biClrUsed: u32,
    biClrImportant: u32,
};

const BitmapInfoMono = struct {
    header: BitmapInfoHeader,
    colors: [2]u32,
};

const D3dViewport7 = struct {
    x: u32,
    y: u32,
    width: u32,
    height: u32,
    min_z: f32,
    max_z: f32,
};

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn isNull(p: *void) bool {
    return @ptrToInt(p) == 0;
}

fn d3d7LogEnabled() bool {
    return d3d7DiagEnabled() or d3d7AlphaBlendDiagEnabled();
}


fn logD3d7Hr(label: []const u8, hr: u32) void {
    if (@isWindows()) {
        if (d3d7LogEnabled()) win.logHr(label, hr);
    }
}

fn logD3d7Line(msg: []const u8) void {
    if (@isWindows()) {
        if (d3d7LogEnabled()) win.logLine(msg);
    }
}

fn appendDiagAscii(buf: []u8, pos: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len and pos.* < buf.len) : (i += 1) {
        buf[pos.*] = s[i];
        pos.* += 1;
    }
}

fn appendDiagHex32(buf: []u8, pos: *usize, v: u32) void {
    appendDiagAscii(buf, pos, "0x");
    const shifts: [8]u32 = [8]u32{ 28, 24, 20, 16, 12, 8, 4, 0 };
    var i: usize = 0;
    while (i < 8) : (i += 1) {
        if (pos.* >= buf.len) return;
        const nib: u32 = (v >> shifts[i]) & 15;
        if (nib < 10) {
            buf[pos.*] = @intCast(u8, 48 + nib);
        } else {
            buf[pos.*] = @intCast(u8, 87 + nib);
        }
        pos.* += 1;
    }
}

fn appendDiagDec(buf: []u8, pos: *usize, v: u32) void {
    if (pos.* >= buf.len) return;
    if (v == 0) {
        buf[pos.*] = 48;
        pos.* += 1;
        return;
    }
    var digits: [10]u8 = undefined;
    var n: usize = 0;
    var x: u32 = v;
    while (x > 0 and n < digits.len) : (x /= 10) {
        digits[n] = @intCast(u8, 48 + (x % 10));
        n += 1;
    }
    while (n > 0 and pos.* < buf.len) {
        n -= 1;
        buf[pos.*] = digits[n];
        pos.* += 1;
    }
}

fn logRenderStateReadback(dev: *const Device7Vtbl, iface: *void,
    state: u32, name: []const u8) void {
    var value: u32 = 0;
    const hr = dev.GetRenderState(iface, state, &value);
    if (hr != S_OK) {
        var ebuf: [96]u8 = undefined;
        var epos: usize = 0;
        appendDiagAscii(ebuf[0..], &epos, "d3d7State GetRenderState(");
        appendDiagAscii(ebuf[0..], &epos, name);
        appendDiagAscii(ebuf[0..], &epos, ")");
        logD3d7Hr(ebuf[0..epos], hr);
        return;
    }
    var buf: [96]u8 = undefined;
    var pos: usize = 0;
    appendDiagAscii(buf[0..], &pos, "d3d7State ");
    appendDiagAscii(buf[0..], &pos, name);
    appendDiagAscii(buf[0..], &pos, "=");
    appendDiagHex32(buf[0..], &pos, value);
    logD3d7Line(buf[0..pos]);
}

fn logTextureStageStateReadback(dev: *const Device7Vtbl, iface: *void,
    state: u32, name: []const u8) void {
    var value: u32 = 0;
    const hr = dev.GetTextureStageState(iface, 0, state, &value);
    if (hr != S_OK) {
        var ebuf: [96]u8 = undefined;
        var epos: usize = 0;
        appendDiagAscii(ebuf[0..], &epos, "d3d7State GetTextureStageState(0,");
        appendDiagAscii(ebuf[0..], &epos, name);
        appendDiagAscii(ebuf[0..], &epos, ")");
        logD3d7Hr(ebuf[0..epos], hr);
        return;
    }
    var buf: [96]u8 = undefined;
    var pos: usize = 0;
    appendDiagAscii(buf[0..], &pos, "d3d7State stage0 ");
    appendDiagAscii(buf[0..], &pos, name);
    appendDiagAscii(buf[0..], &pos, "=");
    appendDiagHex32(buf[0..], &pos, value);
    logD3d7Line(buf[0..pos]);
}

fn logAtlasDescReadback(s: *D3d7State) void {
    var desc = zeroDesc();
    const hr = surfaceVtbl(s.atlas).GetSurfaceDesc(s.atlas,
        @ptrCast(*void, &desc));
    if (hr != S_OK) {
        logD3d7Hr("d3d7State GetSurfaceDesc(atlas)", hr);
        return;
    }
    var buf: [256]u8 = undefined;
    var pos: usize = 0;
    appendDiagAscii(buf[0..], &pos, "d3d7Atlas pfFlags=");
    appendDiagHex32(buf[0..], &pos, desc.pfFlags);
    appendDiagAscii(buf[0..], &pos, " pfBitCount=");
    appendDiagHex32(buf[0..], &pos, desc.pfBitCount);
    appendDiagAscii(buf[0..], &pos, " pfRMask=");
    appendDiagHex32(buf[0..], &pos, desc.pfRMask);
    appendDiagAscii(buf[0..], &pos, " pfGMask=");
    appendDiagHex32(buf[0..], &pos, desc.pfGMask);
    appendDiagAscii(buf[0..], &pos, " pfBMask=");
    appendDiagHex32(buf[0..], &pos, desc.pfBMask);
    appendDiagAscii(buf[0..], &pos, " pfAMask=");
    appendDiagHex32(buf[0..], &pos, desc.pfAMask);
    logD3d7Line(buf[0..pos]);
    var sbuf: [256]u8 = undefined;
    var spos: usize = 0;
    appendDiagAscii(sbuf[0..], &spos, "d3d7Atlas dwFlags=");
    appendDiagHex32(sbuf[0..], &spos, desc.dwFlags);
    appendDiagAscii(sbuf[0..], &spos, " width=");
    appendDiagHex32(sbuf[0..], &spos, desc.dwWidth);
    appendDiagAscii(sbuf[0..], &spos, " height=");
    appendDiagHex32(sbuf[0..], &spos, desc.dwHeight);
    appendDiagAscii(sbuf[0..], &spos, " pitch=");
    appendDiagHex32(sbuf[0..], &spos, desc.lPitch);
    appendDiagAscii(sbuf[0..], &spos, " caps=");
    appendDiagHex32(sbuf[0..], &spos, desc.ddsCaps.dwCaps);
    appendDiagAscii(sbuf[0..], &spos, " caps2=");
    appendDiagHex32(sbuf[0..], &spos, desc.ddsCaps.dwCaps2);
    appendDiagAscii(sbuf[0..], &spos, " alphaBits=");
    appendDiagHex32(sbuf[0..], &spos, desc.dwAlphaBitDepth);
    logD3d7Line(sbuf[0..spos]);
}

fn logD3d7StateReadbacks(s: *D3d7State) void {
    if (!@isWindows()) return;
    if (!d3d7LogEnabled()) return;
    if (isNull(s.device) or isNull(s.atlas)) return;
    const dev = device7Vtbl(s.device);
    logRenderStateReadback(dev, s.device, D3DRS_ALPHATESTENABLE, "ALPHATESTENABLE");
    logRenderStateReadback(dev, s.device, D3DRS_ALPHAREF, "ALPHAREF");
    logRenderStateReadback(dev, s.device, D3DRS_ALPHAFUNC, "ALPHAFUNC");
    logRenderStateReadback(dev, s.device, D3DRS_ALPHABLENDENABLE, "ALPHABLENDENABLE");
    logRenderStateReadback(dev, s.device, D3DRS_SRCBLEND, "SRCBLEND");
    logRenderStateReadback(dev, s.device, D3DRS_DESTBLEND, "DESTBLEND");
    logTextureStageStateReadback(dev, s.device, D3DTSS_COLOROP, "COLOROP");
    logTextureStageStateReadback(dev, s.device, D3DTSS_COLORARG1, "COLORARG1");
    logTextureStageStateReadback(dev, s.device, D3DTSS_COLORARG2, "COLORARG2");
    logTextureStageStateReadback(dev, s.device, D3DTSS_ALPHAOP, "ALPHAOP");
    logTextureStageStateReadback(dev, s.device, D3DTSS_ALPHAARG1, "ALPHAARG1");
    logTextureStageStateReadback(dev, s.device, D3DTSS_ALPHAARG2, "ALPHAARG2");
    logAtlasDescReadback(s);
}

fn appendDiagSurfaceDescFields(buf: []u8, pos: *usize,
    desc: *const DdSurfaceDesc2) void {
    appendDiagAscii(buf, pos, " caps=");
    appendDiagHex32(buf, pos, desc.ddsCaps.dwCaps);
    appendDiagAscii(buf, pos, " pfFlags=");
    appendDiagHex32(buf, pos, desc.pfFlags);
    appendDiagAscii(buf, pos, " pfBitCount=");
    appendDiagHex32(buf, pos, desc.pfBitCount);
    appendDiagAscii(buf, pos, " pfRMask=");
    appendDiagHex32(buf, pos, desc.pfRMask);
    appendDiagAscii(buf, pos, " pfGMask=");
    appendDiagHex32(buf, pos, desc.pfGMask);
    appendDiagAscii(buf, pos, " pfBMask=");
    appendDiagHex32(buf, pos, desc.pfBMask);
    appendDiagAscii(buf, pos, " pfAMask=");
    appendDiagHex32(buf, pos, desc.pfAMask);
    appendDiagAscii(buf, pos, " width=");
    appendDiagHex32(buf, pos, desc.dwWidth);
    appendDiagAscii(buf, pos, " height=");
    appendDiagHex32(buf, pos, desc.dwHeight);
    appendDiagAscii(buf, pos, " pitch=");
    appendDiagHex32(buf, pos, desc.lPitch);
    appendDiagAscii(buf, pos, " alphaBits=");
    appendDiagHex32(buf, pos, desc.dwAlphaBitDepth);
}

fn logSurfaceDescByKind(kind: []const u8, surface: *void) void {
    if (!@isWindows()) return;
    if (!d3d7LogEnabled()) return;
    var desc = zeroDesc();
    var hr: u32 = E_INVALIDARG;
    if (!isNull(surface)) {
        hr = surfaceVtbl(surface).GetSurfaceDesc(surface,
            @ptrCast(*void, &desc));
    }
    var buf: [384]u8 = undefined;
    var pos: usize = 0;
    appendDiagAscii(buf[0..], &pos, "d3d7Desc kind=");
    appendDiagAscii(buf[0..], &pos, kind);
    appendDiagAscii(buf[0..], &pos, " hr=");
    appendDiagHex32(buf[0..], &pos, hr);
    if (!isNull(surface) and hr == S_OK) {
        appendDiagSurfaceDescFields(buf[0..], &pos, &desc);
    }
    logD3d7Line(buf[0..pos]);
}

const D3d7EnumCtx = struct {
    count: u32,
};

extern "stdcall" fn d3d7EnumTextureFormatCallback(fmt: *void, ctx: *void) u32 {
    if (!@isWindows()) return D3DENUMRET_CANCEL;
    if (isNull(fmt) or isNull(ctx)) {
        logD3d7Line("d3d7Enum callback failure=null");
        return D3DENUMRET_CANCEL;
    }
    const c: *D3d7EnumCtx = @ptrCast(*D3d7EnumCtx, ctx);
    if (c.count >= 64) {
        return D3DENUMRET_CANCEL;
    }
    const pf: *const DdPixelFormat = @ptrCast(*const DdPixelFormat, fmt);
    var buf: [256]u8 = undefined;
    var pos: usize = 0;
    appendDiagAscii(buf[0..], &pos, "d3d7Enum idx=");
    appendDiagDec(buf[0..], &pos, c.count);
    appendDiagAscii(buf[0..], &pos, " pfFlags=");
    appendDiagHex32(buf[0..], &pos, pf.dwFlags);
    appendDiagAscii(buf[0..], &pos, " pfBitCount=");
    appendDiagHex32(buf[0..], &pos, pf.dwRGBBitCount);
    appendDiagAscii(buf[0..], &pos, " pfRMask=");
    appendDiagHex32(buf[0..], &pos, pf.dwRBitMask);
    appendDiagAscii(buf[0..], &pos, " pfGMask=");
    appendDiagHex32(buf[0..], &pos, pf.dwGBitMask);
    appendDiagAscii(buf[0..], &pos, " pfBMask=");
    appendDiagHex32(buf[0..], &pos, pf.dwBBitMask);
    appendDiagAscii(buf[0..], &pos, " pfAMask=");
    appendDiagHex32(buf[0..], &pos, pf.dwABitMask);
    logD3d7Line(buf[0..pos]);
    c.count += 1;
    return D3DENUMRET_OK;
}

fn logTextureFormatEnum(s: *D3d7State) void {
    if (!@isWindows()) return;
    if (!d3d7LogEnabled()) return;
    if (isNull(s.device)) return;
    var ctx = D3d7EnumCtx{ .count = 0 };
    const hr = device7Vtbl(s.device).EnumTextureFormats(s.device,
        @ptrCast(*const void, d3d7EnumTextureFormatCallback),
        @ptrCast(*void, &ctx));
    if (hr != S_OK) {
        logD3d7Hr("d3d7Enum EnumTextureFormats", hr);
    }
    var buf: [64]u8 = undefined;
    var pos: usize = 0;
    appendDiagAscii(buf[0..], &pos, "d3d7Enum count=");
    appendDiagDec(buf[0..], &pos, ctx.count);
    appendDiagAscii(buf[0..], &pos, " hr=");
    appendDiagHex32(buf[0..], &pos, hr);
    logD3d7Line(buf[0..pos]);
}

fn logFormatProbe(s: *D3d7State, fmt_name: []const u8, bit_count: u32,
    r_mask: u32, g_mask: u32, b_mask: u32, a_mask: u32,
    caps_name: []const u8, caps: u32) void {
    if (!@isWindows()) return;
    if (!d3d7LogEnabled()) return;
    if (isNull(s.dd7)) return;
    var ddsd = zeroDesc();
    ddsd.dwFlags = DDSD_CAPS | DDSD_HEIGHT | DDSD_WIDTH | DDSD_PIXELFORMAT;
    ddsd.dwHeight = ATLAS_H;
    ddsd.dwWidth = ATLAS_W;
    ddsd.pfSize = 32;
    ddsd.pfFlags = DDPF_RGB | DDPF_ALPHAPIXELS;
    ddsd.pfBitCount = bit_count;
    ddsd.pfRMask = r_mask;
    ddsd.pfGMask = g_mask;
    ddsd.pfBMask = b_mask;
    ddsd.pfAMask = a_mask;
    ddsd.ddsCaps.dwCaps = caps;
    var surf: *void = nullVoid();
    const hr = dd7Vtbl(s.dd7).CreateSurface(s.dd7,
        @ptrCast(*void, &ddsd), &surf, nullVoid());
    var buf: [384]u8 = undefined;
    var pos: usize = 0;
    appendDiagAscii(buf[0..], &pos, "d3d7Fmt fmt=");
    appendDiagAscii(buf[0..], &pos, fmt_name);
    appendDiagAscii(buf[0..], &pos, " caps=");
    appendDiagAscii(buf[0..], &pos, caps_name);
    appendDiagAscii(buf[0..], &pos, " hr=");
    appendDiagHex32(buf[0..], &pos, hr);
    var desc_hr: u32 = S_OK;
    var desc_ok = false;
    if (hr == S_OK and !isNull(surf)) {
        var desc = zeroDesc();
        desc_hr = surfaceVtbl(surf).GetSurfaceDesc(surf,
            @ptrCast(*void, &desc));
        if (desc_hr == S_OK) {
            appendDiagSurfaceDescFields(buf[0..], &pos, &desc);
            desc_ok = true;
        }
    }
    logD3d7Line(buf[0..pos]);
    if (hr == S_OK and !isNull(surf) and !desc_ok) {
        var ebuf: [160]u8 = undefined;
        var epos: usize = 0;
        appendDiagAscii(ebuf[0..], &epos, "d3d7Fmt fmt=");
        appendDiagAscii(ebuf[0..], &epos, fmt_name);
        appendDiagAscii(ebuf[0..], &epos, " caps=");
        appendDiagAscii(ebuf[0..], &epos, caps_name);
        appendDiagAscii(ebuf[0..], &epos, " GetSurfaceDesc");
        logD3d7Hr(ebuf[0..epos], desc_hr);
    }
    if (!isNull(surf)) releaseSurface(surf);
}

fn logD3d7OpenTextureProbes(s: *D3d7State) void {
    if (!@isWindows()) return;
    if (!d3d7LogEnabled()) return;
    if (isNull(s.device) or isNull(s.dd7)) return;
    logTextureFormatEnum(s);
    logSurfaceDescByKind("primary", s.primary);
    logSurfaceDescByKind("target", s.target);
    logSurfaceDescByKind("atlas", s.atlas);
    logFormatProbe(s, "a4r4g4b4", 16, 0x0F00, 0x00F0, 0x000F, 0xF000,
        "default", DDSCAPS_TEXTURE | DDSCAPS_3DDEVICE);
    logFormatProbe(s, "a4r4g4b4", 16, 0x0F00, 0x00F0, 0x000F, 0xF000,
        "video", DDSCAPS_TEXTURE | DDSCAPS_3DDEVICE | DDSCAPS_VIDEOMEMORY);
    logFormatProbe(s, "a4r4g4b4", 16, 0x0F00, 0x00F0, 0x000F, 0xF000,
        "system", DDSCAPS_TEXTURE | DDSCAPS_3DDEVICE | DDSCAPS_SYSTEMMEMORY);
    logFormatProbe(s, "a8r8g8b8", 32, 0x00FF0000, 0x0000FF00, 0x000000FF, 0xFF000000,
        "default", DDSCAPS_TEXTURE | DDSCAPS_3DDEVICE);
    logFormatProbe(s, "a8r8g8b8", 32, 0x00FF0000, 0x0000FF00, 0x000000FF, 0xFF000000,
        "video", DDSCAPS_TEXTURE | DDSCAPS_3DDEVICE | DDSCAPS_VIDEOMEMORY);
    logFormatProbe(s, "a8r8g8b8", 32, 0x00FF0000, 0x0000FF00, 0x000000FF, 0xFF000000,
        "system", DDSCAPS_TEXTURE | DDSCAPS_3DDEVICE | DDSCAPS_SYSTEMMEMORY);
    logFormatProbe(s, "a1r5g5b5", 16, 0x7C00, 0x03E0, 0x001F, 0x8000,
        "default", DDSCAPS_TEXTURE | DDSCAPS_3DDEVICE);
    logFormatProbe(s, "a1r5g5b5", 16, 0x7C00, 0x03E0, 0x001F, 0x8000,
        "video", DDSCAPS_TEXTURE | DDSCAPS_3DDEVICE | DDSCAPS_VIDEOMEMORY);
    logFormatProbe(s, "a1r5g5b5", 16, 0x7C00, 0x03E0, 0x001F, 0x8000,
        "system", DDSCAPS_TEXTURE | DDSCAPS_3DDEVICE | DDSCAPS_SYSTEMMEMORY);
}

fn logTextureBindingReadback(s: *D3d7State, dev: *const Device7Vtbl) void {
    if (!@isWindows()) return;
    if (!d3d7LogEnabled()) return;
    if (isNull(s.device) or isNull(s.atlas)) return;
    var tex: *void = nullVoid();
    const hr = dev.GetTexture(s.device, 0, &tex);
    var match: u32 = 0;
    if (hr == S_OK and !isNull(tex) and
        @ptrToInt(tex) == @ptrToInt(s.atlas)) {
        match = 1;
    }
    var buf: [128]u8 = undefined;
    var pos: usize = 0;
    appendDiagAscii(buf[0..], &pos, "d3d7Bind stage=0 hr=");
    appendDiagHex32(buf[0..], &pos, hr);
    appendDiagAscii(buf[0..], &pos, " ptr=");
    appendDiagHex32(buf[0..], &pos, @intCast(u32, @ptrToInt(tex)));
    appendDiagAscii(buf[0..], &pos, " match=");
    appendDiagDec(buf[0..], &pos, match);
    logD3d7Line(buf[0..pos]);
    if (!isNull(tex)) releaseSurface(tex);
}

fn copyCstr(s: []const u8, out: []u8) void {
    var n: usize = s.len;
    if (n >= out.len) n = out.len - 1;
    var i: usize = 0;
    while (i < n) : (i += 1) out[i] = s[i];
    out[n] = 0;
}

fn d3d7DiagEnabled() bool {
    if (@isWindows()) {
        var name: [24]u8 = undefined;
        copyCstr("Z98_GFX_D3D7_DIAG", name[0..]);
        var buf: [8]u8 = undefined;
        const n = win.GetEnvironmentVariableA(@ptrCast([*]const u8, &name[0]),
            @ptrCast([*]u8, &buf[0]), 8);
        return n == 1 and buf[0] == 49;
    }
    return false;
}

fn d3d7AlphaBlendDiagEnabled() bool {
    if (@isWindows()) {
        var name: [32]u8 = undefined;
        copyCstr("Z98_D3D7_ALPHA_BLEND_DIAG", name[0..]);
        var buf: [8]u8 = undefined;
        const n = win.GetEnvironmentVariableA(@ptrCast([*]const u8, &name[0]),
            @ptrCast([*]u8, &buf[0]), 8);
        return n == 1 and buf[0] == 49;
    }
    return false;
}

fn zeroDesc() DdSurfaceDesc2 {
    return DdSurfaceDesc2{
        .dwSize = 124,
        .dwFlags = 0,
        .dwHeight = 0,
        .dwWidth = 0,
        .lPitch = 0,
        .dwBackBufferCount = 0,
        .dwMipMapCount = 0,
        .dwAlphaBitDepth = 0,
        .dwReserved = 0,
        .lpSurface = nullVoid(),
        .ckDestOverlayLow = 0,
        .ckDestOverlayHigh = 0,
        .ckDestBltLow = 0,
        .ckDestBltHigh = 0,
        .ckSrcOverlayLow = 0,
        .ckSrcOverlayHigh = 0,
        .ckSrcBltLow = 0,
        .ckSrcBltHigh = 0,
        .pfSize = 0,
        .pfFlags = 0,
        .pfFourCC = 0,
        .pfBitCount = 0,
        .pfRMask = 0,
        .pfGMask = 0,
        .pfBMask = 0,
        .pfAMask = 0,
        .ddsCaps = DdCaps2{ .dwCaps = 0, .dwCaps2 = 0, .dwCaps3 = 0, .dwCaps4 = 0 },
        .dwTextureStage = 0,
    };
}

// --- COM vtables (exact ddraw.h / d3d.h slot order) ------------------------
const DdVtbl = struct {
    QueryInterface: extern "stdcall" fn(iface: *void, riid: *const void, out: **void) u32,
    AddRef: extern "stdcall" fn() void,
    Release: extern "stdcall" fn(iface: *void) u32,
};

const Dd7Vtbl = struct {
    QueryInterface: extern "stdcall" fn(iface: *void, riid: *const void, out: **void) u32,
    AddRef: extern "stdcall" fn() void,
    Release: extern "stdcall" fn(iface: *void) u32,
    Compact: extern "stdcall" fn() void,
    CreateClipper: extern "stdcall" fn(iface: *void, flags: u32, out: **void, outer: *void) u32,
    CreatePalette: extern "stdcall" fn() void,
    CreateSurface: extern "stdcall" fn(iface: *void, desc: *void, out: **void, outer: *void) u32,
    DuplicateSurface: extern "stdcall" fn() void,
    EnumDisplayModes: extern "stdcall" fn() void,
    EnumSurfaces: extern "stdcall" fn() void,
    FlipToGDISurface: extern "stdcall" fn() void,
    GetCaps: extern "stdcall" fn() void,
    GetDisplayMode: extern "stdcall" fn() void,
    GetFourCCCodes: extern "stdcall" fn() void,
    GetGDISurface: extern "stdcall" fn() void,
    GetMonitorFrequency: extern "stdcall" fn() void,
    GetScanLine: extern "stdcall" fn() void,
    GetVerticalBlankStatus: extern "stdcall" fn() void,
    Initialize: extern "stdcall" fn() void,
    RestoreDisplayMode: extern "stdcall" fn() void,
    SetCooperativeLevel: extern "stdcall" fn(iface: *void, hwnd: *void, flags: u32) u32,
    SetDisplayMode: extern "stdcall" fn() void,
    WaitForVerticalBlank: extern "stdcall" fn() void,
    GetAvailableVidMem: extern "stdcall" fn() void,
    GetSurfaceFromDC: extern "stdcall" fn() void,
    RestoreAllSurfaces: extern "stdcall" fn() void,
    TestCooperativeLevel: extern "stdcall" fn(iface: *void) u32,
    GetDeviceIdentifier: extern "stdcall" fn() void,
    StartModeTest: extern "stdcall" fn() void,
    EvaluateMode: extern "stdcall" fn() void,
};

const ClipperVtbl = struct {
    QueryInterface: extern "stdcall" fn(iface: *void, riid: *const void, out: **void) u32,
    AddRef: extern "stdcall" fn() void,
    Release: extern "stdcall" fn(iface: *void) u32,
    GetClipList: extern "stdcall" fn() void,
    GetHWnd: extern "stdcall" fn() void,
    Initialize: extern "stdcall" fn() void,
    IsClipListChanged: extern "stdcall" fn() void,
    SetClipList: extern "stdcall" fn() void,
    SetHWnd: extern "stdcall" fn(iface: *void, flags: u32, hwnd: *void) u32,
};

const Surface7Vtbl = struct {
    QueryInterface: extern "stdcall" fn() void,
    AddRef: extern "stdcall" fn() void,
    Release: extern "stdcall" fn(iface: *void) u32,
    AddAttachedSurface: extern "stdcall" fn() void,
    AddOverlayDirtyRect: extern "stdcall" fn() void,
    Blt: extern "stdcall" fn(iface: *void, dest: *void, src: *void, src_rect: *void, flags: u32, fx: *void) u32,
    BltBatch: extern "stdcall" fn() void,
    BltFast: extern "stdcall" fn() void,
    DeleteAttachedSurface: extern "stdcall" fn() void,
    EnumAttachedSurfaces: extern "stdcall" fn() void,
    EnumOverlayZOrders: extern "stdcall" fn() void,
    Flip: extern "stdcall" fn() void,
    GetAttachedSurface: extern "stdcall" fn() void,
    GetBltStatus: extern "stdcall" fn() void,
    GetCaps: extern "stdcall" fn() void,
    GetClipper: extern "stdcall" fn(iface: *void, out: **void) u32,
    GetColorKey: extern "stdcall" fn() void,
    GetDC: extern "stdcall" fn() void,
    GetFlipStatus: extern "stdcall" fn() void,
    GetOverlayPosition: extern "stdcall" fn() void,
    GetPalette: extern "stdcall" fn() void,
    GetPixelFormat: extern "stdcall" fn() void,
    GetSurfaceDesc: extern "stdcall" fn(iface: *void, desc: *void) u32,
    Initialize: extern "stdcall" fn() void,
    IsLost: extern "stdcall" fn(iface: *void) u32,
    Lock: extern "stdcall" fn(iface: *void, dest: *void, desc: *void, flags: u32, event: *void) u32,
    ReleaseDC: extern "stdcall" fn() void,
    Restore: extern "stdcall" fn(iface: *void) u32,
    SetClipper: extern "stdcall" fn(iface: *void, clipper: *void) u32,
    SetColorKey: extern "stdcall" fn() void,
    SetOverlayPosition: extern "stdcall" fn() void,
    SetPalette: extern "stdcall" fn() void,
    Unlock: extern "stdcall" fn(iface: *void, surface: *void) u32,
    UpdateOverlay: extern "stdcall" fn() void,
    UpdateOverlayDisplay: extern "stdcall" fn() void,
    UpdateOverlayZOrder: extern "stdcall" fn() void,
    GetDDInterface: extern "stdcall" fn() void,
    PageLock: extern "stdcall" fn() void,
    PageUnlock: extern "stdcall" fn() void,
    SetSurfaceDesc: extern "stdcall" fn() void,
    SetPrivateData: extern "stdcall" fn() void,
    GetPrivateData: extern "stdcall" fn() void,
    FreePrivateData: extern "stdcall" fn() void,
    GetUniquenessValue: extern "stdcall" fn() void,
    ChangeUniquenessValue: extern "stdcall" fn() void,
    SetPriority: extern "stdcall" fn() void,
    GetPriority: extern "stdcall" fn() void,
    SetLOD: extern "stdcall" fn() void,
    GetLOD: extern "stdcall" fn() void,
};

const D3dVtbl = struct {
    QueryInterface: extern "stdcall" fn(iface: *void, riid: *const void, out: **void) u32,
    AddRef: extern "stdcall" fn() void,
    Release: extern "stdcall" fn(iface: *void) u32,
    EnumDevices: extern "stdcall" fn() void,
    CreateDevice: extern "stdcall" fn(iface: *void, rclsid: *const void, surface: *void, out: **void) u32,
    CreateVertexBuffer: extern "stdcall" fn() void,
    EnumZBufferFormats: extern "stdcall" fn() void,
    EvictManagedTextures: extern "stdcall" fn() void,
};

const Device7Vtbl = struct {
    QueryInterface: extern "stdcall" fn() void,
    AddRef: extern "stdcall" fn() void,
    Release: extern "stdcall" fn(iface: *void) u32,
    GetCaps: extern "stdcall" fn(iface: *void, caps: *void) u32,
    EnumTextureFormats: extern "stdcall" fn(iface: *void, cb: *const void, ctx: *void) u32,
    BeginScene: extern "stdcall" fn(iface: *void) u32,
    EndScene: extern "stdcall" fn(iface: *void) u32,
    GetDirect3D: extern "stdcall" fn() void,
    SetRenderTarget: extern "stdcall" fn(iface: *void, surface: *void, flags: u32) u32,
    GetRenderTarget: extern "stdcall" fn() void,
    Clear: extern "stdcall" fn(iface: *void, count: u32, rects: *void, flags: u32, color: u32, z: f32, stencil: u32) u32,
    SetTransform: extern "stdcall" fn() void,
    GetTransform: extern "stdcall" fn() void,
    SetViewport: extern "stdcall" fn(iface: *void, data: *void) u32,
    MultiplyTransform: extern "stdcall" fn() void,
    GetViewport: extern "stdcall" fn() void,
    SetMaterial: extern "stdcall" fn() void,
    GetMaterial: extern "stdcall" fn() void,
    SetLight: extern "stdcall" fn() void,
    GetLight: extern "stdcall" fn() void,
    SetRenderState: extern "stdcall" fn(iface: *void, state: u32, value: u32) u32,
    GetRenderState: extern "stdcall" fn(iface: *void, state: u32, out: *u32) u32,
    BeginStateBlock: extern "stdcall" fn() void,
    EndStateBlock: extern "stdcall" fn() void,
    PreLoad: extern "stdcall" fn() void,
    DrawPrimitive: extern "stdcall" fn(iface: *void, prim: u32, fvf: u32, verts: *void, count: u32, flags: u32) u32,
    DrawIndexedPrimitive: extern "stdcall" fn() void,
    SetClipStatus: extern "stdcall" fn() void,
    GetClipStatus: extern "stdcall" fn() void,
    DrawPrimitiveStrided: extern "stdcall" fn() void,
    DrawIndexedPrimitiveStrided: extern "stdcall" fn() void,
    DrawPrimitiveVB: extern "stdcall" fn() void,
    DrawIndexedPrimitiveVB: extern "stdcall" fn() void,
    ComputeSphereVisibility: extern "stdcall" fn() void,
    GetTexture: extern "stdcall" fn(iface: *void, stage: u32, out: **void) u32,
    SetTexture: extern "stdcall" fn(iface: *void, stage: u32, surface: *void) u32,
    GetTextureStageState: extern "stdcall" fn(iface: *void, stage: u32, state: u32, out: *u32) u32,
    SetTextureStageState: extern "stdcall" fn(iface: *void, stage: u32, state: u32, value: u32) u32,
    ValidateDevice: extern "stdcall" fn() void,
    ApplyStateBlock: extern "stdcall" fn() void,
    CaptureStateBlock: extern "stdcall" fn() void,
    DeleteStateBlock: extern "stdcall" fn() void,
    CreateStateBlock: extern "stdcall" fn() void,
    Load: extern "stdcall" fn() void,
    LightEnable: extern "stdcall" fn() void,
    GetLightEnable: extern "stdcall" fn() void,
    SetClipPlane: extern "stdcall" fn() void,
    GetClipPlane: extern "stdcall" fn() void,
    GetInfo: extern "stdcall" fn() void,
};

const DdObj = struct { vtbl: *const DdVtbl };
const Dd7Obj = struct { vtbl: *const Dd7Vtbl };
const ClipperObj = struct { vtbl: *const ClipperVtbl };
const Surface7Obj = struct { vtbl: *const Surface7Vtbl };
const D3dObj = struct { vtbl: *const D3dVtbl };
const Device7Obj = struct { vtbl: *const Device7Vtbl };

fn ddVtbl(p: *void) *const DdVtbl {
    const o: *const DdObj = @ptrCast(*const DdObj, p);
    return o.vtbl;
}
fn dd7Vtbl(p: *void) *const Dd7Vtbl {
    const o: *const Dd7Obj = @ptrCast(*const Dd7Obj, p);
    return o.vtbl;
}
fn clipperVtbl(p: *void) *const ClipperVtbl {
    const o: *const ClipperObj = @ptrCast(*const ClipperObj, p);
    return o.vtbl;
}
fn surfaceVtbl(p: *void) *const Surface7Vtbl {
    const o: *const Surface7Obj = @ptrCast(*const Surface7Obj, p);
    return o.vtbl;
}
fn d3dVtbl(p: *void) *const D3dVtbl {
    const o: *const D3dObj = @ptrCast(*const D3dObj, p);
    return o.vtbl;
}
fn device7Vtbl(p: *void) *const Device7Vtbl {
    const o: *const Device7Obj = @ptrCast(*const Device7Obj, p);
    return o.vtbl;
}

const DirectDrawCreateFn = extern "stdcall" fn(lpGuid: *void, out: **void, outer: *void) u32;
const DirectDrawCreateExFn = extern "stdcall" fn(lpGuid: *void, out: **void, iid: *const void, outer: *void) u32;
const GetDIBitsFn = extern "stdcall" fn(dc: *void, bmp: *void, start: u32, lines: u32, bits: *void, bmi: *void, usage: u32) i32;

// --- resource cleanup -------------------------------------------------------
fn resetState() void {
    const s = &g_state;
    s.hwnd = nullVoid();
    s.dd_lib = nullVoid();
    s.dd_create_proc = nullVoid();
    s.dd_create_ex_proc = nullVoid();
    s.dd_v1 = nullVoid();
    s.dd7 = nullVoid();
    s.owned_dd7 = false;
    s.d3d = nullVoid();
    s.device = nullVoid();
    s.primary = nullVoid();
    s.owned_primary = false;
    s.clipper = nullVoid();
    s.target = nullVoid();
    s.present_stage = nullVoid();
    s.target_rgb32 = false;
    s.max_tex_w = 0;
    s.max_tex_h = 0;
    s.tex_requires_pow2 = false;
    s.render_bit_depth = 0;
    s.cell_w = 0;
    s.cell_h = 0;
    s.atlas = nullVoid();
    s.atlas_format = .a8r8g8b8;
    s.pix_tex = nullVoid();
    s.pix_w = 0;
    s.pix_h = 0;
    s.pix_tex_w = 0;
    s.pix_tex_h = 0;
    s.pix_format = 0;
    s.pix_need_clear = false;
    s.pix_stage_ready = false;
    s.scroll_tex = nullVoid();
    s.scroll_stage = nullVoid();
    s.scroll_w = 0;
    s.scroll_h = 0;
    s.scroll_disabled = false;
    s.mask_ok = false;
    s.client_w = 0;
    s.client_h = 0;
    s.atlas_w = 0;
    s.atlas_h = 0;
    s.theme = 0;
    s.need_clear = false;
    s.state_dirty = true;
    s.in_cell_scene = false;
    s.cell_frame_valid = false;
    s.open = false;
    s.lost = false;
}

fn releaseSurface(p: *void) void {
    if (!@isWindows()) return;
    if (!isNull(p)) {
        _ = surfaceVtbl(p).Release(p);
    }
}

fn releaseDdObj(p: *void) void {
    if (!@isWindows()) return;
    if (!isNull(p)) {
        _ = ddVtbl(p).Release(p);
    }
}

fn releaseDd7Obj(p: *void) void {
    if (!@isWindows()) return;
    if (!isNull(p)) {
        _ = dd7Vtbl(p).Release(p);
    }
}

fn probeD3d7Obj(dd7: *void) bool {
    if (@isWindows()) {
        if (isNull(dd7)) return false;
        var d3d_raw: *void = nullVoid();
        const hr = dd7Vtbl(dd7).QueryInterface(dd7,
            @ptrCast(*const void, &IID_D3D7), &d3d_raw);
        logD3d7Hr("d3d7Open stage=ddraw_d3d7_probe", hr);
        if (hr != S_OK or isNull(d3d_raw)) return false;
        releaseDd7Obj(d3d_raw);
        return true;
    }
    return false;
}

fn releaseScrollCopy(s: *D3d7State) void {
    if (@isWindows()) {
        if (!isNull(s.scroll_tex)) {
            if (!isNull(s.device)) {
                _ = device7Vtbl(s.device).SetTexture(s.device, 0, nullVoid());
            }
            _ = surfaceVtbl(s.scroll_tex).Release(s.scroll_tex);
        }
        if (!isNull(s.scroll_stage)) {
            _ = surfaceVtbl(s.scroll_stage).Release(s.scroll_stage);
        }
    }
    s.scroll_tex = nullVoid();
    s.scroll_stage = nullVoid();
    s.scroll_w = 0;
    s.scroll_h = 0;
    s.pix_stage_ready = false;
    s.state_dirty = true;
    s.cell_frame_valid = false;
}

fn releasePresentStage(s: *D3d7State) void {
    if (@isWindows()) {
        if (!isNull(s.present_stage)) {
            _ = surfaceVtbl(s.present_stage).Release(s.present_stage);
        }
    }
    s.present_stage = nullVoid();
}

fn cleanupState() void {
    if (@isWindows()) {
        const s = &g_state;
        const owned = std_present.D3d7Owned{
            .has_atlas = !isNull(s.atlas),
            .has_target = !isNull(s.target),
            .has_device = !isNull(s.device),
            .has_d3d = !isNull(s.d3d),
            .has_primary = !isNull(s.primary),
            .has_clipper = !isNull(s.clipper),
            .owns_primary = s.owned_primary,
            .has_ddraw7 = !isNull(s.dd7),
            .owns_ddraw7 = s.owned_dd7,
            .has_ddraw_v1 = !isNull(s.dd_v1),
            .has_lib = !isNull(s.dd_lib),
        };
        if (!isNull(s.pix_tex)) {
            if (!isNull(s.device)) {
                _ = device7Vtbl(s.device).SetTexture(s.device, 0, nullVoid());
            }
            _ = surfaceVtbl(s.pix_tex).Release(s.pix_tex);
            s.pix_tex = nullVoid();
        }
        if (!isNull(s.scroll_tex)) {
            if (!isNull(s.device)) {
                _ = device7Vtbl(s.device).SetTexture(s.device, 0, nullVoid());
            }
            _ = surfaceVtbl(s.scroll_tex).Release(s.scroll_tex);
            s.scroll_tex = nullVoid();
        }
        if (!isNull(s.scroll_stage)) {
            _ = surfaceVtbl(s.scroll_stage).Release(s.scroll_stage);
            s.scroll_stage = nullVoid();
        }
        releasePresentStage(s);
        s.pix_stage_ready = false;
        const plan = std_present.d3d7CleanupPlan(owned);
        if (plan.release_device) {
            _ = device7Vtbl(s.device).Release(s.device);
        }
        if (plan.release_atlas) {
            _ = surfaceVtbl(s.atlas).Release(s.atlas);
        }
        if (plan.release_target) {
            _ = surfaceVtbl(s.target).Release(s.target);
        }
        if (plan.release_d3d) {
            _ = d3dVtbl(s.d3d).Release(s.d3d);
        }
        if (plan.release_clipper) {
            _ = clipperVtbl(s.clipper).Release(s.clipper);
        }
        if (plan.release_primary) {
            _ = surfaceVtbl(s.primary).Release(s.primary);
        }
        if (plan.release_ddraw7) {
            _ = dd7Vtbl(s.dd7).Release(s.dd7);
        }
        if (plan.release_ddraw_v1) {
            _ = ddVtbl(s.dd_v1).Release(s.dd_v1);
        }
        if (plan.free_library) {
            _ = win.FreeLibrary(s.dd_lib);
        }
    }
    resetState();
}

// --- surface creation -------------------------------------------------------
fn createSurface(s: *D3d7State, ddsd: *DdSurfaceDesc2) *void {
    if (@isWindows()) {
        var raw: *void = nullVoid();
        const hr = dd7Vtbl(s.dd7).CreateSurface(s.dd7, @ptrCast(*void, ddsd), &raw, nullVoid());
        if (hr != S_OK or isNull(raw)) {
            logD3d7Hr("d3d7Open stage=create_surface", hr);
            return nullVoid();
        }
        return raw;
    }
    return nullVoid();
}

fn makePrimary(s: *D3d7State) *void {
    if (@isWindows()) {
        var ddsd = zeroDesc();
        ddsd.dwFlags = DDSD_CAPS;
        ddsd.ddsCaps.dwCaps = DDSCAPS_PRIMARYSURFACE;
        return createSurface(s, &ddsd);
    }
    return nullVoid();
}

fn makeTarget(s: *D3d7State, w: u32, h: u32, rgb32: bool) *void {
    if (@isWindows()) {
        var ddsd = zeroDesc();
        ddsd.dwFlags = DDSD_CAPS | DDSD_HEIGHT | DDSD_WIDTH | DDSD_PIXELFORMAT;
        ddsd.dwHeight = h;
        ddsd.dwWidth = w;
        ddsd.pfSize = 32;
        ddsd.pfFlags = DDPF_RGB;
        if (rgb32) {
            ddsd.pfBitCount = 32;
            ddsd.pfRMask = 0x00FF0000;
            ddsd.pfGMask = 0x0000FF00;
            ddsd.pfBMask = 0x000000FF;
            ddsd.pfAMask = 0;
        } else {
            ddsd.pfBitCount = 16;
            ddsd.pfRMask = 0xF800;
            ddsd.pfGMask = 0x07E0;
            ddsd.pfBMask = 0x001F;
            ddsd.pfAMask = 0;
        }
        ddsd.ddsCaps.dwCaps = DDSCAPS_OFFSCREENPLAIN | DDSCAPS_3DDEVICE;
        return createSurface(s, &ddsd);
    }
    return nullVoid();
}

fn makeSystemOffscreen(s: *D3d7State, w: u32, h: u32, rgb32: bool) *void {
    if (@isWindows()) {
        if (w == 0 or h == 0) return nullVoid();
        var ddsd = zeroDesc();
        ddsd.dwFlags = DDSD_CAPS | DDSD_HEIGHT | DDSD_WIDTH | DDSD_PIXELFORMAT;
        ddsd.dwHeight = h;
        ddsd.dwWidth = w;
        ddsd.pfSize = 32;
        ddsd.pfFlags = DDPF_RGB;
        if (rgb32) {
            ddsd.pfBitCount = 32;
            ddsd.pfRMask = 0x00FF0000;
            ddsd.pfGMask = 0x0000FF00;
            ddsd.pfBMask = 0x000000FF;
            ddsd.pfAMask = 0;
        } else {
            ddsd.pfBitCount = 16;
            ddsd.pfRMask = 0xF800;
            ddsd.pfGMask = 0x07E0;
            ddsd.pfBMask = 0x001F;
            ddsd.pfAMask = 0;
        }
        ddsd.ddsCaps.dwCaps = DDSCAPS_OFFSCREENPLAIN | DDSCAPS_SYSTEMMEMORY;
        return createSurface(s, &ddsd);
    }
    return nullVoid();
}

fn atlasFormatAt(idx: u32) std_present.D3d7AtlasFormat {
    if (idx == 0) return .a8r8g8b8;
    if (idx == 1) return .a4r4g4b4;
    return .a1r5g5b5;
}

fn atlasCapsAt(idx: u32) u32 {
    if (idx == 0) return DDSCAPS_TEXTURE | DDSCAPS_3DDEVICE;
    if (idx == 1) {
        return DDSCAPS_TEXTURE | DDSCAPS_3DDEVICE | DDSCAPS_VIDEOMEMORY;
    }
    return DDSCAPS_TEXTURE | DDSCAPS_3DDEVICE | DDSCAPS_SYSTEMMEMORY;
}

fn atlasCapsName(idx: u32) []const u8 {
    if (idx == 0) {
        var s: []const u8 = "default";
        return s;
    }
    if (idx == 1) {
        var s: []const u8 = "video";
        return s;
    }
    var s: []const u8 = "system";
    return s;
}

fn logAtlasSelect(format: std_present.D3d7AtlasFormat, caps_name: []const u8,
    ok: bool, reason: []const u8) void {
    if (!@isWindows()) return;
    if (!d3d7LogEnabled()) return;
    var buf: [160]u8 = undefined;
    var pos: usize = 0;
    appendDiagAscii(buf[0..], &pos, "d3d7AtlasSelect fmt=");
    appendDiagAscii(buf[0..], &pos, std_present.d3d7AtlasFormatName(format));
    appendDiagAscii(buf[0..], &pos, " caps=");
    appendDiagAscii(buf[0..], &pos, caps_name);
    appendDiagAscii(buf[0..], &pos, " result=");
    if (ok) {
        appendDiagAscii(buf[0..], &pos, "ok");
    } else {
        appendDiagAscii(buf[0..], &pos, "fail reason=");
        appendDiagAscii(buf[0..], &pos, reason);
    }
    logD3d7Line(buf[0..pos]);
}

fn makeAtlasTrial(s: *D3d7State, format: std_present.D3d7AtlasFormat,
    caps: u32) *void {
    if (@isWindows()) {
        var ddsd = zeroDesc();
        ddsd.dwFlags = DDSD_CAPS | DDSD_HEIGHT | DDSD_WIDTH | DDSD_PIXELFORMAT;
        ddsd.dwHeight = ATLAS_H;
        ddsd.dwWidth = ATLAS_W;
        ddsd.pfSize = 32;
        const pf = std_present.d3d7AtlasFormatDesc(format);
        ddsd.pfFlags = pf.flags;
        ddsd.pfBitCount = pf.bit_count;
        ddsd.pfRMask = pf.r_mask;
        ddsd.pfGMask = pf.g_mask;
        ddsd.pfBMask = pf.b_mask;
        ddsd.pfAMask = pf.a_mask;
        ddsd.ddsCaps.dwCaps = caps;
        return createSurface(s, &ddsd);
    }
    return nullVoid();
}

fn atlasTrialDescOk(format: std_present.D3d7AtlasFormat, surf: *void) bool {
    if (@isWindows()) {
        var desc = zeroDesc();
        if (surfaceVtbl(surf).GetSurfaceDesc(surf,
            @ptrCast(*void, &desc)) != S_OK) return false;
        if (desc.dwWidth != ATLAS_W or desc.dwHeight != ATLAS_H) return false;
        return std_present.d3d7AtlasFormatMatches(format, desc.pfFlags,
            desc.pfBitCount, desc.pfRMask, desc.pfGMask, desc.pfBMask,
            desc.pfAMask);
    }
    return false;
}

// --- GDI 1bpp mask bake + atlas upload -------------------------------------
fn bakeMask(s: *D3d7State) bool {
    if (@isWindows()) {
        s.mask_ok = false;
        const wdc = win.GetDC(s.hwnd);
        if (isNull(wdc)) return false;
        const mdc = win.CreateCompatibleDC(wdc);
        const bmp = win.CreateBitmap(@intCast(i32, ATLAS_W), @intCast(i32, ATLAS_H), 1, 1, nullVoid());
        _ = win.ReleaseDC(s.hwnd, wdc);
        if (isNull(mdc) or isNull(bmp)) {
            if (!isNull(mdc)) _ = win.DeleteDC(mdc);
            if (!isNull(bmp)) _ = win.DeleteObject(bmp);
            return false;
        }
        const old = win.SelectObject(mdc, bmp);
        var rc = Rect{ .left = 0, .top = 0, .right = @intCast(i32, ATLAS_W), .bottom = @intCast(i32, ATLAS_H) };
        _ = win.FillRect(mdc, @ptrCast(*const void, &rc), win.GetStockObject(BLACK_BRUSH));
        _ = win.SetBkMode(mdc, TRANSPARENT);
        _ = win.SetTextColor(mdc, 0x00FFFFFF);
        const font = win.GetStockObject(SYSTEM_FIXED_FONT);
        const old_font = win.SelectObject(mdc, font);
        var idx: u32 = 0;
        while (idx < GLYPH_COUNT) : (idx += 1) {
            var ch: [1]u8 = undefined;
            ch[0] = @intCast(u8, GLYPH_FIRST + idx);
            _ = win.TextOutA(mdc, @intCast(i32, idx * 8), 0,
                @ptrCast([*]const u8, &ch[0]), 1);
        }
        _ = win.SelectObject(mdc, old_font);
        _ = win.SelectObject(mdc, old);

        var dll_name: [16]u8 = undefined;
        copyCstr("gdi32.dll", dll_name[0..]);
        const lib = win.LoadLibraryA(@ptrCast([*]const u8, &dll_name[0]));
        if (isNull(lib)) {
            _ = win.DeleteObject(bmp);
            _ = win.DeleteDC(mdc);
            return false;
        }
        var fn_name: [16]u8 = undefined;
        copyCstr("GetDIBits", fn_name[0..]);
        const proc = win.GetProcAddress(lib, @ptrCast([*]const u8, &fn_name[0]));
        if (isNull(proc)) {
            _ = win.FreeLibrary(lib);
            _ = win.DeleteObject(bmp);
            _ = win.DeleteDC(mdc);
            return false;
        }
        var bmi = BitmapInfoMono{
            .header = BitmapInfoHeader{
                .biSize = 40,
                .biWidth = @intCast(i32, ATLAS_W),
                .biHeight = @intCast(i32, ATLAS_H),
                .biPlanes = 1,
                .biBitCount = 1,
                .biCompression = BI_RGB,
                .biSizeImage = @intCast(u32, ATLAS_MASK_BYTES),
                .biXPelsPerMeter = 0,
                .biYPelsPerMeter = 0,
                .biClrUsed = 0,
                .biClrImportant = 0,
            },
            .colors = [2]u32{ 0, 0 },
        };
        const getdibits: GetDIBitsFn = @ptrCast(GetDIBitsFn, proc);
        const lines = getdibits(mdc, bmp, 0, ATLAS_H,
            @ptrCast(*void, &s.mask[0]), @ptrCast(*void, &bmi), DIB_RGB_COLORS);
        _ = win.FreeLibrary(lib);
        _ = win.DeleteObject(bmp);
        _ = win.DeleteDC(mdc);
        if (lines != @intCast(i32, ATLAS_H)) return false;
        // GetDIBits returns bottom-up rows; flip in place to top-down mask.
        var tmp: [ATLAS_ROW_BYTES]u8 = undefined;
        var row: usize = 0;
        while (row < 16) : (row += 1) {
            const other: usize = 31 - row;
            const r0: usize = row * ATLAS_ROW_BYTES;
            const r1: usize = other * ATLAS_ROW_BYTES;
            var c: usize = 0;
            while (c < ATLAS_ROW_BYTES) : (c += 1) tmp[c] = s.mask[r0 + c];
            c = 0;
            while (c < ATLAS_ROW_BYTES) : (c += 1) s.mask[r0 + c] = s.mask[r1 + c];
            c = 0;
            while (c < ATLAS_ROW_BYTES) : (c += 1) s.mask[r1 + c] = tmp[c];
        }
        const active = std_present.d3d7AtlasGlyphActiveRect('A',
            s.cell_w, s.cell_h);
        if (active.w == 0 or active.h == 0) return false;
        if (!std_present.d3d7MaskRectHasContrast(s.mask[0..], ATLAS_MASK_STRIDE,
            active)) return false;
        s.mask_ok = true;
        return true;
    }
    return false;
}

fn uploadAtlasSurface(s: *D3d7State, surf: *void,
    format: std_present.D3d7AtlasFormat) bool {
    if (@isWindows()) {
        if (!s.mask_ok or isNull(surf)) return false;
        var desc = zeroDesc();
        var hr = surfaceVtbl(surf).Lock(surf, nullVoid(),
            @ptrCast(*void, &desc), DDLOCK_WAIT | DDLOCK_WRITEONLY, nullVoid());
        if (hr != S_OK) return false;
        if (isNull(desc.lpSurface)) {
            _ = surfaceVtbl(surf).Unlock(surf, nullVoid());
            return false;
        }
        var ok = false;
        const min_pitch: u32 = ATLAS_W *
            std_present.d3d7AtlasFormatBpp(format);
        if (desc.lPitch >= min_pitch and desc.lPitch <= 65536) {
            const len: usize = @intCast(usize, desc.lPitch) *
                @intCast(usize, ATLAS_H);
            const dstp: [*]u8 = @ptrCast([*]u8, desc.lpSurface);
            ok = std_present.d3d7AtlasFixup(dstp[0..len], desc.lPitch,
                s.mask[0..ATLAS_MASK_BYTES], ATLAS_MASK_STRIDE, ATLAS_W,
                ATLAS_H, format);
        }
        hr = surfaceVtbl(surf).Unlock(surf, nullVoid());
        return ok and hr == S_OK;
    }
    return false;
}

fn uploadAtlas(s: *D3d7State) bool {
    if (@isWindows()) {
        if (isNull(s.atlas)) return false;
        return uploadAtlasSurface(s, s.atlas, s.atlas_format);
    }
    return false;
}

fn atlasSelfTest(s: *D3d7State, test_target: *void) bool {
    if (@isWindows()) {
        if (isNull(s.device) or isNull(test_target)) return false;
        if (!applyStateWithDiag(s, false)) return false;
        const cw: u32 = s.cell_w;
        const ch: u32 = s.cell_h;
        if (cw == 0 or ch == 0 or cw > 8 or ch > 16) return false;
        var q: std_present.D3d7Quad = undefined;
        const q_ok = std_present.d3d7GlyphQuadMetrics(&q, 'A',
            0, 0, @intCast(i32, cw), @intCast(i32, ch), cw, ch,
            std_present.d3d7Diffuse(0x00FFFFFF, 255));
        if (!q_ok) return false;
        var tris: [6]std_present.D3d7Vertex = undefined;
        std_present.d3d7QuadTriangles(&q, &tris);
        const dev = device7Vtbl(s.device);
        if (dev.BeginScene(s.device) != S_OK) return false;
        var ok = true;
        const black = std_present.d3d7Diffuse(0, 255);
        if (dev.Clear(s.device, 0, nullVoid(), D3DCLEAR_TARGET, black,
            1.0, 0) != S_OK) ok = false;
        if (ok) {
            if (dev.DrawPrimitive(s.device, D3DPT_TRIANGLELIST,
                std_present.D3D7_FVF, @ptrCast(*void, &tris[0]), 6, 0) != S_OK) {
                ok = false;
            }
        }
        if (dev.EndScene(s.device) != S_OK) ok = false;
        if (!ok) return false;
        const stride: u32 = cw * 2;
        const need: usize = @intCast(usize, stride) * @intCast(usize, ch);
        if (need > 256) return false;
        var out: [256]u8 = undefined;
        if (!readSurfaceRectBpp(s, test_target, 0, 0, cw, ch, 2,
            out[0..need], stride)) return false;
        const rect = std_present.d3d7AtlasGlyphActiveRect('A', cw, ch);
        if (rect.w != cw or rect.h != ch) return false;
        const fg: u16 = std_present.d3d7Rgb565(0x00FFFFFF);
        var y: u32 = 0;
        while (y < ch) : (y += 1) {
            const my: u32 = rect.y + y;
            const mrow: usize = @intCast(usize, my) *
                @intCast(usize, ATLAS_MASK_STRIDE);
            var x: u32 = 0;
            while (x < cw) : (x += 1) {
                const mx: u32 = rect.x + x;
                const mbyte: u8 = s.mask[mrow +
                    @intCast(usize, mx >> 3)];
                const on: bool = (@intCast(u32, mbyte) &
                    (0x80 >> (mx & 7))) != 0;
                const expect: u16 = if (on) fg else 0;
                const off: usize = @intCast(usize, y * stride + x * 2);
                const got: u16 = @intCast(u16, out[off]) |
                    (@intCast(u16, out[off + 1]) << 8);
                if (got != expect) return false;
            }
        }
        return true;
    }
    return false;
}

fn selectAtlas(s: *D3d7State) bool {
    if (@isWindows()) {
        if (isNull(s.device) or isNull(s.dd7) or isNull(s.target)) return false;
        if (!s.mask_ok) return false;
        var temp_target: *void = nullVoid();
        var test_target: *void = s.target;
        if (s.target_rgb32) {
            temp_target = makeTarget(s, s.client_w, s.client_h, false);
            if (isNull(temp_target)) return false;
            test_target = temp_target;
        }
        const dev = device7Vtbl(s.device);
        if (dev.SetRenderTarget(s.device, test_target, 0) != S_OK) {
            if (!isNull(temp_target)) releaseSurface(temp_target);
            return false;
        }
        if (!applyViewport(s)) {
            _ = dev.SetRenderTarget(s.device, s.target, 0);
            if (!isNull(temp_target)) releaseSurface(temp_target);
            return false;
        }
        var chosen: *void = nullVoid();
        var chosen_format: std_present.D3d7AtlasFormat = .a8r8g8b8;
        var fi: u32 = 0;
        while (fi < 3 and isNull(chosen)) : (fi += 1) {
            const format = atlasFormatAt(fi);
            var ci: u32 = 0;
            while (ci < 3 and isNull(chosen)) : (ci += 1) {
                const caps = atlasCapsAt(ci);
                const caps_name = atlasCapsName(ci);
                const surf = makeAtlasTrial(s, format, caps);
                if (isNull(surf)) {
                    logAtlasSelect(format, caps_name, false, "create");
                } else {
                    var ok = true;
                    var reason: []const u8 = "";
                    if (!atlasTrialDescOk(format, surf)) {
                        ok = false;
                        reason = "desc";
                    }
                    if (ok and !uploadAtlasSurface(s, surf, format)) {
                        ok = false;
                        reason = "upload";
                    }
                    if (ok) {
                        if (dev.SetTexture(s.device, 0, surf) != S_OK) {
                            ok = false;
                            reason = "bind";
                        }
                    }
                    if (ok and !atlasSelfTest(s, test_target)) {
                        ok = false;
                        reason = "selftest";
                    }
                    _ = dev.SetTexture(s.device, 0, nullVoid());
                    if (ok) {
                        chosen = surf;
                        chosen_format = format;
                        logAtlasSelect(format, caps_name, true, "");
                    } else {
                        releaseSurface(surf);
                        logAtlasSelect(format, caps_name, false, reason);
                    }
                }
            }
        }
        const target_restored =
            dev.SetRenderTarget(s.device, s.target, 0) == S_OK;
        if (!isNull(temp_target)) releaseSurface(temp_target);
        s.state_dirty = true;
        if (!target_restored) {
            if (!isNull(chosen)) releaseSurface(chosen);
            return false;
        }
        if (!isNull(chosen)) {
            s.atlas = chosen;
            s.atlas_format = chosen_format;
            return true;
        }
        s.atlas_format = .a8r8g8b8;
        return false;
    }
    return false;
}

// --- state / present --------------------------------------------------------
fn applyState(s: *D3d7State) bool {
    return applyStateWithDiag(s, d3d7AlphaBlendDiagEnabled());
}

fn applyStateWithDiag(s: *D3d7State, alpha_blend_diag: bool) bool {
    if (@isWindows()) {
        const dev = device7Vtbl(s.device);
        var ok = true;

        if (dev.SetRenderState(s.device, D3DRS_TEXTUREPERSPECTIVE, 0) != S_OK) ok = false;
        if (dev.SetRenderState(s.device, D3DRS_ZENABLE, D3DZB_FALSE) != S_OK) ok = false;
        if (dev.SetRenderState(s.device, D3DRS_SHADEMODE, D3DSHADE_FLAT) != S_OK) ok = false;
        if (dev.SetRenderState(s.device, D3DRS_ZWRITEENABLE, 0) != S_OK) ok = false;
        if (alpha_blend_diag) {
            if (dev.SetRenderState(s.device, D3DRS_ALPHATESTENABLE, 0) != S_OK) ok = false;
        } else {
            if (dev.SetRenderState(s.device, D3DRS_ALPHATESTENABLE, 1) != S_OK) ok = false;
        }
        if (dev.SetRenderState(s.device, D3DRS_LASTPIXEL, 0) != S_OK) ok = false;
        if (dev.SetRenderState(s.device, D3DRS_CULLMODE, D3DCULL_NONE) != S_OK) ok = false;
        if (dev.SetRenderState(s.device, D3DRS_ALPHAREF, 0) != S_OK) ok = false;
        if (dev.SetRenderState(s.device, D3DRS_ALPHAFUNC, D3DCMP_GREATER) != S_OK) ok = false;
        if (dev.SetRenderState(s.device, D3DRS_DITHERENABLE, 0) != S_OK) ok = false;
        if (alpha_blend_diag) {
            if (dev.SetRenderState(s.device, D3DRS_ALPHABLENDENABLE, 1) != S_OK) ok = false;
            if (dev.SetRenderState(s.device, D3DRS_SRCBLEND, D3DBLEND_SRCALPHA) != S_OK) ok = false;
            if (dev.SetRenderState(s.device, D3DRS_DESTBLEND, D3DBLEND_INVSRCALPHA) != S_OK) ok = false;
        } else {
            if (dev.SetRenderState(s.device, D3DRS_ALPHABLENDENABLE, 0) != S_OK) ok = false;
        }
        if (dev.SetRenderState(s.device, D3DRS_FOGENABLE, 0) != S_OK) ok = false;
        if (dev.SetRenderState(s.device, D3DRS_SPECULARENABLE, 0) != S_OK) ok = false;
        if (dev.SetRenderState(s.device, D3DRS_LIGHTING, 0) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_COLOROP, D3DTOP_MODULATE) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_COLORARG1, D3DTA_TEXTURE) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_COLORARG2, D3DTA_DIFFUSE) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_ALPHAOP, D3DTOP_MODULATE) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_ALPHAARG1, D3DTA_TEXTURE) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_ALPHAARG2, D3DTA_DIFFUSE) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_ADDRESSU, D3DTADDRESS_CLAMP) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_ADDRESSV, D3DTADDRESS_CLAMP) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_MAGFILTER, D3DTFG_POINT) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_MINFILTER, D3DTFN_POINT) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_MIPFILTER, D3DTFP_NONE) != S_OK) ok = false;
        return ok;
    }
    return false;
}

// Background quads use the same 28-byte XYZRHW|DIFFUSE|TEX1 vertex layout,
// but SELECTARG2 takes the vertex diffuse directly so atlas texel (0,0) is
// never sampled and alpha test is off. Glyph quads switch back to MODULATE
// texture*diffuse with alpha test enabled, or the diagnostic alpha blend probe
// when Z98_D3D7_ALPHA_BLEND_DIAG=1.
fn applyFillStage(s: *D3d7State) bool {
    if (@isWindows()) {
        const dev = device7Vtbl(s.device);
        var ok = true;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_COLOROP, D3DTOP_SELECTARG2) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_COLORARG1, D3DTA_DIFFUSE) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_COLORARG2, D3DTA_DIFFUSE) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_ALPHAOP, D3DTOP_SELECTARG2) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_ALPHAARG1, D3DTA_DIFFUSE) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_ALPHAARG2, D3DTA_DIFFUSE) != S_OK) ok = false;
        if (dev.SetRenderState(s.device, D3DRS_ALPHATESTENABLE, 0) != S_OK) ok = false;
        return ok;
    }
    return false;
}

fn applyGlyphStage(s: *D3d7State) bool {
    if (@isWindows()) {
        const dev = device7Vtbl(s.device);
        const alpha_blend_diag = d3d7AlphaBlendDiagEnabled();
        var ok = true;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_COLOROP, D3DTOP_MODULATE) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_COLORARG1, D3DTA_TEXTURE) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_COLORARG2, D3DTA_DIFFUSE) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_ALPHAOP, D3DTOP_MODULATE) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_ALPHAARG1, D3DTA_TEXTURE) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_ALPHAARG2, D3DTA_DIFFUSE) != S_OK) ok = false;
        if (alpha_blend_diag) {
            if (dev.SetRenderState(s.device, D3DRS_ALPHATESTENABLE, 0) != S_OK) ok = false;
            if (dev.SetRenderState(s.device, D3DRS_ALPHABLENDENABLE, 1) != S_OK) ok = false;
            if (dev.SetRenderState(s.device, D3DRS_SRCBLEND, D3DBLEND_SRCALPHA) != S_OK) ok = false;
            if (dev.SetRenderState(s.device, D3DRS_DESTBLEND, D3DBLEND_INVSRCALPHA) != S_OK) ok = false;
        } else {
            if (dev.SetRenderState(s.device, D3DRS_ALPHATESTENABLE, 1) != S_OK) ok = false;
        }
        return ok;
    }
    return false;
}

fn applyViewport(s: *D3d7State) bool {
    if (@isWindows()) {
        var vp = D3dViewport7{
            .x = 0,
            .y = 0,
            .width = s.client_w,
            .height = s.client_h,
            .min_z = 0.0,
            .max_z = 1.0,
        };
        const hr = device7Vtbl(s.device).SetViewport(s.device,
            @ptrCast(*void, &vp));
        if (hr != S_OK) logD3d7Hr("d3d7Open stage=viewport", hr);
        return hr == S_OK;
    }
    return false;
}

fn presentTarget(s: *D3d7State) bool {
    if (@isWindows()) {
        if (isNull(s.primary) or isNull(s.target) or isNull(s.hwnd)) return false;
        var crc = Rect{ .left = 0, .top = 0, .right = 0, .bottom = 0 };
        if (win.GetClientRect(s.hwnd, @ptrCast(*void, &crc)) == 0) return false;
        var origin = Point{ .x = crc.left, .y = crc.top };
        if (win.ClientToScreen(s.hwnd, @ptrCast(*void, &origin)) == 0) return false;
        var cw: i32 = crc.right - crc.left;
        var ch: i32 = crc.bottom - crc.top;
        const bw: i32 = @intCast(i32, s.client_w);
        const bh: i32 = @intCast(i32, s.client_h);
        if (cw > bw) cw = bw;
        if (ch > bh) ch = bh;
        // Minimized/0x0 client: nothing to present, not a failure.
        if (cw <= 0 or ch <= 0) return true;
        var dest = Rect{ .left = origin.x, .top = origin.y, .right = origin.x + cw, .bottom = origin.y + ch };
        var src = Rect{ .left = 0, .top = 0, .right = cw, .bottom = ch };
        const hr = surfaceVtbl(s.primary).Blt(s.primary, @ptrCast(*void, &dest),
            s.target, @ptrCast(*void, &src), DDBLT_WAIT, nullVoid());
        return hr == S_OK;
    }
    return false;
}

// --- open/close/lost/restore ------------------------------------------------
fn openWindows(cfg: *const D3d7Config) D3d7Error!D3d7 {
    if (@isWindows()) {
    if (g_opened) {
        logD3d7Line("d3d7Open failed stage=already_open");
        return error.DeviceFailed;
    }
    resetState();
    const s = &g_state;
    if (isNull(cfg.hwnd) or cfg.client_w == 0 or cfg.client_h == 0 or
        cfg.client_w > 0x7FFF or cfg.client_h > 0x7FFF) {
        logD3d7Line("d3d7Open failed stage=config");
        resetState();
        return error.DeviceFailed;
    }
    var aw: u16 = cfg.atlas_w;
    var ah: u16 = cfg.atlas_h;
    if (aw == 0 and ah == 0) {
        aw = 1024;
        ah = 32;
    }
    if (aw != 1024 or ah != 32) {
        logD3d7Line("d3d7Open failed stage=atlas_dims");
        resetState();
        return error.SurfaceFailed;
    }
    if (!std_present.d3d7CellMetricsOk(cfg.cell_w, cfg.cell_h)) {
        logD3d7Line("d3d7Open failed stage=cell_metrics");
        resetState();
        return error.SurfaceFailed;
    }
    s.hwnd = cfg.hwnd;
    s.client_w = cfg.client_w;
    s.client_h = cfg.client_h;
    s.atlas_w = @intCast(u32, aw);
    s.atlas_h = @intCast(u32, ah);
    s.cell_w = @intCast(u32, cfg.cell_w);
    s.cell_h = @intCast(u32, cfg.cell_h);

    // Borrowed ddraw7/primary are a pair from the cell Gfx: DDSCL_NORMAL was
    // already set on ddraw7 and the primary has a clipper. Validate both
    // preconditions instead of silently proceeding on mismatched handles.
    const borrow_dd7 = !isNull(cfg.ddraw7);
    const borrow_primary = !isNull(cfg.primary);
    if (borrow_dd7 != borrow_primary) {
        logD3d7Line("d3d7Open failed stage=borrow_pair");
        resetState();
        return error.DeviceFailed;
    }
    if (borrow_dd7) {
        s.dd7 = cfg.ddraw7;
        s.owned_dd7 = false;
        const coop_hr = dd7Vtbl(s.dd7).TestCooperativeLevel(s.dd7);
        logD3d7Hr("d3d7Open stage=borrow_coop", coop_hr);
        if (coop_hr != S_OK) {
            cleanupState();
            return error.DeviceFailed;
        }
    } else {
        var dll_name: [16]u8 = undefined;
        copyCstr("ddraw.dll", dll_name[0..]);
        const lib = win.LoadLibraryA(@ptrCast([*]const u8, &dll_name[0]));
        if (isNull(lib)) {
            logD3d7Line("d3d7Open failed stage=ddraw_load");
            cleanupState();
            return error.Unavailable;
        }
        s.dd_lib = lib;
        var ex_name: [32]u8 = undefined;
        copyCstr("DirectDrawCreateEx", ex_name[0..]);
        s.dd_create_ex_proc = win.GetProcAddress(lib,
            @ptrCast([*]const u8, &ex_name[0]));
        var fn_name: [32]u8 = undefined;
        copyCstr("DirectDrawCreate", fn_name[0..]);
        s.dd_create_proc = win.GetProcAddress(lib,
            @ptrCast([*]const u8, &fn_name[0]));
        if (isNull(s.dd_create_ex_proc) and isNull(s.dd_create_proc)) {
            logD3d7Line("d3d7Open failed stage=ddraw_proc");
            cleanupState();
            return error.Unavailable;
        }
        const ex_export = !isNull(s.dd_create_ex_proc);
        var ex_ok = false;
        var ex_d3d7 = false;
        var ex_obj: *void = nullVoid();
        if (ex_export) {
            const create_ex: DirectDrawCreateExFn = @ptrCast(
                DirectDrawCreateExFn, s.dd_create_ex_proc);
            const ex_hr = create_ex(nullVoid(), &ex_obj,
                @ptrCast(*const void, &IID_DD7), nullVoid());
            logD3d7Hr("d3d7Open stage=ddraw_create_ex", ex_hr);
            if (ex_hr == S_OK and !isNull(ex_obj)) {
                ex_ok = true;
                ex_d3d7 = probeD3d7Obj(ex_obj);
            } else if (!isNull(ex_obj)) {
                releaseDd7Obj(ex_obj);
                ex_obj = nullVoid();
            }
        }
        if (std_present.d3d7DdrawPath(ex_export, ex_ok, ex_d3d7) == .create_ex) {
            s.dd7 = ex_obj;
            s.owned_dd7 = true;
        } else {
            if (!isNull(ex_obj)) releaseDd7Obj(ex_obj);
            if (ex_export) {
                logD3d7Line("d3d7Open fallback=DirectDrawCreate");
            } else {
                logD3d7Line("d3d7Open fallback=DirectDrawCreate(no ex export)");
            }
            if (isNull(s.dd_create_proc)) {
                logD3d7Line("d3d7Open failed stage=ddraw_proc");
                cleanupState();
                return error.Unavailable;
            }
            const create: DirectDrawCreateFn = @ptrCast(DirectDrawCreateFn,
                s.dd_create_proc);
            var dd_raw: *void = nullVoid();
            var hr = create(nullVoid(), &dd_raw, nullVoid());
            logD3d7Hr("d3d7Open stage=ddraw_create", hr);
            if (hr != S_OK or isNull(dd_raw)) {
                if (!isNull(dd_raw)) releaseDdObj(dd_raw);
                cleanupState();
                return error.DeviceFailed;
            }
            var dd7_raw: *void = nullVoid();
            hr = ddVtbl(dd_raw).QueryInterface(dd_raw,
                @ptrCast(*const void, &IID_DD7), &dd7_raw);
            logD3d7Hr("d3d7Open stage=ddraw7_query", hr);
            releaseDdObj(dd_raw);
            if (hr != S_OK or isNull(dd7_raw)) {
                if (!isNull(dd7_raw)) releaseDd7Obj(dd7_raw);
                cleanupState();
                return error.DeviceFailed;
            }
            _ = probeD3d7Obj(dd7_raw);
            s.dd7 = dd7_raw;
            s.owned_dd7 = true;
        }
        const coop_hr = dd7Vtbl(s.dd7).SetCooperativeLevel(s.dd7, cfg.hwnd,
            DDSCL_NORMAL);
        logD3d7Hr("d3d7Open stage=ddraw_coop", coop_hr);
        if (coop_hr != S_OK) {
            cleanupState();
            return error.DeviceFailed;
        }
    }

    if (borrow_primary) {
        s.primary = cfg.primary;
        s.owned_primary = false;
        var check_clip: *void = nullVoid();
        const chr = surfaceVtbl(s.primary).GetClipper(s.primary, &check_clip);
        if (!isNull(check_clip)) {
            _ = clipperVtbl(check_clip).Release(check_clip);
        }
        logD3d7Hr("d3d7Open stage=borrow_clipper", chr);
        if (chr != S_OK or isNull(check_clip)) {
            cleanupState();
            return error.SurfaceFailed;
        }
    } else {
        s.primary = makePrimary(s);
        if (isNull(s.primary)) {
            logD3d7Line("d3d7Open failed stage=primary");
            cleanupState();
            return error.SurfaceFailed;
        }
        s.owned_primary = true;
        var clip_raw: *void = nullVoid();
        var hr = dd7Vtbl(s.dd7).CreateClipper(s.dd7, 0, &clip_raw, nullVoid());
        logD3d7Hr("d3d7Open stage=clipper_create", hr);
        if (hr != S_OK or isNull(clip_raw)) {
            cleanupState();
            return error.SurfaceFailed;
        }
        s.clipper = clip_raw;
        hr = clipperVtbl(s.clipper).SetHWnd(s.clipper, 0, cfg.hwnd);
        logD3d7Hr("d3d7Open stage=clipper_hwnd", hr);
        if (hr != S_OK) {
            cleanupState();
            return error.SurfaceFailed;
        }
        hr = surfaceVtbl(s.primary).SetClipper(s.primary, s.clipper);
        logD3d7Hr("d3d7Open stage=clipper_set", hr);
        if (hr != S_OK) {
            cleanupState();
            return error.SurfaceFailed;
        }
    }

    s.target = makeTarget(s, cfg.client_w, cfg.client_h, false);
    s.target_rgb32 = false;
    if (isNull(s.target)) {
        logD3d7Line("d3d7Open failed stage=target");
        cleanupState();
        return error.SurfaceFailed;
    }

    var d3d_raw: *void = nullVoid();
    var hr = dd7Vtbl(s.dd7).QueryInterface(s.dd7, @ptrCast(*const void, &IID_D3D7), &d3d_raw);
    logD3d7Hr("d3d7Open stage=d3d7_query(QueryInterface IDirect3D7)", hr);
    if (hr != S_OK or isNull(d3d_raw)) {
        cleanupState();
        return error.DeviceFailed;
    }
    s.d3d = d3d_raw;
    var dev_raw: *void = nullVoid();
    hr = d3dVtbl(s.d3d).CreateDevice(s.d3d, @ptrCast(*const void, &IID_HAL), s.target, &dev_raw);
    logD3d7Hr("d3d7Open stage=device_create(CreateDevice HAL)", hr);
    if (hr != S_OK or isNull(dev_raw)) {
        cleanupState();
        return error.DeviceFailed;
    }
    s.device = dev_raw;
    const rt_hr = device7Vtbl(s.device).SetRenderTarget(s.device, s.target, 0);
    logD3d7Hr("d3d7Open stage=set_render_target", rt_hr);
    if (rt_hr != S_OK) {
        cleanupState();
        return error.DeviceFailed;
    }
    var caps = zeroDeviceDesc7();
    const caps_hr = device7Vtbl(s.device).GetCaps(s.device,
        @ptrCast(*void, &caps));
    logD3d7Hr("d3d7Open stage=device_caps", caps_hr);
    if (caps_hr != S_OK) {
        logD3d7Line("d3d7Open failed stage=device_caps");
        cleanupState();
        return error.DeviceFailed;
    }
    s.max_tex_w = caps.dwMaxTextureWidth;
    s.max_tex_h = caps.dwMaxTextureHeight;
    s.tex_requires_pow2 = std_present.d3d7TextureRequiresPow2(
        caps.dpcTriCaps.dwTextureCaps);
    s.render_bit_depth = caps.dwDeviceRenderBitDepth;
    if (!std_present.d3d7AtlasCapsOk(s.max_tex_w, s.max_tex_h)) {
        logD3d7Line("d3d7Open failed stage=atlas_caps");
        cleanupState();
        return error.SurfaceFailed;
    }
    if (!std_present.d3d7RenderDepthOk(s.render_bit_depth, 16)) {
        logD3d7Line("d3d7Open failed stage=render_depth16");
        cleanupState();
        return error.DeviceFailed;
    }
    if (!applyViewport(s)) {
        logD3d7Line("d3d7Open failed stage=viewport");
        cleanupState();
        return error.DeviceFailed;
    }

    if (!bakeMask(s)) {
        logD3d7Line("d3d7Open failed stage=atlas_bake_mask");
        cleanupState();
        return error.SurfaceFailed;
    }
    if (!selectAtlas(s)) {
        logD3d7Line("d3d7Open failed stage=atlas_create");
        cleanupState();
        return error.SurfaceFailed;
    }
    logD3d7OpenTextureProbes(s);
    s.need_clear = true;
    s.state_dirty = true;
    s.in_cell_scene = false;
    s.open = true;
    g_handle.opaque = s;
    g_opened = true;
    return g_handle;
    } else {
        return error.Unavailable;
    }
}


pub fn d3d7Open(cfg: *const D3d7Config) D3d7Error!D3d7 {
    if (@isWindows()) {
        return openWindows(cfg);
    } else {
        return error.Unavailable;
    }
}

pub fn d3d7Close(d: D3d7) void {
    _ = d;
    if (@isWindows()) {
        if (g_opened) cleanupState();
    }
    g_opened = false;
}

fn surfaceLost(surf: *void) bool {
    if (@isWindows()) {
        if (isNull(surf)) return true;
        return surfaceVtbl(surf).IsLost(surf) == DDERR_SURFACELOST;
    }
    return false;
}

pub fn d3d7Lost(d: D3d7) bool {
    _ = d;
    if (@isWindows()) {
        if (!g_opened) return false;
        const s = &g_state;
        if (!s.open) return false;
        var lost = false;
        if (surfaceLost(s.target)) lost = true;
        if (surfaceLost(s.atlas)) lost = true;
        if (surfaceLost(s.primary)) lost = true;
        if (!isNull(s.pix_tex) and surfaceLost(s.pix_tex)) lost = true;
        if (!isNull(s.present_stage) and surfaceLost(s.present_stage)) lost = true;
        s.lost = lost;
        return lost;
    }
    return false;
}

pub fn d3d7Restore(d: D3d7) bool {
    _ = d;
    if (@isWindows()) {
        if (!g_opened) return false;
        const s = &g_state;
        if (!s.open or isNull(s.target) or isNull(s.atlas) or isNull(s.primary)) return false;
        s.in_cell_scene = false;
        // The scroll copy is scratch; drop and recreate it lazily after a
        // restore, then unbind any bound texture before restoring surfaces.
        releaseScrollCopy(s);
        releasePresentStage(s);
        s.scroll_disabled = false;
        if (!isNull(s.device)) {
            _ = device7Vtbl(s.device).SetTexture(s.device, 0, nullVoid());
        }
        releaseSurface(s.atlas);
        s.atlas = nullVoid();
        s.atlas_format = .a8r8g8b8;
        var ok = true;
        if (surfaceVtbl(s.target).Restore(s.target) != S_OK) ok = false;
        if (surfaceVtbl(s.primary).Restore(s.primary) != S_OK) ok = false;
        if (!isNull(s.pix_tex) and surfaceLost(s.pix_tex)) {
            if (surfaceVtbl(s.pix_tex).Restore(s.pix_tex) != S_OK and
                surfaceLost(s.pix_tex)) ok = false;
        }
        if (!ok) return false;
        if (surfaceLost(s.target) or surfaceLost(s.primary)) return false;
        if (isNull(s.device)) return false;
        if (device7Vtbl(s.device).SetRenderTarget(s.device, s.target, 0) != S_OK) return false;
        if (!applyViewport(s)) return false;
        if (!selectAtlas(s)) return false;
        if (device7Vtbl(s.device).SetRenderTarget(s.device, s.target, 0) != S_OK) return false;
        if (!applyViewport(s)) return false;
        if (!applyState(s)) return false;
        if (device7Vtbl(s.device).SetTexture(s.device, 0, s.atlas) != S_OK) return false;
        s.state_dirty = false;
        s.need_clear = true;
        s.pix_need_clear = true;
        s.pix_stage_ready = false;
        s.cell_frame_valid = false;
        s.lost = false;
        return true;
    }
    return false;
}

// --- D2 batched cell quad presenter ----------------------------------------
// Runs arrive from std_cell with uniform fg/bg/attr per run. Fills are merged
// across same-row/same-bg runs and drawn with SELECTARG2 (no atlas sampling);
// glyphs are drawn as per-cell pre-transformed textured quads with point
// filtering, alpha test (no blend, or diagnostic alpha blend probe), and
// bounded vertex batches.

fn themeColor(theme: u8, idx: u8) u32 {
    if (@isWindows()) return win.paletteRgb(theme, idx);
    return 0;
}

fn cellFail(s: *D3d7State) bool {
    if (@isWindows()) {
        if (s.in_cell_scene and !isNull(s.device)) {
            _ = device7Vtbl(s.device).EndScene(s.device);
        }
    }
    s.in_cell_scene = false;
    s.state_dirty = true;
    s.cell_frame_valid = false;
    return false;
}

fn cellFlush(s: *D3d7State, used: *usize) bool {
    if (@isWindows()) {
        if (used.* == 0) return true;
        if (used.* > std_present.D3D7_BATCH_MAX_QUADS) return false;
        const verts: u32 = @intCast(u32, used.* * 6);
        const hr = device7Vtbl(s.device).DrawPrimitive(s.device,
            D3DPT_TRIANGLELIST, std_present.D3D7_FVF,
            @ptrCast(*void, &g_cell_verts[0]), verts, 0);
        used.* = 0;
        return hr == S_OK;
    }
    used.* = 0;
    return false;
}

fn cellAppendQuad(q: *const std_present.D3d7Quad, used: *usize) void {
    var tris: [6]std_present.D3d7Vertex = undefined;
    std_present.d3d7QuadTriangles(q, &tris);
    const base: usize = used.* * 6;
    var i: usize = 0;
    while (i < 6) : (i += 1) g_cell_verts[base + i] = tris[i];
    used.* += 1;
}

fn cellEmitFill(s: *D3d7State, sx: u32, sy: u32, slen: u32, bg: u8,
    used: *usize) bool {
    if (used.* >= std_present.D3D7_BATCH_MAX_QUADS) {
        if (!cellFlush(s, used)) return false;
    }
    const gw: u32 = s.cell_w;
    const gh: u32 = s.cell_h;
    const px: i32 = @intCast(i32, sx * gw);
    const py: i32 = @intCast(i32, sy * gh);
    const pw: i32 = @intCast(i32, slen * gw);
    const ph: i32 = @intCast(i32, gh);
    const diffuse = std_present.d3d7Diffuse(themeColor(s.theme, bg), 255);
    var q: std_present.D3d7Quad = undefined;
    if (!std_present.d3d7FillQuad(&q, px, py, pw, ph, diffuse)) return false;
    cellAppendQuad(&q, used);
    return true;
}

fn cellPassFills(s: *D3d7State, runs: []const std_cell.Run) bool {
    var used: usize = 0;
    var have = false;
    var span_x: u32 = 0;
    var span_y: u32 = 0;
    var span_len: u32 = 0;
    var span_bg: u8 = 0;
    var i: usize = 0;
    while (i < runs.len) : (i += 1) {
        const r = &runs[i];
        const x: u32 = @intCast(u32, r.x);
        const y: u32 = @intCast(u32, r.y);
        const l: u32 = @intCast(u32, r.len);
        if (!have) {
            have = true;
            span_x = x;
            span_y = y;
            span_len = l;
            span_bg = r.bg;
        } else if (span_y == y and span_x + span_len == x and
            span_bg == r.bg) {
            span_len += l;
        } else {
            if (!cellEmitFill(s, span_x, span_y, span_len, span_bg, &used)) {
                return false;
            }
            span_x = x;
            span_y = y;
            span_len = l;
            span_bg = r.bg;
        }
    }
    if (have) {
        if (!cellEmitFill(s, span_x, span_y, span_len, span_bg, &used)) {
            return false;
        }
    }
    return cellFlush(s, &used);
}

fn cellPassGlyphs(s: *D3d7State, runs: []const std_cell.Run) bool {
    var used: usize = 0;
    const gw: u32 = s.cell_w;
    const gh: u32 = s.cell_h;
    var i: usize = 0;
    while (i < runs.len) : (i += 1) {
        const r = &runs[i];
        const rlen: usize = @intCast(usize, r.len);
        const rx: u32 = @intCast(u32, r.x);
        const ry: u32 = @intCast(u32, r.y);
        var j: usize = 0;
        while (j < rlen) : (j += 1) {
            const cell = r.cells[j];
            if (cell.ch == ' ') continue;
            if (used >= std_present.D3D7_BATCH_MAX_QUADS) {
                if (!cellFlush(s, &used)) return false;
            }
            const px: i32 = @intCast(i32, (rx + @intCast(u32, j)) * gw);
            const py: i32 = @intCast(i32, ry * gh);
            const diffuse = std_present.d3d7Diffuse(
                themeColor(s.theme, cell.fg), 255);
            var q: std_present.D3d7Quad = undefined;
            if (!std_present.d3d7GlyphQuadMetrics(&q, cell.ch, px, py,
                @intCast(i32, gw), @intCast(i32, gh),
                gw, gh, diffuse)) return false;
            cellAppendQuad(&q, &used);
        }
    }
    return cellFlush(s, &used);
}

pub fn d3d7CellBegin(d: D3d7) bool {
    _ = d;
    if (@isWindows()) {
        if (!g_opened) return false;
        const s = &g_state;
        if (!s.open or s.lost or s.in_cell_scene) return false;
        if (isNull(s.device) or isNull(s.target) or isNull(s.atlas)) return false;
        if (!ensureTarget(s, s.client_w, s.client_h, false)) return cellFail(s);
        const dev = device7Vtbl(s.device);
        if (dev.SetRenderTarget(s.device, s.target, 0) != S_OK) {
            return cellFail(s);
        }
        if (s.state_dirty) {
            if (!applyViewport(s)) return cellFail(s);
            if (!applyState(s)) return cellFail(s);
            if (dev.SetTexture(s.device, 0, s.atlas) != S_OK) {
                return cellFail(s);
            }
            s.state_dirty = false;
        }
        s.pix_stage_ready = false;
        if (dev.BeginScene(s.device) != S_OK) return cellFail(s);
        s.in_cell_scene = true;
        s.cell_frame_valid = false;
        if (s.need_clear) {
            const black = std_present.d3d7Diffuse(0, 255);
            if (dev.Clear(s.device, 0, nullVoid(), D3DCLEAR_TARGET,
                black, 1.0, 0) != S_OK) return cellFail(s);
            s.need_clear = false;
        }
        return true;
    }
    return false;
}

pub fn d3d7CellRuns(d: D3d7, runs: []const std_cell.Run, cols: u16,
    rows: u16) bool {
    _ = d;
    if (@isWindows()) {
        if (!g_opened) return false;
        const s = &g_state;
        if (!s.open or !s.in_cell_scene) return false;
        if (cols == 0 or rows == 0) return cellFail(s);
        const need_w: u32 = @intCast(u32, cols) * s.cell_w;
        const need_h: u32 = @intCast(u32, rows) * s.cell_h;
        if (need_w > s.client_w or need_h > s.client_h) return cellFail(s);
        var counts: std_present.D3d7RunQuadCounts = undefined;
        if (!std_present.d3d7CountRunQuads(runs, cols, rows, &counts)) {
            return cellFail(s);
        }
        if (runs.len == 0) return true;
        s.pix_stage_ready = false;
        if (!applyFillStage(s)) return cellFail(s);
        if (!cellPassFills(s, runs)) return cellFail(s);
        if (!applyGlyphStage(s)) return cellFail(s);
        logD3d7StateReadbacks(s);
        if (device7Vtbl(s.device).SetTexture(s.device, 0, s.atlas) != S_OK) {
            return cellFail(s);
        }
        logTextureBindingReadback(s, device7Vtbl(s.device));
        if (!cellPassGlyphs(s, runs)) return cellFail(s);
        return true;
    }
    return false;
}

pub fn d3d7CellEnd(d: D3d7) bool {
    _ = d;
    if (@isWindows()) {
        if (!g_opened) return false;
        const s = &g_state;
        if (!s.open or !s.in_cell_scene) return false;
        const hr = device7Vtbl(s.device).EndScene(s.device);
        s.in_cell_scene = false;
        s.pix_stage_ready = false;
        s.cell_frame_valid = false;
        if (hr != S_OK) {
            s.state_dirty = true;
            return false;
        }
        if (!presentTarget(s)) {
            s.state_dirty = true;
            return false;
        }
        s.cell_frame_valid = true;
        return true;
    }
    return false;
}

// GPU cell scroll over the retained 565 render target. The render target is
// copied with DD7 Blt into a client-sized offscreen-plain staging surface
// (unbinding the target first when the driver allows), then staging pixels are
// Lock/uploaded into a POT-sized 565 texture. The shifted quad samples that POT
// texture while the target is the render target; the target itself is never
// sampled while bound. Only the changed/exposed cells are repainted by the next
// cell present; any failure leaves the caller to invalidate and full-repaint
// the rect.
pub fn d3d7CellScroll(d: D3d7, x: i32, y: i32, w: i32, h: i32,
    dy: i32) bool {
    _ = d;
    if (@isWindows()) {
        if (!g_opened) return false;
        const s = &g_state;
        if (!s.open or s.lost or s.in_cell_scene) return false;
        if (isNull(s.device) or isNull(s.target) or isNull(s.atlas)) return false;
        if (s.target_rgb32 or s.need_clear or !s.cell_frame_valid) return false;
        if (surfaceLost(s.target)) {
            s.lost = true;
            return false;
        }
        var plan: std_present.D3d7ScrollPlan = undefined;
        if (!std_present.d3d7CellScrollPlan(x, y, w, h, dy,
            s.cell_w, s.cell_h, s.client_w, s.client_h, &plan)) return false;
        if (!plan.needs_shift) return true;
        if (!ensureScrollCopy(s)) return false;
        if (isNull(s.scroll_tex) or isNull(s.scroll_stage) or
            isNull(s.target)) return false;
        const dev = device7Vtbl(s.device);
        var src = Rect{
            .left = @intCast(i32, plan.src_x),
            .top = @intCast(i32, plan.src_y),
            .right = @intCast(i32, plan.src_x + plan.src_w),
            .bottom = @intCast(i32, plan.src_y + plan.src_h),
        };
        var dst = Rect{
            .left = src.left,
            .top = src.top,
            .right = src.right,
            .bottom = src.bottom,
        };
        _ = dev.SetRenderTarget(s.device, nullVoid(), 0);
        const hr = surfaceVtbl(s.scroll_stage).Blt(s.scroll_stage,
            @ptrCast(*void, &dst), s.target, @ptrCast(*void, &src),
            DDBLT_WAIT, nullVoid());
        const bind_hr = dev.SetRenderTarget(s.device, s.target, 0);
        if (hr != S_OK or bind_hr != S_OK) {
            s.state_dirty = true;
            s.pix_stage_ready = false;
            s.cell_frame_valid = false;
            if (surfaceLost(s.target)) s.lost = true;
            if (surfaceLost(s.scroll_stage) or surfaceLost(s.scroll_tex)) {
                releaseScrollCopy(s);
            }
            return false;
        }
        if (dev.SetTexture(s.device, 0, nullVoid()) != S_OK) {
            s.state_dirty = true;
            s.pix_stage_ready = false;
            s.cell_frame_valid = false;
            return false;
        }
        var sdesc = zeroDesc();
        var tdesc = zeroDesc();
        var lock_hr = surfaceVtbl(s.scroll_stage).Lock(s.scroll_stage,
            nullVoid(), @ptrCast(*void, &sdesc),
            DDLOCK_WAIT | DDLOCK_READONLY, nullVoid());
        if (lock_hr != S_OK or isNull(sdesc.lpSurface)) {
            if (lock_hr == S_OK) {
                _ = surfaceVtbl(s.scroll_stage).Unlock(s.scroll_stage, nullVoid());
            }
            s.state_dirty = true;
            s.cell_frame_valid = false;
            if (surfaceLost(s.scroll_stage)) releaseScrollCopy(s);
            return false;
        }
        lock_hr = surfaceVtbl(s.scroll_tex).Lock(s.scroll_tex,
            nullVoid(), @ptrCast(*void, &tdesc),
            DDLOCK_WAIT | DDLOCK_WRITEONLY, nullVoid());
        if (lock_hr != S_OK or isNull(tdesc.lpSurface)) {
            if (lock_hr == S_OK) {
                _ = surfaceVtbl(s.scroll_tex).Unlock(s.scroll_tex, nullVoid());
            }
            _ = surfaceVtbl(s.scroll_stage).Unlock(s.scroll_stage, nullVoid());
            s.state_dirty = true;
            s.cell_frame_valid = false;
            if (surfaceLost(s.scroll_tex)) releaseScrollCopy(s);
            return false;
        }
        var copy_ok = true;
        const row_bytes: u64 = @intCast(u64, plan.src_w) * 2;
        const stage_min: u64 = @intCast(u64, s.client_w) * 2;
        const tex_min: u64 = @intCast(u64, s.scroll_w) * 2;
        if (@intCast(u64, sdesc.lPitch) < stage_min or
            @intCast(u64, tdesc.lPitch) < tex_min or
            row_bytes == 0 or plan.src_h == 0) copy_ok = false;
        if (copy_ok) {
            const sp: [*]u8 = @ptrCast([*]u8, sdesc.lpSurface);
            const tp: [*]u8 = @ptrCast([*]u8, tdesc.lpSurface);
            var row: u32 = 0;
            while (row < plan.src_h) : (row += 1) {
                const yy: u64 = @intCast(u64, plan.src_y + row);
                const src_off: usize = @intCast(usize,
                    yy * @intCast(u64, sdesc.lPitch) +
                    @intCast(u64, plan.src_x) * 2);
                const dst_off: usize = @intCast(usize,
                    yy * @intCast(u64, tdesc.lPitch) +
                    @intCast(u64, plan.src_x) * 2);
                copyRowBytes(tp, dst_off, sp, src_off,
                    @intCast(usize, row_bytes));
            }
        }
        const u_tex = surfaceVtbl(s.scroll_tex).Unlock(s.scroll_tex, nullVoid());
        const u_stage = surfaceVtbl(s.scroll_stage).Unlock(s.scroll_stage, nullVoid());
        if (!copy_ok or u_tex != S_OK or u_stage != S_OK) {
            s.state_dirty = true;
            s.cell_frame_valid = false;
            if (surfaceLost(s.scroll_tex) or surfaceLost(s.scroll_stage)) {
                releaseScrollCopy(s);
            }
            return false;
        }
        if (!applyViewport(s)) {
            s.state_dirty = true;
            s.cell_frame_valid = false;
            return false;
        }
        if (!applyState(s)) {
            s.state_dirty = true;
            s.cell_frame_valid = false;
            return false;
        }
        if (!applyScrollStage(s)) {
            s.state_dirty = true;
            s.cell_frame_valid = false;
            return false;
        }
        const texw: u32 = if (s.scroll_w != 0) s.scroll_w else s.client_w;
        const texh: u32 = if (s.scroll_h != 0) s.scroll_h else s.client_h;
        if (texw == 0 or texh == 0) return false;
        const u0: f32 = @floatCast(f32,
            @intToFloat(f64, plan.src_x) / @intToFloat(f64, texw));
        const v0: f32 = @floatCast(f32,
            @intToFloat(f64, plan.src_y) / @intToFloat(f64, texh));
        const u1: f32 = @floatCast(f32,
            @intToFloat(f64, plan.src_x + plan.src_w) / @intToFloat(f64, texw));
        const v1: f32 = @floatCast(f32,
            @intToFloat(f64, plan.src_y + plan.src_h) / @intToFloat(f64, texh));
        var q: std_present.D3d7Quad = undefined;
        if (!std_present.d3d7QuadSetup(&q, plan.dst_x, plan.dst_y,
            plan.dst_w, plan.dst_h, u0, v0, u1, v1, 0xFFFFFFFF)) {
            s.cell_frame_valid = false;
            return false;
        }
        var tris: [6]std_present.D3d7Vertex = undefined;
        std_present.d3d7QuadTriangles(&q, &tris);
        var i: usize = 0;
        while (i < 6) : (i += 1) g_cell_verts[i] = tris[i];
        if (dev.BeginScene(s.device) != S_OK) {
            s.state_dirty = true;
            s.pix_stage_ready = false;
            s.cell_frame_valid = false;
            return false;
        }
        const dhr = dev.DrawPrimitive(s.device, D3DPT_TRIANGLELIST,
            std_present.D3D7_FVF, @ptrCast(*void, &g_cell_verts[0]), 6, 0);
        if (dev.EndScene(s.device) != S_OK or dhr != S_OK) {
            s.state_dirty = true;
            s.pix_stage_ready = false;
            s.cell_frame_valid = false;
            return false;
        }
        s.state_dirty = true;
        s.pix_stage_ready = false;
        s.cell_frame_valid = true;
        return true;
    }
    return false;
}

pub fn d3d7SetTheme(d: D3d7, theme_in: u8) bool {
    _ = d;
    if (@isWindows()) {
        if (!g_opened) return false;
        const s = &g_state;
        if (!s.open) return false;
        var theme = theme_in;
        if (theme > 2) theme = 0;
        if (s.theme != theme) {
            s.theme = theme;
            s.need_clear = true;
            s.cell_frame_valid = false;
        }
        return true;
    }
    return false;
}

pub fn d3d7CellPaletteRgb(d: D3d7, idx: u8) u32 {
    _ = d;
    if (@isWindows()) {
        if (g_opened) return win.paletteRgb(g_state.theme, idx);
        return win.paletteRgb(0, idx);
    }
    return 0;
}

// --- D3D7 pixel texture surface / update / present / scaling ---------------
// Pixel surfaces use 565/RGB32 textures matching the shared PixelFormat enum
// values (0=rgb565, 1=rgb32), a pre-transformed textured quad with nearest
// point filtering and no mips/blend, and a format-matched render target
// (16bpp 565 for cell/RGB565, 32bpp BGRX for RGB32). The destination may
// extend past the client for nearest-scaled clipping; the source rect must
// lie inside the texture. Present blits the clipped target region through the
// DD7 primary.

// True while the process-static D3D7 state is open (owned by cell or pixel).
pub fn d3d7Opened() bool {
    if (@isWindows()) return g_opened;
    return false;
}

pub fn d3d7CurrentFor(hwnd: *void, client_w: u32, client_h: u32) ?D3d7 {
    if (@isWindows()) {
        if (!g_opened or !g_state.open) return null;
        if (@ptrToInt(g_state.hwnd) != @ptrToInt(hwnd)) return null;
        if (g_state.client_w != client_w or g_state.client_h != client_h) return null;
        return g_handle;
    }
    return null;
}

fn releasePixTex(s: *D3d7State) void {
    if (@isWindows()) {
        if (!isNull(s.pix_tex)) {
            if (!isNull(s.device)) {
                _ = device7Vtbl(s.device).SetTexture(s.device, 0, nullVoid());
            }
            s.pix_stage_ready = false;
            _ = surfaceVtbl(s.pix_tex).Release(s.pix_tex);
        }
    }
    s.pix_tex = nullVoid();
    s.pix_w = 0;
    s.pix_h = 0;
    s.pix_tex_w = 0;
    s.pix_tex_h = 0;
    s.pix_format = 0;
    s.pix_need_clear = false;
    s.pix_stage_ready = false;
}

fn makePixelTexture(s: *D3d7State, format: u8, w: u32, h: u32) *void {
    if (@isWindows()) {
        var ddsd = zeroDesc();
        ddsd.dwFlags = DDSD_CAPS | DDSD_HEIGHT | DDSD_WIDTH | DDSD_PIXELFORMAT;
        ddsd.dwHeight = h;
        ddsd.dwWidth = w;
        ddsd.pfSize = 32;
        ddsd.pfFlags = DDPF_RGB;
        if (format == 0) {
            ddsd.pfBitCount = 16;
            ddsd.pfRMask = 0xF800;
            ddsd.pfGMask = 0x07E0;
            ddsd.pfBMask = 0x001F;
            ddsd.pfAMask = 0;
        } else {
            ddsd.pfBitCount = 32;
            ddsd.pfRMask = 0x00FF0000;
            ddsd.pfGMask = 0x0000FF00;
            ddsd.pfBMask = 0x000000FF;
            ddsd.pfAMask = 0;
        }
        ddsd.ddsCaps.dwCaps2 = DDSCAPS2_TEXTUREMANAGE;
        ddsd.ddsCaps.dwCaps = DDSCAPS_TEXTURE;
        var surf = createSurface(s, &ddsd);
        if (isNull(surf)) {
            ddsd.ddsCaps.dwCaps = DDSCAPS_TEXTURE | DDSCAPS_3DDEVICE;
            surf = createSurface(s, &ddsd);
        }
        if (isNull(surf)) {
            ddsd.ddsCaps.dwCaps = DDSCAPS_TEXTURE | DDSCAPS_SYSTEMMEMORY;
            surf = createSurface(s, &ddsd);
        }
        if (isNull(surf)) {
            ddsd.ddsCaps.dwCaps = DDSCAPS_TEXTURE | DDSCAPS_3DDEVICE |
                DDSCAPS_SYSTEMMEMORY;
            surf = createSurface(s, &ddsd);
        }
        if (isNull(surf)) {
            ddsd.ddsCaps.dwCaps = DDSCAPS_TEXTURE | DDSCAPS_3DDEVICE;
            ddsd.ddsCaps.dwCaps2 = 0;
            surf = createSurface(s, &ddsd);
        }
        return surf;
    }
    return nullVoid();
}

// Lazily allocate the bounded scroll-copy pair: a POT-sized 565 texture that
// the shifted quad samples, and a client-sized 565 offscreen-plain staging
// surface that receives DD7 Blt from the retained target and is Lock/updated
// into the POT texture. Budget is checked against the POT texture footprint.
fn ensureScrollCopy(s: *D3d7State) bool {
    if (!@isWindows()) return false;
    const pot_w = std_present.d3d7NextPow2(s.client_w);
    const pot_h = std_present.d3d7NextPow2(s.client_h);
    if (pot_w == 0 or pot_h == 0 or pot_w > s.max_tex_w or
        pot_h > s.max_tex_h) {
        s.scroll_disabled = true;
        return false;
    }
    if (!isNull(s.scroll_tex) and !isNull(s.scroll_stage) and
        s.scroll_w == pot_w and s.scroll_h == pot_h) return true;
    if (s.scroll_disabled) return false;
    if (!std_present.d3d7ScrollCopyBudgetOk(pot_w, pot_h, 2)) {
        s.scroll_disabled = true;
        return false;
    }
    if (!isNull(s.scroll_tex) or !isNull(s.scroll_stage)) releaseScrollCopy(s);
    const tex = makePixelTexture(s, 0, pot_w, pot_h);
    if (isNull(tex)) {
        s.scroll_disabled = true;
        return false;
    }
    const stage = makeSystemOffscreen(s, s.client_w, s.client_h, false);
    if (isNull(stage)) {
        releaseSurface(tex);
        s.scroll_disabled = true;
        return false;
    }
    s.scroll_tex = tex;
    s.scroll_stage = stage;
    s.scroll_w = pot_w;
    s.scroll_h = pot_h;
    return true;
}

fn applyScrollStage(s: *D3d7State) bool {
    if (@isWindows()) {
        if (isNull(s.device) or isNull(s.scroll_tex)) return false;
        const dev = device7Vtbl(s.device);
        var ok = true;
        if (dev.SetRenderState(s.device, D3DRS_ALPHATESTENABLE, 0) != S_OK) ok = false;
        if (dev.SetRenderState(s.device, D3DRS_DITHERENABLE, 0) != S_OK) ok = false;
        if (dev.SetRenderState(s.device, D3DRS_ALPHABLENDENABLE, 0) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_COLOROP,
            D3DTOP_SELECTARG1) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_COLORARG1,
            D3DTA_TEXTURE) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_ALPHAOP,
            D3DTOP_SELECTARG1) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_ALPHAARG1,
            D3DTA_TEXTURE) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_ADDRESSU,
            D3DTADDRESS_CLAMP) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_ADDRESSV,
            D3DTADDRESS_CLAMP) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_MAGFILTER,
            D3DTFG_POINT) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_MINFILTER,
            D3DTFN_POINT) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_MIPFILTER,
            D3DTFP_NONE) != S_OK) ok = false;
        if (dev.SetTexture(s.device, 0, s.scroll_tex) != S_OK) ok = false;
        return ok;
    }
    return false;
}

pub fn d3d7PixelCreate(d: D3d7, format: u8, w: u32, h: u32) bool {
    _ = d;
    if (@isWindows()) {
        if (!g_opened) return false;
        const s = &g_state;
        if (!s.open) return false;
        if (format != 0 and format != 1) return false;
        if (w == 0 or h == 0 or w > 0x7FFF or h > 0x7FFF) return false;
        if (isNull(s.dd7)) return false;
        var tw: u32 = 0;
        var th: u32 = 0;
        if (!std_present.d3d7TextureAllocDims(w, h, s.max_tex_w,
            s.max_tex_h, s.tex_requires_pow2, &tw, &th)) return false;
        const tex = makePixelTexture(s, format, tw, th);
        if (isNull(tex)) return false;
        const old = s.pix_tex;
        s.pix_tex = tex;
        s.pix_w = w;
        s.pix_h = h;
        s.pix_tex_w = tw;
        s.pix_tex_h = th;
        s.pix_format = format;
        s.pix_need_clear = true;
        if (!isNull(old)) {
            if (!isNull(s.device)) {
                _ = device7Vtbl(s.device).SetTexture(s.device, 0, nullVoid());
            }
            s.pix_stage_ready = false;
            _ = surfaceVtbl(old).Release(old);
        } else {
            s.pix_stage_ready = false;
        }
        return true;
    }
    return false;
}

fn copyRowBytes(dst: [*]u8, dst_off: usize, src: [*]const u8,
    src_off: usize, len: usize) void {
    if (len == 0) return;
    const dbase: usize = @ptrToInt(dst) + dst_off;
    const sbase: usize = @ptrToInt(src) + src_off;
    var col: usize = 0;
    if ((dbase & 3) == (sbase & 3)) {
        while (col < len and ((dbase + col) & 3) != 0) : (col += 1) {
            dst[dst_off + col] = src[src_off + col];
        }
        const words: usize = (len - col) / 4;
        if (words > 0) {
            const dp: [*]u32 = @ptrCast([*]u32, dst + dst_off + col);
            const sp: [*]const u32 = @ptrCast([*]const u32, src + src_off + col);
            var wi: usize = 0;
            while (wi < words) : (wi += 1) dp[wi] = sp[wi];
            col += words * 4;
        }
    } else if ((dbase & 1) == (sbase & 1)) {
        while (col < len and ((dbase + col) & 1) != 0) : (col += 1) {
            dst[dst_off + col] = src[src_off + col];
        }
        const halfs: usize = (len - col) / 2;
        if (halfs > 0) {
            const dp: [*]u16 = @ptrCast([*]u16, dst + dst_off + col);
            const sp: [*]const u16 = @ptrCast([*]const u16, src + src_off + col);
            var hi: usize = 0;
            while (hi < halfs) : (hi += 1) dp[hi] = sp[hi];
            col += halfs * 2;
        }
    }
    while (col < len) : (col += 1) {
        dst[dst_off + col] = src[src_off + col];
    }
}

pub fn d3d7PixelUpdate(d: D3d7, pixels: []const u8, pitch: u32) bool {
    _ = d;
    if (@isWindows()) {
        if (!g_opened) return false;
        const s = &g_state;
        if (!s.open or isNull(s.pix_tex)) return false;
        if (pixels.len == 0) return false;
        const bpp: u32 = if (s.pix_format == 0) 2 else 4;
        const row_bytes64: u64 = @intCast(u64, s.pix_w) * @intCast(u64, bpp);
        if (@intCast(u64, pitch) < row_bytes64) return false;
        if (s.pix_h == 0) return false;
        const need64: u64 = @intCast(u64, pitch) * (@intCast(u64, s.pix_h) - 1) +
            row_bytes64;
        if (@intCast(u64, pixels.len) < need64) return false;
        var desc = zeroDesc();
        var hr = surfaceVtbl(s.pix_tex).Lock(s.pix_tex, nullVoid(),
            @ptrCast(*void, &desc), DDLOCK_WAIT | DDLOCK_WRITEONLY, nullVoid());
        if (hr != S_OK) {
            if (surfaceLost(s.pix_tex)) s.lost = true;
            return false;
        }
        if (isNull(desc.lpSurface)) {
            _ = surfaceVtbl(s.pix_tex).Unlock(s.pix_tex, nullVoid());
            return false;
        }
        if (@intCast(u64, desc.lPitch) < row_bytes64) {
            _ = surfaceVtbl(s.pix_tex).Unlock(s.pix_tex, nullVoid());
            return false;
        }
        const srcp: [*]const u8 = pixels.ptr;
        const dstp: [*]u8 = @ptrCast([*]u8, desc.lpSurface);
        const row_bytes: usize = @intCast(usize, row_bytes64);
        const src_pitch: usize = @intCast(usize, pitch);
        const dst_pitch: usize = @intCast(usize, desc.lPitch);
        var y: u32 = 0;
        while (y < s.pix_h) : (y += 1) {
            const soff: usize = @intCast(usize, y) * src_pitch;
            const doff: usize = @intCast(usize, y) * dst_pitch;
            copyRowBytes(dstp, doff, srcp, soff, row_bytes);
        }
        hr = surfaceVtbl(s.pix_tex).Unlock(s.pix_tex, nullVoid());
        return hr == S_OK;
    }
    return false;
}

fn applyPixelStage(s: *D3d7State) bool {
    if (@isWindows()) {
        const dev = device7Vtbl(s.device);
        var ok = true;
        if (dev.SetRenderState(s.device, D3DRS_ALPHATESTENABLE, 0) != S_OK) ok = false;
        if (dev.SetRenderState(s.device, D3DRS_DITHERENABLE, 0) != S_OK) ok = false;
        if (dev.SetRenderState(s.device, D3DRS_ALPHABLENDENABLE, 0) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_COLOROP,
            D3DTOP_SELECTARG1) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_COLORARG1,
            D3DTA_TEXTURE) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_ALPHAOP,
            D3DTOP_SELECTARG1) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_ALPHAARG1,
            D3DTA_TEXTURE) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_ADDRESSU,
            D3DTADDRESS_CLAMP) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_ADDRESSV,
            D3DTADDRESS_CLAMP) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_MAGFILTER,
            D3DTFG_POINT) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_MINFILTER,
            D3DTFN_POINT) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_MIPFILTER,
            D3DTFP_NONE) != S_OK) ok = false;
        if (dev.SetTexture(s.device, 0, s.pix_tex) != S_OK) ok = false;
        return ok;
    }
    return false;
}

fn currentClientSize(s: *D3d7State, out_w: *u32, out_h: *u32) bool {
    if (@isWindows()) {
        if (isNull(s.hwnd)) return false;
        var crc = Rect{ .left = 0, .top = 0, .right = 0, .bottom = 0 };
        if (win.GetClientRect(s.hwnd, @ptrCast(*void, &crc)) == 0) return false;
        const cw = crc.right - crc.left;
        const ch = crc.bottom - crc.top;
        if (cw <= 0 or ch <= 0) return false;
        out_w.* = @intCast(u32, cw);
        out_h.* = @intCast(u32, ch);
        return true;
    }
    return false;
}

fn ensureTarget(s: *D3d7State, cw: u32, ch: u32, want_rgb32: bool) bool {
    if (!@isWindows()) return false;
    if (cw == 0 or ch == 0 or cw > 0x7FFF or ch > 0x7FFF) return false;
    const target_bits: u32 = if (want_rgb32) 32 else 16;
    if (!std_present.d3d7RenderDepthOk(s.render_bit_depth, target_bits)) {
        return false;
    }
    if (cw == s.client_w and ch == s.client_h and !isNull(s.target) and
        s.target_rgb32 == want_rgb32) return true;
    const nt = makeTarget(s, cw, ch, want_rgb32);
    if (isNull(nt)) return false;
    if (!isNull(s.device)) {
        if (device7Vtbl(s.device).SetRenderTarget(s.device, nt, 0) != S_OK) {
            _ = surfaceVtbl(nt).Release(nt);
            return false;
        }
    }
    const old = s.target;
    s.target = nt;
    s.target_rgb32 = want_rgb32;
    releaseScrollCopy(s);
    releasePresentStage(s);
    s.scroll_disabled = false;
    if (!isNull(old)) {
        _ = surfaceVtbl(old).Release(old);
    }
    s.client_w = cw;
    s.client_h = ch;
    s.state_dirty = true;
    s.pix_stage_ready = false;
    s.need_clear = true;
    s.pix_need_clear = true;
    s.cell_frame_valid = false;
    return true;
}

fn ensurePresentStage(s: *D3d7State) bool {
    if (!@isWindows()) return false;
    if (!isNull(s.present_stage)) return true;
    if (s.client_w == 0 or s.client_h == 0) return false;
    s.present_stage = makeSystemOffscreen(s, s.client_w, s.client_h, true);
    return !isNull(s.present_stage);
}

fn presentTargetRect(s: *D3d7State, x: i32, y: i32, w: i32, h: i32) bool {
    if (@isWindows()) {
        if (isNull(s.primary) or isNull(s.target) or isNull(s.hwnd)) return false;
        if (w <= 0 or h <= 0) return true;
        var crc = Rect{ .left = 0, .top = 0, .right = 0, .bottom = 0 };
        if (win.GetClientRect(s.hwnd, @ptrCast(*void, &crc)) == 0) return false;
        var origin = Point{ .x = crc.left, .y = crc.top };
        if (win.ClientToScreen(s.hwnd, @ptrCast(*void, &origin)) == 0) return false;
        var cw: i32 = crc.right - crc.left;
        var ch: i32 = crc.bottom - crc.top;
        const bw: i32 = @intCast(i32, s.client_w);
        const bh: i32 = @intCast(i32, s.client_h);
        if (cw > bw) cw = bw;
        if (ch > bh) ch = bh;
        if (cw <= 0 or ch <= 0) return true;
        var x0 = x;
        var y0 = y;
        var x1 = x + w;
        var y1 = y + h;
        if (x0 < 0) x0 = 0;
        if (y0 < 0) y0 = 0;
        if (x1 > cw) x1 = cw;
        if (y1 > ch) y1 = ch;
        if (x1 <= x0 or y1 <= y0) return true;
        var dest = Rect{
            .left = origin.x + x0,
            .top = origin.y + y0,
            .right = origin.x + x1,
            .bottom = origin.y + y1,
        };
        var src = Rect{ .left = x0, .top = y0, .right = x1, .bottom = y1 };
        if (s.target_rgb32) {
            if (!ensurePresentStage(s)) return false;
            var stage_dest = Rect{ .left = x0, .top = y0, .right = x1, .bottom = y1 };
            const stage_hr = surfaceVtbl(s.present_stage).Blt(s.present_stage,
                @ptrCast(*void, &stage_dest), s.target, @ptrCast(*void, &src),
                DDBLT_WAIT, nullVoid());
            if (stage_hr != S_OK) return false;
            const hr = surfaceVtbl(s.primary).Blt(s.primary,
                @ptrCast(*void, &dest), s.present_stage, @ptrCast(*void, &src),
                DDBLT_WAIT, nullVoid());
            return hr == S_OK;
        }
        const hr = surfaceVtbl(s.primary).Blt(s.primary,
            @ptrCast(*void, &dest), s.target, @ptrCast(*void, &src),
            DDBLT_WAIT, nullVoid());
        return hr == S_OK;
    }
    return false;
}

pub fn d3d7PixelPresent(d: D3d7, x: i32, y: i32, w: i32, h: i32,
    sx: i32, sy: i32, sw: i32, sh: i32, filter: u8) bool {
    _ = d;
    if (@isWindows()) {
        if (!g_opened) return false;
        const s = &g_state;
        if (!s.open) return false;
        if (filter != 0) return false;
        if (isNull(s.device) or isNull(s.target) or isNull(s.pix_tex)) return false;
        if (w <= 0 or h <= 0) return true;
        if (sw <= 0 or sh <= 0 or sx < 0 or sy < 0) return false;
        if (x < -32768 or y < -32768 or x > 32767 or y > 32767) return false;
        if (w > 32767 or h > 32767) return false;
        if (x > 0 and w > 32767 - x) return false;
        if (y > 0 and h > 32767 - y) return false;
        const sxu: u64 = @intCast(u64, sx);
        const syu: u64 = @intCast(u64, sy);
        const swu: u64 = @intCast(u64, sw);
        const shu: u64 = @intCast(u64, sh);
        if (sxu + swu > @intCast(u64, s.pix_w)) return false;
        if (syu + shu > @intCast(u64, s.pix_h)) return false;

        var cw: u32 = 0;
        var ch: u32 = 0;
        if (!currentClientSize(s, &cw, &ch)) return true;
        const want_rgb32 = s.pix_format == 1;
        if (!ensureTarget(s, cw, ch, want_rgb32)) return false;
        const dev = device7Vtbl(s.device);
        if (dev.SetRenderTarget(s.device, s.target, 0) != S_OK) {
            s.state_dirty = true;
            s.pix_stage_ready = false;
            return false;
        }
        if (s.state_dirty) {
            if (!applyViewport(s)) {
                s.state_dirty = true;
                return false;
            }
            if (!applyState(s)) {
                s.state_dirty = true;
                return false;
            }
            s.state_dirty = false;
            s.pix_stage_ready = false;
        }
        if (!s.pix_stage_ready) {
            if (!applyPixelStage(s)) {
                s.pix_stage_ready = false;
                return false;
            }
            s.pix_stage_ready = true;
        }
        const texw: u32 = if (s.pix_tex_w != 0) s.pix_tex_w else s.pix_w;
        const texh: u32 = if (s.pix_tex_h != 0) s.pix_tex_h else s.pix_h;
        if (texw == 0 or texh == 0) return false;
        const u0: f32 = @floatCast(f32, @intToFloat(f64, sx) /
            @intToFloat(f64, texw));
        const v0: f32 = @floatCast(f32, @intToFloat(f64, sy) /
            @intToFloat(f64, texh));
        const u1: f32 = @floatCast(f32, @intToFloat(f64, sx + sw) /
            @intToFloat(f64, texw));
        const v1: f32 = @floatCast(f32, @intToFloat(f64, sy + sh) /
            @intToFloat(f64, texh));
        var q: std_present.D3d7Quad = undefined;
        if (!std_present.d3d7QuadSetup(&q, x, y, w, h, u0, v0, u1, v1,
            0xFFFFFFFF)) return false;
        var tris: [6]std_present.D3d7Vertex = undefined;
        std_present.d3d7QuadTriangles(&q, &tris);
        var i: usize = 0;
        while (i < 6) : (i += 1) g_cell_verts[i] = tris[i];
        s.cell_frame_valid = false;
        if (dev.BeginScene(s.device) != S_OK) {
            s.state_dirty = true;
            s.pix_stage_ready = false;
            return false;
        }
        if (s.pix_need_clear) {
            const black = std_present.d3d7Diffuse(0, 255);
            if (dev.Clear(s.device, 0, nullVoid(), D3DCLEAR_TARGET,
                black, 1.0, 0) != S_OK) {
                _ = dev.EndScene(s.device);
                s.state_dirty = true;
                s.pix_stage_ready = false;
                return false;
            }
            s.pix_need_clear = false;
        }
        const hr = dev.DrawPrimitive(s.device, D3DPT_TRIANGLELIST,
            std_present.D3D7_FVF, @ptrCast(*void, &g_cell_verts[0]), 6, 0);
        if (dev.EndScene(s.device) != S_OK or hr != S_OK) {
            s.state_dirty = true;
            s.pix_stage_ready = false;
            return false;
        }
        if (!presentTargetRect(s, x, y, w, h)) {
            s.state_dirty = true;
            return false;
        }
        return true;
    }
    return false;
}

pub fn d3d7PixelDestroy(d: D3d7) void {
    _ = d;
    if (@isWindows()) {
        if (g_opened) releasePixTex(&g_state);
    }
}

// --- D1 alignment and D2 cell pixel diagnostics -----------------------------
// D1 renders one glyph through the same atlas/quad path and reads the actual
// cw x ch 565 render-target cell back for pixel-exact comparison against the
// CPU mask active subrect.
// D2 adds the batched cell-run presenter and a rectangular target readback
// used by the operator cell pixel-equivalence harness.

pub fn d3d7AtlasMask(d: D3d7) []const u8 {
    _ = d;
    if (@isWindows()) {
        if (!g_opened or !g_state.mask_ok) return g_state.mask[0..0];
        return g_state.mask[0..ATLAS_MASK_BYTES];
    }
    return g_state.mask[0..0];
}

fn readSurfaceRectBpp(s: *D3d7State, surf: *void, px: u32, py: u32,
    w: u32, h: u32, bpp: u32, out: []u8, out_stride: u32) bool {
    if (!@isWindows()) return false;
    if (isNull(surf)) return false;
    if (w == 0 or h == 0 or bpp == 0) return false;
    const row_bytes: u64 = @intCast(u64, w) * @intCast(u64, bpp);
    if (@intCast(u64, out_stride) < row_bytes) return false;
    const need: u64 = @intCast(u64, out_stride) * @intCast(u64, h);
    if (@intCast(u64, out.len) < need) return false;
    if (@intCast(u64, px) + @intCast(u64, w) > @intCast(u64, s.client_w)) return false;
    if (@intCast(u64, py) + @intCast(u64, h) > @intCast(u64, s.client_h)) return false;
    var desc = zeroDesc();
    var hr = surfaceVtbl(surf).Lock(surf, nullVoid(),
        @ptrCast(*void, &desc), DDLOCK_WAIT | DDLOCK_READONLY, nullVoid());
    if (hr != S_OK) return false;
    if (isNull(desc.lpSurface)) {
        _ = surfaceVtbl(surf).Unlock(surf, nullVoid());
        return false;
    }
    var copy_ok = true;
    const min_pitch: u64 = @intCast(u64, s.client_w) * @intCast(u64, bpp);
    if (@intCast(u64, desc.lPitch) < min_pitch) copy_ok = false;
    if (copy_ok) {
        const base: [*]u8 = @ptrCast([*]u8, desc.lpSurface);
        var row: u32 = 0;
        while (row < h) : (row += 1) {
            const sy: u32 = py + row;
            const src_off: usize = @intCast(usize,
                @intCast(u64, sy) * @intCast(u64, desc.lPitch) +
                @intCast(u64, px) * @intCast(u64, bpp));
            const dst_off: usize = @intCast(usize,
                @intCast(u64, row) * @intCast(u64, out_stride));
            var col: usize = 0;
            while (col < @intCast(usize, row_bytes)) : (col += 1) {
                out[dst_off + col] = base[src_off + col];
            }
        }
    }
    hr = surfaceVtbl(surf).Unlock(surf, nullVoid());
    return copy_ok and hr == S_OK;
}

fn readTargetRectBpp(s: *D3d7State, px: u32, py: u32, w: u32, h: u32,
    bpp: u32, out: []u8, out_stride: u32) bool {
    return readSurfaceRectBpp(s, s.target, px, py, w, h, bpp, out,
        out_stride);
}

fn readTargetRect(s: *D3d7State, px: u32, py: u32, w: u32, h: u32,
    out: []u8, out_stride: u32) bool {
    if (!@isWindows()) return false;
    if (s.target_rgb32) return false;
    return readTargetRectBpp(s, px, py, w, h, 2, out, out_stride);
}

fn readTargetRect32(s: *D3d7State, px: u32, py: u32, w: u32, h: u32,
    out: []u8, out_stride: u32) bool {
    if (!@isWindows()) return false;
    if (!s.target_rgb32) return false;
    return readTargetRectBpp(s, px, py, w, h, 4, out, out_stride);
}

fn alignWindows(s: *D3d7State, ch: u8, fg_colorref: u32, bg_colorref: u32,
    px: i32, py: i32, out: []u8, out_stride: u32) bool {
    if (!@isWindows()) return false;
    if (isNull(s.device) or isNull(s.target) or isNull(s.atlas)) return false;
    const gw: i32 = @intCast(i32, s.cell_w);
    const gh: i32 = @intCast(i32, s.cell_h);
    const min_stride: u32 = @intCast(u32, gw * 2);
    const min_len: u64 = @intCast(u64, out_stride) * @intCast(u64, gh);
    if (out_stride < min_stride or @intCast(u64, out.len) < min_len) return false;
    if (px < 0 or py < 0) return false;
    if (px + gw > @intCast(i32, s.client_w) or py + gh > @intCast(i32, s.client_h)) return false;
    if (!ensureTarget(s, s.client_w, s.client_h, false)) return false;
    const dev = device7Vtbl(s.device);
    if (dev.SetRenderTarget(s.device, s.target, 0) != S_OK) return false;
    if (!applyState(s)) return false;
    logD3d7StateReadbacks(s);
    var q: std_present.D3d7Quad = undefined;
    if (!std_present.d3d7GlyphQuadMetrics(&q, ch, px, py, gw, gh,
        s.cell_w, s.cell_h, std_present.d3d7Diffuse(fg_colorref, 255))) return false;
    var verts: [6]std_present.D3d7Vertex = undefined;
    std_present.d3d7QuadTriangles(&q, &verts);
    const bg_d3d = std_present.d3d7Diffuse(bg_colorref, 255);
    s.cell_frame_valid = false;
    if (dev.BeginScene(s.device) != S_OK) {
        return false;
    }
    var ok = true;
    if (dev.Clear(s.device, 0, nullVoid(), D3DCLEAR_TARGET, bg_d3d, 1.0, 0) != S_OK) ok = false;
    if (ok) {
        if (dev.SetTexture(s.device, 0, s.atlas) != S_OK) {
            ok = false;
        } else {
            logTextureBindingReadback(s, dev);
        }
    }
    if (ok) {
        if (dev.DrawPrimitive(s.device, D3DPT_TRIANGLELIST, std_present.D3D7_FVF,
            @ptrCast(*void, &verts[0]), 6, 0) != S_OK) ok = false;
    }
    if (dev.EndScene(s.device) != S_OK) ok = false;
    if (!ok) return false;
    if (!presentTarget(s)) return false;
    return readTargetRect(s, @intCast(u32, px), @intCast(u32, py),
        s.cell_w, s.cell_h, out, out_stride);
}

pub fn d3d7AlignGlyph(d: D3d7, ch: u8, fg_colorref: u32, bg_colorref: u32,
    px: i32, py: i32, out: []u8, out_stride: u32) bool {
    _ = d;
    if (@isWindows()) {
        if (!g_opened or !g_state.open) return false;
        return alignWindows(&g_state, ch, fg_colorref, bg_colorref, px, py, out, out_stride);
    }
    return false;
}

pub fn d3d7ReadTarget(d: D3d7, px: u32, py: u32, w: u32, h: u32,
    out: []u8, out_stride: u32) bool {
    _ = d;
    if (@isWindows()) {
        if (!g_opened or !g_state.open) return false;
        return readTargetRect(&g_state, px, py, w, h, out, out_stride);
    }
    return false;
}

pub fn d3d7ReadTarget32(d: D3d7, px: u32, py: u32, w: u32, h: u32,
    out: []u8, out_stride: u32) bool {
    _ = d;
    if (@isWindows()) {
        if (!g_opened or !g_state.open) return false;
        return readTargetRect32(&g_state, px, py, w, h, out, out_stride);
    }
    return false;
}

pub fn d3d7ReadPrimaryClient(d: D3d7, rx: u32, ry: u32, rw: u32,
    rh: u32, out: []u8, out_stride: u32, out_w: *u32, out_h: *u32) bool {
    _ = d;
    out_w.* = 0;
    out_h.* = 0;
    if (@isWindows()) {
        if (!g_opened or !g_state.open) return false;
        if (rw == 0 or rh == 0) {
            logD3d7Line("d3d7PrimaryReadback failed stage=region");
            return false;
        }
        const s = &g_state;
        if (isNull(s.primary) or isNull(s.hwnd)) {
            logD3d7Line("d3d7PrimaryReadback failed stage=guard");
            return false;
        }
        var crc = Rect{ .left = 0, .top = 0, .right = 0, .bottom = 0 };
        if (win.GetClientRect(s.hwnd, @ptrCast(*void, &crc)) == 0) {
            logD3d7Line("d3d7PrimaryReadback failed stage=client_rect");
            return false;
        }
        var cw: i32 = crc.right - crc.left;
        var ch: i32 = crc.bottom - crc.top;
        const bw: i32 = @intCast(i32, s.client_w);
        const bh: i32 = @intCast(i32, s.client_h);
        if (cw > bw) cw = bw;
        if (ch > bh) ch = bh;
        if (cw <= 0 or ch <= 0) {
            logD3d7Line("d3d7PrimaryReadback failed stage=clipped_client");
            return false;
        }
        const client_w_u: u32 = @intCast(u32, cw);
        const client_h_u: u32 = @intCast(u32, ch);
        if (rx >= client_w_u or ry >= client_h_u) {
            logD3d7Line("d3d7PrimaryReadback failed stage=region_bounds");
            return false;
        }
        var pw: u32 = rw;
        var ph: u32 = rh;
        if (pw > client_w_u - rx) pw = client_w_u - rx;
        if (ph > client_h_u - ry) ph = client_h_u - ry;
        if (pw == 0 or ph == 0) {
            logD3d7Line("d3d7PrimaryReadback failed stage=region");
            return false;
        }
        var origin = Point{ .x = crc.left, .y = crc.top };
        if (win.ClientToScreen(s.hwnd, @ptrCast(*void, &origin)) == 0) {
            logD3d7Line("d3d7PrimaryReadback failed stage=screen_origin");
            return false;
        }
        if (origin.x < 0 or origin.y < 0) {
            logD3d7Line("d3d7PrimaryReadback failed stage=origin_bounds");
            return false;
        }
        const sx: u64 = @intCast(u64, @intCast(u32, origin.x)) +
            @intCast(u64, rx);
        const sy: u64 = @intCast(u64, @intCast(u32, origin.y)) +
            @intCast(u64, ry);
        var sdesc = zeroDesc();
        var hr = surfaceVtbl(s.primary).GetSurfaceDesc(s.primary,
            @ptrCast(*void, &sdesc));
        if (hr != S_OK) {
            logD3d7Line("d3d7PrimaryReadback failed stage=surface_desc");
            return false;
        }
        if (sdesc.pfBitCount != 16 or sdesc.pfRMask != 0xF800 or
            sdesc.pfGMask != 0x07E0 or sdesc.pfBMask != 0x001F) {
            logD3d7Line("d3d7PrimaryReadback failed stage=format");
            return false;
        }
        if (sx + @intCast(u64, pw) > @intCast(u64, sdesc.dwWidth) or
            sy + @intCast(u64, ph) > @intCast(u64, sdesc.dwHeight)) {
            logD3d7Line("d3d7PrimaryReadback failed stage=primary_bounds");
            return false;
        }
        const row_bytes: u64 = @intCast(u64, pw) * 2;
        if (@intCast(u64, out_stride) < row_bytes or
            @intCast(u64, out.len) <
                @intCast(u64, out_stride) * @intCast(u64, ph)) {
            logD3d7Line("d3d7PrimaryReadback failed stage=out_bounds");
            return false;
        }
        var ldesc = zeroDesc();
        hr = surfaceVtbl(s.primary).Lock(s.primary, nullVoid(),
            @ptrCast(*void, &ldesc), DDLOCK_WAIT | DDLOCK_READONLY,
            nullVoid());
        if (hr != S_OK) {
            logD3d7Line("d3d7PrimaryReadback failed stage=lock");
            return false;
        }
        if (isNull(ldesc.lpSurface)) {
            _ = surfaceVtbl(s.primary).Unlock(s.primary, nullVoid());
            logD3d7Line("d3d7PrimaryReadback failed stage=lock_surface");
            return false;
        }
        var copy_ok = true;
        if (@intCast(u64, ldesc.lPitch) <
            @intCast(u64, sdesc.dwWidth) * 2) {
            copy_ok = false;
        }
        if (copy_ok) {
            const base: [*]u8 = @ptrCast([*]u8, ldesc.lpSurface);
            var row: u32 = 0;
            while (row < ph) : (row += 1) {
                const sy_row: u64 = sy + @intCast(u64, row);
                const src_off: usize = @intCast(usize,
                    sy_row * @intCast(u64, ldesc.lPitch) + sx * 2);
                const dst_off: usize = @intCast(usize,
                    @intCast(u64, row) * @intCast(u64, out_stride));
                var col: usize = 0;
                while (col < @intCast(usize, row_bytes)) : (col += 1) {
                    out[dst_off + col] = base[src_off + col];
                }
            }
        }
        hr = surfaceVtbl(s.primary).Unlock(s.primary, nullVoid());
        if (!copy_ok) {
            logD3d7Line("d3d7PrimaryReadback failed stage=pitch");
            return false;
        }
        if (hr != S_OK) {
            logD3d7Line("d3d7PrimaryReadback failed stage=unlock");
            return false;
        }
        out_w.* = pw;
        out_h.* = ph;
        return true;
    }
    return false;
}
