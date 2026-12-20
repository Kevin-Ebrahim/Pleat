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
        let (mut inspection, providers) = catalog.package_inspection(&unplaced, &mut files);
        if let Some((id, proposal)) = &change
            && validation.is_ok()
        {
            validation = catalog
                .check_change(id, proposal, &mut inspection, &providers, &mut files)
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
    fn package_inspection(
        &self,
        unplaced: &BTreeSet<String>,
        files: &mut Files,
    ) -> (Inspection, Vec<Widget>) {
        let mut report = self.layout_references();
        let providers = self.providers(files, &mut report, None);
        let mut widgets = providers.widgets;
        widgets.extend(providers.auxiliary);

        // Use the active set before adding saved bindings. A dormant target
        // may itself have overrides and shortcuts that need inspection.
        let mut saved = providers.saved_shortcuts;
        let overrides = self.layout.overrides.value();
        let names: BTreeSet<_> = unplaced.iter().chain(overrides.keys()).collect();
        for name in names {
            if Layout::is_bar_element(name) || report.requires_provider(name) {
                continue;
            }
            let mut resolution = self.resolve(name, files);
            saved.append(&mut resolution.targets);
            if overrides.contains_key(name) {
                self.saved_reference(name, &mut report);
                widgets.extend(self.provider(name, resolution, &mut report));
            }
        }
        report.references.extend(saved);
        (report, widgets)
    }

    fn check_change(
        &self,
        id: &str,
        proposal: &WidgetChange,
        report: &mut Inspection,
        providers: &[Widget],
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
            if let Some(widget) = providers.iter().find(|w| w.id == *target) {
                widget.require_popup(std::slice::from_ref(&r.site))?;
                continue;
            }
            ensure!(
                !Layout::is_bar_element(target),
                r.site
                    .error(format!("popup target '{target}' has no available provider"))
            );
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
        if let Some(index) = report.errors.iter().position(|e| {
            if let Failure::Provider(name) = &e.failure
                && !report.requires_provider(name)
                && self.layout.definition_id(name) != id
            {
                return false;
            }
            !installing || e.missing_definition().is_none()
        }) {
            let error = report.errors.remove(index);
            return Err(match error.context {
                Some(site) => error.cause.context(*site),
                None => error.cause,
            });
        }
        Ok(())
    }
}
