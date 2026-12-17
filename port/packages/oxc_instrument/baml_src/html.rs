use baml_oxc_instrument::root::{
    Block, InstrumentInlineScriptsError, Instrumented,
};
use oxc::span::SourceType;
use scraper::{ElementRef, Html, node::Text};

use crate::js::instrument_source_code;

pub fn instrument_inline_scripts(
    source_id: &str,
    input: &str,
) -> Result<Instrumented, InstrumentInlineScriptsError> {
    let mut document = Html::parse_document(input);
    let blocks = transform_inline_scripts(source_id, &mut document)?;
    Ok(Instrumented {
        text: document.html().into(),
        blocks,
    })
}

fn transform_inline_scripts(
    source_id: &str,
    document: &mut Html,
) -> Result<Vec<Block>, InstrumentInlineScriptsError> {
    let mut scripts_count = 0usize;

    let mut scripts = Vec::new();
    {
        let mut stack: Vec<ElementRef<'_>> = Vec::new();
        stack.push(document.root_element());

        while let Some(element_ref) = stack.pop() {
            let element = element_ref.value();
            if element.name.local.as_ref() == "script" {
                let script_src = element
                    .attrs
                    .iter()
                    .find(|(name, _)| name.local.as_ref() == "src")
                    .map(|(_, value)| value.to_string());

                let script_type = element
                    .attrs
                    .iter()
                    .find(|(name, _)| name.local.as_ref() == "type")
                    .map(|(_, value)| value.to_string())
                    .unwrap_or_default();

                let is_inline_javascript = script_src.is_none()
                    && (script_type.is_empty()
                        || script_type == "text/javascript"
                        || script_type == "module");

                let source_type = if script_type == "module" {
                    SourceType::mjs()
                } else {
                    SourceType::cjs()
                };

                if is_inline_javascript {
                    let text_ids: Vec<_> = element_ref
                        .children()
                        .filter(|child| child.value().is_text())
                        .map(|child| child.id())
                        .collect();

                    let mut text_all = String::new();
                    for text in element_ref
                        .children()
                        .filter_map(|child| child.value().as_text())
                    {
                        text_all.push_str(text);
                    }

                    let inline_source_id =
                        format!("{source_id}#inline{scripts_count}");
                    scripts.push((
                        element_ref.id(),
                        text_ids,
                        text_all,
                        source_type,
                        inline_source_id,
                    ));
                    scripts_count += 1;
                }
            }

            // Reversed so the stack pops in document order, which
            // numbers inline scripts by position.
            stack.extend(
                element_ref.children().rev().filter_map(ElementRef::wrap),
            );
        }
    }

    let mut blocks = Vec::new();
    for (script_id, text_ids, original, source_type, inline_source_id) in
        scripts
    {
        let transformed = instrument_source_code(
            &inline_source_id,
            &original,
            source_type,
            None,
        )?;
        blocks.extend(transformed.blocks);

        for text_id in text_ids {
            document
                .tree
                .get_mut(text_id)
                .expect("failed to get mutable text node")
                .detach();
        }

        let mut node = document
            .tree
            .get_mut(script_id)
            .expect("failed to get mutable script element node");

        node.append(scraper::Node::Text(Text {
            text: transformed.text.as_str().into(),
        }));
    }

    Ok(blocks)
}
