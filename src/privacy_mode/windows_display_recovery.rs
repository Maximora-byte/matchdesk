use super::windows_display_owner::{DisplayLease, SNAPSHOT, TRANSITION};
use hbb_common::{bail, config::Config, ResultType};
use serde_derive::{Deserialize, Serialize};
use std::{
    fs::{self, File, OpenOptions},
    io::{Error, ErrorKind, Read, Write},
    mem::{size_of, zeroed},
    path::{Path, PathBuf},
    ptr::null_mut,
};
use winapi::{
    shared::{
        minwindef::TRUE,
        ntdef::LUID,
        windef::{POINTL, RECTL},
        winerror::{ERROR_INSUFFICIENT_BUFFER, ERROR_SUCCESS},
    },
    um::wingdi::*,
};

const SNAPSHOT_NAME: &str = "privacy-display-layout-v1.json";
const TARGET_NAME: &str = "privacy-display-private-output-v1.json";
const LIMIT: usize = 1024 * 1024;

#[link(name = "user32")]
extern "system" {
    fn GetDisplayConfigBufferSizes(flags: u32, paths: *mut u32, modes: *mut u32) -> i32;
    fn QueryDisplayConfig(
        flags: u32,
        paths: *mut u32,
        path_info: *mut DISPLAYCONFIG_PATH_INFO,
        modes: *mut u32,
        mode_info: *mut DISPLAYCONFIG_MODE_INFO,
        topology: *mut DISPLAYCONFIG_TOPOLOGY_ID,
    ) -> i32;
    fn SetDisplayConfig(
        paths: u32,
        path_info: *const DISPLAYCONFIG_PATH_INFO,
        modes: u32,
        mode_info: *const DISPLAYCONFIG_MODE_INFO,
        flags: u32,
    ) -> i32;
    fn DisplayConfigGetDeviceInfo(header: *mut DISPLAYCONFIG_DEVICE_INFO_HEADER) -> i32;
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
struct Endpoint {
    low: u32,
    high: i32,
    id: u32,
}

impl Endpoint {
    fn new(adapter: LUID, id: u32) -> Self {
        Self {
            low: adapter.LowPart,
            high: adapter.HighPart,
            id,
        }
    }

    fn adapter(self) -> LUID {
        LUID {
            LowPart: self.low,
            HighPart: self.high,
        }
    }
}

#[derive(Debug, PartialEq, Eq, Serialize, Deserialize)]
struct Monitor {
    endpoint: Endpoint,
    device_path: String,
}

#[derive(Debug, PartialEq, Eq, Serialize, Deserialize)]
struct Output {
    source: Endpoint,
    target: Monitor,
}

#[derive(Debug, PartialEq, Eq)]
pub(crate) struct DisplayIdentity(Vec<Output>);

pub(crate) fn display_identity(name: &str) -> ResultType<DisplayIdentity> {
    let (paths, _) = query(QDC_ONLY_ACTIVE_PATHS)?;
    let mut matching = Vec::new();
    for path in paths {
        let source = Endpoint::new(path.sourceInfo.adapterId, path.sourceInfo.id);
        if source_name(source)?.eq_ignore_ascii_case(name.trim_end_matches('\0')) {
            matching.push(Output {
                source,
                target: target_monitor(Endpoint::new(
                    path.targetInfo.adapterId,
                    path.targetInfo.id,
                ))?,
            });
        }
    }
    if matching.is_empty() {
        bail!("The active monitor could not be identified");
    }
    matching.sort_by(|left, right| {
        (&left.target.device_path, left.target.endpoint)
            .cmp(&(&right.target.device_path, right.target.endpoint))
    });
    Ok(DisplayIdentity(matching))
}

#[derive(Debug, PartialEq, Eq, Serialize, Deserialize)]
struct DisplayPath {
    output: Output,
    source_mode: u32,
    target_mode: u32,
    technology: u32,
    rotation: u32,
    scaling: u32,
    refresh: (u32, u32),
    scan: u32,
    flags: u32,
}

#[derive(Debug, PartialEq, Eq, Serialize, Deserialize)]
enum Mode {
    Source {
        endpoint: Endpoint,
        size: (u32, u32),
        format: u32,
        position: (i32, i32),
    },
    Target {
        endpoint: Endpoint,
        pixel_rate: u64,
        horizontal_frequency: (u32, u32),
        vertical_frequency: (u32, u32),
        active_size: (u32, u32),
        total_size: (u32, u32),
        standard: u32,
        scan: u32,
    },
    Desktop {
        endpoint: Endpoint,
        size: (i32, i32),
        region: [i32; 4],
        clip: [i32; 4],
    },
}

#[derive(Debug, PartialEq, Eq, Serialize, Deserialize)]
struct Layout {
    paths: Vec<DisplayPath>,
    modes: Vec<Mode>,
}

#[derive(Serialize, Deserialize)]
struct PrivateTransition {
    prepared: Layout,
    private_output: Output,
    #[serde(default)]
    added_amyuni: Option<String>,
}

fn check_status(status: i32) -> ResultType<()> {
    if status != ERROR_SUCCESS as i32 {
        return Err(Error::from_raw_os_error(status).into());
    }
    Ok(())
}

fn query(flags: u32) -> ResultType<(Vec<DISPLAYCONFIG_PATH_INFO>, Vec<DISPLAYCONFIG_MODE_INFO>)> {
    let flags = flags | QDC_VIRTUAL_MODE_AWARE;
    for _ in 0..3 {
        let (mut paths, mut modes) = (0, 0);
        check_status(unsafe { GetDisplayConfigBufferSizes(flags, &mut paths, &mut modes) })?;
        if paths == 0 || paths > 16384 || modes > 16384 {
            bail!("Windows returned an unsupported display layout size");
        }
        let mut path_info = vec![unsafe { zeroed() }; paths as usize];
        let mut mode_info = vec![unsafe { zeroed() }; modes as usize];
        let status = unsafe {
            QueryDisplayConfig(
                flags,
                &mut paths,
                path_info.as_mut_ptr(),
                &mut modes,
                mode_info.as_mut_ptr(),
                null_mut(),
            )
        };
        if status == ERROR_INSUFFICIENT_BUFFER as i32 {
            continue;
        }
        check_status(status)?;
        path_info.truncate(paths as usize);
        mode_info.truncate(modes as usize);
        return Ok((path_info, mode_info));
    }
    bail!("Windows display topology changed while being read")
}

fn utf16_name(value: &[u16]) -> ResultType<String> {
    let len = value
        .iter()
        .position(|character| *character == 0)
        .unwrap_or(value.len());
    if len == 0 {
        bail!("Windows did not identify a display endpoint");
    }
    Ok(String::from_utf16(&value[..len])?)
}

fn target_monitor(endpoint: Endpoint) -> ResultType<Monitor> {
    let mut device: DISPLAYCONFIG_TARGET_DEVICE_NAME = unsafe { zeroed() };
    device.header = DISPLAYCONFIG_DEVICE_INFO_HEADER {
        _type: DISPLAYCONFIG_DEVICE_INFO_GET_TARGET_NAME,
        size: size_of::<DISPLAYCONFIG_TARGET_DEVICE_NAME>() as u32,
        adapterId: endpoint.adapter(),
        id: endpoint.id,
    };
    check_status(unsafe { DisplayConfigGetDeviceInfo(&mut device.header) })?;
    Ok(Monitor {
        endpoint,
        device_path: utf16_name(&device.monitorDevicePath)?,
    })
}

fn source_name(endpoint: Endpoint) -> ResultType<String> {
    let mut device: DISPLAYCONFIG_SOURCE_DEVICE_NAME = unsafe { zeroed() };
    device.header = DISPLAYCONFIG_DEVICE_INFO_HEADER {
        _type: DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME,
        size: size_of::<DISPLAYCONFIG_SOURCE_DEVICE_NAME>() as u32,
        adapterId: endpoint.adapter(),
        id: endpoint.id,
    };
    check_status(unsafe { DisplayConfigGetDeviceInfo(&mut device.header) })?;
    utf16_name(&device.viewGdiDeviceName)
}

fn rational(value: DISPLAYCONFIG_RATIONAL) -> (u32, u32) {
    (value.Numerator, value.Denominator)
}

fn windows_rational((numerator, denominator): (u32, u32)) -> DISPLAYCONFIG_RATIONAL {
    DISPLAYCONFIG_RATIONAL {
        Numerator: numerator,
        Denominator: denominator,
    }
}

fn rectangle(value: RECTL) -> [i32; 4] {
    [value.left, value.top, value.right, value.bottom]
}

fn windows_rectangle([left, top, right, bottom]: [i32; 4]) -> RECTL {
    RECTL {
        left,
        top,
        right,
        bottom,
    }
}

impl Mode {
    fn capture(mode: DISPLAYCONFIG_MODE_INFO) -> ResultType<Mode> {
        let endpoint = Endpoint::new(mode.adapterId, mode.id);
        Ok(match mode.infoType {
            DISPLAYCONFIG_MODE_INFO_TYPE_SOURCE => {
                let source = unsafe { mode.u.sourceMode() };
                Self::Source {
                    endpoint,
                    size: (source.width, source.height),
                    format: source.pixelFormat,
                    position: (source.position.x, source.position.y),
                }
            }
            DISPLAYCONFIG_MODE_INFO_TYPE_TARGET => {
                let signal = unsafe { &mode.u.targetMode().targetVideoSignalInfo };
                Self::Target {
                    endpoint,
                    pixel_rate: signal.pixelRate,
                    horizontal_frequency: rational(signal.hSyncFreq),
                    vertical_frequency: rational(signal.vSyncFreq),
                    active_size: (signal.activeSize.cx, signal.activeSize.cy),
                    total_size: (signal.totalSize.cx, signal.totalSize.cy),
                    standard: unsafe { *signal.u.videoStandard() },
                    scan: signal.scanLineOrdering,
                }
            }
            DISPLAYCONFIG_MODE_INFO_TYPE_DESKTOP_IMAGE => {
                let desktop = unsafe { mode.u.desktopImageInfo() };
                Self::Desktop {
                    endpoint,
                    size: (desktop.PathSourceSize.x, desktop.PathSourceSize.y),
                    region: rectangle(desktop.DesktopImageRegion),
                    clip: rectangle(desktop.DesktopImageClip),
                }
            }
            _ => bail!("Windows returned an unsupported display mode"),
        })
    }

    fn windows(&self) -> DISPLAYCONFIG_MODE_INFO {
        let mut mode: DISPLAYCONFIG_MODE_INFO = unsafe { zeroed() };
        let endpoint = match *self {
            Self::Source {
                endpoint,
                size: (width, height),
                format,
                position: (x, y),
            } => {
                mode.infoType = DISPLAYCONFIG_MODE_INFO_TYPE_SOURCE;
                unsafe {
                    *mode.u.sourceMode_mut() = DISPLAYCONFIG_SOURCE_MODE {
                        width,
                        height,
                        pixelFormat: format,
                        position: POINTL { x, y },
                    };
                }
                endpoint
            }
            Self::Target {
                endpoint,
                pixel_rate,
                horizontal_frequency,
                vertical_frequency,
                active_size,
                total_size,
                standard,
                scan,
            } => {
                mode.infoType = DISPLAYCONFIG_MODE_INFO_TYPE_TARGET;
                unsafe {
                    let signal = &mut mode.u.targetMode_mut().targetVideoSignalInfo;
                    signal.pixelRate = pixel_rate;
                    signal.hSyncFreq = windows_rational(horizontal_frequency);
                    signal.vSyncFreq = windows_rational(vertical_frequency);
                    signal.activeSize = DISPLAYCONFIG_2DREGION {
                        cx: active_size.0,
                        cy: active_size.1,
                    };
                    signal.totalSize = DISPLAYCONFIG_2DREGION {
                        cx: total_size.0,
                        cy: total_size.1,
                    };
                    *signal.u.videoStandard_mut() = standard;
                    signal.scanLineOrdering = scan;
                }
                endpoint
            }
            Self::Desktop {
                endpoint,
                size: (x, y),
                region,
                clip,
            } => {
                mode.infoType = DISPLAYCONFIG_MODE_INFO_TYPE_DESKTOP_IMAGE;
                unsafe {
                    *mode.u.desktopImageInfo_mut() = DISPLAYCONFIG_DESKTOP_IMAGE_INFO {
                        PathSourceSize: POINTL { x, y },
                        DesktopImageRegion: windows_rectangle(region),
                        DesktopImageClip: windows_rectangle(clip),
                    };
                }
                endpoint
            }
        };
        mode.id = endpoint.id;
        mode.adapterId = endpoint.adapter();
        mode
    }
}

impl DisplayPath {
    fn capture(path: DISPLAYCONFIG_PATH_INFO) -> ResultType<Self> {
        let (source, target) = (path.sourceInfo, path.targetInfo);
        Ok(Self {
            output: Output {
                source: Endpoint::new(source.adapterId, source.id),
                target: target_monitor(Endpoint::new(target.adapterId, target.id))?,
            },
            source_mode: source.modeInfoIdx,
            target_mode: target.modeInfoIdx,
            technology: target.outputTechnology,
            rotation: target.rotation,
            scaling: target.scaling,
            refresh: rational(target.refreshRate),
            scan: target.scanLineOrdering,
            flags: path.flags,
        })
    }

    fn windows(&self) -> DISPLAYCONFIG_PATH_INFO {
        DISPLAYCONFIG_PATH_INFO {
            sourceInfo: DISPLAYCONFIG_PATH_SOURCE_INFO {
                adapterId: self.output.source.adapter(),
                id: self.output.source.id,
                modeInfoIdx: self.source_mode,
                statusFlags: 0,
            },
            targetInfo: DISPLAYCONFIG_PATH_TARGET_INFO {
                adapterId: self.output.target.endpoint.adapter(),
                id: self.output.target.endpoint.id,
                modeInfoIdx: self.target_mode,
                outputTechnology: self.technology,
                rotation: self.rotation,
                scaling: self.scaling,
                refreshRate: windows_rational(self.refresh),
                scanLineOrdering: self.scan,
                targetAvailable: TRUE,
                statusFlags: 0,
            },
            flags: self.flags,
        }
    }
}

impl Layout {
    fn capture() -> ResultType<Self> {
        let (paths, modes) = query(QDC_ONLY_ACTIVE_PATHS)?;
        if paths.is_empty() || modes.is_empty() {
            bail!("Windows reported no active display layout");
        }
        Ok(Self {
            paths: paths
                .into_iter()
                .map(DisplayPath::capture)
                .collect::<ResultType<_>>()?,
            modes: modes
                .into_iter()
                .map(Mode::capture)
                .collect::<ResultType<_>>()?,
        })
    }

    fn is_expected_private_output(&self, expected: Option<&Output>) -> bool {
        let active: Vec<_> = self.paths.iter().map(|path| &path.output).collect();
        may_reapply_snapshot(&active, expected.as_ref())
    }

    fn validate_targets(&self) -> ResultType<()> {
        let (available, _) = query(QDC_ALL_PATHS)?;
        for path in &self.paths {
            let target = &path.output.target;
            let present = available.iter().any(|candidate| {
                candidate.targetInfo.targetAvailable != 0
                    && Endpoint::new(candidate.targetInfo.adapterId, candidate.targetInfo.id)
                        == target.endpoint
                    && Endpoint::new(candidate.sourceInfo.adapterId, candidate.sourceInfo.id)
                        == path.output.source
            });
            if !present || target_monitor(target.endpoint)? != *target {
                bail!("An original display endpoint is unavailable or changed");
            }
        }
        Ok(())
    }

    fn set(&self, flags: u32) -> ResultType<()> {
        if self.paths.is_empty() || self.modes.is_empty() {
            bail!("Cannot apply an empty display layout");
        }
        let paths: Vec<_> = self.paths.iter().map(DisplayPath::windows).collect();
        let modes: Vec<_> = self.modes.iter().map(Mode::windows).collect();
        check_status(unsafe {
            SetDisplayConfig(
                paths.len() as u32,
                paths.as_ptr(),
                modes.len() as u32,
                modes.as_ptr(),
                SDC_USE_SUPPLIED_DISPLAY_CONFIG | SDC_VIRTUAL_MODE_AWARE | flags,
            )
        })
    }
}

fn record_path(name: &str) -> ResultType<PathBuf> {
    let path = Config::path(name);
    if !path.is_absolute() {
        bail!("Privacy display recovery directory is unavailable");
    }
    Ok(path)
}

fn write_record(path: &Path, value: &impl serde::Serialize) -> ResultType<()> {
    let bytes = serde_json::to_vec(value)?;
    if bytes.len() > LIMIT {
        bail!("Privacy display recovery record is too large");
    }
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }
    let mut file = OpenOptions::new().write(true).create_new(true).open(path)?;
    file.write_all(&bytes)?;
    file.sync_all()?;
    Ok(())
}

