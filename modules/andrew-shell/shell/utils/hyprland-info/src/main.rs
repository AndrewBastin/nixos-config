use clap::Parser;
use hyprland::event_listener::EventListener;
use hyprland::shared::{HyprData, HyprDataActiveOptional};
use lru::LruCache;
use serde::Serialize;
use std::cell::RefCell;
use std::collections::{HashMap, HashSet};
use std::env;
use std::fs;
use std::num::NonZeroUsize;
use std::path::{Path, PathBuf};
use std::rc::Rc;
use walkdir::WalkDir;

#[derive(Parser)]
#[command(name = "hyprland-info")]
#[command(about = "Hyprland workspace and window information tool")]
struct Args {
    #[arg(long, help = "Monitor workspace and window state, output JSON")]
    monitor: bool,
}

type IconCache = Rc<RefCell<LruCache<(String, String), Option<String>>>>;

// Window addresses currently flagged urgent. The hyprland 0.4.0-beta.3 crate
// doesn't expose `urgent` on Client, so we derive it from socket2 events:
// add on `urgent>>`, remove when the focused window matches (Hyprland clears
// the flag on focus) or when the window closes. State pre-dating daemon
// startup is invisible to us — acceptable for a transient alert flag.
type UrgentAddrs = Rc<RefCell<HashSet<String>>>;

#[derive(Serialize)]
struct WorkspaceState {
    monitors: HashMap<String, MonitorInfo>,
    active_window: Option<ActiveWindowInfo>,
}

#[derive(Serialize)]
struct MonitorInfo {
    workspaces: Vec<WorkspaceInfo>,
}

#[derive(Serialize)]
struct WorkspaceInfo {
    id: i32,
    name: String,
    active: bool,
    urgent: bool,
    toplevels: Vec<ToplevelInfo>,
}

#[derive(Serialize)]
struct ToplevelInfo {
    app_id: Option<String>,
    icon_name: Option<String>,
}

#[derive(Serialize)]
struct ActiveWindowInfo {
    title: String,
    app_id: Option<String>,
    icon_name: Option<String>,
}

fn get_system_data_dirs() -> Vec<PathBuf> {
    let mut dirs = Vec::new();

    if let Ok(home) = env::var("HOME") {
        dirs.push(PathBuf::from(home).join(".local/share"));
    }

    let xdg_data_dirs = env::var("XDG_DATA_DIRS")
        .unwrap_or_else(|_| "/usr/local/share:/usr/share".to_string());

    dirs.extend(
        xdg_data_dirs
            .split(':')
            .filter(|s| !s.is_empty())
            .map(PathBuf::from),
    );

    dirs
}

fn get_file_by_suffix(directory: &Path, suffix: &str, check_lower_case: bool) -> Option<PathBuf> {
    if !directory.exists() {
        return None;
    }

    for entry in WalkDir::new(directory)
        .follow_links(true)
        .into_iter()
        .filter_map(Result::ok)
        .filter(|e| {
            let ft = e.file_type();
            if ft.is_file() {
                true
            } else if ft.is_symlink() {
                fs::metadata(e.path()).map(|m| m.is_file()).unwrap_or(false)
            } else {
                false
            }
        })
    {
        let filename = entry.file_name().to_string_lossy();

        if filename.len() < suffix.len() {
            continue;
        }

        if filename.ends_with(suffix) {
            return Some(entry.path().to_path_buf());
        }

        if check_lower_case {
            let suffix_lower = suffix.to_lowercase();
            if filename.ends_with(&suffix_lower) {
                return Some(entry.path().to_path_buf());
            }
        }
    }

    None
}

