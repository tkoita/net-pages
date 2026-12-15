# ============================================================================
#  check7.ps1  --  第7回 課題（WebServer.java・観察メモ.txt）の自己採点
# ----------------------------------------------------------------------------
#  使い方（WebServer.java・www フォルダ・secret.txt・観察メモ.txt と同じフォルダで）:
#
#      powershell -ExecutionPolicy Bypass -File check7.ps1
#
#  ・このスクリプトが WebServer をコンパイルして 40001 で起動し、HTTP の頼みを7つ送って確かめ、終わったら止めます。
#    ★ 自分で起動した WebServer は、先に Ctrl + C で止めておくこと（NetViz は動いたままでよい）。
#  ・ケース1〜7 は WebServer.java（問1〜問4）、ケース8 は 観察メモ.txt を見ます。8 / 8 passed になってから提出してください。
#  ・java は、javac と同じフォルダのものを使います（古い Java が先に見つかる PC があったため。2026-12-08 の特別回）。
# ============================================================================
$ErrorActionPreference = "Continue"

$PORT    = 40001
$READ_MS = 3000      # 1つの頼みの返事を待つ上限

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
Say "=== 第7回 WebServer.java と 観察メモ.txt の自己採点 ===" "Cyan"
Say ""

# ---------------------------------------------------------------------------
# 1. 必要なものがそろっているか
# ---------------------------------------------------------------------------
$javacCmd = Get-Command javac -ErrorAction SilentlyContinue
if (-not $javacCmd) {
    Say "javac が見つかりません。javac -version が通るか確認してください。" "Red"
    exit 1
}
# java は javac と同じフォルダのものを使う（なければ PATH の java）
$JAVA = Join-Path (Split-Path -Parent $javacCmd.Path) "java.exe"
if (-not (Test-Path -LiteralPath $JAVA)) { $JAVA = Join-Path (Split-Path -Parent $javacCmd.Path) "java" }
if (-not (Test-Path -LiteralPath $JAVA)) {
    $javaCmd = Get-Command java -ErrorAction SilentlyContinue
    if (-not $javaCmd) { Say "java が見つかりません。java -version が通るか確認してください。" "Red"; exit 1 }
    $JAVA = $javaCmd.Path
}

foreach ($f in @("WebServer.java", "観察メモ.txt", "secret.txt", "www\index.html", "www\logo.png")) {
    if (-not (Test-Path -LiteralPath (Join-Path $HERE $f))) {
        Say ("{0} が、このスクリプトと同じフォルダにありません。" -f $f) "Red"
        Say "  （第7回の zip の web07 の中にあります）" "Red"
        exit 1
    }
}
$src = Get-Content -LiteralPath (Join-Path $HERE "WebServer.java") -Raw -Encoding UTF8
if ($src -match '(?m)^\s*package\s+[\w\.]+\s*;') {
    Say "WebServer.java の先頭に package 行があります。消してから実行してください。" "Red"
    exit 1
}

# ---------------------------------------------------------------------------
# 2. コンパイル
# ---------------------------------------------------------------------------
& javac -encoding UTF-8 WebServer.java
if ($LASTEXITCODE -ne 0) {
    Say "コンパイルできませんでした（上の赤い文字を見て、貼った所を資料の「貼ったあとの形」と見比べてください）。" "Red"
    exit 1
}

if (Test-Port $PORT) {
    Say ("ポート {0} を、もう何かが使っています。" -f $PORT) "Red"
    Say "  自分で起動した WebServer を、ターミナル1 で Ctrl + C で止めてから、もう一度実行してください。" "Red"
    exit 1
}

