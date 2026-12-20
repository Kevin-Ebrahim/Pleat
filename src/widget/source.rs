use anyhow::{Context, Result, ensure};
use serde::{Deserialize, Serialize};
use std::{
    path::{Path, PathBuf},
    process::Command,
};

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub(super) struct Source {
    pub source: String,
    #[serde(rename = "ref", skip_serializing_if = "Option::is_none")]
    pub reference: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub revision: Option<String>,
}

impl Source {
    pub fn new(input: String, reference: Option<String>) -> Result<Self> {
        let source = if input.starts_with("https://") {
            input.trim_end_matches('/').to_owned()
        } else {
            ensure!(
                !input.contains("://"),
                "use a local folder or an HTTPS Git URL"
            );
            let path = Path::new(&input);
            let dir = if path.is_file() && path.ends_with("widget.yaml") {
                path.with_file_name(".")
            } else {
                path.to_owned()
            };
            dir.canonicalize()
                .with_context(|| format!("could not open {input}"))?
                .into_os_string()
                .into_string()
                .map_err(|_| anyhow::anyhow!("expected a UTF-8 path"))?
        };
        Ok(Self {
            source,
            reference,
            revision: None,
        })
    }

    pub fn default_id(&self) -> &str {
        let name = self.source.rsplit('/').next().unwrap_or_default();
        if self.source.starts_with("https://") {
            name.strip_suffix(".git").unwrap_or(name)
        } else {
            name
        }
    }

    pub fn check_destination(&self, dir: &Path) -> Result<()> {
        let source = Path::new(&self.source);
        if source.is_absolute() {
            // The layout and widgets directory may not exist yet. Resolve
            // symlinks in the existing part before creating anything.
            let mut parent = dir;
            while !parent.try_exists()? {
                parent = parent.parent().context("missing destination parent")?;
            }
            let source = source
                .canonicalize()
                .with_context(|| format!("could not open package source {}", source.display()))?;
            ensure!(
                !parent.canonicalize()?.starts_with(source),
                "cannot install a widget inside its source folder"
            );
        }
        Ok(())
    }

    pub fn fetch(&mut self, stage: &Path) -> Result<PathBuf> {
        let Some(url) = self.source.strip_prefix("https://") else {
            ensure!(
                self.reference.is_none(),
                "--ref needs an HTTPS Git repository"
            );
            let path = Path::new(&self.source);
            ensure!(
                path.is_absolute() && path.is_dir() && !path.is_symlink(),
                "expected a local package folder at {}",
                path.display()
            );
            return Ok(path.to_owned());
        };
        ensure!(
            url.split_once('/')
                .is_some_and(|(host, path)| !host.is_empty() && !path.is_empty())
                && !url.contains(['@', '?', '#', '\\'])
                && !url.chars().any(|c| c.is_control() || c.is_whitespace()),
            "use an HTTPS Git URL without credentials, query or fragment"
        );
        let checkout = stage.join("checkout");
        let git = || {
            let mut command = Command::new("git");
            command
                .current_dir(stage)
                .env("GIT_ALLOW_PROTOCOL", "https")
                .env("GIT_TERMINAL_PROMPT", "0")
                .env("GIT_CONFIG_GLOBAL", "/dev/null")
                .env("GIT_CONFIG_NOSYSTEM", "1")
                .env_remove("GIT_DIR")
                .env_remove("GIT_WORK_TREE")
                .env_remove("GIT_INDEX_FILE")
                .args(["-c", "core.hooksPath=/dev/null"]);
            command
        };
        let mut clone = git();
        clone.args([
            "clone",
            "--quiet",
            "--depth=1",
            "--single-branch",
            "--no-recurse-submodules",
            "--template=",
        ]);
        if let Some(reference) = &self.reference {
            ensure!(
                !reference.is_empty() && !reference.chars().any(char::is_control),
                "invalid Git ref"
            );
            clone.arg("--branch").arg(reference);
        }
        let status = clone
            .arg("--")
            .arg(&self.source)
            .arg(&checkout)
            .status()
            .context("could not run git. Install Git or use a local widget folder")?;
        ensure!(status.success(), "could not fetch the widget repository");
        let head = git()
            .arg("-C")
            .arg(&checkout)
            .args(["rev-parse", "--verify", "HEAD"])
            .output()?;
        ensure!(head.status.success(), "could not read the widget commit");
        self.revision = Some(String::from_utf8(head.stdout)?.trim().to_owned());
        ensure!(
            !checkout.join(".gitmodules").try_exists()?,
            "widget packages do not support Git submodules"
        );
        Ok(checkout)
    }
}
