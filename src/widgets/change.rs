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
    pub unchecked: Vec<(String, anyhow::Error)>,
    pub references: Vec<(String, Reference)>,
    pub missing: BTreeSet<String>,
}

impl Usage {
    pub fn references_to(&self, id: &str) -> impl Iterator<Item = (&str, &Reference)> {
        self.references
            .iter()
            .filter(move |(_, r)| r.definition == id)
            .map(|(profile, r)| (profile.as_str(), r))
    }
}

pub struct ChangeProblem {
    pub profile: String,
    pub definition: Option<String>,
    pub error: LayoutError,
}

#[derive(Default)]
pub struct Assessment {
    pub usage: Usage,
    pub proposed: Option<DefinitionInfo>,
    pub problems: Vec<ChangeProblem>,
}

impl Assessment {
    // Composition and discovery read live files. Those results remain valid
    // only if the proposal leaves their inputs intact.
    fn input(&mut self, tree: &files::PackageFiles, profile: &str, owner: &str, file: &Path) {
        let lookup = tree.lookup(file);
        if !file.is_file() && !lookup.disk.as_ref().is_ok_and(|p| p.is_file()) {
            return;
        }
        for (id, path) in lookup.packages {
            let site = Site {
                file: file.to_owned(),
                line: 1,
                path: owner.to_owned(),
            };
            if tree.candidate(&id).is_some()
                && !lookup
                    .disk
                    .as_ref()
                    .is_ok_and(|proposed| files::same_input(file, proposed))
            {
                let error = site.error(format!("package '{id}' would change a configuration input. Move the input outside the package or preserve its contents"));
                self.problems.push(ChangeProblem {
                    profile: profile.to_owned(),
                    definition: None,
                    error: LayoutError {
                        failure: Failure::Layout,
                        context: None,
                        cause: error.into(),
                    },
                });
            }
            self.usage.references.push((
                profile.to_owned(),
                Reference {
                    instance: owner.to_owned(),
                    definition: id,
                    kind: ReferenceKind::Asset { path },
                    site,
                },
            ));
        }
    }
}

pub fn usage(layout: &Path, defaults: &Path) -> Result<Usage> {
    Ok(profiles(layout, defaults, None)?.usage)
}

pub fn validate_widget_change(
    layout: &Path,
    defaults: &Path,
    id: &str,
    proposal: WidgetChange,
) -> Result<Assessment> {
    profiles(layout, defaults, Some((id, proposal)))
}

