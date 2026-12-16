//! Keeping the server's life tied to the app's: a pid file in the server's data folder (so a server left behind by
//! a hard-killed app is stopped at the next start, and only if it still is our server binary), the process's path,
//! a synchronous stop for the quit paths, and on Windows a Job Object that kills the server with the app.

use std::{
    path::{Path, PathBuf},
    time::{Duration, Instant},
};

pub const PID_FILE: &str = "server.pid";

/// What the pid file records: the server's pid and the folder its binaries live in (a process whose path is not
/// under it is not ours, and is never touched).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PidRecord {
    pub pid: u32,
    pub root: PathBuf,
}

/// The folder an installed server's launcher belongs to: `<root>/bin/yorin-server` -> `<root>`.
pub fn root_of(exe: &Path) -> PathBuf {
    exe.parent()
        .and_then(Path::parent)
        .map(Path::to_path_buf)
        .unwrap_or_else(|| exe.to_path_buf())
}

pub fn write_pid_file(data_dir: &Path, rec: &PidRecord) -> std::io::Result<()> {
    std::fs::create_dir_all(data_dir)?;
    std::fs::write(
        data_dir.join(PID_FILE),
        format!("{}\n{}\n", rec.pid, rec.root.display()),
    )
}

pub fn read_pid_file(data_dir: &Path) -> Option<PidRecord> {
    let text = std::fs::read_to_string(data_dir.join(PID_FILE)).ok()?;
    let mut lines = text.lines();
    let pid = lines.next()?.trim().parse().ok()?;
    let root = PathBuf::from(lines.next()?.trim());
    (pid > 1 && !root.as_os_str().is_empty()).then_some(PidRecord { pid, root })
}

/// Removes the pid file, but only when it still names `pid` (a newer start may have written its own).
pub fn remove_pid_file(data_dir: &Path, pid: u32) {
    if read_pid_file(data_dir).is_some_and(|r| r.pid == pid) {
        let _ = std::fs::remove_file(data_dir.join(PID_FILE));
    }
}

fn is_under(path: &Path, root: &Path) -> bool {
    #[cfg(windows)]
    {
        let p = path.to_string_lossy().to_lowercase();
        let r = root.to_string_lossy().to_lowercase();
        Path::new(&p).starts_with(Path::new(&r))
    }
    #[cfg(not(windows))]
    {
        path.starts_with(root)
    }
}

/// The path of the running process's executable, or `None` when it isn't running (or can't be asked).
#[cfg(target_os = "macos")]
pub fn process_path(pid: u32) -> Option<PathBuf> {
    use std::os::unix::ffi::OsStringExt;
    let mut buf = vec![0u8; 4096];
    // SAFETY: the buffer is valid for `len` bytes; proc_pidpath writes at most that many.
    let n = unsafe { libc::proc_pidpath(pid as libc::c_int, buf.as_mut_ptr().cast(), buf.len() as u32) };
    if n <= 0 {
        return None;
    }
    buf.truncate(n as usize);
    Some(PathBuf::from(std::ffi::OsString::from_vec(buf)))
}

#[cfg(all(unix, not(target_os = "macos")))]
pub fn process_path(pid: u32) -> Option<PathBuf> {
    std::fs::read_link(format!("/proc/{pid}/exe")).ok()
}

#[cfg(windows)]
pub fn process_path(pid: u32) -> Option<PathBuf> {
    use std::os::windows::ffi::OsStringExt;
    use windows_sys::Win32::{
        Foundation::CloseHandle,
        System::Threading::{OpenProcess, QueryFullProcessImageNameW, PROCESS_QUERY_LIMITED_INFORMATION},
    };
    // SAFETY: plain Win32 calls; the handle is closed, the buffer length is passed in and read back.
    unsafe {
        let h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid);
        if h.is_null() {
            return None;
        }
        let mut buf = vec![0u16; 4096];
        let mut len = buf.len() as u32;
        let ok = QueryFullProcessImageNameW(h, 0, buf.as_mut_ptr(), &mut len);
        CloseHandle(h);
        (ok != 0).then(|| PathBuf::from(std::ffi::OsString::from_wide(&buf[..len as usize])))
    }
}

/// Whether the pid is a live process. A zombie (exited, not yet reaped) counts as gone where it can be told.
pub fn alive(pid: u32) -> bool {
    #[cfg(unix)]
    {
        // SAFETY: signal 0 only checks that the process exists.
        if unsafe { libc::kill(pid as libc::pid_t, 0) } != 0 {
            return false;
        }
        !is_zombie(pid)
    }
    #[cfg(windows)]
    {
        process_path(pid).is_some()
    }
}

#[cfg(target_os = "linux")]
fn is_zombie(pid: u32) -> bool {
    std::fs::read_to_string(format!("/proc/{pid}/stat"))
        .ok()
        .and_then(|s| s.rsplit(')').next().map(|rest| rest.trim_start().starts_with('Z')))
        .unwrap_or(false)
}

#[cfg(all(unix, not(target_os = "linux")))]
fn is_zombie(pid: u32) -> bool {
    // A zombie has no path any more.
    process_path(pid).is_none()
}

