use std::{
    error::Error,
    fmt::Display,
    path::{Path, PathBuf},
};

use include_dir::{Dir, include_dir};
use oxc_resolver::{ResolveError, ResolveOptions};

// Embedded @antithesishq/bombadil stdlib (index, actions, browser, terminal, external).
static SPEC_STDLIB_DIR: Dir = include_dir!("$CARGO_MANIFEST_DIR/spec_stdlib");

#[derive(Debug)]
pub enum ResolutionError {
    EmbeddedFileNotFound { path: PathBuf },
    InvalidUtf8 { path: PathBuf },
    ResolveError(ResolveError),
    IoError(std::io::Error),
}

impl Display for ResolutionError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            ResolutionError::EmbeddedFileNotFound { path } => {
                write!(f, "embedded file not found: {}", path.display())
            }
            ResolutionError::InvalidUtf8 { path } => {
                write!(f, "invalid utf8 in file: {}", path.display())
            }
            ResolutionError::ResolveError(error) => error.fmt(f),
            ResolutionError::IoError(error) => error.fmt(f),
        }
    }
}

impl Error for ResolutionError {}

impl From<ResolveError> for ResolutionError {
    fn from(value: ResolveError) -> Self {
        Self::ResolveError(value)
    }
}

impl From<std::io::Error> for ResolutionError {
    fn from(value: std::io::Error) -> Self {
        Self::IoError(value)
    }
}

#[derive(PartialEq, Eq, PartialOrd, Hash, Ord, Debug, Clone)]
pub enum ModuleKey {
    Embedded { specifier: String, path: PathBuf },
    OnDisk { specifier: String, path: PathBuf },
    BrowserStub { specifier: String },
}

impl ModuleKey {
    pub fn specifier(&self) -> &str {
        match self {
            ModuleKey::Embedded { specifier, .. } => specifier,
            ModuleKey::OnDisk { specifier, .. } => specifier,
            ModuleKey::BrowserStub { specifier } => specifier,
        }
    }

    pub fn path(&self) -> Option<&Path> {
        match self {
            ModuleKey::Embedded { path, .. } => Some(path),
            ModuleKey::OnDisk { path, .. } => Some(path),
            ModuleKey::BrowserStub { .. } => None,
        }
    }

    pub fn contents(&self) -> Result<Vec<u8>, ResolutionError> {
        Ok(match self {
            ModuleKey::Embedded { path, .. } => SPEC_STDLIB_DIR
                .get_file(path)
                .ok_or_else(|| ResolutionError::EmbeddedFileNotFound {
                    path: path.clone(),
                })?
                .contents()
                .into(),
            ModuleKey::OnDisk { path, .. } => std::fs::read(path)?,
            ModuleKey::BrowserStub { specifier } => {
                return Err(ResolutionError::EmbeddedFileNotFound {
                    path: PathBuf::from(specifier),
                });
            }
        })
    }

    pub fn source_text(&self) -> Result<String, ResolutionError> {
        let path = self
            .path()
            .map(Path::to_path_buf)
            .unwrap_or_else(|| PathBuf::from(self.specifier()));
        String::from_utf8(self.contents()?)
            .map_err(|_| ResolutionError::InvalidUtf8 { path })
    }
}

pub struct Resolver {
    resolver: oxc_resolver::Resolver,
}

impl Default for Resolver {
    fn default() -> Self {
        Self::new()
    }
}

impl Resolver {
    pub fn new() -> Self {
        let cwd = std::env::current_dir().ok();
        let options = ResolveOptions {
            cwd,
            alias_fields: vec![vec!["browser".to_string()]],
            ..Default::default()
        };
        Self {
            resolver: oxc_resolver::Resolver::new(options),
        }
    }

    pub fn new_with_cwd(cwd: PathBuf) -> Self {
        let options = ResolveOptions {
            cwd: Some(cwd),
            alias_fields: vec![vec!["browser".to_string()]],
            ..Default::default()
        };
        Self {
            resolver: oxc_resolver::Resolver::new(options),
        }
    }

    pub fn resolve_embedded(
        specifier: &str,
    ) -> Option<Result<ModuleKey, ResolutionError>> {
        let relative = PathBuf::from(specifier)
            .strip_prefix("@antithesishq/bombadil")
            .ok()?
            .to_path_buf();
        let base = relative.strip_prefix("/").unwrap_or(&relative);
        // Bare "@antithesishq/bombadil" -> "index.ts".
        // Subpath "@antithesishq/bombadil/<x>" -> exact match (e.g. ".ts"),
        // then "<x>.ts", then fall back to "<x>/index.ts" (Node-style directory
        // resolution) so callers can address either form.
        let path = if base.as_os_str().is_empty() {
            PathBuf::from("index.ts")
        } else if SPEC_STDLIB_DIR.get_file(base).is_some() {
            base.to_path_buf()
        } else {
            let file = base.with_added_extension("ts");
            if SPEC_STDLIB_DIR.get_file(&file).is_some() {
                file
            } else {
                let dir_index = base.join("index.ts");
                if SPEC_STDLIB_DIR.get_file(&dir_index).is_some() {
                    dir_index
                } else {
                    return Some(Err(ResolutionError::EmbeddedFileNotFound {
                        path: dir_index,
                    }));
                }
            }
        };

        Some(Ok(ModuleKey::Embedded {
            specifier: specifier.to_string(),
            path,
        }))
    }

    pub fn resolve(
        &self,
        path: impl AsRef<Path>,
        specifier: &str,
    ) -> Result<ModuleKey, ResolutionError> {
        let path = path.as_ref();
        if let Some(embedded) = Self::resolve_embedded(specifier) {
            return embedded;
        }

        let abs_path = if path.is_absolute() {
            path.to_path_buf()
        } else {
            std::env::current_dir()?.join(path)
        };

        let resolution = self.resolver.resolve(&abs_path, specifier);
        match resolution {
            Ok(r) => {
                // Check if browser field aliased to false (empty path indicates stub).
                if r.full_path().as_os_str().is_empty() {
                    return Ok(ModuleKey::BrowserStub {
                        specifier: specifier.to_string(),
                    });
                }
                let full_path = r.full_path();
                Ok(ModuleKey::OnDisk {
                    specifier: full_path
                        .to_str()
                        .ok_or_else(|| ResolutionError::InvalidUtf8 {
                            path: full_path.clone(),
                        })?
                        .to_string(),
                    path: full_path,
                })
            }
            Err(ResolveError::Ignored(..)) => Ok(ModuleKey::BrowserStub {
                specifier: specifier.to_string(),
            }),
            Err(e) => Err(e.into()),
        }
    }
}

pub fn list_embedded_files() -> Vec<String> {
    fn collect(dir: &Dir<'_>, out: &mut Vec<String>) {
        for file in dir.files() {
            if let Some(s) = file.path().to_str() {
                out.push(s.to_string());
            }
        }
        for sub in dir.dirs() {
            collect(sub, out);
        }
    }

    let mut files = Vec::new();
    collect(&SPEC_STDLIB_DIR, &mut files);
    files.sort();
    files
}
