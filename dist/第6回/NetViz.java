// NetViz.java — 通信を「アバター」で見せる中継プログラム（ネットワーク応用 第6回）
//
// しくみ：クライアント ──▶ NetViz（受付 40002）──▶ 本物のサーバ（40001）
//   NetViz は、通ったバイトをそのまま相手に渡しながら、ブラウザに絵で表示します。
//   クライアントもサーバも書き換えません。クライアントの接続先を 40002 にするだけです。
//
//   javac -encoding UTF-8 NetViz.java
//   java NetViz                           … このPCの 40001 を中継する（受付 40002、画面 40090）
//   java NetViz 192.168.0.10 40001        … 別のPC（隣の人）の 40001 を中継する
//   画面：起動するとブラウザが自動で開く（開かなければ http://localhost:40090 を打つ）
//         自動で開かないようにするときは、最後に --no-browser を付ける
//
//   画面の中身の文字：⏎ は改行（\n、1バイト）、␍ は行頭へ戻る文字（\r、1バイト）
//   管理者権限は要りません。終わるときは Ctrl + C。
//   ログは System.err に出します（System.out には何も出しません）。

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;

import java.awt.Desktop;

import java.io.*;
import java.net.*;
import java.nio.ByteBuffer;
import java.nio.CharBuffer;
import java.nio.charset.*;
import java.util.*;
import java.util.concurrent.*;
import java.util.concurrent.atomic.*;

public class NetViz {
    static String targetHost = "localhost";
    static int targetPort = 40001, listenPort = 40002, webPort = 40090;

    static final List<OutputStream> watchers = new CopyOnWriteArrayList<>();
    static final AtomicInteger nextId = new AtomicInteger(1);
    static final AtomicInteger openCount = new AtomicInteger();
    static final AtomicInteger totalCount = new AtomicInteger();
    static final long t0 = System.currentTimeMillis();

    public static void main(String[] args) throws Exception {
        boolean browser = true;
        java.util.List<String> a = new ArrayList<>();
        for (String x : args) { if (x.equals("--no-browser")) browser = false; else a.add(x); }
        args = a.toArray(new String[0]);
        if (args.length >= 1) targetHost = args[0];
        if (args.length >= 2) targetPort = Integer.parseInt(args[1]);
        if (args.length >= 3) listenPort = Integer.parseInt(args[2]);
        if (args.length >= 4) webPort = Integer.parseInt(args[3]);

        HttpServer web = HttpServer.create(new InetSocketAddress(webPort), 0);
        web.createContext("/", NetViz::page);
        web.createContext("/events", NetViz::events);
        web.setExecutor(Executors.newCachedThreadPool(daemon()));
        web.start();

        System.err.printf("[NetViz] 画面:  http://localhost:%d%n", webPort);
        System.err.printf("[NetViz] 中継:  *:%d  ──▶  %s:%d%n", listenPort, targetHost, targetPort);
        System.err.printf("[NetViz] クライアントの接続先ポートを %d にしてください%n", listenPort);
        if (browser) openBrowser("http://localhost:" + webPort);

        ExecutorService pool = Executors.newCachedThreadPool(daemon());
        try (ServerSocket ss = new ServerSocket(listenPort)) {
            while (true) {
                Socket c = ss.accept();
                pool.execute(() -> relay(c));
            }
        }
    }

    // 画面をブラウザで開く。開けなければ、URL を打つように言うだけ（NetViz はそのまま動く）
    static void openBrowser(String url) {
        try {
            if (Desktop.isDesktopSupported() && Desktop.getDesktop().isSupported(Desktop.Action.BROWSE)) {
                Desktop.getDesktop().browse(new URI(url));
                System.err.println("[NetViz] ブラウザで画面を開きました");
                return;
            }
        } catch (Exception ignored) { }
        String os = System.getProperty("os.name", "").toLowerCase();
        try {
            if (os.contains("win")) new ProcessBuilder("rundll32", "url.dll,FileProtocolHandler", url).start();
            else if (os.contains("mac")) new ProcessBuilder("open", url).start();
            else new ProcessBuilder("xdg-open", url).start();
            System.err.println("[NetViz] ブラウザで画面を開きました");
        } catch (Exception e) {
            System.err.println("[NetViz] ブラウザを開けませんでした。ブラウザのアドレス欄に " + url + " を打ってください");
        }
    }

