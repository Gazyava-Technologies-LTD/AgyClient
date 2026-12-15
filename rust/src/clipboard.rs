use serde::Serialize;

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ClipboardMedia {
    /// "none" | "image" | "files"
    pub kind: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub mime_type: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub base64_data: Option<String>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub paths: Vec<String>,
}

impl ClipboardMedia {
    pub fn none() -> Self {
        Self {
            kind: "none".to_string(),
            mime_type: None,
            base64_data: None,
            paths: Vec::new(),
        }
    }
}

pub fn read_clipboard_media() -> ClipboardMedia {
    #[cfg(target_os = "windows")]
    {
        win32::read_clipboard_media_win()
    }
    #[cfg(not(target_os = "windows"))]
    {
        ClipboardMedia::none()
    }
}

#[cfg(target_os = "windows")]
mod win32 {
    use std::ffi::c_void;
    use std::ptr;

    use base64::Engine;

    use super::ClipboardMedia;

    const CF_DIB: u32 = 8;
    const CF_HDROP: u32 = 15;

    #[link(name = "user32")]
    extern "system" {
        fn OpenClipboard(hwnd_new_owner: *mut c_void) -> i32;
        fn CloseClipboard() -> i32;
        fn IsClipboardFormatAvailable(format: u32) -> i32;
        fn GetClipboardData(format: u32) -> *mut c_void;
        fn RegisterClipboardFormatW(lpsz_format: *const u16) -> u32;
    }

    #[link(name = "kernel32")]
    extern "system" {
        fn GlobalLock(hmem: *mut c_void) -> *const u8;
        fn GlobalUnlock(hmem: *mut c_void) -> i32;
        fn GlobalSize(hmem: *mut c_void) -> usize;
    }

    #[link(name = "shell32")]
    extern "system" {
        fn DragQueryFileW(
            hdrop: *mut c_void,
            i_file: u32,
            lpsz_file: *mut u16,
            cch: u32,
        ) -> u32;
    }

    struct ClipboardGuard;
    impl Drop for ClipboardGuard {
        fn drop(&mut self) {
            unsafe {
                CloseClipboard();
            }
        }
    }

    pub fn read_clipboard_media_win() -> ClipboardMedia {
        unsafe {
            if OpenClipboard(ptr::null_mut()) == 0 {
                return ClipboardMedia::none();
            }
            let _guard = ClipboardGuard;

            // 1. Explorer-copied files (CF_HDROP)
            if IsClipboardFormatAvailable(CF_HDROP) != 0 {
                let handle = GetClipboardData(CF_HDROP);
                if !handle.is_null() {
                    let count = DragQueryFileW(handle, 0xFFFF_FFFF, ptr::null_mut(), 0);
                    let mut paths = Vec::new();
                    for i in 0..count.min(12) {
                        let len = DragQueryFileW(handle, i, ptr::null_mut(), 0);
                        if len == 0 {
                            continue;
                        }
                        let mut buf = vec![0u16; (len as usize) + 1];
                        let written = DragQueryFileW(handle, i, buf.as_mut_ptr(), len + 1);
                        if written > 0 {
                            let s = String::from_utf16_lossy(&buf[..written as usize]);
                            if !s.is_empty() {
                                paths.push(s);
                            }
                        }
                    }
                    if !paths.is_empty() {
                        return ClipboardMedia {
                            kind: "files".to_string(),
                            mime_type: None,
                            base64_data: None,
                            paths,
                        };
                    }
                }
            }

            // 2. Direct PNG clipboard format (browsers, screenshot tools, Electron apps)
            let png_name: Vec<u16> = "PNG\0".encode_utf16().collect();
            let cf_png = RegisterClipboardFormatW(png_name.as_ptr());
            if cf_png != 0 && IsClipboardFormatAvailable(cf_png) != 0 {
                if let Some(bytes) = read_global_bytes(cf_png) {
                    if bytes.len() > 8 && &bytes[..4] == b"\x89PNG" {
                        return ClipboardMedia {
                            kind: "image".to_string(),
                            mime_type: Some("image/png".to_string()),
                            base64_data: Some(
                                base64::engine::general_purpose::STANDARD.encode(&bytes),
                            ),
                            paths: Vec::new(),
                        };
                    }
                }
            }

            // 3. Standard Windows bitmap screenshot (CF_DIB -> PNG)
            if IsClipboardFormatAvailable(CF_DIB) != 0 {
                if let Some(dib) = read_global_bytes(CF_DIB) {
                    if let Some(png) = dib_to_png(&dib) {
                        return ClipboardMedia {
                            kind: "image".to_string(),
                            mime_type: Some("image/png".to_string()),
                            base64_data: Some(
                                base64::engine::general_purpose::STANDARD.encode(&png),
                            ),
                            paths: Vec::new(),
                        };
                    }
                }
            }
        }

        ClipboardMedia::none()
    }

    unsafe fn read_global_bytes(format: u32) -> Option<Vec<u8>> {
        let handle = GetClipboardData(format);
        if handle.is_null() {
            return None;
        }
        let size = GlobalSize(handle);
        if size == 0 || size > 40 * 1024 * 1024 {
            return None;
        }
        let ptr = GlobalLock(handle);
        if ptr.is_null() {
            return None;
        }
        let slice = std::slice::from_raw_parts(ptr, size);
        let out = slice.to_vec();
        GlobalUnlock(handle);
        Some(out)
    }

