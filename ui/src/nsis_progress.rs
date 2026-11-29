//! Read the stock NSIS progress page without showing a second Setup window.
use super::*;

const NSIS_PROGRESS: i32 = 1004;
const NSIS_STATUS: i32 = 1006;

struct ProgressPage {
    frontend: HWND,
    bar: HWND,
    status: HWND,
    last_report: Option<(usize, String)>,
}

thread_local! {
    static PAGE: RefCell<Option<ProgressPage>> = const { RefCell::new(None) };
}

unsafe extern "system" fn keep_hidden(
    window: HWND,
    message: u32,
    wparam: WPARAM,
    lparam: LPARAM,
    id: usize,
    _: usize,
) -> LRESULT {
    if message == WM_WINDOWPOSCHANGING {
        let position = &mut *(lparam as *mut WINDOWPOS);
        position.flags &= !SWP_SHOWWINDOW;
    } else if message == WM_NCDESTROY {
        RemoveWindowSubclass(window, Some(keep_hidden), id);
        PAGE.with(|page| page.replace(None));
    }
    DefSubclassProc(window, message, wparam, lparam)
}

unsafe extern "system" fn sample_progress(_: HWND, _: u32, _: usize, _: u32) {
    let report = PAGE.with(|page| {
        let mut page = page.borrow_mut();
        let page = page.as_mut()?;
        let mut range = PBRANGE { iLow: 0, iHigh: 0 };
        SendMessageW(
            page.bar,
            PBM_GETRANGE,
            0,
            (&mut range as *mut PBRANGE) as LPARAM,
        );
        let position = SendMessageW(page.bar, PBM_GETPOS, 0, 0) as i32;
        let width = i64::from(range.iHigh) - i64::from(range.iLow);
        if width <= 0 {
            return None;
        }
        let percent =
            ((i64::from(position) - i64::from(range.iLow)) * 100 / width).clamp(0, 100) as usize;
        let mut text = [0u16; 1024];
        let count = GetWindowTextW(page.status, text.as_mut_ptr(), text.len() as i32);
        let status = String::from_utf16_lossy(&text[..count.max(0) as usize]);
        let update = (percent, status);
        if page.last_report.as_ref() == Some(&update) {
            return None;
        }
        page.last_report = Some(update.clone());
        Some((page.frontend, update))
    });
    if let Some((frontend, (percent, status))) = report {
        engine::report_to_frontend(frontend, percent, &status);
    }
}

/// # Safety
/// Called by NSIS using its Unicode stack ABI on the worker's GUI thread.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn WatchWorkerProgress(
    parent: HWND,
    size: i32,
    _: *mut u16,
    stack: *mut *mut Stack,
    _: *mut c_void,
) {
    if size <= 0 {
        return;
    }
    let phase = pop(stack, size as usize);
    let frontend = pop(stack, size as usize).parse::<usize>().unwrap_or(0) as HWND;
    let error = match phase.as_str() {
        "hide" if SetWindowSubclass(parent, Some(keep_hidden), 1, 0) != 0 => "",
        "hide" => "Unable to keep the NSIS worker window hidden.",
        "observe" => {
            let page = FindWindowExW(parent, null_mut(), windows_sys::w!("#32770"), null());
            let bar = GetDlgItem(page, NSIS_PROGRESS);
            let status = GetDlgItem(page, NSIS_STATUS);
            if bar.is_null() || status.is_null() {
                "Unable to locate the NSIS progress controls."
            } else if SetTimer(page, 1, 60, Some(sample_progress)) == 0 {
                "Unable to observe the NSIS progress controls."
            } else {
                PAGE.with(|page| {
                    page.replace(Some(ProgressPage {
                        frontend,
                        bar,
                        status,
                        last_report: None,
                    }));
                });
                ""
            }
        }
        _ => "Invalid NSIS progress observation phase.",
    };
    push(stack, size as usize, error);
}
