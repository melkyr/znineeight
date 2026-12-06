# Win98 test cookbook

This folder contains the P5-M2 app source kit only.

UnderSanded is not here. It was already tested and has been removed to keep
this folder clean.

## What is in this folder

- `p5_m2_kit/` — six apps: z98time, qrtool, z9git, z98shot, z98drop, z98res
- `README.md` — short folder note
- `k_dl.gb`, `sample.txt` — kept base files

There are no zip files and no prebuilt EXEs.

## Do this once per DOS window

1. Copy the whole `p5_m2_kit` folder to the Win98 machine, for example:
   ```bat
   C:\P5KIT
   ```
2. Open a DOS window.
3. Load OpenWatcom:
   ```bat
   C:\WATCOM\OWSETENV.BAT
   ```
4. Go into the app folder before building:
   ```bat
   cd C:\P5KIT\z98shot
   ```
5. Build with the compiler-generated script:
   ```bat
   build_owc_crt.bat
   ```
6. Look for `prog.exe`:
   ```bat
   dir prog.exe
   ```

Use `build_owc_crt.bat` for now. Do **not** use the `*_owc_*` wrappers in this
kit until the wrapper fix is finished.

If `build_owc_crt.bat` fails, send:
- `00.txt`
- every `*.err` file in that folder
- the exact last 20 lines from the DOS window

## z98time — clock rescue

Folder: `C:\P5KIT\z98time`

Build:
```bat
cd C:\P5KIT\z98time
build_owc_crt.bat
```

Show current state:
```bat
prog.exe --status
```

Ask the network for time without setting the clock:
```bat
prog.exe --query
```

Set the clock from the network:
```bat
prog.exe --ensure
```

Set the clock by hand (UTC):
```bat
prog.exe --set-manual 2026-12-06T12:00:00Z
```

What to expect:
- `--status` prints the time, source, and state.
- `--query` prints one network sample.
- `--ensure` should print `ready` and exit 0 on success.
- `--set-manual` changes the clock and writes `source=manual`.
- `z98time.st` appears in the same folder if that folder is writable.
- If the folder is read-only, check `%TEMP%` and then `C:\WINDOWS\TEMP`.

Config sample: `z98time.ini.sample`. Rename it to `z98time.ini` if you want to
change the time servers or state file.

## qrtool — make a QR BMP

Folder: `C:\P5KIT\qrtool`

Build:
```bat
cd C:\P5KIT\qrtool
build_owc_crt.bat
```

Show the capacity table:
```bat
prog.exe --capacity
```

Make a QR for the word HELLO:
```bat
prog.exe HELLO HELLO.BMP
```

What to expect:
- It prints `qrtool: wrote HELLO.BMP (1918 bytes)` on success.
- `HELLO.BMP` appears in the folder.
- Open it in Paint. It should be a black-and-white QR.
- Scan it with a phone. It should read `HELLO`.
- A second short text should make another BMP.

The console build does not include the `--show` window. Use Paint and a phone
for this test. `--show` needs the GUI build and DirectX 7 headers.

If you get `payload too long`, the text is over 53 bytes.

If the build gets unresolved-symbol errors, use the manual link step at the
end of this file.

## z9git — clone and read a Git repository

Folder: `C:\P5KIT\z9git`

Build:
```bat
cd C:\P5KIT\z9git
build_owc_crt.bat
```

If the build stops at the link, use the z9git manual link in the last section
of this file.

Show help:
```bat
prog.exe -h
```

Clone a repository that is already on the Win98 machine:
```bat
prog.exe clone C:\SRC\repo.git C:\WORK\repo
```

Then:
```bat
cd C:\WORK\repo
C:\P5KIT\z9git\prog.exe log
```

Try a small public HTTPS repository:
```bat
prog.exe clone https://github.com/octocat/Hello-World.git C:\WORK\hello
cd C:\WORK\hello
C:\P5KIT\z9git\prog.exe log
```

