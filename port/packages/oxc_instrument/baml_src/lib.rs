use std::sync::Arc;

use baml_oxc_instrument::{
    Array, BamlStr, Ref, Str, Throws, impls,
    root::{
        InstrumentInlineScriptsError, InstrumentSourceCodeError, Instrumented,
        SourceMapError, SourceMapToken, SourcePosition, SourceType,
    },
};

baml_oxc_instrument::link!(pub struct Package);

// <baml> Written by baml. Edits in here are replaced.
pub mod block_id;
pub mod html;
pub mod js;
pub mod source_map;
// </baml>

impl impls::root::Namespace for Package {
    type SourceMap = source_map::SourceMap;

    fn block_id(script: BamlStr, function_name: BamlStr, ordinal: i64) -> i64 {
        i64::from(block_id::block_id(
            &script,
            &function_name,
            ordinal.max(0) as u32,
        ))
    }

    fn block_id_attempt(
        script: BamlStr,
        function_name: BamlStr,
        ordinal: i64,
        attempt: i64,
    ) -> i64 {
        i64::from(
            block_id::BlockIdPrefix::new(&script, &function_name)
                .id_attempt(ordinal.max(0) as u32, attempt.max(0) as u32),
        )
    }

    fn source_key(source: BamlStr) -> BamlStr {
        source_map::source_key(&source).into()
    }

    fn source_mapping_url(source_text: BamlStr) -> Option<BamlStr> {
        source_map::source_mapping_url(&source_text).map(Into::into)
    }

    fn decode_base64_data_url(
        data_url: BamlStr,
    ) -> Result<BamlStr, Throws<SourceMapError>> {
        Ok(source_map::decode_base64_data_url(&data_url)?.into())
    }

    fn build_source_map_json(
        sources: Ref<'_, Array<Str>>,
        names: Ref<'_, Array<Str>>,
        tokens: Ref<'_, Array<SourceMapToken>>,
    ) -> BamlStr {
        source_map::build_source_map_json(sources, names, tokens)
    }

    fn line_starts(source_text: BamlStr) -> Vec<i64> {
        js::line_starts(&source_text)
            .into_iter()
            .map(i64::from)
            .collect()
    }

    fn line_column(source_text: BamlStr, byte_offset: i64) -> SourcePosition {
        js::compute_line_column(&source_text, byte_offset)
    }

    fn instrument_source_code(
        source_id: BamlStr,
        source_text: BamlStr,
        source_type: SourceType,
        source_map: Option<Arc<Self::SourceMap>>,
    ) -> Result<Instrumented, Throws<InstrumentSourceCodeError>> {
        let source_type = js::to_oxc_source_type(source_type);
        Ok(js::instrument_source_code(
            &source_id,
            &source_text,
            source_type,
            source_map.as_deref(),
        )?)
    }

    fn instrument_inline_scripts(
        source_id: BamlStr,
        html_input: BamlStr,
    ) -> Result<Instrumented, Throws<InstrumentInlineScriptsError>> {
        Ok(html::instrument_inline_scripts(&source_id, &html_input)?)
    }
}
