//! The Windows-specific trust boundary. The SID comes from the process
//! token, never an environment variable, a command argument or Flutter.
use std::{
    ffi::{c_void, OsString},
    io,
    mem::size_of,
    os::windows::{
        ffi::OsStringExt,
        fs::MetadataExt,
        io::{AsRawHandle, FromRawHandle, OwnedHandle},
    },
    path::{Path, PathBuf},
    ptr::null_mut,
};
use tokio::net::windows::named_pipe::{NamedPipeServer, ServerOptions};
use windows_sys::Win32::{
    Foundation::LocalFree,
    Security::{
        Authorization::{
            ConvertSidToStringSidW, ConvertStringSecurityDescriptorToSecurityDescriptorW,
            SDDL_REVISION_1,
        },
        GetTokenInformation, TokenUser, SECURITY_ATTRIBUTES, SECURITY_MAX_SID_SIZE, TOKEN_QUERY,
        TOKEN_USER,
    },
    System::{
        Com::CoTaskMemFree,
        Pipes::GetNamedPipeClientProcessId,
        Threading::{
            GetCurrentProcess, OpenProcess, OpenProcessToken, QueryFullProcessImageNameW,
            PROCESS_QUERY_LIMITED_INFORMATION,
        },
    },
    UI::Shell::{FOLDERID_LocalAppData, SHGetKnownFolderPath},
};

const REPARSE_POINT: u32 = 0x400;

fn denied() -> io::Error {
    io::ErrorKind::PermissionDenied.into()
}

fn sid(process: *mut c_void) -> io::Result<String> {
    let mut raw = null_mut();
    // SAFETY: the handle is an open process (or GetCurrentProcess), and
    // the output slot is live. Only a successful call transfers ownership.
    if unsafe { OpenProcessToken(process, TOKEN_QUERY, &mut raw) } == 0 {
        return Err(io::Error::last_os_error());
    }
    // SAFETY: the successful call above returned a new token.
    let token = unsafe { OwnedHandle::from_raw_handle(raw) };
    // TOKEN_USER followed by its variable length SID, pointer-aligned.
    const WORDS: usize =
        (size_of::<TOKEN_USER>() + SECURITY_MAX_SID_SIZE as usize).div_ceil(size_of::<usize>());
    let mut info = [0usize; WORDS];
    let mut used = 0;
    let mut string = null_mut();
    // SAFETY: Windows fills the given aligned storage before the SID is
    // used. ConvertSidToStringSidW returns a LocalFree-owned UTF-16 string.
    unsafe {
        if GetTokenInformation(
            token.as_raw_handle(),
            TokenUser,
            info.as_mut_ptr().cast(),
            size_of::<[usize; WORDS]>() as u32,
            &mut used,
        ) == 0
            || used < size_of::<TOKEN_USER>() as u32
        {
            return Err(io::Error::last_os_error());
        }
        let user = &*info.as_ptr().cast::<TOKEN_USER>();
        if ConvertSidToStringSidW(user.User.Sid, &mut string) == 0 {
            return Err(io::Error::last_os_error());
        }
        let value = owned_wide(string);
        LocalFree(string.cast());
        value.into_string().map_err(|_| denied())
    }
}

// SAFETY: callers supply a NUL-terminated string allocated by Windows and
// keep it alive for the duration of the copy.
unsafe fn owned_wide(ptr: *const u16) -> OsString {
    let mut len = 0;
    // SAFETY: both allocations in this module are guaranteed NUL terminated.
    unsafe {
        while *ptr.add(len) != 0 {
            len += 1;
        }
        OsString::from_wide(std::slice::from_raw_parts(ptr, len))
    }
}

