use anyhow::{Context, Result, ensure};
use semver::Version;
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::{env, fs, path::Path, process::Command, time::Duration};

const LATEST: &str = "https://api.github.com/repos/Kevin-Ebrahim/Pleat/releases/latest";

#[derive(Deserialize)]
struct Release {
    tag_name: String,
    assets: Vec<Asset>,
}

#[derive(Deserialize)]
struct Asset {
    name: String,
    digest: Option<String>,
    browser_download_url: String,
}

pub fn download(stage: &Path) -> Result<Option<Version>> {
    let config = ureq::Agent::config_builder()
        .https_only(true)
        .timeout_global(Some(Duration::from_secs(90)))
        .build();
    let agent = ureq::Agent::new_with_config(config);
    let fetch = |url: &str| -> Result<Vec<u8>, ureq::Error> {
        agent
            .get(url)
            .call()?
            .body_mut()
            .with_config()
            .limit(64 * 1024 * 1024)
            .read_to_vec()
    };
    let metadata = match fetch(LATEST) {
        Err(ureq::Error::StatusCode(404)) => {
            anyhow::bail!("no stable Pleat release has been published yet")
        }
        other => other.context("could not check GitHub Releases")?,
    };
    let release: Release = serde_json::from_slice(&metadata)?;
    release.extract(stage, fetch)
}

pub(crate) fn checksum(data: &[u8]) -> String {
    use std::fmt::Write;
    let mut value = String::from("sha256:");
    for byte in Sha256::digest(data) {
        write!(value, "{byte:02x}").unwrap();
    }
    value
}

impl Release {
    fn extract(
        &self,
        stage: &Path,
        fetch: impl FnOnce(&str) -> Result<Vec<u8>, ureq::Error>,
    ) -> Result<Option<Version>> {
        let version = Version::parse(
            self.tag_name
                .strip_prefix('v')
                .context("expected a v-prefixed release tag")?,
        )?;
        if version <= Version::parse(env!("CARGO_PKG_VERSION"))? {
            return Ok(None);
        }
        let name = format!("pleat-linux-{}.tar.gz", env::consts::ARCH);
        let asset = self
            .assets
            .iter()
            .find(|a| a.name == name)
            .with_context(|| format!("release {version} has no {name}"))?;
        let digest = asset
            .digest
            .as_deref()
            .context("missing release checksum")?;
        let data = fetch(&asset.browser_download_url).context("could not download Pleat")?;
        ensure!(checksum(&data) == digest, "release checksum mismatch");
        let archive = stage.join(name);
        fs::write(&archive, data)?;
        let result = Command::new("tar")
            .current_dir(stage)
            .arg("-xzf")
            .arg(archive)
            .args(["pleat/pleat", "pleat/ui", "pleat/config"])
            .status()
            .context("could not run tar to unpack Pleat")?;
        ensure!(result.success(), "could not unpack Pleat");
        Ok(Some(version))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn verifies_the_matching_archive_before_unpacking_it() {
        let stage = tempfile::tempdir().unwrap();
        let archive = Command::new("tar")
            .args([
                "-czf",
                "-",
                "--transform=s,^,pleat/,",
                "pleat",
                "ui/shell.qml",
                "config/pleat.yaml",
            ])
            .output()
            .unwrap();
        assert!(archive.status.success());
        let mut release = Release {
            tag_name: format!("v{}", env!("CARGO_PKG_VERSION")),
            assets: vec![Asset {
                name: format!("pleat-linux-{}.tar.gz", env::consts::ARCH),
                digest: Some(checksum(&archive.stdout)),
                browser_download_url: "fixture".into(),
            }],
        };
        assert!(
            release
                .extract(stage.path(), |_| panic!("already installed"))
                .unwrap()
                .is_none()
        );
        release.tag_name = "v999.0.0".into();
        let error = release.extract(stage.path(), |_| Ok(vec![0])).unwrap_err();
        assert!(error.to_string().contains("checksum mismatch"));
        assert!(!stage.path().join("pleat").exists());
        release
            .extract(stage.path(), |_| Ok(archive.stdout))
            .unwrap();
        for file in ["pleat", "ui/shell.qml", "config/pleat.yaml"] {
            assert!(stage.path().join("pleat").join(file).is_file());
        }
    }
}
