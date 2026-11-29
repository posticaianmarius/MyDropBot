# MyDropBot

Send text, photos, videos, and files from Windows to Telegram Saved Messages. Telegram supports files up to 2 GB on a free account and 4 GB with Premium.

## Set up Saved Messages

1. Install Python 3.11 or newer for Windows if it is missing.
2. Sign in at [my.telegram.org](https://my.telegram.org). Open **API development tools** and copy your API ID and API hash.
3. On each Windows PC, run `Pair-SavedMessages.cmd`. It installs the Python dependencies in a local virtual environment. Follow the terminal prompts to enter your API credentials, phone number, Telegram login code, and two-step verification password if enabled.

Windows encrypts your Telegram session and API credentials in `%LOCALAPPDATA%\MyDropBot\saved-messages.dpapi` for your Windows account. The session survives restarts. If Telegram ends the session, run the pairing script again.

## Send from an agent or PowerShell

Run one command from this folder per item. From another folder, use the full path to `Send-ToPhone.ps1`.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Send-ToPhone.ps1 -Message "Preview is ready."
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Send-ToPhone.ps1 -Path "C:\Pictures\Preview.png"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Send-ToPhone.ps1 -Path "C:\Videos\Preview.mp4"
```

MP4s play inline, and eligible JPGs and PNGs display as photos. Add `-AsFile` to upload an original as an attachment or `-Caption` to include a caption. `Open-MyDropBot.cmd` opens Telegram and Codex.