$TMP = Join-Path ([System.IO.Path]::GetTempPath()) ("check7_" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $TMP | Out-Null

# ---------------------------------------------------------------------------
# HTTP の頼みを1つ送り、返事（ステータス・ヘッダ・本文のバイト）を読む
# ---------------------------------------------------------------------------
function Get-Http([string]$path) {
    $res = @{ status = ""; head = @{}; body = [byte[]]@(); err = "" }
    $c = New-Object System.Net.Sockets.TcpClient
    try {
        $c.Connect("127.0.0.1", $PORT)
        $c.ReceiveTimeout = $READ_MS
        $st = $c.GetStream()
        $req = [System.Text.Encoding]::UTF8.GetBytes("GET $path HTTP/1.1`r`nHost: localhost`r`nConnection: close`r`n`r`n")
        $st.Write($req, 0, $req.Length)
        $st.Flush()
        $ms = New-Object System.IO.MemoryStream
        $buf = New-Object byte[] 8192
        try {
            while ($true) {
                $n = $st.Read($buf, 0, $buf.Length)
                if ($n -le 0) { break }
                $ms.Write($buf, 0, $n)
            }
        } catch { }
        $all = $ms.ToArray()
        # ヘッダの終わり（\r\n\r\n）を探す
        $k = -1
        for ($i = 0; $i -le $all.Length - 4; $i++) {
            if ($all[$i] -eq 13 -and $all[$i + 1] -eq 10 -and $all[$i + 2] -eq 13 -and $all[$i + 3] -eq 10) { $k = $i; break }
        }
        if ($k -lt 0) {
            $res.err = if ($all.Length -eq 0) { "返事がありません（respond の中が空のまま、など）" } else { "ヘッダの終わりの空行（\r\n\r\n）が見つかりません" }
            return $res
        }
        $headText = [System.Text.Encoding]::UTF8.GetString($all, 0, $k)
        $lines = $headText -split "`r`n"
        $res.status = $lines[0]
        for ($i = 1; $i -lt $lines.Length; $i++) {
            $j = $lines[$i].IndexOf(":")
            if ($j -gt 0) { $res.head[$lines[$i].Substring(0, $j).Trim().ToLower()] = $lines[$i].Substring($j + 1).Trim() }
        }
        $blen = $all.Length - ($k + 4)
        if ($blen -gt 0) { $res.body = [byte[]]$all[($k + 4)..($all.Length - 1)] }
    } catch {
        $res.err = "つながりませんでした（" + $_.Exception.Message + "）"
    } finally {
        $c.Close()
    }
    return $res
}

function Code($r) { if ($r.status -match '^HTTP/1\.1 (\d{3})') { return $Matches[1] }; return "" }
function BodyText($r) { return [System.Text.Encoding]::UTF8.GetString($r.body) }
function SameBytes([byte[]]$a, [byte[]]$b) {
    if ($a.Length -ne $b.Length) { return $false }
    for ($i = 0; $i -lt $a.Length; $i++) { if ($a[$i] -ne $b[$i]) { return $false } }
    return $true
}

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

# 返事の形（ステータス・Content-Length が本文のバイト数と同じ）をまとめて見る
function Check-Basic($r, [string]$want) {
    $bad = @()
    if ($r.err) { return @($r.err) }
    $c = Code $r
    if ($c -ne $want) { $bad += ("ステータス：ほしい {0} ／ 出た 「{1}」" -f $want, $r.status) }
    $cl = $r.head["content-length"]
    if ($cl -ne [string]$r.body.Length) { $bad += ("Content-Length が「{0}」なのに、本文は {1} バイト" -f $cl, $r.body.Length) }
    return $bad
}

Say "問1〜問4  WebServer.java" "Cyan"
$p = $null
try {
    $p = Start-Process -FilePath $JAVA -ArgumentList @("-Dfile.encoding=UTF-8", "-cp", ".", "WebServer") -WorkingDirectory $HERE `
         -PassThru -WindowStyle Hidden -RedirectStandardOutput (Join-Path $TMP "ws.out") -RedirectStandardError (Join-Path $TMP "ws.err")
    $up = $false
    for ($i = 0; $i -lt 30; $i++) { Start-Sleep -Milliseconds 200; if (Test-Port $PORT) { $up = $true; break } }
    if (-not $up) {
        Say "  WebServer が起動しませんでした。ターミナル1 で java WebServer を打って、エラーを見てください。" "Red"
    } else {
        Start-Sleep -Milliseconds 200

        # ケース1：/hello（問1）
        $r = Get-Http "/hello"
        $bad = Check-Basic $r "200"
        if (-not $r.err -and -not (BodyText $r).StartsWith("hello!")) { $bad += ("本文：ほしい 「hello! …」 ／ 出た 「{0}」" -f (BodyText $r)) }
        Report 1 "/hello に 200 と本文が返る（問1）" $bad "問1：★ 問1 ここから〜ここまで の間の8行を、資料の「貼ったあとの形」と見比べる（\r\n と最後の空行）"

        # ケース2：/jp（問2）
        $r = Get-Http "/jp"
        $bad = Check-Basic $r "200"
        if (-not $r.err) {
            if ($r.head["content-length"] -ne "42") { $bad += ("Content-Length：ほしい 42 ／ 出た 「{0}」" -f $r.head["content-length"]) }
            if ((BodyText $r) -ne "こんにちは、ネットワーク応用") { $bad += ("本文：出た 「{0}」" -f (BodyText $r)) }
        }
        Report 2 "/jp の長さはバイト数（42）で、全部返る（問2）" $bad "問2：★ 問2 で消す行（respondCountingChars）を消し、ここから〜ここまで の間に5行を貼ったか"

        # ケース3：/index.html（問3）
        $r = Get-Http "/index.html"
        $bad = Check-Basic $r "200"
        if (-not $r.err) {
            if (-not ($r.head["content-type"] -like "text/html*")) { $bad += ("Content-Type：ほしい text/html ／ 出た 「{0}」" -f $r.head["content-type"]) }
            $file = [System.IO.File]::ReadAllBytes((Join-Path $HERE "www\index.html"))
            if (-not (SameBytes $r.body $file)) { $bad += "本文が www\index.html の中身と同じではありません" }
        }
        Report 3 "/index.html に、www のファイルが text/html で返る（問3）" $bad "問3：★ 問3 で消す行 を消し、ここから〜ここまで の間に9行を貼ったか"

        # ケース4：/logo.png（問3）
        $r = Get-Http "/logo.png"
        $bad = Check-Basic $r "200"
        if (-not $r.err) {
            if ($r.head["content-type"] -ne "image/png") { $bad += ("Content-Type：ほしい image/png ／ 出た 「{0}」" -f $r.head["content-type"]) }
            $file = [System.IO.File]::ReadAllBytes((Join-Path $HERE "www\logo.png"))
            if (-not (SameBytes $r.body $file)) { $bad += ("本文が www\logo.png と同じではありません（{0} バイト ／ ほしい {1} バイト）" -f $r.body.Length, $file.Length) }
        }
        Report 4 "/logo.png のバイトが、そのまま image/png で返る（問3）" $bad "問3：Files.readAllBytes(f) をそのまま respond に渡しているか（文字列にしない）"

        # ケース5：?plain（問3）
        $r = Get-Http "/index.html?plain"
        $bad = Check-Basic $r "200"
        if (-not $r.err -and -not ($r.head["content-type"] -like "text/plain*")) { $bad += ("Content-Type：ほしい text/plain ／ 出た 「{0}」" -f $r.head["content-type"]) }
        Report 5 "/index.html?plain は text/plain で返る（問3）" $bad "問3：String type = plain ? … の行があるか"

        # ケース6：/nope.html（問3）
        $r = Get-Http "/nope.html"
        $bad = Check-Basic $r "404"
        Report 6 "ないファイル /nope.html に 404（問3）" $bad "問3：else の respond(out, 404, …) があるか"

        # ケース7：/../secret.txt（問4）
        $r = Get-Http "/../secret.txt"
        $bad = Check-Basic $r "403"
        if (-not $r.err -and (BodyText $r).Contains("API_KEY")) { $bad += "本文に API_KEY が入っています（www の外のファイルが読めている）" }
        Report 7 "/../secret.txt に 403 で、中身は返さない（問4）" $bad "問4：★ 問4 ここから〜ここまで の間に、f.startsWith(WWW) の4行を貼ったか（問3 のあとで）"

        # 標準出力には何も出さない（ログは System.err）
        Start-Sleep -Milliseconds 200
    }
} finally {
    if ($p) { try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } catch {} }
    for ($i = 0; $i -lt 20; $i++) { if (-not (Test-Port $PORT)) { break }; Start-Sleep -Milliseconds 200 }
}

# ---------------------------------------------------------------------------
# 3. 観察メモ.txt
# ---------------------------------------------------------------------------
Say ""
Say "観察メモ.txt" "Cyan"
$memo = @{}
foreach ($l in [System.IO.File]::ReadAllLines((Join-Path $HERE "観察メモ.txt"), [System.Text.Encoding]::UTF8)) {
    $k = $l.IndexOf("=")
    if ($k -gt 0) { $memo[$l.Substring(0, $k).Trim().TrimStart([char]0xFEFF)] = $l.Substring($k + 1).Trim() }
}
$bad = @()
if (@("yes", "no") -notcontains $memo["Q1_FAVICON"]) { $bad += ("Q1_FAVICON= のところ：yes か no（出た「{0}」）。問1 の 1-3 で、ターミナル1 に GET /favicon.ico が来たか" -f $memo["Q1_FAVICON"]) }
$q2 = $memo["Q2_BEFORE"]
if ([string]::IsNullOrWhiteSpace($q2)) { $bad += "Q2_BEFORE= のところ：問2 の 2-2 で、直す前にブラウザの /jp に出た文字を書く" }
elseif ($q2 -eq "こんにちは、ネットワーク応用") { $bad += "Q2_BEFORE= のところ：直したあとの文字になっています。直す前に出た（途中で切れた）文字を書く" }
$secret = ([System.IO.File]::ReadAllLines((Join-Path $HERE "secret.txt"), [System.Text.Encoding]::UTF8) | Select-Object -First 1).Trim()
$q4 = $memo["Q4_BEFORE"]
if ($q4) { $q4 = $q4.Replace("\n", "").Trim() }
if ($q4 -ne $secret) { $bad += ("Q4_BEFORE= のところ：問4 の 4-1 で、HttpGet の BODY= の右に出た文字を写す（出た「{0}」）" -f $memo["Q4_BEFORE"]) }
Report 8 "観察メモの3行（問1・問2・問4 で見たこと）" $bad ""

try { Remove-Item -LiteralPath $TMP -Recurse -Force -ErrorAction SilentlyContinue } catch {}

Say ""
if ($pass -eq $total) {
    Say ("{0} / {1} passed" -f $pass, $total) "Green"
    Say "提出：WebServer.java と 観察メモ.txt を1つの ZIP（学籍番号_web07.zip）にまとめて、e-class の「第7回 課題」に出します。" "Green"
} else {
    Say ("{0} / {1} passed" -f $pass, $total) "Red"
}