fn read_record<T: serde::de::DeserializeOwned>(path: &Path) -> ResultType<Option<T>> {
    let file = match File::open(path) {
        Ok(file) => file,
        Err(error) if error.kind() == ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(error.into()),
    };
    let mut bytes = Vec::new();
    file.take(LIMIT as u64 + 1).read_to_end(&mut bytes)?;
    if bytes.len() > LIMIT {
        bail!("Privacy display recovery record is too large");
    }
    Ok(Some(serde_json::from_slice(&bytes)?))
}

pub(super) struct DisplayRecovery {
    snapshot: PathBuf,
    transition: PathBuf,
    lease: Option<DisplayLease>,
    _virtual_slot: Option<std::os::windows::io::OwnedHandle>,
}

impl DisplayRecovery {
    fn open() -> ResultType<Self> {
        let lease = DisplayLease::open_if_provisioned()?;
        let local_snapshot = record_path(SNAPSHOT_NAME)?;
        let local_transition = record_path(TARGET_NAME)?;
        let (snapshot, transition) = if let Some(lease) = &lease {
            if local_snapshot.try_exists()? || local_transition.try_exists()? {
                bail!("Finish the previous standalone display recovery before using the managed scope");
            }
            (lease.state_path(SNAPSHOT)?, lease.state_path(TRANSITION)?)
        } else {
            (local_snapshot, local_transition)
        };
        Ok(Self {
            snapshot,
            transition,
            lease,
            _virtual_slot: None,
        })
    }

