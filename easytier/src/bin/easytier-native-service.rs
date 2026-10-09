#[cfg(target_os = "macos")]
mod macos {
    // Uses the same InstanceManager as the original GUI.
    use anyhow::{Context, Result, bail};
    use easytier::{
        common::config::{ConfigLoader, TomlConfigLoader},
        instance::factory::{
            NativeInstanceManager, native_instance_manager, native_instance_tun_device_name,
        },
        rpc_service::ApiRpcServer,
    };
    use easytier_core::instance::manager::ConfigFileControl;
    use nix::libc;
    use serde::{Deserialize, Serialize};
    use std::{
        collections::HashMap, ffi::CString, os::unix::fs::PermissionsExt, path::Path, sync::Arc,
        time::Duration,
    };
    use tokio::{
        io::{AsyncBufReadExt, AsyncReadExt, AsyncWriteExt, BufReader},
        net::{UnixListener, UnixStream},
    };
    use uuid::Uuid;

    #[derive(Deserialize)]
    struct Request {
        action: String,
        id: Option<Uuid>,
        config: Option<String>,
    }
    #[derive(Serialize)]
    struct Instance {
        id: Uuid,
        dev: String,
        running: bool,
    }
    #[derive(Serialize)]
    struct Reply {
        ok: bool,
        error: Option<String>,
        protocol: u32,
        rpc_port: u16,
        instances: Vec<Instance>,
    }

    fn interface_exists(name: &str) -> bool {
        !name.is_empty()
            && CString::new(name).is_ok_and(|s| unsafe { libc::if_nametoindex(s.as_ptr()) != 0 })
    }
    fn device_name(manager: &NativeInstanceManager, id: Uuid) -> Option<String> {
        manager
            .instance(id)
            .and_then(|instance| native_instance_tun_device_name(&instance))
    }
    async fn instances(
        manager: &NativeInstanceManager,
        pending: &HashMap<Uuid, String>,
    ) -> Vec<Instance> {
        let mut result = Vec::new();
        for id in manager.instance_ids() {
            let info = manager.network_info(id).await;
            result.push(Instance {
                id,
                dev: device_name(manager, id).unwrap_or_default(),
                running: info.is_some_and(|x| x.running),
            });
        }
        for (id, dev) in pending {
            if !result.iter().any(|x| x.id == *id) {
                result.push(Instance {
                    id: *id,
                    dev: dev.clone(),
                    running: false,
                });
            }
        }
        result
    }
    async fn perform(
        request: Request,
        manager: &NativeInstanceManager,
        pending: &mut HashMap<Uuid, String>,
    ) -> Result<()> {
        match request.action.as_str() {
            "status" => {}
            "start" => {
                let id = request.id.context("missing instance ID")?;
                if manager.instance_ids().contains(&id) {
                    return Ok(());
                }
                if !manager.instance_ids().is_empty() || !pending.is_empty() {
                    bail!("请先停止当前网络。");
                }
                let config =
                    TomlConfigLoader::new_from_str(&request.config.context("missing config")?)?;
                config.set_id(id);
                // This is the original GUI's run path, not a child core process.
                manager.run_network_instance(config, ConfigFileControl::STATIC_CONFIG)?;
                for _ in 0..100 {
                    if let Some(info) = manager.network_info(id).await {
                        if let Some(error) = info.error_msg {
                            bail!("核心启动失败：{error}");
                        }
                        if info.running && info.my_node_info.is_some() {
                            eprintln!("started instance {id}");
                            return Ok(());
                        }
                    }
                    tokio::time::sleep(Duration::from_millis(100)).await;
                }
                bail!("网络实例尚未就绪，请查看日志。");
            }
            "stop" => {
                let id = request.id.context("missing instance ID")?;
                let dev = device_name(manager, id)
                    .or_else(|| pending.get(&id).cloned())
                    .unwrap_or_default();
                pending.insert(id, dev.clone());
                // Identical lifecycle to the original GUI's DeleteNetworkInstance handler:
                // remove the owned instance and await instance.stop() to release its resources.
                tokio::time::timeout(
                    Duration::from_secs(15),
                    manager.delete_network_instances([id]),
                )
                .await
                .context("停止实例超时，控制信息已保留。")??;
                for _ in 0..50 {
                    if !interface_exists(&dev) {
                        pending.remove(&id);
                        eprintln!("stopped instance {id}; released interface {dev}");
                        return Ok(());
                    }
                    tokio::time::sleep(Duration::from_millis(100)).await;
                }
                bail!("实例已停止，但虚拟网卡尚未释放，控制信息已保留。");
            }
            _ => bail!("unsupported action"),
        }
        Ok(())
    }

