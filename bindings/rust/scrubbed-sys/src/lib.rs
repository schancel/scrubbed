//! Raw C ABI bindings for `libscrubbed`, matching `include/scrubbed.h`.

#![allow(non_camel_case_types)]

use std::ffi::{c_char, c_int, c_void};

pub const SCRUBBED_OK: c_int = 0;
pub const SCRUBBED_ABSTAINED: c_int = 1;
pub const SCRUBBED_ERR_INVALID_ARG: c_int = -1;
pub const SCRUBBED_ERR_INVALID_UTF8: c_int = -2;
pub const SCRUBBED_ERR_LIMIT: c_int = -3;
pub const SCRUBBED_ERR_PARSE: c_int = -4;
pub const SCRUBBED_ERR_OOM: c_int = -5;
pub const SCRUBBED_ERR_INIT: c_int = -6;
pub const SCRUBBED_ERR_INTERNAL: c_int = -7;

extern "C" {
    pub fn scrubbed_version() -> *const c_char;

    pub fn scrubbed_get_max_html_bytes() -> usize;

    pub fn scrubbed_set_max_html_bytes(max_bytes: usize) -> c_int;

    pub fn scrubbed_init() -> c_int;

    pub fn scrubbed_free(ptr: *mut c_void);

    pub fn scrubbed_fix_mojibake(
        input: *const c_char,
        input_len: usize,
        out_ptr: *mut *mut c_char,
        out_len: *mut usize,
    ) -> c_int;

    pub fn scrubbed_extract_main_content(
        html: *const c_char,
        html_len: usize,
        as_markdown: c_int,
        out_ptr: *mut *mut c_char,
        out_len: *mut usize,
    ) -> c_int;

    pub fn scrubbed_structured_extract(
        html: *const c_char,
        html_len: usize,
        field_specs_json: *const c_char,
        field_specs_len: usize,
        out_ptr: *mut *mut c_char,
        out_len: *mut usize,
    ) -> c_int;

    pub fn scrubbed_scan_pii(
        text: *const c_char,
        text_len: usize,
        redact: c_int,
        out_ptr: *mut *mut c_char,
        out_len: *mut usize,
        out_flagged: *mut c_int,
    ) -> c_int;

    pub fn scrubbed_detect_language(
        text: *const c_char,
        text_len: usize,
        out_ptr: *mut *mut c_char,
        out_len: *mut usize,
    ) -> c_int;
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ptr;

    #[test]
    fn raw_init_and_free_null_are_safe() {
        let rc = unsafe { scrubbed_init() };
        assert_eq!(rc, SCRUBBED_OK);
        unsafe { scrubbed_free(ptr::null_mut()) };
    }
}