/// Asks the process to stop (and on Windows its children too).
pub fn terminate(pid: u32) {
    #[cfg(unix)]
    // SAFETY: `kill` with SIGTERM has no memory-safety requirements.
    unsafe {
        libc::kill(pid as libc::pid_t, libc::SIGTERM);
    }
    #[cfg(windows)]
    taskkill(pid);
}

/// Kills the process without asking.
pub fn kill(pid: u32) {
    #[cfg(unix)]
    // SAFETY: as above.
    unsafe {
        libc::kill(pid as libc::pid_t, libc::SIGKILL);
    }
    #[cfg(windows)]
    taskkill(pid);
}

#[cfg(windows)]
fn taskkill(pid: u32) {
    use std::os::windows::process::CommandExt;
    let _ = std::process::Command::new("taskkill")
        .args(["/PID", &pid.to_string(), "/T", "/F"])
        .creation_flags(0x0800_0000)
        .status();
}

/// SIGTERM, wait up to `grace` for the process to go, then kill it; returns once it is gone (or a second after
/// the kill). Blocks the thread: it is for the quit paths, where nothing else can wait.
pub fn stop_blocking(pid: u32, grace: Duration) -> bool {
    if !alive(pid) {
        return true;
    }
    terminate(pid);
    if wait_gone(pid, grace) {
        return true;
    }
    kill(pid);
    wait_gone(pid, Duration::from_secs(2))
}

fn wait_gone(pid: u32, within: Duration) -> bool {
    let end = Instant::now() + within;
    loop {
        if !alive(pid) {
            return true;
        }
        if Instant::now() >= end {
            return false;
        }
        std::thread::sleep(Duration::from_millis(25));
    }
}

/// What `reap_stale` did, for the log.
#[derive(Debug, PartialEq, Eq)]
pub enum Reaped {
    /// No pid file, or the process is gone.
    Nothing,
    /// The pid is alive but is not our server (or can't be told): left alone.
    NotOurs(u32),
    /// A leftover server was stopped.
    Stopped(u32),
    /// A leftover server wouldn't stop.
    Stuck(u32),
}

/// A server left behind by an app that was killed: when the pid file names a live process whose executable is
/// under the recorded server folder, it is stopped. Anything else is never touched.
pub async fn reap_stale(data_dir: &Path, grace: Duration) -> Reaped {
    let Some(rec) = read_pid_file(data_dir) else {
        return Reaped::Nothing;
    };
    let dir = data_dir.to_path_buf();
    tokio::task::spawn_blocking(move || {
        if !alive(rec.pid) {
            let _ = std::fs::remove_file(dir.join(PID_FILE));
            return Reaped::Nothing;
        }
        match process_path(rec.pid) {
            Some(p) if is_under(&p, &rec.root) => {
                let gone = stop_blocking(rec.pid, grace);
                if gone {
                    let _ = std::fs::remove_file(dir.join(PID_FILE));
                    Reaped::Stopped(rec.pid)
                } else {
                    Reaped::Stuck(rec.pid)
                }
            }
            _ => {
                // The pid was reused by something else: the file is stale, the process is not ours.
                let _ = std::fs::remove_file(dir.join(PID_FILE));
                Reaped::NotOurs(rec.pid)
            }
        }
    })
    .await
    .unwrap_or(Reaped::Nothing)
}

/// Windows: a Job Object with KILL_ON_JOB_CLOSE that holds the server, so it dies with the app even when the app
/// is killed (the OS closes the job's last handle when the process ends).
#[cfg(windows)]
pub mod job {
    use std::sync::OnceLock;

    use windows_sys::Win32::{
        Foundation::HANDLE,
        System::JobObjects::{
            AssignProcessToJobObject, CreateJobObjectW, JobObjectExtendedLimitInformation, SetInformationJobObject,
            JOBOBJECT_EXTENDED_LIMIT_INFORMATION, JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE,
        },
    };

    struct Job(HANDLE);
    // SAFETY: a job handle is just an id the kernel resolves; it is never freed (it lives as long as the app).
    unsafe impl Send for Job {}
    unsafe impl Sync for Job {}

    static JOB: OnceLock<Option<Job>> = OnceLock::new();

    fn job() -> Option<&'static Job> {
        JOB.get_or_init(|| {
            // SAFETY: plain Win32 calls with a zeroed, correctly sized info struct.
            unsafe {
                let h = CreateJobObjectW(std::ptr::null(), std::ptr::null());
                if h.is_null() {
                    return None;
                }
                let mut info: JOBOBJECT_EXTENDED_LIMIT_INFORMATION = std::mem::zeroed();
                info.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
                let ok = SetInformationJobObject(
                    h,
                    JobObjectExtendedLimitInformation,
                    (&info as *const JOBOBJECT_EXTENDED_LIMIT_INFORMATION).cast(),
                    std::mem::size_of::<JOBOBJECT_EXTENDED_LIMIT_INFORMATION>() as u32,
                );
                (ok != 0).then_some(Job(h))
            }
        })
        .as_ref()
    }

    /// Puts the process in the job. `false` when that failed (the pid file and the server's own parent watch remain).
    pub fn assign(process: HANDLE) -> bool {
        let Some(job) = job() else { return false };
        // SAFETY: both handles are valid for the call.
        unsafe { AssignProcessToJobObject(job.0, process) != 0 }
    }
}
