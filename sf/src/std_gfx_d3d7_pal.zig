// std_gfx_d3d7_pal.zig — Z98 std-side D3D7 device/atlas core leaf.
//
// Isolated D3D7 device bring-up and glyph atlas for the conditional D3D7
// presenter. One static D3D7 state per process matches the existing Gfx
// singletons. The device path uses the existing dynamic ddraw.dll
// DirectDrawCreate -> IDirectDraw7::QueryInterface(IID_IDirectDraw7) ->
// QueryInterface(IID_IDirect3D7) -> CreateDevice(IID_IDirect3DHALDevice,
// 16bpp 565 offscreen render target) under DDSCL_NORMAL; present is a DD7
// Blt offscreen->primary (no Flip, no back buffer, no CoInitialize). The glyph
// atlas is a 1024x32 A4R4G4B4 texture (64 KiB, 256 8x16 slots, 95 ASCII used)
// baked once through a GDI 1bpp mask then alpha-fixed up by the pure
// std_present helper. Caller-owned ddraw7/primary may be borrowed from the
// cell Gfx; null config fields create and own them dynamically.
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
};

pub const D3d7State = struct {
    hwnd: *void,
    dd_lib: *void,
    dd_create_proc: *void,
    dd_v1: *void,
    dd7: *void,
    owned_dd7: bool,
    d3d: *void,
    device: *void,
    primary: *void,
    owned_primary: bool,
    clipper: *void,
    target: *void,
    atlas: *void,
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

const Point = struct { x: i32, y: i32 };
const Rect = struct { left: i32, top: i32, right: i32, bottom: i32 };

const DdCaps2 = struct {
    dwCaps: u32,
    dwCaps2: u32,
    dwCaps3: u32,
    dwCaps4: u32,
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

fn copyCstr(s: []const u8, out: []u8) void {
    var n: usize = s.len;
    if (n >= out.len) n = out.len - 1;
    var i: usize = 0;
    while (i < n) : (i += 1) out[i] = s[i];
    out[n] = 0;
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
    GetSurfaceDesc: extern "stdcall" fn() void,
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
    GetCaps: extern "stdcall" fn() void,
    EnumTextureFormats: extern "stdcall" fn() void,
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
    GetRenderState: extern "stdcall" fn() void,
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
    GetTexture: extern "stdcall" fn() void,
    SetTexture: extern "stdcall" fn(iface: *void, stage: u32, surface: *void) u32,
    GetTextureStageState: extern "stdcall" fn() void,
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
const GetDIBitsFn = extern "stdcall" fn(dc: *void, bmp: *void, start: u32, lines: u32, bits: *void, bmi: *void, usage: u32) i32;

// --- resource cleanup -------------------------------------------------------
fn resetState() void {
    const s = &g_state;
    s.hwnd = nullVoid();
    s.dd_lib = nullVoid();
    s.dd_create_proc = nullVoid();
    s.dd_v1 = nullVoid();
    s.dd7 = nullVoid();
    s.owned_dd7 = false;
    s.d3d = nullVoid();
    s.device = nullVoid();
    s.primary = nullVoid();
    s.owned_primary = false;
    s.clipper = nullVoid();
    s.target = nullVoid();
    s.atlas = nullVoid();
    s.mask_ok = false;
    s.client_w = 0;
    s.client_h = 0;
    s.atlas_w = 0;
    s.atlas_h = 0;
    s.theme = 0;
    s.need_clear = false;
    s.state_dirty = true;
    s.in_cell_scene = false;
    s.open = false;
    s.lost = false;
}

fn releaseSurface(p: *void) void {
    if (!@isWindows()) return;
    if (!isNull(p)) {
        _ = surfaceVtbl(p).Release(p);
    }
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
        if (hr != S_OK or isNull(raw)) return nullVoid();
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

fn makeTarget(s: *D3d7State, w: u32, h: u32) *void {
    if (@isWindows()) {
        var ddsd = zeroDesc();
        ddsd.dwFlags = DDSD_CAPS | DDSD_HEIGHT | DDSD_WIDTH | DDSD_PIXELFORMAT;
        ddsd.dwHeight = h;
        ddsd.dwWidth = w;
        ddsd.pfSize = 32;
        ddsd.pfFlags = DDPF_RGB;
        ddsd.pfBitCount = 16;
        ddsd.pfRMask = 0xF800;
        ddsd.pfGMask = 0x07E0;
        ddsd.pfBMask = 0x001F;
        ddsd.pfAMask = 0;
        ddsd.ddsCaps.dwCaps = DDSCAPS_OFFSCREENPLAIN | DDSCAPS_3DDEVICE;
        return createSurface(s, &ddsd);
    }
    return nullVoid();
}

fn makeAtlasSurface(s: *D3d7State) *void {
    if (@isWindows()) {
        var ddsd = zeroDesc();
        ddsd.dwFlags = DDSD_CAPS | DDSD_HEIGHT | DDSD_WIDTH | DDSD_PIXELFORMAT;
        ddsd.dwHeight = ATLAS_H;
        ddsd.dwWidth = ATLAS_W;
        ddsd.pfSize = 32;
        ddsd.pfFlags = DDPF_RGB | DDPF_ALPHAPIXELS;
        ddsd.pfBitCount = 16;
        ddsd.pfRMask = 0x0F00;
        ddsd.pfGMask = 0x00F0;
        ddsd.pfBMask = 0x000F;
        ddsd.pfAMask = 0xF000;
        ddsd.ddsCaps.dwCaps = DDSCAPS_TEXTURE | DDSCAPS_3DDEVICE;
        var surf = createSurface(s, &ddsd);
        if (isNull(surf)) {
            ddsd.ddsCaps.dwCaps = DDSCAPS_TEXTURE | DDSCAPS_3DDEVICE | DDSCAPS_SYSTEMMEMORY;
            surf = createSurface(s, &ddsd);
        }
        return surf;
    }
    return nullVoid();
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
        if (!std_present.d3d7MaskRectHasContrast(s.mask[0..], ATLAS_MASK_STRIDE,
            std_present.d3d7AtlasGlyphRect('A'))) return false;
        s.mask_ok = true;
        return true;
    }
    return false;
}

fn uploadAtlas(s: *D3d7State) bool {
    if (@isWindows()) {
        if (!s.mask_ok) return false;
        var desc = zeroDesc();
        var hr = surfaceVtbl(s.atlas).Lock(s.atlas, nullVoid(),
            @ptrCast(*void, &desc), DDLOCK_WAIT | DDLOCK_WRITEONLY, nullVoid());
        if (hr != S_OK) return false;
        if (isNull(desc.lpSurface)) {
            _ = surfaceVtbl(s.atlas).Unlock(s.atlas, nullVoid());
            return false;
        }
        var ok = false;
        if (desc.lPitch >= 2048 and desc.lPitch <= 65536) {
            const len: usize = @intCast(usize, desc.lPitch) * ATLAS_H;
            const dstp: [*]u8 = @ptrCast([*]u8, desc.lpSurface);
            ok = std_present.d3d7AtlasAlphaFixup(dstp[0..len], desc.lPitch,
                s.mask[0..ATLAS_MASK_BYTES], ATLAS_MASK_STRIDE, ATLAS_W, ATLAS_H);
        }
        hr = surfaceVtbl(s.atlas).Unlock(s.atlas, nullVoid());
        return ok and hr == S_OK;
    }
    return false;
}

// --- state / present --------------------------------------------------------
fn applyState(s: *D3d7State) bool {
    if (@isWindows()) {
        const dev = device7Vtbl(s.device);
        var ok = true;
        if (dev.SetRenderState(s.device, D3DRS_TEXTUREPERSPECTIVE, 0) != S_OK) ok = false;
        if (dev.SetRenderState(s.device, D3DRS_ZENABLE, D3DZB_FALSE) != S_OK) ok = false;
        if (dev.SetRenderState(s.device, D3DRS_SHADEMODE, D3DSHADE_FLAT) != S_OK) ok = false;
        if (dev.SetRenderState(s.device, D3DRS_ZWRITEENABLE, 0) != S_OK) ok = false;
        if (dev.SetRenderState(s.device, D3DRS_ALPHATESTENABLE, 1) != S_OK) ok = false;
        if (dev.SetRenderState(s.device, D3DRS_LASTPIXEL, 0) != S_OK) ok = false;
        if (dev.SetRenderState(s.device, D3DRS_CULLMODE, D3DCULL_NONE) != S_OK) ok = false;
        if (dev.SetRenderState(s.device, D3DRS_ALPHAREF, 0) != S_OK) ok = false;
        if (dev.SetRenderState(s.device, D3DRS_ALPHAFUNC, D3DCMP_GREATER) != S_OK) ok = false;
        if (dev.SetRenderState(s.device, D3DRS_DITHERENABLE, 0) != S_OK) ok = false;
        if (dev.SetRenderState(s.device, D3DRS_ALPHABLENDENABLE, 0) != S_OK) ok = false;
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
// texture*diffuse with alpha test enabled.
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
        var ok = true;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_COLOROP, D3DTOP_MODULATE) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_COLORARG1, D3DTA_TEXTURE) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_COLORARG2, D3DTA_DIFFUSE) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_ALPHAOP, D3DTOP_MODULATE) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_ALPHAARG1, D3DTA_TEXTURE) != S_OK) ok = false;
        if (dev.SetTextureStageState(s.device, 0, D3DTSS_ALPHAARG2, D3DTA_DIFFUSE) != S_OK) ok = false;
        if (dev.SetRenderState(s.device, D3DRS_ALPHATESTENABLE, 1) != S_OK) ok = false;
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
        return device7Vtbl(s.device).SetViewport(s.device,
            @ptrCast(*void, &vp)) == S_OK;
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
    if (g_opened) return error.DeviceFailed;
    resetState();
    const s = &g_state;
    if (isNull(cfg.hwnd) or cfg.client_w == 0 or cfg.client_h == 0 or
        cfg.client_w > 0x7FFF or cfg.client_h > 0x7FFF) {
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
        resetState();
        return error.SurfaceFailed;
    }
    s.hwnd = cfg.hwnd;
    s.client_w = cfg.client_w;
    s.client_h = cfg.client_h;
    s.atlas_w = @intCast(u32, aw);
    s.atlas_h = @intCast(u32, ah);

    // Borrowed ddraw7/primary are a pair from the cell Gfx: DDSCL_NORMAL was
    // already set on ddraw7 and the primary has a clipper. Validate both
    // preconditions instead of silently proceeding on mismatched handles.
    const borrow_dd7 = !isNull(cfg.ddraw7);
    const borrow_primary = !isNull(cfg.primary);
    if (borrow_dd7 != borrow_primary) {
        resetState();
        return error.DeviceFailed;
    }
    if (borrow_dd7) {
        s.dd7 = cfg.ddraw7;
        s.owned_dd7 = false;
        if (dd7Vtbl(s.dd7).TestCooperativeLevel(s.dd7) != S_OK) {
            cleanupState();
            return error.DeviceFailed;
        }
    } else {
        var dll_name: [16]u8 = undefined;
        copyCstr("ddraw.dll", dll_name[0..]);
        const lib = win.LoadLibraryA(@ptrCast([*]const u8, &dll_name[0]));
        if (isNull(lib)) {
            cleanupState();
            return error.Unavailable;
        }
        s.dd_lib = lib;
        var fn_name: [32]u8 = undefined;
        copyCstr("DirectDrawCreate", fn_name[0..]);
        const proc = win.GetProcAddress(lib, @ptrCast([*]const u8, &fn_name[0]));
        if (isNull(proc)) {
            cleanupState();
            return error.Unavailable;
        }
        s.dd_create_proc = proc;
        const create: DirectDrawCreateFn = @ptrCast(DirectDrawCreateFn, proc);
        var dd_raw: *void = nullVoid();
        var hr = create(nullVoid(), &dd_raw, nullVoid());
        if (hr != S_OK or isNull(dd_raw)) {
            cleanupState();
            return error.DeviceFailed;
        }
        s.dd_v1 = dd_raw;
        var dd7_raw: *void = nullVoid();
        hr = ddVtbl(s.dd_v1).QueryInterface(s.dd_v1, @ptrCast(*const void, &IID_DD7), &dd7_raw);
        if (hr != S_OK or isNull(dd7_raw)) {
            cleanupState();
            return error.DeviceFailed;
        }
        s.dd7 = dd7_raw;
        s.owned_dd7 = true;
        hr = dd7Vtbl(s.dd7).SetCooperativeLevel(s.dd7, cfg.hwnd, DDSCL_NORMAL);
        if (hr != S_OK) {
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
        if (chr != S_OK or isNull(check_clip)) {
            cleanupState();
            return error.SurfaceFailed;
        }
    } else {
        s.primary = makePrimary(s);
        if (isNull(s.primary)) {
            cleanupState();
            return error.SurfaceFailed;
        }
        s.owned_primary = true;
        var clip_raw: *void = nullVoid();
        var hr = dd7Vtbl(s.dd7).CreateClipper(s.dd7, 0, &clip_raw, nullVoid());
        if (hr != S_OK or isNull(clip_raw)) {
            cleanupState();
            return error.SurfaceFailed;
        }
        s.clipper = clip_raw;
        hr = clipperVtbl(s.clipper).SetHWnd(s.clipper, 0, cfg.hwnd);
        if (hr != S_OK) {
            cleanupState();
            return error.SurfaceFailed;
        }
        hr = surfaceVtbl(s.primary).SetClipper(s.primary, s.clipper);
        if (hr != S_OK) {
            cleanupState();
            return error.SurfaceFailed;
        }
    }

    s.target = makeTarget(s, cfg.client_w, cfg.client_h);
    if (isNull(s.target)) {
        cleanupState();
        return error.SurfaceFailed;
    }

    var d3d_raw: *void = nullVoid();
    var hr = dd7Vtbl(s.dd7).QueryInterface(s.dd7, @ptrCast(*const void, &IID_D3D7), &d3d_raw);
    if (hr != S_OK or isNull(d3d_raw)) {
        cleanupState();
        return error.DeviceFailed;
    }
    s.d3d = d3d_raw;
    var dev_raw: *void = nullVoid();
    hr = d3dVtbl(s.d3d).CreateDevice(s.d3d, @ptrCast(*const void, &IID_HAL), s.target, &dev_raw);
    if (hr != S_OK or isNull(dev_raw)) {
        cleanupState();
        return error.DeviceFailed;
    }
    s.device = dev_raw;
    if (device7Vtbl(s.device).SetRenderTarget(s.device, s.target, 0) != S_OK) {
        cleanupState();
        return error.DeviceFailed;
    }
    if (!applyViewport(s)) {
        cleanupState();
        return error.DeviceFailed;
    }

    s.atlas = makeAtlasSurface(s);
    if (isNull(s.atlas)) {
        cleanupState();
        return error.SurfaceFailed;
    }
    if (!bakeMask(s)) {
        cleanupState();
        return error.SurfaceFailed;
    }
    if (!uploadAtlas(s)) {
        cleanupState();
        return error.SurfaceFailed;
    }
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
        // The atlas texture may still be bound from the last frame; unbind it
        // before locking/re-uploading, then restore the whole device state.
        if (!isNull(s.device)) {
            _ = device7Vtbl(s.device).SetTexture(s.device, 0, nullVoid());
        }
        var ok = true;
        if (surfaceVtbl(s.target).Restore(s.target) != S_OK) ok = false;
        if (surfaceVtbl(s.atlas).Restore(s.atlas) != S_OK) ok = false;
        if (surfaceVtbl(s.primary).Restore(s.primary) != S_OK) ok = false;
        if (!ok) return false;
        if (!uploadAtlas(s)) return false;
        if (!isNull(s.device)) {
            if (device7Vtbl(s.device).SetRenderTarget(s.device, s.target, 0) != S_OK) return false;
            if (!applyViewport(s)) return false;
            if (!applyState(s)) return false;
            if (device7Vtbl(s.device).SetTexture(s.device, 0, s.atlas) != S_OK) return false;
        }
        s.state_dirty = false;
        s.need_clear = true;
        s.lost = false;
        return true;
    }
    return false;
}