What to expect:
- `-h` prints the command list.
- A local clone creates the destination and its `.git` folder.
- `log` prints commits, newest first.
- `checkout <ref>` writes the files.
- HTTPS needs `ca_store.bin` in the z9git folder. It is already there.
- Not every public server works. This client is read-only smart HTTP v0. If the
  server needs sideband, thin packs, or another extension, the clone can fail.

Useful options:
```bat
prog.exe clone https://... C:\WORK\repo --depth 1 --partial --arena-mb 32
```

## z98shot — take a screenshot

Folder: `C:\P5KIT\z98shot`

Build:
```bat
cd C:\P5KIT\z98shot
build_owc_crt.bat
```

Take a screenshot into `C:\OUTBOX`:
```bat
prog.exe --out C:\OUTBOX
```

Wait 3 seconds, then capture, and include the cursor:
```bat
prog.exe --out C:\OUTBOX --delay 3000 --cursor
```

What to expect:
- It prints `z98shot: screenshot taken and saved to C:\OUTBOX\SHOT.BMP` on success.
- A file appears in `C:\OUTBOX`:
  ```bat
  dir C:\OUTBOX\SHOT*.BMP
  ```
- At 1024x768 the file size is `2359350` bytes.
- Run it again. It should create `SHOT~1.BMP`, then `SHOT~2.BMP`.
- Open the BMP in Paint and confirm it shows the desktop.
- If it fails, check `crash.log` and `crash.dmp` in the z98shot folder.

The saved line names the actual file, so a second run reports `SHOT~1.BMP`.

If the build gets unresolved-symbol errors, use the manual link step at the
end of this file with `z98shot.exe`.

## z98drop — browser upload and download

Folder: `C:\P5KIT\z98drop`

Build:
```bat
cd C:\P5KIT\z98drop
build_owc_crt.bat
```

Make a config:
```bat
copy resident.ini.sample resident.ini
notepad resident.ini
```

Set at least:
```ini
[drop]
host=
port=8080
inbox=C:\INBOX
outbox=C:\OUTBOX
max_file_mb=32
max_conn=4
```

Start it:
```bat
prog.exe
```

Leave the DOS window open. This is the server.

The server prints status lines in the DOS window, for example:
```text
z98drop: listening on port 8080
z98drop: connection accepted (1/4)
z98drop: upload request (1234 bytes)
z98drop: receiving file "HELLO.TXT"
z98drop: saved "HELLO.TXT" (12 bytes), 12 KB/s
```
The same status lines are written to `drop.log`. The `saved` line ends with the
achieved receive speed in KB/s; a zero-byte file reports `0 KB/s`.

Check it is running:
```bat
type drop.log
type drop.state
```

`drop.log` should contain `listen` and `z98drop: listening on port 8080`.
`drop.state` contains the 22-character token.

Find the Win98 IP:
```bat
winipcfg
```

On another machine on the same LAN, open:
```text
http://WIN98-IP:8080/?t=TOKEN
```

Replace `WIN98-IP` and `TOKEN` with the values above.

What to test:
1. The page shows an upload form.
2. Upload a small file.
3. Check the file appears in `C:\INBOX`.
4. Open `http://WIN98-IP:8080/shots?t=TOKEN`.
5. Put a BMP in `C:\OUTBOX`, then download it from that page.
6. Open the page with a wrong token. It should return 403.
7. Try a path like `../../EVIL.TXT` as the upload filename. It must not escape
   the inbox.

Stop it with `Ctrl+C` or close the DOS window.

If you see `bind failed` in `drop.log`, another program is using port 8080 or
the network is not ready.

## z98res — tray hub

Folder: `C:\P5KIT\z98res`

Build:
```bat
cd C:\P5KIT\z98res
build_owc_crt.bat
```

Make a config:
```bat
copy resident.ini.sample resident.ini
notepad resident.ini
```

Set at least:
```ini
[resident]
autostart=0
state_dir=C:\Z98

[drop]
host=
port=8080
inbox=C:\INBOX
outbox=C:\OUTBOX
max_file_mb=32
max_conn=4

[shot]
outdir=C:\OUTBOX
delay=0
cursor=0
```

Run the built-in test first:
```bat
prog.exe --self-test
```

