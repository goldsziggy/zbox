use log::{debug, warn};
use notify_rust::{Notification, Timeout};

pub struct Notifier {
    enabled: bool,
}

impl Notifier {
    pub fn new(enabled: bool) -> Self {
        Self { enabled }
    }

    pub fn notify_cartridge_detected(&self, game_name: &str) {
        if !self.enabled {
            return;
        }

        debug!("Showing notification: Cartridge detected - {}", game_name);

        if let Err(e) = Notification::new()
            .summary("Cartridge Detected")
            .body(&format!("Found: {}", game_name))
            .timeout(Timeout::Milliseconds(3000))
            .show()
        {
            warn!("Failed to show notification: {}", e);
        }
    }

    pub fn notify_launching(&self, game_name: &str) {
        if !self.enabled {
            return;
        }

        debug!("Showing notification: Launching {}", game_name);

        if let Err(e) = Notification::new()
            .summary("Launching Game")
            .body(&format!("Starting: {}", game_name))
            .timeout(Timeout::Milliseconds(2000))
            .show()
        {
            warn!("Failed to show notification: {}", e);
        }
    }

    pub fn notify_error(&self, error: &str) {
        if !self.enabled {
            return;
        }

        debug!("Showing error notification: {}", error);

        if let Err(e) = Notification::new()
            .summary("Cartridge Launch Error")
            .body(error)
            .timeout(Timeout::Milliseconds(5000))
            .show()
        {
            warn!("Failed to show notification: {}", e);
        }
    }
}

impl Default for Notifier {
    fn default() -> Self {
        Self::new(true)
    }
}
