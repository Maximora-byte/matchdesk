use hbb_common::{bail, ResultType};
use std::{
    ffi::OsString,
    fs::{self, File, OpenOptions},
    io::{Error, ErrorKind, Read, Write},
    os::windows::{
        ffi::{OsStrExt, OsStringExt},
        fs::OpenOptionsExt,
        io::AsRawHandle,
    },
    path::{Path, PathBuf},
    ptr::null_mut,
    time::{SystemTime, UNIX_EPOCH},
};
use winapi::{
    shared::{minwindef::FALSE, winerror::ERROR_SUCCESS},
    um::{
        accctrl::SE_FILE_OBJECT,
        aclapi::GetSecurityInfo,
        combaseapi::CoTaskMemFree,
        fileapi::{
            GetDriveTypeW, GetFileInformationByHandle, SetFileInformationByHandle,
            BY_HANDLE_FILE_INFORMATION, FILE_DISPOSITION_INFO,
        },
        knownfolders::FOLDERID_ProgramData,
        minwinbase::FileDispositionInfo,
        processthreadsapi::{
            GetCurrentProcess, GetCurrentProcessId, GetProcessTimes, ProcessIdToSessionId,
        },
        securitybaseapi::{GetAce, GetSecurityDescriptorControl, IsWellKnownSid},
        shlobj::SHGetKnownFolderPath,
        winbase::{
            LocalFree, MoveFileExW, WTSGetActiveConsoleSessionId, DRIVE_FIXED,
            FILE_FLAG_BACKUP_SEMANTICS, FILE_FLAG_OPEN_REPARSE_POINT, MOVEFILE_REPLACE_EXISTING,
            MOVEFILE_WRITE_THROUGH,
        },
        winnt::{
            WinBuiltinAdministratorsSid, WinLocalSystemSid, ACCESS_ALLOWED_ACE,
            ACCESS_ALLOWED_ACE_TYPE, ACE_HEADER, DACL_SECURITY_INFORMATION, DELETE,
            FILE_ATTRIBUTE_DIRECTORY, FILE_ATTRIBUTE_REPARSE_POINT, FILE_READ_ATTRIBUTES,
            FILE_SHARE_DELETE, FILE_SHARE_READ, FILE_SHARE_WRITE, OWNER_SECURITY_INFORMATION, PSID,
            READ_CONTROL, SE_DACL_PROTECTED,
        },
    },
};

pub(super) const SNAPSHOT: &str = "rustdesk.state";
pub(super) const TRANSITION: &str = "rustdesk.private.state";
const DIRECTORY: &str = "MatchDeskDisplayRecovery";
const OWNER: &str = "console.owner";
const SERVER_CAPABILITY: &str = "console.host";
const SUNSHINE_SNAPSHOT: &str = "sunshine.state";
const LOCK: &str = "console.lock";
const RECORD: &[u8] = b"matchdesk-display-owner-v1\nrustdesk\n";

fn verify_rustdesk_owner(owner: impl Read) -> ResultType<()> {
    let mut record = Vec::new();
    owner
        .take(RECORD.len() as u64 + 1)
        .read_to_end(&mut record)?;
    if record != RECORD {
        bail!("Another or unknown console display owner has pending recovery");
    }
    Ok(())
}

fn wide(path: &Path) -> Vec<u16> {
    path.as_os_str().encode_wide().chain([0]).collect()
}

fn system_on_console() -> bool {
    let console = unsafe { WTSGetActiveConsoleSessionId() };
    let mut session = 0;
    console != u32::MAX
        && crate::platform::windows::is_root()
        && unsafe { ProcessIdToSessionId(GetCurrentProcessId(), &mut session) } != FALSE
        && session == console
}

fn program_data() -> ResultType<PathBuf> {
    let mut directory = null_mut();
    let status =
        unsafe { SHGetKnownFolderPath(&FOLDERID_ProgramData, 0, null_mut(), &mut directory) };
    if status < 0 || directory.is_null() {
        bail!("Cannot resolve the local Windows display recovery directory ({status:#x})");
    }
    let len = (0..)
        .take_while(|index| unsafe { *directory.add(*index) } != 0)
        .count();
    let path = PathBuf::from(OsString::from_wide(unsafe {
        std::slice::from_raw_parts(directory, len)
    }));
    unsafe { CoTaskMemFree(directory.cast()) };
    let Some(root) = path.parent().filter(|root| root.parent().is_none()) else {
        bail!("Managed display recovery requires a root-level ProgramData directory");
    };
    let directory = OpenOptions::new()
        .read(true)
        .custom_flags(FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT)
        .open(&path)?;
    let info = file_info(&directory)?;
    if unsafe { GetDriveTypeW(wide(root).as_ptr()) } != DRIVE_FIXED
        || info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY == 0
        || info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT != 0
    {
        bail!("Managed display recovery requires a fixed local ProgramData directory");
    }
    Ok(path)
}

