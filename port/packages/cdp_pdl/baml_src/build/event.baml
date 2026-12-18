/// Metadata for a single CDP event used by `EventBuilder`.
class EventType {
    protocol_mod: string,
    domain: root.pdl.Domain,
    inner: root.pdl.Event,
    needs_box: bool,

    function ty_ident(self) -> string {
        `Event${to_upper_camel_case(self.inner.name)}`
    }

    function var_ident(self) -> string {
        `${to_upper_camel_case(self.domain.name)}${to_upper_camel_case(self.inner.name)}`
    }

    function ty_qualifier(self) -> string {
        let domain_mod = to_snake_case(self.domain.name);
        `super::${self.protocol_mod}::${domain_mod}::${self.ty_ident()}`
    }
}

/// Generates the Rust `CdpEvent`, `CdpEventMessage`, `Deserialize`, `TryFrom`/`From`,
/// `SealedEvent`, `IntoEventKind`, and `consume_event!` macro (ports `cdp_pdl::build::event::EventBuilder`).
class EventBuilder {
    events: EventType[],

    function new(events: EventType[]) -> Self {
        EventBuilder { events: events }
    }

    function _generate_variant_pieces(self, ev: EventType) -> map<string, string> {
        let var_ident = ev.var_ident();
        let ty_qual = ev.ty_qualifier();
        let deprecated = if (ev.inner.deprecated) {
            "#[deprecated]\n"
        } else {
            ""
        };
        let boxed_ty = if (ev.needs_box) {
            `Box<${ty_qual}>`
        } else {
            ty_qual
        };
        let variant_line = `${deprecated}${var_ident}(${boxed_ty}),`;
        let variant_match = if (ev.needs_box) {
            `CdpEvent::${var_ident}(val) => Ok(*val),`
        } else {
            `CdpEvent::${var_ident}(val) => Ok(val),`
        };
        let into_event = if (ev.needs_box) {
            `CdpEvent::${var_ident}(Box::new(el))`
        } else {
            `CdpEvent::${var_ident}(el)`
        };
        let consume_expr = if (ev.needs_box) {
            `CdpEvent::${var_ident}(event) => { $builtin(*event); }`
        } else {
            `CdpEvent::${var_ident}(event) => { $builtin(event); }`
        };
        let boxed_result = if (ev.needs_box) {
            `CdpEvent::${var_ident}(event) => Ok(Box::new(*event)),`
        } else {
            `CdpEvent::${var_ident}(event) => Ok(Box::new(event)),`
        };
        let deser_arm = if (ev.needs_box) {
            `${ty_qual}::IDENTIFIER => CdpEvent::${var_ident}(Box::new(map.next_value::<${ty_qual}>()?)),`
        } else {
            `${ty_qual}::IDENTIFIER => CdpEvent::${var_ident}(map.next_value::<${ty_qual}>()?),`
        };

        let conversion_impl = `
            impl std::convert::TryFrom<CdpEvent> for ${ty_qual} {
                type Error = CdpEvent;
                fn try_from(event: CdpEvent) -> Result<Self, Self::Error> {
                    match event {
                        ${variant_match}
                        _ => Err(event)
                    }
                }
            }
            impl From<${ty_qual}> for CdpEvent {
                fn from(el: ${ty_qual}) -> CdpEvent {
                    ${into_event}
                }
            }
        `;

        let trait_impl = `
            impl super::sealed::SealedEvent for ${ty_qual} {
                fn as_any(&self) -> &dyn ::std::any::Any { self }
            }
            impl super::IntoEventKind for ${ty_qual} {
                fn event_kind() -> super::EventKind where Self: Sized + 'static {
                    super::EventKind::BuiltIn
                }
            }
        `;

        {
            "var_ident": var_ident,
            "variant_line": variant_line,
            "consume_expr": consume_expr,
            "boxed_result": boxed_result,
            "deser_arm": deser_arm,
            "conversion_impl": conversion_impl,
            "trait_impl": trait_impl,
        }
    }

