use std::ffi::{CString, c_char, c_int};
use std::sync::LazyLock;

use antithesis_sdk::assert::{
    AssertType as SdkAssertType, assert_raw as sdk_assert_raw,
};
use antithesis_sdk::serde_json;
use baml_antithesis_fuzzer::{
    BamlBytes, BamlStr, Ref, Throws, impls,
    root::{AntithesisError, AssertType, RawAssertion},
};

baml_antithesis_fuzzer::link!(pub struct Package);

#[link(name = "libvoidstar_shim", kind = "static")]
unsafe extern "C" {
    fn antithesis_load_libvoidstar();
    fn antithesis_is_libvoidstar_loaded() -> bool;
    fn antithesis_init_coverage_module(
        edge_count: usize,
        symbol_file_name: *const c_char,
    ) -> usize;
    fn antithesis_notify_coverage(edge_index: usize);
    fn antithesis_fuzz_getchar() -> c_int;
    fn antithesis_fuzz_json_data(data: *const c_char, len: usize);
}

#[used]
// https://refspecs.linuxbase.org/LSB_3.0.0/LSB-PDA/LSB-PDA/specialsections.html
#[cfg_attr(target_os = "linux", unsafe(link_section = ".init_array"))]
// https://github.com/aidansteele/osx-abi-macho-file-format-reference#table-2-the-sections-of-a__datasegment
#[cfg_attr(
    target_os = "macos",
    unsafe(link_section = "__DATA,__mod_init_func")
)]
static _ANTITHESIS_INIT: unsafe extern "C" fn() = antithesis_load_libvoidstar;

static IS_IN_GUEST: LazyLock<bool> =
    LazyLock::new(|| std::env::var("ANTITHESIS_OUTPUT_DIR").is_ok());

fn parse_json(raw: &str) -> Result<serde_json::Value, AntithesisError> {
    serde_json::from_str(raw).map_err(AntithesisError::from_display)
}

fn non_negative_usize(
    value: i64,
    name: &str,
) -> Result<usize, AntithesisError> {
    usize::try_from(value).map_err(|_| {
        AntithesisError::from_display(format!(
            "{name} must be non-negative: {value}"
        ))
    })
}

fn non_negative_u32(value: i64, name: &str) -> Result<u32, AntithesisError> {
    u32::try_from(value).map_err(|_| {
        AntithesisError::from_display(format!(
            "{name} must be a valid u32: {value}"
        ))
    })
}

fn fill_random_bytes(dest: &mut [u8]) {
    let mut chunks = dest.chunks_exact_mut(8);
    for chunk in chunks.by_ref() {
        let bytes = antithesis_sdk::random::get_random().to_ne_bytes();
        chunk.copy_from_slice(&bytes);
    }
    let remainder = chunks.into_remainder();
    if !remainder.is_empty() {
        let bytes = antithesis_sdk::random::get_random().to_ne_bytes();
        remainder.copy_from_slice(&bytes[..remainder.len()]);
    }
}

impl impls::root::Namespace for Package {
    fn init_coverage_module(
        edge_count: i64,
        symbol_file_name: BamlStr,
    ) -> Result<i64, Throws<AntithesisError>> {
        let count = non_negative_usize(edge_count, "edge_count")?;
        let c_str = CString::new(symbol_file_name.as_str()).map_err(|_| {
            AntithesisError::from_display("NUL terminator in symbol_file_name")
        })?;
        let offset =
            unsafe { antithesis_init_coverage_module(count, c_str.as_ptr()) };
        log::debug!(
            "init_coverage_module({count:?}, {symbol_file_name:?}) -> {offset:?}"
        );
        i64::try_from(offset).map_err(|_| {
            AntithesisError::from_display(format!(
                "coverage module offset overflows i64: {offset}"
            ))
            .into()
        })
    }

    fn notify_coverage(edge_index: i64) -> Result<(), Throws<AntithesisError>> {
        let index = non_negative_usize(edge_index, "edge_index")?;
        log::debug!("notify_coverage({index:?})");
        unsafe { antithesis_notify_coverage(index) };
        Ok(())
    }

