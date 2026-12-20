use super::*;
use crate::terminal::{constraints, leading_path, printable};
use pleat::ChangeProblem;

pub(super) struct Location<'a> {
    pub candidate: &'a Path,
    pub source: &'a Source,
}

impl Location<'_> {
    fn source(&self) -> String {
        let name = &self.source.source;
        if name.starts_with("https://") {
            format!(
                "{name}@{}",
                self.source.reference.as_deref().unwrap_or("HEAD")
            )
        } else {
            path(Path::new(name))
        }
    }

    pub fn file(&self, file: &Path) -> String {
        match file.strip_prefix(self.candidate) {
            Ok(relative) => format!("{}/{}", self.source(), relative.display()),
            Err(_) => path(file),
        }
    }

    pub fn legacy(&self, message: String) -> String {
        let prefix = self.candidate.to_string_lossy();
        match message.strip_prefix(prefix.as_ref()) {
            Some(rest) if rest.starts_with('/') => format!("{}{rest}", self.source()),
            _ => leading_path(message),
        }
    }

    pub fn problem(
        &self,
        id: &str,
        problem: &ChangeProblem,
        installed: Option<&DefinitionInfo>,
    ) -> String {
        let error = &problem.error;
        let message = error.render(|p| self.file(p), |s| self.legacy(s));
        let mut text = printable(&format!("profile {}  {message}", problem.profile));
        if let Some(setting) = error.rejected_setting() {
            text.push_str(&format!("\n  {}", printable(&setting.to_string())));
            let same = problem.definition.as_deref() == Some(id);
            if let Some(previous) = installed
                .filter(|_| same)
                .and_then(|info| info.setting_definitions.get(&setting.key))
            {
                text.push_str(&format!("\n  Installed    {}", constraints(previous)));
            }
            if let Some(spec) = &setting.spec {
                let label = if same { "Proposed" } else { "Declared" };
                text.push_str(&format!("\n  {label:<13}{}", constraints(spec)));
            } else if same {
                text.push_str("\n  Proposed     setting not declared");
            }
        }
        text
    }
}
