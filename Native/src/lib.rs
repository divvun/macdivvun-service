//! Links Divvun Runtime's C interface into one library with a reader for the
//! spellers that the installers before the proofing bundles left: a `.zhfst` or
//! `.bhfst` archive for each language. `include/old_speller.h` declares it.
//!
//! What [`old_speller_check`] gives has the shape of the runtime's
//! `spell.suggest`, so the service reads both the same way.

use std::ffi::{OsStr, c_void};
use std::os::unix::ffi::OsStrExt;
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::path::Path;
use std::sync::Arc;

use divvun_fst::archive;
use divvun_fst::speller::Speller;
use divvun_fst::tokenizer::Tokenize;

pub use divvun_runtime::ffi::*;

pub struct OldSpeller(Arc<dyn Speller + Send + Sync>);

/// Is handed a call's answer, as UTF-8 that lives for the call to it, and the
/// `context` that was given with it.
pub type Reply = extern "C" fn(answer: *const u8, length: usize, context: *mut c_void);

impl OldSpeller {
    fn open(path: &Path) -> Result<Self, String> {
        let archive = archive::open(path).map_err(|e| describe(&e))?;
        Ok(Self(archive.speller()))
    }

    fn check(&self, text: &str, suggest: bool) -> serde_json::Value {
        text.word_indices()
            .map(|(index, word)| {
                let is_correct = Arc::clone(&self.0).is_correct(word);
                let suggestions: Vec<_> = if suggest && !is_correct {
                    Arc::clone(&self.0)
                        .suggest(word)
                        .into_iter()
                        .map(|s| serde_json::json!({ "value": s.value, "weight": s.weight }))
                        .collect()
                } else {
                    Vec::new()
                };
                serde_json::json!({
                    "index": index,
                    "word": word,
                    "is_correct": is_correct,
                    "suggestions": suggestions,
                })
            })
            .collect()
    }
}

/// Opens the archive at `path`. Null if it does not open, with the reason given
/// to `reply`.
///
/// # Safety
///
/// `path` points to `length` bytes that stay valid until this returns.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn old_speller_open(
    path: *const u8,
    length: usize,
    reply: Reply,
    context: *mut c_void,
) -> *mut OldSpeller {
    let path = Path::new(OsStr::from_bytes(unsafe { bytes(path, length) }));
    match guarded(|| OldSpeller::open(path)) {
        Ok(speller) => Box::into_raw(Box::new(speller)),
        Err(reason) => {
            reply(reason.as_ptr(), reason.len(), context);
            std::ptr::null_mut()
        }
    }
}

/// Checks each word of `text`, and searches for suggestions for the misspelled
/// ones if `suggest`. True if `reply` got the words, as JSON, and false if it got
/// the reason there are none.
///
/// # Safety
///
/// `speller` came from [`old_speller_open`] and is not freed. `text` points to
/// `length` bytes that stay valid until this returns.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn old_speller_check(
    speller: *const OldSpeller,
    text: *const u8,
    length: usize,
    suggest: bool,
    reply: Reply,
    context: *mut c_void,
) -> bool {
    let speller = unsafe { &*speller };
    let text = String::from_utf8_lossy(unsafe { bytes(text, length) });
    let result = guarded(|| Ok(speller.check(&text, suggest).to_string()));
    let answer = result.as_ref().unwrap_or_else(|reason| reason);
    reply(answer.as_ptr(), answer.len(), context);
    result.is_ok()
}

/// Frees a speller.
///
/// # Safety
///
/// `speller` came from [`old_speller_open`], and is not used after this.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn old_speller_free(speller: *mut OldSpeller) {
    drop(unsafe { Box::from_raw(speller) });
}

/// # Safety
///
/// `data` is null, or points to `length` bytes that outlive the slice.
unsafe fn bytes<'a>(data: *const u8, length: usize) -> &'a [u8] {
    if data.is_null() {
        &[]
    } else {
        unsafe { std::slice::from_raw_parts(data, length) }
    }
}

/// Runs `f`, a panic in it being an error like any other. A damaged archive must
/// not end the service, which every other language is checked in.
fn guarded<T>(f: impl FnOnce() -> Result<T, String>) -> Result<T, String> {
    catch_unwind(AssertUnwindSafe(f)).unwrap_or_else(|_| Err("the speller panicked".into()))
}

fn describe(error: &dyn std::error::Error) -> String {
    let mut reason = error.to_string();
    let mut source = error.source();
    while let Some(cause) = source {
        reason.push_str(": ");
        reason.push_str(&cause.to_string());
        source = cause.source();
    }
    reason
}

#[cfg(test)]
mod tests {
    /// Which modules the runtime has depends on the features Cargo.toml asks
    /// for, and a pipeline that needs another only fails once it is opened.
    #[test]
    fn the_runtime_has_the_modules_of_every_proofing_bundle() {
        let modules = divvun_runtime::modules::get_modules();
        for name in ["hfst", "cg3", "divvun", "spell"] {
            assert!(
                modules.iter().any(|module| module.name == name),
                "no {name}"
            );
        }
    }
}