    pub(super) fn begin() -> ResultType<Self> {
        let mut recovery = Self::open()?;
        // Keep the reservation across preparation, activation and rollback.
        // Never block a recovery-only opener on the presence of another helper.
        recovery._virtual_slot =
            Some(crate::virtual_display_manager::acquire_virtual_display_slot()?);
        if recovery.snapshot.try_exists()?
            || recovery.transition.try_exists()?
            || recovery
                .lease
                .as_ref()
                .is_some_and(DisplayLease::has_record)
        {
            bail!("Previous privacy mode display recovery is pending");
        }
        let layout = Layout::capture()?;
        layout.validate_targets()?;
        layout.set(SDC_VALIDATE)?;
        if let Some(lease) = &mut recovery.lease {
            lease.claim()?;
        }
        write_record(&recovery.snapshot, &layout)?;
        Ok(recovery)
    }

    pub(super) fn arm(&self, name: &[u16], added: bool) -> ResultType<()> {
        self.verify_console()?;
        let name = utf16_name(name)?;
        let (paths, _) = query(QDC_ONLY_ACTIVE_PATHS)?;
        let active = paths
            .into_iter()
            .filter_map(|path| {
                let source = Endpoint::new(path.sourceInfo.adapterId, path.sourceInfo.id);
                match source_name(source) {
                    Ok(source) if source == name => Some(DisplayPath::capture(path)),
                    Ok(_) => None,
                    Err(error) => Some(Err(error)),
                }
            })
            .collect::<ResultType<Vec<_>>>()?;
        let [path]: [DisplayPath; 1] = match active.try_into() {
            Ok(path) => path,
            Err(_) => bail!("The private display must have one distinct active target"),
        };
        let expected = &path.output;
        let Some(original) = read_record::<Layout>(&self.snapshot)? else {
            bail!("Privacy display recovery snapshot is missing");
        };
        let current = Layout::capture()?;
        let contains = |layout: &Layout, output: &Output| {
            layout.paths.iter().any(|path| &path.output == output)
        };
        if !contains(&current, expected)
            || current
                .paths
                .iter()
                .any(|path| &path.output != expected && !contains(&original, &path.output))
            || original
                .paths
                .iter()
                .any(|path| !contains(&current, &path.output))
        {
            bail!("An active display changed while preparing privacy mode");
        }
        if added && contains(&original, expected) {
            bail!("Prepared privacy display was already present before activation");
        }
        if let Some(plan) = read_record::<PrivateTransition>(&self.transition)? {
            if !added
                || plan.private_output != path.output
                || plan.added_amyuni.as_ref() != Some(&name)
            {
                bail!("Prepared privacy display changed before activation");
            }
            return Ok(());
        }
        write_record(
            &self.transition,
            &PrivateTransition {
                prepared: current,
                private_output: path.output,
                added_amyuni: added.then_some(name),
            },
        )
    }