fn file_info(file: &File) -> ResultType<BY_HANDLE_FILE_INFORMATION> {
    let mut info = unsafe { std::mem::zeroed() };
    if unsafe { GetFileInformationByHandle(file.as_raw_handle().cast(), &mut info) } == FALSE {
        return Err(Error::last_os_error().into());
    }
    Ok(info)
}

fn trusted_sid(sid: PSID) -> bool {
    !sid.is_null()
        && unsafe {
            IsWellKnownSid(sid, WinLocalSystemSid) != FALSE
                || IsWellKnownSid(sid, WinBuiltinAdministratorsSid) != FALSE
        }
}

fn trusted_acl(file: &File, require_protected: bool) -> ResultType<()> {
    let mut owner = null_mut();
    let mut dacl = null_mut();
    let mut descriptor = null_mut();
    let status = unsafe {
        GetSecurityInfo(
            file.as_raw_handle().cast(),
            SE_FILE_OBJECT,
            OWNER_SECURITY_INFORMATION | DACL_SECURITY_INFORMATION,
            &mut owner,
            null_mut(),
            &mut dacl,
            null_mut(),
            &mut descriptor,
        )
    };
    let secure = if status == ERROR_SUCCESS
        && trusted_sid(owner)
        && !dacl.is_null()
        && !descriptor.is_null()
    {
        let mut control = 0;
        let mut revision = 0;
        (unsafe { GetSecurityDescriptorControl(descriptor, &mut control, &mut revision) } != FALSE)
            && (!require_protected || control & SE_DACL_PROTECTED != 0)
            && unsafe { (*dacl).AceCount } > 0
            && (0..unsafe { (*dacl).AceCount }).all(|index| {
                let mut raw = null_mut();
                unsafe {
                    GetAce(dacl, u32::from(index), &mut raw) != FALSE
                        && !raw.is_null()
                        && (*raw.cast::<ACE_HEADER>()).AceType == ACCESS_ALLOWED_ACE_TYPE
                        && trusted_sid(
                            std::ptr::addr_of_mut!((*raw.cast::<ACCESS_ALLOWED_ACE>()).SidStart)
                                .cast(),
                        )
                }
            })
    } else {
        false
    };
    if !descriptor.is_null() {
        unsafe { LocalFree(descriptor.cast()) };
    }
    if !secure {
        bail!("The Windows display recovery scope or file has an untrusted ACL");
    }
    Ok(())
}

fn check_state_file(file: &File) -> ResultType<()> {
    let info = file_info(file)?;
    if info.nNumberOfLinks != 1
        || info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT) != 0
    {
        bail!("The Windows display recovery record is not a regular single-link file");
    }
    trusted_acl(file, false)
}

fn open_state(path: &Path) -> ResultType<Option<File>> {
    let file = match OpenOptions::new()
        .access_mode(READ_CONTROL | FILE_READ_ATTRIBUTES | winapi::um::winnt::GENERIC_READ)
        .share_mode(FILE_SHARE_READ)
        .custom_flags(FILE_FLAG_OPEN_REPARSE_POINT)
        .open(path)
    {
        Ok(file) => file,
        Err(error) if error.kind() == ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(error.into()),
    };
    check_state_file(&file)?;
    Ok(Some(file))
}

fn open_lock(directory: &Path) -> std::io::Result<File> {
    OpenOptions::new()
        .read(true)
        .write(true)
        .create(true)
        .share_mode(0)
        .custom_flags(FILE_FLAG_OPEN_REPARSE_POINT)
        .open(directory.join(LOCK))
}

fn write_rustdesk_owner(directory: &Path) -> ResultType<()> {
    write_atomic(directory, OWNER, RECORD, MOVEFILE_WRITE_THROUGH)
}

fn write_atomic(directory: &Path, name: &str, bytes: &[u8], flags: u32) -> ResultType<()> {
    let stamp = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos();
    let temporary = directory.join(format!(
        "{name}.rustdesk-{}-{stamp}.tmp",
        std::process::id()
    ));
    let destination = directory.join(name);
    let mut file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&temporary)?;
    file.write_all(bytes)?;
    file.sync_all()?;
    drop(file);
    if unsafe {
        MoveFileExW(
            wide(&temporary).as_ptr(),
            wide(&destination).as_ptr(),
            flags,
        )
    } == FALSE
    {
        let error = Error::last_os_error();
        fs::remove_file(&temporary)?;
        return Err(error.into());
    }
    Ok(())
}

