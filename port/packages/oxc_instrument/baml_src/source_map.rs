use std::collections::HashMap;
use std::sync::Arc;

use baml_oxc_instrument::{
    Array, BamlStr, Ref, Str, Throws, impls,
    root::{OriginalLocation, SourceMapError, SourceMapToken},
};
use base64::Engine;
use base64::prelude::BASE64_STANDARD;
use oxc_sourcemap::{SourceMapBuilder, Token};

pub struct SourceMap {
    map: oxc_sourcemap::SourceMap,
    /// For each generated line, the index one past its last token.
    line_ends: Vec<u32>,
    /// The [`source_key`] of each source.
    keys: Vec<Arc<str>>,
    /// For each source, the first source with the same key.
    sources_first: Vec<u32>,
    vendors: Vec<bool>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Original<'a> {
    pub source: &'a Arc<str>,
    pub source_index: u32,
    /// 1-based line in the source.
    pub line: u32,
    pub vendor: bool,
}

fn after_scheme(source: &str) -> Option<&str> {
    let (scheme, rest) = source.split_once(':')?;
    let mut bytes = scheme.bytes();
    let is_scheme = bytes.next()?.is_ascii_alphabetic()
        && bytes
            .all(|byte| byte.is_ascii_alphanumeric() || b"+-.".contains(&byte));
    is_scheme.then_some(rest)
}

/// The part of a source's path that doesn't depend on the bundler or on where
/// the bundle was written. The scheme and authority (`webpack://app/`,
/// `file://`) are removed, and so are leading `/`, `./` and `../`. A key never
/// starts with `/`, unlike the path of a script's URL.
pub fn source_key(source: &str) -> &str {
    let mut key = source;
    loop {
        let rest = key.trim_start_matches('/');
        let rest = rest
            .strip_prefix("./")
            .or_else(|| rest.strip_prefix("../"))
            .or_else(|| strip_scheme_and_authority(rest))
            .unwrap_or(rest);
        if rest.len() == key.len() {
            return key;
        }
        key = rest;
    }
}

fn strip_scheme_and_authority(source: &str) -> Option<&str> {
    let rest = after_scheme(source)?.strip_prefix("//")?;
    Some(rest.find('/').map_or("", |slash| &rest[slash..]))
}

impl SourceMap {
    pub fn parse_str(json: &str) -> Result<Self, SourceMapError> {
        let map = oxc_sourcemap::SourceMap::from_json_string(json).map_err(
            |err| SourceMapError {
                message: format!("source map does not parse: {err}").into(),
            },
        )?;

        let mut line_ends = Vec::new();
        let mut tokens_count = 0;
        for token in map.get_tokens() {
            line_ends.resize(token.get_dst_line() as usize, tokens_count);
            tokens_count += 1;
        }
        line_ends.push(tokens_count);

        let mut firsts: HashMap<Arc<str>, u32> = HashMap::new();
        let mut sources_first = Vec::new();
        let mut keys = Vec::new();
        for (index, source) in map.get_sources().enumerate() {
            let key: Arc<str> = source_key(source).into();
            sources_first
                .push(*firsts.entry(key.clone()).or_insert(index as u32));
            keys.push(key);
        }
        let mut vendors = vec![false; keys.len()];
        for &index in map.get_x_google_ignore_list().unwrap_or_default() {
            if let Some(slot) = vendors.get_mut(index as usize) {
                *slot = true;
            }
        }
        Ok(Self {
            map,
            line_ends,
            keys,
            sources_first,
            vendors,
        })
    }

    /// The last token at or before `column` (0-based, UTF-16 units) of the
    /// generated `line` (1-based).
    fn token(&self, line: u32, column: u32) -> Option<Token> {
        let line = line.checked_sub(1)? as usize;
        let end = *self.line_ends.get(line)?;
        let start = match line.checked_sub(1) {
            Some(previous) => self.line_ends[previous],
            None => 0,
        };
        let (mut low, mut high) = (start, end);
        while low < high {
            let middle = low + (high - low) / 2;
            if self.map.get_token(middle)?.get_dst_col() <= column {
                low = middle + 1;
            } else {
                high = middle;
            }
        }
        if low == start {
            return None;
        }
        self.map.get_token(low - 1)
    }

