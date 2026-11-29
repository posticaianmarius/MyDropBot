[CmdletBinding(DefaultParameterSetName = 'Send')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Pair')][switch]$Pair,
    [Parameter(Mandatory, ParameterSetName = 'PairSavedMessages')][switch]$PairSavedMessages,
    [Parameter(Mandatory, ParameterSetName = 'Message')][string]$Message,
    [Parameter(Mandatory, Position = 0, ParameterSetName = 'Send')][string]$Path,
    [Parameter(ParameterSetName = 'Send')][string]$Caption,
    [Parameter(ParameterSetName = 'Send')][switch]$AsFile
)

$ErrorActionPreference = 'Stop'
$configDirectory = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'MyDropBot'
$configPath = Join-Path $configDirectory 'telegram.json'
$envPath = Join-Path $configDirectory '.env'
$savedMessagesPath = Join-Path $configDirectory 'saved-messages.dpapi'
$savedMessagesEnvironment = Join-Path $configDirectory 'saved-messages-venv'
$savedMessagesPython = Join-Path $savedMessagesEnvironment 'Scripts\python.exe'
$savedMessagesScript = Join-Path $PSScriptRoot 'send_to_saved_messages.py'
$tokenPattern = '^[0-9]+:[A-Za-z0-9_-]+$'

function Get-TelegramEnvToken {
    if(!(Test-Path -LiteralPath $envPath -PathType Leaf)) { return }
    $token = $null
    foreach($line in [IO.File]::ReadLines($envPath)) {
        if($line -cmatch '^\s*TELEGRAM_BOT_TOKEN\s*=\s*(.*?)\s*$') { $token = $Matches[1] }
    }
    if($token -cmatch '^([''"])(.*)\1$') { $token = $Matches[2] }
    if(!$token) { return }
    if($token -cnotmatch $tokenPattern) { throw 'TELEGRAM_BOT_TOKEN in %LOCALAPPDATA%\MyDropBot\.env must contain a BotFather token.' }
    return $token
}

function Invoke-Telegram($Token, $Method, $Body, [int]$TimeoutSeconds = 25) {
    $timeout = [Threading.CancellationTokenSource]::new([TimeSpan]::FromSeconds($TimeoutSeconds))
    $response = $null
    try {
        try {
            $response = $client.PostAsync("https://api.telegram.org/bot$Token/$Method", $Body, $timeout.Token).GetAwaiter().GetResult()
            $json = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
        } catch {
            if($timeout.IsCancellationRequested) { throw "Telegram timed out during $Method. Check your chat before retrying." }
            throw "Could not reach Telegram during $Method. Check this computer's internet connection."
        }
        try { $payload = ConvertFrom-Json -InputObject $json } catch { throw "Telegram returned an unreadable response during $Method (HTTP $([int]$response.StatusCode))." }
        if(!$response.IsSuccessStatusCode -or !$payload.ok) {
            $description = ([string]$payload.description).Replace($Token, '[redacted]')
            throw "Telegram rejected $Method (HTTP $([int]$response.StatusCode)). $description"
        }
        return $payload.result
    } finally {
        if($null -ne $response) { $response.Dispose() }
        if($null -ne $Body) { $Body.Dispose() }
        $timeout.Dispose()
    }
}

function Connect-Telegram {
    if(Test-Path -LiteralPath $configPath) {
        if((Read-Host 'Replace the existing MyDropBot pairing? [y/N]') -ne 'y') { return }
    }
    $token = Get-TelegramEnvToken
    $secret = $null
    try {
        if(!$token) {
            $secret = Read-Host 'Paste the bot token from BotFather' -AsSecureString
            $token = ([pscredential]::new('telegram', $secret)).GetNetworkCredential().Password.Trim()
            if($token -cnotmatch $tokenPattern) { throw 'The token format is invalid. Copy the full token from BotFather.' }
        }
        $bot = Invoke-Telegram $token 'getMe' $null
        if(!$bot.is_bot -or $bot.username -cnotmatch '^[A-Za-z0-9_]+$' -or [string]$bot.id -cne $token.Split(':')[0]) { throw 'Telegram did not return the expected bot for this token.' }

        $code = [Guid]::NewGuid().ToString('N').Substring(0, 12)
        Write-Host "Open https://t.me/$($bot.username)?start=$code and tap Start."
        Write-Host "On your phone, you can also open @$($bot.username) and send /start $code"
        Write-Host 'Waiting for your Telegram chat for up to 5 minutes.'
        $offset = 0L
        $deadline = [DateTime]::UtcNow.AddMinutes(5)
        do {
            $body = [Net.Http.StringContent]::new(('{"offset":' + $offset + ',"timeout":10,"allowed_updates":["message"]}'), [Text.Encoding]::UTF8, 'application/json')
            $updates = Invoke-Telegram $token 'getUpdates' $body
            foreach($update in $updates) {
                $offset = [Math]::Max($offset, [long]$update.update_id + 1)
                $message = $update.message
                if($message.chat.type -ceq 'private' -and $message.text -ceq "/start $code" -and $message.chat.id -gt 0) {
                    $config = @{ chatId = [long]$message.chat.id; bot = [string]$bot.username; botId = [string]$bot.id }
                    if($null -ne $secret) { $config.token = ConvertFrom-SecureString -SecureString $secret }
                    [void][IO.Directory]::CreateDirectory($configDirectory)
                    $temporaryPath = Join-Path $configDirectory ([Guid]::NewGuid().ToString('N') + '.tmp')
                    try {
                        [IO.File]::WriteAllText($temporaryPath, (ConvertTo-Json -InputObject $config -Compress))
                        if([IO.File]::Exists($configPath)) { [IO.File]::Replace($temporaryPath, $configPath, [NullString]::Value) }
                        else { [IO.File]::Move($temporaryPath, $configPath) }
                    } finally { [IO.File]::Delete($temporaryPath) }
                    Write-Host "Paired with @$($bot.username). MyDropBot is ready to send files to your chat."
                    return
                }
            }
        } while([DateTime]::UtcNow -lt $deadline)
        throw 'Pairing timed out. Run pairing again and use the new Telegram code.'
    } finally { if($null -ne $secret) { $secret.Dispose() } }
}

