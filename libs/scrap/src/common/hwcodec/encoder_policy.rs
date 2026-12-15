//! Local Windows encoder selection. No client-provided codec preference can
//! opt the host back into a blocked hardware encoder.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Policy {
    Auto,
    Intel,
    Nvidia,
    Integrated,
    Software,
}

impl Policy {
    pub(crate) fn parse(option: &str) -> Self {
        match option {
            "intel" => Self::Intel,
            "nvidia" => Self::Nvidia,
            "integrated" => Self::Integrated,
            "software" => Self::Software,
            _ => Self::Auto,
        }
    }

    pub(crate) fn allows_ram(self) -> bool {
        !matches!(self, Self::Integrated | Self::Software)
    }

    pub(crate) fn prefers(self, name: &str) -> bool {
        match self {
            Self::Intel => name == "qsv" || name.ends_with("_qsv"),
            Self::Nvidia => name == "nvenc" || name.ends_with("_nvenc"),
            _ => false,
        }
    }

    #[cfg(any(feature = "vram", test))]
    pub(crate) fn allows_texture(
        self,
        vendor: &str,
        ram: Option<&str>,
        integrated: impl FnOnce() -> bool,
    ) -> bool {
        match self {
            Self::Software => false,
            Self::Integrated => integrated(),
            // Zero-copy on the current display normally wins. Allow a
            // cross-adapter RAM upload only for a verified preferred codec.
            Self::Intel | Self::Nvidia => {
                self.prefers(vendor) || !ram.is_some_and(|name| self.prefers(name))
            }
            Self::Auto => true,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::Policy;

    #[test]
    fn default_preserves_zero_copy_and_existing_order() {
        for raw in ["", "auto", "unrecognized"] {
            let policy = Policy::parse(raw);
            assert_eq!(policy, Policy::Auto);
            assert!(policy.allows_ram());
            assert!(policy.allows_texture("nvenc", Some("hevc_qsv"), || panic!()));
            assert!(!policy.prefers("hevc_qsv"));
        }
    }

    #[test]
    fn only_prefer_cross_adapter_when_available() {
        for (option, local, remote, encoder) in [
            ("intel", "qsv", "nvenc", "hevc_qsv"),
            ("nvidia", "nvenc", "qsv", "h264_nvenc"),
        ] {
            let policy = Policy::parse(option);
            assert!(policy.prefers(encoder));
            assert!(policy.allows_texture(local, Some(encoder), || panic!()));
            assert!(!policy.allows_texture(remote, Some(encoder), || panic!()));
            assert!(policy.allows_texture(remote, None, || panic!()));
            assert!(policy.allows_texture(remote, Some("h264_amf"), || panic!()));
        }
    }

    #[test]
    fn strict_modes_fail_closed_even_on_intel_discrete() {
        let integrated = Policy::parse("integrated");
        let software = Policy::parse("software");
        assert!(!integrated.allows_ram());
        assert!(!software.allows_ram());
        for vendor in ["qsv", "nvenc", "amf", "unknown"] {
            assert!(!integrated.allows_texture(vendor, Some("h264_qsv"), || false));
            assert!(!software.allows_texture(vendor, Some("h264_qsv"), || true));
        }
        assert!(integrated.allows_texture("qsv", None, || true));
    }
}
