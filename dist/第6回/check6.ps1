# ============================================================================
#  check6.ps1  --  第6回 課題（HttpGet.java と 観察メモ.txt）の自己採点
# ----------------------------------------------------------------------------
#  使い方（HttpGet.java・MiniWeb.jar・観察メモ.txt と同じフォルダで）:
#
#      powershell -ExecutionPolicy Bypass -File check6.ps1
#
#  ・このスクリプトが MiniWeb.jar を 40001 で起動し（厳格モード：行の終わりは \r\n）、
#    あなたの HttpGet を何回か動かして確かめ、終わったら止めます。
#    ★ 自分で起動した MiniWeb と NetViz は、先に Ctrl + C で止めておくこと。
#  ・問1（ケース1〜6）は HttpGet.java、問2（ケース7・8）は 観察メモ.txt を見ます。
#    8 / 8 passed になってから提出してください。
#  ・ケース6（/lying）は、答えが出るまで3秒ほどかかります。固まったのではありません。
# ============================================================================
$ErrorActionPreference = "Continue"

$PORT     = 40001
$NOPORT   = 40099      # だれも待っていないポート（ケース5）
$WAIT_MS  = 7000       # 1回の HttpGet を待つ上限（これを超えたら FAIL）
$LYING_MS = 6000       # ケース6：この時間までに ERROR=TIMEOUT が出れば PASS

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
Say "=== 第6回 HttpGet.java と 観察メモ.txt の自己採点 ===" "Cyan"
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

foreach ($f in @("HttpGet.java", "MiniWeb.jar", "観察メモ.txt")) {
    if (-not (Test-Path -LiteralPath (Join-Path $HERE $f))) {
        Say ("{0} が、このスクリプトと同じフォルダにありません。" -f $f) "Red"
        if ($f -eq "MiniWeb.jar") { Say "  （第6回の zip の net06 の中にあります）" "Red" }
        exit 1
    }
}

$src = Get-Content -LiteralPath (Join-Path $HERE "HttpGet.java") -Raw -Encoding UTF8
if ($src -match '(?m)^\s*package\s+[\w\.]+\s*;') {
    Say "HttpGet.java の先頭に package 行があります。消してから実行してください。" "Red"
    exit 1
}

# 使ってはいけないもの（Socket だけで書く課題なので）
foreach ($ng in @("java.net.http", "HttpURLConnection", "java.net.URL", "new URL(")) {
    if ($src.Contains($ng)) {
        Say ("使ってはいけないものが入っています: {0}（Socket だけで書きます）" -f $ng) "Red"
        exit 1
    }
}
if ($src -match "BufferedReader") {
    Say "注意: BufferedReader が入っています。本文のバイト数が合わなくなることがあります。" "Yellow"
}

# ---------------------------------------------------------------------------
# 2. コンパイル
# ---------------------------------------------------------------------------
& javac -encoding UTF-8 HttpGet.java
if ($LASTEXITCODE -ne 0) {
    Say "コンパイルできませんでした（上の赤い文字を見て、HttpGet.java を直してください）。" "Red"
    exit 1
}

# ---------------------------------------------------------------------------
# 3. MiniWeb を起動する（厳格モード）
# ---------------------------------------------------------------------------
if (Test-Port $PORT) {
    Say ("ポート {0} を、もう何かが使っています。" -f $PORT) "Red"
    Say "  自分で起動した MiniWeb（と NetViz）を、そのターミナルで Ctrl + C で止めてから、もう一度実行してください。" "Red"
    exit 1
}

$TMP = Join-Path ([System.IO.Path]::GetTempPath()) ("check6_" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $TMP | Out-Null

$srv = Start-Process -FilePath $JAVA -ArgumentList @("-jar", "MiniWeb.jar", "$PORT", "--strict") `
       -PassThru -WindowStyle Hidden -RedirectStandardOutput (Join-Path $TMP "mw.out") -RedirectStandardError (Join-Path $TMP "mw.err")
$up = $false
for ($i = 0; $i -lt 30; $i++) { Start-Sleep -Milliseconds 200; if (Test-Port $PORT) { $up = $true; break } }
if (-not $up) {
    Say "MiniWeb.jar が起動しませんでした。java -jar MiniWeb.jar 40001 を手で打って、エラーを見てください。" "Red"
    try { Stop-Process -Id $srv.Id -Force -ErrorAction SilentlyContinue } catch {}
    exit 1
}

# HttpGet を1回動かして、出た行を「キー=値」の表にする
function Run-Get([int]$port, [string]$path) {
    $n = [guid]::NewGuid().ToString("N")
    $o = Join-Path $TMP ($n + ".out"); $e = Join-Path $TMP ($n + ".err")
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $p = Start-Process -FilePath $JAVA -ArgumentList @("-Dstdout.encoding=UTF-8", "-Dfile.encoding=UTF-8", "-cp", ".", "HttpGet", "localhost", "$port", $path) `
         -PassThru -NoNewWindow -RedirectStandardOutput $o -RedirectStandardError $e
    $done = $p.WaitForExit($WAIT_MS)
    $ms = $sw.ElapsedMilliseconds
    if (-not $done) { try { $p.Kill() } catch {} }
    $lines = @()
    if (Test-Path -LiteralPath $o) { $lines = @([System.IO.File]::ReadAllLines($o, [System.Text.Encoding]::UTF8) | Where-Object { $_ -ne "" }) }
    $map = @{}
    foreach ($l in $lines) { $k = $l.IndexOf("="); if ($k -gt 0) { $map[$l.Substring(0, $k)] = $l.Substring($k + 1) } }
    return @{ done = $done; ms = $ms; lines = $lines; map = $map }
}

