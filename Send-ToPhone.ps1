[CmdletBinding(DefaultParameterSetName = 'Send')]
param(
    [Parameter(Mandatory, ParameterSetName = 'PairSavedMessages')][switch]$PairSavedMessages,
    [Parameter(Mandatory, ParameterSetName = 'Message')][string]$Message,
    [Parameter(Mandatory, Position = 0, ParameterSetName = 'Send')][string]$Path,
    [Parameter(ParameterSetName = 'Send')][string]$Caption,
    [Parameter(ParameterSetName = 'Send')][switch]$AsFile
)

$ErrorActionPreference = 'Stop'
$configDirectory = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'MyDropBot'
$savedMessagesPath = Join-Path $configDirectory 'saved-messages.dpapi'
$pythonEnvironment = Join-Path $configDirectory 'saved-messages-venv'
$python = Join-Path $pythonEnvironment 'Scripts\python.exe'
$sender = Join-Path $PSScriptRoot 'send_to_saved_messages.py'

function Connect-SavedMessages {
    if(!(Test-Path -LiteralPath $python -PathType Leaf)) {
        if(Get-Command py.exe -ErrorAction SilentlyContinue) { & py.exe -3 -m venv $pythonEnvironment }
        elseif(Get-Command python.exe -ErrorAction SilentlyContinue) { & python.exe -m venv $pythonEnvironment }
        else { throw 'Install Python 3.11 or newer for Windows, then rerun Pair-SavedMessages.cmd.' }
        if($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $python -PathType Leaf)) { throw 'Could not create the Saved Messages Python environment.' }
    }
    & $python -m pip --disable-pip-version-check install -r (Join-Path $PSScriptRoot 'requirements-saved-messages.txt')
    if($LASTEXITCODE -ne 0) { throw 'Could not install the Saved Messages dependencies.' }
    & $python -X utf8 -u $sender pair
    if($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

function Get-FileMediaType($File, $Stream, [bool]$SendAsFile) {
    $documentType = 'application/octet-stream'
    if($SendAsFile) { return $documentType }
    if($File.Extension -ieq '.mp4') { return 'video/mp4' }
    if($File.Extension -notin '.jpg', '.jpeg', '.png' -or $Stream.Length -gt 10MB) { return $documentType }
    $image = $null
    try {
        Add-Type -AssemblyName System.Drawing
        $image = [Drawing.Image]::FromStream($Stream, $false, $false)
        if($image.Width + $image.Height -gt 10000 -or [Math]::Max($image.Width, $image.Height) -gt 20 * [Math]::Min($image.Width, $image.Height)) { return $documentType }
        if($image.RawFormat.Guid -eq [Drawing.Imaging.ImageFormat]::Png.Guid) { return 'image/png' }
        if($image.RawFormat.Guid -eq [Drawing.Imaging.ImageFormat]::Jpeg.Guid) { return 'image/jpeg' }
    } catch { return $documentType }
    finally { if($null -ne $image) { $image.Dispose() } }
    return $documentType
}

function Send-SavedMessages {
    if(!(Test-Path -LiteralPath $savedMessagesPath -PathType Leaf)) { throw 'Run Pair-SavedMessages.cmd to connect your Telegram account.' }
    if(!(Test-Path -LiteralPath $python -PathType Leaf)) { throw 'The Saved Messages Python environment is missing. Run Pair-SavedMessages.cmd to restore it.' }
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
            $payload = @{ path = $file.FullName; caption = $Caption; mediaType = (Get-FileMediaType $file $stream $AsFile.IsPresent) }
        }
        $OutputEncoding = [Text.UTF8Encoding]::new($false)
        ConvertTo-Json -InputObject $payload -Compress | & $python -X utf8 -u $sender send
        if($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    } finally {
        $OutputEncoding = $previousEncoding
        if($null -ne $stream) { $stream.Dispose() }
    }
}

try {
    if($PairSavedMessages) { Connect-SavedMessages }
    else { Send-SavedMessages }
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
