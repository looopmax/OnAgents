//! Fixed recovery hints shared by the model adapter and private chat storage.
//! Never return text copied from a provider, its request, or the environment.

use crate::wire::AgentTuning;

pub const INSTALL: &str = "请先在本机安装并验证模型。";
pub const CONFIGURE: &str = "请先在「模型设置」中填写完整的接口地址与模型名称。";
pub const CONNECT: &str = "无法连接模型接口，请检查地址与网络后重试。";
pub const TIMEOUT: &str = "模型接口请求超时，请稍后重试或调整超时设置。";
pub const INTERRUPTED: &str = "模型响应中断，请检查网络后重试。";
pub const REDIRECT: &str = "已阻止重定向。请核实模型接口的最终地址。";
pub const RATE_LIMIT: &str = "模型接口返回 HTTP 429。模型接口限流，请稍后重试或查看服务额度。";
pub const UNAUTHORIZED: &str = "模型接口返回 HTTP 401。鉴权失败，请检查密钥与模型访问权限。";
pub const FORBIDDEN: &str = "模型接口返回 HTTP 403。鉴权失败，请检查密钥与模型访问权限。";
pub const NOT_FOUND: &str = "模型接口返回 HTTP 404。未找到模型接口，请核对地址与模型名称。";

/// Only exact, static explanations may be shown to the local owner.
/// Groups and remote senders must still receive a generic failure.
pub fn private_chat(error: &str) -> bool {
    matches!(
        error,
        AgentTuning::INPUT_LIMIT
            | AgentTuning::OUTPUT_LIMIT
            | INSTALL
            | CONFIGURE
            | CONNECT
            | TIMEOUT
            | INTERRUPTED
            | REDIRECT
            | RATE_LIMIT
            | UNAUTHORIZED
            | FORBIDDEN
            | NOT_FOUND
    )
}