fn get_desktop_file_path(
    app_identifier: &str,
    alternative_app_identifier: &str,
) -> Option<PathBuf> {
    if app_identifier.is_empty() {
        return None;
    }

    let data_dirs = get_system_data_dirs();

    for data_dir in data_dirs {
        let data_app_dir = data_dir.join("applications");

        let desktop_file_suffix = format!("{}.desktop", app_identifier);
        if let Some(path) = get_file_by_suffix(&data_app_dir, &desktop_file_suffix, true) {
            return Some(path);
        }

        if !alternative_app_identifier.is_empty() {
            let desktop_file_suffix = format!("{}.desktop", alternative_app_identifier);
            if let Some(path) = get_file_by_suffix(&data_app_dir, &desktop_file_suffix, true) {
                return Some(path);
            }
        }
    }

    // Apps whose desktop file isn't named after their class (Cider: `cider-2.desktop` with
    // `StartupWMClass=Cider`) say which class they own instead.
    let wm_class_matches = |path: &Path| {
        fs::read_to_string(path).ok().is_some_and(|content| {
            content.lines().filter_map(|l| l.trim().strip_prefix("StartupWMClass=")).any(|class| {
                class.eq_ignore_ascii_case(app_identifier)
                    || (!alternative_app_identifier.is_empty() && class.eq_ignore_ascii_case(alternative_app_identifier))
            })
        })
    };
    get_system_data_dirs().into_iter().find_map(|data_dir| {
        fs::read_dir(data_dir.join("applications")).ok()?.flatten().map(|e| e.path())
            .find(|p| p.extension().is_some_and(|e| e == "desktop") && wm_class_matches(p))
    })
}

fn has_icon_in_theme(icon_name: &str) -> bool {
    let mut icon_dirs = vec![
        PathBuf::from("/usr/share/icons/hicolor"),
        PathBuf::from("/usr/share/pixmaps"),
    ];

    if let Ok(home) = env::var("HOME") {
        icon_dirs.push(PathBuf::from(home).join(".local/share/icons"));
    }

    for data_dir in get_system_data_dirs() {
        icon_dirs.push(data_dir.join("icons/hicolor"));
        icon_dirs.push(data_dir.join("pixmaps"));
    }

    for icon_dir in icon_dirs {
        if !icon_dir.exists() {
            continue;
        }

        for ext in &[".png", ".svg", ".xpm"] {
            let pattern = format!("{}{}", icon_name, ext);

            for entry in WalkDir::new(&icon_dir)
                .follow_links(true)
                .into_iter()
                .filter_map(Result::ok)
                .filter(|e| {
                    let ft = e.file_type();
                    if ft.is_file() {
                        true
                    } else if ft.is_symlink() {
                        fs::metadata(e.path()).map(|m| m.is_file()).unwrap_or(false)
                    } else {
                        false
                    }
                })
            {
                if entry.file_name().to_string_lossy() == pattern {
                    return true;
                }
            }
        }
    }

    false
}

fn read_desktop_file_icon(desktop_file_path: &Path) -> Option<String> {
    let content = fs::read_to_string(desktop_file_path).ok()?;
    let mut in_desktop_entry = false;

    for line in content.lines() {
        let line = line.trim();

        if line == "[Desktop Entry]" {
            in_desktop_entry = true;
            continue;
        }

        if line.starts_with('[') && line.ends_with(']') {
            in_desktop_entry = false;
            continue;
        }

        if in_desktop_entry && line.starts_with("Icon=") {
            return Some(line.strip_prefix("Icon=")?.trim().to_string());
        }
    }

    None
}

fn get_icon_name(app_identifier: &str, alternative_app_identifier: &str) -> Option<String> {
    if let Some(desktop_file_path) = get_desktop_file_path(app_identifier, alternative_app_identifier)
    {
        if let Some(icon_name) = read_desktop_file_icon(&desktop_file_path) {
            return Some(icon_name);
        }
    }

    if has_icon_in_theme(app_identifier) {
        return Some(app_identifier.to_string());
    }

    let app_identifier_lower = app_identifier.to_lowercase();
    if app_identifier_lower != app_identifier && has_icon_in_theme(&app_identifier_lower) {
        return Some(app_identifier_lower);
    }

    let app_identifier_desktop = format!("{}-desktop", app_identifier);
    if has_icon_in_theme(&app_identifier_desktop) {
        return Some(app_identifier_desktop);
    }

    if let Some(first_space_idx) = app_identifier.find(' ') {
        let first_word = app_identifier[..first_space_idx].to_lowercase();
        if has_icon_in_theme(&first_word) {
            return Some(first_word);
        }
    }

    if let Some(first_dash_idx) = app_identifier.find('-') {
        let first_word = app_identifier[..first_dash_idx].to_lowercase();
        if has_icon_in_theme(&first_word) {
            return Some(first_word);
        }
    }

    None
}