// --- D2 batched cell quad presenter ----------------------------------------
// Runs arrive from std_cell with uniform fg/bg/attr per run. Fills are merged
// across same-row/same-bg runs and drawn with SELECTARG2 (no atlas sampling);
// glyphs are drawn as per-cell pre-transformed textured quads with point
// filtering, alpha test (no blend), and bounded vertex batches.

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
    const gw: u32 = std_present.D3D7_GLYPH_W;
    const gh: u32 = std_present.D3D7_GLYPH_H;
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
    const gw: u32 = std_present.D3D7_GLYPH_W;
    const gh: u32 = std_present.D3D7_GLYPH_H;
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
            if (!std_present.d3d7GlyphQuad(&q, cell.ch, px, py,
                @intCast(i32, gw), @intCast(i32, gh), diffuse)) return false;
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
        if (dev.BeginScene(s.device) != S_OK) return cellFail(s);
        s.in_cell_scene = true;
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
        const need_w: u32 = @intCast(u32, cols) * std_present.D3D7_GLYPH_W;
        const need_h: u32 = @intCast(u32, rows) * std_present.D3D7_GLYPH_H;
        if (need_w > s.client_w or need_h > s.client_h) return cellFail(s);
        var counts: std_present.D3d7RunQuadCounts = undefined;
        if (!std_present.d3d7CountRunQuads(runs, cols, rows, &counts)) {
            return cellFail(s);
        }
        if (runs.len == 0) return true;
        if (!applyFillStage(s)) return cellFail(s);
        if (!cellPassFills(s, runs)) return cellFail(s);
        if (!applyGlyphStage(s)) return cellFail(s);
        if (device7Vtbl(s.device).SetTexture(s.device, 0, s.atlas) != S_OK) {
            return cellFail(s);
        }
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
        if (hr != S_OK) {
            s.state_dirty = true;
            return false;
        }
        if (!presentTarget(s)) {
            s.state_dirty = true;
            return false;
        }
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