    fn mark_state_boundary() {
        // Tell the Antithesis fuzzer that this is the boundary of a state,
        // from where it may fork off and try other entropy input.
        let _ = unsafe { antithesis_fuzz_getchar() };
    }

    fn fuzz_getchar() -> i64 {
        i64::from(unsafe { antithesis_fuzz_getchar() })
    }

    fn fuzz_json_data(
        json_payload: BamlStr,
    ) -> Result<(), Throws<AntithesisError>> {
        let _ = parse_json(&json_payload)?;
        let bytes = json_payload.as_bytes();
        unsafe {
            antithesis_fuzz_json_data(
                bytes.as_ptr().cast::<c_char>(),
                bytes.len(),
            )
        };
        Ok(())
    }

    fn is_libvoidstar_loaded() -> bool {
        unsafe { antithesis_is_libvoidstar_loaded() }
    }

    fn is_in_guest() -> bool {
        *IS_IN_GUEST
    }

    fn is_antithesis_environment() -> bool {
        *IS_IN_GUEST || unsafe { antithesis_is_libvoidstar_loaded() }
    }

    fn antithesis_init() {
        antithesis_sdk::antithesis_init();
    }

    fn setup_complete_raw(
        details_json: BamlStr,
    ) -> Result<(), Throws<AntithesisError>> {
        let details = parse_json(&details_json)?;
        antithesis_sdk::lifecycle::setup_complete(&details);
        Ok(())
    }

    fn send_event_raw(
        name: BamlStr,
        details_json: BamlStr,
    ) -> Result<(), Throws<AntithesisError>> {
        let details = parse_json(&details_json)?;
        antithesis_sdk::lifecycle::send_event(&name, &details);
        Ok(())
    }

    fn assert_raw(
        assertion: Ref<'_, RawAssertion>,
    ) -> Result<(), Throws<AntithesisError>> {
        let details = parse_json(&assertion.details_json())?;
        let begin_line =
            non_negative_u32(assertion.begin_line(), "begin_line")?;
        let begin_column =
            non_negative_u32(assertion.begin_column(), "begin_column")?;
        let assert_type = match assertion.assert_type() {
            AssertType::Always => SdkAssertType::Always,
            AssertType::Sometimes => SdkAssertType::Sometimes,
            AssertType::Reachability => SdkAssertType::Reachability,
        };
        sdk_assert_raw(
            assertion.condition(),
            assertion.message().as_str().to_owned(),
            &details,
            assertion.class_name().as_str().to_owned(),
            assertion.function_name().as_str().to_owned(),
            assertion.file().as_str().to_owned(),
            begin_line,
            begin_column,
            assertion.hit(),
            assertion.must_hit(),
            assert_type,
            assertion.display_type().as_str().to_owned(),
            assertion.id().as_str().to_owned(),
        );
        Ok(())
    }

    fn get_random() -> i64 {
        antithesis_sdk::random::get_random() as i64
    }

    fn random_bytes(length: i64) -> Result<BamlBytes, Throws<AntithesisError>> {
        let len = non_negative_usize(length, "length")?;
        let mut buf = vec![0u8; len];
        fill_random_bytes(&mut buf);
        Ok(BamlBytes::from_slice(&buf))
    }

    fn random_int_below(bound: i64) -> Result<i64, Throws<AntithesisError>> {
        if bound <= 0 {
            return Err(AntithesisError::from_display(format!(
                "bound must be positive: {bound}"
            ))
            .into());
        }
        let value = antithesis_sdk::random::get_random() % (bound as u64);
        Ok(value as i64)
    }

    fn random_choice_index(length: i64) -> Option<i64> {
        if length <= 0 {
            None
        } else if length == 1 {
            Some(0)
        } else {
            let idx = antithesis_sdk::random::get_random() % (length as u64);
            Some(idx as i64)
        }
    }
}
