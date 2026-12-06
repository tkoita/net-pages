# ============================================================================
#  check_sec.ps1  --  特別回 課題（OneServer.java・FileServer.java・ChatServer.java・観察メモ.txt）の自己採点
# ----------------------------------------------------------------------------
#  使い方（3つの .java・public フォルダ・secret.txt・観察メモ.txt と同じフォルダで）:
#
#      powershell -ExecutionPolicy Bypass -File check_sec.ps1
#
#  ・このスクリプトが FileServer → OneServer → ChatServer を順に 40001 で起動して確かめ、
#    1つ終わるたびに止めます。★ 自分で起動したサーバと NetViz は、先に Ctrl + C で止めておくこと。
#  ・ケース1〜6 は3つの .java（授業の A-2・B-2・C-2 と、課題の問1）、ケース7・8 は 観察メモ.txt を見ます。
#    8 / 8 passed になってから提出してください。
#  ・ケース3（黙る客）は、答えが出るまで5秒ほどかかります。固まったのではありません。
# ============================================================================
$ErrorActionPreference = "Continue"

$PORT      = 40001
$ECHO_MS   = 9000      # ケース3：黙る客がいても、この時間までに ECHO が返れば PASS
$READ_MS   = 3000      # ほかのケースで、1行を待つ上限

try { if ($env:OS -eq "Windows_NT") { chcp 65001 > $null } } catch {}
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}

$HERE = $PSScriptRoot
if ([string]::IsNullOrEmpty($HERE)) { $HERE = (Get-Location).Path }
Set-Location -LiteralPath $HERE

function Say([string]$msg, [string]$color) {
    if ($color) { Write-Host $msg -ForegroundColor $color } else { Write-Host $msg }
}

function Test-Port([int]$port) {
    $c = New-Object System.Net.Sockets.TcpClient
    try {
        $ar = $c.BeginConnect("127.0.0.1", $port, $null, $null)
        $done = $ar.AsyncWaitHandle.WaitOne(500)
        if ($done -and $c.Connected) { return $true }
        return $false
    } catch {
        return $false
    } finally {
        $c.Close()
    }
}

Say ""
Say "=== 特別回 OneServer・FileServer・ChatServer と 観察メモ.txt の自己採点 ===" "Cyan"
Say ""

# ---------------------------------------------------------------------------
# 1. 必要なものがそろっているか
# ---------------------------------------------------------------------------
$javaCmd  = Get-Command java  -ErrorAction SilentlyContinue
$javacCmd = Get-Command javac -ErrorAction SilentlyContinue
if (-not $javaCmd -or -not $javacCmd) {
    Say "java / javac が見つかりません。java -version が通るか確認してください。" "Red"
    exit 1
}
$JAVA = $javaCmd.Path

foreach ($f in @("OneServer.java", "FileServer.java", "ChatServer.java", "観察メモ.txt", "secret.txt", "public\hello.txt")) {
    if (-not (Test-Path -LiteralPath (Join-Path $HERE $f))) {
        Say ("{0} が、このスクリプトと同じフォルダにありません。" -f $f) "Red"
        Say "  （特別回の zip の netsec の中にあります）" "Red"
        exit 1
    }
}

foreach ($f in @("OneServer.java", "FileServer.java", "ChatServer.java")) {
    $src = Get-Content -LiteralPath (Join-Path $HERE $f) -Raw -Encoding UTF8
    if ($src -match '(?m)^\s*package\s+[\w\.]+\s*;') {
        Say ("{0} の先頭に package 行があります。消してから実行してください。" -f $f) "Red"
        exit 1
    }
}

# ---------------------------------------------------------------------------
# 2. コンパイル
# ---------------------------------------------------------------------------
& javac -encoding UTF-8 OneServer.java FileServer.java ChatServer.java
if ($LASTEXITCODE -ne 0) {
    Say "コンパイルできませんでした（上の赤い文字を見て、書き換えた所を資料と見比べてください）。" "Red"
    exit 1
}

if (Test-Port $PORT) {
    Say ("ポート {0} を、もう何かが使っています。" -f $PORT) "Red"
    Say "  自分で起動したサーバ（と NetViz）を、そのターミナルで Ctrl + C で止めてから、もう一度実行してください。" "Red"
    exit 1
}