#[derive(serde::Deserialize)]
struct Monitor {
    id: i128,
    name: String,
    #[serde(rename = "activeWorkspace")]
    active_workspace: ActiveWorkspace,
}

#[derive(serde::Deserialize)]
struct ActiveWorkspace {
    id: i32,
}

/// `j/monitors` straight from Hyprland's socket. The hyprland crate's `Monitors::get` fails
/// on Hyprland 0.57+, whose `specialWorkspace` has no `id` while none is open.
fn monitors() -> Result<Vec<Monitor>, Box<dyn std::error::Error>> {
    use std::io::{Read, Write};
    let sock = format!("{}/hypr/{}/.socket.sock", env::var("XDG_RUNTIME_DIR")?, env::var("HYPRLAND_INSTANCE_SIGNATURE")?);
    let mut stream = std::os::unix::net::UnixStream::connect(sock)?;
    stream.write_all(b"j/monitors")?;
    let mut out = String::new();
    stream.read_to_string(&mut out)?;
    Ok(serde_json::from_str(&out)?)
}

fn get_workspace_state(cache: &IconCache, urgent: &UrgentAddrs) -> WorkspaceState {
    let workspaces = match hyprland::data::Workspaces::get() {
        Ok(ws) => ws,
        Err(_) => return WorkspaceState {
            monitors: HashMap::new(),
            active_window: None,
        },
    };

    let clients = match hyprland::data::Clients::get() {
        Ok(cs) => cs,
        Err(_) => return WorkspaceState {
            monitors: HashMap::new(),
            active_window: None,
        },
    };

    let monitors = match monitors() {
        Ok(ms) => ms,
        Err(_) => return WorkspaceState {
            monitors: HashMap::new(),
            active_window: None,
        },
    };

    // Build monitor ID to name mapping and active workspace per monitor
    let monitor_map: HashMap<i128, String> = monitors
        .iter()
        .map(|m| (m.id, m.name.clone()))
        .collect();

    let active_workspace_per_monitor: HashMap<i128, i32> = monitors
        .iter()
        .map(|m| (m.id, m.active_workspace.id))
        .collect();

    let active_window = hyprland::data::Client::get_active();

    // Group workspaces by monitor
    let mut monitors_map: HashMap<String, Vec<WorkspaceInfo>> = HashMap::new();
    let urgent_set = urgent.borrow();

    for workspace in workspaces.iter() {
        let workspace_clients_iter = clients
            .iter()
            .filter(|c| c.workspace.id == workspace.id);

        let is_urgent = workspace_clients_iter
            .clone()
            .any(|c| urgent_set.contains(&c.address.to_string()));

        let workspace_clients: Vec<ToplevelInfo> = workspace_clients_iter
            .map(|c| {
                let app_id = if c.class.is_empty() {
                    None
                } else {
                    Some(c.class.clone())
                };
                let key = (c.class.clone(), c.initial_class.clone());
                let icon_name = if let Some(cached) = cache.borrow_mut().get(&key).cloned() {
                    cached
                } else {
                    let icon = get_icon_name(&c.class, &c.initial_class);
                    cache.borrow_mut().put(key, icon.clone());
                    icon
                };
                ToplevelInfo { app_id, icon_name }
            })
            .collect();

        let monitor_name = workspace.monitor_id
            .and_then(|id| monitor_map.get(&id))
            .cloned()
            .unwrap_or_else(|| "unknown".to_string());

        let is_active = workspace.monitor_id
            .and_then(|id| active_workspace_per_monitor.get(&id))
            .map(|active_id| *active_id == workspace.id)
            .unwrap_or(false);

        let workspace_info = WorkspaceInfo {
            id: workspace.id,
            name: workspace.name.clone(),
            active: is_active,
            urgent: is_urgent,
            toplevels: workspace_clients,
        };

        monitors_map.entry(monitor_name)
            .or_insert_with(Vec::new)
            .push(workspace_info);
    }

    // Convert to final structure and sort workspaces by ID
    let monitors_output: HashMap<String, MonitorInfo> = monitors_map
        .into_iter()
        .map(|(name, mut workspaces)| {
            workspaces.sort_by_key(|w| w.id);
            (name, MonitorInfo { workspaces })
        })
        .collect();

    let active_window_info = match active_window {
        Ok(Some(win)) => {
            let app_id = if win.class.is_empty() {
                None
            } else {
                Some(win.class.clone())
            };
            let key = (win.class.clone(), win.initial_class.clone());
            let icon_name = if let Some(cached) = cache.borrow_mut().get(&key).cloned() {
                cached
            } else {
                let icon = get_icon_name(&win.class, &win.initial_class);
                cache.borrow_mut().put(key, icon.clone());
                icon
            };
            Some(ActiveWindowInfo {
                title: win.title,
                app_id,
                icon_name,
            })
        }
        _ => None,
    };

    WorkspaceState {
        monitors: monitors_output,
        active_window: active_window_info,
    }
}