# want = @{ キー = 期待する値 }
function Judge($r, $want) {
    $bad = @()
    if (-not $r.done) { return @(("{0} 秒たっても終わりませんでした（固まっています）" -f ($WAIT_MS / 1000))) }
    foreach ($k in $want.Keys) {
        $got = $r.map[$k]
        if ($null -eq $got) { $got = "（その行がない）" }
        if ($got -ne $want[$k]) { $bad += ("{0}= のところ：ほしい {1} ／ 出た {2}" -f $k, $want[$k], $got) }
    }
    return $bad
}

$cases = @(
    @{ no = 1; name = "/hello が読める";                       port = $PORT;   path = "/hello"; want = @{ STATUS = "200"; CLEN = "13"; BODYBYTES = "13" } },
    @{ no = 2; name = "/nope は 404";                          port = $PORT;   path = "/nope";  want = @{ STATUS = "404" } },
    @{ no = 3; name = "/jp は 5文字・15バイト";                port = $PORT;   path = "/jp";    want = @{ STATUS = "200"; CLEN = "15"; BODYBYTES = "15" } },
    @{ no = 4; name = "/slow を最後まで読む（授業の B-2）";    port = $PORT;   path = "/slow";  want = @{ STATUS = "200"; CLEN = "22"; BODYBYTES = "22" } },
    @{ no = 5; name = "だれもいないポートは ERROR=REFUSED";    port = $NOPORT; path = "/hello"; want = @{ ERROR = "REFUSED" } },
    @{ no = 6; name = "/lying は3秒で ERROR=TIMEOUT（課題①②）"; port = $PORT;   path = "/lying"; want = @{ ERROR = "TIMEOUT" } }
)

$pass = 0
$total = 8
Say "問1  HttpGet.java" "Cyan"
try {
    foreach ($c in $cases) {
        $r = Run-Get $c.port $c.path
        $bad = @(Judge $r $c.want)
        if ($c.no -eq 6 -and $bad.Count -eq 0 -and $r.ms -gt $LYING_MS) {
            $bad += ("ERROR=TIMEOUT までに {0} ミリ秒かかりました（setSoTimeout(3000) が効いていない？）" -f $r.ms)
        }
        if ($bad.Count -eq 0) {
            Say ("  PASS  ケース{0}  {1}" -f $c.no, $c.name) "Green"
            $pass++
        } else {
            Say ("  FAIL  ケース{0}  {1}" -f $c.no, $c.name) "Red"
            foreach ($b in $bad) { Say ("          {0}" -f $b) "Red" }
            if ($c.no -eq 4) { Say "          → ★ B-2 の書き換え（readNBytes）を確かめる" "Yellow" }
            if ($c.no -eq 6) { Say "          → ★ 課題 ① と ② を確かめる（足したあと javac し直したか）" "Yellow" }
        }
    }
} finally {
    try { Stop-Process -Id $srv.Id -Force -ErrorAction SilentlyContinue } catch {}
}

# ---------------------------------------------------------------------------
# 4. 観察メモ.txt（問2）
# ---------------------------------------------------------------------------
Say ""
Say "問2  観察メモ.txt" "Cyan"
$memo = @{}
foreach ($l in [System.IO.File]::ReadAllLines((Join-Path $HERE "観察メモ.txt"), [System.Text.Encoding]::UTF8)) {
    $k = $l.IndexOf("=")
    if ($k -gt 0) { $memo[$l.Substring(0, $k).Trim().TrimStart([char]0xFEFF)] = $l.Substring($k + 1).Trim() }
}

# ケース7：NetViz で数えたバイト数（HttpGet で /hello を1回）
$bad = @()
if ($memo["REQUEST_BYTES"] -ne "59")  { $bad += ("REQUEST_BYTES= のところ：出た「{0}」。NetViz の表の「送った →」の行のバイト数を見直す" -f $memo["REQUEST_BYTES"]) }
if ($memo["RESPONSE_BYTES"] -ne "133") { $bad += ("RESPONSE_BYTES= のところ：出た「{0}」。「← 返事」の行が2行あれば、足した数" -f $memo["RESPONSE_BYTES"]) }
if ($bad.Count -eq 0) { Say "  PASS  ケース7  /hello の行きと帰りのバイト数" "Green"; $pass++ }
else { Say "  FAIL  ケース7  /hello の行きと帰りのバイト数" "Red"; foreach ($b in $bad) { Say ("          {0}" -f $b) "Red" } }

# ケース8：ブラウザの接続の本数と、理由の1文
$bad = @()
$bc = $memo["BROWSER_CONNECTIONS"]
if (-not ($bc -match '^\d+$') -or [int]$bc -lt 1) { $bad += ("BROWSER_CONNECTIONS= のところ：1 以上の数を入れる（出た「{0}」）" -f $bc) }
$why = $memo["WHY"]
if ([string]::IsNullOrWhiteSpace($why) -or $why.Length -lt 10) { $bad += "WHY= のところ：1文（10文字以上）で書く" }
if ($bad.Count -eq 0) { Say "  PASS  ケース8  ブラウザの接続の本数と、/slow の理由の1文" "Green"; $pass++ }
else { Say "  FAIL  ケース8  ブラウザの接続の本数と、/slow の理由の1文" "Red"; foreach ($b in $bad) { Say ("          {0}" -f $b) "Red" } }

try { Remove-Item -LiteralPath $TMP -Recurse -Force -ErrorAction SilentlyContinue } catch {}

Say ""
if ($pass -eq $total) {
    Say ("{0} / {1} passed" -f $pass, $total) "Green"
    Say "提出：HttpGet.java と 観察メモ.txt を1つの ZIP（学籍番号_net06.zip）にまとめて出します。" "Green"
} else {
    Say ("{0} / {1} passed" -f $pass, $total) "Red"
}