// --- D1 alignment and D2 cell pixel diagnostics -----------------------------
// D1 renders one glyph through the same atlas/quad path and reads the 8x16
// 565 render-target cell back for pixel-exact comparison against the CPU mask.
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

fn readTargetRect(s: *D3d7State, px: u32, py: u32, w: u32, h: u32,
    out: []u8, out_stride: u32) bool {
    if (!@isWindows()) return false;
    if (isNull(s.target)) return false;
    if (w == 0 or h == 0) return false;
    const row_bytes: u64 = @intCast(u64, w) * 2;
    if (@intCast(u64, out_stride) < row_bytes) return false;
    const need: u64 = @intCast(u64, out_stride) * @intCast(u64, h);
    if (@intCast(u64, out.len) < need) return false;
    if (@intCast(u64, px) + @intCast(u64, w) > @intCast(u64, s.client_w)) return false;
    if (@intCast(u64, py) + @intCast(u64, h) > @intCast(u64, s.client_h)) return false;
    var desc = zeroDesc();
    var hr = surfaceVtbl(s.target).Lock(s.target, nullVoid(),
        @ptrCast(*void, &desc), DDLOCK_WAIT | DDLOCK_READONLY, nullVoid());
    if (hr != S_OK) return false;
    if (isNull(desc.lpSurface)) {
        _ = surfaceVtbl(s.target).Unlock(s.target, nullVoid());
        return false;
    }
    var copy_ok = true;
    if (@intCast(u64, desc.lPitch) < @intCast(u64, s.client_w) * 2) copy_ok = false;
    if (copy_ok) {
        const base: [*]u8 = @ptrCast([*]u8, desc.lpSurface);
        var row: u32 = 0;
        while (row < h) : (row += 1) {
            const sy: u32 = py + row;
            const src_off: usize = @intCast(usize,
                @intCast(u64, sy) * @intCast(u64, desc.lPitch) +
                @intCast(u64, px) * 2);
            const dst_off: usize = @intCast(usize,
                @intCast(u64, row) * @intCast(u64, out_stride));
            var col: usize = 0;
            while (col < @intCast(usize, row_bytes)) : (col += 1) {
                out[dst_off + col] = base[src_off + col];
            }
        }
    }
    hr = surfaceVtbl(s.target).Unlock(s.target, nullVoid());
    return copy_ok and hr == S_OK;
}

