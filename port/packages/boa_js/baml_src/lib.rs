use baml_boa_js::{BamlStr, impls};

baml_boa_js::link!(pub struct Package);

// <baml> Written by baml. Edits in here are replaced.
pub mod bombadil;
pub mod convert;
pub mod runtime;
pub mod surrogates;
// </baml>

impl impls::root::Namespace for Package {
    type JsRuntime = runtime::JsRuntime;

    fn replace_lone_surrogates(json_text: BamlStr) -> Option<BamlStr> {
        surrogates::replace_lone_surrogates(&json_text).map(Into::into)
    }
}