function Get-TelegramDestination {
    if(!(Test-Path -LiteralPath $configPath -PathType Leaf)) { throw 'MyDropBot is not paired. Run Pair-SavedMessages.cmd for Saved Messages or Pair-MyDropBot.cmd for the bot.' }
    $token = Get-TelegramEnvToken
    $savedToken = $null
    try {
        $config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
        $chatId = [long]$config.chatId
        $botId = [string]$config.botId
        if($config.token -and (!$token -or !$botId)) {
            $secret = ConvertTo-SecureString -String $config.token
            try { $savedToken = ([pscredential]::new('telegram', $secret)).GetNetworkCredential().Password.Trim() }
            finally { $secret.Dispose() }
        }
        if(!$botId -and $savedToken -cmatch $tokenPattern) { $botId = $savedToken.Split(':')[0] }
        if($chatId -le 0 -or $botId -cnotmatch '^[0-9]+$') { throw 'Invalid pairing.' }
    } catch { throw 'Could not read the saved pairing. Run Pair-MyDropBot.cmd again under this Windows account.' }
    if(!$token) { $token = $savedToken }
    if($token -cnotmatch $tokenPattern) { throw 'Set TELEGRAM_BOT_TOKEN in %LOCALAPPDATA%\MyDropBot\.env or run Pair-MyDropBot.cmd to store the token securely.' }
    if($token.Split(':')[0] -cne $botId) { throw 'This token belongs to a different bot. Use a token for your paired bot or run Pair-MyDropBot.cmd again.' }
    return @{ token = $token; chatId = $chatId }
}

function Send-TelegramMessage {
    if([string]::IsNullOrWhiteSpace($Message)) { throw 'Enter a message to send.' }
    $destination = Get-TelegramDestination
    $json = ConvertTo-Json -InputObject @{ chat_id = $destination.chatId; text = $Message } -Compress
    $body = [Net.Http.StringContent]::new($json, [Text.Encoding]::UTF8, 'application/json')
    $sent = Invoke-Telegram $destination.token 'sendMessage' $body
    Write-Output "Sent a message to your Telegram chat (message $($sent.message_id))."
}

function Get-TelegramPhotoMediaType($Stream) {
    if($Stream.Length -gt 10MB) { return }
    $image = $null
    try {
        Add-Type -AssemblyName System.Drawing
        $image = [Drawing.Image]::FromStream($Stream, $false, $false)
        if($image.Width + $image.Height -gt 10000 -or [Math]::Max($image.Width, $image.Height) -gt 20 * [Math]::Min($image.Width, $image.Height)) { return }
        if($image.RawFormat.Guid -eq [Drawing.Imaging.ImageFormat]::Png.Guid) { return 'image/png' }
        if($image.RawFormat.Guid -eq [Drawing.Imaging.ImageFormat]::Jpeg.Guid) { return 'image/jpeg' }
    } catch { return }
    finally {
        if($null -ne $image) { $image.Dispose() }
        $Stream.Position = 0
    }
}

function Get-TelegramFileMediaType($File, $Stream) {
    if(!$AsFile -and $File.Extension -ieq '.mp4') { return 'video/mp4' }
    if(!$AsFile -and $File.Extension -in '.jpg', '.jpeg', '.png') {
        $photoMediaType = Get-TelegramPhotoMediaType $Stream
        if($photoMediaType) { return $photoMediaType }
    }
    return 'application/octet-stream'
}

