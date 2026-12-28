"""Email verification templates. All inserted values are escaped."""
from html import escape


def verification_email(code: str) -> tuple[str, str]:
    safe = escape(code)
    text = (
        f"Your Artisan Quote code is {code}.\n"
        "It expires in 5 minutes. If you did not request this, ignore this email.\n"
    )
    html = f"""<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"></head>
<body style="margin:0;background:#f2f7f3;font-family:Arial,sans-serif;color:#123327">
<main style="max-width:520px;margin:36px auto;background:#fff;border-radius:18px;padding:36px;border:1px solid #dbe8de">
<div style="font-size:15px;font-weight:700;color:#087b45">ARTISAN QUOTE</div>
<h1 style="font-size:27px;margin:30px 0 12px">Verify your email</h1>
<p style="font-size:16px;line-height:1.6">Use this code to continue in Artisan Quote:</p>
<div style="background:#e5f7e9;border-radius:12px;padding:20px;text-align:center;letter-spacing:10px;font-size:32px;font-weight:700;color:#06452b">{safe}</div>
<p style="font-size:14px;line-height:1.6;color:#506458">This code expires in 5 minutes. If you did not request it, ignore this email.</p>
<hr style="border:0;border-top:1px solid #dbe8de;margin-top:30px">
<p style="font-size:12px;color:#506458">Artisan Quote · Support: uplix28@gmail.com</p>
</main></body></html>"""
    return html, text


def reset_email(url: str) -> tuple[str, str]:
    safe = escape(url, quote=True)
    text = (f"Reset your Artisan Quote password: {url}\n"
            "This link expires in 30 minutes and works once. If you did not request it, ignore this email.\n")
    html = f"""<!doctype html><html lang="en"><head><meta charset="utf-8"></head>
<body style="margin:0;background:#f2f7f3;font-family:Arial,sans-serif;color:#123327">
<main style="max-width:520px;margin:36px auto;background:#fff;border-radius:18px;padding:36px;border:1px solid #dbe8de">
<div style="font-size:15px;font-weight:700;color:#087b45">ARTISAN QUOTE</div>
<h1 style="font-size:27px;margin:30px 0 12px">Reset your password</h1>
<p style="font-size:16px;line-height:1.6">Use this link to choose a new password:</p>
<p><a href="{safe}" style="display:inline-block;background:#087b45;color:white;padding:14px 22px;border-radius:9px;text-decoration:none;font-weight:bold">Reset password</a></p>
<p style="font-size:14px;line-height:1.6;color:#506458">This link expires in 30 minutes and works once. If you did not request it, ignore this email.</p>
</main></body></html>"""
    return html, text