fn verified_console_scope() -> ResultType<Option<PathBuf>> {
    let directory = program_data()?.join(DIRECTORY);
    let scope = match OpenOptions::new()
        .access_mode(READ_CONTROL | FILE_READ_ATTRIBUTES)
        .share_mode(FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE)
        .custom_flags(FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT)
        .open(&directory)
    {
        Ok(file) => file,
        Err(error) if error.kind() == ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(error.into()),
    };
    if !system_on_console() {
        bail!(
            "Managed privacy display requires LocalSystem in the active physical console session"
        );
    }
    let info = file_info(&scope)?;
    if info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY == 0
        || info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT != 0
    {
        bail!("The managed display recovery scope is not a regular directory");
    }
    trusted_acl(&scope, true)?;
    Ok(Some(directory))
}

fn host_record(pid: u32, creation: u64) -> Vec<u8> {
    format!("matchdesk-display-owner-v1-host\n{pid}\n{creation}\n").into_bytes()
}

fn current_process_record() -> ResultType<Vec<u8>> {
    let mut creation = unsafe { std::mem::zeroed() };
    let mut exit = unsafe { std::mem::zeroed() };
    let mut kernel = unsafe { std::mem::zeroed() };
    let mut user = unsafe { std::mem::zeroed() };
    if unsafe {
        GetProcessTimes(
            GetCurrentProcess(),
            &mut creation,
            &mut exit,
            &mut kernel,
            &mut user,
        )
    } == FALSE
    {
        return Err(Error::last_os_error().into());
    }
    let ticks = (u64::from(creation.dwHighDateTime) << 32) | u64::from(creation.dwLowDateTime);
    Ok(host_record(std::process::id(), ticks))
}

pub(crate) struct LiveDisplayHost {
    path: PathBuf,
    record: Vec<u8>,
}

pub(crate) fn publish_live_display_host() -> ResultType<Option<LiveDisplayHost>> {
    let Some(directory) = verified_console_scope()? else {
        return Ok(None);
    };
    let path = directory.join(SERVER_CAPABILITY);
    open_state(&path)?;
    let record = current_process_record()?;
    write_atomic(
        &directory,
        SERVER_CAPABILITY,
        &record,
        MOVEFILE_WRITE_THROUGH | MOVEFILE_REPLACE_EXISTING,
    )?;
    Ok(Some(LiveDisplayHost { path, record }))
}

fn open_capability_for_cleanup(path: &Path) -> std::io::Result<File> {
    OpenOptions::new()
        .access_mode(READ_CONTROL | FILE_READ_ATTRIBUTES | DELETE | winapi::um::winnt::GENERIC_READ)
        .share_mode(FILE_SHARE_READ)
        .custom_flags(FILE_FLAG_OPEN_REPARSE_POINT)
        .open(path)
}

fn remove_matching_capability(file: &File, expected: &[u8]) -> ResultType<()> {
    let mut actual = Vec::new();
    file.take(expected.len() as u64 + 1)
        .read_to_end(&mut actual)?;
    if actual == expected {
        // Mark the verified open object for removal. Removing by path here
        // could race a new server publishing its own capability.
        let mut disposition = FILE_DISPOSITION_INFO { DeleteFile: 1 };
        if unsafe {
            SetFileInformationByHandle(
                file.as_raw_handle().cast(),
                FileDispositionInfo,
                std::ptr::addr_of_mut!(disposition).cast(),
                std::mem::size_of::<FILE_DISPOSITION_INFO>() as u32,
            )
        } == FALSE
        {
            return Err(Error::last_os_error().into());
        }
    }
    Ok(())
}

impl Drop for LiveDisplayHost {
    fn drop(&mut self) {
        if let Ok(file) = open_capability_for_cleanup(&self.path) {
            if check_state_file(&file).is_ok() {
                let _ = remove_matching_capability(&file, &self.record);
            }
        }
    }
}

pub(crate) struct DisplayLease {
    directory: PathBuf,
    _lock: File,
    owned: bool,
}

pub(crate) fn resolution_restore_matches<T: PartialEq>(
    expected: Option<&T>,
    current: Option<&T>,
    changed: (i32, i32),
    actual: (i32, i32),
) -> bool {
    expected.is_some() && expected == current && changed == actual
}

