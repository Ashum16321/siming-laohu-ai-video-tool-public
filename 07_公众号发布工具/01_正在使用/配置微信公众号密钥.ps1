$ErrorActionPreference = "Stop"

$secretPointer = [IntPtr]::Zero
$plainSecret = $null
$secureSecret = $null

try {
    Write-Host ""
    Write-Host "微信公众号开发密钥配置" -ForegroundColor Cyan
    Write-Host "----------------------------------------"
    Write-Host "本工具会把 WECHAT_APPID 和 WECHAT_SECRET 保存到当前 Windows" -ForegroundColor Yellow
    Write-Host "用户的环境变量中。Windows 用户环境变量是明文存储，当前用户运行的" -ForegroundColor Yellow
    Write-Host "程序可以读取。请只在您自己的可信电脑上配置，不要截图或转发密钥。" -ForegroundColor Yellow
    Write-Host "密钥不会显示在屏幕上，也不会写入本工具目录或 GitHub 仓库。" -ForegroundColor Yellow
    Write-Host ""

    $appId = (Read-Host "请输入微信公众号 AppID（通常以 wx 开头）").Trim()
    if ([string]::IsNullOrWhiteSpace($appId)) {
        throw "AppID 不能为空。"
    }
    if ($appId -notmatch '^wx[0-9A-Za-z]+$') {
        throw "AppID 格式看起来不正确：通常以 wx 开头，后面只包含字母和数字。"
    }

    $secureSecret = Read-Host "请粘贴 AppSecret（输入内容不会显示）" -AsSecureString
    $secretPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureSecret)
    $plainSecret = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($secretPointer)
    if ($null -eq $plainSecret) {
        throw "未能读取 AppSecret。"
    }
    $plainSecret = $plainSecret.Trim()
    if ([string]::IsNullOrWhiteSpace($plainSecret)) {
        throw "AppSecret 不能为空。"
    }
    if ($plainSecret.Length -ne 32) {
        throw "AppSecret 通常为 32 位；当前输入为 $($plainSecret.Length) 位，请重新核对。"
    }

    [Environment]::SetEnvironmentVariable(
        "WECHAT_APPID",
        $appId,
        [EnvironmentVariableTarget]::User
    )
    [Environment]::SetEnvironmentVariable(
        "WECHAT_SECRET",
        $plainSecret,
        [EnvironmentVariableTarget]::User
    )

    $savedAppId = [Environment]::GetEnvironmentVariable(
        "WECHAT_APPID",
        [EnvironmentVariableTarget]::User
    )
    $savedSecret = [Environment]::GetEnvironmentVariable(
        "WECHAT_SECRET",
        [EnvironmentVariableTarget]::User
    )
    if ($savedAppId -ne $appId -or $savedSecret -ne $plainSecret) {
        throw "写入后校验失败，环境变量没有正确保存。"
    }

    Write-Host ""
    Write-Host "配置成功。" -ForegroundColor Green
    Write-Host "请关闭已经打开的 Codex、PowerShell 或命令提示符窗口后重新打开，" -ForegroundColor Green
    Write-Host "让新环境变量生效。无需再次把密钥发到聊天窗口。" -ForegroundColor Green
    exit 0
}
catch {
    Write-Host ""
    Write-Host ("配置失败：" + $_.Exception.Message) -ForegroundColor Red
    exit 1
}
finally {
    if ($secretPointer -ne [IntPtr]::Zero) {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($secretPointer)
    }
    $plainSecret = $null
    $secureSecret = $null
}
