# MyDropBot

Send text, photos, videos, and files from Windows to Telegram Saved Messages. Telegram supports files up to 2 GB on a free account and 4 GB with Premium.

## Set up Saved Messages

1. Install Python 3.11 or newer for Windows if it is missing.
2. Sign in at [my.telegram.org](https://my.telegram.org). Open **API development tools** and copy your API ID and API hash.
3. On each Windows PC, run `Pair-SavedMessages.cmd`. It installs the Python dependencies in a local virtual environment. Follow the terminal prompts to enter your API credentials, phone number, Telegram login code, and two-step verification password if enabled.

Windows encrypts your Saved Messages session and API credentials for your Windows account in `%LOCALAPPDATA%\MyDropBot`. After pairing, the send commands automatically use Saved Messages. Open **Saved Messages** in Telegram on your phone to find your items. If Telegram revokes the session, rerun the pairing script.

## Set up the bot chat

Windows PCs without a Saved Messages session can still use the Telegram bot chat for files up to 50 MB.

1. Use your existing Telegram bot or create one with [BotFather](https://t.me/BotFather) using `/newbot`.
2. Run `Pair-MyDropBot.cmd`, paste your token into the hidden prompt, and open the printed Telegram link. Tap **Start** and wait for **Paired**.

The pairing prompt stores the bot token encrypted. To supply it from a file, set `TELEGRAM_BOT_TOKEN` in `%LOCALAPPDATA%\MyDropBot\.env`.

## Send from an agent or PowerShell

Run one command from this folder per item. From another folder, use the full path to `Send-ToPhone.ps1`.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Send-ToPhone.ps1 -Message "Preview is ready."
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Send-ToPhone.ps1 -Path "C:\Pictures\Preview.png"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Send-ToPhone.ps1 -Path "C:\Videos\Preview.mp4"
```

MP4s play inline, and eligible JPGs and PNGs display as photos. Add `-AsFile` to upload an original as an attachment or `-Caption` to include a caption. `Open-MyDropBot.cmd` opens Telegram and Codex.
