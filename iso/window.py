#!/usr/bin/python3
# Test only: goes through the installer in its real window, as a French person would: language
# and keyboard were chosen in the first window of the stick and have to count everywhere.
# Firefox is asked over its own test connection (Marionette) to press and to type.
#   window.py <password of the disk> <password of the person>
import base64
import json
import os
import socket
import subprocess
import sys
import time

DISK, PERSON = sys.argv[1:3]
SLOWEST = 0.0


class Window:
    def __init__(self):
        for _ in range(60):
            try:
                self.s = socket.create_connection(("127.0.0.1", 2828), 5)
                break
            except OSError:
                time.sleep(2)
        else:
            sys.exit("Firefox does not listen")
        self.s.settimeout(90)
        self.buf, self.n = b"", 0
        self.read()
        self.ask("WebDriver:NewSession", {})

    def read(self):
        while b":" not in self.buf:
            self.more()
        size, self.buf = self.buf.split(b":", 1)
        while len(self.buf) < int(size):
            self.more()
        text, self.buf = self.buf[:int(size)], self.buf[int(size):]
        return json.loads(text)

    def more(self):
        got = self.s.recv(1 << 16)
        if not got:
            raise OSError("Firefox closed")
        self.buf += got

    def ask(self, name, args):
        global SLOWEST
        self.n += 1
        text = json.dumps([0, self.n, name, args])
        start = time.time()
        self.s.sendall(f"{len(text.encode())}:{text}".encode())
        while True:
            answer = self.read()
            if answer[1] == self.n:
                break
        SLOWEST = max(SLOWEST, time.time() - start)
        if answer[2]:
            raise RuntimeError(answer[2]["message"])
        return answer[3]

    def js(self, script, *args):
        return self.ask("WebDriver:ExecuteScript", {"script": script, "args": list(args)})["value"]

    def element(self, css):
        found = self.ask("WebDriver:FindElement", {"using": "css selector", "value": css})["value"]
        return next(iter(found.values()))

    def there(self, css):
        return self.js("const e = document.querySelector(arguments[0]); return !!e && e.getClientRects().length > 0", css)

    def click(self, css):
        self.ask("WebDriver:ElementClick", {"id": self.element(css)})

    def type(self, css, text):
        self.ask("WebDriver:ElementSendKeys", {"id": self.element(css), "text": text})

    def wait(self, css, seconds=60):
        for _ in range(seconds * 2):
            if self.there(css):
                return
            time.sleep(0.5)
        raise RuntimeError(f"{css} does not come. On the page: " + self.text())

    def text(self):
        return " | ".join(self.js("return document.body.innerText").split("\n"))[:1500]

    def picture(self, name):
        with open(f"/tmp/{name}.png", "wb") as f:
            f.write(base64.b64decode(self.ask("WebDriver:TakeScreenshot", {"full": False})["value"]))
        print(f"ISOTEST SCREEN {name}", flush=True)
        time.sleep(8)


    def keys(self, css, mark, wanted):
        """Real keys of the machine's keyboard (test.sh presses them), to see which layout counts."""
        self.js("document.querySelector(arguments[0]).focus()", css)
        print(f"ISOTEST TYPE {mark}", flush=True)
        for _ in range(60):
            time.sleep(0.5)
            got = self.js("return document.querySelector(arguments[0]).value", css)
            if len(got) >= len(wanted):
                break
        if got != wanted:
            raise RuntimeError(f"the keyboard does not follow the language: {got} instead of {wanted}")


def page(w):
    return w.js("const e = document.querySelector('.pf-m-current[id], [id].pf-m-current'); return e ? e.id : ''")


NEXT = "#installation-next-btn"
READY = NEXT + ":not([aria-disabled=true]):not([disabled])"


def main():
    w = Window()
    w.wait(NEXT, 180)
    seen = []
    for _ in range(12):
        time.sleep(2)
        now = page(w)
        print("page:", now or "?", flush=True)
        if now in seen:
            raise RuntimeError(f"the installer stays on {now}: " + w.text())
        seen.append(now)
        if "language" in now:
            # Chosen in the first window of the stick already; here it only has to be right.
            for _ in range(40):
                language = w.js("return document.documentElement.lang")
                keyboard = w.js("return document.querySelector('#anaconda-screen-language-selected-keyboards')?.innerText ?? ''")
                if language.startswith("fr") and keyboard:
                    break
                time.sleep(0.5)
            print("language:", language, "keyboard:", keyboard, flush=True)
            if not (language.startswith("fr") and keyboard.startswith("fr")):
                raise RuntimeError("the installer does not know the language and keyboard chosen on the stick")
            w.picture("window-language")
        elif now.endswith("disk-encryption") or w.there("#disk-encryption-encrypt-devices"):
            w.click("#disk-encryption-encrypt-devices")
            w.wait("#disk-encryption-password-field")
            w.keys("#disk-encryption-password-field", "disk", DISK)
            w.type("#disk-encryption-password-confirm-field", DISK)
        elif w.there("#anaconda-screen-accounts-create-account-user-name"):
            w.type("#anaconda-screen-accounts-create-account-full-name", "Test")
            if not w.js("return document.querySelector('#anaconda-screen-accounts-create-account-user-name').value"):
                w.type("#anaconda-screen-accounts-create-account-user-name", "test")
            w.type("#anaconda-screen-accounts-create-account-password-field", PERSON)
            w.type("#anaconda-screen-accounts-create-account-password-confirm-field", PERSON)
            if len(PERSON) < 6 and "grand pouvoir implique de grandes" not in w.text():
                print("ISOTEST PROBLEM: our words under the password are missing")
            w.picture("window-person")
        if "review" in now:
            w.picture("window-review")
            box = "#anaconda-screen-review-next-confirmation-checkbox"
            if w.there(box):
                w.click(box)
            w.wait(READY)
            w.click(NEXT)
            break
        w.wait(READY)
        w.click(NEXT)
        for _ in range(60):
            if page(w) != now:
                break
            time.sleep(1)
    print("the installation starts", flush=True)
    start, last = time.time(), ""
    while time.time() - start < 3000:
        time.sleep(5)
        # Does the page answer, and does the desktop still draw? That is what froze once.
        text = w.text()
        shot = subprocess.run(["/run/iso-as", "timeout", "20", "grim", "/tmp/alive.png"], check=False)
        if shot.returncode != 0:
            raise RuntimeError("the desktop does not draw any more")
        if w.there("#installation-error-dialog, #anaconda-screen-progress-installation-error-dialog, #critical-error-bz-report-modal"):
            raise RuntimeError("the installer reports: " + text)
        if text != last:
            print(f"{int(time.time() - start)} s: {text[-160:]}", flush=True)
            last = text
        if w.there("button[id*=reboot], button[id*=restart]") or w.js(
                "return [...document.querySelectorAll('button')].some(b => /reboot|restart|red.marrer/i.test(b.innerText))"):
            break
    else:
        raise RuntimeError("the installation does not end")
    print(f"installed in {int(time.time() - start)} s, slowest answer of the page {SLOWEST:.1f} s", flush=True)
    w.picture("window-end")
    os.sync()
    print("ISOTEST RESTART", flush=True)
    w.js("[...document.querySelectorAll('button')].find(b => /reboot|restart|red.marrer/i.test(b.innerText)).click()")


try:
    main()
except (RuntimeError, OSError) as e:
    sys.exit(str(e))
