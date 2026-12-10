//! GFM 6.5 Strikethrough configuration and delimiter metadata.

pub const max_run_length: usize = 2;

/// Returns true if a tilde run of `run_len` qualifies as a GFM strikethrough delimiter.
pub fn isValidStrikethroughRun(run_len: usize) bool {
    return run_len == 1 or run_len == 2;
}