function Connect-SavedMessages {
    if(!(Test-Path -LiteralPath $savedMessagesPython -PathType Leaf)) {
        if(Get-Command py.exe -ErrorAction SilentlyContinue) { & py.exe -3 -m venv $savedMessagesEnvironment }
        elseif(Get-Command python.exe -ErrorAction SilentlyContinue) { & python.exe -m venv $savedMessagesEnvironment }
        else { throw 'Install Python 3.11 or newer for Windows, then rerun Pair-SavedMessages.cmd.' }
        if($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $savedMessagesPython -PathType Leaf)) { throw 'Could not create the Saved Messages Python environment.' }
    }
    & $savedMessagesPython -m pip --disable-pip-version-check install -r (Join-Path $PSScriptRoot 'requirements-saved-messages.txt')
    if($LASTEXITCODE -ne 0) { throw 'Could not install the Saved Messages dependencies.' }
    & $savedMessagesPython -X utf8 -u $savedMessagesScript pair
    if($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

function Send-SavedMessages {
    if(!(Test-Path -LiteralPath $savedMessagesPython -PathType Leaf)) { throw 'The Saved Messages Python environment is missing. Run Pair-SavedMessages.cmd to restore it.' }
    $previousEncoding = $OutputEncoding
    $stream = $null
    try {
        if($PSCmdlet.ParameterSetName -eq 'Message') {
            if([string]::IsNullOrWhiteSpace($Message)) { throw 'Enter a message to send.' }
            $payload = @{ message = $Message }
        } else {
            $file = Get-Item -LiteralPath $Path
            if($file -isnot [IO.FileInfo]) { throw 'Choose a file to send.' }
            $stream = $file.OpenRead()
            if($stream.Length -eq 0) { throw 'The file is empty.' }
            $payload = @{ path = $file.FullName; caption = $Caption; mediaType = (Get-TelegramFileMediaType $file $stream) }
        }
        $OutputEncoding = [Text.UTF8Encoding]::new($false)
        ConvertTo-Json -InputObject $payload -Compress | & $savedMessagesPython -X utf8 -u $savedMessagesScript send
        if($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    } finally {
        $OutputEncoding = $previousEncoding
        if($null -ne $stream) { $stream.Dispose() }
    }
}

function Send-TelegramFile {
    $file = Get-Item -LiteralPath $Path
    if($file -isnot [IO.FileInfo]) { throw 'Choose a file to send.' }
    $destination = Get-TelegramDestination
    $stream = $file.OpenRead()
    try {
        if($stream.Length -eq 0) { throw 'The file is empty.' }
        if($stream.Length -gt 50MB) { throw 'Telegram bot uploads are limited to 50 MB. Choose a smaller file or render a smaller video preview.' }
        $field = 'document'
        $method = 'sendDocument'
        $mediaType = Get-TelegramFileMediaType $file $stream
        if($mediaType -eq 'video/mp4') {
            $field = 'video'
            $method = 'sendVideo'
        } elseif($mediaType -in 'image/jpeg', 'image/png') {
            $field = 'photo'
            $method = 'sendPhoto'
        }
        $body = [Net.Http.MultipartFormDataContent]::new()
        try {
            $body.Add([Net.Http.StringContent]::new([string]$destination.chatId), 'chat_id')
            if($Caption) { $body.Add([Net.Http.StringContent]::new($Caption), 'caption') }
            if($field -eq 'video') { $body.Add([Net.Http.StringContent]::new('true'), 'supports_streaming') }
            $upload = [Net.Http.StreamContent]::new($stream)
            try {
                $upload.Headers.ContentType = [Net.Http.Headers.MediaTypeHeaderValue]::new($mediaType)
                $body.Add($upload, $field, $file.Name)
                $sent = Invoke-Telegram $destination.token $method $body 600
            } finally { $upload.Dispose() }
        } finally { $body.Dispose() }
    } finally { $stream.Dispose() }
    Write-Output "Sent $($file.Name) to your Telegram chat (message $($sent.message_id))."
}

$client = $null
try {
    if($PairSavedMessages) { Connect-SavedMessages; return }
    if(!$Pair -and (Test-Path -LiteralPath $savedMessagesPath -PathType Leaf)) { Send-SavedMessages; return }
    Import-Module (Join-Path $PSHOME 'Modules\Microsoft.PowerShell.Security\Microsoft.PowerShell.Security.psd1')
    Add-Type -AssemblyName System.Net.Http
    $handler = [Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect = $false
    $client = [Net.Http.HttpClient]::new($handler)
    $client.Timeout = [Threading.Timeout]::InfiniteTimeSpan
    if($Pair) { Connect-Telegram }
    elseif($PSCmdlet.ParameterSetName -eq 'Message') { Send-TelegramMessage }
    else { Send-TelegramFile }
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
} finally { if($null -ne $client) { $client.Dispose() } }
