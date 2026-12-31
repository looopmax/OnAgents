use crate::error::{err, Result, UpdateError};
use crate::job::{Job, LastUpdateRecord};
use crate::util::{now_unix, write_json_atomic};
use std::ffi::c_void;
use std::fs::{self, OpenOptions};
use std::os::windows::ffi::OsStrExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use windows_sys::Win32::Foundation::{CloseHandle, WAIT_OBJECT_0};
use windows_sys::Win32::Security::Cryptography::{
    CertCloseStore, CertFreeCertificateContext, CertGetCertificateContextProperty,
    CertGetSubjectCertificateFromStore, CryptMsgClose, CryptMsgGetParam, CryptQueryObject,
    CERT_CLOSE_STORE_FORCE_FLAG, CERT_CONTEXT, CERT_INFO,
    CERT_QUERY_CONTENT_FLAG_PKCS7_SIGNED_EMBED, CERT_QUERY_FORMAT_FLAG_BINARY,
    CERT_QUERY_OBJECT_FILE, CERT_SHA1_HASH_PROP_ID, CERT_SHA256_HASH_PROP_ID,
    CMSG_SIGNER_CERT_INFO_PARAM, PKCS_7_ASN_ENCODING, X509_ASN_ENCODING,
};
use windows_sys::Win32::Security::WinTrust::{
    WinVerifyTrust, WINTRUST_ACTION_GENERIC_VERIFY_V2, WINTRUST_DATA, WINTRUST_DATA_0,
    WINTRUST_FILE_INFO, WTD_CHOICE_FILE, WTD_REVOKE_NONE, WTD_STATEACTION_IGNORE,
    WTD_UICONTEXT_EXECUTE, WTD_UI_NONE,
};
use windows_sys::Win32::System::Threading::{
    OpenProcess, WaitForSingleObject, PROCESS_SYNCHRONIZE,
};

fn normalize_thumbprint(s: &str) -> String {
    s.chars()
        .filter(|c| *c != ' ' && *c != ':')
        .flat_map(|c| c.to_lowercase())
        .collect()
}

fn cert_prop_hex(cert: *const CERT_CONTEXT, prop: u32) -> Option<String> {
    unsafe {
        let mut size = 0u32;
        if CertGetCertificateContextProperty(cert, prop, std::ptr::null_mut(), &mut size) == 0
            || size == 0
        {
            return None;
        }
        let mut buf = vec![0u8; size as usize];
        if CertGetCertificateContextProperty(cert, prop, buf.as_mut_ptr() as *mut c_void, &mut size)
            == 0
        {
            return None;
        }
        buf.truncate(size as usize);
        Some(crate::util::hex_encode(&buf))
    }
}

pub fn verify_authenticode(path: &Path, allowed_thumbprints: &[String]) -> Result<()> {
    let wide: Vec<u16> = path.as_os_str().encode_wide().chain(Some(0)).collect();
    unsafe {
        let mut file_info = WINTRUST_FILE_INFO {
            cbStruct: std::mem::size_of::<WINTRUST_FILE_INFO>() as u32,
            pcwszFilePath: wide.as_ptr(),
            hFile: std::ptr::null_mut(),
            pgKnownSubject: std::ptr::null_mut(),
        };
        let mut data = WINTRUST_DATA {
            cbStruct: std::mem::size_of::<WINTRUST_DATA>() as u32,
            dwUIChoice: WTD_UI_NONE,
            fdwRevocationChecks: WTD_REVOKE_NONE,
            dwUnionChoice: WTD_CHOICE_FILE,
            dwStateAction: WTD_STATEACTION_IGNORE,
            dwUIContext: WTD_UICONTEXT_EXECUTE,
            Anonymous: WINTRUST_DATA_0 {
                pFile: &mut file_info,
            },
            ..Default::default()
        };
        let mut action = WINTRUST_ACTION_GENERIC_VERIFY_V2;
        let rc = WinVerifyTrust(
            std::ptr::null_mut(),
            &mut action,
            &mut data as *mut WINTRUST_DATA as *mut c_void,
        );
        if rc != 0 {
            return err(
                "signature_invalid",
                format!("WinVerifyTrust failed with code {rc}"),
            );
        }

        let mut store: *mut c_void = std::ptr::null_mut();
        let mut msg: *mut c_void = std::ptr::null_mut();
        let mut encoding = 0u32;
        let mut content_type = 0u32;
        let mut format_type = 0u32;
        let ok = CryptQueryObject(
            CERT_QUERY_OBJECT_FILE,
            wide.as_ptr() as *const c_void,
            CERT_QUERY_CONTENT_FLAG_PKCS7_SIGNED_EMBED,
            CERT_QUERY_FORMAT_FLAG_BINARY,
            0,
            &mut encoding,
            &mut content_type,
            &mut format_type,
            &mut store,
            &mut msg,
            std::ptr::null_mut(),
        );
        if ok == 0 || msg.is_null() {
            if !msg.is_null() {
                CryptMsgClose(msg);
            }
            if !store.is_null() {
                CertCloseStore(store, CERT_CLOSE_STORE_FORCE_FLAG);
            }
            return err("signature_invalid", "no PKCS#7 signature found in file");
        }

        let hashes = (|| -> Vec<String> {
            let mut size = 0u32;
            if CryptMsgGetParam(
                msg,
                CMSG_SIGNER_CERT_INFO_PARAM,
                0,
                std::ptr::null_mut(),
                &mut size,
            ) == 0
                || size < std::mem::size_of::<CERT_INFO>() as u32
            {
                return Vec::new();
            }
            let mut cert_info: CERT_INFO = std::mem::zeroed();
            if CryptMsgGetParam(
                msg,
                CMSG_SIGNER_CERT_INFO_PARAM,
                0,
                &mut cert_info as *mut CERT_INFO as *mut c_void,
                &mut size,
            ) == 0
            {
                return Vec::new();
            }
            let cert = CertGetSubjectCertificateFromStore(
                store,
                X509_ASN_ENCODING | PKCS_7_ASN_ENCODING,
                &cert_info,
            );
            if cert.is_null() {
                return Vec::new();
            }
            let mut list = Vec::new();
            for prop in [CERT_SHA1_HASH_PROP_ID, CERT_SHA256_HASH_PROP_ID] {
                if let Some(h) = cert_prop_hex(cert, prop) {
                    list.push(h);
                }
            }
            CertFreeCertificateContext(cert);
            list
        })();

        CryptMsgClose(msg);
        if !store.is_null() {
            CertCloseStore(store, CERT_CLOSE_STORE_FORCE_FLAG);
        }

        if !allowed_thumbprints.is_empty() {
            let wanted: Vec<String> = allowed_thumbprints
                .iter()
                .map(|s| normalize_thumbprint(s))
                .collect();
            if !hashes.iter().any(|h| wanted.contains(h)) {
                return err(
                    "thumbprint_mismatch",
                    "signer certificate thumbprint not allowed",
                );
            }
        }
        Ok(())
    }
}

