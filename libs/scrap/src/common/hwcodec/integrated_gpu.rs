//! A GPU vendor or low dedicated-memory count cannot prove that a GPU is
//! integrated. Require a positive WDDM hybrid-integrated flag for this LUID.
//! Older drivers and unclassified adapters fall back to software.
use std::{mem, ptr};
use winapi::{
    shared::minwindef::HMODULE,
    um::libloaderapi::{FreeLibrary, GetProcAddress, LoadLibraryExA, LOAD_LIBRARY_SEARCH_SYSTEM32},
};

// ABI from d3dkmthk.h (D3DKMT_OPENADAPTERFROMLUID / D3DKMT_QUERYADAPTERINFO).
#[repr(C)]
struct OpenAdapter {
    low: u32,
    high: i32,
    handle: u32,
}

#[repr(C)]
struct QueryAdapter {
    handle: u32,
    kind: u32,
    data: *mut u32,
    size: u32,
}

struct Gdi(HMODULE);
impl Drop for Gdi {
    fn drop(&mut self) {
        // SAFETY: the guard owns a single successful LoadLibraryExA.
        unsafe { FreeLibrary(self.0) };
    }
}

pub(crate) fn is_integrated(luid: i64) -> bool {
    type Open = unsafe extern "system" fn(*mut OpenAdapter) -> i32;
    type Query = unsafe extern "system" fn(*const QueryAdapter) -> i32;
    type Close = unsafe extern "system" fn(*const u32) -> i32;
    const ADAPTER_TYPE: u32 = 15;
    const HYBRID_INTEGRATED: u32 = 1 << 5;
    const HYBRID_DISCRETE: u32 = 1 << 4;
    // SAFETY: keep the system DLL loaded while calling its exports. Resolve the
    // optional WDDM exports before opening anything. All buffers are local
    // and live through the synchronous calls. Close exactly once on success.
    unsafe {
        let module = LoadLibraryExA(
            b"gdi32.dll\0".as_ptr().cast(),
            ptr::null_mut(),
            LOAD_LIBRARY_SEARCH_SYSTEM32,
        );
        if module.is_null() {
            return false;
        }
        let gdi = Gdi(module);
        let open = GetProcAddress(gdi.0, b"D3DKMTOpenAdapterFromLuid\0".as_ptr().cast());
        let query = GetProcAddress(gdi.0, b"D3DKMTQueryAdapterInfo\0".as_ptr().cast());
        let close = GetProcAddress(gdi.0, b"D3DKMTCloseAdapter\0".as_ptr().cast());
        if open.is_null() || query.is_null() || close.is_null() {
            return false;
        }
        let mut adapter = OpenAdapter {
            low: luid as u32,
            high: (luid >> 32) as i32,
            handle: 0,
        };
        if mem::transmute::<_, Open>(open)(&mut adapter) != 0 {
            return false;
        }
        let mut flags = 0;
        let request = QueryAdapter {
            handle: adapter.handle,
            kind: ADAPTER_TYPE,
            data: &mut flags,
            size: mem::size_of::<u32>() as u32,
        };
        let status = mem::transmute::<_, Query>(query)(&request);
        let closed = mem::transmute::<_, Close>(close)(&adapter.handle);
        status == 0
            && closed == 0
            && flags & (HYBRID_INTEGRATED | HYBRID_DISCRETE) == HYBRID_INTEGRATED
    }
}