fn profiles(
    layout: &Path,
    defaults: &Path,
    change: Option<(&str, WidgetChange)>,
) -> Result<Assessment> {
    let mut result = Assessment::default();
    let packages = Rc::new(files::PackageFiles::new(
        &layout.with_file_name("widgets"),
        change.as_ref(),
    )?);
    let library = || Library::directories(layout, defaults, Some(packages.clone()));
    let mut files = Files::new();
    let empty = Catalog::new(library(), Layout::empty(layout, &mut files)?);
    let mut unplaced = DefinitionFile::inventory(&Library::roots(layout, defaults), |id, path| {
        result.input(&packages, "base", id, &path);
    });
    let mut clock_source_changed = false;
    if let Some((id, proposal)) = &change {
        if matches!(proposal, WidgetChange::Remove) {
            unplaced.remove(*id);
        } else {
            unplaced.insert(id.to_string());
            let invalid = || format!("invalid package '{id}'");
            let checked = empty
                .checked_definition(id, &mut files)
                .with_context(invalid)?;
            result.proposed = Some(DefinitionInfo::from_checked(&checked));
            let proposed = empty.defaults(id, checked).with_context(invalid)?;
            let previous = Library::directories(layout, defaults, None)
                .load(id, &mut files)
                .ok()
                .and_then(|(_, doc)| Source::from_definition(doc.value()));
            clock_source_changed =
                (proposed.widget.source == Source::Clock) != (previous == Some(Source::Clock));
        }
    }

    let mut catalogs = Vec::new();
    if layout.try_exists()? {
        let document =
            read(layout).context("cannot establish package dependencies from the layout")?;
        let profiles = section(document.value(), "profiles", "profiles")?;
        for profile in std::iter::once("base").chain(profiles.keys().map(String::as_str)) {
            if profile != "base"
                && let Some(file) = profiles[profile].as_str()
                && !layout.with_file_name(file).try_exists()?
            {
                result.input(&packages, profile, "layout", &layout.with_file_name(file));
                result.usage.skipped.push(profile.to_owned());
                continue;
            }
            let selected = match Layout::read(layout, &mut files, Some(profile), &mut None) {
                Ok(layout) => layout,
                Err(error) => {
                    result.usage.unchecked.push((profile.to_owned(), error));
                    continue;
                }
            };
            for input in &selected.inputs {
                result.input(&packages, profile, "layout", input);
            }
            catalogs.push((profile.to_owned(), Catalog::new(library(), selected)));
        }
    } else {
        result.input(&packages, "base", "layout", layout);
        catalogs.push(("base".into(), empty));
    }

    // Discover profile-local reachability before assigning standalone roots.
    // A transitive shortcut can be the only use of a definition.
    let usage = &mut result.usage;
    let mut reachable = Vec::new();
    for (profile, catalog) in catalogs {
        let mut inspection = catalog.layout_references();
        let providers = catalog.collect(&mut files, &mut inspection, View::Package);
        for instance in inspection
            .instances
            .values()
            .chain(inspection.incomplete.values())
        {
            unplaced.remove(&instance.definition);
        }
        reachable.push((profile, catalog, inspection, providers));
    }
    for (profile, catalog, mut inspection, mut providers) in reachable {
        providers
            .dormant
            .extend(catalog.follow_saved(&mut inspection, unplaced.clone(), true));
        catalog.validate(&providers, &mut inspection, View::Package);
        usage.missing.extend(
            inspection
                .missing_definitions()
                .into_iter()
                .map(str::to_owned),
        );
        if let Some((id, proposal)) = &change
            && !matches!(proposal, WidgetChange::Remove)
        {
            let installing = matches!(proposal, WidgetChange::Install(_));
            ensure!(
                !installing || catalog.layout.definition_id(id) == *id,
                "'{id}' is already a named instance in profile {profile}. Choose another ID with --as"
            );
            result.problems.extend(catalog.affected_problems(
                id,
                installing,
                &profile,
                &mut inspection,
                clock_source_changed,
            ));
        }
        // A standalone package's shortcut to itself disappears with the
        // package. Keep it for capability checks, but it has no external user.
        usage.references.extend(
            inspection
                .references
                .into_iter()
                .filter(|r| {
                    !matches!(&r.kind, ReferenceKind::Popup { from, .. }
                    if from == &r.instance && from == &r.definition && unplaced.contains(from))
                })
                .map(|r| (profile.clone(), r)),
        );
        usage.checked.push(profile);
    }
    Ok(result)
}

impl Catalog {
    fn affected_problems(
        &self,
        id: &str,
        installing: bool,
        profile: &str,
        report: &mut Inspection,
        clock_source_changed: bool,
    ) -> Vec<ChangeProblem> {
        let changed = |name: &str| self.layout.definition_id(name) == id;
        // A changed button can also remove or restore the implicit clock.
        let clock_changed = clock_source_changed
            && !self.layout.clock_placed
            && self.layout.styles.bar["clock"]["visible"] != false
            && report
                .clock_buttons
                .iter()
                .all(|definition| definition == id)
            && self.layout.buttons().any(|name| changed(name));
        let affected = |name: &str| changed(name) || (name == "bar.clock" && clock_changed);
        let errors = std::mem::take(&mut report.errors);
        let sites = |target: &str| {
            report
                .incoming_shortcuts(target)
                .filter(|r| {
                    affected(target)
                        || matches!(&r.kind, ReferenceKind::Popup {from, ..} if affected(from))
                })
                .map(|r| r.site.clone())
                .collect::<Vec<_>>()
        };
        let mut problems = Vec::new();
        for mut error in errors {
            if installing && error.missing_definition().is_some() {
                continue;
            }
            let relevant = match &error.failure {
                Failure::Activity(name) | Failure::Feedback(name) => changed(name),
                Failure::MultipleAudio(names) => names
                    .iter()
                    .any(|name| changed(name) || !sites(name).is_empty()),
                Failure::Provider(name) | Failure::Popup(name) => {
                    affected(name) || !sites(name).is_empty()
                }
                Failure::Layout => true,
            };
            let affected_asset = error
                .cause
                .downcast_ref::<AssetError>()
                .is_some_and(|asset| asset.affected_by.as_deref() == Some(id));
            if !relevant && !affected_asset {
                continue;
            }
            if let Failure::Provider(name) = &error.failure
                && let Some((first, rest)) = sites(name).split_first()
            {
                error.context = Some(Box::new(
                    first
                        .error(format!("popup target '{name}'"))
                        .with_related(rest),
                ));
            }
            let definition = error
                .rejected_setting()
                .map(|setting| self.layout.definition_id(&setting.instance).to_owned());
            problems.push(ChangeProblem {
                profile: profile.into(),
                definition,
                error,
            });
        }
        problems
    }
}
