//! Wall clock adapter for Android.

use application::ports::Clock;
use domain::naming::DateTimeParts;
use time::OffsetDateTime;

/// Local system time falling back to UTC if offset cannot be determined.
#[derive(Debug, Clone, Copy, Default)]
pub struct AndroidClock;

impl Clock for AndroidClock {
    fn now(&self) -> DateTimeParts {
        let now = OffsetDateTime::now_local().unwrap_or_else(|_| OffsetDateTime::now_utc());
        DateTimeParts {
            year: u16::try_from(now.year()).unwrap_or(1970),
            month: u8::from(now.month()),
            day: now.day(),
            hour: now.hour(),
            minute: now.minute(),
            second: now.second(),
        }
    }
}