pub(crate) fn restore_managed_resolution<T: PartialEq>(
    expected: Option<&T>,
    changed: (i32, i32),
    read: impl FnOnce() -> ResultType<(T, (i32, i32))>,
    restore: impl FnOnce() -> ResultType<()>,
) -> ResultType<()> {
    if expected.is_none() {
        return Ok(());
    }
    let (current, actual) = read()?;
    if resolution_restore_matches(expected, Some(&current), changed, actual) {
        restore()?;
    }
    Ok(())
}

pub(crate) fn acquire_display_write() -> ResultType<Option<DisplayLease>> {
    let lease = DisplayLease::open_if_provisioned().map_err(|error| {
        hbb_common::anyhow::anyhow!("Windows display change unavailable: {error}")
    })?;
    if lease.as_ref().is_some_and(DisplayLease::has_record) {
        bail!("Windows display recovery is pending");
    }
    Ok(lease)
}

impl DisplayLease {
    pub(super) fn open_if_provisioned() -> ResultType<Option<Self>> {
        let Some(directory) = verified_console_scope()? else {
            return Ok(None);
        };
        let lock = open_lock(&directory)?;
        check_state_file(&lock)?;
        let owner = open_state(&directory.join(OWNER))?;
        if open_state(&directory.join(SUNSHINE_SNAPSHOT))?.is_some() {
            bail!("Sunshine has pending display recovery");
        }
        let owned = if let Some(owner) = owner {
            verify_rustdesk_owner(owner)?;
            true
        } else {
            if open_state(&directory.join(SNAPSHOT))?.is_some()
                || open_state(&directory.join(TRANSITION))?.is_some()
            {
                bail!("Unowned RustDesk display recovery state is present");
            }
            false
        };
        Ok(Some(Self {
            directory,
            _lock: lock,
            owned,
        }))
    }

    pub(super) fn verify_console(&self) -> ResultType<()> {
        if !system_on_console() {
            bail!("The physical console session changed during display recovery");
        }
        Ok(())
    }

    pub(super) fn has_record(&self) -> bool {
        self.owned
    }

    pub(super) fn state_path(&self, name: &str) -> ResultType<PathBuf> {
        let path = self.directory.join(name);
        open_state(&path)?;
        Ok(path)
    }

    pub(super) fn claim(&mut self) -> ResultType<()> {
        self.verify_console()?;
        if self.owned {
            bail!("RustDesk display recovery is already pending");
        }
        write_rustdesk_owner(&self.directory)?;
        self.owned = true;
        Ok(())
    }