    static ThreadFactory daemon() {
        return r -> { Thread t = new Thread(r); t.setDaemon(true); return t; };
    }

    // ---------------- 中継 ----------------
    static void relay(Socket client) {
        int id = nextId.getAndIncrement();
        String who = client.getInetAddress().getHostAddress() + ":" + client.getPort();
        totalCount.incrementAndGet();
        emit(id, "open", who, 0, "");
        Socket server = new Socket();
        try {
            server.connect(new InetSocketAddress(targetHost, targetPort), 3000);
        } catch (IOException e) {
            emit(id, "refused", who, 0, e.getClass().getSimpleName() + ": " + e.getMessage());
            closeQuietly(client);
            return;
        }
        openCount.incrementAndGet();
        emit(id, "connected", who, 0, "");
        CountDownLatch done = new CountDownLatch(2);
        Thread up = new Thread(() -> pump(id, who, client, server, "c2s", done));
        Thread down = new Thread(() -> pump(id, who, server, client, "s2c", done));
        up.setDaemon(true); down.setDaemon(true);
        up.start(); down.start();
        try { done.await(); } catch (InterruptedException ignored) { }
        closeQuietly(client); closeQuietly(server);
        openCount.decrementAndGet();
        emit(id, "close", who, 0, "");
    }

    static void pump(int id, String who, Socket from, Socket to, String dir, CountDownLatch done) {
        CharsetDecoder dec = StandardCharsets.UTF_8.newDecoder()
                .onMalformedInput(CodingErrorAction.REPLACE)
                .onUnmappableCharacter(CodingErrorAction.REPLACE);
        byte[] buf = new byte[8192];
        try {
            InputStream in = from.getInputStream();
            OutputStream out = to.getOutputStream();
            int n;
            while ((n = in.read(buf)) != -1) {
                out.write(buf, 0, n);
                out.flush();
                emit(id, dir, who, n, preview(dec, buf, n));
            }
            emit(id, dir + "_eof", who, 0, "");
            try { to.shutdownOutput(); } catch (IOException ignored) { }
        } catch (IOException e) {
            emit(id, dir + "_err", who, 0, e.getMessage() == null ? e.toString() : e.getMessage());
            closeQuietly(from); closeQuietly(to);
        } finally {
            done.countDown();
        }
    }

    static String preview(CharsetDecoder dec, byte[] b, int n) {
        CharBuffer cb = CharBuffer.allocate(n + 4);
        dec.decode(ByteBuffer.wrap(b, 0, n), cb, false);
        cb.flip();
        String s = cb.toString();
        if (s.length() > 200) s = s.substring(0, 200) + "…";
        return s;
    }

    static void closeQuietly(Socket s) { try { s.close(); } catch (IOException ignored) { } }

    // ---------------- 画面への配信（Server-Sent Events） ----------------
    static void emit(int id, String type, String who, int bytes, String text) {
        long t = System.currentTimeMillis() - t0;
        String json = String.format(
                "{\"t\":%d,\"id\":%d,\"type\":\"%s\",\"who\":\"%s\",\"bytes\":%d,\"text\":\"%s\",\"open\":%d,\"total\":%d}",
                t, id, type, esc(who), bytes, esc(text), openCount.get(), totalCount.get());
        System.err.printf("[NetViz] #%d %-9s %5dB %s%n", id, type, bytes, text.replace("\n", "\\n").replace("\r", "\\r"));
        byte[] msg = ("data: " + json + "\n\n").getBytes(StandardCharsets.UTF_8);
        for (OutputStream w : watchers) {
            try { synchronized (w) { w.write(msg); w.flush(); } }
            catch (IOException e) { watchers.remove(w); }
        }
    }