pub(super) fn workspace() -> io::Result<PathBuf> {
    let mut path = null_mut();
    // SAFETY: ask the shell for the current user's fixed local data folder.
    // The pointer is COM-owned and copied before it is freed.
    let root = unsafe {
        let hr = SHGetKnownFolderPath(&FOLDERID_LocalAppData, 0, null_mut(), &mut path);
        if hr < 0 || path.is_null() {
            CoTaskMemFree(path.cast());
            return Err(denied());
        }
        let value = PathBuf::from(owned_wide(path));
        CoTaskMemFree(path.cast());
        value
    };
    if !root.is_absolute() {
        return Err(denied());
    }
    let mut dir = root;
    for part in ["OnAgents", "Harness"] {
        dir.push(part);
        if let Err(error) = std::fs::create_dir(&dir) {
            if error.kind() != io::ErrorKind::AlreadyExists {
                return Err(error);
            }
        }
        let info = dir.symlink_metadata()?;
        if !info.is_dir() || info.file_attributes() & REPARSE_POINT != 0 {
            return Err(denied());
        }
    }
    Ok(dir)
}

pub(super) struct Endpoint {
    pub pipe: NamedPipeServer,
    client: PathBuf,
    owner: String,
}

impl Endpoint {
    pub fn bind() -> io::Result<Self> {
        let exe = std::env::current_exe()?;
        let client = exe.with_file_name("onagents.exe").canonicalize()?;
        // SAFETY: a pseudo handle for this process does not require closing.
        let owner = sid(unsafe { GetCurrentProcess() })?;
        let name = format!(r"\\.\pipe\dev.looopmax.onagents.harness.v1.{owner}");
        let security = format!("D:P(A;;GA;;;{owner})\0")
            .encode_utf16()
            .collect::<Vec<_>>();
        let mut descriptor = null_mut();
        // SAFETY: the parameter storage and descriptor are valid for the
        // synchronous CreateNamedPipeW call. No inheritable handles.
        let result = unsafe {
            if ConvertStringSecurityDescriptorToSecurityDescriptorW(
                security.as_ptr(),
                SDDL_REVISION_1,
                &mut descriptor,
                null_mut(),
            ) == 0
            {
                return Err(io::Error::last_os_error());
            }
            let mut attributes = SECURITY_ATTRIBUTES {
                nLength: size_of::<SECURITY_ATTRIBUTES>() as u32,
                lpSecurityDescriptor: descriptor,
                bInheritHandle: 0,
            };
            let pipe = ServerOptions::new()
                .first_pipe_instance(true)
                .max_instances(1)
                .reject_remote_clients(true)
                .create_with_security_attributes_raw(
                    name,
                    (&mut attributes as *mut SECURITY_ATTRIBUTES).cast(),
                );
            LocalFree(descriptor);
            pipe
        };
        Ok(Self {
            pipe: result?,
            client,
            owner,
        })
    }

    pub fn authenticate(&self) -> io::Result<()> {
        let mut pid = 0;
        // SAFETY: the named pipe is connected and owned by self.
        if unsafe { GetNamedPipeClientProcessId(self.pipe.as_raw_handle(), &mut pid) } == 0
            || pid == 0
        {
            return Err(denied());
        }
        // SAFETY: query only. Ownership is transferred to OwnedHandle.
        let handle = unsafe { OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid) };
        if handle.is_null() {
            return Err(denied());
        }
        // SAFETY: the non-null handle above is newly opened.
        let process = unsafe { OwnedHandle::from_raw_handle(handle) };
        if sid(process.as_raw_handle())? != self.owner {
            return Err(denied());
        }
        let mut path = vec![0u16; 32768];
        let mut len = path.len() as u32;
        // SAFETY: capacity is in UTF-16 code units and bounded by path.
        if unsafe {
            QueryFullProcessImageNameW(process.as_raw_handle(), 0, path.as_mut_ptr(), &mut len)
        } == 0
        {
            return Err(denied());
        }
        let actual = OsString::from_wide(&path[..len as usize]);
        if Path::new(&actual).canonicalize()? != self.client {
            return Err(denied());
        }
        Ok(())
    }
}
