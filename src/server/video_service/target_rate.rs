use super::*;
use scrap::codec::base_bitrate;

// Shared wire IDs with the viewer. Report the selected backend, not just
// the negotiated video format (HEVC can use any of several encoders).
pub(super) fn backend(cfg: &EncoderCfg) -> u32 {
    match cfg {
        EncoderCfg::VPX(_) | EncoderCfg::AOM(_) => 1,
        #[cfg(feature = "hwcodec")]
        EncoderCfg::HWRAM(c) => match c.name.rsplit('_').next() {
            Some("qsv") => 2,
            Some("nvenc") => 3,
            Some("amf") => 4,
            _ => 5,
        },
        #[cfg(feature = "vram")]
        EncoderCfg::VRAM(c) => match c.feature.vendor {
            scrap::vram::Driver::MFX => 2,
            scrap::vram::Driver::NV => 3,
            scrap::vram::Driver::AMF => 4,
            _ => 5,
        },
    }
}

// All encoders accept a ratio. Hardware adds a codec-specific overhead;
// solve its actual mapping only on startup or on a target change.
#[cfg(any(feature = "hwcodec", feature = "vram"))]
fn hardware_ratio(kbps: u32, mut high: f32, bitrate: impl Fn(f32) -> u32) -> f32 {
    let mut low = 0.0;
    for _ in 0..24 {
        let mid = (low + high) / 2.0;
        match bitrate(mid).cmp(&kbps) {
            std::cmp::Ordering::Equal => return mid,
            std::cmp::Ordering::Less => low = mid,
            std::cmp::Ordering::Greater => high = mid,
        }
    }
    low
}

pub(super) fn ratio(cfg: &EncoderCfg, kbps: u32) -> f32 {
    // Software encoders truncate to whole kbps. Aim inside the requested bin.
    let linear = |w, h| (kbps as f32 + 0.5) / base_bitrate(w, h).max(1) as f32;
    match cfg {
        EncoderCfg::VPX(c) => linear(c.width, c.height),
        EncoderCfg::AOM(c) => linear(c.width, c.height),
        #[cfg(feature = "hwcodec")]
        EncoderCfg::HWRAM(c) => hardware_ratio(kbps, linear(c.width as _, c.height as _), |r| {
            HwRamEncoder::bitrate(&c.name, c.width, c.height, r)
        }),
        #[cfg(feature = "vram")]
        EncoderCfg::VRAM(c) => hardware_ratio(kbps, linear(c.width as _, c.height as _), |r| {
            VRamEncoder::bitrate(c.feature.data_format, c.width, c.height, r)
        }),
    }
}

pub(super) fn apply(cfg: &mut EncoderCfg, kbps: u32) {
    let value = ratio(cfg, kbps);
    match cfg {
        EncoderCfg::VPX(c) => c.quality = value,
        EncoderCfg::AOM(c) => c.quality = value,
        #[cfg(feature = "hwcodec")]
        EncoderCfg::HWRAM(c) => c.quality = value,
        #[cfg(feature = "vram")]
        EncoderCfg::VRAM(c) => c.quality = value,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn software_bitrate_survives_resolution_change() {
        for (width, height) in [(1920, 1080), (2560, 1600), (3840, 2160)] {
            let mut cfg = EncoderCfg::VPX(VpxEncoderConfig {
                width,
                height,
                quality: 1.0,
                codec: VpxVideoCodecId::VP9,
                keyframe_interval: None,
            });
            apply(&mut cfg, 80_000);
            let EncoderCfg::VPX(c) = cfg else {
                unreachable!()
            };
            assert_eq!(
                (base_bitrate(width, height) as f32 * c.quality) as u32,
                80_000
            );
        }
    }

    #[cfg(feature = "hwcodec")]
    #[test]
    fn hardware_targets_include_codec_overhead() {
        for name in ["h264_qsv", "hevc_qsv", "hevc_nvenc", "h264_amf"] {
            let cfg = EncoderCfg::HWRAM(HwRamEncoderConfig {
                width: 3840,
                height: 2160,
                name: name.to_owned(),
                mc_name: None,
                quality: 1.0,
                keyframe_interval: None,
            });
            for target in [250, 1000, 25_000, 50_000, 80_000, 120_000] {
                assert_eq!(
                    HwRamEncoder::bitrate(name, 3840, 2160, ratio(&cfg, target)),
                    target
                );
            }
        }
    }
}