    async fn serve(socket: &str, owner: u32, port: u16) -> Result<()> {
        unsafe {
            libc::umask(0o077);
            let mut limit = libc::rlimit {
                rlim_cur: 0,
                rlim_max: 0,
            };
            if libc::getrlimit(libc::RLIMIT_NOFILE, &mut limit) == 0 {
                limit.rlim_cur = limit.rlim_max.min(65536);
                libc::setrlimit(libc::RLIMIT_NOFILE, &limit);
            }
        }
        if Path::new(socket).exists() {
            if UnixStream::connect(socket).await.is_ok() {
                bail!("service already running");
            }
            std::fs::remove_file(socket)?;
        }
        let listener = UnixListener::bind(socket)?;
        std::fs::set_permissions(socket, std::fs::Permissions::from_mode(0o600))?;
        let cpath = CString::new(socket)?;
        if unsafe { libc::geteuid() } == 0
            && unsafe { libc::chown(cpath.as_ptr(), owner, u32::MAX) } != 0
        {
            return Err(std::io::Error::last_os_error().into());
        }
        let manager = Arc::new(native_instance_manager());
        let _daemon = manager.register_daemon();
        let _rpc = ApiRpcServer::new(Some(format!("127.0.0.1:{port}")), None, manager.clone())?
            .with_rx_timeout(None)
            .serve()
            .await?;
        let mut pending = HashMap::new();
        loop {
            let (mut stream, _) = listener.accept().await?;
            // A private socket is only usable by the user who installed this service.
            let mut uid = 0;
            let mut gid = 0;
            use std::os::fd::AsRawFd;
            if unsafe { libc::getpeereid(stream.as_raw_fd(), &mut uid, &mut gid) } != 0
                || uid != owner
            {
                continue;
            }
            let mut line = String::new();
            let read = tokio::time::timeout(
                Duration::from_secs(3),
                BufReader::new(&mut stream)
                    .take(262144)
                    .read_line(&mut line),
            )
            .await;
            if !matches!(read, Ok(Ok(n)) if n > 0) {
                continue;
            }
            let result = match serde_json::from_str(&line) {
                Ok(request) => perform(request, &manager, &mut pending).await,
                Err(error) => Err(error.into()),
            };
            let reply = Reply {
                ok: result.is_ok(),
                error: result.err().map(|e| e.to_string()),
                protocol: 2,
                rpc_port: port,
                instances: instances(&manager, &pending).await,
            };
            let mut data = serde_json::to_vec(&reply)?;
            data.push(b'\n');
            let _ = stream.write_all(&data).await;
        }
    }

    #[tokio::main]
    pub async fn run() -> Result<()> {
        let args = std::env::args().collect::<Vec<_>>();
        match args.get(1).map(String::as_str) {
            Some("serve") if args.len() == 5 => {
                serve(&args[2], args[3].parse()?, args[4].parse()?).await
            }
            Some("request") if args.len() == 3 => {
                let mut input = String::new();
                std::io::Read::read_to_string(&mut std::io::stdin().lock(), &mut input)?;
                let mut stream = UnixStream::connect(&args[2]).await?;
                input.push('\n');
                stream.write_all(input.as_bytes()).await?;
                let mut reply = String::new();
                BufReader::new(stream).read_line(&mut reply).await?;
                print!("{reply}");
                Ok(())
            }
            _ => bail!("usage: easytier-native-service serve SOCKET UID PORT | request SOCKET"),
        }
    }
}
#[cfg(target_os = "macos")]
fn main() -> anyhow::Result<()> {
    macos::run()
}
#[cfg(not(target_os = "macos"))]
fn main() {
    eprintln!("This helper is for macOS only.");
}
