$ErrorActionPreference = 'Stop'
$configDirectory = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'MyDropBot'
$chatPath = Join-Path $configDirectory 'codex-chat.txt'
$savedMessagesPath = Join-Path $configDirectory 'saved-messages.dpapi'

$codexLink = 'codex://threads/new?path=' + [Uri]::EscapeDataString($PSScriptRoot)
if(Test-Path -LiteralPath $chatPath -PathType Leaf) {
    $chatId = [Guid]::Empty
    if([Guid]::TryParseExact([IO.File]::ReadAllText($chatPath).Trim(), 'D', [ref]$chatId)) { $codexLink = 'codex://threads/' + $chatId }
}

if(Test-Path -LiteralPath $savedMessagesPath -PathType Leaf) {
    try { Start-Process -FilePath 'tg://' }
    catch { Start-Process -FilePath 'https://web.telegram.org/' }
} else { Write-Warning 'Run Pair-SavedMessages.cmd to connect your Telegram account.' }
Start-Process -FilePath $codexLink
