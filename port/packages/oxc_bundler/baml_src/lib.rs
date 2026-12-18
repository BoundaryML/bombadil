use std::path::Path;

use baml_oxc_bundler::{
    BamlStr, Throws, impls,
    root::{
        BundleError, BundleErrorKind, BundledSpecification, ModuleKind,
        ResolvedModule,
    },
};

baml_oxc_bundler::link!(pub struct Package);

// <baml> Written by baml. Edits in here are replaced.
pub mod bundler;
pub mod resolver;
// </baml>

fn to_bundle_error(err: bundler::BundlerError) -> BundleError {
    let kind = match &err {
        bundler::BundlerError::ParseErrors(_) => BundleErrorKind::ParseError,
        bundler::BundlerError::SemanticErrors(_) => {
            BundleErrorKind::SemanticError
        }
        bundler::BundlerError::Resolution(_) => {
            BundleErrorKind::ResolutionError
        }
        bundler::BundlerError::ConflictingImportTypes { .. } => {
            BundleErrorKind::ConflictingImportTypes
        }
        bundler::BundlerError::Io(_) => BundleErrorKind::IoError,
        bundler::BundlerError::InvalidUtf8(_) => BundleErrorKind::InvalidUtf8,
        bundler::BundlerError::InvalidJson(_) => BundleErrorKind::InvalidJson,
        bundler::BundlerError::InvalidImport(_) => {
            BundleErrorKind::InvalidImport
        }
    };
    BundleError {
        kind,
        message: err.to_string().into(),
    }
}

fn resolution_to_bundle_error(err: resolver::ResolutionError) -> BundleError {
    to_bundle_error(bundler::BundlerError::from(err))
}

fn to_bundled_spec(out: bundler::BundledOutput) -> BundledSpecification {
    BundledSpecification {
        code: out.code.into(),
        entry_key: out.entry_key.into(),
        modules: out.modules.into_iter().map(BamlStr::from).collect(),
    }
}

impl impls::root::Namespace for Package {
    fn bundle(
        base_dir: BamlStr,
        specifier: BamlStr,
    ) -> Result<BamlStr, Throws<BundleError>> {
        let out = bundler::bundle(base_dir.as_str(), specifier.as_str())
            .map_err(to_bundle_error)?;
        Ok(out.code.into())
    }

    fn bundle_specification(
        base_dir: BamlStr,
        specifier: BamlStr,
    ) -> Result<BundledSpecification, Throws<BundleError>> {
        let out = bundler::bundle(base_dir.as_str(), specifier.as_str())
            .map_err(to_bundle_error)?;
        Ok(to_bundled_spec(out))
    }

    fn bundle_entry_file(
        entry_path: BamlStr,
    ) -> Result<BundledSpecification, Throws<BundleError>> {
        let canonical = Path::new(entry_path.as_str())
            .canonicalize()
            .map_err(|e| to_bundle_error(bundler::BundlerError::Io(e)))?;
        if canonical.is_dir() {
            return Err(BundleError {
                kind: BundleErrorKind::IoError,
                message: format!(
                    "entry path is a directory: {}",
                    canonical.display()
                )
                .into(),
            }
            .into());
        }
        let parent = canonical.parent().ok_or_else(|| BundleError {
            kind: BundleErrorKind::IoError,
            message: format!(
                "entry path has no parent directory: {}",
                canonical.display()
            )
            .into(),
        })?;
        let file_name = canonical
            .file_name()
            .and_then(|n| n.to_str())
            .ok_or_else(|| BundleError {
                kind: BundleErrorKind::InvalidUtf8,
                message: format!(
                    "entry path is not valid UTF-8: {}",
                    canonical.display()
                )
                .into(),
            })?;
        let specifier = format!("./{}", file_name);
        let out =
            bundler::bundle(parent, &specifier).map_err(to_bundle_error)?;
        Ok(to_bundled_spec(out))
    }

    fn resolve_specifier(
        base_dir: BamlStr,
        specifier: BamlStr,
    ) -> Result<ResolvedModule, Throws<BundleError>> {
        let canonical = Path::new(base_dir.as_str())
            .canonicalize()
            .map_err(|e| to_bundle_error(bundler::BundlerError::Io(e)))?;
        let resolver = resolver::Resolver::new_with_cwd(canonical.clone());
        let key = resolver
            .resolve(&canonical, specifier.as_str())
            .map_err(resolution_to_bundle_error)?;

        let resolved = match key {
            resolver::ModuleKey::Embedded { specifier, path } => {
                ResolvedModule {
                    kind: ModuleKind::Embedded,
                    specifier: specifier.into(),
                    path: Some(path.to_string_lossy().into_owned().into()),
                }
            }
            resolver::ModuleKey::OnDisk { specifier, path } => ResolvedModule {
                kind: ModuleKind::OnDisk,
                specifier: specifier.into(),
                path: Some(path.to_string_lossy().into_owned().into()),
            },
            resolver::ModuleKey::BrowserStub { specifier } => ResolvedModule {
                kind: ModuleKind::BrowserStub,
                specifier: specifier.into(),
                path: None,
            },
        };
        Ok(resolved)
    }

    fn read_embedded_stdlib(
        specifier: BamlStr,
    ) -> Result<BamlStr, Throws<BundleError>> {
        let key = resolver::Resolver::resolve_embedded(specifier.as_str())
            .ok_or_else(|| BundleError {
                kind: BundleErrorKind::ResolutionError,
                message: format!(
                    "not an @antithesishq/bombadil specifier: {}",
                    specifier.as_str()
                )
                .into(),
            })?
            .map_err(resolution_to_bundle_error)?;
        let text = key.source_text().map_err(resolution_to_bundle_error)?;
        Ok(text.into())
    }

    fn list_embedded_stdlib() -> Vec<BamlStr> {
        resolver::list_embedded_files()
            .into_iter()
            .map(BamlStr::from)
            .collect()
    }
}
