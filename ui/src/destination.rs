//! Validation of destinations received by an installation worker or uninstaller.
use super::{Stack, pop, push, wide};
use std::ffi::c_void;
use std::io::ErrorKind;
use std::os::windows::fs::MetadataExt;
use std::path::{Component, Path, Prefix};
use windows_sys::Win32::{
    Foundation::HWND,
    Storage::FileSystem::{FILE_ATTRIBUTE_REPARSE_POINT, GetDriveTypeW},
    System::WindowsProgramming::DRIVE_FIXED,
};

pub(super) fn validate(
    path: &str,
    machine_parent: &str,
    registered: bool,
) -> Result<(), &'static str> {
    let directory = Path::new(path);
    let mut parts = directory.components();
    let (Some(Component::Prefix(prefix)), Some(Component::RootDir)) = (parts.next(), parts.next())
    else {
        return Err("Choose an absolute folder on a local fixed drive.");
    };
    if !matches!(prefix.kind(), Prefix::Disk(_))
        || unsafe { GetDriveTypeW(wide(&path[..3]).as_ptr()) } != DRIVE_FIXED
        || directory.parent().is_none()
    {
        return Err("Choose an absolute folder on a local fixed drive.");
    }
    if path.contains('/') || path[3..].split('\\').any(invalid_component) {
        return Err("Choose a folder with a valid Windows path and no trailing separator.");
    }
    if !machine_parent.is_empty()
        && !directory
            .parent()
            .and_then(Path::to_str)
            .is_some_and(|parent| parent.eq_ignore_ascii_case(machine_parent))
    {
        return Err("For all users, choose a folder directly inside Program Files.");
    }
    for ancestor in directory.ancestors() {
        match std::fs::symlink_metadata(ancestor) {
            Ok(info) => {
                if !info.is_dir() || info.file_attributes() & FILE_ATTRIBUTE_REPARSE_POINT != 0 {
                    return Err("The installation folder cannot use symbolic links or junctions.");
                }
                if !machine_parent.is_empty() && ancestor == directory && !registered {
                    return Err("For all users, choose a new folder inside Program Files.");
                }
            }
            Err(error) if error.kind() == ErrorKind::NotFound => {}
            Err(_) => return Err("Setup cannot verify the installation folder."),
        }
    }
    Ok(())
}

fn invalid_component(component: &str) -> bool {
    if component.is_empty()
        || component.ends_with(['.', ' '])
        || component
            .chars()
            .any(|c| c.is_control() || ":<>|?*\"".contains(c))
    {
        return true;
    }
    let device = component
        .split('.')
        .next()
        .unwrap_or("")
        .trim_end()
        .to_ascii_uppercase();
    matches!(
        device.as_str(),
        "CON" | "PRN" | "AUX" | "NUL" | "CONIN$" | "CONOUT$"
    ) || ["COM", "LPT"].iter().any(|prefix| {
        device.strip_prefix(prefix).is_some_and(|suffix| {
            matches!(
                suffix,
                "1" | "2"
                    | "3"
                    | "4"
                    | "5"
                    | "6"
                    | "7"
                    | "8"
                    | "9"
                    | "\u{b9}"
                    | "\u{b2}"
                    | "\u{b3}"
            )
        })
    })
}

/// Validate an install location. Returns an empty string or an error.
/// # Safety
/// Called only through the Unicode NSIS stack ABI.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ValidateDirectory(
    _: HWND,
    size: i32,
    _: *mut u16,
    stack: *mut *mut Stack,
    _: *mut c_void,
) {
    if size <= 0 {
        return;
    }
    let path = pop(stack, size as usize);
    let machine_parent = pop(stack, size as usize);
    let registered = !pop(stack, size as usize).is_empty();
    push(
        stack,
        size as usize,
        validate(&path, &machine_parent, registered)
            .err()
            .unwrap_or(""),
    );
}
