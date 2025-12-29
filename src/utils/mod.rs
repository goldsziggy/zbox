pub mod config;
pub mod logger;
pub mod notify;
pub mod paths;
pub mod platform_detector;

pub use config::{CustomPlatform, UserConfig};
pub use logger::init_logger;
pub use notify::Notifier;
pub use paths::PathResolver;
pub use platform_detector::{DetectedPlatform, PlatformDetector, PlatformType};