    /// Converts a Windows CF_DIB (24-bit or 32-bit BI_RGB / BI_BITFIELDS) to a valid PNG.
    fn dib_to_png(dib: &[u8]) -> Option<Vec<u8>> {
        if dib.len() < 40 {
            return None;
        }
        let header_size = u32::from_le_bytes(dib[0..4].try_into().ok()?) as usize;
        let width_i32 = i32::from_le_bytes(dib[4..8].try_into().ok()?);
        let height_i32 = i32::from_le_bytes(dib[8..12].try_into().ok()?);
        let bpp = u16::from_le_bytes(dib[14..16].try_into().ok()?);
        let compression = u32::from_le_bytes(dib[16..20].try_into().ok()?);
        let clr_used = u32::from_le_bytes(dib[32..36].try_into().ok()?) as usize;

        if width_i32 <= 0 || height_i32 == 0 || width_i32 > 8192 || height_i32.unsigned_abs() > 8192
        {
            return None;
        }
        if bpp != 24 && bpp != 32 {
            return None;
        }
        // 0 = BI_RGB, 3 = BI_BITFIELDS
        if compression != 0 && compression != 3 {
            return None;
        }

        let width = width_i32 as usize;
        let height = height_i32.unsigned_abs() as usize;
        let top_down = height_i32 < 0;

        let extra_masks = if compression == 3 && header_size == 40 {
            12
        } else {
            0
        };
        let pixel_offset = header_size + extra_masks + clr_used * 4;
        let bytes_per_pixel = (bpp as usize) / 8;
        let row_stride = (width * bytes_per_pixel).div_ceil(4) * 4;
        if pixel_offset + row_stride * height > dib.len() {
            return None;
        }

        // Build raw PNG scanlines (filter byte 0 + RGBA per pixel).
        let mut raw = Vec::with_capacity(height * (1 + width * 4));
        for y in 0..height {
            raw.push(0u8); // PNG filter type 0 (None)
            let src_y = if top_down { y } else { height - 1 - y };
            let row = &dib[pixel_offset + src_y * row_stride..];
            for x in 0..width {
                let off = x * bytes_per_pixel;
                let b = row[off];
                let g = row[off + 1];
                let r = row[off + 2];
                let a = if bytes_per_pixel == 4 {
                    // Windows screenshots frequently leave alpha = 0 for opaque pixels.
                    let av = row[off + 3];
                    if av == 0 { 255 } else { av }
                } else {
                    255
                };
                raw.extend_from_slice(&[r, g, b, a]);
            }
        }

        Some(encode_uncompressed_png(width as u32, height as u32, &raw))
    }

    fn encode_uncompressed_png(width: u32, height: u32, raw_scanlines: &[u8]) -> Vec<u8> {
        let mut out = Vec::with_capacity(raw_scanlines.len() + 128);
        out.extend_from_slice(b"\x89PNG\r\n\x1a\n");

        // IHDR
        let mut ihdr = Vec::with_capacity(13);
        ihdr.extend_from_slice(&width.to_be_bytes());
        ihdr.extend_from_slice(&height.to_be_bytes());
        ihdr.push(8); // bit depth
        ihdr.push(6); // color type RGBA
        ihdr.push(0); // compression
        ihdr.push(0); // filter
        ihdr.push(0); // interlace
        write_chunk(&mut out, b"IHDR", &ihdr);

        // IDAT (zlib stored blocks: CMF=0x78, FLG=0x01)
        let mut zlib = Vec::with_capacity(raw_scanlines.len() + (raw_scanlines.len() / 65535 + 1) * 5 + 6);
        zlib.push(0x78);
        zlib.push(0x01);
        let mut offset = 0usize;
        while offset < raw_scanlines.len() {
            let chunk_len = (raw_scanlines.len() - offset).min(65535);
            let is_last = offset + chunk_len == raw_scanlines.len();
            zlib.push(if is_last { 0x01 } else { 0x00 });
            let len16 = chunk_len as u16;
            let nlen16 = !len16;
            zlib.extend_from_slice(&len16.to_le_bytes());
            zlib.extend_from_slice(&nlen16.to_le_bytes());
            zlib.extend_from_slice(&raw_scanlines[offset..offset + chunk_len]);
            offset += chunk_len;
        }
        zlib.extend_from_slice(&adler32(raw_scanlines).to_be_bytes());
        write_chunk(&mut out, b"IDAT", &zlib);

        // IEND
        write_chunk(&mut out, b"IEND", &[]);
        out
    }

    fn write_chunk(out: &mut Vec<u8>, tag: &[u8; 4], data: &[u8]) {
        out.extend_from_slice(&(data.len() as u32).to_be_bytes());
        out.extend_from_slice(tag);
        out.extend_from_slice(data);
        let mut crc_input = Vec::with_capacity(4 + data.len());
        crc_input.extend_from_slice(tag);
        crc_input.extend_from_slice(data);
        out.extend_from_slice(&crc32(&crc_input).to_be_bytes());
    }

    fn adler32(data: &[u8]) -> u32 {
        const MOD: u32 = 65521;
        let mut a: u32 = 1;
        let mut b: u32 = 0;
        for &byte in data {
            a = (a + byte as u32) % MOD;
            b = (b + a) % MOD;
        }
        (b << 16) | a
    }

    fn crc32(data: &[u8]) -> u32 {
        let mut crc: u32 = 0xFFFF_FFFF;
        for &byte in data {
            crc ^= byte as u32;
            for _ in 0..8 {
                let mask = (crc & 1).wrapping_neg();
                crc = (crc >> 1) ^ (0xEDB8_8320 & mask);
            }
        }
        !crc
    }
}