    pub fn lookup_original(
        &self,
        line: u32,
        column: u32,
    ) -> Option<Original<'_>> {
        let token = self.token(line, column)?;
        let source = token.get_source_id()? as usize;
        Some(Original {
            source: &self.keys[source],
            source_index: self.sources_first[source],
            line: token.get_src_line().checked_add(1)?,
            vendor: self.vendors[source],
        })
    }

    /// The original name of the identifier that starts at this position.
    pub fn lookup_name(&self, line: u32, column: u32) -> Option<&str> {
        let token = self.token(line, column)?;
        if token.get_dst_col() != column {
            return None;
        }
        let name = self.map.get_name(token.get_name_id()?)?;
        (!name.is_empty()).then_some(name)
    }

    pub fn sources_len(&self) -> usize {
        self.keys.len()
    }

    pub fn has_any_names(&self) -> bool {
        self.map.get_names().next().is_some()
    }
}

impl impls::root::SourceMap for SourceMap {
    fn parse(json: BamlStr) -> Result<Arc<Self>, Throws<SourceMapError>> {
        Ok(Arc::new(Self::parse_str(&json)?))
    }

    fn lookup(
        self: Arc<Self>,
        line: i64,
        column: i64,
    ) -> Option<OriginalLocation> {
        let line = u32::try_from(line).ok()?;
        let column = u32::try_from(column).ok()?;
        let original = self.lookup_original(line, column)?;
        Some(OriginalLocation {
            source: original.source.as_ref().into(),
            source_index: i64::from(original.source_index),
            line: i64::from(original.line),
            vendor: original.vendor,
        })
    }

    fn name(self: Arc<Self>, line: i64, column: i64) -> Option<BamlStr> {
        let line = u32::try_from(line).ok()?;
        let column = u32::try_from(column).ok()?;
        self.lookup_name(line, column).map(Into::into)
    }

    fn sources_count(self: Arc<Self>) -> i64 {
        self.sources_len() as i64
    }

    fn has_names(self: Arc<Self>) -> bool {
        self.has_any_names()
    }
}

/// The `//# sourceMappingURL=` comment among the comment lines at the end of a
/// script. If there are several, the last one wins, as in browsers.
pub fn source_mapping_url(source_text: &str) -> Option<&str> {
    for line in source_text.rsplit('\n') {
        let line = line.trim();
        if line.is_empty() {
            continue;
        }
        let comment = line.strip_prefix("//")?;
        if let Some(url) = comment.strip_prefix("# sourceMappingURL=") {
            let url = url.trim_start();
            return (!url.is_empty()).then_some(url);
        }
    }
    None
}

pub fn decode_base64_data_url(
    data_url: &str,
) -> Result<String, SourceMapError> {
    let data =
        data_url
            .strip_prefix("data:")
            .ok_or_else(|| SourceMapError {
                message: "not a data URL".into(),
            })?;
    let (header, payload) =
        data.split_once(',').ok_or_else(|| SourceMapError {
            message: "malformed data URL".into(),
        })?;
    let is_base64 = header
        .len()
        .checked_sub(";base64".len())
        .and_then(|at| header.as_bytes().get(at..))
        .is_some_and(|suffix| suffix.eq_ignore_ascii_case(b";base64"));
    if !is_base64 {
        return Err(SourceMapError {
            message: "data URL is not base64".into(),
        });
    }
    let decoded = BASE64_STANDARD
        .decode(payload)
        .map_err(SourceMapError::from_display)?;
    String::from_utf8(decoded).map_err(SourceMapError::from_display)
}

pub fn build_source_map_json(
    sources: Ref<'_, Array<Str>>,
    names: Ref<'_, Array<Str>>,
    tokens: Ref<'_, Array<SourceMapToken>>,
) -> BamlStr {
    let mut builder = SourceMapBuilder::default();
    let mut source_ids = Vec::with_capacity(sources.len());
    for source in sources.iter() {
        source_ids.push(builder.add_source_and_content(&source, ""));
    }
    let mut name_ids = Vec::with_capacity(names.len());
    for name in names.iter() {
        name_ids.push(builder.add_name(&name));
    }
    for token in tokens.iter() {
        let source_id = token
            .source_id()
            .and_then(|idx| usize::try_from(idx).ok())
            .and_then(|idx| source_ids.get(idx).copied());
        let name_id = token
            .name_id()
            .and_then(|idx| usize::try_from(idx).ok())
            .and_then(|idx| name_ids.get(idx).copied());
        builder.add_token(
            token.dst_line().max(0) as u32,
            token.dst_col().max(0) as u32,
            token.src_line().max(0) as u32,
            token.src_col().max(0) as u32,
            source_id,
            name_id,
        );
    }
    builder.into_sourcemap().to_json_string().into()
}
