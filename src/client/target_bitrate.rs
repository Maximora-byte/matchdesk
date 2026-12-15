use std::collections::HashMap;

const TARGET_MBPS: &str = "matchdesk-target-mbps";
const PERCENT_MASK: i32 = 0xfff;

fn valid_target(mbps: i32) -> bool {
    (1..=120).contains(&mbps)
}

// Build 75 and older read bits 8..19 of custom_image_quality. Keep that
// estimate and the reserved low byte intact when adding an absolute target.
pub(super) fn encode(percent: i32, options: &HashMap<String, String>, allow_more: bool) -> i32 {
    let target = options
        .get(TARGET_MBPS)
        .and_then(|s| s.parse().ok())
        .filter(|&mbps| allow_more && valid_target(mbps))
        .unwrap_or_default();
    (target << 20) | (percent << 8)
}

// The bridge passes the wire value without its reserved low byte. Store
// only the percentage in PeerConfig.custom_image_quality: older clients
// reject settings above 0xfff when loading the same configuration.
pub(super) fn save(value: i32, options: &mut HashMap<String, String>, allow_more: bool) -> i32 {
    let mbps = value >> 12;
    let percent = value & PERCENT_MASK;
    if allow_more && valid_target(mbps) {
        options.insert(TARGET_MBPS.to_owned(), mbps.to_string());
    } else {
        options.remove(TARGET_MBPS);
    }
    if !allow_more && percent > 100 {
        return 50;
    }
    percent
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn target_preserves_old_receiver_and_config() {
        let mut options = HashMap::new();
        for mbps in [1, 25, 50, 80, 120] {
            let percent = save((mbps << 12) | 800, &mut options, true);
            assert_eq!(percent, 800);
            let wire = encode(percent, &options, true);
            assert_eq!(wire >> 20, mbps);
            assert_eq!((wire >> 8) & 0xfff, 800);
            assert_eq!(wire & 0xff, 0);
        }
        assert_eq!(encode(50, &options, false), 50 << 8);
        assert_eq!(save(100, &mut options, true), 100);
        assert_eq!(encode(100, &options, true), 100 << 8);
        assert!(options.is_empty());
    }

    #[test]
    fn invalid_or_restricted_target_is_not_sent() {
        let mut options = HashMap::new();
        assert_eq!(save((80 << 12) | 800, &mut options, false), 50);
        assert!(options.is_empty());
        assert_eq!(save((121 << 12) | 200, &mut options, true), 200);
        assert!(options.is_empty());
        options.insert(TARGET_MBPS.to_owned(), "500".to_string());
        assert_eq!(encode(200, &options, true), 200 << 8);
    }
}
