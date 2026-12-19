use std::{
    env,
    io::{self, IsTerminal},
    path::Path,
};

pub fn path(path: &Path) -> String {
    if let Some(home) = env::home_dir()
        && let Ok(rest) = path.strip_prefix(home)
    {
        return Path::new("~").join(rest).display().to_string();
    }
    path.display().to_string()
}

pub fn heading(message: &str) -> String {
    if io::stdout().is_terminal() && env::var_os("NO_COLOR").is_none() {
        format!("\x1b[1m{message}\x1b[0m")
    } else {
        message.to_owned()
    }
}

pub fn error(message: &str) {
    let label = if io::stderr().is_terminal() && env::var_os("NO_COLOR").is_none() {
        "\x1b[31mpleat:\x1b[0m"
    } else {
        "pleat:"
    };
    let mut text = message.to_owned();
    if let Some(home) = env::home_dir().and_then(|p| p.to_str().map(str::to_owned)) {
        text = text.replace(&format!("{home}/"), "~/");
    }
    eprintln!("{label} {text}");
}
