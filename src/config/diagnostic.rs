use super::Location;
use std::{
    fmt,
    path::{Path, PathBuf},
};

// Keep the filename separate from the context and the underlying error.
// Each level of an import chain can have its own source file.
#[derive(Debug)]
pub(crate) enum FileContext {
    At(&'static str, PathBuf),
    Source {
        file: PathBuf,
        detail: String,
        cause: anyhow::Error,
    },
}

impl FileContext {
    pub(crate) fn new(file: &Path, detail: String, cause: impl Into<anyhow::Error>) -> Self {
        Self::Source {
            file: file.to_owned(),
            detail,
            cause: cause.into(),
        }
    }

    pub(crate) fn read(file: &Path, cause: impl Into<anyhow::Error>) -> Self {
        Self::new(file, String::new(), cause)
    }

    pub(crate) fn yaml_location(&self) -> Option<(&Path, usize)> {
        let Self::Source { file, cause, .. } = self else {
            return None;
        };
        let line =
            if let Some(scan) = cause.downcast_ref::<serde_saphyr::granit_parser::ScanError>() {
                scan.marker().line()
            } else if let Some(line) = cause.downcast_ref::<super::document::YamlLine>() {
                line.0
            } else {
                cause
                    .downcast_ref::<serde_saphyr::Error>()?
                    .location()?
                    .line()
                    .try_into()
                    .ok()?
            };
        Some((file, line))
    }

    pub(crate) fn render(&self, path: impl Fn(&Path) -> String) -> String {
        match self {
            Self::At(reason, file) => format!("{reason} at {}", path(file)),
            Self::Source { file, detail, .. } => format!("{}{detail}", path(file)),
        }
    }
}

impl fmt::Display for FileContext {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.render(|p| p.display().to_string()))
    }
}

impl std::error::Error for FileContext {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            Self::At(..) => None,
            Self::Source { cause, .. } => Some(cause.as_ref()),
        }
    }
}

// A borrowed cursor follows the winning field in a composed document.
pub(crate) struct Field<'a> {
    pub path: String,
    pub location: Location<'a>,
    definition: Option<&'a Path>,
}

impl<'a> Location<'a> {
    pub fn at(self, path: impl Into<String>) -> Field<'a> {
        Field {
            path: path.into(),
            location: self,
            definition: None,
        }
    }
}

impl<'a> Field<'a> {
    pub fn widget(mut self, definition: &'a Path) -> Self {
        self.definition = Some(definition);
        self
    }

    pub fn child(&self, key: &str) -> Self {
        Self {
            path: format!("{}.{key}", self.path),
            location: self.location.child(key),
            definition: self.definition,
        }
    }

    pub fn index(&self, index: usize) -> Self {
        Self {
            location: self.location.child(&index.to_string()),
            path: format!("{}[{index}]", self.path),
            definition: self.definition,
        }
    }

    pub fn site(&self) -> Site {
        Site {
            file: self.location.file.to_owned(),
            line: self.location.line,
            path: self.qualified_path(),
        }
    }

    fn qualified_path(&self) -> String {
        if self
            .definition
            .is_some_and(|file| file != self.location.file)
        {
            format!("widgets.{}", self.path)
        } else {
            self.path.clone()
        }
    }

    pub(crate) fn error(&self, message: impl Into<String>) -> Diagnostic {
        self.site().error(message)
    }
}

impl fmt::Display for Field<'_> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}: {}", self.location, self.qualified_path())
    }
}

// References checked after building the layout keep just their source site.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct Site {
    pub file: PathBuf,
    pub line: usize,
    pub path: String,
}

impl Site {
    pub(crate) fn error(&self, message: impl Into<String>) -> Diagnostic {
        Diagnostic {
            site: self.clone(),
            message: message.into(),
            related: Vec::new(),
            rejection: None,
        }
    }
}

impl fmt::Display for Site {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(
            f,
            "{}: line {}: {}",
            self.file.display(),
            self.line,
            self.path
        )
    }
}

#[derive(Debug)]
pub(crate) struct Diagnostic {
    pub(crate) site: Site,
    pub(crate) message: String,
    related: Vec<Site>,
    pub(crate) rejection: Option<Box<super::RejectedSetting>>,
}

impl Diagnostic {
    pub(crate) fn with_related(mut self, sites: &[Site]) -> Self {
        self.related.extend_from_slice(sites);
        self
    }

    pub fn related(mut self, field: Field<'_>) -> Self {
        self.related.push(field.site());
        self
    }

    pub(crate) fn render(&self, site: impl Fn(&Site) -> String) -> String {
        let mut text = format!("{} {}", site(&self.site), self.message);
        // Keep the public check error unchanged for early schema failures.
        if let Some(setting) = &self.rejection
            && setting.spec.is_some()
        {
            text = format!("{setting}: {text}");
        }
        if !self.related.is_empty() {
            let related = self.related.iter().map(site).collect::<Vec<_>>();
            text.push_str(&format!(" (see {})", related.join(", ")));
        }
        text
    }
}

impl fmt::Display for Diagnostic {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.render(Site::to_string))
    }
}

impl std::error::Error for Diagnostic {}

pub(crate) fn closest<'a>(name: &str, names: impl Iterator<Item = &'a str>) -> Option<&'a str> {
    if name.len() > 128 {
        return None;
    }
    names
        .filter(|n| n.len() <= 128)
        .map(|n| (strsim::osa_distance(name, n), n))
        .filter(|(d, _)| *d > 0 && *d <= if name.len() < 6 { 1 } else { 2 })
        .min()
        .map(|(_, n)| n)
}

pub(crate) fn suggestion<'a>(name: &str, names: impl Iterator<Item = &'a str>) -> String {
    closest(name, names)
        .map(|n| format!(" Did you mean '{n}'?"))
        .unwrap_or_default()
}
