import asyncio
import getpass
import json
import os
from pathlib import Path
import re
import sys
from tempfile import NamedTemporaryFile
import warnings

import win32crypt
from win32cryptcon import CRYPTPROTECT_UI_FORBIDDEN
from telethon import TelegramClient, errors
from telethon.sessions import StringSession
from telethon.tl.types import InputPeerSelf

SESSION_PATH = Path(os.environ["LOCALAPPDATA"]) / "MyDropBot" / "saved-messages.dpapi"
PAIR_COMMAND = "Pair-SavedMessages.cmd"


def save_session(api_id, api_hash, session):
    payload = json.dumps({"api_id": api_id, "api_hash": api_hash, "session": session}).encode("utf-8")
    encrypted = win32crypt.CryptProtectData(payload, "MyDropBot Saved Messages", None, None, None, CRYPTPROTECT_UI_FORBIDDEN)
    SESSION_PATH.parent.mkdir(parents=True, exist_ok=True)
    with NamedTemporaryFile(dir=SESSION_PATH.parent, delete=False) as temporary:
        temporary_path = Path(temporary.name)
    try:
        temporary_path.write_bytes(encrypted)
        temporary_path.replace(SESSION_PATH)
    finally:
        temporary_path.unlink(missing_ok=True)


def load_client():
    try:
        _, payload = win32crypt.CryptUnprotectData(SESSION_PATH.read_bytes(), None, None, None, CRYPTPROTECT_UI_FORBIDDEN)
        config = json.loads(payload)
        return TelegramClient(StringSession(config["session"]), config["api_id"], config["api_hash"], device_model="MyDropBot", receive_updates=False)
    except Exception as error:
        raise RuntimeError(f"Could not read your Saved Messages sign-in. Run {PAIR_COMMAND} under this Windows account.") from error


async def pair():
    if SESSION_PATH.exists() and input("Replace the existing Saved Messages sign-in? [y/N] ").strip().lower() != "y":
        return
    print("Get your API ID and API hash at https://my.telegram.org under API development tools.")
    api_id = input("Telegram API ID: ").strip()
    api_hash = getpass.getpass("Telegram API hash: ").strip()
    if not api_id.isascii() or not api_id.isdecimal() or not 0 < int(api_id) <= 2**31 - 1 or not re.fullmatch(r"[a-fA-F0-9]{32}", api_hash):
        raise RuntimeError("Enter the API ID and API hash from Telegram's API development tools.")
    phone = input("Telegram phone number with country code: ").strip()
    if not re.fullmatch(r"\+[1-9][0-9 ()-]{5,22}", phone):
        raise RuntimeError("Enter your phone number starting with + and the country code.")
    client = TelegramClient(StringSession(), int(api_id), api_hash, device_model="MyDropBot", receive_updates=False)
    try:
        await client.start(phone=phone, code_callback=lambda: getpass.getpass("Telegram login code: ").strip(), password=lambda: getpass.getpass("Telegram two-step verification password: "))
        account = await client.get_me()
        if account is None or account.bot:
            raise RuntimeError("Sign in with the personal Telegram account you use on your phone.")
        save_session(int(api_id), api_hash, client.session.save())
        print("Paired. MyDropBot will send to your Saved Messages.")
    finally:
        await client.disconnect()


async def send(payload):
    client = load_client()
    try:
        await client.connect()
        account = await client.get_me()
        if account is None or account.bot:
            raise RuntimeError(f"Your Telegram sign-in has expired. Run {PAIR_COMMAND} again.")
        saved_messages = InputPeerSelf()
        if "message" in payload:
            sent = await client.send_message(saved_messages, payload["message"], parse_mode=None)
            print(f"Sent a message to Saved Messages (message {sent.id}).")
            return
        path = Path(payload["path"])
        size = path.stat().st_size
        max_parts = 8000 if account.premium else 4000
        if not size:
            raise RuntimeError("The file is empty.")
        if size > max_parts * 512 * 1024:
            limit = "4 GB" if account.premium else "2 GB"
            raise RuntimeError(f"This file exceeds your Telegram account's {limit} upload limit.")
        media_type = payload["mediaType"]
        sent = await client.send_file(saved_messages, str(path), caption=payload["caption"] or "", mime_type=media_type, force_document=media_type == "application/octet-stream", supports_streaming=media_type == "video/mp4", parse_mode=None)
        print(f"Sent {path.name} to Saved Messages (message {sent.id}).")
    finally:
        await client.disconnect()


if __name__ == "__main__":
    warnings.simplefilter("error", getpass.GetPassWarning)
    try:
        if sys.argv[1:] == ["pair"]:
            asyncio.run(pair())
        elif sys.argv[1:] == ["send"]:
            asyncio.run(send(json.loads(sys.stdin.buffer.read().decode("utf-8-sig"))))
        else:
            raise RuntimeError(f"Run Send-ToPhone.ps1 to send, or {PAIR_COMMAND} to sign in.")
    except (KeyboardInterrupt, EOFError):
        sys.exit("Cancelled.")
    except getpass.GetPassWarning:
        sys.exit(f"Run {PAIR_COMMAND} in a Windows terminal to enter credentials securely.")
    except errors.UnauthorizedError:
        sys.exit(f"Telegram could not authorize this session. Run {PAIR_COMMAND} again.")
    except errors.RPCError as error:
        sys.exit(f"Telegram rejected the request. {error}")
    except (OSError, RuntimeError) as error:
        sys.exit(str(error))