    static String esc(String s) {
        StringBuilder sb = new StringBuilder();
        for (char c : s.toCharArray()) {
            switch (c) {
                case '"': sb.append("\\\""); break;
                case '\\': sb.append("\\\\"); break;
                case '\n': sb.append("\\n"); break;
                case '\r': sb.append("\\r"); break;
                case '\t': sb.append("\\t"); break;
                default:
                    if (c < 0x20) sb.append(String.format("\\u%04x", (int) c)); else sb.append(c);
            }
        }
        return sb.toString();
    }

    static void events(HttpExchange ex) throws IOException {
        ex.getResponseHeaders().add("Content-Type", "text/event-stream; charset=utf-8");
        ex.getResponseHeaders().add("Cache-Control", "no-cache");
        ex.sendResponseHeaders(200, 0);
        OutputStream os = ex.getResponseBody();
        String hello = String.format("data: {\"type\":\"hello\",\"target\":\"%s:%d\",\"listen\":%d,\"open\":%d,\"total\":%d}\n\n",
                esc(targetHost), targetPort, listenPort, openCount.get(), totalCount.get());
        os.write(hello.getBytes(StandardCharsets.UTF_8));
        os.flush();
        watchers.add(os);
        // 接続を開いたままにする（ブラウザが閉じると write で例外→除去される）
        try { while (watchers.contains(os)) { Thread.sleep(15000); synchronized (os) { os.write(": ping\n\n".getBytes()); os.flush(); } } }
        catch (Exception e) { watchers.remove(os); }
    }

    static void page(HttpExchange ex) throws IOException {
        byte[] b = PAGE.getBytes(StandardCharsets.UTF_8);
        ex.getResponseHeaders().add("Content-Type", "text/html; charset=utf-8");
        ex.sendResponseHeaders(200, b.length);
        try (OutputStream os = ex.getResponseBody()) { os.write(b); }
    }