What to expect:
- `qr.bmp` appears in the folder.
- No tray icon is created for this test.
- The program exits.

Start the tray app:
```bat
prog.exe
```

What to test:
1. A tray icon appears near the clock.
2. Right-click it.
3. Choose **Show upload URL / QR**.
   - `qr.bmp` should open.
   - The URL should be copied to the clipboard.
   - Scan the QR with a phone.
4. Choose **Open inbox** and **Open outbox**.
5. Choose **Capture screenshot**. A `SHOT.BMP` should appear in `C:\OUTBOX`.
6. Choose **Sync time now**.
7. Choose **Exit**.

Install and remove autostart:
```bat
prog.exe --install
prog.exe --uninstall
```

Logs are in the same folder:
- `resident.log`
- `drop.log`
- `crash.log`
- `crash.dmp`

If the tray icon does not show, the console build may not be enough; send the
`resident.log` and the exact DOS window output.

## If the build does not make the EXE

Sometimes `build_owc_crt.bat` compiles the `.obj` files but stops at the link
because the app needs extra Windows libraries. The `.obj` files are enough.
Run the manual link for that app.

### z9git

```bat
cd C:\P5KIT\z9git
if exist z9git.lnk del z9git.lnk
echo system nt > z9git.lnk
echo option stack=2097152 >> z9git.lnk
echo file *.obj >> z9git.lnk
echo name z9git.exe >> z9git.lnk
echo library kernel32,winmm,wsock32 >> z9git.lnk
wlink @z9git.lnk
dir z9git.exe
```

Then run `z9git.exe` instead of `prog.exe`.

### z98shot

```bat
cd C:\P5KIT\z98shot
if exist z98shot.lnk del z98shot.lnk
echo system nt > z98shot.lnk
echo option stack=2097152 >> z98shot.lnk
echo file *.obj >> z98shot.lnk
echo name z98shot.exe >> z98shot.lnk
echo library kernel32,user32,gdi32,shell32,advapi32 >> z98shot.lnk
wlink @z98shot.lnk
dir z98shot.exe
```

Then run `z98shot.exe` instead of `prog.exe`.

### z98time

```bat
cd C:\P5KIT\z98time
if exist z98time.lnk del z98time.lnk
echo system nt > z98time.lnk
echo option stack=2097152 >> z98time.lnk
echo file *.obj >> z98time.lnk
echo name z98time.exe >> z98time.lnk
echo library kernel32,winmm,wsock32 >> z98time.lnk
wlink @z98time.lnk
```

### qrtool

```bat
cd C:\P5KIT\qrtool
if exist qrtool.lnk del qrtool.lnk
echo system nt > qrtool.lnk
echo option stack=2097152 >> qrtool.lnk
echo file *.obj >> qrtool.lnk
echo name qrtool.exe >> qrtool.lnk
echo library kernel32,winmm,user32,gdi32 >> qrtool.lnk
wlink @qrtool.lnk
```

### z98drop

```bat
cd C:\P5KIT\z98drop
if exist z98drop.lnk del z98drop.lnk
echo system nt > z98drop.lnk
echo option stack=2097152 >> z98drop.lnk
echo file *.obj >> z98drop.lnk
echo name z98drop.exe >> z98drop.lnk
echo library kernel32,winmm,wsock32,user32,shell32,advapi32 >> z98drop.lnk
wlink @z98drop.lnk
```

### z98res

```bat
cd C:\P5KIT\z98res
if exist z98res.lnk del z98res.lnk
echo system nt > z98res.lnk
echo option stack=2097152 >> z98res.lnk
echo file *.obj >> z98res.lnk
echo name z98res.exe >> z98res.lnk
echo library kernel32,winmm,wsock32,user32,shell32,advapi32,gdi32 >> z98res.lnk
wlink @z98res.lnk
```

When you use a manual link, run the app-named EXE (for example
`z98shot.exe`) instead of `prog.exe`.

## If something fails

For every app, send these three things:
1. The app name.
2. The exact command you typed.
3. The last 20 lines from the DOS window, plus `00.txt` and any `*.err` file.

That is enough to diagnose the build without guessing.