fn alignWindows(s: *D3d7State, ch: u8, fg_colorref: u32, bg_colorref: u32,
    px: i32, py: i32, out: []u8, out_stride: u32) bool {
    if (!@isWindows()) return false;
    if (isNull(s.device) or isNull(s.target) or isNull(s.atlas)) return false;
    const min_len: u64 = @intCast(u64, out_stride) * 16;
    if (out_stride < 16 or @intCast(u64, out.len) < min_len) return false;
    if (px < 0 or py < 0) return false;
    const gw: i32 = @intCast(i32, std_present.D3D7_GLYPH_W);
    const gh: i32 = @intCast(i32, std_present.D3D7_GLYPH_H);
    if (px + gw > @intCast(i32, s.client_w) or py + gh > @intCast(i32, s.client_h)) return false;
    const dev = device7Vtbl(s.device);
    if (dev.SetRenderTarget(s.device, s.target, 0) != S_OK) return false;
    if (!applyState(s)) return false;
    var q: std_present.D3d7Quad = undefined;
    if (!std_present.d3d7GlyphQuad(&q, ch, px, py, gw, gh,
        std_present.d3d7Diffuse(fg_colorref, 255))) return false;
    var verts: [6]std_present.D3d7Vertex = undefined;
    std_present.d3d7QuadTriangles(&q, &verts);
    const bg_d3d = std_present.d3d7Diffuse(bg_colorref, 255);
    if (dev.BeginScene(s.device) != S_OK) {
        return false;
    }
    var ok = true;
    if (dev.Clear(s.device, 0, nullVoid(), D3DCLEAR_TARGET, bg_d3d, 1.0, 0) != S_OK) ok = false;
    if (ok) {
        if (dev.SetTexture(s.device, 0, s.atlas) != S_OK) ok = false;
    }
    if (ok) {
        if (dev.DrawPrimitive(s.device, D3DPT_TRIANGLELIST, std_present.D3D7_FVF,
            @ptrCast(*void, &verts[0]), 6, 0) != S_OK) ok = false;
    }
    if (dev.EndScene(s.device) != S_OK) ok = false;
    if (!ok) return false;
    if (!presentTarget(s)) return false;
    return readTargetRect(s, @intCast(u32, px), @intCast(u32, py),
        8, 16, out, out_stride);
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