    // ---------------- 画面（HTML＋SVG＋JavaScript） ----------------
    static final String PAGE = """
<!DOCTYPE html>
<html lang="ja"><head><meta charset="utf-8"><title>NetViz — 通信を見る</title>
<style>
 :root{--cli:#1565C0;--srv:#2E7D32;--wait:#F57F17;--err:#C62828;--gray:#9E9E9E;--ink:#212121}
 body{margin:0;font-family:"Yu Gothic UI","Meiryo",sans-serif;background:#fff;color:var(--ink)}
 header{border-top:6px solid var(--srv);padding:10px 18px;display:flex;gap:24px;align-items:center;flex-wrap:wrap;border-bottom:1px solid #ddd}
 h1{font-size:20px;margin:0}
 .stat{font-size:15px}.stat b{font-size:26px;margin:0 4px}
 .ctl{margin-left:auto;font-size:14px}
 #stage{display:block;width:100%;height:62vh;background:#FAFAFA}
 #legend{font-size:14px;padding:4px 18px}
 #legend span{display:inline-block;margin-right:18px}
 .sw{display:inline-block;width:14px;height:14px;border-radius:3px;vertical-align:-2px;margin-right:4px}
 #log{height:24vh;overflow:auto;font-family:Consolas,"MS Gothic",monospace;font-size:14px;border-top:1px solid #ddd;margin:0;padding:0 18px}
 #log table{border-collapse:collapse;width:100%;table-layout:fixed}
 #log th:nth-child(1){width:70px} #log th:nth-child(2){width:50px} #log th:nth-child(3){width:150px}
 #log th:nth-child(4){width:230px} #log th:nth-child(5){width:60px}
 #log td{overflow:hidden;text-overflow:ellipsis}
 #log th{position:sticky;top:0;background:var(--srv);color:#fff;text-align:left;padding:3px 6px}
 #log td{padding:2px 6px;border-bottom:1px solid #eee;white-space:pre}
 .c2s{color:var(--cli)}.s2c{color:var(--srv)}.bad{color:var(--err);font-weight:bold}
</style></head><body>
<header>
 <h1>NetViz — 通信を見る</h1>
 <div class="stat">接続中<b id="open">0</b>本</div>
 <div class="stat">累計<b id="total">0</b>本</div>
 <div class="stat">送った<b id="up">0</b>B</div>
 <div class="stat">返ってきた<b id="down">0</b>B</div>
 <div class="ctl">中継 <span id="route">-</span>
  <label><input type="checkbox" id="slow" checked> ゆっくり表示</label></div>
</header>
<svg id="stage" viewBox="0 0 1200 560" preserveAspectRatio="xMidYMid meet">
 <defs><marker id="ah" markerWidth="10" markerHeight="10" refX="8" refY="5" orient="auto"><path d="M0,0 L10,5 L0,10 z" fill="#BDBDBD"/></marker></defs>
 <g id="wires"></g><g id="clients"></g><g id="server"></g><g id="packets"></g>
</svg>
<div id="legend">図の色：
 <span><i class="sw" style="background:var(--cli)"></i>クライアント → サーバ（送ったデータ）</span>
 <span><i class="sw" style="background:var(--srv)"></i>サーバ → クライアント（返事）</span>
 <span><i class="sw" style="background:var(--wait)"></i>返事待ち（1.5秒以上返事がない）</span>
 <span><i class="sw" style="background:var(--err)"></i>つながらない／異常終了</span>
 <span><i class="sw" style="background:var(--gray)"></i>切断済み</span></div>
<div id="log"><table><thead><tr><th>時刻(秒)</th><th>接続</th><th>相手</th><th>できごと</th><th>バイト</th><th>中身（\\r\\n ＝ 行の終わり 2バイト、\\n ＝ 改行 1バイト）</th></tr></thead><tbody id="rows"></tbody></table></div>
<script>
const NS="http://www.w3.org/2000/svg";
const SX=960, SY=280;               // サーバの位置
const C={}; let up=0, down=0;       // 接続ごとの状態
const $=id=>document.getElementById(id);
function el(tag,attrs,parent){const e=document.createElementNS(NS,tag);for(const k in attrs)e.setAttribute(k,attrs[k]);if(parent)parent.appendChild(e);return e;}
function color(c){return {cli:"#1565C0",srv:"#2E7D32",wait:"#F57F17",err:"#C62828",gray:"#9E9E9E"}[c];}

// ---- サーバのアバター ----
const sv=el("g",{},$("server"));
const sBox=el("rect",{x:SX-80,y:SY-95,width:160,height:190,rx:18,fill:"#E8F5E9",stroke:color("srv"),"stroke-width":5},sv);
const sEyeL=el("circle",{cx:SX-30,cy:SY-30,r:10,fill:"#212121"},sv);
const sEyeR=el("circle",{cx:SX+30,cy:SY-30,r:10,fill:"#212121"},sv);
const sMouth=el("path",{d:"",stroke:"#212121","stroke-width":5,fill:"none","stroke-linecap":"round"},sv);
const sSweat=el("text",{x:SX+52,y:SY-50,"font-size":30},sv);
const sName=el("text",{x:SX,y:SY+125,"text-anchor":"middle","font-size":22,"font-weight":"bold",fill:color("srv")},sv); sName.textContent="サーバ";
const sSub=el("text",{x:SX,y:SY+152,"text-anchor":"middle","font-size":17,fill:"#555"},sv);
const sLoad=el("text",{x:SX,y:SY+60,"text-anchor":"middle","font-size":20,"font-weight":"bold",fill:color("srv")},sv);
let serverDown=false;
function drawServer(){
  const n=Object.values(C).filter(c=>c.state==="up"||c.state==="wait").length;
  const waiting=Object.values(C).some(c=>c.state==="wait");
  if(serverDown){ sMouth.setAttribute("d",`M${SX-30},${SY+25} Q${SX},${SY+5} ${SX+30},${SY+25}`); sEyeL.setAttribute("r",3); sEyeR.setAttribute("r",3); sSweat.textContent="✖"; sLoad.textContent="起動していない?"; sLoad.setAttribute("fill",color("err")); sBox.setAttribute("stroke",color("err")); return; }
  sBox.setAttribute("stroke",color("srv"));
  sEyeL.setAttribute("r",n===0?3:10); sEyeR.setAttribute("r",n===0?3:10);
  sMouth.setAttribute("d", n===0? `M${SX-25},${SY+20} L${SX+25},${SY+20}` : `M${SX-30},${SY+12} Q${SX},${SY+40} ${SX+30},${SY+12}`);
  sSweat.textContent = n===0? "z z" : (waiting||n>=5)? "💦" : "";
  sLoad.textContent = n===0? "待ち受け中" : `相手 ${n} 人`;
  sLoad.setAttribute("fill",color("srv"));
}

// ---- クライアントのアバター ----
function slotPos(i){ const col=Math.floor(i/5)%5, row=i%5; return {x:90+col*160, y:55+row*105}; }
function freeSlot(){ const used=new Set(Object.values(C).map(c=>c.slot)); let i=0; while(used.has(i))i++; return i; }
function makeClient(id,who){
  const slot=freeSlot(), p=slotPos(slot);
  const g=el("g",{},$("clients"));
  const wire=el("line",{x1:p.x+38,y1:p.y,x2:SX-82,y2:SY,stroke:"#BDBDBD","stroke-width":3,"stroke-dasharray":"6 5","marker-end":"url(#ah)"},$("wires"));
  const face=el("circle",{cx:p.x,cy:p.y,r:34,fill:"#E3F2FD",stroke:color("cli"),"stroke-width":5},g);
  el("circle",{cx:p.x-12,cy:p.y-8,r:5,fill:"#212121"},g); el("circle",{cx:p.x+12,cy:p.y-8,r:5,fill:"#212121"},g);
  const mouth=el("path",{d:`M${p.x-12},${p.y+10} Q${p.x},${p.y+20} ${p.x+12},${p.y+10}`,stroke:"#212121","stroke-width":3,fill:"none"},g);
  const badge=el("text",{x:p.x+38,y:p.y-10,"font-size":22},g);
  const name=el("text",{x:p.x,y:p.y+52,"text-anchor":"middle","font-size":15,"font-weight":"bold",fill:color("cli")},g); name.textContent="#"+id;
  const sub=el("text",{x:p.x,y:p.y+70,"text-anchor":"middle","font-size":12,fill:"#555"},g); sub.textContent=who;
  C[id]={id,slot,p,g,wire,face,mouth,badge,state:"opening",lastUp:0,lastDown:0,timer:null};
  return C[id];
}
function setState(c,s){
  c.state=s;
  const col={opening:"cli",up:"cli",wait:"wait",err:"err",closed:"gray"}[s];
  c.face.setAttribute("stroke",color(col));
  c.face.setAttribute("fill", s==="closed"?"#F5F5F5": s==="err"?"#FFEBEE": s==="wait"?"#FFF8E1":"#E3F2FD");
  c.wire.setAttribute("stroke", s==="up"?"#90CAF9": s==="wait"?color("wait"): s==="err"?color("err"):"#E0E0E0");
  c.wire.setAttribute("stroke-dasharray", (s==="up"||s==="wait")?"":"6 5");
  c.badge.textContent = s==="wait"?"⌛": s==="err"?"✖": s==="closed"?"👋":"";
  const p=c.p;
  c.mouth.setAttribute("d", s==="wait"||s==="err" ? `M${p.x-12},${p.y+16} Q${p.x},${p.y+6} ${p.x+12},${p.y+16}` : `M${p.x-12},${p.y+10} Q${p.x},${p.y+20} ${p.x+12},${p.y+10}`);
  drawServer();
  if(s==="closed"||s==="err"){ setTimeout(()=>{ c.g.remove(); c.wire.remove(); delete C[c.id]; drawServer(); }, s==="err"?8000:5000); }
}

// ---- パケット（データのかたまり）を飛ばす ----
function show(s){ return s.replace(/\\r/g,"\\\\r").replace(/\\n/g,"\\\\n"); }
function fly(c,dir,bytes,text){
  const a={x:c.p.x+38,y:c.p.y}, b={x:SX-82,y:SY};
  const [from,to]= dir==="c2s"?[a,b]:[b,a];
  const col= dir==="c2s"?color("cli"):color("srv");
  const label=(show(text).slice(0,14)||"・")+`  ${bytes}B`;
  const g=el("g",{},$("packets"));
  const w=Math.max(70,label.length*11+16);
  el("rect",{x:-w/2,y:-15,width:w,height:30,rx:15,fill:col},g);
  const t=el("text",{x:0,y:6,"text-anchor":"middle","font-size":15,fill:"#fff","font-family":"Consolas,monospace"},g); t.textContent=label;
  const dur=$("slow").checked?1400:450, start=performance.now();
  (function step(now){ const k=Math.min(1,(now-start)/dur);
    g.setAttribute("transform",`translate(${from.x+(to.x-from.x)*k},${from.y+(to.y-from.y)*k})`);
    if(k<1) requestAnimationFrame(step); else g.remove(); })(start);
}

function row(ev,what,cls){
  const tr=document.createElement("tr");
  const cells=[(ev.t/1000).toFixed(2),"#"+ev.id,ev.who||"",what,ev.bytes||"",show(ev.text||"")];
  cells.forEach((v,i)=>{const td=document.createElement("td");td.textContent=v; if(i>=3&&cls)td.className=cls; tr.appendChild(td);});
  const tb=$("rows"); tb.appendChild(tr); $("log").scrollTop=$("log").scrollHeight;
  while(tb.children.length>500) tb.removeChild(tb.firstChild);
}

const es=new EventSource("/events");
es.onmessage=m=>{
  const ev=JSON.parse(m.data);
  if(ev.type==="hello"){ $("route").textContent=`:${ev.listen} ──▶ ${ev.target}`; drawServer(); return; }
  $("open").textContent=ev.open; $("total").textContent=ev.total;
  let c=C[ev.id];
  switch(ev.type){
    case "open": c=makeClient(ev.id,ev.who); row(ev,"接続してきた"); break;
    case "connected": serverDown=false; setState(c,"up"); row(ev,"サーバにつながった"); break;
    case "refused": serverDown=true; if(c) setState(c,"err"); row(ev,"サーバにつながらない","bad"); drawServer(); break;
    case "c2s": up+=ev.bytes; $("up").textContent=up; fly(c,"c2s",ev.bytes,ev.text); row(ev,"送った →","c2s");
      c.lastUp=performance.now(); clearTimeout(c.timer);
      c.timer=setTimeout(()=>{ if(C[ev.id]&&c.lastDown<c.lastUp&&c.state==="up") setState(c,"wait"); },1500); break;
    case "s2c": down+=ev.bytes; $("down").textContent=down; fly(c,"s2c",ev.bytes,ev.text); row(ev,"← 返事","s2c");
      c.lastDown=performance.now(); if(c.state==="wait") setState(c,"up"); break;
    case "c2s_eof": row(ev,"クライアントが送信を終えた (EOF)","c2s"); break;
    case "s2c_eof": row(ev,"サーバが送信を終えた (EOF)","s2c"); break;
    case "c2s_err": case "s2c_err": row(ev,"異常終了","bad"); if(c) c.aborted=true; break;
    case "close": row(ev,"切断"); if(c){ clearTimeout(c.timer); setState(c, c.aborted?"err":"closed"); } break;
  }
};
drawServer();
</script></body></html>
""";
}