fn wait_for_parent(pid: u32) -> Result<()> {
    if pid == 0 {
        return err("parent_timeout", "invalid parent pid");
    }
    unsafe {
        let h = OpenProcess(PROCESS_SYNCHRONIZE, 0, pid);
        if h.is_null() {
            return Ok(());
        }
        let rc = WaitForSingleObject(h, 120_000);
        CloseHandle(h);
        if rc == WAIT_OBJECT_0 {
            return Ok(());
        }
        err(
            "parent_timeout",
            "timed out waiting for parent process exit",
        )
    }
}

fn default_install_dir() -> PathBuf {
    std::env::var_os("LOCALAPPDATA")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(r"C:\Program Files"))
        .join("Programs")
        .join("OnAgents")
}

fn run_inno(package: &Path, install_root: &str) -> std::io::Result<std::process::ExitStatus> {
    let mut cmd = Command::new(package);
    cmd.args(["/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART", "/SP-"]);
    if !install_root.is_empty() {
        cmd.arg(format!("/DIR={}", install_root));
    }
    cmd.stdin(Stdio::null()).status()
}

pub fn run_windows_job(job: &Job, verify_only: bool) -> Result<Option<&'static str>> {
    verify_authenticode(Path::new(&job.package_path), &job.allowed_thumbprints)?;
    if verify_only {
        return Ok(None);
    }

    wait_for_parent(job.parent_pid)?;
    let install_dir = if job.install_root.is_empty() {
        default_install_dir()
    } else {
        PathBuf::from(&job.install_root)
    };
    let host_exe = install_dir.join("onagents-host.exe");
    if host_exe.exists()
        && OpenOptions::new()
            .read(true)
            .write(true)
            .open(&host_exe)
            .is_err()
    {
        return err("host_busy", "onagents-host.exe is still in use");
    }

    let installer = run_inno(Path::new(&job.package_path), &job.install_root);
    let exe_ok = install_dir.join("onagents.exe").is_file();
    let install_ok = matches!(&installer, Ok(s) if s.success()) && exe_ok;
    if install_ok {
        return Ok(None);
    }

    let orig_reason: &'static str = match &installer {
        Ok(s) if s.success() => "missing_installed_exe",
        Ok(_) => "installer_failed",
        Err(_) => "installer_spawn_failed",
    };

    let prev_pkg = PathBuf::from(&job.previous_package_path);
    if !job.previous_package_path.is_empty()
        && prev_pkg.is_file()
        && verify_authenticode(&prev_pkg, &[]).is_ok()
    {
        if let Ok(st) = run_inno(&prev_pkg, &job.install_root) {
            if st.success() {
                let old_exe = install_dir.join("onagents.exe");
                if old_exe.is_file() {
                    let _ = Command::new(&old_exe)
                        .stdin(Stdio::null())
                        .stdout(Stdio::null())
                        .stderr(Stdio::null())
                        .spawn();
                    let rec = LastUpdateRecord {
                        from_build: job.from_build,
                        to_build: job.to_build,
                        target: job.target.clone(),
                        status: "rolledBack".to_string(),
                        reason_code: orig_reason.to_string(),
                        timestamp: now_unix(),
                    };
                    write_json_atomic(
                        &Path::new(&job.updates_root).join("last-update.json"),
                        &rec,
                    )?;
                    return Ok(Some("rolledBack"));
                }
            }
        }
    }

    err(
        orig_reason,
        "installer failed and automatic rollback did not complete",
    )
}

pub fn rollback_windows(_root: &Path, _updates_root: &Path) -> Result<()> {
    err(
        "unsupported_target",
        "Windows rollback is handled via previousPackagePath",
    )
}
