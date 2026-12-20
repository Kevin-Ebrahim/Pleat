use super::*;

#[derive(Clone)]
pub enum WidgetChange {
    Install(PathBuf),
    Update(PathBuf),
    Remove,
}

#[derive(Default)]
pub struct Usage {
    pub checked: Vec<String>,
    pub skipped: Vec<String>,
    pub references: Vec<(String, Reference)>,
    pub missing: BTreeSet<String>,
}

pub fn usage(layout: &Path, defaults: &Path) -> Result<Usage> {
    profiles(layout, defaults, None)
}

pub fn validate_widget_change(
    layout: &Path,
    defaults: &Path,
    id: &str,
    proposal: WidgetChange,
) -> Result<Usage> {
    profiles(layout, defaults, Some((id, proposal)))
}

fn profiles(layout: &Path, defaults: &Path, change: Option<(&str, WidgetChange)>) -> Result<Usage> {
    let mut usage = Usage::default();
    let library = || {
        Library::directories(
            layout,
            defaults,
            change.as_ref().map(|(id, op)| (id.to_string(), op.clone())),
        )
    };
    let mut files = Files::new();
    let empty = Catalog::new(library(), Layout::empty(layout, &mut files)?);
    let mut unplaced = empty.definition_names();
    if let Some((id, proposal)) = &change {
        if matches!(proposal, WidgetChange::Remove) {
            unplaced.remove(*id);
        } else {
            unplaced.insert(id.to_string());
            empty
                .resolve(id, &mut files)
                .provider
                .with_context(|| format!("invalid package '{id}'"))?;
        }
    }

    let mut catalogs = Vec::new();
    if layout.try_exists()? {
        let document = read(layout)?;
        let profiles = section(document.value(), "profiles", "profiles")?;
        for profile in std::iter::once("base").chain(profiles.keys().map(String::as_str)) {
            if profile != "base"
                && let Some(file) = profiles[profile].as_str()
                && !layout.with_file_name(file).try_exists()?
            {
                usage.skipped.push(profile.to_owned());
                continue;
            }
            let selected = Layout::read(layout, &mut files, Some(profile), &mut None)?;
            for name in selected
                .buttons()
                .chain(selected.overrides.value().keys())
                .chain(selected.activities().map(|r| &r.instance))
            {
                unplaced.remove(selected.definition_id(name));
            }
            catalogs.push((profile.to_owned(), Catalog::new(library(), selected)));
        }
    } else {
        catalogs.push(("base".into(), empty));
    }

    let mut validation = Ok(());
    for (profile, catalog) in catalogs {
        let mut inspection = catalog.inspect(&mut files);
        let overrides = catalog.layout.overrides.value();
        let mut names = unplaced.clone();
        names.extend(overrides.keys().cloned());
        names.extend(catalog.layout.activities().map(|r| r.instance.clone()));
        for name in catalog.layout.buttons() {
            names.remove(name);
        }
        for name in names {
            if Layout::is_bar_element(&name) {
                continue;
            }
            if overrides.contains_key(&name) && !inspection.requires_provider(&name) {
                catalog.saved_reference(&name, &mut inspection);
            }
            let result = catalog.resolve(&name, &mut files);
            inspection.references.extend(result.targets);
            if let Err(error) = result.provider {
                if error.is::<package::MissingDefinition>() {
                    usage
                        .missing
                        .insert(catalog.layout.definition_id(&name).into());
                }
                if change
                    .as_ref()
                    .is_some_and(|(id, _)| catalog.layout.definition_id(&name) == *id)
                    && inspection.details(&name).is_none()
                {
                    inspection.record(Failure::Provider(name), error);
                }
            }
        }
        if let Some((id, proposal)) = &change
            && validation.is_ok()
        {
            validation = catalog
                .check_change(id, proposal, &mut inspection, &mut files)
                .with_context(|| format!("{} (profile {profile})", layout.display()));
        }
        usage.missing.extend(
            inspection
                .missing_definitions()
                .into_iter()
                .map(str::to_owned),
        );
        usage.references.extend(
            inspection
                .references
                .into_iter()
                .map(|r| (profile.clone(), r)),
        );
        usage.checked.push(profile);
    }
    if let Some((id, WidgetChange::Remove)) = change
        && usage.references.iter().any(|(_, r)| r.definition == id)
    {
        return Ok(usage);
    }
    validation?;
    Ok(usage)
}

impl Catalog {
    fn check_change(
        &self,
        id: &str,
        proposal: &WidgetChange,
        report: &mut Inspection,
        files: &mut Files,
    ) -> Result<()> {
        let installing = matches!(proposal, WidgetChange::Install(_));
        ensure!(
            !installing || self.layout.definition_id(id) == id,
            "'{id}' is already a named instance. Choose another ID with --as"
        );
        for r in &report.references {
            let ReferenceKind::Popup { from, .. } = &r.kind else {
                continue;
            };
            if r.definition != id && self.layout.definition_id(from) != id {
                continue;
            }
            let target = &r.instance;
            match self.resolve(target, files).provider {
                Ok(found) => found.widget.require_popup(std::slice::from_ref(&r.site))?,
                Err(e) if installing && e.is::<package::MissingDefinition>() => {
                    report.errors.push(LayoutError {
                        failure: Failure::Provider(target.clone()),
                        cause: e,
                        context: None,
                    });
                }
                Err(error) => {
                    return Err(error.context(r.site.error(format!("popup target '{target}'"))));
                }
            }
        }
        if let Some(index) = report
            .errors
            .iter()
            .position(|e| !installing || e.missing_definition().is_none())
        {
            let error = report.errors.remove(index);
            return Err(match error.context {
                Some(site) => error.cause.context(*site),
                None => error.cause,
            });
        }
        Ok(())
    }
}