    pub(super) fn verify_private_layout(&self, name: Option<&str>) -> ResultType<()> {
        self.verify_console()?;
        let expected = read_record::<PrivateTransition>(&self.transition)?;
        let current = Layout::capture()?;
        if !current.is_expected_private_output(expected.as_ref().map(|plan| &plan.private_output)) {
            bail!("Windows did not isolate the expected private display");
        }
        if let Some(name) = name {
            let current_name = source_name(current.paths[0].output.source)?;
            if !current_name.eq_ignore_ascii_case(name.trim_end_matches('\0')) {
                bail!("The request does not target the private display");
            }
        }
        Ok(())
    }

    pub(super) fn restore_on_start() -> ResultType<bool> {
        let mut recovery = Self::open()?;
        let restored = recovery.restore(|| Ok(()))?;
        if !restored {
            recovery.clear_lease()?;
        }
        Ok(restored || recovery.lease.is_some())
    }

    fn verify_console(&self) -> ResultType<()> {
        if let Some(lease) = &self.lease {
            lease.verify_console()?;
        }
        Ok(())
    }

    fn clear_lease(&mut self) -> ResultType<()> {
        if let Some(lease) = &mut self.lease {
            lease.clear_after_restore()?;
        }
        Ok(())
    }

    pub(super) fn restore(
        &mut self,
        after_apply: impl FnOnce() -> ResultType<()>,
    ) -> ResultType<bool> {
        self.verify_console()?;
        let Some(original) = read_record::<Layout>(&self.snapshot)? else {
            if self.transition.try_exists()? {
                bail!("Privacy display recovery snapshot is missing");
            }
            return Ok(false);
        };
        let current = Layout::capture()?;
        let expected = read_record::<PrivateTransition>(&self.transition)?;
        if current != original {
            let can_restore = expected.as_ref().is_some_and(|plan| {
                current == plan.prepared
                    || current.is_expected_private_output(Some(&plan.private_output))
            });
            if !can_restore {
                bail!("The current displays differ from the recorded privacy layout");
            }
        }
        // SetDisplayConfig can detach the added output. Check its identity while it
        // is still active, before applying the saved physical layout.
        let mut detach = None;
        if let Some(plan) = &expected {
            if let Some(name) = &plan.added_amyuni {
                if current.paths.iter().any(|path| path.output == plan.private_output) {
                    if original.paths.iter().any(|path| path.output == plan.private_output)
                        || source_name(plan.private_output.source)? != *name
                    {
                        bail!("The recorded privacy monitor identity is inconsistent");
                    }
                    if crate::virtual_display_manager::amyuni_idd::sole_privacy_monitor(name)? {
                        detach = Some((name, &plan.private_output.target));
                    }
                }
            }
            // The old layout may still be active after a failed GDI commit, even
            // though the changed layout has already been written to the database.
            original.validate_targets()?;
            original.set(SDC_VALIDATE)?;
            original.set(SDC_APPLY | SDC_SAVE_TO_DATABASE)?;
        }
        if let Some((name, target)) = detach {
            let (paths, _) = query(QDC_ALL_PATHS)?;
            let present = paths.iter().any(|path| {
                path.targetInfo.targetAvailable != 0
                    && Endpoint::new(path.targetInfo.adapterId, path.targetInfo.id) == target.endpoint
            });
            if present && target_monitor(target.endpoint)? == *target {
                crate::virtual_display_manager::amyuni_idd::remove_restored_monitor(name)?;
            }
        }
        after_apply()?;
        if Layout::capture()? != original {
            bail!("Windows did not restore the recorded display layout");
        }
        match fs::remove_file(&self.transition) {
            Ok(()) => {}
            Err(error) if error.kind() == ErrorKind::NotFound => {}
            Err(error) => return Err(error.into()),
        }
        fs::remove_file(&self.snapshot)?;
        self.clear_lease()?;
        Ok(true)
    }
}