    pub(super) fn clear_after_restore(&mut self) -> ResultType<()> {
        if self.owned {
            if open_state(&self.directory.join(SNAPSHOT))?.is_some()
                || open_state(&self.directory.join(TRANSITION))?.is_some()
            {
                bail!("RustDesk display recovery is still pending");
            }
            fs::remove_file(&self.directory.join(OWNER))?;
            self.owned = false;
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::{open_lock, verify_rustdesk_owner, write_rustdesk_owner, LOCK, OWNER, RECORD};
    use std::{
        fs, process,
        time::{SystemTime, UNIX_EPOCH},
    };

    #[test]
    fn transient_query_and_apply_errors_survive_until_a_safe_restore() {
        use hbb_common::anyhow::anyhow;
        let mut writes = 0;
        for attempt in 0..3 {
            let result = super::restore_managed_resolution(
                Some(&42),
                (1280, 720),
                || match attempt {
                    0 => Err(anyhow!("display topology is changing")),
                    _ => Ok((42, (1280, 720))),
                },
                || {
                    writes += 1;
                    if attempt == 1 {
                        Err(anyhow!("driver is busy"))
                    } else {
                        Ok(())
                    }
                },
            );
            assert_eq!(result.is_err(), attempt < 2);
        }
        assert_eq!(writes, 2);
        super::restore_managed_resolution(
            Some(&42),
            (1280, 720),
            || Ok((43, (1280, 720))),
            || panic!("replacement monitor must stay unchanged"),
        )
        .unwrap();
    }

    #[test]
    fn deferred_restore_requires_the_same_monitor_and_remote_set_resolution() {
        let allowed = |current, size| {
            super::resolution_restore_matches(Some(&"original-monitor"), current, (1280, 720), size)
        };
        assert!(allowed(Some(&"original-monitor"), (1280, 720)));
        assert!(!allowed(Some(&"different-monitor"), (1280, 720)));
        assert!(!allowed(Some(&"original-monitor"), (1920, 1080)));
        assert!(!allowed(None, (1280, 720)));
    }

    #[test]
    fn capability_record_matches_the_live_host_contract() {
        assert_eq!(
            super::host_record(42, 133_840_123_456_789_000),
            b"matchdesk-display-owner-v1-host\n42\n133840123456789000\n"
        );
    }

    #[test]
    fn stale_host_cleanup_preserves_a_replacement_record() {
        use super::{host_record, open_capability_for_cleanup, remove_matching_capability};

        let stamp = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let directory = std::env::temp_dir().join(format!(
            "matchdesk-live-host-test-{}-{stamp}",
            process::id()
        ));
        fs::create_dir(&directory).unwrap();
        let path = directory.join("console.host");
        let older = host_record(42, 133_840_123_456_789_000);
        let current = host_record(42, 133_840_123_456_789_100);
        fs::write(&path, &current).unwrap();
        let file = open_capability_for_cleanup(&path).unwrap();
        remove_matching_capability(&file, &older).unwrap();
        drop(file);
        assert_eq!(fs::read(&path).unwrap(), current);
        let file = open_capability_for_cleanup(&path).unwrap();
        remove_matching_capability(&file, &current).unwrap();
        drop(file);
        assert!(!path.try_exists().unwrap());
        fs::remove_dir(directory).unwrap();
    }

    #[test]
    fn an_open_console_lock_excludes_another_handle() {
        let stamp = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let directory = std::env::temp_dir().join(format!(
            "matchdesk-display-owner-test-{}-{stamp}",
            process::id()
        ));
        fs::create_dir(&directory).unwrap();
        let first = open_lock(&directory).unwrap();
        assert_eq!(open_lock(&directory).unwrap_err().raw_os_error(), Some(32));
        drop(first);
        drop(open_lock(&directory).unwrap());
        fs::remove_file(directory.join(LOCK)).unwrap();
        fs::remove_dir(directory).unwrap();
    }

    #[test]
    fn shared_owner_record_uses_the_exact_rustdesk_format() {
        assert!(verify_rustdesk_owner(&b"matchdesk-display-owner-v1\nrustdesk\n"[..]).is_ok());
        assert!(verify_rustdesk_owner(&b"matchdesk-display-owner-v1\nsunshine\n"[..]).is_err());
        assert!(verify_rustdesk_owner(&b"matchdesk-display-owner-v1\nrustdesk\r\n"[..]).is_err());
        assert!(verify_rustdesk_owner(&b"matchdesk-display-owner-v1\nrustdesk\n\n"[..]).is_err());
    }

    #[test]
    #[ignore = "requires the Sunshine Windows display owner fixture"]
    fn sunshine_and_rustdesk_contend_for_the_same_lock_and_reject_foreign_owners() {
        use std::{
            io::{BufRead, BufReader, Write},
            process::Stdio,
        };

        let fixture = std::env::var_os("MATCHDESK_SUNSHINE_OWNER_TEST_EXE")
            .expect("Set MATCHDESK_SUNSHINE_OWNER_TEST_EXE to the Sunshine owner test executable");
        let stamp = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let directory = std::env::temp_dir().join(format!(
            "matchdesk-display-interop-{}-{stamp}",
            process::id()
        ));
        fs::create_dir(&directory).unwrap();
        let claim = || {
            process::Command::new(&fixture)
                .arg("--claim")
                .arg(&directory)
                .status()
                .unwrap()
                .code()
        };

        let held = open_lock(&directory).unwrap();
        assert_eq!(claim(), Some(1));
        drop(held);

        let mut sunshine = process::Command::new(&fixture)
            .arg("--hold")
            .arg(&directory)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()
            .unwrap();
        let mut ready = String::new();
        BufReader::new(sunshine.stdout.take().unwrap())
            .read_line(&mut ready)
            .unwrap();
        assert_eq!(ready.trim(), "HELD");
        assert_eq!(open_lock(&directory).unwrap_err().raw_os_error(), Some(32));
        sunshine.stdin.take().unwrap().write_all(b"\n").unwrap();
        assert!(sunshine.wait().unwrap().success());

        let owner = directory.join(OWNER);
        let held = open_lock(&directory).unwrap();
        assert!(verify_rustdesk_owner(fs::File::open(&owner).unwrap()).is_err());
        assert_eq!(
            fs::read(&owner).unwrap(),
            b"matchdesk-display-owner-v1\nsunshine\n"
        );
        fs::remove_file(&owner).unwrap();
        write_rustdesk_owner(&directory).unwrap();
        drop(held);

        assert_eq!(claim(), Some(1));
        assert_eq!(fs::read(&owner).unwrap(), RECORD);
        fs::remove_file(owner).unwrap();
        fs::remove_file(directory.join(LOCK)).unwrap();
        fs::remove_dir(directory).unwrap();
    }
}