$TMP = Join-Path ([System.IO.Path]::GetTempPath()) ("checksec_" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $TMP | Out-Null

# ---------------------------------------------------------------------------
# サーバの起動・停止と、1行ずつの送り受け
# ---------------------------------------------------------------------------
function Start-Server([string]$cls) {
    $p = Start-Process -FilePath $JAVA -ArgumentList @("-Dfile.encoding=UTF-8", "-cp", ".", $cls) -WorkingDirectory $HERE `
         -PassThru -WindowStyle Hidden -RedirectStandardOutput (Join-Path $TMP ($cls + ".out")) -RedirectStandardError (Join-Path $TMP ($cls + ".err"))
    for ($i = 0; $i -lt 30; $i++) {
        Start-Sleep -Milliseconds 200
        if (Test-Port $PORT) { Start-Sleep -Milliseconds 200; return $p }
    }
    try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } catch {}
    return $null
}

function Stop-Server($p) {
    if ($p) { try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } catch {} }
    for ($i = 0; $i -lt 20; $i++) { if (-not (Test-Port $PORT)) { break }; Start-Sleep -Milliseconds 200 }
}

function Open-Conn([int]$ms) {
    $c = New-Object System.Net.Sockets.TcpClient
    $c.Connect("127.0.0.1", $PORT)
    $c.ReceiveTimeout = $ms
    $st = $c.GetStream()
    $enc = New-Object System.Text.UTF8Encoding($false)
    $r = New-Object System.IO.StreamReader($st, $enc)
    $w = New-Object System.IO.StreamWriter($st, $enc)
    $w.NewLine = "`n"
    $w.AutoFlush = $true
    return @{ c = $c; r = $r; w = $w }
}

# 1行読む。時間切れは "(TIMEOUT)"、相手が切ったら "(CLOSED)"
function Read-One($k) {
    try {
        $l = $k.r.ReadLine()
        if ($null -eq $l) { return "(CLOSED)" }
        return $l
    } catch {
        return "(TIMEOUT)"
    }
}

function Close-Conn($k) { if ($k) { try { $k.c.Close() } catch {} } }

$pass = 0
$total = 8
function Report([int]$no, [string]$name, $bad, [string]$hint) {
    if ($bad.Count -eq 0) {
        Say ("  PASS  ケース{0}  {1}" -f $no, $name) "Green"
        $script:pass++
    } else {
        Say ("  FAIL  ケース{0}  {1}" -f $no, $name) "Red"
        foreach ($b in $bad) { Say ("          {0}" -f $b) "Red" }
        if ($hint) { Say ("          → {0}" -f $hint) "Yellow" }
    }
}

Say "問1と授業の直し  3つのサーバ" "Cyan"
try {
    # ---- FileServer（B-2）----
    $srv = Start-Server "FileServer"
    if (-not $srv) {
        Say "  FileServer が起動しませんでした。java FileServer を手で打って、エラーを見てください。" "Red"
    } else {
        $k = Open-Conn $READ_MS
        $k.w.WriteLine("GET hello.txt")
        $got = @((Read-One $k), (Read-One $k))
        $bad = @()
        if ($got[0] -ne "hello! this is a public file." -or $got[1] -ne "END") { $bad += ("ほしい 「hello! this is a public file.」「END」 ／ 出た 「{0}」「{1}」" -f $got[0], $got[1]) }
        Report 1 "GET hello.txt は今までどおり読める" $bad "B-2 で貼った5行（★ B-2 ここから〜ここまで の間）を、資料の「貼ったあとの形」と見比べる"

        $k.w.WriteLine("GET ../secret.txt")
        $g = Read-One $k
        $bad = @()
        if ($g -ne "ERR NOT_ALLOWED") { $bad += ("ほしい 「ERR NOT_ALLOWED」 ／ 出た 「{0}」" -f $g) }
        Report 2 "GET ../secret.txt は ERR NOT_ALLOWED（授業の B-2）" $bad "B-2：★ B-2 で消す行 を消したか、ここから〜ここまで の間に normalize と startsWith の5行があるか"
        Close-Conn $k
    }
    Stop-Server $srv

    # ---- OneServer（A-2）----
    $srv = Start-Server "OneServer"
    if (-not $srv) {
        Say "  OneServer が起動しませんでした。java OneServer を手で打って、エラーを見てください。" "Red"
    } else {
        $silent = Open-Conn $READ_MS                # 黙る客（何も送らない）
        Start-Sleep -Milliseconds 300
        $k = Open-Conn $ECHO_MS
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $k.w.WriteLine("hi")
        $g = Read-One $k
        $ms = $sw.ElapsedMilliseconds
        $bad = @()
        if ($g -ne "ECHO hi") { $bad += ("黙る客がいるあいだ、{0} 秒待っても ECHO hi が返りませんでした（出た 「{1}」）" -f ($ECHO_MS / 1000), $g) }
        Report 3 ("黙る客がいても、5秒ほどで ECHO が返る（授業の A-2。{0:N1} 秒）" -f ($ms / 1000)) $bad "A-2：★ A-2 ここから〜ここまで の間に s.setSoTimeout(5000); があるか"
        Close-Conn $k
        Close-Conn $silent
    }
    Stop-Server $srv

    # ---- ChatServer（C-2 と 課題①②）----
    $srv = Start-Server "ChatServer"
    if (-not $srv) {
        Say "  ChatServer が起動しませんでした。java ChatServer を手で打って、エラーを見てください。" "Red"
    } else {
        $k = Open-Conn $READ_MS
        $null = Read-One $k                         # HELLO の行
        $k.w.WriteLine("NAME sensei")
        $g = Read-One $k
        $bad = @()
        if ($g -ne "NG") { $bad += ("NAME sensei（パスワードなし）に ほしい 「NG」 ／ 出た 「{0}」" -f $g) }
        Report 4 "パスワードなしの NAME sensei は NG（授業の C-2）" $bad "C-2：★ C-2 で消す行 を消したか、ここから〜ここまで の間が p.length == 3 の if になっているか"
        Close-Conn $k

        $k = Open-Conn $READ_MS
        $null = Read-One $k
        $k.w.WriteLine("NAME taro 1234")
        $g = Read-One $k
        $bad = @()
        if ($g -ne "OK taro") { $bad += ("NAME taro 1234 に ほしい 「OK taro」 ／ 出た 「{0}」" -f $g) }
        Report 5 "NAME taro 1234 は OK taro" $bad "C-2：ここから〜ここまで の間の if（p.length == 3、p[2] と USERS.get(p[1])）を資料と見比べる"
        Close-Conn $k

        $k = Open-Conn $READ_MS
        $null = Read-One $k
        $got = @()
        for ($i = 0; $i -lt 3; $i++) { $k.w.WriteLine("NAME taro 9999"); $got += (Read-One $k) }
        $got += (Read-One $k)                       # BYE
        $got += (Read-One $k)                       # 切れている
        $bad = @()
        $want = @("NG", "NG", "NG", "BYE", "(CLOSED)")
        for ($i = 0; $i -lt 5; $i++) {
            if ($got[$i] -ne $want[$i]) { $bad += ("{0}行目：ほしい 「{1}」 ／ 出た 「{2}」" -f ($i + 1), $want[$i], $got[$i]); break }
        }
        Report 6 "3回まちがえたら NG・NG・NG・BYE のあと切る（課題①②）" $bad "★ 課題① と ★ 課題② の ここから〜ここまで の間を、資料の「貼ったあとの形」と見比べる"
        Close-Conn $k
    }
    Stop-Server $srv
} finally {
    try { Get-Process -Id $srv.Id -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue } catch {}
}

# ---------------------------------------------------------------------------
# 3. 観察メモ.txt（問2）
# ---------------------------------------------------------------------------
Say ""
Say "問2  観察メモ.txt" "Cyan"
$memo = @{}
foreach ($l in [System.IO.File]::ReadAllLines((Join-Path $HERE "観察メモ.txt"), [System.Text.Encoding]::UTF8)) {
    $k = $l.IndexOf("=")
    if ($k -gt 0) { $memo[$l.Substring(0, $k).Trim().TrimStart([char]0xFEFF)] = $l.Substring($k + 1).Trim() }
}

# ケース7：A-1 と B-1 で見たもの
$bad = @()
if ($memo["A_ECHO"] -ne "no") { $bad += ("A_ECHO= のところ：出た「{0}」。黙る客がいる間に ECHO が返ったか（yes か no）を見直す" -f $memo["A_ECHO"]) }
$secret = ([System.IO.File]::ReadAllLines((Join-Path $HERE "secret.txt"), [System.Text.Encoding]::UTF8) | Select-Object -First 1).Trim()
$bs = $memo["B_SECRET"]
if ($bs) { $bs = $bs.TrimStart("<", " ") }
if ($bs -ne $secret) { $bad += ("B_SECRET= のところ：出た「{0}」。GET ../secret.txt で返ってきた1行（< は付けない）" -f $memo["B_SECRET"]) }
Report 7 "A-1 と B-1 で見たもの" $bad ""

# ケース8：C-3 で見えた行と、理由の1文
$bad = @()
$cs = $memo["C_SEEN"]
if ($cs) { $cs = $cs.TrimEnd([char]0x23CE, " ") }
if (-not ($cs -match '^NAME \S+ \S+$')) { $bad += ("C_SEEN= のところ：NetViz の表に見えた「NAME 名前 パスワード」の行を書く（出た「{0}」）" -f $memo["C_SEEN"]) }
$why = $memo["WHY"]
if ([string]::IsNullOrWhiteSpace($why) -or $why.Length -lt 10) { $bad += "WHY= のところ：1文（10文字以上）で書く" }
Report 8 "C-3 で見えた行と、まだ安全と言えない理由の1文" $bad ""

try { Remove-Item -LiteralPath $TMP -Recurse -Force -ErrorAction SilentlyContinue } catch {}

Say ""
if ($pass -eq $total) {
    Say ("{0} / {1} passed" -f $pass, $total) "Green"
    Say "提出：OneServer.java・FileServer.java・ChatServer.java・観察メモ.txt を1つの ZIP（学籍番号_netsec.zip）にまとめて出します。" "Green"
} else {
    Say ("{0} / {1} passed" -f $pass, $total) "Red"
}
