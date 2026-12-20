use super::*;
use crate::terminal::{
    constraints, leading_path, path, print_error, printable, quote, reference, value,
};
use pleat::ChangeProblem;

struct Location<'a> {
    pub candidate: &'a Path,
    pub source: &'a Source,
}

pub(super) fn git_ref(origin: &Source) -> Option<&str> {
    origin
        .source
        .starts_with("https://")
        .then_some(origin.reference.as_deref().unwrap_or("HEAD"))
}

pub(super) fn source(origin: &Source) -> String {
    let name = &origin.source;
    if let Some(reference) = git_ref(origin) {
        format!("{name}@{reference}")
    } else {
        path(Path::new(name))
    }
}

impl Location<'_> {
    fn file(&self, file: &Path) -> String {
        match file.strip_prefix(self.candidate) {
            Ok(relative) => format!("{}/{}", source(self.source), relative.display()),
            Err(_) => path(file),
        }
    }

    fn legacy(&self, message: String) -> String {
        let prefix = self.candidate.to_string_lossy();
        match message.strip_prefix(prefix.as_ref()) {
            Some(rest) if rest.starts_with('/') => format!("{}{rest}", source(self.source)),
            _ => leading_path(message),
        }
    }

    fn problem(
        &self,
        id: &str,
        problem: &ChangeProblem,
        installed: Option<&DefinitionInfo>,
    ) -> String {
        let error = &problem.error;
        let message = error.render(|p| self.file(p), |s| self.legacy(s));
        let mut text = printable(&format!("profile {}  {message}", problem.profile));
        if let Some(setting) = error.rejected_setting() {
            if setting.spec.is_none() {
                text.push_str(&format!("\n  {}", printable(&setting.to_string())));
            }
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

fn verb(action: &Action) -> &'static str {
    match action {
        Action::Install(_) => "install",
        Action::Update { .. } => "update",
        Action::Remove(_) => "remove",
    }
}

fn references(plan: &Details) -> impl Iterator<Item = String> {
    let at = Location {
        candidate: &plan.candidate,
        source: &plan.action.receipt().origin,
    };
    plan.references().map(move |(profile, r)| {
        printable(&format!(
            "  profile {profile}  {}:{}  {}  {}",
            at.file(&r.site.file),
            r.site.line,
            r.instance,
            reference(r)
        ))
    })
}

fn coverage(plan: &Details) -> impl Iterator<Item = String> {
    let checked = &plan.usage.checked;
    (!checked.is_empty())
        .then(|| format!("Checked {}.", checked.join(", ")))
        .into_iter()
        .chain(
            plan.usage
                .skipped
                .iter()
                .map(|name| format!("Skipped unavailable profile '{name}'.")),
        )
}

fn display(file: &Path) -> String {
    printable(&path(file))
}

pub(super) fn blocked(layout: &Path, plan: &Details, reason: &Blocker) {
    let receipt = plan.action.receipt();
    let id = &receipt.id;
    let at = Location {
        candidate: &plan.candidate,
        source: &receipt.origin,
    };
    print_error(&format!(
        "Cannot {} {id} at {}",
        verb(&plan.action),
        display(&plan.target)
    ));
    eprintln!("  Layout       {} (only this layout)", display(layout));
    for line in coverage(plan) {
        eprintln!("  {line}");
    }
    for (profile, error) in &plan.usage.unchecked {
        eprintln!(
            "  cannot establish package dependencies for profile {profile}: {}",
            printable(&pleat::render_error(error, path, leading_path))
        );
    }
    match reason {
        Blocker::Incomplete => {}
        Blocker::InUse => {
            eprintln!("{id} is still in use.");
            for line in references(plan) {
                eprintln!("{line}");
            }
            eprintln!("Remove these references and try again. {id} is still installed.");
        }
        Blocker::Invalid(problems) => {
            for problem in problems {
                eprintln!("  {}", at.problem(id, problem, plan.installed.as_ref()));
            }
        }
        Blocker::Inspection(error) => {
            eprintln!(
                "  {}",
                printable(&pleat::render_error(
                    error,
                    |p| at.file(p),
                    |s| at.legacy(s)
                ))
            );
        }
    }
    if matches!(plan.action, Action::Update { .. }) {
        eprintln!("The installed copy is unchanged.");
    }
}

pub(super) fn unchanged(layout: &Path, plan: &Details) {
    println!(
        "{} is up to date at {}.",
        plan.action.receipt().id,
        display(&plan.target)
    );
    println!(
        "  Layout       {} (no changes to validate)",
        display(layout)
    );
}

fn field(key: &str, before: Option<&str>, after: Option<&str>) {
    if before.is_none() && after.is_none() {
        return;
    }
    let next = printable(after.unwrap_or("none"));
    if let Some(previous) = before
        && Some(previous) != after
    {
        println!("  {key:<13}{} → {next}", printable(previous));
    } else {
        println!("  {key:<13}{next}");
    }
}

fn file_change(change: &tree::Change) {
    use tree::Entry;
    let action = match (&change.before, &change.after) {
        (None, _) => "Added",
        (_, None) => "Removed",
        _ => "Changed",
    };
    let mut name = printable(&change.path.to_string_lossy());
    if name.is_empty() {
        if change.before.is_none() || change.after.is_none() {
            return;
        }
        name.push('.');
    }
    if matches!(
        change.after.as_ref().or(change.before.as_ref()),
        Some(Entry::Directory { .. })
    ) {
        name.push('/');
    }
    if matches!(change.after, Some(Entry::File {mode, ..}) if mode & 0o111 != 0) {
        name.push_str("  executable");
    }
    if let (Some(old), Some(new)) = (&change.before, &change.after)
        && old.mode() != new.mode()
    {
        name.push_str(&format!(
            "  {:04o} → {:04o}",
            old.mode() & 0o7777,
            new.mode() & 0o7777
        ));
    }
    println!("  {action:<13}{name}");
}

pub(super) fn summary(layout: &Path, plan: &Details, preview: bool) {
    let receipt = plan.action.receipt();
    let id = &receipt.id;
    let target = display(&plan.target);
    if preview {
        println!("Would {} {id} at {target}", verb(&plan.action));
    } else {
        match plan.action {
            Action::Install(_) => println!("Installed {id} at {target}"),
            Action::Update { .. } => println!("Updated {id} at {target}"),
            Action::Remove(_) => println!("Removed {id} from {target}"),
        }
    }
    let meta =
        |m: &DefinitionInfo, key: &str| m.metadata.as_ref().and_then(|x| x.get(key)).map(value);
    let manifest = plan.proposed.as_ref().or(plan.installed.as_ref());
    if let Some(info) = manifest {
        let name = meta(info, "name").unwrap_or_else(|| id.clone());
        println!("  Widget       {name} ({id}, {})", info.kind);
    }
    println!(
        "  Source       {}",
        display(Path::new(&receipt.origin.source))
    );
    println!("  Layout       {} (only this layout)", display(layout));
    let previous = plan.action.installed().filter(|_| plan.proposed.is_some());
    field(
        "Ref",
        previous.and_then(|r| git_ref(&r.origin)),
        git_ref(&receipt.origin),
    );
    field(
        "Commit",
        previous.and_then(|r| r.origin.revision.as_deref()),
        receipt.origin.revision.as_deref(),
    );
    field(
        "Version",
        plan.installed
            .as_ref()
            .and_then(|m| meta(m, "version"))
            .as_deref(),
        manifest.and_then(|m| meta(m, "version")).as_deref(),
    );
    for file in &plan.files {
        file_change(file);
    }
    for line in references(plan).chain(coverage(plan)) {
        println!("{line}");
    }
    if matches!(plan.action, Action::Install(_)) && plan.references().next().is_none() {
        if manifest.is_some_and(|m| m.activity) {
            println!("Add {id} to dynamic.activities in the clock island.");
        } else {
            println!("Add {id} to an island's widgets list.");
        }
    }
    if preview {
        println!("No files installed, replaced or removed.");
    }
    let missing = &plan.usage.missing;
    if !missing.is_empty() {
        eprintln!(
            "Still missing {}: {}",
            missing.len(),
            missing
                .iter()
                .map(|s| printable(s))
                .collect::<Vec<_>>()
                .join(", ")
        );
    } else if !preview && !matches!(plan.action, Action::Remove(_)) && layout.is_file() {
        println!("Check with pleat check --config {}", quote(layout));
    }
}
