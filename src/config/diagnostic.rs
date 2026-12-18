use super::Location;
use std::{
    fmt,
    path::{Path, PathBuf},
};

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

    pub fn error(&self, message: impl Into<String>) -> Diagnostic {
        self.site().error(message)
    }
}

impl fmt::Display for Field<'_> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}: {}", self.location, self.qualified_path())
    }
}

// References checked after building the layout keep just their source site.
#[derive(Clone, Debug)]
pub(crate) struct Site {
    file: PathBuf,
    line: usize,
    path: String,
}

impl Site {
    pub fn error(&self, message: impl Into<String>) -> Diagnostic {
        Diagnostic {
            site: self.clone(),
            message: message.into(),
            related: Vec::new(),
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
    site: Site,
    message: String,
    related: Vec<Site>,
}

impl Diagnostic {
    pub fn related(mut self, field: Field<'_>) -> Self {
        self.related.push(field.site());
        self
    }
}

impl fmt::Display for Diagnostic {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{} {}", self.site, self.message)?;
        if let Some((first, rest)) = self.related.split_first() {
            write!(f, " (see {first}")?;
            for site in rest {
                write!(f, ", {site}")?;
            }
            write!(f, ")")?;
        }
        Ok(())
    }
}

impl std::error::Error for Diagnostic {}
