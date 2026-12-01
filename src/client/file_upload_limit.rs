use std::{num::NonZeroU64, time::Duration};

pub(super) fn upload_limit(value: &str) -> Option<NonZeroU64> {
    let mib = value.parse::<u64>().ok()?;
    if !(1..=1024).contains(&mib) {
        return None;
    }
    NonZeroU64::new(mib * 1024 * 1024)
}

pub(super) fn upload_block_delay(bytes_per_second: NonZeroU64, bytes: u64) -> Duration {
    Duration::from_nanos(
        bytes
            .saturating_mul(1_000_000_000)
            .div_ceil(bytes_per_second.get()),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn default_and_invalid_settings_leave_upload_unlimited() {
        for value in ["", "0", "-1", "invalid", "18446744073709551615"] {
            assert_eq!(upload_limit(value), None);
        }
    }

    #[test]
    fn pacing_is_proportional_to_bytes_sent() {
        let limit = upload_limit("4").unwrap();
        assert_eq!(upload_block_delay(limit, 0), Duration::ZERO);
        assert_eq!(
            upload_block_delay(limit, 128 * 1024),
            Duration::from_micros(31_250)
        );
        assert_eq!(
            upload_block_delay(limit, 4 * 1024 * 1024),
            Duration::from_secs(1)
        );
        assert_eq!(
            upload_block_delay(upload_limit("2").unwrap(), 1),
            Duration::from_nanos(477)
        );
    }
}
