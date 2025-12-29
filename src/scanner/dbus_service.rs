use log::{debug, error, info, warn};
use std::collections::HashMap;
use std::sync::{Arc, Mutex};
use zbus::{dbus_interface, Connection, ConnectionBuilder, SignalContext};

/// Information about a detected cartridge
#[derive(Clone, Debug)]
pub struct CartridgeInfo {
    pub yaml_path: String,
    pub mount_point: String,
}

/// DBus service for USB cartridge detection
/// Service: org.opengamepadui.Cartridge
/// Object Path: /org/opengamepadui/Cartridge
pub struct CartridgeService {
    cartridges: Arc<Mutex<HashMap<String, CartridgeInfo>>>,
}

#[dbus_interface(name = "org.opengamepadui.Cartridge")]
impl CartridgeService {
    /// Get list of all currently mounted cartridges
    /// Returns: Vec<(yaml_path, mount_point)>
    async fn get_cartridges(&self) -> Vec<(String, String)> {
        let cartridges = self.cartridges.lock().unwrap();
        debug!(
            "DBus GetCartridges called, returning {} cartridges",
            cartridges.len()
        );

        cartridges
            .values()
            .map(|c| (c.yaml_path.clone(), c.mount_point.clone()))
            .collect()
    }

    /// Get information about a specific cartridge
    /// Args: yaml_path - Path to the cartridge.yaml file
    /// Returns: (yaml_path, mount_point)
    async fn get_cartridge(&self, yaml_path: String) -> zbus::fdo::Result<(String, String)> {
        let cartridges = self.cartridges.lock().unwrap();
        debug!("DBus GetCartridge called for: {}", yaml_path);

        cartridges
            .get(&yaml_path)
            .map(|c| (c.yaml_path.clone(), c.mount_point.clone()))
            .ok_or_else(|| zbus::fdo::Error::Failed(format!("Cartridge not found: {}", yaml_path)))
    }

    /// Signal emitted when a cartridge is inserted
    #[dbus_interface(signal)]
    async fn cartridge_inserted(
        signal_ctxt: &SignalContext<'_>,
        yaml_path: String,
        mount_point: String,
    ) -> zbus::Result<()>;

    /// Signal emitted when a cartridge is removed
    #[dbus_interface(signal)]
    async fn cartridge_removed(
        signal_ctxt: &SignalContext<'_>,
        yaml_path: String,
        mount_point: String,
    ) -> zbus::Result<()>;
}

impl CartridgeService {
    /// Create a new CartridgeService instance
    pub fn new() -> Self {
        Self {
            cartridges: Arc::new(Mutex::new(HashMap::new())),
        }
    }

    /// Add a cartridge to the service state
    pub fn add_cartridge(&self, yaml_path: String, mount_point: String) {
        let mut cartridges = self.cartridges.lock().unwrap();
        info!(
            "Adding cartridge to DBus state: {} at {}",
            yaml_path, mount_point
        );

        cartridges.insert(
            yaml_path.clone(),
            CartridgeInfo {
                yaml_path,
                mount_point,
            },
        );
    }

    /// Remove a cartridge from the service state
    pub fn remove_cartridge(&self, yaml_path: &str) {
        let mut cartridges = self.cartridges.lock().unwrap();
        info!("Removing cartridge from DBus state: {}", yaml_path);
        cartridges.remove(yaml_path);
    }

    /// Get the number of cartridges currently tracked
    pub fn cartridge_count(&self) -> usize {
        let cartridges = self.cartridges.lock().unwrap();
        cartridges.len()
    }
}

impl Default for CartridgeService {
    fn default() -> Self {
        Self::new()
    }
}

/// Start the DBus service on the session bus
/// Returns the DBus connection on success
pub async fn start_dbus_service() -> Result<Connection, Box<dyn std::error::Error>> {
    info!("Starting DBus service: org.opengamepadui.Cartridge");

    let service = CartridgeService::new();

    let connection = ConnectionBuilder::session()?
        .name("org.opengamepadui.Cartridge")?
        .serve_at("/org/opengamepadui/Cartridge", service)?
        .build()
        .await?;

    info!("DBus service started successfully at /org/opengamepadui/Cartridge");
    Ok(connection)
}

/// Helper to emit a CartridgeInserted signal
pub async fn emit_cartridge_inserted(
    connection: &Connection,
    yaml_path: String,
    mount_point: String,
) -> Result<(), Box<dyn std::error::Error>> {
    let iface_ref = connection
        .object_server()
        .interface::<_, CartridgeService>("/org/opengamepadui/Cartridge")
        .await?;

    let signal_ctxt = iface_ref.signal_context();

    info!(
        "Emitting CartridgeInserted signal: {} at {}",
        yaml_path, mount_point
    );
    CartridgeService::cartridge_inserted(&signal_ctxt, yaml_path, mount_point).await?;

    Ok(())
}

/// Helper to emit a CartridgeRemoved signal
pub async fn emit_cartridge_removed(
    connection: &Connection,
    yaml_path: String,
    mount_point: String,
) -> Result<(), Box<dyn std::error::Error>> {
    let iface_ref = connection
        .object_server()
        .interface::<_, CartridgeService>("/org/opengamepadui/Cartridge")
        .await?;

    let signal_ctxt = iface_ref.signal_context();

    info!(
        "Emitting CartridgeRemoved signal: {} at {}",
        yaml_path, mount_point
    );
    CartridgeService::cartridge_removed(&signal_ctxt, yaml_path, mount_point).await?;

    Ok(())
}

/// Helper to add a cartridge to the service state
pub async fn add_cartridge_to_state(
    connection: &Connection,
    yaml_path: String,
    mount_point: String,
) -> Result<(), Box<dyn std::error::Error>> {
    let iface_ref = connection
        .object_server()
        .interface::<_, CartridgeService>("/org/opengamepadui/Cartridge")
        .await?;

    let service = iface_ref.get().await;
    service.add_cartridge(yaml_path, mount_point);

    Ok(())
}

/// Helper to remove a cartridge from the service state
pub async fn remove_cartridge_from_state(
    connection: &Connection,
    yaml_path: &str,
) -> Result<(), Box<dyn std::error::Error>> {
    let iface_ref = connection
        .object_server()
        .interface::<_, CartridgeService>("/org/opengamepadui/Cartridge")
        .await?;

    let service = iface_ref.get().await;
    service.remove_cartridge(yaml_path);

    Ok(())
}