fn may_reapply_snapshot<T: PartialEq>(active: &[T], expected: Option<&T>) -> bool {
    matches!((active, expected), ([output], Some(expected)) if output == expected)
}

#[cfg(test)]
mod tests {
    use super::{may_reapply_snapshot, PrivateTransition};

    #[test]
    fn legacy_layout_never_claims_an_added_monitor() {
        let endpoint = serde_json::json!({"low": 1, "high": 0, "id": 2});
        let mut record = serde_json::json!({
            "prepared": {"paths": [], "modes": []},
            "private_output": {
                "source": endpoint,
                "target": {"endpoint": endpoint, "device_path": "virtual"}
            }
        });
        let legacy: PrivateTransition = serde_json::from_value(record.clone()).unwrap();
        assert!(legacy.added_amyuni.is_none());
        record["added_amyuni"] = "DISPLAY2".into();
        let current: PrivateTransition = serde_json::from_value(record).unwrap();
        assert_eq!(current.added_amyuni.as_deref(), Some("DISPLAY2"));
    }

    #[test]
    fn accepts_only_the_expected_privacy_output() {
        assert!(may_reapply_snapshot(
            &["private-display"],
            Some(&"private-display")
        ));
        assert!(!may_reapply_snapshot(
            &["other-display"],
            Some(&"private-display")
        ));
        assert!(!may_reapply_snapshot(
            &["private-display", "new-monitor"],
            Some(&"private-display")
        ));
    }

    #[test]
    fn does_not_replay_an_unarmed_or_empty_snapshot() {
        assert!(!may_reapply_snapshot::<&str>(&["private-display"], None));
        assert!(!may_reapply_snapshot::<&str>(&[], Some(&"private-display")));
    }
}