    function build(self) -> string {
        let pieces = self.events.map((ev) -> { self._generate_variant_pieces(ev) });
        let variants_stream = pieces
            .map((p) -> { p.get("variant_line") ?? "" })
            .join("\n    ");
        let id_arms = pieces
            .map((p) -> {
                `CdpEvent::${p.get("var_ident") ?? ""}(inner) => inner.identifier(),`
            })
            .join("\n            ");
        let into_json_arms = pieces
            .map((p) -> {
                `CdpEvent::${p.get("var_ident") ?? ""}(inner) => serde_json::to_value(inner),`
            })
            .join("\n            ");
        let boxed_results = pieces
            .map((p) -> { p.get("boxed_result") ?? "" })
            .join("\n            ");
        let deser_arms = pieces
            .map((p) -> { p.get("deser_arm") ?? "" })
            .join("\n                    ");
        let conversions = pieces
            .map((p) -> { p.get("conversion_impl") ?? "" })
            .join("\n");
        let trait_impls = pieces.map((p) -> { p.get("trait_impl") ?? "" }).join("\n");
        let consume_arms = pieces
            .map((p) -> { p.get("consume_expr") ?? "" })
            .join("\n                ");

        `
            #[derive(Debug, PartialEq, Clone)]
            pub struct CdpEventMessage {
                /// Name of the method
                pub method: cdp_types::MethodId,
                /// The chromium session Id
                pub session_id: Option<String>,
                /// Json params
                pub params: CdpEvent,
            }
            impl cdp_types::Method for CdpEventMessage {
                fn identifier(&self) -> cdp_types::MethodId {
                    match &self.params {
                        ${id_arms}
                        _ => self.method.clone()
                    }
                }
            }
            impl cdp_types::EventMessage for CdpEventMessage {
                fn session_id(&self) -> Option<&str> {
                    self.session_id.as_deref()
                }
            }

            #[derive(Debug, Clone, PartialEq)]
            pub enum CdpEvent {
                ${variants_stream}
                Other(serde_json::Value)
            }

            impl CdpEvent {
                pub fn other(other: serde_json::Value) -> Self {
                    CdpEvent::Other(other)
                }

                /// Serializes the event as Json
                pub fn into_json(self) -> serde_json::Result<serde_json::Value> {
                    match self {
                        ${into_json_arms}
                        CdpEvent::Other(val) => Ok(val)
                    }
                }

                pub fn into_event(self) -> ::std::result::Result<Box<dyn super::Event>, serde_json::Value> {
                    match self {
                        ${boxed_results}
                        CdpEvent::Other(other) => Err(other)
                    }
                }
            }

            use std::fmt;
            use serde::de::{self, Deserializer, MapAccess, Visitor};
            impl<'de> Deserialize<'de> for CdpEventMessage {
                fn deserialize<D>(deserializer: D) -> Result<Self, <D as Deserializer<'de>>::Error>
                where
                    D: Deserializer<'de>,
                {
                    enum Field { Method, Session, Params }
                    impl<'de> Deserialize<'de> for Field {
                        fn deserialize<D>(deserializer: D) -> Result<Field, D::Error>
                        where
                            D: Deserializer<'de>,
                        {
                            struct FieldVisitor;
                            impl<'de> Visitor<'de> for FieldVisitor {
                                type Value = Field;
                                fn expecting(&self, formatter: &mut fmt::Formatter) -> fmt::Result {
                                    formatter.write_str("\`method\` or \`sessionId\` or \`params\`")
                                }
                                fn visit_str<E>(self, value: &str) -> Result<Field, E>
                                where
                                    E: de::Error,
                                {
                                    match value {
                                        "method" => Ok(Field::Method),
                                        "sessionId" => Ok(Field::Session),
                                        "params" => Ok(Field::Params),
                                        _ => Err(de::Error::unknown_field(value, FIELDS)),
                                    }
                                }
                            }
                            deserializer.deserialize_identifier(FieldVisitor)
                        }
                    }
                    struct MessageVisitor;
                    impl<'de> Visitor<'de> for MessageVisitor {
                        type Value = CdpEventMessage;
                        fn expecting(&self, formatter: &mut fmt::Formatter) -> fmt::Result {
                            formatter.write_str("struct CdpEventMessage")
                        }
                        fn visit_map<A>(self, mut map: A) -> Result<Self::Value, A::Error>
                        where
                            A: MapAccess<'de>,
                        {
                            let mut method = None;
                            let mut session_id = None;
                            let mut params = None;
                            while let Some(key) = map.next_key()? {
                                match key {
                                    Field::Method => {
                                        if method.is_some() { return Err(de::Error::duplicate_field("method")); }
                                        method = Some(map.next_value::<String>()?);
                                    }
                                    Field::Session => {
                                        if session_id.is_some() { return Err(de::Error::duplicate_field("sessionId")); }
                                        session_id = Some(map.next_value::<String>()?);
                                    }
                                    Field::Params => {
                                        if params.is_some() { return Err(de::Error::duplicate_field("params")); }
                                        params = Some(match method.as_ref().ok_or_else(|| de::Error::missing_field("params"))?.as_str() {
                                            ${deser_arms}
                                            _ => CdpEvent::Other(map.next_value::<serde_json::Value>()?)
                                        });
                                    }
                                }
                            }
                            let method = method.ok_or_else(|| de::Error::missing_field("method"))?;
                            let params = params.ok_or_else(|| de::Error::missing_field("params"))?;
                            Ok(CdpEventMessage { method: ::std::borrow::Cow::Owned(method), session_id, params })
                        }
                    }
                    const FIELDS: &[&str] = &["method", "sessionId", "params"];
                    deserializer.deserialize_struct("CdpEventMessage", FIELDS, MessageVisitor)
                }
            }

            impl std::convert::TryInto<cdp_types::CdpJsonEventMessage> for CdpEventMessage {
                type Error = serde_json::Error;
                fn try_into(self) -> Result<cdp_types::CdpJsonEventMessage, Self::Error> {
                    use cdp_types::Method;
                    Ok(cdp_types::CdpJsonEventMessage {
                        method: self.identifier(),
                        session_id: self.session_id,
                        params: serde_json::value::to_raw_value(&self.params.into_json()?)?,
                    })
                }
            }

            ${conversions}
            ${trait_impls}

            #[macro_export]
            #[doc(hidden)]
            macro_rules! consume_event {
                (match $ev:ident { $builtin:expr, $custom:expr }) => {
                    {
                        match $ev {
                            ${consume_arms}
                            CdpEvent::Other(json) => { $custom(json); }
                        }
                    }
                };
            }
        `
    }
}