fn emit_workspace_state(cache: &IconCache, urgent: &UrgentAddrs) {
    let state = get_workspace_state(cache, urgent);
    match serde_json::to_string(&state) {
        Ok(json) => println!("{}", json),
        Err(e) => eprintln!("Error serializing workspace state: {}", e),
    }
}

fn main() {
    let args = Args::parse();
    let cache: IconCache = Rc::new(RefCell::new(LruCache::new(
        NonZeroUsize::new(128).unwrap(),
    )));
    let urgent: UrgentAddrs = Rc::new(RefCell::new(HashSet::new()));

    // Emit initial workspace state
    emit_workspace_state(&cache, &urgent);

    if args.monitor {
        // Set up event listener for continuous monitoring
        let mut event_listener = EventListener::new();

        let cache_clone = cache.clone();
        let urgent_clone = urgent.clone();
        event_listener.add_window_opened_handler(move |_| emit_workspace_state(&cache_clone, &urgent_clone));

        // Window closed: also drop its urgency flag (Hyprland won't emit a
        // clearing event for it).
        let cache_clone = cache.clone();
        let urgent_clone = urgent.clone();
        event_listener.add_window_closed_handler(move |addr| {
            urgent_clone.borrow_mut().remove(&addr.to_string());
            emit_workspace_state(&cache_clone, &urgent_clone);
        });

        let cache_clone = cache.clone();
        let urgent_clone = urgent.clone();
        event_listener.add_window_moved_handler(move |_| emit_workspace_state(&cache_clone, &urgent_clone));

        // Active window changed: Hyprland clears urgency when a window gains
        // focus, so drop our flag too.
        let cache_clone = cache.clone();
        let urgent_clone = urgent.clone();
        event_listener.add_active_window_changed_handler(move |win| {
            if let Some(w) = &win {
                urgent_clone.borrow_mut().remove(&w.address.to_string());
            }
            emit_workspace_state(&cache_clone, &urgent_clone);
        });

        let cache_clone = cache.clone();
        let urgent_clone = urgent.clone();
        event_listener.add_workspace_added_handler(move |_| emit_workspace_state(&cache_clone, &urgent_clone));

        let cache_clone = cache.clone();
        let urgent_clone = urgent.clone();
        event_listener.add_workspace_deleted_handler(move |_| emit_workspace_state(&cache_clone, &urgent_clone));

        let cache_clone = cache.clone();
        let urgent_clone = urgent.clone();
        event_listener.add_workspace_moved_handler(move |_| emit_workspace_state(&cache_clone, &urgent_clone));

        let cache_clone = cache.clone();
        let urgent_clone = urgent.clone();
        event_listener.add_workspace_renamed_handler(move |_| emit_workspace_state(&cache_clone, &urgent_clone));

        let cache_clone = cache.clone();
        let urgent_clone = urgent.clone();
        event_listener.add_active_monitor_changed_handler(move |_| emit_workspace_state(&cache_clone, &urgent_clone));

        // Urgency requested: track the address and re-emit. The Hyprland
        // socket2 `urgent>>` event has no inverse — clearing is driven by
        // window-closed and active-window-changed above.
        let cache_clone = cache.clone();
        let urgent_clone = urgent.clone();
        event_listener.add_urgent_state_changed_handler(move |addr| {
            urgent_clone.borrow_mut().insert(addr.to_string());
            emit_workspace_state(&cache_clone, &urgent_clone);
        });

        if let Err(e) = event_listener.start_listener() {
            eprintln!("Error starting event listener: {}", e);
            std::process::exit(1);
        }
    }
    // Otherwise just exit after emitting once
}
